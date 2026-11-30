import java.net.InetAddress;
import java.net.UnknownHostException;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.stream.Collectors;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/**
 * Enterprise Network Security Governance System.
 *
 * Java 17
 * No third-party dependencies.
 */
public class NetworkSecuritySystem {

    enum Action {
        ALLOW,
        DENY
    }

    enum Protocol {
        TCP,
        UDP,
        ICMP
    }

    enum VPNStatus {
        CONNECTED,
        DISCONNECTED,
        BLOCKED
    }

    enum ThreatType {
        PORT_SCAN,
        BRUTE_FORCE,
        MALICIOUS_IP,
        UNAUTHORIZED_ACCESS
    }

    enum Severity {
        LOW,
        MEDIUM,
        HIGH,
        CRITICAL
    }

    static class SecurityException extends RuntimeException {
        SecurityException(String message) {
            super(message);
        }
    }

    record NetworkRange(String cidr) {

        NetworkRange {
            Objects.requireNonNull(cidr);

            String[] parts = cidr.split("/", -1);

            if (parts.length != 2) {
                throw new SecurityException("Invalid CIDR notation");
            }

            validateIP(parts[0]);

            int prefix;

            try {
                prefix = Integer.parseInt(parts[1]);
            } catch (NumberFormatException exception) {
                throw new SecurityException("Invalid CIDR prefix");
            }

            boolean ipv6 = parts[0].contains(":");
            int maximum = ipv6 ? 128 : 32;

            if (prefix < 0 || prefix > maximum) {
                throw new SecurityException("CIDR prefix out of range");
            }
        }

        boolean contains(String address) {
            validateIP(address);

            try {
                byte[] network = InetAddress.getByName(
                    cidr.substring(0, cidr.lastIndexOf('/'))
                ).getAddress();

                byte[] candidate = InetAddress.getByName(address)
                    .getAddress();

                if (network.length != candidate.length) {
                    return false;
                }

                int prefix = Integer.parseInt(
                    cidr.substring(cidr.lastIndexOf('/') + 1)
                );

                int fullBytes = prefix / 8;
                int remainingBits = prefix % 8;

                for (int i = 0; i < fullBytes; i++) {
                    if (network[i] != candidate[i]) {
                        return false;
                    }
                }

                if (remainingBits > 0) {
                    int mask = 0xFF << (8 - remainingBits);

                    if (
                        (network[fullBytes] & mask) !=
                        (candidate[fullBytes] & mask)
                    ) {
                        return false;
                    }
                }

                return true;

            } catch (UnknownHostException exception) {
                throw new SecurityException("IP evaluation failed");
            }
        }
    }

    record Packet(
        String sourceIP,
        String destinationIP,
        Protocol protocol,
        Integer destinationPort
    ) {
        Packet {
            validateIP(sourceIP);
            validateIP(destinationIP);
            Objects.requireNonNull(protocol);

            if (
                destinationPort != null &&
                (destinationPort < 1 || destinationPort > 65535)
            ) {
                throw new SecurityException("Invalid destination port");
            }

            if (
                protocol == Protocol.ICMP &&
                destinationPort != null
            ) {
                throw new SecurityException("ICMP has no TCP/UDP port");
            }
        }
    }

    record FirewallRule(
        int id,
        NetworkRange source,
        NetworkRange destination,
        Optional<Protocol> protocol,
        Optional<Integer> port,
        Action action,
        boolean enabled
    ) {
        FirewallRule {
            if (id <= 0) {
                throw new SecurityException("Invalid rule ID");
            }

            Objects.requireNonNull(source);
            Objects.requireNonNull(destination);
            Objects.requireNonNull(protocol);
            Objects.requireNonNull(port);
            Objects.requireNonNull(action);
        }

        boolean matches(Packet packet) {
            return enabled
                && source.contains(packet.sourceIP())
                && destination.contains(packet.destinationIP())
                && protocol.map(
                    value -> value == packet.protocol()
                ).orElse(true)
                && port.map(
                    value -> value.equals(packet.destinationPort())
                ).orElse(true);
        }
    }

    static class FirewallService {

        private final List<FirewallRule> rules;
        private final Map<Action, AtomicLong> counters =
            new ConcurrentHashMap<>();

        private final AtomicLong defaultDenied = new AtomicLong();

        FirewallService(List<FirewallRule> inputRules) {
            this.rules = inputRules.stream()
                .sorted(Comparator.comparingInt(FirewallRule::id))
                .toList();

            Set<Integer> ids = new HashSet<>();

            for (FirewallRule rule : rules) {
                if (!ids.add(rule.id())) {
                    throw new SecurityException("Duplicate firewall rule");
                }
            }
        }

        Action evaluate(Packet packet) {
            for (FirewallRule rule : rules) {
                if (rule.matches(packet)) {
                    counters.computeIfAbsent(
                        rule.action(),
                        ignored -> new AtomicLong()
                    ).incrementAndGet();

                    return rule.action();
                }
            }

            defaultDenied.incrementAndGet();
            return Action.DENY;
        }

        Map<String, Long> report() {
            Map<String, Long> result = new HashMap<>();

            counters.forEach(
                (action, count) -> result.put(
                    action.name(),
                    count.get()
                )
            );

            result.put("DEFAULT_DENY", defaultDenied.get());

            return Map.copyOf(result);
        }
    }

    record UserAccount(
        String username,
        byte[] salt,
        byte[] passwordHash,
        boolean mfaEnabled
    ) {
        UserAccount {
            salt = salt.clone();
            passwordHash = passwordHash.clone();
        }

        @Override
        public byte[] salt() {
            return salt.clone();
        }

        @Override
        public byte[] passwordHash() {
            return passwordHash.clone();
        }
    }

    static class AuthenticationService {

        private static final int ITERATIONS = 210_000;
        private static final int KEY_LENGTH = 256;

        private final SecureRandom random = new SecureRandom();

        private final Map<String, UserAccount> users =
            new ConcurrentHashMap<>();

        private final Map<String, Integer> failures =
            new ConcurrentHashMap<>();

        private final Set<String> lockedAccounts =
            ConcurrentHashMap.newKeySet();

        private final int maximumAttempts;
        private final boolean requireMFA;

        AuthenticationService(int maximumAttempts, boolean requireMFA) {
            if (maximumAttempts < 1) {
                throw new SecurityException("Invalid lockout threshold");
            }

            this.maximumAttempts = maximumAttempts;
            this.requireMFA = requireMFA;
        }

        private byte[] derive(char[] password, byte[] salt) {
            PBEKeySpec specification = new PBEKeySpec(
                password,
                salt,
                ITERATIONS,
                KEY_LENGTH
            );

            try {
                SecretKeyFactory factory =
                    SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");

                return factory.generateSecret(specification).getEncoded();

            } catch (GeneralSecurityException exception) {
                throw new SecurityException(
                    "Password hashing unavailable"
                );

            } finally {
                specification.clearPassword();
            }
        }

        void register(String username, char[] password) {
            if (
                username == null ||
                username.length() < 3 ||
                users.containsKey(username)
            ) {
                throw new SecurityException("Invalid or duplicate user");
            }

            if (password.length < 12) {
                throw new SecurityException("Password too short");
            }

            byte[] salt = new byte[16];
            random.nextBytes(salt);

            byte[] hash = derive(password, salt);

            UserAccount account = new UserAccount(
                username,
                salt,
                hash,
                false
            );

            if (users.putIfAbsent(username, account) != null) {
                throw new SecurityException("Concurrent registration conflict");
            }

            java.util.Arrays.fill(password, '\0');
        }

        void enableMFA(String username) {
            UserAccount account = users.get(username);

            if (account == null) {
                throw new SecurityException("Unknown account");
            }

            users.put(
                username,
                new UserAccount(
                    account.username(),
                    account.salt(),
                    account.passwordHash(),
                    true
                )
            );
        }

        boolean authenticate(
            String username,
            char[] password,
            boolean mfaVerified
        ) {
            if (lockedAccounts.contains(username)) {
                java.util.Arrays.fill(password, '\0');
                return false;
            }

            UserAccount account = users.get(username);

            if (account == null) {
                java.util.Arrays.fill(password, '\0');
                return fail(username);
            }

            byte[] candidate = derive(password, account.salt());

            java.util.Arrays.fill(password, '\0');

            boolean passwordValid = MessageDigest.isEqual(
                candidate,
                account.passwordHash()
            );

            boolean mfaValid = !requireMFA ||
                (account.mfaEnabled() && mfaVerified);

            if (passwordValid && mfaValid) {
                failures.put(username, 0);
                return true;
            }

            return fail(username);
        }

        private boolean fail(String username) {
            int count = failures.merge(username, 1, Integer::sum);

            if (count >= maximumAttempts) {
                lockedAccounts.add(username);
            }

            return false;
        }

        Set<String> lockedAccounts() {
            return Set.copyOf(lockedAccounts);
        }
    }

    record VPNConnection(
        String username,
        String clientIP,
        String gatewayIP,
        String encryption,
        boolean authenticated,
        VPNStatus status
    ) {}

    static class VPNService {

        private static final Set<String> APPROVED_ENCRYPTION = Set.of(
            "AES-256-GCM",
            "CHACHA20-POLY1305"
        );

        private final Map<String, VPNConnection> connections =
            new ConcurrentHashMap<>();

        VPNConnection connect(
            String username,
            String clientIP,
            String gatewayIP,
            String encryption,
            boolean authenticated
        ) {
            validateIP(clientIP);
            validateIP(gatewayIP);

            VPNStatus status = authenticated &&
                APPROVED_ENCRYPTION.contains(encryption)
                    ? VPNStatus.CONNECTED
                    : VPNStatus.BLOCKED;

            VPNConnection connection = new VPNConnection(
                username,
                clientIP,
                gatewayIP,
                encryption,
                authenticated,
                status
            );

            connections.put(username, connection);

            return connection;
        }

        void disconnect(String username) {
            connections.computeIfPresent(
                username,
                (key, connection) -> new VPNConnection(
                    connection.username(),
                    connection.clientIP(),
                    connection.gatewayIP(),
                    connection.encryption(),
                    connection.authenticated(),
                    VPNStatus.DISCONNECTED
                )
            );
        }

        Map<String, VPNConnection> report() {
            return Map.copyOf(connections);
        }
    }

    record ThreatEvent(
        String sourceIP,
        ThreatType type,
        Severity severity,
        long timestamp
    ) {}

    static class ThreatDetectionService {

        private final int scanThreshold;
        private final int bruteForceThreshold;

        private final Map<String, Set<Integer>> portAttempts =
            new ConcurrentHashMap<>();

        private final Map<String, AtomicLong> loginFailures =
            new ConcurrentHashMap<>();

        private final Set<String> blockedIPs =
            ConcurrentHashMap.newKeySet();

        private final List<ThreatEvent> events =
            new java.util.concurrent.CopyOnWriteArrayList<>();

        ThreatDetectionService(
            int scanThreshold,
            int bruteForceThreshold
        ) {
            if (scanThreshold < 1 || bruteForceThreshold < 1) {
                throw new SecurityException("Invalid detection thresholds");
            }

            this.scanThreshold = scanThreshold;
            this.bruteForceThreshold = bruteForceThreshold;
        }

        void recordPortAttempt(String ip, int port) {
            validateIP(ip);

            if (port < 1 || port > 65535) {
                throw new SecurityException("Invalid port");
            }

            if (blockedIPs.contains(ip)) {
                return;
            }

            Set<Integer> ports = portAttempts.computeIfAbsent(
                ip,
                ignored -> ConcurrentHashMap.newKeySet()
            );

            ports.add(port);

            if (ports.size() >= scanThreshold) {
                block(
                    ip,
                    ThreatType.PORT_SCAN,
                    Severity.HIGH
                );
            }
        }

        void recordFailedLogin(String ip) {
            validateIP(ip);

            if (blockedIPs.contains(ip)) {
                return;
            }

            long count = loginFailures.computeIfAbsent(
                ip,
                ignored -> new AtomicLong()
            ).incrementAndGet();

            if (count >= bruteForceThreshold) {
                block(
                    ip,
                    ThreatType.BRUTE_FORCE,
                    Severity.CRITICAL
                );
            }
        }

        private void block(
            String ip,
            ThreatType type,
            Severity severity
        ) {
            if (blockedIPs.add(ip)) {
                events.add(
                    new ThreatEvent(
                        ip,
                        type,
                        severity,
                        System.currentTimeMillis()
                    )
                );
            }
        }

        boolean isBlocked(String ip) {
            return blockedIPs.contains(ip);
        }

        List<ThreatEvent> events() {
            return List.copyOf(events);
        }
    }

    record NetworkSecurityPolicy(
        boolean requireAuthentication,
        boolean requireMFA,
        boolean requireVPN,
        boolean requireApprovedEncryption
    ) {}

    record AccessContext(
        boolean authenticated,
        boolean mfaVerified,
        boolean vpnConnected,
        boolean encryptionVerified
    ) {}

    interface PolicyEvaluator {
        List<String> evaluate(AccessContext context);
    }

    static class EnterprisePolicyEvaluator
        implements PolicyEvaluator {

        private final NetworkSecurityPolicy policy;

        EnterprisePolicyEvaluator(NetworkSecurityPolicy policy) {
            this.policy = Objects.requireNonNull(policy);
        }

        @Override
        public List<String> evaluate(AccessContext context) {
            List<String> violations = new ArrayList<>();

            if (
                policy.requireAuthentication() &&
                !context.authenticated()
            ) {
                violations.add("Authentication required");
            }

            if (policy.requireMFA() && !context.mfaVerified()) {
                violations.add("MFA required");
            }

            if (policy.requireVPN() && !context.vpnConnected()) {
                violations.add("VPN required");
            }

            if (
                policy.requireApprovedEncryption() &&
                !context.encryptionVerified()
            ) {
                violations.add("Approved encryption required");
            }

            return List.copyOf(violations);
        }

        boolean eligible(AccessContext context) {
            return evaluate(context).isEmpty();
        }
    }

    static class NetworkSecurityApplication {

        private final FirewallService firewall;
        private final AuthenticationService authentication;
        private final VPNService vpn;
        private final ThreatDetectionService detection;
        private final EnterprisePolicyEvaluator policy;

        NetworkSecurityApplication() {
            firewall = new FirewallService(List.of(
                new FirewallRule(
                    1,
                    new NetworkRange("10.0.0.0/8"),
                    new NetworkRange("10.0.0.0/8"),
                    Optional.of(Protocol.TCP),
                    Optional.of(443),
                    Action.ALLOW,
                    true
                ),
                new FirewallRule(
                    2,
                    new NetworkRange("0.0.0.0/0"),
                    new NetworkRange("10.0.0.0/8"),
                    Optional.empty(),
                    Optional.empty(),
                    Action.DENY,
                    true
                )
            ));

            authentication = new AuthenticationService(5, true);
            vpn = new VPNService();
            detection = new ThreatDetectionService(10, 5);

            policy = new EnterprisePolicyEvaluator(
                new NetworkSecurityPolicy(
                    true,
                    true,
                    true,
                    true
                )
            );
        }

        void run() {
            System.out.println("ENTERPRISE NETWORK SECURITY");
            System.out.println("============================");

            // User registration and MFA.
            authentication.register(
                "network_admin",
                "EnterpriseSecure!2026".toCharArray()
            );

            authentication.enableMFA("network_admin");

            boolean authenticated = authentication.authenticate(
                "network_admin",
                "EnterpriseSecure!2026".toCharArray(),
                true
            );

            System.out.println("\nAuthentication: " + authenticated);

            // VPN posture validation.
            VPNConnection connection = vpn.connect(
                "network_admin",
                "10.10.1.20",
                "10.10.1.1",
                "AES-256-GCM",
                authenticated
            );

            System.out.println("VPN: " + connection.status());

            // Firewall evaluation.
            Packet permitted = new Packet(
                "10.10.1.20",
                "10.10.2.10",
                Protocol.TCP,
                443
            );

            Packet denied = new Packet(
                "203.0.113.50",
                "10.10.2.10",
                Protocol.TCP,
                22
            );

            System.out.println("\nFirewall decisions:");

            System.out.println(
                "HTTPS: " + firewall.evaluate(permitted)
            );

            System.out.println(
                "Unauthorized SSH: " + firewall.evaluate(denied)
            );

            // Threat detection.
            for (int port = 20; port < 35; port++) {
                detection.recordPortAttempt(
                    "198.51.100.20",
                    port
                );
            }

            for (int i = 0; i < 6; i++) {
                detection.recordFailedLogin("203.0.113.80");
            }

            System.out.println(
                "\nDetected threats: " + detection.events().size()
            );

            // Repository-style policy evaluation.
            AccessContext validContext = new AccessContext(
                true,
                true,
                true,
                true
            );

            System.out.println(
                "Access eligible: " + policy.eligible(validContext)
            );

            AccessContext invalidContext = new AccessContext(
                true,
                false,
                false,
                false
            );

            System.out.println("\nPolicy violations:");

            policy.evaluate(invalidContext).forEach(
                violation -> System.out.println("- " + violation)
            );

            // Cryptographic integrity.
            try {
                byte[] key = "enterprise-integrity-key"
                    .getBytes(java.nio.charset.StandardCharsets.UTF_8);

                byte[] message = "network-configuration"
                    .getBytes(java.nio.charset.StandardCharsets.UTF_8);

                javax.crypto.Mac mac = javax.crypto.Mac.getInstance(
                    "HmacSHA256"
                );

                mac.init(
                    new javax.crypto.spec.SecretKeySpec(key, "HmacSHA256")
                );

                byte[] signature = mac.doFinal(message);

                mac.init(
                    new javax.crypto.spec.SecretKeySpec(key, "HmacSHA256")
                );

                byte[] verification = mac.doFinal(message);

                System.out.println(
                    "\nHMAC integrity verified: " +
                    MessageDigest.isEqual(signature, verification)
                );

            } catch (GeneralSecurityException exception) {
                throw new SecurityException(
                    "Cryptographic operation failed"
                );
            }

            // Operational reporting.
            System.out.println("\nFirewall report:");

            firewall.report().forEach(
                (name, count) -> System.out.println(name + ": " + count)
            );

            System.out.println("\nVPN report:");

            vpn.report().forEach(
                (username, connectionInfo) ->
                    System.out.println(
                        username + ": " + connectionInfo.status()
                    )
            );

            System.out.println("\nThreat report:");

            detection.events().forEach(System.out::println);

            System.out.println("\nLocked accounts:");

            authentication.lockedAccounts().forEach(System.out::println);

            vpn.disconnect("network_admin");

            System.out.println("\nSecurity evaluation completed.");
        }
    }

    static void validateIP(String address) {
        try {
            if (address == null || address.isBlank()) {
                throw new SecurityException("IP address required");
            }

            InetAddress.getByName(address);

            if (
                !address.contains(":") &&
                address.split("\\.", -1).length != 4
            ) {
                throw new SecurityException("Invalid IPv4 address");
            }

        } catch (UnknownHostException exception) {
            throw new SecurityException("Invalid IP address");
        }
    }

    public static void main(String[] args) {
        try {
            new NetworkSecurityApplication().run();

        } catch (Exception exception) {
            System.err.println(
                "Network security failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}

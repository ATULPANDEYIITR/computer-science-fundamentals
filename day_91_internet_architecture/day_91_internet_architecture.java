import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/**
 * Enterprise Internet Architecture Management System.
 *
 * Java 17, standard library only.
 *
 * Models ISP relationships, autonomous systems, BGP routing,
 * DNS hierarchy, CDN infrastructure, monitoring and request
 * processing through explicit domain services.
 */
public class InternetArchitecture {

    // ========================================================
    // EXCEPTIONS
    // ========================================================

    static class NetworkException extends RuntimeException {
        NetworkException(String message) {
            super(message);
        }
    }

    static class ValidationException extends NetworkException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class RoutingException extends NetworkException {
        RoutingException(String message) {
            super(message);
        }
    }

    static class DNSException extends NetworkException {
        DNSException(String message) {
            super(message);
        }
    }

    // ========================================================
    // ENUMERATIONS
    // ========================================================

    enum ISPType {
        TIER_1, TIER_2, TIER_3
    }

    enum Relationship {
        CUSTOMER, PROVIDER, PEER
    }

    enum RouteState {
        ACTIVE, WITHDRAWN
    }

    enum DNSRecordType {
        A, AAAA, CNAME, NS, MX, TXT
    }

    enum ServiceState {
        OPERATIONAL, DEGRADED, UNAVAILABLE
    }

    // ========================================================
    // VALIDATION UTILITIES
    // ========================================================

    static final class Validation {

        private Validation() {}

        static void require(boolean condition, String message) {
            if (!condition) {
                throw new ValidationException(message);
            }
        }

        static void validateASN(long asn) {
            require(
                asn >= 1 && asn <= 4294967295L,
                "Invalid ASN"
            );
        }

        static String normalizeDomain(String domain) {
            require(domain != null, "Domain cannot be null");

            String normalized = domain.trim()
                .toLowerCase(Locale.ROOT);

            if (normalized.endsWith(".")) {
                normalized = normalized.substring(
                    0, normalized.length() - 1
                );
            }

            require(
                !normalized.isEmpty() && normalized.length() <= 253,
                "Invalid domain length"
            );

            for (String label : normalized.split("\\.", -1)) {
                require(
                    label.length() <= 63 &&
                    label.matches(
                        "[a-z0-9](?:[a-z0-9-]*[a-z0-9])?"
                    ),
                    "Invalid DNS label: " + label
                );
            }

            return normalized;
        }

        static void validateIP(String address, int version) {
            try {
                InetAddress ip = InetAddress.getByName(address);

                if (version == 4 && !(ip instanceof java.net.Inet4Address)) {
                    throw new ValidationException("Expected IPv4 address");
                }

                if (version == 6 && !(ip instanceof java.net.Inet6Address)) {
                    throw new ValidationException("Expected IPv6 address");
                }

            } catch (UnknownHostException error) {
                throw new ValidationException("Invalid IP address");
            }
        }
    }

    // ========================================================
    // DOMAIN RECORDS
    // ========================================================

    record AutonomousSystem(
        long asn,
        String name,
        ISPType type,
        String country
    ) {
        AutonomousSystem {
            Validation.validateASN(asn);

            Validation.require(
                name != null && !name.isBlank(),
                "AS name is required"
            );

            Objects.requireNonNull(type);
            Objects.requireNonNull(country);
        }
    }

    record Prefix(String network, int length) {

        Prefix {
            Validation.require(
                length >= 0 && length <= 32,
                "IPv4 prefix length must be 0-32"
            );

            Validation.validateIP(network, 4);
        }

        boolean contains(String address) {
            long networkValue = ipv4ToLong(network);
            long addressValue = ipv4ToLong(address);

            long mask = length == 0
                ? 0
                : (0xFFFFFFFFL << (32 - length)) & 0xFFFFFFFFL;

            return (networkValue & mask) == (addressValue & mask);
        }

        static Prefix parse(String cidr) {
            String[] parts = cidr.split("/", -1);

            Validation.require(
                parts.length == 2,
                "Invalid CIDR"
            );

            int length;

            try {
                length = Integer.parseInt(parts[1]);
            } catch (NumberFormatException error) {
                throw new ValidationException("Invalid prefix length");
            }

            long ip = ipv4ToLong(parts[0]);

            Validation.require(
                length >= 0 && length <= 32,
                "Invalid prefix length"
            );

            long mask = length == 0
                ? 0
                : (0xFFFFFFFFL << (32 - length)) & 0xFFFFFFFFL;

            long network = ip & mask;

            return new Prefix(longToIPv4(network), length);
        }

        private static long ipv4ToLong(String address) {
            Validation.validateIP(address, 4);

            String[] parts = address.split("\\.");

            long result = 0;

            for (String part : parts) {
                result = (result << 8) | Integer.parseInt(part);
            }

            return result;
        }

        private static String longToIPv4(long value) {
            return ((value >>> 24) & 255) + "." +
                   ((value >>> 16) & 255) + "." +
                   ((value >>> 8) & 255) + "." +
                   (value & 255);
        }

        @Override
        public String toString() {
            return network + "/" + length;
        }
    }

    record BGPRoute(
        Prefix prefix,
        long nextHop,
        List<Long> asPath,
        int localPreference,
        int med,
        RouteState state
    ) {
        BGPRoute {
            Objects.requireNonNull(prefix);
            Validation.validateASN(nextHop);

            asPath = List.copyOf(asPath);

            Validation.require(
                localPreference >= 0 && med >= 0,
                "Invalid BGP attributes"
            );

            for (long asn : asPath) {
                Validation.validateASN(asn);
            }

            Objects.requireNonNull(state);
        }
    }

    record DNSRecord(
        String domain,
        DNSRecordType type,
        String value,
        long ttl
    ) {
        DNSRecord {
            domain = Validation.normalizeDomain(domain);

            Objects.requireNonNull(type);

            Validation.require(
                value != null && !value.isBlank(),
                "DNS value is required"
            );

            Validation.require(ttl >= 0, "Invalid DNS TTL");

            if (type == DNSRecordType.A) {
                Validation.validateIP(value, 4);
            }

            if (type == DNSRecordType.AAAA) {
                Validation.validateIP(value, 6);
            }

            if (type == DNSRecordType.CNAME ||
                type == DNSRecordType.NS) {
                value = Validation.normalizeDomain(value);
            }
        }
    }

    record CDNNode(
        String name,
        String region,
        String address,
        double latencyMs,
        double capacityMbps
    ) {
        CDNNode {
            Validation.require(
                name != null && !name.isBlank(),
                "CDN name required"
            );

            Validation.validateIP(address, 4);

            Validation.require(
                latencyMs >= 0 && capacityMbps > 0,
                "Invalid CDN metrics"
            );
        }
    }

    record CacheValue(String value, long expiresAt) {}

    record DeliveryResult(
        String node,
        double latencyMs,
        double transferSeconds,
        double totalSeconds
    ) {}

    record InternetRequest(
        String domain,
        String clientRegion,
        String clientIP,
        double contentSizeMB,
        double requiredBandwidthMbps
    ) {
        InternetRequest {
            domain = Validation.normalizeDomain(domain);

            Validation.validateIP(clientIP, 4);

            Validation.require(
                contentSizeMB > 0 && requiredBandwidthMbps > 0,
                "Invalid request parameters"
            );
        }
    }

    // ========================================================
    // ISP RELATIONSHIP SERVICE
    // ========================================================

    static class ISPService {

        private final Map<Long, AutonomousSystem> systems =
            new HashMap<>();

        private final Map<Long, Set<Long>> customers =
            new HashMap<>();

        private final Map<Long, Set<Long>> providers =
            new HashMap<>();

        private final Map<Long, Set<Long>> peers =
            new HashMap<>();

        void register(AutonomousSystem system) {
            if (systems.putIfAbsent(system.asn(), system) != null) {
                throw new ValidationException("Duplicate ASN");
            }

            customers.put(system.asn(), new HashSet<>());
            providers.put(system.asn(), new HashSet<>());
            peers.put(system.asn(), new HashSet<>());
        }

        void connect(
            long first,
            long second,
            Relationship relationship
        ) {
            Validation.require(
                systems.containsKey(first) &&
                systems.containsKey(second),
                "Unknown autonomous system"
            );

            Validation.require(
                first != second,
                "Self-connection prohibited"
            );

            switch (relationship) {
                case CUSTOMER -> {
                    customers.get(first).add(second);
                    providers.get(second).add(first);
                }

                case PROVIDER -> {
                    providers.get(first).add(second);
                    customers.get(second).add(first);
                }

                case PEER -> {
                    peers.get(first).add(second);
                    peers.get(second).add(first);
                }
            }
        }

        AutonomousSystem find(long asn) {
            AutonomousSystem result = systems.get(asn);

            if (result == null) {
                throw new NetworkException("AS not registered");
            }

            return result;
        }

        boolean hasRelationship(
            long first,
            long second,
            Relationship relationship
        ) {
            return switch (relationship) {
                case CUSTOMER -> customers.get(first).contains(second);
                case PROVIDER -> providers.get(first).contains(second);
                case PEER -> peers.get(first).contains(second);
            };
        }

        List<AutonomousSystem> allSystems() {
            return systems.values().stream()
                .sorted(Comparator.comparingLong(
                    AutonomousSystem::asn
                ))
                .toList();
        }
    }

    // ========================================================
    // BGP POLICY AND ROUTING SERVICE
    // ========================================================

    static class BGPPolicy {

        Comparator<BGPRoute> pathPreference() {
            return Comparator
                .comparingInt(BGPRoute::localPreference)
                .reversed()
                .thenComparingInt(route -> route.asPath().size())
                .thenComparingInt(BGPRoute::med)
                .thenComparingLong(BGPRoute::nextHop);
        }

        boolean accept(BGPRoute route, long localASN) {
            return !route.asPath().contains(localASN) &&
                   route.state() == RouteState.ACTIVE;
        }
    }

    static class BGPService {

        private final long localASN;

        private final BGPPolicy policy;

        private final Map<Prefix, List<BGPRoute>> table =
            new HashMap<>();

        BGPService(long localASN, BGPPolicy policy) {
            Validation.validateASN(localASN);
            this.localASN = localASN;
            this.policy = policy;
        }

        void advertise(BGPRoute incoming) {
            if (!policy.accept(incoming, localASN)) {
                throw new RoutingException(
                    "Rejected route due to AS loop or invalid state"
                );
            }

            List<Long> path = new ArrayList<>();
            path.add(localASN);
            path.addAll(incoming.asPath());

            BGPRoute installed = new BGPRoute(
                incoming.prefix(),
                incoming.nextHop(),
                path,
                incoming.localPreference(),
                incoming.med(),
                RouteState.ACTIVE
            );

            List<BGPRoute> routes = table.computeIfAbsent(
                installed.prefix(),
                ignored -> new ArrayList<>()
            );

            routes.removeIf(
                route -> route.nextHop() == installed.nextHop()
            );

            routes.add(installed);
        }

        void withdraw(Prefix prefix, long nextHop) {
            List<BGPRoute> routes = table.get(prefix);

            if (routes == null) {
                throw new RoutingException("Prefix not found");
            }

            boolean removed = routes.removeIf(
                route -> route.nextHop() == nextHop
            );

            if (!removed) {
                throw new RoutingException("Route not found");
            }

            if (routes.isEmpty()) {
                table.remove(prefix);
            }
        }

        Optional<BGPRoute> bestRoute(String destination) {
            Validation.validateIP(destination, 4);

            return table.entrySet().stream()
                .filter(entry -> entry.getKey().contains(destination))
                .sorted(
                    Comparator.comparingInt(
                        (Map.Entry<Prefix, List<BGPRoute>> entry) ->
                            entry.getKey().length()
                    ).reversed()
                )
                .map(entry -> entry.getValue().stream()
                    .min(policy.pathPreference())
                    .orElse(null))
                .filter(Objects::nonNull)
                .findFirst();
        }

        long routeCount() {
            return table.values().stream()
                .mapToLong(List::size)
                .sum();
        }
    }

    // ========================================================
    // DNS HIERARCHY AND RESOLUTION SERVICE
    // ========================================================

    static class DNSService {

        private final Map<String, DNSRecord> records =
            new HashMap<>();

        private final ConcurrentHashMap<String, CacheValue> cache =
            new ConcurrentHashMap<>();

        private final AtomicLong queries = new AtomicLong();

        void addRecord(DNSRecord record) {
            String key = record.domain() + "|" + record.type();

            if (record.type() == DNSRecordType.CNAME &&
                records.keySet().stream().anyMatch(
                    existing -> existing.startsWith(record.domain() + "|")
                )) {
                throw new ValidationException(
                    "CNAME cannot coexist with other records"
                );
            }

            if (record.type() != DNSRecordType.CNAME &&
                records.containsKey(record.domain() + "|CNAME")) {
                throw new ValidationException(
                    "Conflicting CNAME record"
                );
            }

            if (records.putIfAbsent(key, record) != null) {
                throw new ValidationException("Duplicate DNS record");
            }
        }

        String resolve(String domain) {
            return resolve(
                Validation.normalizeDomain(domain),
                DNSRecordType.A,
                new HashSet<>(),
                0
            );
        }

        private String resolve(
            String domain,
            DNSRecordType type,
            Set<String> visited,
            int depth
        ) {
            if (depth > 10 || !visited.add(domain)) {
                throw new DNSException("CNAME loop or depth exceeded");
            }

            String key = domain + "|" + type;
            long now = System.currentTimeMillis();

            CacheValue cached = cache.get(key);

            if (cached != null && cached.expiresAt() > now) {
                return cached.value();
            }

            queries.incrementAndGet();

            DNSRecord record = records.get(key);

            if (record == null) {
                DNSRecord cname = records.get(
                    domain + "|" + DNSRecordType.CNAME
                );

                if (cname == null) {
                    throw new DNSException(
                        "DNS record not found: " + domain
                    );
                }

                String result = resolve(
                    cname.value(),
                    type,
                    visited,
                    depth + 1
                );

                cache.put(
                    key,
                    new CacheValue(
                        result,
                        now + cname.ttl() * 1000
                    )
                );

                return result;
            }

            cache.put(
                key,
                new CacheValue(
                    record.value(),
                    now + record.ttl() * 1000
                )
            );

            return record.value();
        }

        List<String> hierarchy(String domain) {
            String normalized = Validation.normalizeDomain(domain);

            String[] labels = normalized.split("\\.");

            Validation.require(
                labels.length >= 2,
                "Domain must contain TLD"
            );

            return List.of(
                ".",
                labels[labels.length - 1],
                labels[labels.length - 2] + "." +
                    labels[labels.length - 1],
                normalized
            );
        }

        long queryCount() {
            return queries.get();
        }

        void clearCache() {
            cache.clear();
        }
    }

    // ========================================================
    // CDN INFRASTRUCTURE SERVICE
    // ========================================================

    static class CDNService {

        private final Map<String, CDNNode> nodes =
            new ConcurrentHashMap<>();

        private final Set<String> unavailable =
            ConcurrentHashMap.newKeySet();

        void register(CDNNode node) {
            if (nodes.putIfAbsent(node.name(), node) != null) {
                throw new ValidationException("Duplicate CDN node");
            }
        }

        void updateState(String name, ServiceState state) {
            if (!nodes.containsKey(name)) {
                throw new NetworkException("Unknown CDN node");
            }

            if (state == ServiceState.UNAVAILABLE) {
                unavailable.add(name);
            } else {
                unavailable.remove(name);
            }
        }

        CDNNode select(String region, double bandwidth) {
            Validation.require(
                bandwidth > 0,
                "Invalid bandwidth"
            );

            return nodes.values().stream()
                .filter(node -> !unavailable.contains(node.name()))
                .filter(node -> node.capacityMbps() >= bandwidth)
                .min(
                    Comparator
                        .comparingInt(
                            (CDNNode node) ->
                                node.region().equalsIgnoreCase(region)
                                    ? 0 : 1
                        )
                        .thenComparingDouble(CDNNode::latencyMs)
                        .thenComparing(
                            Comparator.comparingDouble(
                                CDNNode::capacityMbps
                            ).reversed()
                        )
                )
                .orElseThrow(
                    () -> new NetworkException(
                        "No suitable CDN edge available"
                    )
                );
        }

        DeliveryResult deliver(
            CDNNode node,
            double sizeMB
        ) {
            Validation.require(
                sizeMB > 0,
                "Content size must be positive"
            );

            if (unavailable.contains(node.name())) {
                throw new NetworkException("CDN node unavailable");
            }

            double transferSeconds =
                sizeMB * 8.0 / node.capacityMbps();

            double totalSeconds =
                node.latencyMs() / 1000.0 + transferSeconds;

            return new DeliveryResult(
                node.name(),
                node.latencyMs(),
                transferSeconds,
                totalSeconds
            );
        }
    }

    // ========================================================
    // INTERNET REQUEST ORCHESTRATION
    // ========================================================

    static class InternetGateway {

        private final DNSService dns;
        private final BGPService bgp;
        private final CDNService cdn;

        private final AtomicLong requests = new AtomicLong();
        private final AtomicLong failures = new AtomicLong();

        InternetGateway(
            DNSService dns,
            BGPService bgp,
            CDNService cdn
        ) {
            this.dns = dns;
            this.bgp = bgp;
            this.cdn = cdn;
        }

        DeliveryResult process(InternetRequest request) {
            requests.incrementAndGet();

            try {
                // DNS translates the domain into an address.
                String destination = dns.resolve(request.domain());

                // BGP determines the network path.
                BGPRoute route = bgp.bestRoute(destination)
                    .orElseThrow(
                        () -> new RoutingException(
                            "No route to destination"
                        )
                    );

                // CDN determines the content delivery location.
                CDNNode node = cdn.select(
                    request.clientRegion(),
                    request.requiredBandwidthMbps()
                );

                DeliveryResult result = cdn.deliver(
                    node,
                    request.contentSizeMB()
                );

                System.out.println(
                    "Destination: " + destination
                );

                System.out.println(
                    "Selected route: " + route.prefix()
                );

                System.out.println(
                    "AS path: " + route.asPath()
                );

                return result;

            } catch (NetworkException error) {
                failures.incrementAndGet();
                throw error;
            }
        }

        Map<String, Long> metrics() {
            return Map.of(
                "requests", requests.get(),
                "failures", failures.get()
            );
        }
    }

    // ========================================================
    // ENTERPRISE MONITORING
    // ========================================================

    static class NetworkMonitor {

        private final List<String> events =
            new CopyOnWriteArrayList<>();

        void record(String event) {
            if (event == null || event.isBlank()) {
                throw new ValidationException("Invalid event");
            }

            events.add(
                System.currentTimeMillis() + " | " + event
            );
        }

        List<String> events() {
            return List.copyOf(events);
        }

        Map<String, Long> countByCategory() {
            return events.stream()
                .map(event -> event.substring(
                    event.indexOf("|") + 1
                ).trim())
                .collect(
                    Collectors.groupingBy(
                        value -> value.split(" ")[0],
                        Collectors.counting()
                    )
                );
        }
    }

    // ========================================================
    // EXECUTABLE VALIDATION
    // ========================================================

    static void runTests() {
        Prefix prefix = Prefix.parse("203.0.113.0/24");

        assert prefix.contains("203.0.113.10");
        assert !prefix.contains("203.0.114.10");

        DNSService dns = new DNSService();

        dns.addRecord(
            new DNSRecord(
                "test.example.com",
                DNSRecordType.A,
                "192.0.2.10",
                60
            )
        );

        assert dns.resolve("test.example.com")
            .equals("192.0.2.10");

        BGPService bgp = new BGPService(
            300,
            new BGPPolicy()
        );

        bgp.advertise(
            new BGPRoute(
                Prefix.parse("203.0.113.0/24"),
                200,
                List.of(200, 100, 400),
                150,
                20,
                RouteState.ACTIVE
            )
        );

        assert bgp.bestRoute("203.0.113.10").isPresent();

        try {
            bgp.advertise(
                new BGPRoute(
                    Prefix.parse("203.0.113.0/24"),
                    200,
                    List.of(200, 300),
                    100,
                    0,
                    RouteState.ACTIVE
                )
            );

            throw new AssertionError("AS loop should be rejected");

        } catch (RoutingException expected) {
            // Expected security validation.
        }

        try {
            dns.resolve("missing.example.com");
            throw new AssertionError("Missing DNS record should fail");

        } catch (DNSException expected) {
            // Expected.
        }

        try {
            Validation.validateIP("999.1.1.1", 4);
            throw new AssertionError("Invalid IP should fail");

        } catch (ValidationException expected) {
            // Expected.
        }

        System.out.println("All Java 17 tests passed.");
    }

    // ========================================================
    // MAIN ENTERPRISE SCENARIO
    // ========================================================

    public static void main(String[] args) {

        runTests();

        ISPService ispService = new ISPService();

        ispService.register(
            new AutonomousSystem(
                100,
                "Global Transit",
                ISPType.TIER_1,
                "US"
            )
        );

        ispService.register(
            new AutonomousSystem(
                200,
                "Regional ISP",
                ISPType.TIER_2,
                "IN"
            )
        );

        ispService.register(
            new AutonomousSystem(
                300,
                "Local Broadband",
                ISPType.TIER_3,
                "IN"
            )
        );

        ispService.register(
            new AutonomousSystem(
                400,
                "Content Network",
                ISPType.TIER_2,
                "US"
            )
        );

        ispService.connect(100, 200, Relationship.CUSTOMER);
        ispService.connect(200, 300, Relationship.CUSTOMER);
        ispService.connect(100, 400, Relationship.CUSTOMER);

        System.out.println("\nREGISTERED AUTONOMOUS SYSTEMS");

        ispService.allSystems().forEach(
            System.out::println
        );

        BGPService bgp = new BGPService(
            300,
            new BGPPolicy()
        );

        bgp.advertise(
            new BGPRoute(
                Prefix.parse("203.0.113.0/24"),
                200,
                List.of(200L, 100L, 400L),
                150,
                20,
                RouteState.ACTIVE
            )
        );

        DNSService dns = new DNSService();

        dns.addRecord(
            new DNSRecord(
                "www.example.com",
                DNSRecordType.A,
                "203.0.113.10",
                300
            )
        );

        dns.addRecord(
            new DNSRecord(
                "example.com",
                DNSRecordType.NS,
                "ns1.example.com",
                3600
            )
        );

        dns.addRecord(
            new DNSRecord(
                "cdn.example.com",
                DNSRecordType.CNAME,
                "www.example.com",
                120
            )
        );

        CDNService cdn = new CDNService();

        cdn.register(
            new CDNNode(
                "Mumbai-Edge",
                "India",
                "203.0.113.20",
                12,
                1000
            )
        );

        cdn.register(
            new CDNNode(
                "Singapore-Edge",
                "Singapore",
                "203.0.113.30",
                35,
                1500
            )
        );

        cdn.register(
            new CDNNode(
                "London-Edge",
                "UK",
                "203.0.113.40",
                120,
                2000
            )
        );

        InternetGateway gateway = new InternetGateway(
            dns,
            bgp,
            cdn
        );

        InternetRequest request = new InternetRequest(
            "www.example.com",
            "India",
            "192.0.2.25",
            25,
            100
        );

        System.out.println("\nINTERNET REQUEST");

        DeliveryResult result = gateway.process(request);

        System.out.println("Delivery: " + result);

        System.out.println("\nDNS hierarchy:");

        dns.hierarchy("www.example.com").forEach(
            System.out::println
        );

        // CDN failure and regional fallback.
        cdn.updateState(
            "Mumbai-Edge",
            ServiceState.UNAVAILABLE
        );

        System.out.println("\nCDN failover:");

        System.out.println(
            cdn.select("India", 100)
        );

        NetworkMonitor monitor = new NetworkMonitor();

        monitor.record("DNS resolution completed");
        monitor.record("BGP route selected");
        monitor.record("CDN delivery completed");

        System.out.println("\nMONITORING");

        monitor.events().forEach(System.out::println);

        System.out.println("\nMETRICS");
        System.out.println(gateway.metrics());

        System.out.println(
            "DNS queries: " + dns.queryCount()
        );
    }
}

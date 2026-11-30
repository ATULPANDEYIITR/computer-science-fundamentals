"use strict";

/*
 * Network Security Fundamentals
 * Event-driven security monitoring and policy evaluation.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library.
 */

const crypto = require("node:crypto");
const EventEmitter = require("node:events");
const net = require("node:net");
const assert = require("node:assert/strict");

const Action = Object.freeze({
    ALLOW: "ALLOW",
    DENY: "DENY"
});

const Threat = Object.freeze({
    PORT_SCAN: "PORT_SCAN",
    BRUTE_FORCE: "BRUTE_FORCE",
    UNAUTHORIZED_ACCESS: "UNAUTHORIZED_ACCESS",
    MALICIOUS_TRAFFIC: "MALICIOUS_TRAFFIC"
});

const VPNStatus = Object.freeze({
    CONNECTED: "CONNECTED",
    DISCONNECTED: "DISCONNECTED",
    BLOCKED: "BLOCKED"
});

class SecurityError extends Error {
    constructor(message) {
        super(message);
        this.name = "SecurityError";
    }
}

function validateIP(address) {
    if (net.isIP(address) === 0) {
        throw new SecurityError(`Invalid IP address: ${address}`);
    }
}

function validatePort(port) {
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
        throw new SecurityError("Invalid network port");
    }
}

function ipToBigInt(address) {
    validateIP(address);

    if (net.isIP(address) !== 4) {
        throw new SecurityError("This policy engine requires IPv4");
    }

    return address.split(".").reduce(
        (result, part) => (result << 8n) | BigInt(part),
        0n
    );
}

function networkMatches(address, cidr) {
    const [networkAddress, prefixText] = cidr.split("/");
    const prefix = Number(prefixText);

    if (
        !Number.isInteger(prefix) ||
        prefix < 0 ||
        prefix > 32
    ) {
        throw new SecurityError("Invalid CIDR prefix");
    }

    const addressValue = ipToBigInt(address);
    const networkValue = ipToBigInt(networkAddress);

    const mask = prefix === 0
        ? 0n
        : ((0xFFFFFFFFn << BigInt(32 - prefix)) & 0xFFFFFFFFn);

    return (addressValue & mask) === (networkValue & mask);
}

class FirewallRule {
    constructor({
        id,
        source,
        destination,
        protocol,
        port = null,
        action,
        enabled = true
    }) {
        if (!Number.isInteger(id) || id <= 0) {
            throw new SecurityError("Invalid rule identifier");
        }

        const [sourceAddress, sourcePrefix] = source.split("/");
        const [destinationAddress, destinationPrefix] =
            destination.split("/");

        networkMatches(sourceAddress, source);
        networkMatches(destinationAddress, destination);

        if (
            !["TCP", "UDP", "ICMP", "ANY"].includes(protocol)
        ) {
            throw new SecurityError("Unsupported protocol");
        }

        if (port !== null) {
            validatePort(port);
        }

        if (!Object.values(Action).includes(action)) {
            throw new SecurityError("Invalid firewall action");
        }

        this.id = id;
        this.source = source;
        this.destination = destination;
        this.protocol = protocol;
        this.port = port;
        this.action = action;
        this.enabled = enabled;
    }

    matches(packet) {
        return (
            this.enabled &&
            networkMatches(packet.source, this.source) &&
            networkMatches(packet.destination, this.destination) &&
            (
                this.protocol === "ANY" ||
                this.protocol === packet.protocol
            ) &&
            (
                this.port === null ||
                this.port === packet.port
            )
        );
    }
}

class Firewall {
    constructor(rules = []) {
        this.rules = [...rules].sort((a, b) => a.id - b.id);
        this.counters = new Map();
    }

    addRule(rule) {
        if (this.rules.some(existing => existing.id === rule.id)) {
            throw new SecurityError("Duplicate firewall rule");
        }

        this.rules.push(rule);
        this.rules.sort((a, b) => a.id - b.id);
    }

    evaluate(packet) {
        validateIP(packet.source);
        validateIP(packet.destination);

        if (!["TCP", "UDP", "ICMP"].includes(packet.protocol)) {
            throw new SecurityError("Invalid packet protocol");
        }

        if (packet.protocol === "ICMP" && packet.port !== null) {
            throw new SecurityError("ICMP does not use TCP/UDP ports");
        }

        if (packet.port !== null) {
            validatePort(packet.port);
        }

        for (const rule of this.rules) {
            if (rule.matches(packet)) {
                this.increment(rule.action);
                return rule.action;
            }
        }

        this.increment("DEFAULT_DENY");
        return Action.DENY;
    }

    increment(key) {
        this.counters.set(
            key,
            (this.counters.get(key) || 0) + 1
        );
    }
}

class AuthenticationService {
    constructor({
        minimumLength = 12,
        maximumAttempts = 5,
        requireMFA = true
    } = {}) {
        this.minimumLength = minimumLength;
        this.maximumAttempts = maximumAttempts;
        this.requireMFA = requireMFA;

        this.users = new Map();
        this.failures = new Map();
        this.locked = new Set();
    }

    async derivePassword(password, salt) {
        return new Promise((resolve, reject) => {
            crypto.scrypt(
                password,
                salt,
                64,
                { N: 16384, r: 8, p: 1 },
                (error, derivedKey) => {
                    if (error) reject(error);
                    else resolve(derivedKey);
                }
            );
        });
    }

    async register(username, password) {
        if (
            typeof username !== "string" ||
            username.length < 3 ||
            this.users.has(username)
        ) {
            throw new SecurityError("Invalid or duplicate username");
        }

        if (
            typeof password !== "string" ||
            password.length < this.minimumLength
        ) {
            throw new SecurityError("Password policy violation");
        }

        const salt = crypto.randomBytes(16);
        const passwordHash = await this.derivePassword(
            password,
            salt
        );

        this.users.set(username, {
            salt,
            passwordHash,
            mfaEnabled: false
        });
    }

    enableMFA(username) {
        const user = this.users.get(username);

        if (!user) {
            throw new SecurityError("Unknown account");
        }

        user.mfaEnabled = true;
    }

    async authenticate(username, password, mfaVerified = false) {
        if (this.locked.has(username)) {
            return false;
        }

        const user = this.users.get(username);

        if (!user) {
            return this.fail(username);
        }

        const candidate = await this.derivePassword(
            password,
            user.salt
        );

        const passwordValid = crypto.timingSafeEqual(
            candidate,
            user.passwordHash
        );

        const mfaValid = (
            !this.requireMFA ||
            (user.mfaEnabled && mfaVerified)
        );

        if (passwordValid && mfaValid) {
            this.failures.set(username, 0);
            return true;
        }

        return this.fail(username);
    }

    fail(username) {
        const count = (this.failures.get(username) || 0) + 1;

        this.failures.set(username, count);

        if (count >= this.maximumAttempts) {
            this.locked.add(username);
        }

        return false;
    }
}

class VPNService extends EventEmitter {
    constructor() {
        super();

        this.connections = new Map();

        this.approvedAlgorithms = new Set([
            "AES-256-GCM",
            "CHACHA20-POLY1305"
        ]);
    }

    connect({
        username,
        clientIP,
        gatewayIP,
        authenticated,
        encryption
    }) {
        validateIP(clientIP);
        validateIP(gatewayIP);

        let status = VPNStatus.BLOCKED;

        if (
            authenticated &&
            this.approvedAlgorithms.has(encryption)
        ) {
            status = VPNStatus.CONNECTED;
        }

        const connection = {
            username,
            clientIP,
            gatewayIP,
            encryption,
            status,
            connectedAt: Date.now()
        };

        this.connections.set(username, connection);

        this.emit("connection", connection);

        return connection;
    }

    disconnect(username) {
        const connection = this.connections.get(username);

        if (!connection) {
            return false;
        }

        connection.status = VPNStatus.DISCONNECTED;

        this.emit("disconnection", connection);

        return true;
    }
}

class ThreatMonitor extends EventEmitter {
    constructor({
        scanThreshold = 10,
        loginThreshold = 5,
        windowMs = 60000
    } = {}) {
        super();

        this.scanThreshold = scanThreshold;
        this.loginThreshold = loginThreshold;
        this.windowMs = windowMs;

        this.portAttempts = new Map();
        this.loginAttempts = new Map();
        this.blockedIPs = new Set();
        this.events = [];
    }

    record(map, address, threshold, type) {
        validateIP(address);

        if (this.blockedIPs.has(address)) {
            return;
        }

        const now = Date.now();

        const previous = (map.get(address) || [])
            .filter(timestamp => now - timestamp < this.windowMs);

        previous.push(now);
        map.set(address, previous);

        if (previous.length >= threshold) {
            this.blockedIPs.add(address);

            const event = Object.freeze({
                source: address,
                type,
                timestamp: new Date().toISOString(),
                severity: type === Threat.BRUTE_FORCE
                    ? "CRITICAL"
                    : "HIGH"
            });

            this.events.push(event);
            this.emit("threat", event);
        }
    }

    recordPortAttempt(address) {
        this.record(
            this.portAttempts,
            address,
            this.scanThreshold,
            Threat.PORT_SCAN
        );
    }

    recordFailedLogin(address) {
        this.record(
            this.loginAttempts,
            address,
            this.loginThreshold,
            Threat.BRUTE_FORCE
        );
    }
}

class SecurityApplication extends EventEmitter {
    constructor() {
        super();

        this.firewall = new Firewall([
            new FirewallRule({
                id: 1,
                source: "10.0.0.0/8",
                destination: "10.0.0.0/8",
                protocol: "TCP",
                port: 443,
                action: Action.ALLOW
            }),
            new FirewallRule({
                id: 2,
                source: "0.0.0.0/0",
                destination: "10.0.0.0/8",
                protocol: "ANY",
                action: Action.DENY
            })
        ]);

        this.authentication = new AuthenticationService();
        this.vpn = new VPNService();
        this.monitor = new ThreatMonitor();

        this.monitor.on("threat", event => {
            this.emit("security-alert", event);
        });

        this.vpn.on("connection", connection => {
            this.emit("vpn-event", connection);
        });
    }

    inspect(packet) {
        if (this.monitor.blockedIPs.has(packet.source)) {
            return Action.DENY;
        }

        return this.firewall.evaluate(packet);
    }

    report() {
        return {
            firewall: Object.fromEntries(this.firewall.counters),
            blockedIPs: [...this.monitor.blockedIPs],
            threats: this.monitor.events,
            vpn: [...this.vpn.connections.values()],
            lockedAccounts: [...this.authentication.locked]
        };
    }
}

async function main() {
    const app = new SecurityApplication();

    console.log("NETWORK SECURITY FUNDAMENTALS");
    console.log("================================");

    app.on("security-alert", event => {
        console.log("SECURITY ALERT:", event.type, event.source);
    });

    app.on("vpn-event", connection => {
        console.log(
            "VPN EVENT:",
            connection.username,
            connection.status
        );
    });

    // Authentication
    await app.authentication.register(
        "network_admin",
        "EnterpriseSecure!2026"
    );

    app.authentication.enableMFA("network_admin");

    const authenticated = await app.authentication.authenticate(
        "network_admin",
        "EnterpriseSecure!2026",
        true
    );

    assert.equal(authenticated, true);

    // VPN connection
    const vpn = app.vpn.connect({
        username: "network_admin",
        clientIP: "10.10.1.20",
        gatewayIP: "10.10.1.1",
        authenticated,
        encryption: "AES-256-GCM"
    });

    assert.equal(vpn.status, VPNStatus.CONNECTED);

    // Firewall
    const packet = {
        source: "10.10.1.20",
        destination: "10.10.2.10",
        protocol: "TCP",
        port: 443
    };

    assert.equal(app.inspect(packet), Action.ALLOW);

    const unauthorizedPacket = {
        source: "203.0.113.10",
        destination: "10.10.2.10",
        protocol: "TCP",
        port: 22
    };

    assert.equal(
        app.inspect(unauthorizedPacket),
        Action.DENY
    );

    // Threat monitoring
    for (let i = 0; i < 12; i++) {
        app.monitor.recordPortAttempt("198.51.100.50");
    }

    assert.equal(
        app.monitor.blockedIPs.has("198.51.100.50"),
        true
    );

    // Cryptographic integrity
    const key = crypto.randomBytes(32);
    const message = "Network configuration";

    const signature = crypto
        .createHmac("sha256", key)
        .update(message)
        .digest("hex");

    const verification = crypto
        .createHmac("sha256", key)
        .update(message)
        .digest("hex");

    assert.equal(
        crypto.timingSafeEqual(
            Buffer.from(signature, "hex"),
            Buffer.from(verification, "hex")
        ),
        true
    );

    // HMAC verifies integrity, not confidentiality.
    console.log("HMAC integrity verification: PASSED");

    // Invalid input
    assert.throws(
        () => validateIP("300.300.300.300"),
        SecurityError
    );

    console.log("\nSECURITY REPORT");
    console.log(JSON.stringify(app.report(), null, 2));

    app.vpn.disconnect("network_admin");

    console.log("\nAll security tests passed.");
}

main().catch(error => {
    console.error("Security system failure:", error.message);
    process.exitCode = 1;
});

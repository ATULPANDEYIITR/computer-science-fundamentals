"use strict";

/*
 * Internet Architecture Event-Driven Simulator
 * Node.js 18+
 *
 * Models:
 * - ISP relationships
 * - Autonomous systems
 * - BGP route advertisements and withdrawals
 * - Longest-prefix matching and path selection
 * - DNS resolution and TTL caching
 * - CDN edge selection and failover
 * - Asynchronous internet request processing
 */

const { EventEmitter } = require("node:events");
const net = require("node:net");
const assert = require("node:assert/strict");


class NetworkError extends Error {}
class ValidationError extends NetworkError {}
class RoutingError extends NetworkError {}
class DNSResolutionError extends NetworkError {}


const ISP_TYPES = Object.freeze({
    TIER_1: "TIER_1",
    TIER_2: "TIER_2",
    TIER_3: "TIER_3"
});

const RELATIONSHIPS = Object.freeze({
    CUSTOMER: "CUSTOMER",
    PROVIDER: "PROVIDER",
    PEER: "PEER"
});

const ROUTE_STATES = Object.freeze({
    ACTIVE: "ACTIVE",
    WITHDRAWN: "WITHDRAWN"
});


function validateASN(asn) {
    if (!Number.isInteger(asn) || asn < 1 || asn > 4294967295) {
        throw new ValidationError("Invalid autonomous system number");
    }
}


function normalizeDomain(domain) {
    if (typeof domain !== "string") {
        throw new ValidationError("Domain must be a string");
    }

    const normalized = domain.trim().toLowerCase().replace(/\.$/, "");

    if (!normalized || normalized.length > 253) {
        throw new ValidationError("Invalid domain length");
    }

    const labels = normalized.split(".");

    for (const label of labels) {
        if (
            label.length > 63 ||
            !/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/.test(label)
        ) {
            throw new ValidationError(`Invalid DNS label: ${label}`);
        }
    }

    return normalized;
}


// ============================================================
// AUTONOMOUS SYSTEM
// ============================================================

class AutonomousSystem {
    constructor(asn, name, type, country) {
        validateASN(asn);

        if (!name.trim()) {
            throw new ValidationError("AS name is required");
        }

        if (!Object.values(ISP_TYPES).includes(type)) {
            throw new ValidationError("Invalid ISP classification");
        }

        this.asn = asn;
        this.name = name;
        this.type = type;
        this.country = country;

        this.customers = new Set();
        this.providers = new Set();
        this.peers = new Set();
    }

    connect(other, relationship) {
        if (!(other instanceof AutonomousSystem)) {
            throw new ValidationError("Invalid AS object");
        }

        if (other.asn === this.asn) {
            throw new ValidationError("Self-connections are prohibited");
        }

        switch (relationship) {
            case RELATIONSHIPS.CUSTOMER:
                this.customers.add(other.asn);
                other.providers.add(this.asn);
                break;

            case RELATIONSHIPS.PROVIDER:
                this.providers.add(other.asn);
                other.customers.add(this.asn);
                break;

            case RELATIONSHIPS.PEER:
                this.peers.add(other.asn);
                other.peers.add(this.asn);
                break;

            default:
                throw new ValidationError("Unknown relationship");
        }
    }
}


// ============================================================
// BGP ROUTING
// ============================================================

class BGPRoute {
    constructor({
        prefix,
        nextHop,
        asPath,
        localPreference = 100,
        med = 0,
        state = ROUTE_STATES.ACTIVE
    }) {
        this.prefix = prefix;
        this.nextHop = nextHop;
        this.asPath = [...asPath];
        this.localPreference = localPreference;
        this.med = med;
        this.state = state;

        validateASN(nextHop);

        if (
            !Number.isInteger(localPreference) ||
            localPreference < 0 ||
            !Number.isInteger(med) ||
            med < 0
        ) {
            throw new ValidationError("Invalid BGP attributes");
        }

        if (!this.asPath.every(
            asn => Number.isInteger(asn) && asn > 0 && asn <= 4294967295
        )) {
            throw new ValidationError("Invalid AS path");
        }

        if (this.asPath.includes(nextHop) && this.asPath.length > 0) {
            throw new RoutingError("Invalid route path");
        }
    }
}


function ipv4ToInteger(ip) {
    if (net.isIP(ip) !== 4) {
        throw new ValidationError("Expected IPv4 address");
    }

    return ip.split(".").reduce(
        (result, octet) => ((result * 256) + Number(octet)) >>> 0,
        0
    );
}


function parsePrefix(prefix) {
    const parts = prefix.split("/");

    if (parts.length !== 2) {
        throw new ValidationError("Invalid CIDR prefix");
    }

    const ip = parts[0];
    const length = Number(parts[1]);

    if (net.isIP(ip) !== 4 || !Number.isInteger(length) ||
        length < 0 || length > 32) {
        throw new ValidationError("Invalid IPv4 prefix");
    }

    const mask = length === 0
        ? 0
        : (0xFFFFFFFF << (32 - length)) >>> 0;

    return {
        length,
        network: (ipv4ToInteger(ip) & mask) >>> 0
    };
}


function contains(prefix, ip) {
    const parsed = parsePrefix(prefix);
    const address = ipv4ToInteger(ip);

    const mask = parsed.length === 0
        ? 0
        : (0xFFFFFFFF << (32 - parsed.length)) >>> 0;

    return ((address & mask) >>> 0) === parsed.network;
}


class BGPTable extends EventEmitter {
    constructor(asn) {
        super();
        validateASN(asn);

        this.asn = asn;
        this.routes = new Map();
    }

    advertise(route) {
        if (!(route instanceof BGPRoute)) {
            throw new ValidationError("Expected BGPRoute");
        }

        if (route.asPath.includes(this.asn)) {
            throw new RoutingError("AS path loop detected");
        }

        const installed = new BGPRoute({
            prefix: route.prefix,
            nextHop: route.nextHop,
            asPath: [this.asn, ...route.asPath],
            localPreference: route.localPreference,
            med: route.med
        });

        const existing = this.routes.get(installed.prefix) || [];

        const filtered = existing.filter(
            item => item.nextHop !== installed.nextHop
        );

        filtered.push(installed);

        this.routes.set(installed.prefix, filtered);

        this.emit("route:advertised", installed);

        return installed;
    }

    withdraw(prefix, nextHop) {
        const existing = this.routes.get(prefix);

        if (!existing) {
            throw new RoutingError("Prefix not found");
        }

        const updated = existing.filter(
            route => route.nextHop !== nextHop
        );

        if (updated.length === existing.length) {
            throw new RoutingError("Route not found");
        }

        if (updated.length === 0) {
            this.routes.delete(prefix);
        } else {
            this.routes.set(prefix, updated);
        }

        this.emit("route:withdrawn", { prefix, nextHop });
    }

    bestRoute(ip) {
        if (net.isIP(ip) !== 4) {
            throw new ValidationError("IPv4 routing required");
        }

        const candidates = [];

        for (const [prefix, routes] of this.routes) {
            if (contains(prefix, ip)) {
                candidates.push(...routes);
            }
        }

        if (candidates.length === 0) {
            return null;
        }

        // Longest-prefix matching.
        const longest = Math.max(
            ...candidates.map(route => parsePrefix(route.prefix).length)
        );

        const matching = candidates.filter(
            route => parsePrefix(route.prefix).length === longest
        );

        // Simplified BGP path selection.
        matching.sort((a, b) =>
            b.localPreference - a.localPreference ||
            a.asPath.length - b.asPath.length ||
            a.med - b.med ||
            a.nextHop - b.nextHop
        );

        return matching[0];
    }
}


// ============================================================
// DNS RESOLUTION WITH TTL CACHE
// ============================================================

class DNSService {
    constructor() {
        this.records = new Map();
        this.cache = new Map();
        this.queryCount = 0;
    }

    addRecord(name, type, value, ttl = 300) {
        name = normalizeDomain(name);

        if (!Number.isInteger(ttl) || ttl < 0) {
            throw new ValidationError("Invalid DNS TTL");
        }

        if (!["A", "AAAA", "CNAME", "NS", "MX", "TXT"].includes(type)) {
            throw new ValidationError("Unsupported DNS record type");
        }

        if (type === "A" && net.isIP(value) !== 4) {
            throw new ValidationError("Invalid IPv4 record");
        }

        if (type === "AAAA" && net.isIP(value) !== 6) {
            throw new ValidationError("Invalid IPv6 record");
        }

        if (type === "CNAME" || type === "NS") {
            value = normalizeDomain(value);
        }

        if (type === "CNAME" && [...this.records.keys()].some(
            key => key.startsWith(`${name}|`)
        )) {
            throw new ValidationError("CNAME cannot coexist with other records");
        }

        const cnameKey = `${name}|CNAME`;

        if (type !== "CNAME" && this.records.has(cnameKey)) {
            throw new ValidationError("Conflicting CNAME record");
        }

        const key = `${name}|${type}`;

        if (this.records.has(key)) {
            throw new ValidationError("Duplicate DNS record");
        }

        this.records.set(key, { name, type, value, ttl });
    }

    async resolve(name, type = "A", depth = 0, visited = new Set()) {
        name = normalizeDomain(name);

        if (depth > 10 || visited.has(name)) {
            throw new DNSResolutionError("CNAME loop or depth exceeded");
        }

        const key = `${name}|${type}`;
        const now = Date.now();

        const cached = this.cache.get(key);

        if (cached && cached.expiresAt > now) {
            return cached.value;
        }

        this.queryCount++;

        // Simulates asynchronous authoritative DNS communication.
        await Promise.resolve();

        const record = this.records.get(key);

        if (record) {
            this.cache.set(key, {
                value: record.value,
                expiresAt: now + record.ttl * 1000
            });

            return record.value;
        }

        const cname = this.records.get(`${name}|CNAME`);

        if (cname) {
            const nextVisited = new Set(visited);
            nextVisited.add(name);

            const value = await this.resolve(
                cname.value,
                type,
                depth + 1,
                nextVisited
            );

            this.cache.set(key, {
                value,
                expiresAt: now + cname.ttl * 1000
            });

            return value;
        }

        throw new DNSResolutionError(`No ${type} record for ${name}`);
    }

    clearCache() {
        this.cache.clear();
    }

    getHierarchy(domain) {
        const labels = normalizeDomain(domain).split(".");

        return [
            ".",
            labels.at(-1),
            labels.slice(-2).join("."),
            labels.join(".")
        ];
    }
}


// ============================================================
// CDN EDGE MANAGEMENT
// ============================================================

class CDNManager extends EventEmitter {
    constructor() {
        super();
        this.nodes = new Map();
    }

    register(node) {
        if (
            !node.name ||
            !node.region ||
            net.isIP(node.ip) !== 4 ||
            !Number.isFinite(node.latency) ||
            node.latency < 0 ||
            !Number.isFinite(node.capacity) ||
            node.capacity <= 0
        ) {
            throw new ValidationError("Invalid CDN node");
        }

        if (this.nodes.has(node.name)) {
            throw new ValidationError("Duplicate CDN node");
        }

        this.nodes.set(node.name, {
            ...node,
            available: true
        });
    }

    setAvailability(name, available) {
        const node = this.nodes.get(name);

        if (!node) {
            throw new NetworkError("CDN node not found");
        }

        node.available = Boolean(available);

        this.emit("node:availability", {
            name,
            available: node.available
        });
    }

    select(region, bandwidth = 1) {
        if (!Number.isFinite(bandwidth) || bandwidth <= 0) {
            throw new ValidationError("Invalid bandwidth");
        }

        const candidates = [...this.nodes.values()].filter(
            node => node.available && node.capacity >= bandwidth
        );

        if (candidates.length === 0) {
            throw new NetworkError("All suitable CDN nodes unavailable");
        }

        candidates.sort((a, b) =>
            Number(b.region.toLowerCase() === region.toLowerCase()) -
            Number(a.region.toLowerCase() === region.toLowerCase()) ||
            a.latency - b.latency ||
            b.capacity - a.capacity
        );

        return candidates[0];
    }

    deliver(node, sizeMB) {
        if (!Number.isFinite(sizeMB) || sizeMB <= 0) {
            throw new ValidationError("Invalid content size");
        }

        if (!node.available) {
            throw new NetworkError("Selected edge is unavailable");
        }

        const transferTime = (sizeMB * 8) / node.capacity;

        return {
            edge: node.name,
            latencyMs: node.latency,
            transferSeconds: transferTime,
            totalSeconds: node.latency / 1000 + transferTime
        };
    }
}


// ============================================================
// ASYNCHRONOUS INTERNET SERVICE
// ============================================================

class InternetService extends EventEmitter {
    constructor(dns, bgp, cdn) {
        super();

        this.dns = dns;
        this.bgp = bgp;
        this.cdn = cdn;

        this.requestCount = 0;
        this.failureCount = 0;
    }

    async fetch({
        domain,
        clientIP,
        region,
        bandwidth = 10,
        sizeMB = 20
    }) {
        this.requestCount++;

        try {
            const destination = await this.dns.resolve(domain);

            const route = this.bgp.bestRoute(destination);

            if (!route) {
                throw new RoutingError("No BGP route available");
            }

            const edge = this.cdn.select(region, bandwidth);

            const delivery = this.cdn.deliver(edge, sizeMB);

            const result = {
                requestId: this.requestCount,
                clientIP,
                domain,
                destination,
                route: {
                    prefix: route.prefix,
                    asPath: route.asPath,
                    nextHop: route.nextHop
                },
                delivery
            };

            this.emit("request:completed", result);

            return result;

        } catch (error) {
            this.failureCount++;

            this.emit("request:failed", {
                domain,
                error: error.message
            });

            throw error;
        }
    }

    metrics() {
        return {
            requests: this.requestCount,
            failures: this.failureCount,
            successRate: this.requestCount === 0
                ? 0
                : (this.requestCount - this.failureCount) /
                  this.requestCount
        };
    }
}


// ============================================================
// EXECUTABLE SCENARIO
// ============================================================

async function main() {
    const globalISP = new AutonomousSystem(
        100, "Global Transit", ISP_TYPES.TIER_1, "US"
    );

    const regionalISP = new AutonomousSystem(
        200, "Regional ISP", ISP_TYPES.TIER_2, "IN"
    );

    const localISP = new AutonomousSystem(
        300, "Local Broadband", ISP_TYPES.TIER_3, "IN"
    );

    regionalISP.connect(globalISP, RELATIONSHIPS.PROVIDER);
    localISP.connect(regionalISP, RELATIONSHIPS.PROVIDER);

    const bgp = new BGPTable(300);

    bgp.on("route:advertised", route => {
        console.log("BGP route installed:", route.prefix);
    });

    bgp.advertise(new BGPRoute({
        prefix: "203.0.113.0/24",
        nextHop: 200,
        asPath: [200, 100, 400],
        localPreference: 150,
        med: 20
    }));

    const dns = new DNSService();

    dns.addRecord(
        "www.example.com", "A", "203.0.113.10", 300
    );

    dns.addRecord(
        "example.com", "NS", "ns1.example.com", 3600
    );

    dns.addRecord(
        "cdn.example.com", "CNAME", "www.example.com", 120
    );

    const cdn = new CDNManager();

    cdn.register({
        name: "Mumbai-Edge",
        region: "India",
        ip: "203.0.113.20",
        capacity: 1000,
        latency: 12
    });

    cdn.register({
        name: "Singapore-Edge",
        region: "Singapore",
        ip: "203.0.113.30",
        capacity: 1500,
        latency: 35
    });

    cdn.register({
        name: "London-Edge",
        region: "UK",
        ip: "203.0.113.40",
        capacity: 2000,
        latency: 110
    });

    cdn.on("node:availability", event => {
        console.log("CDN state changed:", event);
    });

    const service = new InternetService(dns, bgp, cdn);

    service.on("request:completed", result => {
        console.log("Request completed:", result.domain);
    });

    const result = await service.fetch({
        domain: "www.example.com",
        clientIP: "192.0.2.25",
        region: "India",
        bandwidth: 100,
        sizeMB: 25
    });

    console.log("\nINTERNET REQUEST RESULT");
    console.log(JSON.stringify(result, null, 2));

    console.log("\nDNS hierarchy:");
    console.log(dns.getHierarchy("www.example.com"));

    // Demonstrate CDN failure and automatic selection of another edge.
    cdn.setAvailability("Mumbai-Edge", false);

    const fallback = cdn.select("India", 100);

    console.log("\nFallback CDN:", fallback.name);

    // Verify longest-prefix routing.
    bgp.advertise(new BGPRoute({
        prefix: "203.0.113.0/25",
        nextHop: 200,
        asPath: [200, 100, 500],
        localPreference: 100
    }));

    assert.equal(
        bgp.bestRoute("203.0.113.10").prefix,
        "203.0.113.0/25"
    );

    assert.equal(
        await dns.resolve("cdn.example.com"),
        "203.0.113.10"
    );

    try {
        await dns.resolve("missing.example.com");
        throw new Error("Expected DNS failure");
    } catch (error) {
        assert.ok(error instanceof DNSResolutionError);
    }

    console.log("\nMETRICS");
    console.log(service.metrics());
    console.log("DNS authoritative queries:", dns.queryCount);
}


main().catch(error => {
    console.error("Simulation failed:", error.message);
    process.exitCode = 1;
});

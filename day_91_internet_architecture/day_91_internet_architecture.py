#!/usr/bin/env python3
"""
Internet Architecture Simulator
Topics:
- Internet Service Providers (ISPs)
- Autonomous Systems (AS)
- Border Gateway Protocol (BGP)
- Content Delivery Networks (CDNs)
- Domain Name System (DNS) hierarchy

Python 3.10+
Standard-library only.
"""

from __future__ import annotations

import ipaddress
import logging
import random
import time
from dataclasses import dataclass, field
from enum import Enum
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

logger = logging.getLogger("internet_architecture")


# ============================================================
# ENUMERATIONS
# ============================================================

class ISPType(Enum):
    TIER_1 = "Tier 1"
    TIER_2 = "Tier 2"
    TIER_3 = "Tier 3"


class Relationship(Enum):
    CUSTOMER = "customer"
    PROVIDER = "provider"
    PEER = "peer"


class DNSRecordType(Enum):
    A = "A"
    AAAA = "AAAA"
    CNAME = "CNAME"
    NS = "NS"
    MX = "MX"
    TXT = "TXT"


class RouteState(Enum):
    ACTIVE = "active"
    WITHDRAWN = "withdrawn"
    INVALID = "invalid"


# ============================================================
# EXCEPTIONS
# ============================================================

class NetworkError(Exception):
    pass


class ValidationError(NetworkError):
    pass


class RoutingError(NetworkError):
    pass


class DNSResolutionError(NetworkError):
    pass


# ============================================================
# DOMAIN MODELS
# ============================================================

@dataclass
class AutonomousSystem:
    asn: int
    name: str
    isp_type: ISPType
    country: str

    def __post_init__(self):
        if not 1 <= self.asn <= 4294967295:
            raise ValidationError("Invalid 32-bit ASN")

        if not self.name.strip():
            raise ValidationError("AS name cannot be empty")


@dataclass
class BGPRoute:
    prefix: str
    next_hop: int
    as_path: list[int]
    local_preference: int = 100
    med: int = 0
    state: RouteState = RouteState.ACTIVE
    origin: str = "IGP"

    def __post_init__(self):
        network = ipaddress.ip_network(self.prefix, strict=False)
        self.prefix = str(network)

        if self.next_hop <= 0:
            raise ValidationError("Invalid next-hop ASN")

        if any(asn <= 0 for asn in self.as_path):
            raise ValidationError("Invalid ASN in AS path")

        if self.local_preference < 0 or self.med < 0:
            raise ValidationError("Negative BGP attribute")


@dataclass
class ISP:
    autonomous_system: AutonomousSystem
    customers: set[int] = field(default_factory=set)
    providers: set[int] = field(default_factory=set)
    peers: set[int] = field(default_factory=set)

    def connect(self, other: ISP, relationship: Relationship):
        other_asn = other.autonomous_system.asn

        if other_asn == self.autonomous_system.asn:
            raise ValidationError("An AS cannot connect to itself")

        if relationship == Relationship.CUSTOMER:
            self.customers.add(other_asn)
            other.providers.add(self.autonomous_system.asn)

        elif relationship == Relationship.PROVIDER:
            self.providers.add(other_asn)
            other.customers.add(self.autonomous_system.asn)

        elif relationship == Relationship.PEER:
            self.peers.add(other_asn)
            other.peers.add(self.autonomous_system.asn)


@dataclass
class DNSRecord:
    name: str
    record_type: DNSRecordType
    value: str
    ttl: int = 300

    def __post_init__(self):
        self.name = normalize_domain(self.name)

        if self.ttl < 0:
            raise ValidationError("DNS TTL cannot be negative")

        if self.record_type == DNSRecordType.A:
            ipaddress.IPv4Address(self.value)

        elif self.record_type == DNSRecordType.AAAA:
            ipaddress.IPv6Address(self.value)

        elif self.record_type in (DNSRecordType.CNAME, DNSRecordType.NS):
            self.value = normalize_domain(self.value)


@dataclass
class CacheEntry:
    value: str
    expires_at: float


@dataclass
class CDNNode:
    name: str
    location: str
    ip_address: str
    capacity_mbps: float
    latency_ms: float
    available: bool = True

    def __post_init__(self):
        ipaddress.ip_address(self.ip_address)

        if self.capacity_mbps <= 0 or self.latency_ms < 0:
            raise ValidationError("Invalid CDN node characteristics")


# ============================================================
# DOMAIN UTILITIES
# ============================================================

def normalize_domain(domain: str) -> str:
    domain = domain.strip().lower().rstrip(".")

    if not domain or len(domain) > 253:
        raise ValidationError("Invalid domain length")

    labels = domain.split(".")

    for label in labels:
        if (
            not label
            or len(label) > 63
            or label.startswith("-")
            or label.endswith("-")
            or not all(c.isalnum() or c == "-" for c in label)
        ):
            raise ValidationError(f"Invalid DNS label: {label}")

    return domain


# ============================================================
# ISP AND AUTONOMOUS SYSTEM NETWORK
# ============================================================

class InternetNetwork:

    def __init__(self):
        self.isps: dict[int, ISP] = {}
        self.routes: dict[int, list[BGPRoute]] = {}

    def add_isp(self, isp: ISP):
        asn = isp.autonomous_system.asn

        if asn in self.isps:
            raise ValidationError(f"Duplicate ASN: {asn}")

        self.isps[asn] = isp
        self.routes[asn] = []

    def connect(self, asn1: int, asn2: int, relationship: Relationship):
        if asn1 not in self.isps or asn2 not in self.isps:
            raise NetworkError("Unknown autonomous system")

        self.isps[asn1].connect(self.isps[asn2], relationship)

    def advertise_route(self, asn: int, route: BGPRoute):
        if asn not in self.isps:
            raise NetworkError("Origin AS does not exist")

        if asn in route.as_path:
            raise RoutingError("AS path loop detected")

        route.as_path = [asn] + route.as_path
        route.next_hop = asn

        self.routes[asn].append(route)

    def withdraw_route(self, asn: int, prefix: str):
        prefix = str(ipaddress.ip_network(prefix, strict=False))

        if asn not in self.routes:
            raise NetworkError("Unknown AS")

        updated = False

        for route in self.routes[asn]:
            if route.prefix == prefix and route.state == RouteState.ACTIVE:
                route.state = RouteState.WITHDRAWN
                updated = True

        if not updated:
            raise RoutingError("No active route to withdraw")

    def exportable(self, source_as: int, destination_as: int) -> bool:
        """
        Simplified valley-free routing policy.

        Customer routes can be exported to all neighbors.
        Provider and peer routes are exported only to customers.
        """

        source = self.isps[source_as]

        if destination_as in source.customers:
            return True

        for route in self.routes[source_as]:
            if route.state != RouteState.ACTIVE:
                continue

            origin = route.as_path[0]

            if destination_as in source.providers | source.peers:
                if origin in source.customers:
                    return True

        return False

    @staticmethod
    def route_score(route: BGPRoute):
        """
        Simplified BGP decision policy:
        1. Highest local preference.
        2. Shortest AS path.
        3. Lowest origin MED.
        4. Lowest next-hop ASN as deterministic tie-breaker.
        """

        return (
            -route.local_preference,
            len(route.as_path),
            route.med,
            route.next_hop
        )

    def best_route(self, asn: int, destination_ip: str) -> Optional[BGPRoute]:
        if asn not in self.routes:
            raise NetworkError("Unknown AS")

        address = ipaddress.ip_address(destination_ip)
        candidates = []

        for route in self.routes[asn]:
            if route.state != RouteState.ACTIVE:
                continue

            network = ipaddress.ip_network(route.prefix)

            if address.version == network.version and address in network:
                candidates.append(route)

        if not candidates:
            return None

        # Longest-prefix matching precedes BGP path selection.
        longest_prefix = max(
            ipaddress.ip_network(route.prefix).prefixlen
            for route in candidates
        )

        candidates = [
            route for route in candidates
            if ipaddress.ip_network(route.prefix).prefixlen == longest_prefix
        ]

        return min(candidates, key=self.route_score)

    def routing_table(self, asn: int):
        return [
            route
            for route in self.routes.get(asn, [])
            if route.state == RouteState.ACTIVE
        ]


# ============================================================
# DNS HIERARCHY AND RESOLUTION
# ============================================================

class DNSResolver:

    def __init__(self):
        self.records: dict[tuple[str, DNSRecordType], DNSRecord] = {}
        self.cache: dict[tuple[str, DNSRecordType], CacheEntry] = {}
        self.query_count = 0

    def add_record(self, record: DNSRecord):
        key = (record.name, record.record_type)

        if key in self.records:
            raise ValidationError(f"Duplicate DNS record: {key}")

        if record.record_type == DNSRecordType.CNAME:
            if any(
                name == record.name
                for name, _ in self.records
                if name == record.name
            ):
                raise ValidationError("CNAME cannot coexist with other records")

            if any(
                name == record.name
                for name, _ in self.records
                if name == record.name
            ):
                raise ValidationError("Conflicting DNS records")

        elif (record.name, DNSRecordType.CNAME) in self.records:
            raise ValidationError("CNAME cannot coexist with other records")

        self.records[key] = record

    def resolve(
        self,
        domain: str,
        record_type: DNSRecordType = DNSRecordType.A,
        depth: int = 0
    ) -> str:

        domain = normalize_domain(domain)

        if depth > 10:
            raise DNSResolutionError("CNAME chain exceeds maximum depth")

        key = (domain, record_type)
        now = time.monotonic()

        cached = self.cache.get(key)

        if cached and cached.expires_at > now:
            return cached.value

        self.query_count += 1

        record = self.records.get(key)

        if record is None:
            cname = self.records.get(
                (domain, DNSRecordType.CNAME)
            )

            if cname:
                result = self.resolve(
                    cname.value,
                    record_type,
                    depth + 1
                )

                self.cache[key] = CacheEntry(
                    result,
                    now + cname.ttl
                )

                return result

            raise DNSResolutionError(
                f"No {record_type.value} record for {domain}"
            )

        self.cache[key] = CacheEntry(
            record.value,
            now + record.ttl
        )

        return record.value

    def clear_cache(self):
        self.cache.clear()

    def hierarchy(self, domain: str) -> list[str]:
        domain = normalize_domain(domain)
        labels = domain.split(".")

        if len(labels) < 2:
            raise ValidationError("Domain must contain a TLD")

        return [
            ".",
            labels[-1],
            ".".join(labels[-2:]),
            domain
        ]


# ============================================================
# CDN SELECTION AND CONTENT DELIVERY
# ============================================================

class CDN:

    def __init__(self):
        self.nodes: list[CDNNode] = []

    def add_node(self, node: CDNNode):
        if any(existing.name == node.name for existing in self.nodes):
            raise ValidationError("Duplicate CDN node")

        self.nodes.append(node)

    def select_node(
        self,
        region: str,
        required_bandwidth_mbps: float = 1.0
    ) -> CDNNode:

        if required_bandwidth_mbps <= 0:
            raise ValidationError("Bandwidth requirement must be positive")

        candidates = [
            node for node in self.nodes
            if node.available
            and node.capacity_mbps >= required_bandwidth_mbps
        ]

        if not candidates:
            raise NetworkError("No available CDN node")

        # Regional preference followed by latency.
        candidates.sort(
            key=lambda node: (
                node.location.lower() != region.lower(),
                node.latency_ms,
                -node.capacity_mbps
            )
        )

        return candidates[0]

    def simulate_delivery(
        self,
        node: CDNNode,
        content_size_mb: float
    ) -> dict:

        if content_size_mb <= 0:
            raise ValidationError("Content size must be positive")

        if not node.available:
            raise NetworkError("CDN node is unavailable")

        # Mbps to MB/s conversion.
        transfer_seconds = (
            content_size_mb * 8
        ) / node.capacity_mbps

        total_seconds = (
            node.latency_ms / 1000
        ) + transfer_seconds

        return {
            "node": node.name,
            "latency_ms": node.latency_ms,
            "transfer_seconds": round(transfer_seconds, 3),
            "total_seconds": round(total_seconds, 3)
        }


# ============================================================
# INTERNET REQUEST SIMULATION
# ============================================================

class InternetSimulator:

    def __init__(
        self,
        network: InternetNetwork,
        dns: DNSResolver,
        cdn: CDN
    ):
        self.network = network
        self.dns = dns
        self.cdn = cdn

    def request(
        self,
        domain: str,
        client_asn: int,
        region: str,
        content_size_mb: float = 10.0
    ) -> dict:

        if client_asn not in self.network.isps:
            raise NetworkError("Unknown client ISP")

        # Step 1: DNS resolution.
        destination_ip = self.dns.resolve(domain)

        # Step 2: BGP route selection.
        route = self.network.best_route(
            client_asn,
            destination_ip
        )

        if route is None:
            raise RoutingError(
                f"No route to {destination_ip} from AS{client_asn}"
            )

        # Step 3: CDN selection.
        node = self.cdn.select_node(region)

        # Step 4: Delivery simulation.
        delivery = self.cdn.simulate_delivery(
            node,
            content_size_mb
        )

        return {
            "domain": domain,
            "destination_ip": destination_ip,
            "client_as": client_asn,
            "selected_route": {
                "prefix": route.prefix,
                "as_path": route.as_path,
                "next_hop": route.next_hop
            },
            "cdn": delivery
        }


# ============================================================
# INTEGRATED EXAMPLE
# ============================================================

def build_demo() -> InternetSimulator:

    network = InternetNetwork()

    # Autonomous systems representing different ISP tiers.
    as100 = ISP(
        AutonomousSystem(100, "Global Transit", ISPType.TIER_1, "US")
    )

    as200 = ISP(
        AutonomousSystem(200, "Regional Network", ISPType.TIER_2, "IN")
    )

    as300 = ISP(
        AutonomousSystem(300, "Local ISP", ISPType.TIER_3, "IN")
    )

    as400 = ISP(
        AutonomousSystem(400, "Content Provider", ISPType.TIER_2, "US")
    )

    for isp in (as100, as200, as300, as400):
        network.add_isp(isp)

    network.connect(100, 200, Relationship.CUSTOMER)
    network.connect(200, 300, Relationship.CUSTOMER)
    network.connect(100, 400, Relationship.CUSTOMER)

    # A customer network advertises its public prefix.
    network.advertise_route(
        400,
        BGPRoute(
            prefix="203.0.113.0/24",
            next_hop=400,
            as_path=[],
            local_preference=200
        )
    )

    # Simplified propagated route installed in the local ISP.
    network.routes[300].append(
        BGPRoute(
            prefix="203.0.113.0/24",
            next_hop=200,
            as_path=[200, 100, 400],
            local_preference=150
        )
    )

    dns = DNSResolver()

    dns.add_record(
        DNSRecord(
            "www.example.com",
            DNSRecordType.A,
            "203.0.113.10",
            ttl=300
        )
    )

    dns.add_record(
        DNSRecord(
            "example.com",
            DNSRecordType.NS,
            "ns1.example.com"
        )
    )

    dns.add_record(
        DNSRecord(
            "cdn.example.com",
            DNSRecordType.CNAME,
            "www.example.com"
        )
    )

    cdn = CDN()

    cdn.add_node(
        CDNNode(
            "Mumbai-Edge",
            "India",
            "203.0.113.20",
            1000,
            12
        )
    )

    cdn.add_node(
        CDNNode(
            "Singapore-Edge",
            "Singapore",
            "203.0.113.30",
            2000,
            35
        )
    )

    cdn.add_node(
        CDNNode(
            "London-Edge",
            "UK",
            "203.0.113.40",
            1500,
            120
        )
    )

    return InternetSimulator(network, dns, cdn)


def run_tests():
    assert normalize_domain("WWW.EXAMPLE.COM.") == "www.example.com"

    resolver = DNSResolver()
    resolver.add_record(
        DNSRecord("test.example.com", DNSRecordType.A, "192.0.2.10")
    )

    assert resolver.resolve("test.example.com") == "192.0.2.10"

    try:
        resolver.resolve("missing.example.com")
    except DNSResolutionError:
        pass
    else:
        raise AssertionError("Missing DNS record should fail")

    try:
        DNSRecord("bad.example.com", DNSRecordType.A, "999.1.1.1")
    except ValueError:
        pass
    else:
        raise AssertionError("Invalid IP address should fail")

    logger.info("All tests passed")


def main():
    run_tests()

    simulator = build_demo()

    result = simulator.request(
        domain="www.example.com",
        client_asn=300,
        region="India",
        content_size_mb=25
    )

    print("\nINTERNET REQUEST SIMULATION")
    print("=" * 55)

    for key, value in result.items():
        print(f"{key}: {value}")

    print("\nDNS hierarchy:")
    print(simulator.dns.hierarchy("www.example.com"))

    print("\nActive routing table for AS300:")

    for route in simulator.network.routing_table(300):
        print(
            route.prefix,
            "AS_PATH:",
            route.as_path,
            "NEXT_HOP:",
            route.next_hop
        )

    print("\nDNS queries:", simulator.dns.query_count)


if __name__ == "__main__":
    main()

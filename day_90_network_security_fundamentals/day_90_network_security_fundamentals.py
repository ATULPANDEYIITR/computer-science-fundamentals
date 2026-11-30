#!/usr/bin/env python3
"""
Network Security Fundamentals
Firewall rules, VPN security, encryption policies, authentication,
network threat detection, and security monitoring.

Python 3.10+
Standard-library only.
"""

from __future__ import annotations

import hashlib
import hmac
import ipaddress
import json
import logging
import secrets
import time

from collections import Counter, defaultdict
from dataclasses import dataclass, field, asdict
from enum import Enum
from pathlib import Path
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
logger = logging.getLogger("network_security")


class Action(Enum):
    ALLOW = "ALLOW"
    DENY = "DENY"


class Protocol(Enum):
    TCP = "TCP"
    UDP = "UDP"
    ICMP = "ICMP"


class ThreatType(Enum):
    PORT_SCAN = "PORT_SCAN"
    BRUTE_FORCE = "BRUTE_FORCE"
    SUSPICIOUS_TRAFFIC = "SUSPICIOUS_TRAFFIC"
    UNAUTHORIZED_ACCESS = "UNAUTHORIZED_ACCESS"
    MALICIOUS_IP = "MALICIOUS_IP"


class VPNStatus(Enum):
    CONNECTED = "CONNECTED"
    DISCONNECTED = "DISCONNECTED"
    BLOCKED = "BLOCKED"


@dataclass(frozen=True)
class FirewallRule:
    rule_id: int
    source_network: str
    destination_network: str
    protocol: str
    port: Optional[int]
    action: Action
    enabled: bool = True

    def __post_init__(self):
        ipaddress.ip_network(self.source_network, strict=False)
        ipaddress.ip_network(self.destination_network, strict=False)

        if self.protocol not in {"TCP", "UDP", "ICMP", "ANY"}:
            raise ValueError("Unsupported protocol")

        if self.port is not None and not 1 <= self.port <= 65535:
            raise ValueError("Invalid destination port")


@dataclass
class NetworkPacket:
    source_ip: str
    destination_ip: str
    protocol: Protocol
    destination_port: Optional[int]
    timestamp: float = field(default_factory=time.time)
    authenticated: bool = False

    def validate(self):
        ipaddress.ip_address(self.source_ip)
        ipaddress.ip_address(self.destination_ip)

        if self.destination_port is not None:
            if not 1 <= self.destination_port <= 65535:
                raise ValueError("Invalid port")

        if self.protocol == Protocol.ICMP and self.destination_port is not None:
            raise ValueError("ICMP packets do not use TCP/UDP ports")


@dataclass
class SecurityEvent:
    timestamp: float
    source_ip: str
    event_type: ThreatType
    description: str
    severity: str


@dataclass
class VPNConnection:
    username: str
    client_ip: str
    gateway_ip: str
    encryption: str
    authenticated: bool
    status: VPNStatus = VPNStatus.DISCONNECTED


@dataclass
class SecurityPolicy:
    require_vpn: bool = True
    require_mfa: bool = True
    minimum_password_length: int = 12
    maximum_failed_attempts: int = 5
    allow_legacy_encryption: bool = False


class Firewall:
    """First-match firewall with default-deny behavior."""

    def __init__(self, rules: list[FirewallRule]):
        self.rules = sorted(rules, key=lambda rule: rule.rule_id)
        self.statistics = Counter()

    @staticmethod
    def matches(network: str, address: str) -> bool:
        return ipaddress.ip_address(address) in ipaddress.ip_network(
            network, strict=False
        )

    def evaluate(self, packet: NetworkPacket) -> Action:
        packet.validate()

        for rule in self.rules:
            if not rule.enabled:
                continue

            source_matches = self.matches(
                rule.source_network, packet.source_ip
            )
            destination_matches = self.matches(
                rule.destination_network, packet.destination_ip
            )
            protocol_matches = (
                rule.protocol == "ANY"
                or rule.protocol == packet.protocol.value
            )
            port_matches = (
                rule.port is None
                or rule.port == packet.destination_port
            )

            if all((
                source_matches,
                destination_matches,
                protocol_matches,
                port_matches
            )):
                self.statistics[rule.action.value] += 1
                return rule.action

        self.statistics["DEFAULT_DENY"] += 1
        return Action.DENY


class AuthenticationService:
    """Password hashing, account lockout, and MFA enforcement."""

    def __init__(self, policy: SecurityPolicy):
        self.policy = policy
        self.users = {}
        self.failed_attempts = defaultdict(int)
        self.locked_accounts = set()

    def register(self, username: str, password: str):
        if not username or username in self.users:
            raise ValueError("Invalid or duplicate username")

        if len(password) < self.policy.minimum_password_length:
            raise ValueError("Password does not meet minimum length")

        salt = secrets.token_bytes(16)

        password_hash = hashlib.scrypt(
            password.encode(),
            salt=salt,
            n=2**14,
            r=8,
            p=1
        )

        self.users[username] = {
            "salt": salt,
            "password_hash": password_hash,
            "mfa_enabled": False
        }

    def enable_mfa(self, username: str):
        if username not in self.users:
            raise ValueError("Unknown account")

        self.users[username]["mfa_enabled"] = True

    def authenticate(
        self,
        username: str,
        password: str,
        mfa_verified: bool = False
    ) -> bool:

        if username in self.locked_accounts:
            return False

        user = self.users.get(username)

        if user is None:
            self.failed_attempts[username] += 1
            return False

        candidate = hashlib.scrypt(
            password.encode(),
            salt=user["salt"],
            n=2**14,
            r=8,
            p=1
        )

        password_valid = hmac.compare_digest(
            candidate, user["password_hash"]
        )

        mfa_valid = (
            not self.policy.require_mfa
            or (user["mfa_enabled"] and mfa_verified)
        )

        if password_valid and mfa_valid:
            self.failed_attempts[username] = 0
            return True

        self.failed_attempts[username] += 1

        if (
            self.failed_attempts[username]
            >= self.policy.maximum_failed_attempts
        ):
            self.locked_accounts.add(username)
            logger.warning("Account locked: %s", username)

        return False


class VPNManager:
    """Validates VPN connection posture and encryption metadata."""

    APPROVED_ENCRYPTION = {
        "AES-256-GCM",
        "CHACHA20-POLY1305"
    }

    def __init__(self, policy: SecurityPolicy):
        self.policy = policy
        self.connections = {}

    def connect(self, connection: VPNConnection) -> VPNStatus:
        ipaddress.ip_address(connection.client_ip)
        ipaddress.ip_address(connection.gateway_ip)

        if not connection.authenticated:
            connection.status = VPNStatus.BLOCKED

        elif connection.encryption not in self.APPROVED_ENCRYPTION:
            connection.status = VPNStatus.BLOCKED

        else:
            connection.status = VPNStatus.CONNECTED

        self.connections[connection.username] = connection
        return connection.status

    def disconnect(self, username: str):
        connection = self.connections.get(username)

        if connection:
            connection.status = VPNStatus.DISCONNECTED


class ThreatDetector:
    """Detects repeated connection attempts and suspicious activity."""

    def __init__(
        self,
        scan_threshold: int = 10,
        brute_force_threshold: int = 5,
        observation_window: int = 60
    ):
        self.scan_threshold = scan_threshold
        self.brute_force_threshold = brute_force_threshold
        self.observation_window = observation_window

        self.port_attempts = defaultdict(list)
        self.failed_logins = defaultdict(list)
        self.blocked_ips = set()
        self.events = []

    def record_event(
        self,
        source_ip: str,
        event_type: ThreatType,
        description: str,
        severity: str
    ):
        event = SecurityEvent(
            time.time(),
            source_ip,
            event_type,
            description,
            severity
        )

        self.events.append(event)
        logger.warning("%s: %s", event_type.value, description)

    def record_connection_attempt(
        self,
        source_ip: str,
        destination_port: int
    ):
        ipaddress.ip_address(source_ip)

        now = time.time()
        attempts = self.port_attempts[source_ip]

        attempts[:] = [
            timestamp for timestamp in attempts
            if now - timestamp < self.observation_window
        ]

        attempts.append(now)

        if len(attempts) >= self.scan_threshold:
            self.blocked_ips.add(source_ip)

            self.record_event(
                source_ip,
                ThreatType.PORT_SCAN,
                "Excessive connection attempts",
                "HIGH"
            )

    def record_failed_login(self, source_ip: str):
        ipaddress.ip_address(source_ip)

        now = time.time()
        attempts = self.failed_logins[source_ip]

        attempts[:] = [
            timestamp for timestamp in attempts
            if now - timestamp < self.observation_window
        ]

        attempts.append(now)

        if len(attempts) >= self.brute_force_threshold:
            self.blocked_ips.add(source_ip)

            self.record_event(
                source_ip,
                ThreatType.BRUTE_FORCE,
                "Repeated authentication failures",
                "CRITICAL"
            )


class NetworkSecuritySystem:
    def __init__(self):
        self.policy = SecurityPolicy()

        self.firewall = Firewall([
            FirewallRule(
                1, "10.0.0.0/8", "10.0.0.0/8",
                "TCP", 5432, Action.ALLOW
            ),
            FirewallRule(
                2, "10.0.0.0/8", "10.0.0.0/8",
                "TCP", 443, Action.ALLOW
            ),
            FirewallRule(
                3, "0.0.0.0/0", "10.0.0.0/8",
                "ANY", None, Action.DENY
            )
        ])

        self.authentication = AuthenticationService(self.policy)
        self.vpn = VPNManager(self.policy)
        self.detector = ThreatDetector()

    def inspect_packet(self, packet: NetworkPacket) -> Action:
        packet.validate()

        if packet.source_ip in self.detector.blocked_ips:
            return Action.DENY

        return self.firewall.evaluate(packet)

    def security_report(self) -> dict:
        return {
            "firewall_statistics": dict(self.firewall.statistics),
            "blocked_ips": sorted(self.detector.blocked_ips),
            "detected_threats": len(self.detector.events),
            "vpn_connections": {
                username: connection.status.value
                for username, connection in self.vpn.connections.items()
            },
            "locked_accounts": sorted(
                self.authentication.locked_accounts
            )
        }

    def export_report(self, filename: str):
        path = Path(filename)

        # Restrict report output to a local filename.
        if path.name != filename or path.suffix != ".json":
            raise ValueError("Use a local JSON filename")

        path.write_text(
            json.dumps(self.security_report(), indent=2),
            encoding="utf-8"
        )


def demonstrate():
    system = NetworkSecuritySystem()

    print("\nNETWORK SECURITY FUNDAMENTALS")
    print("=" * 55)

    # 1. Authentication and MFA
    system.authentication.register(
        "security_admin",
        "SecureNetwork!2026"
    )
    system.authentication.enable_mfa("security_admin")

    authenticated = system.authentication.authenticate(
        "security_admin",
        "SecureNetwork!2026",
        mfa_verified=True
    )

    print("\nAuthentication:", authenticated)

    # 2. VPN security
    vpn = VPNConnection(
        username="security_admin",
        client_ip="10.10.1.20",
        gateway_ip="10.10.1.1",
        encryption="AES-256-GCM",
        authenticated=authenticated
    )

    print("VPN status:", system.vpn.connect(vpn).value)

    # 3. Firewall inspection
    packets = [
        NetworkPacket(
            "10.10.1.20", "10.10.2.10",
            Protocol.TCP, 443
        ),
        NetworkPacket(
            "203.0.113.50", "10.10.2.10",
            Protocol.TCP, 22
        ),
        NetworkPacket(
            "10.10.1.20", "10.10.2.10",
            Protocol.TCP, 5432
        )
    ]

    print("\nFirewall decisions:")

    for packet in packets:
        print(
            packet.source_ip,
            "->",
            packet.destination_ip,
            packet.destination_port,
            system.inspect_packet(packet).value
        )

    # 4. Threat detection
    attacker = "198.51.100.25"

    for port in range(20, 35):
        system.detector.record_connection_attempt(
            attacker, port
        )

    print("\nThreat detection:")
    print("Blocked attacker:", attacker in system.detector.blocked_ips)

    # 5. Encryption integrity demonstration.
    # HMAC verifies integrity and authenticity; it does not encrypt data.
    secret_key = secrets.token_bytes(32)
    message = b"Confidential network configuration"

    signature = hmac.new(
        secret_key,
        message,
        hashlib.sha256
    ).hexdigest()

    verification = hmac.compare_digest(
        signature,
        hmac.new(
            secret_key,
            message,
            hashlib.sha256
        ).hexdigest()
    )

    print("\nHMAC-SHA256 integrity verification:", verification)

    # 6. Invalid input handling
    try:
        invalid_packet = NetworkPacket(
            "999.999.999.999",
            "10.0.0.1",
            Protocol.TCP,
            443
        )
        system.inspect_packet(invalid_packet)

    except ValueError as error:
        print("Validation correctly rejected packet:", error)

    # 7. Security report
    report = system.security_report()

    print("\nSecurity report:")
    print(json.dumps(report, indent=2))

    assertions = [
        authenticated,
        vpn.status == VPNStatus.CONNECTED,
        system.firewall.evaluate(packets[0]) == Action.ALLOW,
        attacker in system.detector.blocked_ips,
        verification
    ]

    assert all(assertions), "Security validation failed"

    print("\nAll security demonstrations passed.")


if __name__ == "__main__":
    demonstrate()

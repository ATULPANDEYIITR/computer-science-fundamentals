#!/usr/bin/env python3
"""
CAP Theorem: Consistency, Availability, and Partition Tolerance.

A self-contained distributed-system simulator demonstrating:
- Strong consistency and eventual consistency.
- Network partitions and replica communication.
- CP and AP system behavior.
- Read and write operations.
- Quorum-based consistency.
- Replica synchronization and conflict resolution.
- Failure handling and automated assertions.

Run: python cap_theorem.py
"""

from __future__ import annotations

import json
import logging
import time
import uuid

from dataclasses import dataclass, field
from enum import Enum
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

logger = logging.getLogger("cap_simulator")


class Consistency(Enum):
    STRONG = "strong"
    EVENTUAL = "eventual"


class AvailabilityPolicy(Enum):
    CP = "CP"
    AP = "AP"


class RequestStatus(Enum):
    SUCCESS = "SUCCESS"
    UNAVAILABLE = "UNAVAILABLE"
    CONFLICT = "CONFLICT"
    REJECTED = "REJECTED"


@dataclass
class VersionedValue:
    value: Any
    version: int
    timestamp: float
    operation_id: str


@dataclass
class Node:
    node_id: str
    available: bool = True
    data: dict[str, VersionedValue] = field(default_factory=dict)


@dataclass
class OperationResult:
    status: RequestStatus
    message: str
    value: Any = None
    acknowledged_nodes: int = 0

    def to_dict(self) -> dict:
        return {
            "status": self.status.value,
            "message": self.message,
            "value": self.value,
            "acknowledged_nodes": self.acknowledged_nodes
        }


class DistributedSystem:
    def __init__(
        self,
        name: str,
        node_count: int = 3,
        policy: AvailabilityPolicy = AvailabilityPolicy.CP,
        consistency: Consistency = Consistency.STRONG
    ):
        if not name.strip():
            raise ValueError("System name cannot be empty.")

        if node_count < 3 or node_count % 2 == 0:
            raise ValueError("Use an odd node count of at least three.")

        self.name = name
        self.policy = policy
        self.consistency = consistency
        self.nodes = {
            f"node-{i + 1}": Node(f"node-{i + 1}")
            for i in range(node_count)
        }

        self.operation_log: list[dict] = []
        self.partitioned_links: set[frozenset[str]] = set()
        self.clock = 0

    @property
    def quorum(self) -> int:
        return len(self.nodes) // 2 + 1

    def reachable(self, source: str, target: str) -> bool:
        if source == target:
            return True

        return frozenset((source, target)) not in self.partitioned_links

    def connected_nodes(self, node_id: str) -> list[Node]:
        if node_id not in self.nodes:
            raise ValueError("Unknown node.")

        source = self.nodes[node_id]

        if not source.available:
            return []

        return [
            node for node in self.nodes.values()
            if node.available and self.reachable(node_id, node.node_id)
        ]

    def partition(self, group_a: set[str], group_b: set[str]) -> None:
        if not group_a or not group_b:
            raise ValueError("Partition groups cannot be empty.")

        if group_a & group_b:
            raise ValueError("Partition groups must not overlap.")

        if group_a | group_b != set(self.nodes):
            raise ValueError("Partition must account for every node.")

        for a in group_a:
            for b in group_b:
                self.partitioned_links.add(frozenset((a, b)))

        logger.info("Network partition created: %s | %s", group_a, group_b)

    def heal_partition(self) -> None:
        self.partitioned_links.clear()
        logger.info("Network communication restored.")

    def set_node_available(self, node_id: str, available: bool) -> None:
        if node_id not in self.nodes:
            raise ValueError("Unknown node.")

        self.nodes[node_id].available = available

    def write(self, node_id: str, key: str, value: Any) -> OperationResult:
        if not key or len(key) > 200:
            return OperationResult(
                RequestStatus.REJECTED,
                "Invalid key."
            )

        connected = self.connected_nodes(node_id)

        if not connected:
            return OperationResult(
                RequestStatus.UNAVAILABLE,
                "Coordinator is unavailable."
            )

        if self.consistency == Consistency.STRONG:
            if len(connected) < self.quorum:
                return OperationResult(
                    RequestStatus.UNAVAILABLE,
                    "Strong write requires a majority quorum."
                )

        # AP systems accept writes on reachable replicas.
        if self.policy == AvailabilityPolicy.AP:
            selected = connected
        else:
            selected = connected

        self.clock += 1
        operation_id = str(uuid.uuid4())

        versions = [
            node.data[key].version
            for node in selected if key in node.data
        ]

        new_version = max(versions, default=0) + 1

        record = VersionedValue(
            value=value,
            version=new_version,
            timestamp=time.time(),
            operation_id=operation_id
        )

        if self.consistency == Consistency.STRONG:
            # Simulated atomic quorum commit.
            for node in selected:
                node.data[key] = record
        else:
            # AP writes update currently reachable replicas.
            for node in selected:
                node.data[key] = record

        self._log(
            "WRITE",
            key,
            value,
            operation_id,
            len(selected)
        )

        return OperationResult(
            RequestStatus.SUCCESS,
            "Write accepted.",
            value,
            len(selected)
        )

    def read(self, node_id: str, key: str) -> OperationResult:
        connected = self.connected_nodes(node_id)

        if not connected:
            return OperationResult(
                RequestStatus.UNAVAILABLE,
                "Coordinator is unavailable."
            )

        if self.consistency == Consistency.STRONG:
            if len(connected) < self.quorum:
                return OperationResult(
                    RequestStatus.UNAVAILABLE,
                    "Strong read requires a majority quorum."
                )

        records = [
            node.data[key]
            for node in connected if key in node.data
        ]

        if not records:
            return OperationResult(
                RequestStatus.SUCCESS,
                "Key does not exist.",
                None,
                len(connected)
            )

        latest = max(
            records,
            key=lambda record: (
                record.version,
                record.timestamp,
                record.operation_id
            )
        )

        return OperationResult(
            RequestStatus.SUCCESS,
            "Read completed.",
            latest.value,
            len(connected)
        )

    def synchronize(self) -> None:
        if self.partitioned_links:
            raise RuntimeError("Cannot synchronize during a partition.")

        # Demonstration conflict resolution:
        # highest version wins, followed by timestamp and operation ID.
        keys = {
            key
            for node in self.nodes.values()
            for key in node.data
        }

        for key in keys:
            records = [
                node.data[key]
                for node in self.nodes.values()
                if node.available and key in node.data
            ]

            if not records:
                continue

            winner = max(
                records,
                key=lambda record: (
                    record.version,
                    record.timestamp,
                    record.operation_id
                )
            )

            for node in self.nodes.values():
                if node.available:
                    node.data[key] = winner

        logger.info("Replica synchronization completed.")

    def availability_report(self) -> dict:
        available = sum(
            node.available for node in self.nodes.values()
        )

        return {
            "system": self.name,
            "policy": self.policy.value,
            "consistency": self.consistency.value,
            "total_nodes": len(self.nodes),
            "available_nodes": available,
            "quorum": self.quorum,
            "partitioned_links": len(self.partitioned_links)
        }

    def _log(
        self,
        operation: str,
        key: str,
        value: Any,
        operation_id: str,
        acknowledgements: int
    ) -> None:
        self.operation_log.append({
            "operation": operation,
            "key": key,
            "value": value,
            "operation_id": operation_id,
            "acknowledgements": acknowledgements,
            "timestamp": time.time()
        })


def demonstrate_cp() -> None:
    print("\n========== CP SYSTEM ==========")

    system = DistributedSystem(
        "Banking Ledger",
        policy=AvailabilityPolicy.CP,
        consistency=Consistency.STRONG
    )

    print(system.write("node-1", "balance", 1000).to_dict())

    system.partition(
        {"node-1"},
        {"node-2", "node-3"}
    )

    # Minority partition cannot commit a strong write.
    result = system.write("node-1", "balance", 900)
    print("Minority write:", result.to_dict())

    # Majority partition retains quorum.
    result = system.write("node-2", "balance", 950)
    print("Majority write:", result.to_dict())

    system.heal_partition()
    system.synchronize()

    print("Final read:", system.read("node-1", "balance").to_dict())


def demonstrate_ap() -> None:
    print("\n========== AP SYSTEM ==========")

    system = DistributedSystem(
        "Shopping Cart",
        policy=AvailabilityPolicy.AP,
        consistency=Consistency.EVENTUAL
    )

    system.write("node-1", "cart-items", ["book"])

    system.partition(
        {"node-1"},
        {"node-2", "node-3"}
    )

    print(
        "Partition A:",
        system.write("node-1", "cart-items", ["book", "pen"]).to_dict()
    )

    print(
        "Partition B:",
        system.write("node-2", "cart-items", ["book", "laptop"]).to_dict()
    )

    print(
        "Replica A before synchronization:",
        system.read("node-1", "cart-items").to_dict()
    )

    print(
        "Replica B before synchronization:",
        system.read("node-2", "cart-items").to_dict()
    )

    system.heal_partition()
    system.synchronize()

    print(
        "After synchronization:",
        system.read("node-1", "cart-items").to_dict()
    )


def run_tests() -> None:
    system = DistributedSystem("Test System")

    assert system.write("node-1", "x", 10).status == RequestStatus.SUCCESS

    system.partition({"node-1"}, {"node-2", "node-3"})

    assert system.write(
        "node-1", "x", 20
    ).status == RequestStatus.UNAVAILABLE

    assert system.write(
        "node-2", "x", 30
    ).status == RequestStatus.SUCCESS

    assert system.read(
        "node-1", "x"
    ).status == RequestStatus.UNAVAILABLE

    system.heal_partition()
    system.synchronize()

    assert system.read("node-1", "x").value == 30

    try:
        DistributedSystem("Invalid", node_count=2)
        raise AssertionError("Invalid node count was accepted.")
    except ValueError:
        pass

    print("\nAll automated tests passed.")


def main() -> None:
    demonstrate_cp()
    demonstrate_ap()
    run_tests()

    print("\n========== SYSTEM REPORT ==========")

    report = DistributedSystem("Production Simulation")
    print(json.dumps(report.availability_report(), indent=2))


if __name__ == "__main__":
    main()

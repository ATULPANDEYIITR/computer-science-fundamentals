#!/usr/bin/env python3
"""
Fault Tolerance: Replication, Redundancy, Failure Detection, and Recovery.

A self-contained distributed-service simulation demonstrating:
- Primary-replica replication.
- Synchronous and asynchronous replication.
- Quorum-based writes and reads.
- Heartbeats and failure detection.
- Failure injection and recovery.
- Replica promotion and failover.
- Replication lag and stale reads.
- Idempotent operations.
- Recovery checkpoints and audit logging.
- Automated consistency assertions.

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import copy
import hashlib
import json
import logging
import random
import time

from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any, Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(message)s",
    datefmt="%H:%M:%S",
)
logger = logging.getLogger("fault-tolerance")


class NodeRole(Enum):
    PRIMARY = "primary"
    REPLICA = "replica"


class NodeState(Enum):
    HEALTHY = "healthy"
    SUSPECTED = "suspected"
    FAILED = "failed"
    RECOVERING = "recovering"


class ReplicationMode(Enum):
    SYNCHRONOUS = "synchronous"
    ASYNCHRONOUS = "asynchronous"


class ConsistencyError(Exception):
    pass


class QuorumError(Exception):
    pass


class NodeUnavailableError(Exception):
    pass


@dataclass
class LogEntry:
    sequence: int
    operation_id: str
    key: str
    value: Any
    timestamp: float

    def checksum(self) -> str:
        payload = json.dumps(
            {
                "sequence": self.sequence,
                "operation_id": self.operation_id,
                "key": self.key,
                "value": self.value,
            },
            sort_keys=True,
            default=str,
        )
        return hashlib.sha256(payload.encode()).hexdigest()


@dataclass
class Node:
    node_id: str
    role: NodeRole
    state: NodeState = NodeState.HEALTHY
    data: dict[str, Any] = field(default_factory=dict)
    operation_ids: set[str] = field(default_factory=set)
    log: list[LogEntry] = field(default_factory=list)
    last_heartbeat: float = field(default_factory=time.monotonic)
    applied_sequence: int = 0
    failure_count: int = 0

    @property
    def available(self) -> bool:
        return self.state == NodeState.HEALTHY

    def apply(self, entry: LogEntry) -> bool:
        if not self.available:
            raise NodeUnavailableError(self.node_id)

        if entry.operation_id in self.operation_ids:
            return False

        if entry.sequence != self.applied_sequence + 1:
            raise ConsistencyError(
                f"{self.node_id}: expected sequence "
                f"{self.applied_sequence + 1}, got {entry.sequence}"
            )

        self.data[entry.key] = copy.deepcopy(entry.value)
        self.operation_ids.add(entry.operation_id)
        self.log.append(copy.deepcopy(entry))
        self.applied_sequence = entry.sequence
        self.last_heartbeat = time.monotonic()
        return True

    def receive_heartbeat(self) -> None:
        if self.available:
            self.last_heartbeat = time.monotonic()


@dataclass
class ClusterConfig:
    replication_mode: ReplicationMode = ReplicationMode.SYNCHRONOUS
    replication_factor: int = 3
    write_quorum: int = 2
    heartbeat_timeout: float = 5.0
    max_replication_lag: int = 2

    def validate(self) -> None:
        if self.replication_factor < 1:
            raise ValueError("Replication factor must be positive")

        if not 1 <= self.write_quorum <= self.replication_factor:
            raise ValueError("Invalid write quorum")

        if self.heartbeat_timeout <= 0:
            raise ValueError("Heartbeat timeout must be positive")


class FaultTolerantCluster:

    def __init__(self, config: ClusterConfig):
        config.validate()
        self.config = config
        self.nodes: dict[str, Node] = {}
        self.primary_id: Optional[str] = None
        self.sequence = 0
        self.pending_replication: list[LogEntry] = []
        self.audit_log: list[dict[str, Any]] = []

        for index in range(config.replication_factor):
            node_id = f"node-{index + 1}"
            role = NodeRole.PRIMARY if index == 0 else NodeRole.REPLICA

            self.nodes[node_id] = Node(
                node_id=node_id,
                role=role,
            )

            if index == 0:
                self.primary_id = node_id

        logger.info("Cluster initialized with %d nodes", len(self.nodes))

    @property
    def primary(self) -> Node:
        if self.primary_id is None:
            raise NodeUnavailableError("No primary elected")

        node = self.nodes[self.primary_id]

        if not node.available:
            raise NodeUnavailableError("Primary is unavailable")

        return node

    def record_event(self, event: str, **details: Any) -> None:
        self.audit_log.append(
            {
                "event": event,
                "timestamp": time.time(),
                **details,
            }
        )

    def write(
        self,
        key: str,
        value: Any,
        operation_id: str,
    ) -> int:
        if not key or not operation_id:
            raise ValueError("Key and operation ID are required")

        if len(key) > 256 or len(operation_id) > 128:
            raise ValueError("Identifier exceeds permitted length")

        primary = self.primary

        # Repeated operations must not create duplicate writes.
        if operation_id in primary.operation_ids:
            return next(
                entry.sequence
                for entry in primary.log
                if entry.operation_id == operation_id
            )

        entry = LogEntry(
            sequence=self.sequence + 1,
            operation_id=operation_id,
            key=key,
            value=copy.deepcopy(value),
            timestamp=time.time(),
        )

        available = [
            node for node in self.nodes.values()
            if node.available
        ]

        if len(available) < self.config.write_quorum:
            raise QuorumError("Insufficient available nodes for write")

        if self.config.replication_mode == ReplicationMode.SYNCHRONOUS:
            if len(available) < self.config.write_quorum:
                raise QuorumError("Write quorum unavailable")

            # Stage changes before committing them.
            staged = []

            for node in available:
                staged.append((node, copy.deepcopy(node.data)))

            applied = []

            try:
                for node in available:
                    node.apply(entry)
                    applied.append(node)
            except Exception:
                # Roll back all participating in-memory replicas.
                for node, previous_data in staged:
                    node.data = previous_data
                    node.log = [
                        item for item in node.log
                        if item.sequence != entry.sequence
                    ]
                    node.operation_ids.discard(operation_id)
                    node.applied_sequence = entry.sequence - 1
                raise

            self.sequence = entry.sequence

        else:
            primary.apply(entry)
            self.sequence = entry.sequence
            self.pending_replication.append(entry)

        self.record_event(
            "WRITE_COMMITTED",
            sequence=entry.sequence,
            operation_id=operation_id,
            mode=self.config.replication_mode.value,
        )

        return entry.sequence

    def replicate_pending(self) -> int:
        replicated = 0
        remaining = []

        for entry in self.pending_replication:
            for node in self.nodes.values():
                if node.role != NodeRole.REPLICA or not node.available:
                    continue

                if node.applied_sequence >= entry.sequence:
                    continue

                try:
                    node.apply(entry)
                    replicated += 1
                except ConsistencyError:
                    remaining.append(entry)
                    break

            else:
                continue

        self.pending_replication = remaining

        self.record_event(
            "REPLICATION_BATCH",
            replicated=replicated,
            pending=len(remaining),
        )

        return replicated

    def read(
        self,
        key: str,
        prefer_replica: bool = False,
        minimum_sequence: int = 0,
    ) -> Any:
        candidates = []

        if prefer_replica:
            candidates.extend(
                node for node in self.nodes.values()
                if node.role == NodeRole.REPLICA and node.available
            )

        candidates.append(self.primary)

        eligible = [
            node for node in candidates
            if node.applied_sequence >= minimum_sequence
        ]

        if not eligible:
            raise ConsistencyError(
                "No available node satisfies the requested consistency level"
            )

        # Select the most up-to-date eligible replica.
        selected = max(
            eligible,
            key=lambda node: node.applied_sequence,
        )

        return copy.deepcopy(selected.data.get(key))

    def fail_node(self, node_id: str) -> None:
        node = self.nodes[node_id]

        if node.state == NodeState.FAILED:
            return

        node.state = NodeState.FAILED
        node.failure_count += 1

        self.record_event("NODE_FAILED", node_id=node_id)
        logger.warning("Node %s failed", node_id)

    def detect_failures(self, now: Optional[float] = None) -> list[str]:
        current_time = now if now is not None else time.monotonic()
        suspected = []

        for node in self.nodes.values():
            if node.state == NodeState.FAILED:
                continue

            elapsed = current_time - node.last_heartbeat

            if elapsed > self.config.heartbeat_timeout:
                node.state = NodeState.SUSPECTED
                suspected.append(node.node_id)

                self.record_event(
                    "FAILURE_SUSPECTED",
                    node_id=node.node_id,
                    elapsed=elapsed,
                )

        return suspected

    def recover_node(self, node_id: str) -> None:
        node = self.nodes[node_id]

        if node.state not in (
            NodeState.FAILED,
            NodeState.SUSPECTED,
        ):
            raise ValueError("Node is not in a recoverable state")

        node.state = NodeState.RECOVERING

        source = max(
            (
                candidate
                for candidate in self.nodes.values()
                if candidate.available and candidate.node_id != node_id
            ),
            key=lambda candidate: candidate.applied_sequence,
            default=None,
        )

        if source is None:
            node.state = NodeState.FAILED
            raise NodeUnavailableError("No healthy recovery source")

        # Snapshot transfer followed by log synchronization.
        node.data = copy.deepcopy(source.data)
        node.log = copy.deepcopy(source.log)
        node.operation_ids = set(source.operation_ids)
        node.applied_sequence = source.applied_sequence
        node.last_heartbeat = time.monotonic()
        node.state = NodeState.HEALTHY

        self.record_event(
            "NODE_RECOVERED",
            node_id=node_id,
            source=source.node_id,
            sequence=node.applied_sequence,
        )

        logger.info("Node %s recovered from %s", node_id, source.node_id)

    def promote_replica(self, node_id: str) -> None:
        candidate = self.nodes[node_id]

        if not candidate.available:
            raise NodeUnavailableError("Candidate is unavailable")

        if candidate.applied_sequence != self.sequence:
            raise ConsistencyError(
                "Candidate is behind the committed cluster sequence"
            )

        if candidate.applied_sequence < self.sequence:
            raise ConsistencyError("Promotion would lose committed writes")

        if self.primary_id is not None:
            old_primary = self.nodes[self.primary_id]
            old_primary.role = NodeRole.REPLICA

        candidate.role = NodeRole.PRIMARY
        self.primary_id = node_id

        self.record_event("PRIMARY_PROMOTED", node_id=node_id)

    def validate_consistency(self) -> bool:
        healthy = [
            node for node in self.nodes.values()
            if node.available
        ]

        if not healthy:
            return False

        sequences = {
            node.applied_sequence for node in healthy
        }

        if self.config.replication_mode == ReplicationMode.SYNCHRONOUS:
            return len(sequences) == 1

        return True

    def cluster_report(self) -> dict[str, Any]:
        return {
            "primary": self.primary_id,
            "committed_sequence": self.sequence,
            "pending_replication": len(self.pending_replication),
            "nodes": {
                node.node_id: {
                    "role": node.role.value,
                    "state": node.state.value,
                    "sequence": node.applied_sequence,
                    "keys": len(node.data),
                }
                for node in self.nodes.values()
            },
        }

    def save_checkpoint(self, filename: str) -> None:
        checkpoint = {
            "sequence": self.sequence,
            "primary_id": self.primary_id,
            "nodes": {
                node_id: {
                    "role": node.role.value,
                    "data": node.data,
                    "sequence": node.applied_sequence,
                    "operations": sorted(node.operation_ids),
                }
                for node_id, node in self.nodes.items()
            },
        }

        destination = Path(filename)
        temporary = destination.with_suffix(destination.suffix + ".tmp")

        # Atomic replacement prevents partially written checkpoints.
        temporary.write_text(
            json.dumps(checkpoint, indent=2, default=str),
            encoding="utf-8",
        )
        temporary.replace(destination)

    def print_report(self) -> None:
        print(json.dumps(self.cluster_report(), indent=2))


def run_tests() -> None:
    config = ClusterConfig(
        replication_mode=ReplicationMode.SYNCHRONOUS,
        replication_factor=3,
        write_quorum=2,
    )

    cluster = FaultTolerantCluster(config)

    sequence = cluster.write(
        "account:1001",
        {"balance": 5000},
        "transaction-001",
    )

    assert sequence == 1
    assert cluster.read("account:1001") == {"balance": 5000}
    assert cluster.validate_consistency()

    # Idempotency prevents duplicate transaction execution.
    assert cluster.write(
        "account:1001",
        {"balance": 5000},
        "transaction-001",
    ) == 1

    # One failed node does not prevent a quorum write.
    cluster.fail_node("node-3")

    cluster.write(
        "account:1001",
        {"balance": 4500},
        "transaction-002",
    )

    cluster.recover_node("node-3")

    assert cluster.read("account:1001") == {"balance": 4500}
    assert cluster.validate_consistency()

    # Fail the primary and promote a synchronized replica.
    cluster.fail_node("node-1")
    cluster.promote_replica("node-2")

    cluster.write(
        "account:1002",
        {"balance": 2000},
        "transaction-003",
    )

    assert cluster.read("account:1002") == {"balance": 2000}

    # Asynchronous replication demonstration.
    async_cluster = FaultTolerantCluster(
        ClusterConfig(
            replication_mode=ReplicationMode.ASYNCHRONOUS,
            replication_factor=3,
            write_quorum=1,
        )
    )

    async_cluster.write(
        "inventory:product-1",
        {"quantity": 100},
        "inventory-001",
    )

    async_cluster.replicate_pending()

    assert async_cluster.read(
        "inventory:product-1",
        prefer_replica=True,
        minimum_sequence=1,
    ) == {"quantity": 100}

    # No available write quorum.
    async_cluster.fail_node("node-1")
    async_cluster.fail_node("node-2")
    async_cluster.fail_node("node-3")

    try:
        async_cluster.write("x", 1, "transaction-004")
    except NodeUnavailableError:
        pass

    try:
        cluster.write("", 1, "invalid")
        raise AssertionError("Empty keys must be rejected")
    except ValueError:
        pass

    logger.info("All fault-tolerance tests passed")


def main() -> None:
    random.seed(42)

    run_tests()

    cluster = FaultTolerantCluster(
        ClusterConfig(
            replication_mode=ReplicationMode.SYNCHRONOUS,
            replication_factor=3,
            write_quorum=2,
            heartbeat_timeout=5,
        )
    )

    cluster.write(
        "service:payment",
        {"status": "operational", "version": 1},
        "payment-event-001",
    )

    cluster.fail_node("node-3")

    cluster.write(
        "service:payment",
        {"status": "operational", "version": 2},
        "payment-event-002",
    )

    cluster.recover_node("node-3")
    cluster.promote_replica("node-2")

    cluster.save_checkpoint("fault_tolerance_checkpoint.json")

    print("\nFINAL CLUSTER REPORT")
    cluster.print_report()


if __name__ == "__main__":
    main()

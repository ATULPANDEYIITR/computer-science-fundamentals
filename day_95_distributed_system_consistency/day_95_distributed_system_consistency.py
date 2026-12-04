#!/usr/bin/env python3
"""
Distributed System Consistency
A self-contained simulation of replicated storage, consistency models,
replication lag, quorum operations, availability, and failure recovery.

Run: python distributed_consistency.py
Python: 3.10+
Dependencies: Python standard library only.
"""

from __future__ import annotations

import random
import threading
import time
import unittest
from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from typing import Optional


class ConsistencyModel(Enum):
    STRONG = "strong"
    EVENTUAL = "eventual"
    CAUSAL = "causal"
    READ_YOUR_WRITES = "read_your_writes"
    MONOTONIC_READS = "monotonic_reads"


class NodeState(Enum):
    HEALTHY = "healthy"
    UNAVAILABLE = "unavailable"
    RECOVERING = "recovering"


class ConsistencyError(Exception):
    pass


class QuorumError(ConsistencyError):
    pass


class VersionConflict(ConsistencyError):
    pass


@dataclass(frozen=True)
class VersionedValue:
    key: str
    value: str
    version: int
    timestamp: float
    writer: str
    context: tuple[str, ...] = ()


@dataclass
class Replica:
    node_id: str
    state: NodeState = NodeState.HEALTHY
    data: dict[str, VersionedValue] = field(default_factory=dict)
    operation_count: int = 0

    def read(self, key: str) -> Optional[VersionedValue]:
        if self.state != NodeState.HEALTHY:
            raise ConnectionError(f"Replica {self.node_id} unavailable")
        self.operation_count += 1
        return self.data.get(key)

    def write(self, record: VersionedValue) -> None:
        if self.state != NodeState.HEALTHY:
            raise ConnectionError(f"Replica {self.node_id} unavailable")

        current = self.data.get(record.key)

        if current is None or record.version > current.version:
            self.data[record.key] = record
        elif record.version == current.version and record != current:
            raise VersionConflict(
                f"Conflicting values at version {record.version}"
            )

        self.operation_count += 1


class DistributedStore:
    """
    Replicated key-value store.

    N = number of replicas.
    W = required successful write acknowledgements.
    R = required successful read responses.

    The common quorum condition R + W > N prevents read/write
    quorum intersection gaps. It does not independently guarantee
    linearizability without coordination and correct leader semantics.
    """

    def __init__(
        self,
        node_count: int = 3,
        write_quorum: int = 2,
        read_quorum: int = 2,
    ):
        if node_count < 1:
            raise ValueError("At least one replica is required")

        if not 1 <= write_quorum <= node_count:
            raise ValueError("Invalid write quorum")

        if not 1 <= read_quorum <= node_count:
            raise ValueError("Invalid read quorum")

        self.replicas = [
            Replica(f"node-{i + 1}") for i in range(node_count)
        ]
        self.n = node_count
        self.w = write_quorum
        self.r = read_quorum
        self.sequence = 0
        self.lock = threading.RLock()
        self.pending: list[tuple[str, VersionedValue]] = []
        self.client_versions: dict[str, dict[str, int]] = defaultdict(dict)

    def _next_version(self) -> int:
        self.sequence += 1
        return self.sequence

    def _available(self) -> list[Replica]:
        return [
            replica
            for replica in self.replicas
            if replica.state == NodeState.HEALTHY
        ]

    def set_state(self, node_id: str, state: NodeState) -> None:
        with self.lock:
            replica = self._get_replica(node_id)
            replica.state = state

    def _get_replica(self, node_id: str) -> Replica:
        for replica in self.replicas:
            if replica.node_id == node_id:
                return replica
        raise KeyError(f"Unknown replica: {node_id}")

    def write(
        self,
        key: str,
        value: str,
        client_id: str = "client-1",
        model: ConsistencyModel = ConsistencyModel.STRONG,
    ) -> VersionedValue:
        if not key or not key.strip():
            raise ValueError("Key cannot be empty")

        if not isinstance(value, str):
            raise TypeError("Value must be a string")

        with self.lock:
            available = self._available()

            required = self.n if model == ConsistencyModel.STRONG else self.w

            if len(available) < required:
                raise QuorumError(
                    f"Write requires {required} replicas; "
                    f"only {len(available)} available"
                )

            version = self._next_version()
            context = ()

            if model == ConsistencyModel.CAUSAL:
                context = tuple(sorted(self.client_versions[client_id]))

            record = VersionedValue(
                key=key,
                value=value,
                version=version,
                timestamp=time.time(),
                writer=client_id,
                context=context,
            )

            acknowledgements = 0

            for replica in available:
                try:
                    replica.write(record)
                    acknowledgements += 1
                except (ConnectionError, VersionConflict):
                    continue

            if acknowledgements < required:
                # Failed quorum writes are not reported as successful.
                # A partial write may still have reached replicas.
                self.pending.append((key, record))
                raise QuorumError(
                    f"Write failed: {acknowledgements}/{required} "
                    "acknowledgements"
                )

            self.client_versions[client_id][key] = version

            # Eventual consistency allows replicas to receive updates later.
            for replica in self.replicas:
                if replica not in available:
                    self.pending.append((replica.node_id, record))

            return record

    def read(
        self,
        key: str,
        client_id: str = "client-1",
        model: ConsistencyModel = ConsistencyModel.STRONG,
    ) -> Optional[VersionedValue]:
        with self.lock:
            available = self._available()
            required = self.n if model == ConsistencyModel.STRONG else self.r

            if len(available) < required:
                raise QuorumError(
                    f"Read requires {required} replicas; "
                    f"only {len(available)} available"
                )

            responses: list[VersionedValue] = []

            for replica in available:
                try:
                    record = replica.read(key)
                    if record is not None:
                        responses.append(record)
                except ConnectionError:
                    continue

            if len(available) < required:
                raise QuorumError("Insufficient available read replicas")

            if not responses:
                return None

            latest = max(responses, key=lambda item: item.version)

            if model == ConsistencyModel.READ_YOUR_WRITES:
                expected = self.client_versions[client_id].get(key, 0)
                if latest.version < expected:
                    raise ConsistencyError(
                        "Read-your-writes guarantee cannot be satisfied"
                    )

            if model == ConsistencyModel.MONOTONIC_READS:
                expected = self.client_versions[client_id].get(key, 0)
                if latest.version < expected:
                    raise ConsistencyError("Monotonic read violation")

            # Repair stale replicas after identifying the newest version.
            for replica in available:
                current = replica.data.get(key)
                if current is None or current.version < latest.version:
                    replica.write(latest)

            return latest

    def synchronize(self) -> int:
        """
        Deliver queued updates to recovering replicas.
        Version checks prevent older data from overwriting newer data.
        """
        with self.lock:
            delivered = 0
            remaining = []

            for target, record in self.pending:
                try:
                    replica = self._get_replica(target)
                    if replica.state != NodeState.HEALTHY:
                        remaining.append((target, record))
                        continue
                    replica.write(record)
                    delivered += 1
                except (ConnectionError, KeyError):
                    remaining.append((target, record))

            self.pending = remaining
            return delivered

    def recover(self, node_id: str) -> int:
        with self.lock:
            replica = self._get_replica(node_id)
            replica.state = NodeState.HEALTHY
            return self.synchronize()

    def inspect(self, key: str) -> dict[str, Optional[str]]:
        with self.lock:
            return {
                replica.node_id: (
                    replica.data[key].value
                    if key in replica.data
                    else None
                )
                for replica in self.replicas
            }

    def metrics(self) -> dict:
        with self.lock:
            return {
                "replicas": self.n,
                "available": len(self._available()),
                "pending_replications": len(self.pending),
                "total_operations": sum(
                    node.operation_count for node in self.replicas
                ),
                "write_quorum": self.w,
                "read_quorum": self.r,
            }


@dataclass
class CausalEvent:
    event_id: str
    dependencies: set[str]
    value: str


class CausalTracker:
    """Tracks whether events can be applied after their dependencies."""

    def __init__(self):
        self.applied: set[str] = set()
        self.waiting: dict[str, CausalEvent] = {}

    def receive(self, event: CausalEvent) -> bool:
        if not event.event_id:
            raise ValueError("Event ID cannot be empty")

        if event.event_id in self.applied:
            return False

        if event.event_id in event.dependencies:
            raise ConsistencyError("An event cannot depend on itself")

        self.waiting[event.event_id] = event
        self._apply_ready()
        return event.event_id in self.applied

    def _apply_ready(self) -> None:
        changed = True

        while changed:
            changed = False

            for event_id, event in list(self.waiting.items()):
                if event.dependencies.issubset(self.applied):
                    self.applied.add(event_id)
                    del self.waiting[event_id]
                    changed = True


class DistributedConsistencyTests(unittest.TestCase):

    def test_quorum_write_and_read(self):
        store = DistributedStore(3, 2, 2)
        store.write("account", "100", model=ConsistencyModel.EVENTUAL)
        result = store.read("account", model=ConsistencyModel.EVENTUAL)
        self.assertEqual(result.value, "100")

    def test_unavailable_replica(self):
        store = DistributedStore(3, 2, 2)
        store.set_state("node-3", NodeState.UNAVAILABLE)
        record = store.write(
            "account", "200", model=ConsistencyModel.EVENTUAL
        )
        self.assertEqual(record.value, "200")

    def test_insufficient_quorum(self):
        store = DistributedStore(3, 2, 2)
        store.set_state("node-1", NodeState.UNAVAILABLE)
        store.set_state("node-2", NodeState.UNAVAILABLE)

        with self.assertRaises(QuorumError):
            store.write("account", "300", model=ConsistencyModel.EVENTUAL)

    def test_replica_recovery(self):
        store = DistributedStore(3, 2, 2)
        store.set_state("node-3", NodeState.UNAVAILABLE)
        store.write("account", "400", model=ConsistencyModel.EVENTUAL)
        store.recover("node-3")
        self.assertEqual(store.inspect("account")["node-3"], "400")

    def test_causal_dependencies(self):
        tracker = CausalTracker()
        second = CausalEvent("B", {"A"}, "second")
        self.assertFalse(tracker.receive(second))
        self.assertTrue(
            tracker.receive(CausalEvent("A", set(), "first"))
        )
        self.assertIn("B", tracker.applied)


def demonstrate() -> None:
    print("\nDISTRIBUTED SYSTEM CONSISTENCY")
    print("=" * 55)

    store = DistributedStore(node_count=3, write_quorum=2, read_quorum=2)

    print("\n1. Initial write")
    store.write("inventory:item-101", "stock=50")
    print(store.inspect("inventory:item-101"))

    print("\n2. Replica failure")
    store.set_state("node-3", NodeState.UNAVAILABLE)
    store.write(
        "inventory:item-101",
        "stock=45",
        model=ConsistencyModel.EVENTUAL,
    )
    print(store.inspect("inventory:item-101"))

    print("\n3. Replica recovery")
    delivered = store.recover("node-3")
    print("Updates delivered:", delivered)
    print(store.inspect("inventory:item-101"))

    print("\n4. Quorum read")
    result = store.read(
        "inventory:item-101",
        model=ConsistencyModel.EVENTUAL,
    )
    print("Latest value:", result.value if result else None)

    print("\n5. Causal event ordering")
    tracker = CausalTracker()
    tracker.receive(CausalEvent("payment", {"order"}, "payment processed"))
    tracker.receive(CausalEvent("order", set(), "order created"))
    print("Applied events:", sorted(tracker.applied))

    print("\n6. Operational metrics")
    for name, value in store.metrics().items():
        print(f"{name}: {value}")


if __name__ == "__main__":
    random.seed(42)
    demonstrate()

    print("\nRUNNING VALIDATION TESTS")
    unittest.main(argv=["distributed_consistency.py"], exit=False)

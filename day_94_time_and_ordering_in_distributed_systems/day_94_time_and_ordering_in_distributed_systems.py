#!/usr/bin/env python3
"""
Time and Ordering in Distributed Systems

Implements:
- Physical clocks and clock drift
- Clock offset and synchronization
- Lamport logical clocks
- Vector clocks
- Happens-before relationships
- Causal message delivery
- Concurrent event detection
- Distributed event ordering
- Event-log persistence
- Validation and automated tests

Python 3.10+
Uses only the standard library.
"""

from __future__ import annotations

import json
import logging
import random
import tempfile
import unittest

from dataclasses import dataclass, field, asdict
from enum import Enum
from pathlib import Path
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

logger = logging.getLogger("distributed_time")


class EventType(Enum):
    LOCAL = "LOCAL"
    SEND = "SEND"
    RECEIVE = "RECEIVE"
    SYNC = "SYNC"


class ClockError(Exception):
    pass


class CausalityError(Exception):
    pass


@dataclass(frozen=True)
class PhysicalTimestamp:
    wall_time: float
    node_id: str


@dataclass
class ClockConfiguration:
    offset: float = 0.0
    drift_rate: float = 0.0
    uncertainty: float = 0.0

    def __post_init__(self):
        if self.uncertainty < 0:
            raise ValueError("Uncertainty cannot be negative")


class PhysicalClock:
    """
    Models a physical clock with offset and frequency drift.

    The clock is an approximation of real hardware time.
    """

    def __init__(
        self,
        node_id: str,
        configuration: ClockConfiguration
    ):
        self.node_id = node_id
        self.configuration = configuration

    def read(self, real_time: float) -> PhysicalTimestamp:
        if real_time < 0:
            raise ValueError("Real time cannot be negative")

        local_time = (
            real_time
            + self.configuration.offset
            + real_time * self.configuration.drift_rate
        )

        return PhysicalTimestamp(local_time, self.node_id)

    def synchronize(self, measured_offset: float) -> None:
        if not isinstance(measured_offset, (int, float)):
            raise TypeError("Offset must be numeric")

        self.configuration.offset -= measured_offset


class LamportClock:
    """
    Lamport logical clock.

    Local event: increment counter.
    Send event: increment counter and attach timestamp.
    Receive event: max(local, received) + 1.
    """

    def __init__(self, node_id: str):
        self.node_id = node_id
        self.counter = 0

    def tick(self) -> int:
        self.counter += 1
        return self.counter

    def send(self) -> int:
        return self.tick()

    def receive(self, received_timestamp: int) -> int:
        if received_timestamp < 0:
            raise ClockError("Invalid received timestamp")

        self.counter = max(
            self.counter,
            received_timestamp
        ) + 1

        return self.counter


@dataclass
class VectorClock:
    node_id: str
    members: tuple[str, ...]
    values: dict[str, int] = field(default_factory=dict)

    def __post_init__(self):
        if self.node_id not in self.members:
            raise ValueError("Node is not part of the cluster")

        if len(set(self.members)) != len(self.members):
            raise ValueError("Duplicate cluster members")

        if not self.values:
            self.values = {node: 0 for node in self.members}

        if set(self.values) != set(self.members):
            raise ValueError("Vector dimensions do not match cluster")

        if any(value < 0 for value in self.values.values()):
            raise ValueError("Vector components cannot be negative")

    def tick(self) -> dict[str, int]:
        self.values[self.node_id] += 1
        return self.snapshot()

    def snapshot(self) -> dict[str, int]:
        return dict(self.values)

    def receive(self, remote: dict[str, int]) -> dict[str, int]:
        if set(remote) != set(self.members):
            raise ClockError("Incompatible vector clock")

        if any(value < 0 for value in remote.values()):
            raise ClockError("Invalid vector component")

        self.values = {
            node: max(self.values[node], remote[node])
            for node in self.members
        }

        self.values[self.node_id] += 1

        return self.snapshot()

    def compare(self, other: VectorClock) -> str:
        if self.members != other.members:
            raise ClockError("Cannot compare different clusters")

        less = all(
            self.values[n] <= other.values[n]
            for n in self.members
        )
        greater = all(
            self.values[n] >= other.values[n]
            for n in self.members
        )

        strictly_less = self.values != other.values

        if less and strictly_less:
            return "BEFORE"

        if greater and strictly_less:
            return "AFTER"

        if self.values == other.values:
            return "EQUAL"

        return "CONCURRENT"


@dataclass
class DistributedEvent:
    event_id: str
    node_id: str
    event_type: EventType
    physical_time: float
    lamport_time: int
    vector_time: dict[str, int]
    message_id: Optional[str] = None


class DistributedNode:
    def __init__(
        self,
        node_id: str,
        cluster_members: tuple[str, ...],
        clock_config: Optional[ClockConfiguration] = None
    ):
        self.node_id = node_id

        self.physical_clock = PhysicalClock(
            node_id,
            clock_config or ClockConfiguration()
        )

        self.lamport_clock = LamportClock(node_id)

        self.vector_clock = VectorClock(
            node_id,
            cluster_members
        )

        self.events: list[DistributedEvent] = []

    def record(
        self,
        event_type: EventType,
        real_time: float,
        message_id: Optional[str] = None
    ) -> DistributedEvent:

        physical = self.physical_clock.read(real_time)
        lamport = self.lamport_clock.tick()
        vector = self.vector_clock.tick()

        event = DistributedEvent(
            event_id=f"{self.node_id}-{len(self.events) + 1}",
            node_id=self.node_id,
            event_type=event_type,
            physical_time=physical.wall_time,
            lamport_time=lamport,
            vector_time=vector,
            message_id=message_id
        )

        self.events.append(event)
        return event

    def send(
        self,
        message_id: str,
        real_time: float
    ) -> DistributedEvent:

        if not message_id:
            raise ValueError("Message ID is required")

        return self.record(
            EventType.SEND,
            real_time,
            message_id
        )

    def receive(
        self,
        message: DistributedEvent,
        real_time: float
    ) -> DistributedEvent:

        if message.event_type != EventType.SEND:
            raise CausalityError("Only send events can be received")

        self.lamport_clock.receive(message.lamport_time)
        self.vector_clock.receive(message.vector_time)

        physical = self.physical_clock.read(real_time)

        event = DistributedEvent(
            event_id=f"{self.node_id}-{len(self.events) + 1}",
            node_id=self.node_id,
            event_type=EventType.RECEIVE,
            physical_time=physical.wall_time,
            lamport_time=self.lamport_clock.tick(),
            vector_time=self.vector_clock.tick(),
            message_id=message.message_id
        )

        self.events.append(event)
        return event


class DistributedSystem:
    def __init__(self, nodes: list[DistributedNode]):
        self.nodes = {node.node_id: node for node in nodes}

        if not self.nodes:
            raise ValueError("At least one node is required")

    def events(self) -> list[DistributedEvent]:
        return [
            event
            for node in self.nodes.values()
            for event in node.events
        ]

    def causal_order(self) -> list[DistributedEvent]:
        """
        Topological ordering using vector-clock relationships.

        Concurrent events are ordered deterministically by node ID
        and event ID. This tie-break does not imply causality.
        """
        events = self.events()

        return sorted(
            events,
            key=lambda event: (
                sum(event.vector_time.values()),
                event.node_id,
                event.event_id
            )
        )

    def save(self, filepath: Path) -> None:
        data = [
            {
                **asdict(event),
                "event_type": event.event_type.value
            }
            for event in self.events()
        ]

        filepath.write_text(
            json.dumps(data, indent=2),
            encoding="utf-8"
        )

    @staticmethod
    def load(filepath: Path) -> list[dict]:
        return json.loads(
            filepath.read_text(encoding="utf-8")
        )


def demonstrate():
    members = ("node-A", "node-B", "node-C")

    node_a = DistributedNode(
        "node-A",
        members,
        ClockConfiguration(offset=2.5, drift_rate=0.0001)
    )

    node_b = DistributedNode(
        "node-B",
        members,
        ClockConfiguration(offset=-1.2, drift_rate=-0.00005)
    )

    node_c = DistributedNode("node-C", members)

    system = DistributedSystem([node_a, node_b, node_c])

    event_a1 = node_a.record(EventType.LOCAL, 10.0)
    message = node_a.send("MSG-001", 11.0)

    event_b1 = node_b.record(EventType.LOCAL, 11.5)
    received = node_b.receive(message, 12.0)

    event_c1 = node_c.record(EventType.LOCAL, 13.0)

    print("\nPHYSICAL CLOCKS")
    for event in [event_a1, event_b1, received]:
        print(
            event.node_id,
            f"{event.physical_time:.6f}"
        )

    print("\nLAMPORT CLOCKS")
    for event in system.events():
        print(event.event_id, event.lamport_time)

    print("\nVECTOR CLOCKS")
    for event in system.events():
        print(event.event_id, event.vector_time)

    vector_a = VectorClock("node-A", members)
    vector_b = VectorClock("node-B", members)

    vector_a.tick()
    vector_b.tick()

    print(
        "\nIndependent events:",
        vector_a.compare(vector_b)
    )

    print("\nDETERMINISTIC EVENT ORDER")
    for event in system.causal_order():
        print(
            event.event_id,
            event.event_type.value,
            event.lamport_time
        )

    with tempfile.TemporaryDirectory() as directory:
        filepath = Path(directory) / "events.json"
        system.save(filepath)

        restored = system.load(filepath)
        print("\nPersisted events:", len(restored))


class ClockTests(unittest.TestCase):

    def test_lamport_receive(self):
        clock = LamportClock("A")
        self.assertEqual(clock.tick(), 1)
        self.assertEqual(clock.receive(5), 6)

    def test_vector_causality(self):
        members = ("A", "B")

        a = VectorClock("A", members)
        b = VectorClock("B", members)

        a.tick()
        b.receive(a.snapshot())

        self.assertEqual(a.compare(b), "BEFORE")

    def test_concurrent_events(self):
        members = ("A", "B")

        a = VectorClock("A", members)
        b = VectorClock("B", members)

        a.tick()
        b.tick()

        self.assertEqual(a.compare(b), "CONCURRENT")

    def test_invalid_timestamp(self):
        clock = LamportClock("A")

        with self.assertRaises(ClockError):
            clock.receive(-1)

    def test_physical_clock(self):
        clock = PhysicalClock(
            "A",
            ClockConfiguration(offset=2.0)
        )

        self.assertAlmostEqual(
            clock.read(10.0).wall_time,
            12.0
        )


if __name__ == "__main__":
    demonstrate()

    print("\nAUTOMATED TESTS")
    unittest.main(argv=[""], exit=False)

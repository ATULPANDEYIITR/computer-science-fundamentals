from __future__ import annotations

import hashlib
import json
import logging
import random
import time
import uuid
from collections import defaultdict, deque
from dataclasses import asdict, dataclass, field
from enum import Enum
from typing import Any, Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
logger = logging.getLogger("distributed_system")


class NodeState(Enum):
    ACTIVE = "active"
    SUSPECTED = "suspected"
    FAILED = "failed"
    RECOVERING = "recovering"


class MessageState(Enum):
    PENDING = "pending"
    DELIVERED = "delivered"
    FAILED = "failed"


class ConsistencyLevel(Enum):
    ONE = 1
    QUORUM = 2
    ALL = 3


class DistributedSystemError(Exception):
    pass


class NodeUnavailableError(DistributedSystemError):
    pass


class MessageValidationError(DistributedSystemError):
    pass


class QuorumError(DistributedSystemError):
    pass


@dataclass
class Message:
    message_id: str
    sender_id: str
    receiver_id: str
    payload: dict[str, Any]
    created_at: float = field(default_factory=time.time)
    attempts: int = 0
    state: MessageState = MessageState.PENDING

    def validate(self) -> None:
        if not self.message_id:
            raise MessageValidationError("Message ID is required")
        if not self.sender_id or not self.receiver_id:
            raise MessageValidationError("Sender and receiver are required")
        if not isinstance(self.payload, dict):
            raise MessageValidationError("Payload must be a dictionary")
        if len(json.dumps(self.payload)) > 65536:
            raise MessageValidationError("Payload exceeds 64 KB")


@dataclass
class Node:
    node_id: str
    address: str
    state: NodeState = NodeState.ACTIVE
    last_heartbeat: float = field(default_factory=time.time)
    received_messages: dict[str, dict[str, Any]] = field(default_factory=dict)
    message_queue: deque = field(default_factory=deque)

    def heartbeat(self) -> None:
        if self.state not in (NodeState.FAILED, NodeState.RECOVERING):
            self.last_heartbeat = time.time()
            self.state = NodeState.ACTIVE

    def receive(self, message: Message) -> bool:
        if self.state != NodeState.ACTIVE:
            raise NodeUnavailableError(
                f"Node {self.node_id} is not active"
            )

        # Idempotency prevents repeated delivery from repeating processing.
        if message.message_id in self.received_messages:
            logger.info("Duplicate message ignored: %s", message.message_id)
            return False

        self.message_queue.append(message)
        return True

    def process(self) -> int:
        processed = 0

        if self.state != NodeState.ACTIVE:
            return processed

        while self.message_queue:
            message = self.message_queue.popleft()

            if message.message_id in self.received_messages:
                continue

            self.received_messages[message.message_id] = message.payload
            processed += 1

        return processed

    def recover(self) -> None:
        self.state = NodeState.RECOVERING
        self.heartbeat()
        logger.info("Node recovered: %s", self.node_id)


class MessageBroker:
    """
    Simulates asynchronous message delivery.

    Messages are queued before delivery. Delivery is at-least-once:
    receivers must use message IDs for idempotent processing.
    """

    def __init__(self, max_retries: int = 3):
        if max_retries < 0:
            raise ValueError("max_retries cannot be negative")

        self.max_retries = max_retries
        self.pending: deque[Message] = deque()
        self.dead_letter_queue: list[Message] = []
        self.delivery_count = 0

    def publish(self, message: Message) -> None:
        message.validate()
        self.pending.append(message)
        logger.info("Published message %s", message.message_id)

    def deliver(self, nodes: dict[str, Node]) -> None:
        current_batch = len(self.pending)

        for _ in range(current_batch):
            message = self.pending.popleft()
            receiver = nodes.get(message.receiver_id)

            if receiver is None:
                message.state = MessageState.FAILED
                self.dead_letter_queue.append(message)
                continue

            try:
                message.attempts += 1
                receiver.receive(message)
                message.state = MessageState.DELIVERED
                self.delivery_count += 1

            except NodeUnavailableError:
                if message.attempts <= self.max_retries:
                    self.pending.append(message)
                    logger.warning(
                        "Retry %d for message %s",
                        message.attempts,
                        message.message_id
                    )
                else:
                    message.state = MessageState.FAILED
                    self.dead_letter_queue.append(message)


class FailureDetector:
    """
    Timeout-based failure detector.

    A timeout indicates suspicion, not mathematical proof of failure.
    Network delay and process failure cannot always be distinguished.
    """

    def __init__(self, timeout_seconds: float = 10.0):
        if timeout_seconds <= 0:
            raise ValueError("Timeout must be positive")
        self.timeout_seconds = timeout_seconds

    def inspect(
        self,
        nodes: dict[str, Node],
        current_time: Optional[float] = None
    ) -> dict[str, NodeState]:
        now = current_time if current_time is not None else time.time()
        result = {}

        for node in nodes.values():
            if node.state in (NodeState.FAILED, NodeState.RECOVERING):
                result[node.node_id] = node.state
                continue

            elapsed = now - node.last_heartbeat

            if elapsed < 0:
                raise ValueError("Current time precedes heartbeat time")

            if elapsed > self.timeout_seconds:
                node.state = NodeState.SUSPECTED

            result[node.node_id] = node.state

        return result


class DistributedKeyValueStore:
    """
    In-memory replicated key-value store.

    A write succeeds when the requested number of active replicas
    acknowledge the operation. Each replica tracks its own version.
    """

    def __init__(
        self,
        nodes: dict[str, Node],
        replication_factor: int = 3
    ):
        if replication_factor < 1:
            raise ValueError("Replication factor must be positive")

        self.nodes = nodes
        self.replication_factor = replication_factor
        self.data: dict[str, dict[str, tuple[int, Any]]] = defaultdict(dict)
        self.version = 0

    def write(
        self,
        key: str,
        value: Any,
        consistency: ConsistencyLevel = ConsistencyLevel.QUORUM
    ) -> dict[str, Any]:
        if not key or len(key) > 256:
            raise ValueError("Invalid key")

        active_nodes = [
            node for node in self.nodes.values()
            if node.state == NodeState.ACTIVE
        ]

        replicas = min(self.replication_factor, len(self.nodes))
        required = {
            ConsistencyLevel.ONE: 1,
            ConsistencyLevel.QUORUM: replicas // 2 + 1,
            ConsistencyLevel.ALL: replicas
        }[consistency]

        if len(active_nodes) < required:
            raise QuorumError(
                f"Write requires {required} acknowledgements; "
                f"only {len(active_nodes)} active nodes"
            )

        self.version += 1
        record = {
            "key": key,
            "value": value,
            "version": self.version,
            "checksum": hashlib.sha256(
                json.dumps(value, sort_keys=True, default=str).encode()
            ).hexdigest()
        }

        # Deterministic placement makes repeated runs reproducible.
        selected = sorted(
            active_nodes,
            key=lambda node: hashlib.sha256(
                f"{key}:{node.node_id}".encode()
            ).hexdigest()
        )[:replicas]

        acknowledgements = []

        for node in selected:
            self.data[node.node_id][key] = (
                self.version,
                value
            )
            acknowledgements.append(node.node_id)

        if len(acknowledgements) < required:
            raise QuorumError("Insufficient write acknowledgements")

        return {
            **record,
            "acknowledgements": acknowledgements,
            "required_acknowledgements": required
        }

    def read(self, key: str) -> Optional[dict[str, Any]]:
        candidates = []

        for node_id, records in self.data.items():
            node = self.nodes.get(node_id)

            if node and node.state == NodeState.ACTIVE:
                if key in records:
                    version, value = records[key]
                    candidates.append((version, value, node_id))

        if not candidates:
            return None

        version, value, source = max(candidates, key=lambda item: item[0])

        return {
            "key": key,
            "value": value,
            "version": version,
            "source_node": source
        }

    def repair(self, key: str) -> int:
        """
        Copy the newest available value to active nodes.

        This is a simplified read-repair mechanism, not consensus.
        """
        latest = self.read(key)

        if latest is None:
            return 0

        repaired = 0

        for node in self.nodes.values():
            if node.state == NodeState.ACTIVE:
                existing = self.data[node.node_id].get(key)

                if existing is None or existing[0] < latest["version"]:
                    self.data[node.node_id][key] = (
                        latest["version"],
                        latest["value"]
                    )
                    repaired += 1

        return repaired


class DistributedCluster:
    def __init__(self):
        self.nodes: dict[str, Node] = {}
        self.broker = MessageBroker(max_retries=3)
        self.failure_detector = FailureDetector(timeout_seconds=10)
        self.store: Optional[DistributedKeyValueStore] = None

    def add_node(self, node_id: str, address: str) -> Node:
        if node_id in self.nodes:
            raise ValueError(f"Node already exists: {node_id}")

        if not node_id or not address:
            raise ValueError("Node ID and address are required")

        node = Node(node_id=node_id, address=address)
        self.nodes[node_id] = node
        self.store = DistributedKeyValueStore(
            self.nodes,
            replication_factor=min(3, len(self.nodes))
        )
        return node

    def send(
        self,
        sender_id: str,
        receiver_id: str,
        payload: dict[str, Any]
    ) -> str:
        sender = self.nodes.get(sender_id)

        if sender is None or sender.state != NodeState.ACTIVE:
            raise NodeUnavailableError("Sender is unavailable")

        message = Message(
            message_id=str(uuid.uuid4()),
            sender_id=sender_id,
            receiver_id=receiver_id,
            payload=payload
        )

        self.broker.publish(message)
        return message.message_id

    def simulate_failure(self, node_id: str) -> None:
        node = self.nodes.get(node_id)

        if node is None:
            raise ValueError("Unknown node")

        node.state = NodeState.FAILED
        logger.warning("Node failure simulated: %s", node_id)

    def recover_node(self, node_id: str) -> None:
        node = self.nodes.get(node_id)

        if node is None:
            raise ValueError("Unknown node")

        node.recover()

    def status(self) -> dict[str, Any]:
        return {
            "total_nodes": len(self.nodes),
            "active_nodes": sum(
                n.state == NodeState.ACTIVE
                for n in self.nodes.values()
            ),
            "failed_nodes": sum(
                n.state == NodeState.FAILED
                for n in self.nodes.values()
            ),
            "pending_messages": len(self.broker.pending),
            "dead_letters": len(self.broker.dead_letter_queue)
        }


def run_demo() -> None:
    cluster = DistributedCluster()

    for index in range(1, 5):
        cluster.add_node(
            f"node-{index}",
            f"10.0.0.{index}:9000"
        )

    print("\n1. Initial cluster")
    print(json.dumps(cluster.status(), indent=2))

    print("\n2. Asynchronous communication")
    message_id = cluster.send(
        "node-1",
        "node-2",
        {"operation": "CREATE", "resource": "customer-101"}
    )

    cluster.broker.deliver(cluster.nodes)
    processed = cluster.nodes["node-2"].process()

    assert processed == 1
    assert message_id in cluster.nodes["node-2"].received_messages

    print("Message processed:", message_id)

    print("\n3. Duplicate delivery")
    duplicate = Message(
        message_id=message_id,
        sender_id="node-1",
        receiver_id="node-2",
        payload={"operation": "CREATE", "resource": "customer-101"}
    )

    assert cluster.nodes["node-2"].receive(duplicate) is False
    print("Duplicate safely ignored")

    print("\n4. Replicated storage")
    result = cluster.store.write(
        "customer-101",
        {"name": "Ananya", "balance": 5000},
        ConsistencyLevel.QUORUM
    )

    print(json.dumps(result, indent=2))
    print(json.dumps(cluster.store.read("customer-101"), indent=2))

    print("\n5. Node failure")
    cluster.simulate_failure("node-4")

    try:
        cluster.store.write(
            "customer-102",
            {"name": "Rahul"},
            ConsistencyLevel.ALL
        )
    except QuorumError as error:
        print("Expected consistency failure:", error)

    print("\n6. Message retry")
    cluster.send(
        "node-1",
        "node-4",
        {"operation": "UPDATE", "resource": "customer-101"}
    )

    cluster.broker.deliver(cluster.nodes)
    print("Pending after retry:", len(cluster.broker.pending))

    print("\n7. Node recovery")
    cluster.recover_node("node-4")
    cluster.broker.deliver(cluster.nodes)
    cluster.nodes["node-4"].process()

    print("Pending after recovery:", len(cluster.broker.pending))

    print("\n8. Replication repair")
    repaired = cluster.store.repair("customer-101")
    print("Replica copies repaired:", repaired)

    print("\n9. Failure detection")
    states = cluster.failure_detector.inspect(
        cluster.nodes,
        current_time=time.time() + 15
    )
    print({
        node_id: state.value
        for node_id, state in states.items()
    })

    print("\n10. Final cluster status")
    print(json.dumps(cluster.status(), indent=2))


def run_tests() -> None:
    cluster = DistributedCluster()

    for i in range(3):
        cluster.add_node(f"test-{i}", f"127.0.0.{i + 1}")

    assert len(cluster.nodes) == 3

    message_id = cluster.send(
        "test-0",
        "test-1",
        {"test": True}
    )

    cluster.broker.deliver(cluster.nodes)
    assert cluster.nodes["test-1"].process() == 1
    assert cluster.nodes["test-1"].process() == 0

    assert message_id in cluster.nodes["test-1"].received_messages

    result = cluster.store.write(
        "test-key",
        "test-value",
        ConsistencyLevel.QUORUM
    )
    assert len(result["acknowledgements"]) == 3

    assert cluster.store.read("test-key")["value"] == "test-value"

    cluster.simulate_failure("test-2")

    try:
        cluster.store.write("another-key", 123, ConsistencyLevel.ALL)
        raise AssertionError("ALL consistency should fail")
    except QuorumError:
        pass

    cluster.recover_node("test-2")

    assert cluster.nodes["test-2"].state == NodeState.ACTIVE

    try:
        Message(
            "",
            "test-0",
            "test-1",
            {}
        ).validate()
        raise AssertionError("Invalid message should fail")
    except MessageValidationError:
        pass

    print("All tests passed.")


if __name__ == "__main__":
    run_demo()
    run_tests()

#!/usr/bin/env python3
"""
Distributed System Architecture
Client-Server, Peer-to-Peer, Microservices, and Distributed Components.

A self-contained simulation covering:
- Client-server request processing
- Peer-to-peer message exchange and replication
- Microservice communication
- Service discovery and load balancing
- Circuit breakers and retries
- Distributed health monitoring
- Event-driven communication
- Failure handling and consistency checks

Runtime: Python 3.10+
Dependencies: Python standard library only
"""

from __future__ import annotations

import hashlib
import json
import logging
import random
import threading
import time
import uuid

from collections import defaultdict, deque
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s: %(message)s",
)
logger = logging.getLogger("distributed-system")


# ============================================================
# 1. DOMAIN TYPES
# ============================================================

class NodeState(Enum):
    HEALTHY = "healthy"
    DEGRADED = "degraded"
    UNAVAILABLE = "unavailable"


class CircuitState(Enum):
    CLOSED = "closed"
    OPEN = "open"
    HALF_OPEN = "half_open"


class MessageType(Enum):
    REQUEST = "request"
    RESPONSE = "response"
    REPLICATION = "replication"
    EVENT = "event"


@dataclass(frozen=True)
class Message:
    message_id: str
    source: str
    destination: str
    message_type: MessageType
    payload: dict[str, Any]
    created_at: float = field(default_factory=time.time)


@dataclass
class ServiceResponse:
    success: bool
    data: Any = None
    error: str | None = None
    service: str | None = None
    latency_ms: float = 0.0


# ============================================================
# 2. CLIENT-SERVER ARCHITECTURE
# ============================================================

class ApplicationServer:
    """Processes client requests using a server-side handler."""

    def __init__(self, server_id: str):
        self.server_id = server_id
        self.state = NodeState.HEALTHY
        self.request_count = 0
        self.handlers: dict[str, Callable] = {
            "get_status": self.get_status,
            "calculate": self.calculate,
        }

    def get_status(self, payload: dict) -> dict:
        return {
            "server": self.server_id,
            "state": self.state.value,
            "requests": self.request_count,
        }

    def calculate(self, payload: dict) -> dict:
        a = payload.get("a")
        b = payload.get("b")

        if not isinstance(a, (int, float)) or isinstance(a, bool):
            raise ValueError("Parameter a must be numeric")

        if not isinstance(b, (int, float)) or isinstance(b, bool):
            raise ValueError("Parameter b must be numeric")

        return {"result": a + b}

    def handle(self, operation: str, payload: dict) -> ServiceResponse:
        start = time.perf_counter()

        if self.state == NodeState.UNAVAILABLE:
            return ServiceResponse(
                False, error="Server unavailable",
                service=self.server_id
            )

        try:
            handler = self.handlers.get(operation)

            if handler is None:
                raise ValueError("Unknown operation")

            self.request_count += 1
            result = handler(payload)

            return ServiceResponse(
                True,
                data=result,
                service=self.server_id,
                latency_ms=(time.perf_counter() - start) * 1000,
            )

        except (ValueError, TypeError) as exc:
            return ServiceResponse(
                False,
                error=str(exc),
                service=self.server_id,
                latency_ms=(time.perf_counter() - start) * 1000,
            )


class Client:
    """Sends requests to a server without accessing its internals."""

    def __init__(self, client_id: str):
        self.client_id = client_id

    def request(
        self,
        server: ApplicationServer,
        operation: str,
        payload: dict,
    ) -> ServiceResponse:
        return server.handle(operation, payload)


# ============================================================
# 3. PEER-TO-PEER ARCHITECTURE
# ============================================================

class PeerNode:
    """Maintains local data and communicates directly with peers."""

    def __init__(self, peer_id: str):
        self.peer_id = peer_id
        self.peers: dict[str, PeerNode] = {}
        self.data: dict[str, tuple[int, Any]] = {}
        self.sequence = 0
        self.state = NodeState.HEALTHY

    def connect(self, peer: PeerNode) -> None:
        if peer.peer_id == self.peer_id:
            raise ValueError("A peer cannot connect to itself")

        self.peers[peer.peer_id] = peer
        peer.peers[self.peer_id] = self

    def disconnect(self, peer_id: str) -> None:
        peer = self.peers.pop(peer_id, None)

        if peer:
            peer.peers.pop(self.peer_id, None)

    def publish(self, key: str, value: Any) -> None:
        if not key or len(key) > 128:
            raise ValueError("Invalid data key")

        self.sequence += 1
        version = self.sequence
        self.data[key] = (version, value)

        # Send replication directly to connected peers.
        message = Message(
            str(uuid.uuid4()),
            self.peer_id,
            "*",
            MessageType.REPLICATION,
            {"key": key, "version": version, "value": value},
        )

        for peer in list(self.peers.values()):
            peer.receive(message)

    def receive(self, message: Message) -> None:
        if self.state == NodeState.UNAVAILABLE:
            return

        payload = message.payload
        key = payload.get("key")
        version = payload.get("version")

        if not isinstance(key, str) or not isinstance(version, int):
            logger.warning("Rejected malformed replication message")
            return

        current = self.data.get(key)

        if current is None or version > current[0]:
            self.data[key] = (version, payload.get("value"))

    def read(self, key: str) -> Any:
        entry = self.data.get(key)
        return entry[1] if entry else None


# ============================================================
# 4. SERVICE DISCOVERY AND LOAD BALANCING
# ============================================================

class ServiceRegistry:
    """Registers service instances and resolves available instances."""

    def __init__(self):
        self.services: dict[str, list[ApplicationServer]] = defaultdict(list)
        self._index: dict[str, int] = defaultdict(int)

    def register(self, name: str, server: ApplicationServer) -> None:
        if not name.strip():
            raise ValueError("Service name cannot be empty")

        instances = self.services[name]

        if all(item.server_id != server.server_id for item in instances):
            instances.append(server)

    def unregister(self, name: str, server_id: str) -> None:
        self.services[name] = [
            server for server in self.services[name]
            if server.server_id != server_id
        ]

    def resolve(self, name: str) -> ApplicationServer:
        instances = [
            server
            for server in self.services.get(name, [])
            if server.state != NodeState.UNAVAILABLE
        ]

        if not instances:
            raise ConnectionError(f"No healthy instances for {name}")

        index = self._index[name] % len(instances)
        self._index[name] += 1

        return instances[index]


# ============================================================
# 5. CIRCUIT BREAKER
# ============================================================

class CircuitBreaker:
    """
    Prevents repeated requests to a failing dependency.

    CLOSED: requests are permitted.
    OPEN: requests are rejected temporarily.
    HALF_OPEN: one trial request is permitted.
    """

    def __init__(
        self,
        failure_threshold: int = 3,
        recovery_timeout: float = 5.0,
    ):
        if failure_threshold < 1 or recovery_timeout <= 0:
            raise ValueError("Invalid circuit breaker configuration")

        self.failure_threshold = failure_threshold
        self.recovery_timeout = recovery_timeout
        self.failure_count = 0
        self.state = CircuitState.CLOSED
        self.opened_at = 0.0
        self._trial_in_progress = False
        self._lock = threading.Lock()

    def allow_request(self) -> bool:
        with self._lock:
            if self.state == CircuitState.CLOSED:
                return True

            if self.state == CircuitState.OPEN:
                if time.monotonic() - self.opened_at < self.recovery_timeout:
                    return False

                self.state = CircuitState.HALF_OPEN
                self._trial_in_progress = False

            if self.state == CircuitState.HALF_OPEN:
                if self._trial_in_progress:
                    return False

                self._trial_in_progress = True
                return True

            return False

    def record_success(self) -> None:
        with self._lock:
            self.failure_count = 0
            self.state = CircuitState.CLOSED
            self._trial_in_progress = False

    def record_failure(self) -> None:
        with self._lock:
            self.failure_count += 1
            self._trial_in_progress = False

            if (
                self.state == CircuitState.HALF_OPEN
                or self.failure_count >= self.failure_threshold
            ):
                self.state = CircuitState.OPEN
                self.opened_at = time.monotonic()


# ============================================================
# 6. MICROSERVICE ARCHITECTURE
# ============================================================

class Microservice:
    def __init__(
        self,
        name: str,
        handler: Callable[[dict], Any],
    ):
        self.name = name
        self.handler = handler
        self.state = NodeState.HEALTHY
        self.circuit = CircuitBreaker()
        self.processed_requests = 0

    def execute(self, payload: dict) -> ServiceResponse:
        start = time.perf_counter()

        if not self.circuit.allow_request():
            return ServiceResponse(
                False,
                error="Circuit breaker is open",
                service=self.name,
            )

        if self.state == NodeState.UNAVAILABLE:
            self.circuit.record_failure()
            return ServiceResponse(
                False,
                error="Service unavailable",
                service=self.name,
            )

        try:
            result = self.handler(payload)
            self.processed_requests += 1
            self.circuit.record_success()

            return ServiceResponse(
                True,
                data=result,
                service=self.name,
                latency_ms=(time.perf_counter() - start) * 1000,
            )

        except Exception as exc:
            self.circuit.record_failure()
            logger.error("%s failed: %s", self.name, exc)

            return ServiceResponse(
                False,
                error=str(exc),
                service=self.name,
                latency_ms=(time.perf_counter() - start) * 1000,
            )


class MicroserviceGateway:
    """Coordinates independently deployed service instances."""

    def __init__(self, registry: ServiceRegistry):
        self.registry = registry

    def call(
        self,
        service_name: str,
        operation: str,
        payload: dict,
        retries: int = 1,
    ) -> ServiceResponse:
        if not 0 <= retries <= 3:
            raise ValueError("Retries must be between 0 and 3")

        last_error = "Request failed"

        for attempt in range(retries + 1):
            try:
                instance = self.registry.resolve(service_name)
                response = instance.handle(operation, payload)

                if response.success:
                    return response

                last_error = response.error or last_error

            except ConnectionError as exc:
                last_error = str(exc)

            if attempt < retries:
                time.sleep(0.01 * (2 ** attempt))

        return ServiceResponse(False, error=last_error)


# ============================================================
# 7. EVENT-DRIVEN DISTRIBUTED COMPONENTS
# ============================================================

class EventBus:
    """In-process event bus illustrating publish-subscribe semantics."""

    def __init__(self):
        self.subscribers: dict[str, list[Callable]] = defaultdict(list)
        self.dead_letters: deque[dict] = deque(maxlen=100)

    def subscribe(self, event_type: str, callback: Callable) -> None:
        if not callable(callback):
            raise TypeError("Subscriber must be callable")

        self.subscribers[event_type].append(callback)

    def publish(self, event_type: str, payload: dict) -> int:
        delivered = 0

        for callback in self.subscribers.get(event_type, []):
            try:
                callback(payload)
                delivered += 1
            except Exception as exc:
                self.dead_letters.append({
                    "event": event_type,
                    "payload": payload,
                    "error": str(exc),
                })

        return delivered


# ============================================================
# 8. CONSISTENT HASHING
# ============================================================

class ConsistentHashRing:
    """
    Maps keys to distributed nodes.

    Virtual nodes improve distribution when physical nodes differ
    in capacity or when the cluster is small.
    """

    def __init__(self, replicas: int = 50):
        if replicas < 1:
            raise ValueError("Replicas must be positive")

        self.replicas = replicas
        self.ring: dict[int, str] = {}
        self.positions: list[int] = []

    @staticmethod
    def hash_value(value: str) -> int:
        digest = hashlib.sha256(value.encode()).hexdigest()
        return int(digest, 16)

    def add_node(self, node_id: str) -> None:
        if not node_id:
            raise ValueError("Node ID cannot be empty")

        for index in range(self.replicas):
            position = self.hash_value(f"{node_id}:{index}")

            if position not in self.ring:
                self.ring[position] = node_id
                self.positions.append(position)

        self.positions.sort()

    def remove_node(self, node_id: str) -> None:
        self.ring = {
            position: node
            for position, node in self.ring.items()
            if node != node_id
        }
        self.positions = sorted(self.ring)

    def get_node(self, key: str) -> str:
        if not self.positions:
            raise RuntimeError("Hash ring has no nodes")

        position = self.hash_value(key)

        import bisect
        index = bisect.bisect_left(self.positions, position)

        if index == len(self.positions):
            index = 0

        return self.ring[self.positions[index]]


# ============================================================
# 9. DISTRIBUTED SYSTEM DEMONSTRATION
# ============================================================

def demonstrate_client_server() -> None:
    print("\n--- CLIENT-SERVER ---")

    server = ApplicationServer("application-server-01")
    client = Client("client-01")

    response = client.request(server, "calculate", {"a": 25, "b": 75})
    print(response)

    invalid = client.request(server, "calculate", {"a": "25", "b": 75})
    print(invalid)


def demonstrate_peer_to_peer() -> None:
    print("\n--- PEER-TO-PEER ---")

    peer_a = PeerNode("peer-a")
    peer_b = PeerNode("peer-b")
    peer_c = PeerNode("peer-c")

    peer_a.connect(peer_b)
    peer_b.connect(peer_c)

    peer_a.publish("inventory:item-101", {
        "quantity": 150,
        "location": "warehouse-01",
    })

    print("Peer B:", peer_b.read("inventory:item-101"))
    print("Peer C:", peer_c.read("inventory:item-101"))


def demonstrate_microservices() -> None:
    print("\n--- MICROSERVICES ---")

    inventory = ApplicationServer("inventory-01")
    inventory.handlers["get_stock"] = lambda payload: {
        "item": payload["item"],
        "quantity": 150,
    }

    payment = ApplicationServer("payment-01")
    payment.handlers["charge"] = lambda payload: {
        "transaction": str(uuid.uuid4()),
        "amount": payload["amount"],
        "status": "approved",
    }

    registry = ServiceRegistry()
    registry.register("inventory", inventory)
    registry.register("payment", payment)

    gateway = MicroserviceGateway(registry)

    stock = gateway.call(
        "inventory", "get_stock", {"item": "ITEM-101"}
    )

    transaction = gateway.call(
        "payment", "charge", {"amount": 2500}
    )

    print("Inventory:", stock)
    print("Payment:", transaction)


def demonstrate_event_bus() -> None:
    print("\n--- EVENT-DRIVEN COMPONENTS ---")

    bus = EventBus()
    processed_events = []

    bus.subscribe(
        "order.created",
        lambda event: processed_events.append(event["order_id"]),
    )

    count = bus.publish(
        "order.created",
        {"order_id": "ORD-1001", "amount": 500},
    )

    print("Delivered:", count)
    print("Processed:", processed_events)


def demonstrate_hashing() -> None:
    print("\n--- CONSISTENT HASHING ---")

    ring = ConsistentHashRing(replicas=100)

    for node in ("node-a", "node-b", "node-c"):
        ring.add_node(node)

    for key in ("customer-01", "customer-02", "customer-03"):
        print(key, "->", ring.get_node(key))

    ring.remove_node("node-b")
    print("After node removal:", ring.get_node("customer-01"))


def demonstrate_circuit_breaker() -> None:
    print("\n--- CIRCUIT BREAKER ---")

    breaker = CircuitBreaker(failure_threshold=2)

    for _ in range(2):
        breaker.record_failure()

    print("State after failures:", breaker.state.value)
    print("Request permitted:", breaker.allow_request())


# ============================================================
# 10. VALIDATION AND SELF-TESTS
# ============================================================

def run_tests() -> None:
    server = ApplicationServer("test-server")
    client = Client("test-client")

    assert client.request(
        server, "calculate", {"a": 10, "b": 20}
    ).data == {"result": 30}

    assert not client.request(
        server, "unknown", {}
    ).success

    peer_a = PeerNode("test-a")
    peer_b = PeerNode("test-b")
    peer_a.connect(peer_b)
    peer_a.publish("key", "value")
    assert peer_b.read("key") == "value"

    ring = ConsistentHashRing(10)
    ring.add_node("node-1")
    assert ring.get_node("customer-1") == "node-1"

    registry = ServiceRegistry()
    registry.register("test", server)
    assert registry.resolve("test") is server

    breaker = CircuitBreaker(1, 1)
    breaker.record_failure()
    assert breaker.state == CircuitState.OPEN
    assert not breaker.allow_request()

    bus = EventBus()
    received = []
    bus.subscribe("test.event", lambda payload: received.append(payload))
    assert bus.publish("test.event", {"id": 1}) == 1
    assert received == [{"id": 1}]

    print("\nAll self-tests passed.")


def main() -> None:
    print("=" * 65)
    print("DISTRIBUTED SYSTEM ARCHITECTURE LABORATORY")
    print("=" * 65)

    demonstrate_client_server()
    demonstrate_peer_to_peer()
    demonstrate_microservices()
    demonstrate_event_bus()
    demonstrate_hashing()
    demonstrate_circuit_breaker()
    run_tests()


if __name__ == "__main__":
    main()

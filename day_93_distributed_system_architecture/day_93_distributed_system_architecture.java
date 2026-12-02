import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Function;
import java.util.stream.Collectors;

/**
 * Distributed System Architecture
 *
 * Enterprise-oriented distributed infrastructure model.
 *
 * Architecture patterns:
 * - Client-server
 * - Peer-to-peer
 * - Microservices
 * - Event-driven components
 * - Service discovery
 * - Circuit breakers
 * - Distributed replication
 * - Dependency governance
 * - Health monitoring
 *
 * Java version: 17
 * External dependencies: None
 *
 * Compile:
 * javac DistributedSystemArchitecture.java
 *
 * Run:
 * java DistributedSystemArchitecture
 */

public class DistributedSystemArchitecture {

    // ========================================================
    // 1. DOMAIN ENUMS
    // ========================================================

    enum NodeType {
        CLIENT,
        SERVER,
        PEER,
        MICROSERVICE,
        DATABASE,
        MESSAGE_BROKER
    }

    enum NodeStatus {
        HEALTHY,
        DEGRADED,
        UNAVAILABLE
    }

    enum CircuitState {
        CLOSED,
        OPEN,
        HALF_OPEN
    }

    enum ReviewConsistency {
        STRONG,
        EVENTUAL
    }

    enum EventType {
        ORDER_CREATED,
        PAYMENT_COMPLETED,
        INVENTORY_UPDATED,
        SERVICE_FAILURE
    }


    // ========================================================
    // 2. DOMAIN EXCEPTIONS
    // ========================================================

    static class ArchitectureException extends RuntimeException {
        private final String errorCode;

        ArchitectureException(String message, String errorCode) {
            super(message);
            this.errorCode = errorCode;
        }

        String errorCode() {
            return errorCode;
        }
    }


    // ========================================================
    // 3. IMMUTABLE DOMAIN RECORDS
    // ========================================================

    record Request(
        String requestId,
        String clientId,
        String serviceName,
        Map<String, String> metadata
    ) {
        Request {
            Objects.requireNonNull(requestId);
            Objects.requireNonNull(clientId);
            Objects.requireNonNull(serviceName);

            if (
                requestId.isBlank() ||
                clientId.isBlank() ||
                serviceName.isBlank()
            ) {
                throw new IllegalArgumentException(
                    "Request identifiers cannot be empty"
                );
            }

            metadata = Map.copyOf(metadata);
        }
    }

    record ServiceResult(
        boolean successful,
        String serviceId,
        String message,
        long durationNanos
    ) {}

    record Event(
        String eventId,
        EventType type,
        String source,
        Map<String, String> payload,
        Instant timestamp
    ) {
        Event {
            Objects.requireNonNull(eventId);
            Objects.requireNonNull(type);
            Objects.requireNonNull(source);
            Objects.requireNonNull(timestamp);

            payload = Map.copyOf(payload);
        }

        static Event create(
            EventType type,
            String source,
            Map<String, String> payload
        ) {
            return new Event(
                UUID.randomUUID().toString(),
                type,
                source,
                payload,
                Instant.now()
            );
        }
    }

    record VersionedValue(
        long version,
        String value,
        Instant updatedAt
    ) {
        VersionedValue {
            if (version < 1) {
                throw new IllegalArgumentException(
                    "Version must be positive"
                );
            }

            Objects.requireNonNull(value);
            Objects.requireNonNull(updatedAt);
        }
    }


    // ========================================================
    // 4. NODE AGGREGATE
    // ========================================================

    static final class InfrastructureNode {

        private final String id;
        private final NodeType type;
        private final double capacity;

        private volatile NodeStatus status;
        private final AtomicLong requests = new AtomicLong();
        private final AtomicLong activeRequests = new AtomicLong();

        InfrastructureNode(
            String id,
            NodeType type,
            double capacity
        ) {
            if (id == null || id.isBlank()) {
                throw new IllegalArgumentException("Node ID required");
            }

            if (!Double.isFinite(capacity) || capacity <= 0) {
                throw new IllegalArgumentException("Invalid capacity");
            }

            this.id = id;
            this.type = Objects.requireNonNull(type);
            this.capacity = capacity;
            this.status = NodeStatus.HEALTHY;
        }

        String id() {
            return id;
        }

        NodeType type() {
            return type;
        }

        NodeStatus status() {
            return status;
        }

        void changeStatus(NodeStatus newStatus) {
            this.status = Objects.requireNonNull(newStatus);
        }

        long requestCount() {
            return requests.get();
        }

        double utilization() {
            return activeRequests.get() / capacity;
        }

        boolean acceptRequest() {
            if (status == NodeStatus.UNAVAILABLE) {
                return false;
            }

            while (true) {
                long current = activeRequests.get();

                if (current >= capacity) {
                    return false;
                }

                if (activeRequests.compareAndSet(current, current + 1)) {
                    requests.incrementAndGet();
                    return true;
                }
            }
        }

        void completeRequest() {
            activeRequests.updateAndGet(value -> Math.max(0, value - 1));
        }
    }


    // ========================================================
    // 5. CLIENT-SERVER ARCHITECTURE
    // ========================================================

    interface RequestHandler {
        Map<String, String> process(Request request);
    }

    static final class ApplicationServer {

        private final InfrastructureNode node;
        private final Map<String, RequestHandler> handlers =
            new ConcurrentHashMap<>();

        ApplicationServer(InfrastructureNode node) {
            if (node.type() != NodeType.SERVER) {
                throw new IllegalArgumentException(
                    "Application server requires SERVER node"
                );
            }

            this.node = node;
        }

        void registerHandler(
            String operation,
            RequestHandler handler
        ) {
            if (operation == null || operation.isBlank()) {
                throw new IllegalArgumentException("Operation required");
            }

            handlers.put(operation, Objects.requireNonNull(handler));
        }

        ServiceResult handle(Request request) {
            long start = System.nanoTime();

            if (!node.acceptRequest()) {
                return new ServiceResult(
                    false,
                    node.id(),
                    "Server cannot accept request",
                    System.nanoTime() - start
                );
            }

            try {
                String operation = request.metadata().get("operation");

                RequestHandler handler = handlers.get(operation);

                if (handler == null) {
                    throw new ArchitectureException(
                        "Unsupported operation",
                        "UNKNOWN_OPERATION"
                    );
                }

                Map<String, String> result = handler.process(request);

                return new ServiceResult(
                    true,
                    node.id(),
                    result.toString(),
                    System.nanoTime() - start
                );

            } catch (RuntimeException exception) {
                return new ServiceResult(
                    false,
                    node.id(),
                    exception.getMessage(),
                    System.nanoTime() - start
                );
            } finally {
                node.completeRequest();
            }
        }
    }


    // ========================================================
    // 6. CIRCUIT BREAKER POLICY
    // ========================================================

    static final class CircuitBreakerPolicy {

        private final int threshold;
        private final long recoveryMillis;

        private int failures;
        private long openedAt;
        private CircuitState state = CircuitState.CLOSED;
        private boolean trialInProgress;

        CircuitBreakerPolicy(int threshold, long recoveryMillis) {
            if (threshold < 1 || recoveryMillis < 1) {
                throw new IllegalArgumentException(
                    "Invalid circuit breaker settings"
                );
            }

            this.threshold = threshold;
            this.recoveryMillis = recoveryMillis;
        }

        synchronized boolean allowRequest() {
            if (state == CircuitState.CLOSED) {
                return true;
            }

            if (state == CircuitState.OPEN) {
                if (System.currentTimeMillis() - openedAt < recoveryMillis) {
                    return false;
                }

                state = CircuitState.HALF_OPEN;
                trialInProgress = false;
            }

            if (state == CircuitState.HALF_OPEN) {
                if (trialInProgress) {
                    return false;
                }

                trialInProgress = true;
                return true;
            }

            return false;
        }

        synchronized void recordSuccess() {
            failures = 0;
            state = CircuitState.CLOSED;
            trialInProgress = false;
        }

        synchronized void recordFailure() {
            failures++;
            trialInProgress = false;

            if (
                state == CircuitState.HALF_OPEN ||
                failures >= threshold
            ) {
                state = CircuitState.OPEN;
                openedAt = System.currentTimeMillis();
            }
        }

        synchronized CircuitState state() {
            return state;
        }
    }


    // ========================================================
    // 7. MICROSERVICE DOMAIN
    // ========================================================

    interface ServiceContract {
        CompletableFuture<Map<String, String>> execute(
            Map<String, String> request
        );
    }

    static final class Microservice {

        private final InfrastructureNode node;
        private final ServiceContract contract;
        private final CircuitBreakerPolicy breaker;

        Microservice(
            InfrastructureNode node,
            ServiceContract contract
        ) {
            if (node.type() != NodeType.MICROSERVICE) {
                throw new IllegalArgumentException(
                    "Microservice node type required"
                );
            }

            this.node = node;
            this.contract = Objects.requireNonNull(contract);
            this.breaker = new CircuitBreakerPolicy(3, 5000);
        }

        String id() {
            return node.id();
        }

        NodeStatus status() {
            return node.status();
        }

        CompletableFuture<Map<String, String>> invoke(
            Map<String, String> payload
        ) {
            if (!breaker.allowRequest()) {
                return CompletableFuture.failedFuture(
                    new ArchitectureException(
                        "Circuit breaker is open",
                        "CIRCUIT_OPEN"
                    )
                );
            }

            if (!node.acceptRequest()) {
                breaker.recordFailure();

                return CompletableFuture.failedFuture(
                    new ArchitectureException(
                        "Service unavailable or at capacity",
                        "SERVICE_UNAVAILABLE"
                    )
                );
            }

            CompletableFuture<Map<String, String>> future;

            try {
                future = contract.execute(Map.copyOf(payload));
            } catch (RuntimeException exception) {
                node.completeRequest();
                breaker.recordFailure();

                return CompletableFuture.failedFuture(exception);
            }

            return future.whenComplete((result, error) -> {
                node.completeRequest();

                if (error == null) {
                    breaker.recordSuccess();
                } else {
                    breaker.recordFailure();
                }
            });
        }

        CircuitState circuitState() {
            return breaker.state();
        }
    }


    // ========================================================
    // 8. SERVICE DISCOVERY
    // ========================================================

    static final class ServiceRegistry {

        private final Map<String, List<Microservice>> services =
            new ConcurrentHashMap<>();

        private final Map<String, AtomicLong> indices =
            new ConcurrentHashMap<>();

        void register(String serviceName, Microservice service) {
            if (serviceName == null || serviceName.isBlank()) {
                throw new IllegalArgumentException("Service name required");
            }

            services.computeIfAbsent(
                serviceName,
                ignored -> Collections.synchronizedList(new ArrayList<>())
            );

            List<Microservice> instances = services.get(serviceName);

            synchronized (instances) {
                boolean exists = instances.stream()
                    .anyMatch(item -> item.id().equals(service.id()));

                if (!exists) {
                    instances.add(service);
                }
            }
        }

        void deregister(String serviceName, String serviceId) {
            List<Microservice> instances = services.get(serviceName);

            if (instances == null) {
                return;
            }

            synchronized (instances) {
                instances.removeIf(
                    service -> service.id().equals(serviceId)
                );
            }
        }

        Microservice discover(String serviceName) {
            List<Microservice> instances = services.get(serviceName);

            if (instances == null || instances.isEmpty()) {
                throw new ArchitectureException(
                    "No service instances registered",
                    "SERVICE_NOT_FOUND"
                );
            }

            synchronized (instances) {
                List<Microservice> healthy = instances.stream()
                    .filter(service -> service.status() != NodeStatus.UNAVAILABLE)
                    .toList();

                if (healthy.isEmpty()) {
                    throw new ArchitectureException(
                        "All instances unavailable",
                        "NO_HEALTHY_INSTANCE"
                    );
                }

                long index = indices
                    .computeIfAbsent(
                        serviceName,
                        ignored -> new AtomicLong()
                    )
                    .getAndIncrement();

                return healthy.get(
                    (int) Math.floorMod(index, healthy.size())
                );
            }
        }

        Map<String, Integer> inventory() {
            return services.entrySet().stream()
                .collect(Collectors.toUnmodifiableMap(
                    Map.Entry::getKey,
                    entry -> entry.getValue().size()
                ));
        }
    }


    // ========================================================
    // 9. MICROSERVICE GATEWAY
    // ========================================================

    static final class ServiceGateway {

        private final ServiceRegistry registry;

        ServiceGateway(ServiceRegistry registry) {
            this.registry = Objects.requireNonNull(registry);
        }

        CompletableFuture<Map<String, String>> call(
            String serviceName,
            Map<String, String> payload
        ) {
            Microservice service = registry.discover(serviceName);

            return service.invoke(payload)
                .orTimeout(3, TimeUnit.SECONDS);
        }
    }


    // ========================================================
    // 10. PEER-TO-PEER NETWORK
    // ========================================================

    static final class PeerNode {

        private final String id;

        private final Set<String> neighbors =
            ConcurrentHashMap.newKeySet();

        private final Map<String, VersionedValue> data =
            new ConcurrentHashMap<>();

        PeerNode(String id) {
            if (id == null || id.isBlank()) {
                throw new IllegalArgumentException("Peer ID required");
            }

            this.id = id;
        }

        String id() {
            return id;
        }

        void connect(PeerNode peer) {
            if (peer == this || peer.id.equals(id)) {
                throw new IllegalArgumentException(
                    "Peer cannot connect to itself"
                );
            }

            neighbors.add(peer.id);
            peer.neighbors.add(id);
        }

        void disconnect(PeerNode peer) {
            neighbors.remove(peer.id);
            peer.neighbors.remove(id);
        }

        void publish(
            String key,
            VersionedValue value,
            Map<String, PeerNode> network
        ) {
            if (key == null || key.isBlank()) {
                throw new IllegalArgumentException("Key required");
            }

            data.compute(key, (ignored, oldValue) -> {
                if (oldValue != null && oldValue.version() >= value.version()) {
                    return oldValue;
                }

                return value;
            });

            for (String neighborId : neighbors) {
                PeerNode peer = network.get(neighborId);

                if (peer != null) {
                    peer.receive(key, value);
                }
            }
        }

        void receive(String key, VersionedValue value) {
            data.compute(key, (ignored, existing) -> {
                if (
                    existing == null ||
                    value.version() > existing.version()
                ) {
                    return value;
                }

                return existing;
            });
        }

        Optional<VersionedValue> read(String key) {
            return Optional.ofNullable(data.get(key));
        }
    }


    // ========================================================
    // 11. DISTRIBUTED EVENT BUS
    // ========================================================

    static final class DistributedEventBus {

        private final Map<EventType, List<Function<Event, Boolean>>>
            subscribers = new ConcurrentHashMap<>();

        private final List<Event> deadLetters =
            Collections.synchronizedList(new ArrayList<>());

        void subscribe(
            EventType type,
            Function<Event, Boolean> consumer
        ) {
            subscribers.computeIfAbsent(
                type,
                ignored -> Collections.synchronizedList(new ArrayList<>())
            ).add(consumer);
        }

        int publish(Event event) {
            List<Function<Event, Boolean>> consumers =
                subscribers.getOrDefault(event.type(), List.of());

            int delivered = 0;

            for (Function<Event, Boolean> consumer : consumers) {
                try {
                    if (Boolean.TRUE.equals(consumer.apply(event))) {
                        delivered++;
                    } else {
                        deadLetters.add(event);
                    }
                } catch (RuntimeException exception) {
                    deadLetters.add(event);
                }
            }

            return delivered;
        }

        int deadLetterCount() {
            return deadLetters.size();
        }
    }


    // ========================================================
    // 12. REPLICATED DATABASE
    // ========================================================

    static final class ReplicatedDatabase {

        private final Map<String, Map<String, VersionedValue>> replicas =
            new ConcurrentHashMap<>();

        void registerReplica(String replicaId) {
            if (replicaId == null || replicaId.isBlank()) {
                throw new IllegalArgumentException("Replica ID required");
            }

            replicas.putIfAbsent(
                replicaId,
                new ConcurrentHashMap<>()
            );
        }

        void write(
            String primary,
            String key,
            VersionedValue value
        ) {
            Map<String, VersionedValue> primaryData = replicas.get(primary);

            if (primaryData == null) {
                throw new ArchitectureException(
                    "Unknown primary replica",
                    "UNKNOWN_REPLICA"
                );
            }

            primaryData.compute(key, (ignored, existing) -> {
                if (
                    existing != null &&
                    existing.version() >= value.version()
                ) {
                    throw new ArchitectureException(
                        "Stale write rejected",
                        "STALE_WRITE"
                    );
                }

                return value;
            });

            // Simulates immediate replication. Real systems require
            // durable logs, acknowledgements and recovery protocols.
            replicas.forEach((replicaId, data) -> {
                if (!replicaId.equals(primary)) {
                    data.compute(key, (ignored, existing) -> {
                        if (
                            existing == null ||
                            value.version() > existing.version()
                        ) {
                            return value;
                        }

                        return existing;
                    });
                }
            });
        }

        Optional<VersionedValue> read(
            String replica,
            String key
        ) {
            Map<String, VersionedValue> data = replicas.get(replica);

            if (data == null) {
                throw new ArchitectureException(
                    "Unknown replica",
                    "UNKNOWN_REPLICA"
                );
            }

            return Optional.ofNullable(data.get(key));
        }
    }


    // ========================================================
    // 13. DEPENDENCY GOVERNANCE
    // ========================================================

    static final class DependencyGraph {

        private final Map<String, Set<String>> graph =
            new HashMap<>();

        void addDependency(String service, String dependency) {
            if (
                service == null || service.isBlank() ||
                dependency == null || dependency.isBlank()
            ) {
                throw new IllegalArgumentException(
                    "Dependency names required"
                );
            }

            if (service.equals(dependency)) {
                throw new ArchitectureException(
                    "Self dependency rejected",
                    "DEPENDENCY_CYCLE"
                );
            }

            graph.computeIfAbsent(
                service,
                ignored -> new HashSet<>()
            ).add(dependency);

            if (hasCycle()) {
                graph.get(service).remove(dependency);

                throw new ArchitectureException(
                    "Circular dependency detected",
                    "DEPENDENCY_CYCLE"
                );
            }
        }

        boolean hasCycle() {
            Set<String> visiting = new HashSet<>();
            Set<String> complete = new HashSet<>();

            for (String node : graph.keySet()) {
                if (visit(node, visiting, complete)) {
                    return true;
                }
            }

            return false;
        }

        private boolean visit(
            String node,
            Set<String> visiting,
            Set<String> complete
        ) {
            if (visiting.contains(node)) {
                return true;
            }

            if (complete.contains(node)) {
                return false;
            }

            visiting.add(node);

            for (String dependency :
                graph.getOrDefault(node, Set.of())) {

                if (visit(dependency, visiting, complete)) {
                    return true;
                }
            }

            visiting.remove(node);
            complete.add(node);

            return false;
        }
    }


    // ========================================================
    // 14. INFRASTRUCTURE HEALTH REPORTING
    // ========================================================

    static final class InfrastructureMonitor {

        private final Map<String, InfrastructureNode> nodes =
            new ConcurrentHashMap<>();

        void register(InfrastructureNode node) {
            InfrastructureNode previous = nodes.putIfAbsent(
                node.id(),
                node
            );

            if (previous != null) {
                throw new ArchitectureException(
                    "Duplicate infrastructure node",
                    "DUPLICATE_NODE"
                );
            }
        }

        Map<NodeStatus, Long> report() {
            return nodes.values().stream()
                .collect(Collectors.groupingBy(
                    InfrastructureNode::status,
                    Collectors.counting()
                ));
        }

        List<String> unavailableNodes() {
            return nodes.values().stream()
                .filter(node -> node.status() == NodeStatus.UNAVAILABLE)
                .map(InfrastructureNode::id)
                .sorted()
                .toList();
        }
    }


    // ========================================================
    // 15. INTEGRATED ENTERPRISE SCENARIO
    // ========================================================

    private static void runScenario() {

        System.out.println("\nDISTRIBUTED SYSTEM ARCHITECTURE");
        System.out.println("=".repeat(60));

        // Client-server.
        InfrastructureNode apiNode = new InfrastructureNode(
            "api-server-01",
            NodeType.SERVER,
            100
        );

        ApplicationServer apiServer = new ApplicationServer(apiNode);

        apiServer.registerHandler(
            "status",
            request -> Map.of(
                "status", "operational",
                "server", apiNode.id()
            )
        );

        Request request = new Request(
            UUID.randomUUID().toString(),
            "web-client",
            "api",
            Map.of("operation", "status")
        );

        System.out.println("\nCLIENT-SERVER");

        System.out.println(apiServer.handle(request));

        // Microservices.
        InfrastructureNode inventoryNode = new InfrastructureNode(
            "inventory-01",
            NodeType.MICROSERVICE,
            50
        );

        InfrastructureNode paymentNode = new InfrastructureNode(
            "payment-01",
            NodeType.MICROSERVICE,
            30
        );

        Microservice inventory = new Microservice(
            inventoryNode,
            payload -> CompletableFuture.completedFuture(
                Map.of(
                    "item", payload.get("item"),
                    "quantity", "150"
                )
            )
        );

        Microservice payment = new Microservice(
            paymentNode,
            payload -> {
                String amount = payload.get("amount");

                if (amount == null || Double.parseDouble(amount) <= 0) {
                    return CompletableFuture.failedFuture(
                        new ArchitectureException(
                            "Invalid payment amount",
                            "INVALID_PAYMENT"
                        )
                    );
                }

                return CompletableFuture.completedFuture(
                    Map.of(
                        "transactionId", UUID.randomUUID().toString(),
                        "status", "APPROVED"
                    )
                );
            }
        );

        ServiceRegistry registry = new ServiceRegistry();

        registry.register("inventory", inventory);
        registry.register("payment", payment);

        ServiceGateway gateway = new ServiceGateway(registry);

        System.out.println("\nMICROSERVICES");

        Map<String, String> stock = gateway.call(
            "inventory",
            Map.of("item", "ITEM-101")
        ).join();

        System.out.println("Inventory response: " + stock);

        Map<String, String> paymentResult = gateway.call(
            "payment",
            Map.of("amount", "2500")
        ).join();

        System.out.println("Payment response: " + paymentResult);

        // Peer-to-peer.
        System.out.println("\nPEER-TO-PEER");

        PeerNode peerA = new PeerNode("peer-a");
        PeerNode peerB = new PeerNode("peer-b");

        Map<String, PeerNode> peerNetwork = Map.of(
            peerA.id(), peerA,
            peerB.id(), peerB
        );

        peerA.connect(peerB);

        peerA.publish(
            "inventory:101",
            new VersionedValue(1, "150", Instant.now()),
            peerNetwork
        );

        System.out.println(
            "Peer B value: " +
            peerB.read("inventory:101").orElseThrow()
        );

        // Event-driven messaging.
        System.out.println("\nEVENT-DRIVEN COMPONENTS");

        DistributedEventBus eventBus = new DistributedEventBus();

        eventBus.subscribe(
            EventType.ORDER_CREATED,
            event -> {
                System.out.println(
                    "Notification received: " + event.payload()
                );
                return true;
            }
        );

        Event orderEvent = Event.create(
            EventType.ORDER_CREATED,
            "order-service",
            Map.of(
                "orderId", "ORD-1001",
                "amount", "500"
            )
        );

        System.out.println(
            "Successful consumers: " + eventBus.publish(orderEvent)
        );

        // Database replication.
        System.out.println("\nDISTRIBUTED DATABASE");

        ReplicatedDatabase database = new ReplicatedDatabase();

        database.registerReplica("primary");
        database.registerReplica("replica-01");

        database.write(
            "primary",
            "customer-100",
            new VersionedValue(
                1,
                "ACTIVE",
                Instant.now()
            )
        );

        System.out.println(
            "Replica value: " +
            database.read("replica-01", "customer-100").orElseThrow()
        );

        // Dependency validation.
        System.out.println("\nDEPENDENCY GOVERNANCE");

        DependencyGraph graph = new DependencyGraph();

        graph.addDependency("checkout", "inventory");
        graph.addDependency("checkout", "payment");

        System.out.println(
            "Dependency cycle: " + graph.hasCycle()
        );

        // Health report.
        System.out.println("\nHEALTH REPORT");

        InfrastructureMonitor monitor = new InfrastructureMonitor();

        monitor.register(apiNode);
        monitor.register(inventoryNode);
        monitor.register(paymentNode);

        paymentNode.changeStatus(NodeStatus.DEGRADED);

        System.out.println(monitor.report());
    }


    // ========================================================
    // 16. VALIDATION TESTS
    // ========================================================

    private static void runTests() {

        InfrastructureNode node = new InfrastructureNode(
            "test-service",
            NodeType.MICROSERVICE,
            10
        );

        Microservice service = new Microservice(
            node,
            payload -> CompletableFuture.completedFuture(
                Map.of("result", "success")
            )
        );

        ServiceRegistry registry = new ServiceRegistry();
        registry.register("test", service);

        if (!registry.discover("test").id().equals("test-service")) {
            throw new AssertionError("Service discovery failed");
        }

        ReplicatedDatabase database = new ReplicatedDatabase();

        database.registerReplica("primary");
        database.registerReplica("secondary");

        database.write(
            "primary",
            "key",
            new VersionedValue(1, "value", Instant.now())
        );

        if (!database.read("secondary", "key").isPresent()) {
            throw new AssertionError("Replication failed");
        }

        PeerNode a = new PeerNode("a");
        PeerNode b = new PeerNode("b");

        Map<String, PeerNode> network = Map.of("a", a, "b", b);

        a.connect(b);

        a.publish(
            "key",
            new VersionedValue(1, "peer-value", Instant.now()),
            network
        );

        if (b.read("key").isEmpty()) {
            throw new AssertionError("Peer replication failed");
        }

        DependencyGraph graph = new DependencyGraph();

        graph.addDependency("A", "B");
        graph.addDependency("B", "C");

        boolean rejected = false;

        try {
            graph.addDependency("C", "A");
        } catch (ArchitectureException exception) {
            rejected = true;
        }

        if (!rejected || graph.hasCycle()) {
            throw new AssertionError("Cycle detection failed");
        }

        CircuitBreakerPolicy breaker = new CircuitBreakerPolicy(1, 5000);

        if (!breaker.allowRequest()) {
            throw new AssertionError("Closed circuit rejected request");
        }

        breaker.recordFailure();

        if (breaker.state() != CircuitState.OPEN) {
            throw new AssertionError("Circuit breaker failed");
        }

        System.out.println("All Java 17 tests passed.");
    }


    // ========================================================
    // 17. APPLICATION ENTRY POINT
    // ========================================================

    public static void main(String[] args) {
        try {
            runTests();
            runScenario();

        } catch (Exception exception) {
            System.err.println(
                "Application failure: " +
                exception.getClass().getSimpleName() +
                ": " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}

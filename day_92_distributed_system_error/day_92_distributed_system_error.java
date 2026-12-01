import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;

public class DistributedSystemsDemo {

    enum NodeState {
        ACTIVE,
        SUSPECTED,
        FAILED,
        RECOVERING
    }

    enum MessageState {
        PENDING,
        DELIVERED,
        FAILED
    }

    enum ConsistencyLevel {
        ONE,
        QUORUM,
        ALL
    }

    static class DistributedException extends RuntimeException {
        DistributedException(String message) {
            super(message);
        }
    }

    static class ValidationException extends DistributedException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class QuorumException extends DistributedException {
        QuorumException(String message) {
            super(message);
        }
    }

    record Message(
        String id,
        String senderId,
        String receiverId,
        String payload,
        Instant createdAt
    ) {
        Message {
            Objects.requireNonNull(id);
            Objects.requireNonNull(senderId);
            Objects.requireNonNull(receiverId);
            Objects.requireNonNull(payload);
            Objects.requireNonNull(createdAt);

            if (id.isBlank() || senderId.isBlank() ||
                receiverId.isBlank()) {
                throw new ValidationException("Invalid message metadata");
            }

            if (payload.getBytes(StandardCharsets.UTF_8).length > 65536) {
                throw new ValidationException("Payload exceeds 64 KB");
            }
        }
    }

    record StoredRecord(
        String key,
        String value,
        long version,
        String checksum
    ) {}

    record DeliveryResult(
        String messageId,
        MessageState state,
        int attempts,
        String detail
    ) {}

    record WriteResult(
        String key,
        long version,
        List<String> acknowledgedNodes,
        int requiredAcknowledgements
    ) {
        WriteResult {
            acknowledgedNodes = List.copyOf(acknowledgedNodes);
        }
    }

    static final class DistributedNode {
        private final String id;
        private final String address;

        private NodeState state = NodeState.ACTIVE;
        private Instant lastHeartbeat = Instant.now();

        private final Deque<Message> inbox = new ArrayDeque<>();
        private final Map<String, Message> processedMessages =
            new HashMap<>();
        private final Map<String, StoredRecord> localData =
            new HashMap<>();

        DistributedNode(String id, String address) {
            if (id == null || id.isBlank() ||
                address == null || address.isBlank()) {
                throw new ValidationException("Invalid node configuration");
            }

            this.id = id;
            this.address = address;
        }

        synchronized boolean receive(Message message) {
            if (state != NodeState.ACTIVE) {
                throw new DistributedException(
                    "Node is not active: " + id
                );
            }

            if (processedMessages.containsKey(message.id())) {
                return false;
            }

            inbox.addLast(message);
            return true;
        }

        synchronized int processInbox() {
            if (state != NodeState.ACTIVE) {
                return 0;
            }

            int processed = 0;

            while (!inbox.isEmpty()) {
                Message message = inbox.removeFirst();

                if (processedMessages.containsKey(message.id())) {
                    continue;
                }

                processedMessages.put(message.id(), message);
                processed++;
            }

            return processed;
        }

        synchronized void heartbeat(Instant timestamp) {
            if (state == NodeState.FAILED ||
                state == NodeState.RECOVERING) {
                return;
            }

            state = NodeState.ACTIVE;
            lastHeartbeat = timestamp;
        }

        synchronized void fail() {
            state = NodeState.FAILED;
        }

        synchronized void recover(Instant timestamp) {
            state = NodeState.RECOVERING;
            lastHeartbeat = timestamp;
            state = NodeState.ACTIVE;
        }

        synchronized NodeState state() {
            return state;
        }

        synchronized Instant lastHeartbeat() {
            return lastHeartbeat;
        }

        synchronized Optional<StoredRecord> getRecord(String key) {
            return Optional.ofNullable(localData.get(key));
        }

        synchronized void putRecord(StoredRecord record) {
            if (state != NodeState.ACTIVE) {
                throw new DistributedException(
                    "Cannot write to inactive node"
                );
            }

            StoredRecord current = localData.get(record.key());

            if (current == null ||
                current.version() < record.version()) {
                localData.put(record.key(), record);
            }
        }

        String id() {
            return id;
        }

        String address() {
            return address;
        }
    }

    static final class MessageBroker {
        private final int maxRetries;
        private final Deque<DeliveryTask> queue = new ArrayDeque<>();
        private final List<DeliveryResult> deadLetters = new ArrayList<>();

        private record DeliveryTask(Message message, int attempts) {}

        MessageBroker(int maxRetries) {
            if (maxRetries < 0) {
                throw new ValidationException("Invalid retry count");
            }

            this.maxRetries = maxRetries;
        }

        synchronized void publish(Message message) {
            queue.addLast(new DeliveryTask(message, 0));
        }

        synchronized List<DeliveryResult> deliver(
            Map<String, DistributedNode> nodes
        ) {
            int batchSize = queue.size();
            List<DeliveryResult> results = new ArrayList<>();

            for (int i = 0; i < batchSize; i++) {
                DeliveryTask task = queue.removeFirst();
                Message message = task.message();

                DistributedNode receiver = nodes.get(
                    message.receiverId()
                );

                if (receiver == null) {
                    DeliveryResult failure = new DeliveryResult(
                        message.id(),
                        MessageState.FAILED,
                        task.attempts(),
                        "Unknown destination"
                    );

                    deadLetters.add(failure);
                    results.add(failure);
                    continue;
                }

                int attempts = task.attempts() + 1;

                try {
                    receiver.receive(message);

                    results.add(new DeliveryResult(
                        message.id(),
                        MessageState.DELIVERED,
                        attempts,
                        "Accepted by destination"
                    ));
                }
                catch (DistributedException error) {
                    if (attempts <= maxRetries) {
                        queue.addLast(
                            new DeliveryTask(message, attempts)
                        );

                        results.add(new DeliveryResult(
                            message.id(),
                            MessageState.PENDING,
                            attempts,
                            error.getMessage()
                        ));
                    } else {
                        DeliveryResult failure = new DeliveryResult(
                            message.id(),
                            MessageState.FAILED,
                            attempts,
                            error.getMessage()
                        );

                        deadLetters.add(failure);
                        results.add(failure);
                    }
                }
            }

            return List.copyOf(results);
        }

        synchronized int pendingCount() {
            return queue.size();
        }

        synchronized List<DeliveryResult> deadLetters() {
            return List.copyOf(deadLetters);
        }
    }

    static final class FailureDetector {
        private final long timeoutSeconds;

        FailureDetector(long timeoutSeconds) {
            if (timeoutSeconds <= 0) {
                throw new ValidationException("Invalid timeout");
            }

            this.timeoutSeconds = timeoutSeconds;
        }

        Map<String, NodeState> inspect(
            Map<String, DistributedNode> nodes,
            Instant now
        ) {
            Map<String, NodeState> report = new HashMap<>();

            for (DistributedNode node : nodes.values()) {
                synchronized (node) {
                    if (node.state == NodeState.FAILED ||
                        node.state == NodeState.RECOVERING) {
                        report.put(node.id(), node.state);
                        continue;
                    }

                    long elapsed = now.getEpochSecond()
                        - node.lastHeartbeat.getEpochSecond();

                    if (elapsed > timeoutSeconds) {
                        node.state = NodeState.SUSPECTED;
                    }

                    report.put(node.id(), node.state);
                }
            }

            return Map.copyOf(report);
        }
    }

    static final class ReplicatedStore {
        private final Map<String, DistributedNode> nodes;
        private final int replicationFactor;
        private final AtomicLong version = new AtomicLong();

        ReplicatedStore(
            Map<String, DistributedNode> nodes,
            int replicationFactor
        ) {
            if (replicationFactor < 1) {
                throw new ValidationException("Invalid replication factor");
            }

            this.nodes = nodes;
            this.replicationFactor = replicationFactor;
        }

        private List<DistributedNode> placement(String key) {
            return nodes.values()
                .stream()
                .sorted(
                    Comparator.comparing(
                        node -> hash(key + ":" + node.id())
                    )
                )
                .limit(Math.min(replicationFactor, nodes.size()))
                .toList();
        }

        private int required(
            ConsistencyLevel level,
            int replicaCount
        ) {
            return switch (level) {
                case ONE -> 1;
                case QUORUM -> replicaCount / 2 + 1;
                case ALL -> replicaCount;
            };
        }

        WriteResult write(
            String key,
            String value,
            ConsistencyLevel level
        ) {
            if (key == null || key.isBlank() || key.length() > 256) {
                throw new ValidationException("Invalid key");
            }

            Objects.requireNonNull(value);
            Objects.requireNonNull(level);

            List<DistributedNode> replicas = placement(key);

            int required = required(level, replicas.size());

            List<DistributedNode> active = replicas.stream()
                .filter(node -> node.state() == NodeState.ACTIVE)
                .toList();

            if (active.size() < required) {
                throw new QuorumException(
                    "Required " + required +
                    " acknowledgements but found " + active.size()
                );
            }

            long currentVersion = version.incrementAndGet();

            StoredRecord record = new StoredRecord(
                key,
                value,
                currentVersion,
                hash(value)
            );

            List<String> acknowledgements = new ArrayList<>();

            for (DistributedNode node : active) {
                node.putRecord(record);
                acknowledgements.add(node.id());
            }

            return new WriteResult(
                key,
                currentVersion,
                acknowledgements,
                required
            );
        }

        Optional<StoredRecord> read(String key) {
            return nodes.values()
                .stream()
                .filter(node -> node.state() == NodeState.ACTIVE)
                .map(node -> node.getRecord(key))
                .flatMap(Optional::stream)
                .max(Comparator.comparingLong(StoredRecord::version));
        }

        int repair(String key) {
            Optional<StoredRecord> latest = read(key);

            if (latest.isEmpty()) {
                return 0;
            }

            int repaired = 0;

            for (DistributedNode node : nodes.values()) {
                if (node.state() != NodeState.ACTIVE) {
                    continue;
                }

                Optional<StoredRecord> current = node.getRecord(key);

                if (current.isEmpty() ||
                    current.get().version() < latest.get().version()) {
                    node.putRecord(latest.get());
                    repaired++;
                }
            }

            return repaired;
        }

        private static String hash(String value) {
            try {
                MessageDigest digest = MessageDigest.getInstance("SHA-256");

                byte[] bytes = digest.digest(
                    value.getBytes(StandardCharsets.UTF_8)
                );

                StringBuilder result = new StringBuilder();

                for (byte b : bytes) {
                    result.append(String.format("%02x", b));
                }

                return result.toString();
            }
            catch (NoSuchAlgorithmException error) {
                throw new IllegalStateException(
                    "SHA-256 is unavailable",
                    error
                );
            }
        }
    }

    static final class ClusterService {
        private final Map<String, DistributedNode> nodes =
            new HashMap<>();

        private final MessageBroker broker = new MessageBroker(3);
        private final FailureDetector detector = new FailureDetector(10);
        private ReplicatedStore store;

        synchronized DistributedNode register(
            String id,
            String address
        ) {
            if (nodes.containsKey(id)) {
                throw new ValidationException("Duplicate node");
            }

            DistributedNode node = new DistributedNode(id, address);
            nodes.put(id, node);

            store = new ReplicatedStore(
                nodes,
                Math.min(3, nodes.size())
            );

            return node;
        }

        void send(String sender, String receiver, String payload) {
            DistributedNode source = nodes.get(sender);

            if (source == null ||
                source.state() != NodeState.ACTIVE) {
                throw new DistributedException("Sender unavailable");
            }

            broker.publish(new Message(
                UUID.randomUUID().toString(),
                sender,
                receiver,
                payload,
                Instant.now()
            ));
        }

        List<DeliveryResult> dispatch() {
            return broker.deliver(nodes);
        }

        int process(String nodeId) {
            return nodes.get(nodeId).processInbox();
        }

        void fail(String nodeId) {
            nodes.get(nodeId).fail();
        }

        void recover(String nodeId) {
            nodes.get(nodeId).recover(Instant.now());
        }

        Map<String, NodeState> healthReport() {
            return detector.inspect(nodes, Instant.now());
        }

        ReplicatedStore store() {
            return store;
        }

        Map<String, DistributedNode> nodes() {
            return Map.copyOf(nodes);
        }

        void printStatus() {
            System.out.println("\nCluster status");

            for (DistributedNode node : nodes.values()) {
                System.out.println(
                    node.id() + " | " +
                    node.address() + " | " +
                    node.state()
                );
            }

            System.out.println("Pending messages: " +
                broker.pendingCount());

            System.out.println("Dead letters: " +
                broker.deadLetters().size());
        }
    }

    static void testSystem() {
        ClusterService cluster = new ClusterService();

        for (int i = 1; i <= 3; i++) {
            cluster.register(
                "test-" + i,
                "127.0.0." + i
            );
        }

        cluster.send(
            "test-1",
            "test-2",
            "CREATE account"
        );

        cluster.dispatch();

        if (cluster.process("test-2") != 1) {
            throw new IllegalStateException("Message test failed");
        }

        if (cluster.process("test-2") != 0) {
            throw new IllegalStateException("Duplicate test failed");
        }

        cluster.store().write(
            "account-1",
            "balance=5000",
            ConsistencyLevel.QUORUM
        );

        if (cluster.store().read("account-1").isEmpty()) {
            throw new IllegalStateException("Read test failed");
        }

        cluster.fail("test-3");

        boolean rejected = false;

        try {
            cluster.store().write(
                "account-2",
                "balance=100",
                ConsistencyLevel.ALL
            );
        }
        catch (QuorumException error) {
            rejected = true;
        }

        if (!rejected) {
            throw new IllegalStateException("Quorum test failed");
        }

        cluster.recover("test-3");

        System.out.println("All Java 17 tests passed.");
    }

    static void asynchronousHealthCheck(ClusterService cluster) {
        ExecutorService executor = Executors.newFixedThreadPool(2);

        try {
            List<CompletableFuture<Map.Entry<String, NodeState>>> checks =
                cluster.nodes().values()
                    .stream()
                    .map(node -> CompletableFuture.supplyAsync(
                        () -> Map.entry(node.id(), node.state()),
                        executor
                    ))
                    .toList();

            CompletableFuture.allOf(
                checks.toArray(new CompletableFuture[0])
            ).join();

            checks.forEach(check -> {
                Map.Entry<String, NodeState> result = check.join();

                System.out.println(
                    "Asynchronous health: " +
                    result.getKey() + " = " + result.getValue()
                );
            });
        }
        finally {
            executor.shutdown();

            try {
                if (!executor.awaitTermination(5, TimeUnit.SECONDS)) {
                    executor.shutdownNow();
                }
            }
            catch (InterruptedException error) {
                executor.shutdownNow();
                Thread.currentThread().interrupt();
                throw new CompletionException(error);
            }
        }
    }

    public static void main(String[] args) {
        try {
            ClusterService cluster = new ClusterService();

            for (int i = 1; i <= 4; i++) {
                cluster.register(
                    "node-" + i,
                    "10.0.0." + i + ":9000"
                );
            }

            System.out.println("1. Initial cluster");
            cluster.printStatus();

            System.out.println("\n2. Distributed communication");

            cluster.send(
                "node-1",
                "node-2",
                "CREATE customer-101"
            );

            System.out.println(cluster.dispatch());
            System.out.println(
                "Processed messages: " + cluster.process("node-2")
            );

            System.out.println("\n3. Replicated storage");

            WriteResult result = cluster.store().write(
                "customer-101",
                "Ananya:5000",
                ConsistencyLevel.QUORUM
            );

            System.out.println(result);
            System.out.println(
                cluster.store().read("customer-101")
            );

            System.out.println("\n4. Node failure");

            cluster.fail("node-4");

            try {
                cluster.store().write(
                    "customer-102",
                    "Rahul:1000",
                    ConsistencyLevel.ALL
                );
            }
            catch (QuorumException error) {
                System.out.println(
                    "Expected failure: " + error.getMessage()
                );
            }

            cluster.send(
                "node-1",
                "node-4",
                "UPDATE customer-101"
            );

            System.out.println(cluster.dispatch());

            System.out.println("\n5. Recovery");

            cluster.recover("node-4");

            System.out.println(cluster.dispatch());
            cluster.process("node-4");

            System.out.println(
                "Replica repairs: " +
                cluster.store().repair("customer-101")
            );

            System.out.println("\n6. Failure detection");
            System.out.println(cluster.healthReport());

            asynchronousHealthCheck(cluster);

            cluster.printStatus();

            testSystem();

        }
        catch (Exception error) {
            System.err.println("System error: " + error.getMessage());
            System.exit(1);
        }
    }
}

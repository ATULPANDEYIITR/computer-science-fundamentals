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
import java.util.concurrent.CompletionException;
import java.util.concurrent.atomic.AtomicLong;
import java.util.stream.Collectors;

/**
 * CAP Theorem: Enterprise Distributed Database Governance.
 *
 * Java 17 implementation featuring:
 * - Domain-driven modeling.
 * - CP and AP policies.
 * - Strong and eventual consistency.
 * - Replica availability and network partitions.
 * - Quorum-based request validation.
 * - Asynchronous operations.
 * - Conflict reconciliation.
 * - Immutable operation results.
 * - Automated tests.
 *
 * Compile: javac CapTheorem.java
 * Run: java CapTheorem
 */
public class CapTheorem {

    enum Policy {
        CP, AP
    }

    enum Consistency {
        STRONG, EVENTUAL
    }

    enum OperationStatus {
        SUCCESS, UNAVAILABLE, REJECTED
    }

    enum ReplicaState {
        AVAILABLE, UNAVAILABLE
    }

    static class DomainException extends RuntimeException {
        DomainException(String message) {
            super(message);
        }
    }

    record VersionedRecord(
        String value,
        long version,
        long logicalTime,
        Instant updatedAt,
        UUID operationId
    ) {
        VersionedRecord {
            Objects.requireNonNull(value);
            Objects.requireNonNull(updatedAt);
            Objects.requireNonNull(operationId);

            if (version < 1 || logicalTime < 1) {
                throw new DomainException("Invalid record version.");
            }
        }
    }

    record OperationResult(
        OperationStatus status,
        String message,
        Optional<String> value,
        int acknowledgements
    ) {
        OperationResult {
            Objects.requireNonNull(status);
            Objects.requireNonNull(message);
            Objects.requireNonNull(value);

            if (acknowledgements < 0) {
                throw new DomainException(
                    "Invalid acknowledgement count."
                );
            }
        }

        static OperationResult success(
            String message,
            String value,
            int acknowledgements
        ) {
            return new OperationResult(
                OperationStatus.SUCCESS,
                message,
                Optional.ofNullable(value),
                acknowledgements
            );
        }

        static OperationResult unavailable(String message) {
            return new OperationResult(
                OperationStatus.UNAVAILABLE,
                message,
                Optional.empty(),
                0
            );
        }

        static OperationResult rejected(String message) {
            return new OperationResult(
                OperationStatus.REJECTED,
                message,
                Optional.empty(),
                0
            );
        }
    }

    static final class Replica {
        private final String id;

        private ReplicaState state = ReplicaState.AVAILABLE;

        private final Map<String, VersionedRecord> records =
            new HashMap<>();

        Replica(String id) {
            this.id = Objects.requireNonNull(id);
        }

        String getId() {
            return id;
        }

        boolean isAvailable() {
            return state == ReplicaState.AVAILABLE;
        }

        void setAvailable(boolean available) {
            state = available
                ? ReplicaState.AVAILABLE
                : ReplicaState.UNAVAILABLE;
        }

        Optional<VersionedRecord> read(String key) {
            return Optional.ofNullable(records.get(key));
        }

        void write(String key, VersionedRecord record) {
            records.put(key, record);
        }

        Map<String, VersionedRecord> snapshot() {
            return Collections.unmodifiableMap(
                new HashMap<>(records)
            );
        }
    }

    static final class NetworkPartition {
        private final Set<String> blockedLinks = new HashSet<>();

        private String normalize(String a, String b) {
            return a.compareTo(b) < 0
                ? a + "::" + b
                : b + "::" + a;
        }

        void disconnect(String a, String b) {
            if (a.equals(b)) {
                throw new DomainException(
                    "A replica cannot be isolated from itself."
                );
            }

            blockedLinks.add(normalize(a, b));
        }

        boolean connected(String a, String b) {
            return a.equals(b) ||
                !blockedLinks.contains(normalize(a, b));
        }

        boolean isPartitioned() {
            return !blockedLinks.isEmpty();
        }

        void restore() {
            blockedLinks.clear();
        }

        int partitionCount() {
            return blockedLinks.size();
        }
    }

    interface ReconciliationPolicy {
        VersionedRecord resolve(
            List<VersionedRecord> candidates
        );
    }

    static final class LastWriterWinsPolicy
        implements ReconciliationPolicy {

        @Override
        public VersionedRecord resolve(
            List<VersionedRecord> candidates
        ) {
            if (candidates.isEmpty()) {
                throw new DomainException(
                    "No records available for reconciliation."
                );
            }

            return candidates.stream()
                .max(
                    Comparator.comparingLong(
                        VersionedRecord::version
                    ).thenComparingLong(
                        VersionedRecord::logicalTime
                    ).thenComparing(
                        record -> record.operationId().toString()
                    )
                )
                .orElseThrow();
        }
    }

    static final class DatabaseConfiguration {
        private final String name;
        private final Policy policy;
        private final Consistency consistency;
        private final int nodeCount;

        DatabaseConfiguration(
            String name,
            Policy policy,
            Consistency consistency,
            int nodeCount
        ) {
            if (name == null || name.isBlank()) {
                throw new DomainException(
                    "Database name is required."
                );
            }

            if (nodeCount < 3 || nodeCount % 2 == 0) {
                throw new DomainException(
                    "Node count must be odd and at least three."
                );
            }

            this.name = name;
            this.policy = Objects.requireNonNull(policy);
            this.consistency = Objects.requireNonNull(consistency);
            this.nodeCount = nodeCount;
        }
    }

    static final class DistributedDatabase {
        private final DatabaseConfiguration configuration;

        private final Map<String, Replica> replicas =
            new HashMap<>();

        private final NetworkPartition network =
            new NetworkPartition();

        private final ReconciliationPolicy reconciliationPolicy;

        private final AtomicLong logicalClock =
            new AtomicLong();

        private final int quorum;

        DistributedDatabase(
            DatabaseConfiguration configuration,
            ReconciliationPolicy reconciliationPolicy
        ) {
            this.configuration = configuration;
            this.reconciliationPolicy = reconciliationPolicy;
            this.quorum = configuration.nodeCount / 2 + 1;

            for (int i = 1; i <= configuration.nodeCount; i++) {
                String id = "replica-" + i;
                replicas.put(id, new Replica(id));
            }
        }

        private void validateKey(String key) {
            if (key == null ||
                key.isBlank() ||
                key.length() > 200) {
                throw new DomainException("Invalid database key.");
            }
        }

        private Replica requireReplica(String id) {
            Replica replica = replicas.get(id);

            if (replica == null) {
                throw new DomainException(
                    "Unknown replica: " + id
                );
            }

            return replica;
        }

        private List<Replica> reachable(String coordinatorId) {
            Replica coordinator = requireReplica(coordinatorId);

            if (!coordinator.isAvailable()) {
                return List.of();
            }

            return replicas.values().stream()
                .filter(Replica::isAvailable)
                .filter(replica ->
                    network.connected(
                        coordinatorId,
                        replica.getId()
                    )
                )
                .collect(Collectors.toList());
        }

        OperationResult write(
            String coordinatorId,
            String key,
            String value
        ) {
            validateKey(key);

            if (value == null) {
                return OperationResult.rejected(
                    "Null values are not permitted."
                );
            }

            List<Replica> reachable =
                reachable(coordinatorId);

            if (reachable.isEmpty()) {
                return OperationResult.unavailable(
                    "Coordinator is unavailable."
                );
            }

            if (configuration.consistency == Consistency.STRONG &&
                reachable.size() < quorum) {
                return OperationResult.unavailable(
                    "Write quorum cannot be established."
                );
            }

            long previousVersion = reachable.stream()
                .map(replica -> replica.read(key))
                .flatMap(Optional::stream)
                .mapToLong(VersionedRecord::version)
                .max()
                .orElse(0);

            VersionedRecord record = new VersionedRecord(
                value,
                previousVersion + 1,
                logicalClock.incrementAndGet(),
                Instant.now(),
                UUID.randomUUID()
            );

            // The simulator models acknowledged replica writes.
            // Production consensus requires durable commit protocols.
            reachable.forEach(
                replica -> replica.write(key, record)
            );

            return OperationResult.success(
                "Write accepted.",
                value,
                reachable.size()
            );
        }

        OperationResult read(
            String coordinatorId,
            String key
        ) {
            validateKey(key);

            List<Replica> reachable =
                reachable(coordinatorId);

            if (reachable.isEmpty()) {
                return OperationResult.unavailable(
                    "Coordinator is unavailable."
                );
            }

            if (configuration.consistency == Consistency.STRONG &&
                reachable.size() < quorum) {
                return OperationResult.unavailable(
                    "Read quorum cannot be established."
                );
            }

            List<VersionedRecord> records = reachable.stream()
                .map(replica -> replica.read(key))
                .flatMap(Optional::stream)
                .toList();

            if (records.isEmpty()) {
                return OperationResult.success(
                    "Key does not exist.",
                    null,
                    reachable.size()
                );
            }

            VersionedRecord latest =
                reconciliationPolicy.resolve(records);

            return OperationResult.success(
                "Read completed.",
                latest.value(),
                reachable.size()
            );
        }

        void createPartition(
            Set<String> groupA,
            Set<String> groupB
        ) {
            if (groupA.isEmpty() || groupB.isEmpty()) {
                throw new DomainException(
                    "Partition groups cannot be empty."
                );
            }

            Set<String> intersection = new HashSet<>(groupA);
            intersection.retainAll(groupB);

            if (!intersection.isEmpty()) {
                throw new DomainException(
                    "Partition groups overlap."
                );
            }

            Set<String> combined = new HashSet<>(groupA);
            combined.addAll(groupB);

            if (!combined.equals(replicas.keySet())) {
                throw new DomainException(
                    "Partition must contain every replica."
                );
            }

            for (String a : groupA) {
                requireReplica(a);

                for (String b : groupB) {
                    requireReplica(b);
                    network.disconnect(a, b);
                }
            }
        }

        void setReplicaAvailability(
            String replicaId,
            boolean available
        ) {
            requireReplica(replicaId).setAvailable(available);
        }

        void restoreNetwork() {
            network.restore();
        }

        void reconcile() {
            if (network.isPartitioned()) {
                throw new DomainException(
                    "Cannot reconcile during a partition."
                );
            }

            Set<String> keys = new HashSet<>();

            replicas.values().stream()
                .filter(Replica::isAvailable)
                .forEach(replica ->
                    keys.addAll(replica.snapshot().keySet())
                );

            for (String key : keys) {
                List<VersionedRecord> records =
                    replicas.values().stream()
                        .filter(Replica::isAvailable)
                        .map(replica -> replica.read(key))
                        .flatMap(Optional::stream)
                        .toList();

                if (records.isEmpty()) {
                    continue;
                }

                VersionedRecord winner =
                    reconciliationPolicy.resolve(records);

                replicas.values().stream()
                    .filter(Replica::isAvailable)
                    .forEach(replica ->
                        replica.write(key, winner)
                    );
            }
        }

        void report() {
            long available = replicas.values().stream()
                .filter(Replica::isAvailable)
                .count();

            System.out.println("\nDatabase: " + configuration.name);
            System.out.println("Policy: " + configuration.policy);
            System.out.println(
                "Consistency: " + configuration.consistency
            );
            System.out.println(
                "Available replicas: " + available +
                "/" + replicas.size()
            );
            System.out.println("Quorum: " + quorum);
            System.out.println(
                "Partitioned links: " + network.partitionCount()
            );
        }

        CompletableFuture<OperationResult> writeAsync(
            String coordinator,
            String key,
            String value
        ) {
            return CompletableFuture.supplyAsync(
                () -> write(coordinator, key, value)
            );
        }

        CompletableFuture<OperationResult> readAsync(
            String coordinator,
            String key
        ) {
            return CompletableFuture.supplyAsync(
                () -> read(coordinator, key)
            );
        }
    }

    static void demonstrateCP() {
        System.out.println("\n========== CP BANKING ==========");

        var config = new DatabaseConfiguration(
            "Banking Ledger",
            Policy.CP,
            Consistency.STRONG,
            3
        );

        var database = new DistributedDatabase(
            config,
            new LastWriterWinsPolicy()
        );

        System.out.println(
            database.write("replica-1", "account-1", "10000")
        );

        database.createPartition(
            Set.of("replica-1"),
            Set.of("replica-2", "replica-3")
        );

        System.out.println(
            "Minority transaction: " +
            database.write("replica-1", "account-1", "9000")
        );

        System.out.println(
            "Majority transaction: " +
            database.write("replica-2", "account-1", "9500")
        );

        database.restoreNetwork();
        database.reconcile();

        System.out.println(
            "Final balance: " +
            database.read("replica-1", "account-1")
        );

        database.report();
    }

    static void demonstrateAP() {
        System.out.println("\n========== AP SHOPPING ==========");

        var config = new DatabaseConfiguration(
            "Shopping Cart",
            Policy.AP,
            Consistency.EVENTUAL,
            3
        );

        var database = new DistributedDatabase(
            config,
            new LastWriterWinsPolicy()
        );

        database.write("replica-1", "cart-1", "book");

        database.createPartition(
            Set.of("replica-1"),
            Set.of("replica-2", "replica-3")
        );

        database.write(
            "replica-1",
            "cart-1",
            "book,pen"
        );

        database.write(
            "replica-2",
            "cart-1",
            "book,laptop"
        );

        System.out.println(
            "Partition A: " +
            database.read("replica-1", "cart-1")
        );

        System.out.println(
            "Partition B: " +
            database.read("replica-2", "cart-1")
        );

        database.restoreNetwork();
        database.reconcile();

        System.out.println(
            "Reconciled: " +
            database.read("replica-1", "cart-1")
        );

        database.report();
    }

    static void runTests() {
        var config = new DatabaseConfiguration(
            "Test Database",
            Policy.CP,
            Consistency.STRONG,
            3
        );

        var database = new DistributedDatabase(
            config,
            new LastWriterWinsPolicy()
        );

        if (database.write(
            "replica-1", "key", "10"
        ).status() != OperationStatus.SUCCESS) {
            throw new AssertionError("Initial write failed.");
        }

        database.createPartition(
            Set.of("replica-1"),
            Set.of("replica-2", "replica-3")
        );

        if (database.write(
            "replica-1", "key", "20"
        ).status() != OperationStatus.UNAVAILABLE) {
            throw new AssertionError("Minority write accepted.");
        }

        if (database.write(
            "replica-2", "key", "30"
        ).status() != OperationStatus.SUCCESS) {
            throw new AssertionError("Majority write failed.");
        }

        database.restoreNetwork();
        database.reconcile();

        if (!database.read(
            "replica-1", "key"
        ).value().orElse("").equals("30")) {
            throw new AssertionError("Reconciliation failed.");
        }

        try {
            new DatabaseConfiguration(
                "Invalid",
                Policy.CP,
                Consistency.STRONG,
                2
            );

            throw new AssertionError(
                "Invalid configuration accepted."
            );
        } catch (DomainException expected) {
            // Expected.
        }

        System.out.println("\nAll Java 17 tests passed.");
    }

    public static void main(String[] args) {
        try {
            demonstrateCP();
            demonstrateAP();
            runTests();
        } catch (CompletionException | DomainException error) {
            System.err.println(
                "Execution failed: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}

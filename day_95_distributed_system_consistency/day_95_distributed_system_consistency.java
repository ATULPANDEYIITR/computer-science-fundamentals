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
import java.util.concurrent.atomic.AtomicLong;
import java.util.stream.Collectors;

/*
 * Distributed System Consistency
 *
 * Enterprise-oriented replicated storage governance model.
 *
 * Requirements: Java 17
 * Compile: javac DistributedConsistency.java
 * Run: java DistributedConsistency
 */

public class DistributedConsistency {

    enum ConsistencyModel {
        STRONG,
        EVENTUAL,
        CAUSAL,
        READ_YOUR_WRITES,
        MONOTONIC_READS
    }

    enum ReplicaStatus {
        ONLINE,
        OFFLINE,
        RECOVERING
    }

    enum OperationStatus {
        COMMITTED,
        REJECTED,
        PARTIAL
    }

    record QuorumPolicy(
        int replicaCount,
        int readQuorum,
        int writeQuorum
    ) {
        QuorumPolicy {
            if (replicaCount < 1 ||
                readQuorum < 1 ||
                writeQuorum < 1 ||
                readQuorum > replicaCount ||
                writeQuorum > replicaCount) {
                throw new IllegalArgumentException(
                    "Invalid quorum configuration"
                );
            }
        }

        boolean hasIntersection() {
            return readQuorum + writeQuorum > replicaCount;
        }

        int requiredRead(ConsistencyModel model) {
            return model == ConsistencyModel.STRONG
                ? replicaCount
                : readQuorum;
        }

        int requiredWrite(ConsistencyModel model) {
            return model == ConsistencyModel.STRONG
                ? replicaCount
                : writeQuorum;
        }
    }

    record DataRecord(
        String key,
        String value,
        long version,
        String writer,
        Instant timestamp
    ) {
        DataRecord {
            if (key == null || key.isBlank()) {
                throw new IllegalArgumentException("Key is required");
            }

            Objects.requireNonNull(value, "Value is required");
            Objects.requireNonNull(writer, "Writer is required");
            Objects.requireNonNull(timestamp, "Timestamp is required");

            if (value.getBytes(
                java.nio.charset.StandardCharsets.UTF_8
            ).length > 1_048_576) {
                throw new IllegalArgumentException("Value exceeds 1 MiB");
            }

            if (version < 1) {
                throw new IllegalArgumentException("Invalid version");
            }
        }
    }

    record OperationResult(
        OperationStatus status,
        long version,
        int acknowledgements,
        String message
    ) {}

    record ReadResult(
        boolean found,
        Optional<DataRecord> record,
        int responses
    ) {}

    static class ConsistencyException extends RuntimeException {
        ConsistencyException(String message) {
            super(message);
        }
    }

    static class QuorumException extends ConsistencyException {
        QuorumException(String message) {
            super(message);
        }
    }

    static class Replica {
        private final String id;
        private ReplicaStatus status = ReplicaStatus.ONLINE;
        private final Map<String, DataRecord> records = new HashMap<>();
        private long operations;

        Replica(String id) {
            this.id = id;
        }

        synchronized void write(DataRecord record) {
            requireOnline();

            DataRecord current = records.get(record.key());

            if (current == null || record.version() > current.version()) {
                records.put(record.key(), record);
            } else if (
                record.version() == current.version() &&
                !record.equals(current)
            ) {
                throw new ConsistencyException(
                    "Same-version data conflict on " + id
                );
            }

            operations++;
        }

        synchronized Optional<DataRecord> read(String key) {
            requireOnline();
            operations++;
            return Optional.ofNullable(records.get(key));
        }

        private void requireOnline() {
            if (status != ReplicaStatus.ONLINE) {
                throw new ConsistencyException(
                    "Replica unavailable: " + id
                );
            }
        }

        synchronized void setStatus(ReplicaStatus newStatus) {
            status = Objects.requireNonNull(newStatus);
        }

        synchronized ReplicaStatus status() {
            return status;
        }

        synchronized Map<String, DataRecord> snapshot() {
            return new HashMap<>(records);
        }

        synchronized long operationCount() {
            return operations;
        }

        String id() {
            return id;
        }
    }

    interface ReplicationListener {
        void onReplication(String replicaId, String key, long version);
    }

    static final class ReplicationService {
        private final List<Replica> replicas;
        private final QuorumPolicy policy;
        private final AtomicLong sequence = new AtomicLong();

        private final Map<String, Map<String, Long>> clientWrites =
            new HashMap<>();

        private final Map<String, Long> previousReads = new HashMap<>();

        private final List<DataRecord> pending = new ArrayList<>();

        private final List<ReplicationListener> listeners =
            new ArrayList<>();

        ReplicationService(QuorumPolicy policy) {
            this.policy = policy;
            this.replicas = new ArrayList<>();

            for (int i = 1; i <= policy.replicaCount(); i++) {
                replicas.add(new Replica("replica-" + i));
            }
        }

        void addListener(ReplicationListener listener) {
            listeners.add(Objects.requireNonNull(listener));
        }

        synchronized OperationResult write(
            String key,
            String value,
            String client,
            ConsistencyModel model
        ) {
            if (key == null || key.isBlank() ||
                client == null || client.isBlank()) {
                throw new IllegalArgumentException(
                    "Key and client are required"
                );
            }

            Objects.requireNonNull(model);

            List<Replica> available = availableReplicas();

            int required = policy.requiredWrite(model);

            if (available.size() < required) {
                throw new QuorumException(
                    "Insufficient available write replicas"
                );
            }

            long version = sequence.incrementAndGet();

            DataRecord record = new DataRecord(
                key,
                value,
                version,
                client,
                Instant.now()
            );

            int acknowledgements = 0;

            for (Replica replica : available) {
                try {
                    replica.write(record);
                    acknowledgements++;
                } catch (ConsistencyException exception) {
                    // Isolate an individual replica failure.
                }
            }

            if (acknowledgements < required) {
                pending.add(record);

                return new OperationResult(
                    OperationStatus.PARTIAL,
                    version,
                    acknowledgements,
                    "Write quorum not achieved"
                );
            }

            clientWrites
                .computeIfAbsent(client, ignored -> new HashMap<>())
                .put(key, version);

            for (Replica replica : replicas) {
                if (replica.status() != ReplicaStatus.ONLINE) {
                    pending.add(record);
                }
            }

            return new OperationResult(
                OperationStatus.COMMITTED,
                version,
                acknowledgements,
                "Write quorum achieved"
            );
        }

        synchronized ReadResult read(
            String key,
            String client,
            ConsistencyModel model
        ) {
            List<Replica> available = availableReplicas();

            int required = policy.requiredRead(model);

            if (available.size() < required) {
                throw new QuorumException(
                    "Insufficient available read replicas"
                );
            }

            List<DataRecord> responses = new ArrayList<>();

            for (Replica replica : available) {
                try {
                    replica.read(key).ifPresent(responses::add);
                } catch (ConsistencyException exception) {
                    // Continue with remaining replicas.
                }
            }

            if (responses.size() == 0) {
                return new ReadResult(
                    false,
                    Optional.empty(),
                    available.size()
                );
            }

            DataRecord latest = responses.stream()
                .max(Comparator.comparingLong(DataRecord::version))
                .orElseThrow();

            String identity = client + ":" + key;

            long lastRead = previousReads.getOrDefault(identity, 0L);
            long lastWrite = clientWrites
                .getOrDefault(client, Collections.emptyMap())
                .getOrDefault(key, 0L);

            if (model == ConsistencyModel.READ_YOUR_WRITES &&
                latest.version() < lastWrite) {
                throw new ConsistencyException(
                    "Read-your-writes requirement not satisfied"
                );
            }

            if (model == ConsistencyModel.MONOTONIC_READS &&
                latest.version() < lastRead) {
                throw new ConsistencyException(
                    "Monotonic read requirement violated"
                );
            }

            previousReads.put(
                identity,
                Math.max(lastRead, latest.version())
            );

            // Repair replicas that returned older versions.
            for (Replica replica : available) {
                try {
                    replica.write(latest);
                } catch (ConsistencyException exception) {
                    // Repair failure does not invalidate an already
                    // successful read quorum.
                }
            }

            return new ReadResult(
                true,
                Optional.of(latest),
                available.size()
            );
        }

        synchronized int recover(String replicaId) {
            Replica recovering = findReplica(replicaId);
            recovering.setStatus(ReplicaStatus.RECOVERING);

            Map<String, DataRecord> latest = new HashMap<>();

            for (Replica replica : replicas) {
                if (replica.id().equals(replicaId) ||
                    replica.status() != ReplicaStatus.ONLINE) {
                    continue;
                }

                for (Map.Entry<String, DataRecord> entry :
                    replica.snapshot().entrySet()) {

                    DataRecord current = latest.get(entry.getKey());

                    if (current == null ||
                        entry.getValue().version() > current.version()) {
                        latest.put(entry.getKey(), entry.getValue());
                    }
                }
            }

            for (DataRecord record : latest.values()) {
                recovering.write(record);
            }

            recovering.setStatus(ReplicaStatus.ONLINE);

            synchronizePending();

            return latest.size();
        }

        synchronized int synchronizePending() {
            List<DataRecord> remaining = new ArrayList<>();
            int completed = 0;

            for (DataRecord record : pending) {
                boolean success = true;

                for (Replica replica : replicas) {
                    if (replica.status() != ReplicaStatus.ONLINE) {
                        success = false;
                        continue;
                    }

                    try {
                        replica.write(record);

                        for (ReplicationListener listener : listeners) {
                            listener.onReplication(
                                replica.id(),
                                record.key(),
                                record.version()
                            );
                        }
                    } catch (ConsistencyException exception) {
                        success = false;
                    }
                }

                if (success) {
                    completed++;
                } else {
                    remaining.add(record);
                }
            }

            pending.clear();
            pending.addAll(remaining);

            return completed;
        }

        synchronized void setReplicaStatus(
            String replicaId,
            ReplicaStatus status
        ) {
            findReplica(replicaId).setStatus(status);
        }

        synchronized Map<String, String> inspect(String key) {
            Map<String, String> result = new HashMap<>();

            for (Replica replica : replicas) {
                Optional<DataRecord> record = replica.read(key);

                result.put(
                    replica.id(),
                    record.map(DataRecord::value).orElse("<missing>")
                );
            }

            return result;
        }

        synchronized Map<String, Long> metrics() {
            Map<String, Long> metrics = new HashMap<>();

            metrics.put("replicas", (long) replicas.size());

            metrics.put(
                "online",
                replicas.stream()
                    .filter(r -> r.status() == ReplicaStatus.ONLINE)
                    .count()
            );

            metrics.put("pending", (long) pending.size());

            metrics.put(
                "operations",
                replicas.stream()
                    .mapToLong(Replica::operationCount)
                    .sum()
            );

            return metrics;
        }

        private List<Replica> availableReplicas() {
            return replicas.stream()
                .filter(r -> r.status() == ReplicaStatus.ONLINE)
                .collect(Collectors.toList());
        }

        private Replica findReplica(String id) {
            return replicas.stream()
                .filter(replica -> replica.id().equals(id))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException(
                    "Unknown replica: " + id
                ));
        }
    }

    static final class CausalDependencyService {
        private final Set<String> applied = new HashSet<>();
        private final Map<String, Set<String>> waiting = new HashMap<>();

        synchronized boolean receive(
            String eventId,
            Set<String> dependencies
        ) {
            if (eventId == null || eventId.isBlank()) {
                throw new IllegalArgumentException("Event ID required");
            }

            if (dependencies.contains(eventId)) {
                throw new ConsistencyException(
                    "Event cannot depend on itself"
                );
            }

            if (applied.contains(eventId)) return false;

            waiting.put(eventId, Set.copyOf(dependencies));
            process();
            return applied.contains(eventId);
        }

        private void process() {
            boolean changed = true;

            while (changed) {
                changed = false;

                List<String> ready = waiting.entrySet().stream()
                    .filter(entry ->
                        applied.containsAll(entry.getValue())
                    )
                    .map(Map.Entry::getKey)
                    .toList();

                for (String event : ready) {
                    waiting.remove(event);
                    applied.add(event);
                    changed = true;
                }
            }
        }

        synchronized Set<String> appliedEvents() {
            return Set.copyOf(applied);
        }
    }

    public static void main(String[] args) {
        try {
            QuorumPolicy policy = new QuorumPolicy(3, 2, 2);

            ReplicationService service = new ReplicationService(policy);

            service.addListener((replica, key, version) ->
                System.out.printf(
                    "Replication: %s received %s at version %d%n",
                    replica, key, version
                )
            );

            System.out.println("DISTRIBUTED SYSTEM CONSISTENCY");
            System.out.println(
                "Quorum intersection: " + policy.hasIntersection()
            );

            OperationResult first = service.write(
                "account:101",
                "balance=1000",
                "customer-101",
                ConsistencyModel.EVENTUAL
            );

            System.out.println("First write: " + first);

            service.setReplicaStatus(
                "replica-3",
                ReplicaStatus.OFFLINE
            );

            OperationResult second = service.write(
                "account:101",
                "balance=850",
                "customer-101",
                ConsistencyModel.EVENTUAL
            );

            System.out.println("Second write: " + second);

            ReadResult read = service.read(
                "account:101",
                "customer-101",
                ConsistencyModel.READ_YOUR_WRITES
            );

            System.out.println(
                "Latest record: " + read.record().orElseThrow()
            );

            System.out.println(
                "Recovered keys: " + service.recover("replica-3")
            );

            System.out.println("Replica values: " +
                service.inspect("account:101"));

            System.out.println("Metrics: " + service.metrics());

            CausalDependencyService causal =
                new CausalDependencyService();

            causal.receive("event-B", Set.of("event-A"));
            causal.receive("event-A", Set.of());

            System.out.println(
                "Causal events: " + causal.appliedEvents()
            );

            try {
                service.setReplicaStatus(
                    "replica-1",
                    ReplicaStatus.OFFLINE
                );

                service.setReplicaStatus(
                    "replica-2",
                    ReplicaStatus.OFFLINE
                );

                service.write(
                    "account:101",
                    "balance=500",
                    "customer-101",
                    ConsistencyModel.EVENTUAL
                );
            } catch (QuorumException exception) {
                System.out.println(
                    "Expected quorum failure: " + exception.getMessage()
                );
            }

        } catch (Exception exception) {
            System.err.println(
                "Execution failure: " + exception.getMessage()
            );
            System.exit(1);
        }
    }
}

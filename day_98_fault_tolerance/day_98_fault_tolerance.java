import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * Fault Tolerance: Enterprise Repository and Service Governance.
 *
 * Demonstrates:
 * - Distributed replication.
 * - Synchronous quorum writes.
 * - Asynchronous replication.
 * - Heartbeat failure detection.
 * - Replica recovery.
 * - Leader election and promotion.
 * - Enterprise service-level policies.
 * - Immutable records.
 * - Idempotent operation processing.
 * - Recovery audit events.
 *
 * Java 17, standard library only.
 */

public class FaultToleranceEnterprise {

    enum NodeRole {
        PRIMARY,
        REPLICA
    }

    enum NodeState {
        HEALTHY,
        SUSPECTED,
        FAILED,
        RECOVERING
    }

    enum ReplicationMode {
        SYNCHRONOUS,
        ASYNCHRONOUS
    }

    enum HealthStatus {
        HEALTHY,
        DEGRADED,
        UNAVAILABLE
    }

    enum CheckStatus {
        PASSED,
        FAILED,
        PENDING
    }

    enum RecoveryStrategy {
        SNAPSHOT,
        LOG_REPLAY
    }

    static class FaultToleranceException extends RuntimeException {
        FaultToleranceException(String message) {
            super(message);
        }
    }

    record LogEntry(
        long sequence,
        String operationId,
        String key,
        String value,
        Instant timestamp
    ) {
        LogEntry {
            Objects.requireNonNull(operationId);
            Objects.requireNonNull(key);
            Objects.requireNonNull(timestamp);

            if (sequence <= 0 || key.isBlank() || operationId.isBlank()) {
                throw new IllegalArgumentException("Invalid log entry");
            }
        }
    }

    record AuditEvent(
        Instant timestamp,
        String event,
        String resource,
        String details
    ) {}

    record ServicePolicy(
        int replicationFactor,
        int writeQuorum,
        int requiredHealthyNodes,
        ReplicationMode replicationMode,
        long heartbeatTimeoutMillis
    ) {
        ServicePolicy {
            if (replicationFactor < 1 ||
                writeQuorum < 1 ||
                writeQuorum > replicationFactor ||
                requiredHealthyNodes < 1 ||
                requiredHealthyNodes > replicationFactor ||
                heartbeatTimeoutMillis <= 0) {
                throw new IllegalArgumentException(
                    "Invalid service policy"
                );
            }

            Objects.requireNonNull(replicationMode);
        }
    }

    record NodeSnapshot(
        String nodeId,
        NodeRole role,
        NodeState state,
        long sequence,
        Map<String, String> data,
        List<LogEntry> log,
        Set<String> operations
    ) {
        NodeSnapshot {
            data = Map.copyOf(data);
            log = List.copyOf(log);
            operations = Set.copyOf(operations);
        }
    }

    static final class RepositoryNode {

        private final String id;
        private NodeRole role;
        private NodeState state = NodeState.HEALTHY;

        private long appliedSequence;
        private long lastHeartbeat = System.currentTimeMillis();

        private final Map<String, String> data = new HashMap<>();
        private final Set<String> operations = new HashSet<>();
        private final List<LogEntry> log = new ArrayList<>();

        private int failureCount;

        RepositoryNode(String id, NodeRole role) {
            this.id = Objects.requireNonNull(id);
            this.role = Objects.requireNonNull(role);
        }

        String id() {
            return id;
        }

        NodeRole role() {
            return role;
        }

        NodeState state() {
            return state;
        }

        long appliedSequence() {
            return appliedSequence;
        }

        boolean isHealthy() {
            return state == NodeState.HEALTHY;
        }

        void apply(LogEntry entry) {
            if (!isHealthy()) {
                throw new FaultToleranceException(
                    "Node is unavailable: " + id
                );
            }

            if (operations.contains(entry.operationId())) {
                return;
            }

            if (entry.sequence() != appliedSequence + 1) {
                throw new FaultToleranceException(
                    "Replication gap at " + id
                );
            }

            data.put(entry.key(), entry.value());
            operations.add(entry.operationId());
            log.add(entry);

            appliedSequence = entry.sequence();
            lastHeartbeat = System.currentTimeMillis();
        }

        void fail() {
            if (state != NodeState.FAILED) {
                state = NodeState.FAILED;
                failureCount++;
            }
        }

        void heartbeat() {
            if (isHealthy()) {
                lastHeartbeat = System.currentTimeMillis();
            }
        }

        boolean heartbeatExpired(long timeout, long now) {
            return now - lastHeartbeat > timeout;
        }

        NodeSnapshot snapshot() {
            return new NodeSnapshot(
                id,
                role,
                state,
                appliedSequence,
                data,
                log,
                operations
            );
        }

        void restore(NodeSnapshot snapshot) {
            state = NodeState.RECOVERING;

            data.clear();
            data.putAll(snapshot.data());

            log.clear();
            log.addAll(snapshot.log());

            operations.clear();
            operations.addAll(snapshot.operations());

            appliedSequence = snapshot.sequence();
            lastHeartbeat = System.currentTimeMillis();
            state = NodeState.HEALTHY;
        }

        Optional<String> read(String key) {
            return Optional.ofNullable(data.get(key));
        }

        int failureCount() {
            return failureCount;
        }
    }

    static final class RecoveryService {

        NodeSnapshot createSnapshot(RepositoryNode node) {
            if (!node.isHealthy()) {
                throw new FaultToleranceException(
                    "Cannot snapshot an unhealthy node"
                );
            }

            return node.snapshot();
        }

        void recover(
            RepositoryNode target,
            RepositoryNode source,
            RecoveryStrategy strategy
        ) {
            Objects.requireNonNull(target);
            Objects.requireNonNull(source);
            Objects.requireNonNull(strategy);

            if (!source.isHealthy()) {
                throw new FaultToleranceException(
                    "Recovery source is unhealthy"
                );
            }

            if (target.state() != NodeState.FAILED &&
                target.state() != NodeState.SUSPECTED) {
                throw new FaultToleranceException(
                    "Invalid recovery state"
                );
            }

            NodeSnapshot snapshot = createSnapshot(source);

            if (strategy == RecoveryStrategy.SNAPSHOT) {
                target.restore(snapshot);
            } else {
                // Log replay is validated against a fresh empty state.
                NodeSnapshot empty = new NodeSnapshot(
                    target.id(),
                    target.role(),
                    NodeState.RECOVERING,
                    0,
                    Map.of(),
                    List.of(),
                    Set.of()
                );

                target.restore(empty);

                for (LogEntry entry : snapshot.log()) {
                    target.apply(entry);
                }
            }
        }
    }

    static final class ReplicationCluster {

        private final ServicePolicy policy;
        private final Map<String, RepositoryNode> nodes =
            new ConcurrentHashMap<>();

        private final List<LogEntry> pending = new ArrayList<>();
        private final List<AuditEvent> audit = new ArrayList<>();

        private final AtomicLong sequence = new AtomicLong();

        private final Set<String> committedOperations =
            ConcurrentHashMap.newKeySet();

        private final RecoveryService recoveryService =
            new RecoveryService();

        private RepositoryNode primary;

        ReplicationCluster(ServicePolicy policy) {
            this.policy = Objects.requireNonNull(policy);

            for (int i = 1; i <= policy.replicationFactor(); i++) {
                RepositoryNode node = new RepositoryNode(
                    "node-" + i,
                    i == 1 ? NodeRole.PRIMARY : NodeRole.REPLICA
                );

                nodes.put(node.id(), node);

                if (i == 1) primary = node;
            }

            audit(
                "CLUSTER_CREATED",
                "cluster",
                "Replication factor=" + policy.replicationFactor()
            );
        }

        private void audit(
            String event,
            String resource,
            String details
        ) {
            audit.add(
                new AuditEvent(
                    Instant.now(),
                    event,
                    resource,
                    details
                )
            );
        }

        private List<RepositoryNode> healthyNodes() {
            return nodes.values().stream()
                .filter(RepositoryNode::isHealthy)
                .sorted(Comparator.comparing(RepositoryNode::id))
                .collect(Collectors.toList());
        }

        synchronized long write(
            String key,
            String value,
            String operationId
        ) {
            if (key == null || key.isBlank() ||
                operationId == null || operationId.isBlank()) {
                throw new IllegalArgumentException(
                    "Key and operation ID are required"
                );
            }

            if (!primary.isHealthy()) {
                throw new FaultToleranceException(
                    "Primary is unavailable"
                );
            }

            if (committedOperations.contains(operationId)) {
                return primary.log.stream()
                    .filter(entry ->
                        entry.operationId().equals(operationId))
                    .mapToLong(LogEntry::sequence)
                    .findFirst()
                    .orElseThrow(() ->
                        new FaultToleranceException(
                            "Operation already recorded"
                        ));
            }

            List<RepositoryNode> available = healthyNodes();

            if (available.size() < policy.writeQuorum()) {
                throw new FaultToleranceException(
                    "Write quorum unavailable"
                );
            }

            long next = sequence.get() + 1;

            LogEntry entry = new LogEntry(
                next,
                operationId,
                key,
                value,
                Instant.now()
            );

            if (policy.replicationMode() ==
                ReplicationMode.SYNCHRONOUS) {

                Map<RepositoryNode, NodeSnapshot> snapshots =
                    new HashMap<>();

                for (RepositoryNode node : available) {
                    snapshots.put(node, node.snapshot());
                }

                try {
                    for (RepositoryNode node : available) {
                        node.apply(entry);
                    }
                } catch (RuntimeException exception) {
                    // Restore every participating node to its
                    // pre-transaction state.
                    for (Map.Entry<RepositoryNode, NodeSnapshot> item :
                        snapshots.entrySet()) {
                        item.getKey().restore(item.getValue());
                    }

                    throw exception;
                }
            } else {
                primary.apply(entry);
                pending.add(entry);
            }

            sequence.set(next);
            committedOperations.add(operationId);

            audit(
                "WRITE_COMMITTED",
                key,
                "sequence=" + next
            );

            return next;
        }

        synchronized int replicatePending() {
            int count = 0;

            for (LogEntry entry : List.copyOf(pending)) {
                try {
                    for (RepositoryNode node : nodes.values()) {
                        if (node.role() == NodeRole.REPLICA &&
                            node.isHealthy() &&
                            node.appliedSequence() < entry.sequence()) {
                            node.apply(entry);
                            count++;
                        }
                    }

                    pending.remove(entry);
                } catch (RuntimeException exception) {
                    audit(
                        "REPLICATION_DELAYED",
                        entry.key(),
                        exception.getMessage()
                    );
                }
            }

            return count;
        }

        Optional<String> read(
            String key,
            boolean preferReplica,
            long minimumSequence
        ) {
            List<RepositoryNode> candidates = healthyNodes()
                .stream()
                .filter(node ->
                    node.appliedSequence() >= minimumSequence)
                .filter(node ->
                    preferReplica ||
                    node.role() == NodeRole.PRIMARY)
                .sorted(
                    Comparator.comparingLong(
                        RepositoryNode::appliedSequence
                    ).reversed()
                )
                .toList();

            if (candidates.isEmpty()) {
                throw new FaultToleranceException(
                    "No replica meets consistency requirement"
                );
            }

            return candidates.getFirst().read(key);
        }

        synchronized List<String> detectFailures() {
            long now = System.currentTimeMillis();
            List<String> suspected = new ArrayList<>();

            for (RepositoryNode node : nodes.values()) {
                if (node.state() == NodeState.FAILED) {
                    continue;
                }

                if (node.heartbeatExpired(
                    policy.heartbeatTimeoutMillis(),
                    now
                )) {
                    node.state = NodeState.SUSPECTED;
                    suspected.add(node.id());

                    audit(
                        "NODE_SUSPECTED",
                        node.id(),
                        "Heartbeat timeout"
                    );
                }
            }

            return suspected;
        }

        synchronized void failNode(String nodeId) {
            RepositoryNode node = nodes.get(nodeId);

            if (node == null) {
                throw new IllegalArgumentException("Unknown node");
            }

            node.fail();

            audit(
                "NODE_FAILED",
                nodeId,
                "Failure count=" + node.failureCount()
            );
        }

        synchronized void recoverNode(String nodeId) {
            RepositoryNode target = nodes.get(nodeId);

            if (target == null) {
                throw new IllegalArgumentException("Unknown node");
            }

            RepositoryNode source = nodes.values().stream()
                .filter(node ->
                    node.isHealthy() && node != target)
                .max(
                    Comparator.comparingLong(
                        RepositoryNode::appliedSequence
                    )
                )
                .orElseThrow(() ->
                    new FaultToleranceException(
                        "No recovery source available"
                    ));

            recoveryService.recover(
                target,
                source,
                RecoveryStrategy.SNAPSHOT
            );

            audit(
                "NODE_RECOVERED",
                nodeId,
                "source=" + source.id()
            );
        }

        synchronized void promoteReplica(String nodeId) {
            RepositoryNode candidate = nodes.get(nodeId);

            if (candidate == null || !candidate.isHealthy()) {
                throw new FaultToleranceException(
                    "Invalid promotion candidate"
                );
            }

            if (candidate.appliedSequence() != sequence.get()) {
                throw new FaultToleranceException(
                    "Candidate is not fully synchronized"
                );
            }

            primary.role = NodeRole.REPLICA;
            candidate.role = NodeRole.PRIMARY;
            primary = candidate;

            audit(
                "PRIMARY_PROMOTED",
                nodeId,
                "New primary elected"
            );
        }

        HealthStatus healthStatus() {
            long healthyCount = healthyNodes().size();

            if (healthyCount == 0) {
                return HealthStatus.UNAVAILABLE;
            }

            if (healthyCount < policy.requiredHealthyNodes() ||
                !pending.isEmpty()) {
                return HealthStatus.DEGRADED;
            }

            return HealthStatus.HEALTHY;
        }

        void printReport() {
            System.out.println("\nENTERPRISE CLUSTER REPORT");
            System.out.println("Primary: " + primary.id());
            System.out.println("Sequence: " + sequence.get());
            System.out.println("Health: " + healthStatus());
            System.out.println("Pending replication: " + pending.size());

            nodes.values().stream()
                .sorted(Comparator.comparing(RepositoryNode::id))
                .forEach(node ->
                    System.out.printf(
                        "%s | %s | %s | sequence=%d%n",
                        node.id(),
                        node.role(),
                        node.state(),
                        node.appliedSequence()
                    )
                );

            System.out.println("Audit events: " + audit.size());
        }

        List<AuditEvent> auditEvents() {
            return List.copyOf(audit);
        }
    }

    record ApprovalPolicy(
        int requiredApprovals,
        boolean requireSuccessfulChecks,
        boolean requireSynchronizedReplicas
    ) {
        ApprovalPolicy {
            if (requiredApprovals < 0) {
                throw new IllegalArgumentException(
                    "Invalid approval requirement"
                );
            }
        }
    }

    record PullRequest(
        long id,
        String sourceBranch,
        String targetBranch,
        boolean draft,
        boolean closed,
        boolean mergeConflict,
        int approvals,
        List<CheckStatus> checks
    ) {
        PullRequest {
            if (id <= 0 ||
                sourceBranch == null ||
                targetBranch == null ||
                sourceBranch.equals(targetBranch) ||
                approvals < 0) {
                throw new IllegalArgumentException(
                    "Invalid Pull Request"
                );
            }

            checks = List.copyOf(checks);
        }
    }

    static final class MergeEligibilityService {

        private final ApprovalPolicy policy;

        MergeEligibilityService(ApprovalPolicy policy) {
            this.policy = policy;
        }

        List<String> evaluate(
            PullRequest request,
            HealthStatus clusterHealth,
            boolean replicasSynchronized
        ) {
            List<String> blockers = new ArrayList<>();

            if (request.closed()) {
                blockers.add("Pull Request is closed");
            }

            if (request.draft()) {
                blockers.add("Pull Request is draft");
            }

            if (request.mergeConflict()) {
                blockers.add("Merge conflict detected");
            }

            if (request.approvals() < policy.requiredApprovals()) {
                blockers.add("Insufficient approvals");
            }

            if (policy.requireSuccessfulChecks() &&
                (request.checks().isEmpty() ||
                 request.checks().stream().anyMatch(
                    status -> status != CheckStatus.PASSED
                 ))) {
                blockers.add("Required checks are incomplete");
            }

            if (policy.requireSynchronizedReplicas() &&
                (!replicasSynchronized ||
                 clusterHealth != HealthStatus.HEALTHY)) {
                blockers.add("Replication health requirement failed");
            }

            return List.copyOf(blockers);
        }
    }

    private static void runTests() {
        ServicePolicy policy = new ServicePolicy(
            3,
            2,
            2,
            ReplicationMode.SYNCHRONOUS,
            10000
        );

        ReplicationCluster cluster = new ReplicationCluster(policy);

        long first = cluster.write(
            "payment:1001",
            "5000",
            "transaction-001"
        );

        if (first != 1) {
            throw new AssertionError("Write test failed");
        }

        cluster.failNode("node-3");

        cluster.write(
            "payment:1001",
            "4500",
            "transaction-002"
        );

        cluster.recoverNode("node-3");

        if (!cluster.read(
            "payment:1001",
            true,
            2
        ).orElseThrow().equals("4500")) {
            throw new AssertionError("Recovery test failed");
        }

        cluster.failNode("node-1");
        cluster.promoteReplica("node-2");

        cluster.write(
            "payment:1002",
            "2000",
            "transaction-003"
        );

        ApprovalPolicy approvalPolicy = new ApprovalPolicy(
            2,
            true,
            true
        );

        MergeEligibilityService service =
            new MergeEligibilityService(approvalPolicy);

        PullRequest request = new PullRequest(
            101,
            "feature/replication",
            "main",
            false,
            false,
            false,
            2,
            List.of(
                CheckStatus.PASSED,
                CheckStatus.PASSED
            )
        );

        List<String> blockers = service.evaluate(
            request,
            HealthStatus.HEALTHY,
            true
        );

        if (!blockers.isEmpty()) {
            throw new AssertionError("Unexpected merge blockers");
        }

        PullRequest rejected = new PullRequest(
            102,
            "feature/failover",
            "main",
            false,
            false,
            false,
            0,
            List.of(CheckStatus.PENDING)
        );

        if (service.evaluate(
            rejected,
            HealthStatus.DEGRADED,
            false
        ).isEmpty()) {
            throw new AssertionError("Invalid request accepted");
        }

        System.out.println("All Java 17 tests passed");
    }

    public static void main(String[] args) {
        try {
            runTests();

            ServicePolicy policy = new ServicePolicy(
                3,
                2,
                2,
                ReplicationMode.SYNCHRONOUS,
                10000
            );

            ReplicationCluster cluster =
                new ReplicationCluster(policy);

            cluster.write(
                "service:orders",
                "ACTIVE",
                "orders-001"
            );

            cluster.failNode("node-3");

            cluster.write(
                "service:orders",
                "ACTIVE_VERSION_2",
                "orders-002"
            );

            cluster.recoverNode("node-3");
            cluster.promoteReplica("node-2");

            cluster.printReport();

        } catch (Exception exception) {
            System.err.println(
                "Enterprise execution failed: " +
                exception.getMessage()
            );

            System.exit(1);
        }
    }
}

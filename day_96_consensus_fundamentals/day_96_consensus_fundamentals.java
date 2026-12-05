import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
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
 * Consensus Fundamentals: Java 17
 *
 * Enterprise-oriented distributed coordination model.
 *
 * Features:
 * - Typed cluster domain
 * - Term and election management
 * - Voting policies
 * - Quorum calculation
 * - Replication acknowledgements
 * - Commit authorization
 * - Immutable log records
 * - State-machine application
 * - Audit events
 * - Failure handling
 *
 * Compile:
 * javac ConsensusEnterprise.java
 *
 * Run:
 * java ConsensusEnterprise
 */

public class ConsensusEnterprise {

    enum NodeRole {
        FOLLOWER,
        CANDIDATE,
        LEADER
    }

    enum OperationStatus {
        PROPOSED,
        REPLICATED,
        COMMITTED,
        REJECTED
    }

    record LogEntry(
        int index,
        int term,
        String command,
        UUID operationId,
        Instant createdAt
    ) {
        LogEntry {
            if (index <= 0 || term <= 0) {
                throw new IllegalArgumentException(
                    "Log index and term must be positive."
                );
            }

            if (command == null ||
                command.isBlank() ||
                command.length() > 256) {
                throw new IllegalArgumentException(
                    "Invalid command."
                );
            }

            Objects.requireNonNull(operationId);
            Objects.requireNonNull(createdAt);
        }
    }

    record ElectionResult(
        String candidate,
        int term,
        Set<String> votes,
        boolean elected
    ) {
        ElectionResult {
            votes = Set.copyOf(votes);
        }
    }

    record OperationResult(
        UUID operationId,
        OperationStatus status,
        int logIndex,
        Set<String> acknowledgements,
        String message
    ) {
        OperationResult {
            acknowledgements = Set.copyOf(acknowledgements);
        }
    }

    record AuditEvent(
        Instant timestamp,
        String actor,
        String action,
        String details
    ) {}

    static class ConsensusException extends RuntimeException {
        ConsensusException(String message) {
            super(message);
        }
    }

    static class QuorumException extends ConsensusException {
        QuorumException(String message) {
            super(message);
        }
    }

    static class Node {
        private final String id;

        private int currentTerm = 0;
        private String votedFor;
        private NodeRole role = NodeRole.FOLLOWER;

        private final List<LogEntry> log = new ArrayList<>();

        private int commitIndex = 0;
        private int lastApplied = 0;

        private boolean available = true;

        private final Set<String> votes = new HashSet<>();

        private Node(String id) {
            if (id == null || id.isBlank()) {
                throw new IllegalArgumentException(
                    "Node ID cannot be empty."
                );
            }

            this.id = id;
        }

        public String id() {
            return id;
        }

        public int term() {
            return currentTerm;
        }

        public NodeRole role() {
            return role;
        }

        public int logSize() {
            return log.size();
        }

        public int commitIndex() {
            return commitIndex;
        }

        public boolean isAvailable() {
            return available;
        }

        private int lastLogTerm() {
            return log.isEmpty()
                ? 0
                : log.get(log.size() - 1).term();
        }

        private int lastLogIndex() {
            return log.size();
        }

        private boolean logIsAtLeastAsFreshAs(
            Node candidate
        ) {
            if (candidate.lastLogTerm() != lastLogTerm()) {
                return candidate.lastLogTerm() > lastLogTerm();
            }

            return candidate.lastLogIndex() >= lastLogIndex();
        }
    }

    interface ElectionPolicy {
        boolean canGrantVote(
            Node candidate,
            Node voter
        );
    }

    static class StandardElectionPolicy
        implements ElectionPolicy {

        @Override
        public boolean canGrantVote(
            Node candidate,
            Node voter
        ) {
            if (!candidate.available || !voter.available) {
                return false;
            }

            if (candidate.currentTerm < voter.currentTerm) {
                return false;
            }

            if (candidate.currentTerm > voter.currentTerm) {
                voter.currentTerm = candidate.currentTerm;
                voter.votedFor = null;
                voter.role = NodeRole.FOLLOWER;
            }

            boolean notAlreadyVoted =
                voter.votedFor == null ||
                voter.votedFor.equals(candidate.id);

            return notAlreadyVoted &&
                voter.logIsAtLeastAsFreshAs(candidate);
        }
    }

    static class QuorumPolicy {
        private final int clusterSize;
        private final int requiredVotes;

        QuorumPolicy(int clusterSize) {
            if (clusterSize < 3) {
                throw new IllegalArgumentException(
                    "Minimum cluster size is three."
                );
            }

            this.clusterSize = clusterSize;
            this.requiredVotes = clusterSize / 2 + 1;
        }

        boolean hasQuorum(int acknowledgements) {
            return acknowledgements >= requiredVotes;
        }

        int requiredVotes() {
            return requiredVotes;
        }

        int clusterSize() {
            return clusterSize;
        }
    }

    static class DistributedCluster {
        private final Map<String, Node> nodes;

        private final QuorumPolicy quorumPolicy;
        private final ElectionPolicy electionPolicy;

        private final Map<String, String> stateMachine =
            new HashMap<>();

        private final List<AuditEvent> audit =
            new ArrayList<>();

        private final AtomicLong operations =
            new AtomicLong();

        private String leaderId;

        DistributedCluster(
            List<String> nodeIds,
            ElectionPolicy electionPolicy
        ) {
            if (nodeIds == null ||
                nodeIds.size() < 3 ||
                new HashSet<>(nodeIds).size() != nodeIds.size()) {
                throw new IllegalArgumentException(
                    "Cluster requires at least three unique nodes."
                );
            }

            this.nodes = new HashMap<>();

            for (String id : nodeIds) {
                Node node = new Node(id);
                nodes.put(id, node);
            }

            this.quorumPolicy =
                new QuorumPolicy(nodes.size());

            this.electionPolicy =
                Objects.requireNonNull(electionPolicy);

            record("SYSTEM", "INITIALIZE", "Cluster created.");
        }

        private void record(
            String actor,
            String action,
            String details
        ) {
            audit.add(
                new AuditEvent(
                    Instant.now(),
                    actor,
                    action,
                    details
                )
            );
        }

        private Node getNode(String id) {
            Node node = nodes.get(id);

            if (node == null) {
                throw new ConsensusException(
                    "Unknown node: " + id
                );
            }

            return node;
        }

        public ElectionResult electLeader(
            String candidateId
        ) {
            Node candidate = getNode(candidateId);

            if (!candidate.available) {
                throw new ConsensusException(
                    "Unavailable candidate cannot start election."
                );
            }

            candidate.currentTerm++;
            candidate.role = NodeRole.CANDIDATE;
            candidate.votedFor = candidate.id;

            candidate.votes.clear();
            candidate.votes.add(candidate.id);

            leaderId = null;

            record(
                candidateId,
                "ELECTION_STARTED",
                "Term " + candidate.currentTerm
            );

            for (Node voter : nodes.values()) {
                if (voter.id.equals(candidateId)) {
                    continue;
                }

                if (
                    electionPolicy.canGrantVote(
                        candidate,
                        voter
                    )
                ) {
                    voter.votedFor = candidate.id;
                    candidate.votes.add(voter.id);

                    record(
                        voter.id,
                        "VOTE_GRANTED",
                        candidate.id
                    );
                } else if (voter.currentTerm <
                    candidate.currentTerm) {
                    voter.currentTerm = candidate.currentTerm;
                }
            }

            boolean elected = quorumPolicy.hasQuorum(
                candidate.votes.size()
            );

            if (!elected) {
                candidate.role = NodeRole.FOLLOWER;

                record(
                    candidateId,
                    "ELECTION_FAILED",
                    "Insufficient votes."
                );

                return new ElectionResult(
                    candidateId,
                    candidate.currentTerm,
                    candidate.votes,
                    false
                );
            }

            candidate.role = NodeRole.LEADER;
            leaderId = candidate.id;

            for (Node node : nodes.values()) {
                if (!node.id.equals(candidateId)) {
                    node.role = NodeRole.FOLLOWER;
                }
            }

            record(
                candidateId,
                "LEADER_ELECTED",
                "Term " + candidate.currentTerm
            );

            return new ElectionResult(
                candidateId,
                candidate.currentTerm,
                candidate.votes,
                true
            );
        }

        private Node requireLeader() {
            if (leaderId == null) {
                throw new ConsensusException(
                    "No elected leader."
                );
            }

            Node leader = getNode(leaderId);

            if (
                !leader.available ||
                leader.role != NodeRole.LEADER
            ) {
                throw new ConsensusException(
                    "Leader is not operational."
                );
            }

            return leader;
        }

        public OperationResult submitCommand(
            String command
        ) {
            if (
                command == null ||
                command.isBlank() ||
                command.length() > 256
            ) {
                throw new IllegalArgumentException(
                    "Command must contain 1 to 256 characters."
                );
            }

            Node leader = requireLeader();

            UUID operationId = UUID.randomUUID();

            int index = leader.lastLogIndex() + 1;

            LogEntry entry = new LogEntry(
                index,
                leader.currentTerm,
                command.trim(),
                operationId,
                Instant.now()
            );

            leader.log.add(entry);

            Set<String> acknowledgements =
                new HashSet<>();

            acknowledgements.add(leader.id);

            for (Node follower : nodes.values()) {
                if (follower.id.equals(leader.id)) {
                    continue;
                }

                if (!follower.available) {
                    continue;
                }

                if (follower.currentTerm > leader.currentTerm) {
                    leader.role = NodeRole.FOLLOWER;
                    leaderId = null;

                    throw new ConsensusException(
                        "A higher term invalidated leadership."
                    );
                }

                follower.currentTerm = leader.currentTerm;

                if (replicateEntry(leader, follower, entry)) {
                    acknowledgements.add(follower.id);
                }
            }

            if (
                !quorumPolicy.hasQuorum(
                    acknowledgements.size()
                )
            ) {
                record(
                    leader.id,
                    "REPLICATION_REJECTED",
                    "Insufficient quorum for " + operationId
                );

                return new OperationResult(
                    operationId,
                    OperationStatus.REJECTED,
                    index,
                    acknowledgements,
                    "Majority replication was not achieved."
                );
            }

            // A committed entry must be replicated to a majority.
            leader.commitIndex = index;

            applyCommittedEntries(leader);

            for (String id : acknowledgements) {
                Node follower = getNode(id);

                if (!id.equals(leader.id)) {
                    follower.commitIndex = Math.min(
                        index,
                        follower.lastLogIndex()
                    );

                    applyCommittedEntries(follower);
                }
            }

            record(
                leader.id,
                "OPERATION_COMMITTED",
                operationId.toString()
            );

            return new OperationResult(
                operationId,
                OperationStatus.COMMITTED,
                index,
                acknowledgements,
                "Operation committed."
            );
        }

        private boolean replicateEntry(
            Node leader,
            Node follower,
            LogEntry entry
        ) {
            int previousIndex = entry.index() - 1;

            if (previousIndex > follower.lastLogIndex()) {
                return false;
            }

            if (previousIndex > 0) {
                LogEntry leaderPrevious =
                    leader.log.get(previousIndex - 1);

                LogEntry followerPrevious =
                    follower.log.get(previousIndex - 1);

                if (
                    leaderPrevious.term() != followerPrevious.term() ||
                    !leaderPrevious.command().equals(
                        followerPrevious.command()
                    )
                ) {
                    return false;
                }
            }

            if (follower.lastLogIndex() >= entry.index()) {
                LogEntry existing =
                    follower.log.get(entry.index() - 1);

                if (
                    existing.term() == entry.term() &&
                    existing.command().equals(entry.command())
                ) {
                    return true;
                }

                if (entry.index() <= follower.commitIndex) {
                    throw new ConsensusException(
                        "Committed log entry cannot be overwritten."
                    );
                }

                follower.log.subList(
                    entry.index() - 1,
                    follower.log.size()
                ).clear();
            }

            follower.log.add(entry);

            return true;
        }

        private void applyCommittedEntries(Node node) {
            while (node.lastApplied < node.commitIndex) {
                node.lastApplied++;

                LogEntry entry =
                    node.log.get(node.lastApplied - 1);

                int separator = entry.command().indexOf('=');

                if (separator > 0) {
                    String key =
                        entry.command().substring(0, separator);

                    String value =
                        entry.command().substring(separator + 1);

                    nodeStateUpdate(key, value);
                }
            }
        }

        private void nodeStateUpdate(
            String key,
            String value
        ) {
            stateMachine.put(key, value);
        }

        public void setAvailability(
            String nodeId,
            boolean available
        ) {
            Node node = getNode(nodeId);
            node.available = available;

            if (
                !available &&
                node.role == NodeRole.LEADER
            ) {
                node.role = NodeRole.FOLLOWER;
                leaderId = null;
            }

            record(
                nodeId,
                "AVAILABILITY_CHANGED",
                Boolean.toString(available)
            );
        }

        public void restoreNetwork() {
            for (Node node : nodes.values()) {
                node.available = true;
            }

            record(
                "SYSTEM",
                "NETWORK_RESTORED",
                "All nodes are available."
            );
        }

        public void printReport() {
            System.out.println("\nENTERPRISE CLUSTER REPORT");

            nodes.values().stream()
                .sorted((a, b) -> a.id.compareTo(b.id))
                .forEach(node -> System.out.printf(
                    "%-8s term=%-3d role=%-10s " +
                    "available=%-5s log=%-3d committed=%d%n",
                    node.id,
                    node.currentTerm,
                    node.role,
                    node.available,
                    node.log.size(),
                    node.commitIndex
                ));

            System.out.println("Leader: " + leaderId);
            System.out.println(
                "Required quorum: " +
                quorumPolicy.requiredVotes()
            );

            System.out.println("State machine: " + stateMachine);

            System.out.println(
                "Audit events: " + audit.size()
            );
        }

        public List<AuditEvent> auditReport() {
            return Collections.unmodifiableList(
                new ArrayList<>(audit)
            );
        }

        public Map<String, String> stateSnapshot() {
            return Map.copyOf(stateMachine);
        }

        public void runValidation() {
            OperationResult first =
                submitCommand("account_balance=25000");

            if (first.status() != OperationStatus.COMMITTED) {
                throw new ConsensusException(
                    "Initial operation did not commit."
                );
            }

            if (!"25000".equals(
                stateMachine.get("account_balance")
            )) {
                throw new ConsensusException(
                    "State machine validation failed."
                );
            }

            setAvailability("N4", false);
            setAvailability("N5", false);

            OperationResult second =
                submitCommand("payment=approved");

            if (second.status() != OperationStatus.COMMITTED) {
                throw new ConsensusException(
                    "Majority operation failed."
                );
            }

            setAvailability("N3", false);

            OperationResult rejected =
                submitCommand("payment=rejected");

            if (rejected.status() != OperationStatus.REJECTED) {
                throw new ConsensusException(
                    "Quorum failure was not detected."
                );
            }

            restoreNetwork();

            setAvailability("N1", false);

            ElectionResult election = electLeader("N2");

            if (!election.elected()) {
                throw new ConsensusException(
                    "Leader reelection failed."
                );
            }

            try {
                submitCommand(" ");
                throw new ConsensusException(
                    "Empty command was accepted."
                );
            } catch (IllegalArgumentException expected) {
                System.out.println(
                    "Input validation passed."
                );
            }

            System.out.println(
                "All Java 17 enterprise consensus tests passed."
            );
        }
    }

    public static void main(String[] args) {
        try {
            System.out.println(
                "ENTERPRISE DISTRIBUTED CONSENSUS MODEL"
            );

            DistributedCluster cluster =
                new DistributedCluster(
                    List.of("N1", "N2", "N3", "N4", "N5"),
                    new StandardElectionPolicy()
                );

            System.out.println("\n1. LEADER ELECTION");

            ElectionResult election =
                cluster.electLeader("N1");

            System.out.println(election);

            if (!election.elected()) {
                throw new ConsensusException(
                    "Initial election failed."
                );
            }

            System.out.println("\n2. COORDINATED OPERATIONS");

            System.out.println(
                cluster.submitCommand("inventory=500")
            );

            System.out.println(
                cluster.submitCommand("payment=verified")
            );

            System.out.println("\n3. NETWORK PARTITION");

            cluster.setAvailability("N4", false);
            cluster.setAvailability("N5", false);

            System.out.println(
                cluster.submitCommand("order=processed")
            );

            cluster.printReport();

            System.out.println("\n4. QUORUM FAILURE");

            cluster.setAvailability("N3", false);

            System.out.println(
                cluster.submitCommand("order=delivered")
            );

            System.out.println("\n5. RECOVERY");

            cluster.restoreNetwork();
            cluster.setAvailability("N1", false);

            System.out.println(
                cluster.electLeader("N2")
            );

            cluster.printReport();

            System.out.println("\n6. VALIDATION");

            cluster.runValidation();

            System.out.println("\n7. AUDIT");

            cluster.auditReport().stream()
                .skip(
                    Math.max(
                        0,
                        cluster.auditReport().size() - 8
                    )
                )
                .forEach(System.out::println);

        } catch (Exception error) {
            System.err.println(
                "EXECUTION ERROR: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}

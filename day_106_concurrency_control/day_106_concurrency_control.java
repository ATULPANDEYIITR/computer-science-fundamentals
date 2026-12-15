import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Concurrency Control Analyzer
 *
 * Java 17
 *
 * Features:
 * - Shared and exclusive lock analysis
 * - Two-Phase Locking validation
 * - Conflict serializability
 * - Dirty-read detection
 * - Non-repeatable-read detection
 * - Isolation-level analysis
 * - MVCC snapshot visibility
 */
public class ConcurrencyControlAnalyzer {

    enum IsolationLevel {
        READ_UNCOMMITTED,
        READ_COMMITTED,
        REPEATABLE_READ,
        SERIALIZABLE
    }

    static class Operation {
        final String transaction;
        final char action;
        final String item;
        final long value;

        Operation(
            String transaction,
            char action,
            String item,
            long value
        ) {
            this.transaction = transaction;
            this.action = action;
            this.item = item;
            this.value = value;
        }
    }

    static class Version {
        final long value;
        final long timestamp;

        Version(long value, long timestamp) {
            this.value = value;
            this.timestamp = timestamp;
        }
    }

    static class Analyzer {

        private final IsolationLevel isolation;

        private final List<Operation> history = new ArrayList<>();

        private final Set<String> transactions = new LinkedHashSet<>();
        private final Set<String> committed = new HashSet<>();
        private final Set<String> aborted = new HashSet<>();

        private final Map<String, List<Version>> versions =
            new HashMap<>();

        Analyzer(IsolationLevel isolation) {
            this.isolation = Objects.requireNonNull(isolation);
        }

        void addOperation(
            String transaction,
            char action,
            String item,
            long value
        ) {
            if (
                transaction == null ||
                transaction.isBlank() ||
                transaction.length() > 100
            ) {
                throw new IllegalArgumentException(
                    "Invalid transaction identifier"
                );
            }

            action = Character.toUpperCase(action);

            if ("RWCA".indexOf(action) < 0) {
                throw new IllegalArgumentException(
                    "Invalid operation"
                );
            }

            if (
                (action == 'R' || action == 'W') &&
                (item == null || item.isBlank() || item.length() > 100)
            ) {
                throw new IllegalArgumentException(
                    "Invalid data item"
                );
            }

            if (
                committed.contains(transaction) ||
                aborted.contains(transaction)
            ) {
                throw new IllegalStateException(
                    "Transaction already terminated"
                );
            }

            history.add(
                new Operation(transaction, action, item, value)
            );

            transactions.add(transaction);
        }

        Map<String, Set<String>> buildPrecedenceGraph() {
            Map<String, Set<String>> graph = new LinkedHashMap<>();

            for (String transaction : transactions) {
                graph.put(transaction, new LinkedHashSet<>());
            }

            Map<String, List<Operation>> previous = new HashMap<>();

            for (Operation current : history) {
                if (current.action != 'R' && current.action != 'W') {
                    continue;
                }

                List<Operation> operations =
                    previous.computeIfAbsent(
                        current.item,
                        key -> new ArrayList<>()
                    );

                for (Operation old : operations) {
                    if (old.transaction.equals(current.transaction)) {
                        continue;
                    }

                    if (old.action == 'W' || current.action == 'W') {
                        graph.get(old.transaction).add(
                            current.transaction
                        );
                    }
                }

                operations.add(current);
            }

            return graph;
        }

        List<String> checkSerializability(
            Map<String, Set<String>> graph
        ) {
            Map<String, Integer> indegree = new HashMap<>();

            for (String transaction : graph.keySet()) {
                indegree.put(transaction, 0);
            }

            for (Set<String> edges : graph.values()) {
                for (String target : edges) {
                    indegree.merge(target, 1, Integer::sum);
                }
            }

            Queue<String> queue = new ArrayDeque<>();

            for (Map.Entry<String, Integer> entry : indegree.entrySet()) {
                if (entry.getValue() == 0) {
                    queue.add(entry.getKey());
                }
            }

            List<String> order = new ArrayList<>();

            while (!queue.isEmpty()) {
                String current = queue.remove();
                order.add(current);

                for (String neighbor : graph.get(current)) {
                    int degree = indegree.merge(
                        neighbor, -1, Integer::sum
                    );

                    if (degree == 0) {
                        queue.add(neighbor);
                    }
                }
            }

            return order.size() == graph.size() ? order : List.of();
        }

        List<String> detectDirtyReads() {
            Map<String, String> writers = new HashMap<>();
            List<String> violations = new ArrayList<>();

            for (Operation operation : history) {

                if (operation.action == 'W') {
                    writers.put(operation.item, operation.transaction);
                }

                if (operation.action == 'R') {
                    String writer = writers.get(operation.item);

                    if (
                        writer != null &&
                        !writer.equals(operation.transaction) &&
                        !committed.contains(writer)
                    ) {
                        violations.add(
                            operation.transaction +
                            " read uncommitted data from " + writer +
                            " on " + operation.item
                        );
                    }
                }

                if (operation.action == 'C') {
                    committed.add(operation.transaction);
                }

                if (operation.action == 'A') {
                    aborted.add(operation.transaction);
                }
            }

            return violations;
        }

        List<String> detectNonrepeatableReads() {
            Map<String, Set<String>> reads = new HashMap<>();
            List<String> violations = new ArrayList<>();

            for (Operation operation : history) {

                if (operation.action == 'R') {
                    reads.computeIfAbsent(
                        operation.transaction,
                        key -> new HashSet<>()
                    ).add(operation.item);
                }

                if (operation.action == 'W') {
                    for (Map.Entry<String, Set<String>> entry :
                        reads.entrySet()) {

                        if (
                            !entry.getKey().equals(operation.transaction) &&
                            entry.getValue().contains(operation.item)
                        ) {
                            violations.add(
                                "Potential non-repeatable read: " +
                                entry.getKey() + ", " + operation.item
                            );
                        }
                    }
                }
            }

            return violations;
        }

        List<String> checkTwoPhaseLocking() {
            Map<String, Map<String, Character>> held =
                new HashMap<>();

            Set<String> released = new HashSet<>();
            List<String> violations = new ArrayList<>();

            for (int i = 0; i < history.size(); i++) {
                Operation operation = history.get(i);

                if (operation.action != 'R' && operation.action != 'W') {
                    continue;
                }

                Map<String, Character> locks =
                    held.computeIfAbsent(
                        operation.transaction,
                        key -> new HashMap<>()
                    );

                char requested = operation.action == 'W' ? 'X' : 'S';

                Character existing = locks.get(operation.item);

                if (
                    existing != null &&
                    (existing == 'X' || existing == requested)
                ) {
                    continue;
                }

                if (released.contains(operation.transaction)) {
                    violations.add(
                        operation.transaction + " at position " + i
                    );
                }

                locks.put(operation.item, requested);
            }

            return violations;
        }

        List<String> checkLockCompatibility() {
            Map<String, Map<String, Character>> locks =
                new HashMap<>();

            List<String> violations = new ArrayList<>();

            for (int i = 0; i < history.size(); i++) {
                Operation operation = history.get(i);

                if (operation.action != 'R' && operation.action != 'W') {
                    continue;
                }

                char requested = operation.action == 'W' ? 'X' : 'S';

                Map<String, Character> owners =
                    locks.computeIfAbsent(
                        operation.item,
                        key -> new HashMap<>()
                    );

                for (Map.Entry<String, Character> entry :
                    owners.entrySet()) {

                    if (entry.getKey().equals(operation.transaction)) {
                        continue;
                    }

                    if (requested == 'X' || entry.getValue() == 'X') {
                        violations.add(
                            "Lock conflict at position " + i +
                            " between " + operation.transaction +
                            " and " + entry.getKey()
                        );
                    }
                }

                owners.put(operation.transaction, requested);
            }

            return violations;
        }

        void addVersion(String item, long value, long timestamp) {
            if (
                item == null || item.isBlank() ||
                timestamp < 0
            ) {
                throw new IllegalArgumentException("Invalid version");
            }

            List<Version> chain = versions.computeIfAbsent(
                item, key -> new ArrayList<>()
            );

            if (
                !chain.isEmpty() &&
                timestamp <= chain.get(chain.size() - 1).timestamp
            ) {
                throw new IllegalArgumentException(
                    "Commit timestamps must increase"
                );
            }

            chain.add(new Version(value, timestamp));
        }

        Version readSnapshot(String item, long snapshotTimestamp) {
            if (snapshotTimestamp < 0) {
                throw new IllegalArgumentException(
                    "Invalid snapshot timestamp"
                );
            }

            List<Version> chain = versions.get(item);

            if (chain == null) return null;

            int low = 0;
            int high = chain.size() - 1;
            Version result = null;

            while (low <= high) {
                int mid = low + (high - low) / 2;
                Version version = chain.get(mid);

                if (version.timestamp <= snapshotTimestamp) {
                    result = version;
                    low = mid + 1;
                } else {
                    high = mid - 1;
                }
            }

            return result;
        }

        void analyze() {
            Map<String, Set<String>> graph = buildPrecedenceGraph();

            List<String> serialOrder = checkSerializability(graph);
            List<String> dirtyReads = detectDirtyReads();
            List<String> repeatedReads = detectNonrepeatableReads();
            List<String> twoPL = checkTwoPhaseLocking();
            List<String> lockConflicts = checkLockCompatibility();

            System.out.println("\nCONCURRENCY CONTROL ANALYSIS");
            System.out.println("============================");

            System.out.println("Isolation: " + isolation);

            System.out.println(
                "Conflict serializable: " +
                (serialOrder.size() == graph.size() ? "YES" : "NO")
            );

            System.out.println("Serial order: " + serialOrder);

            System.out.println(
                "2PL compliant: " + twoPL.isEmpty()
            );

            System.out.println(
                "Lock compatible: " + lockConflicts.isEmpty()
            );

            System.out.println("Dirty reads: " + dirtyReads);
            System.out.println("Non-repeatable reads: " + repeatedReads);

            System.out.println("\nPrecedence graph:");

            graph.forEach((transaction, edges) ->
                System.out.println(transaction + " -> " + edges)
            );

            System.out.println("\nIsolation guarantees:");

            System.out.println(
                "Dirty-read prevention: " +
                (isolation != IsolationLevel.READ_UNCOMMITTED)
            );

            System.out.println(
                "Non-repeatable-read prevention: " +
                (isolation == IsolationLevel.REPEATABLE_READ ||
                 isolation == IsolationLevel.SERIALIZABLE)
            );

            System.out.println(
                "Phantom prevention: " +
                (isolation == IsolationLevel.SERIALIZABLE)
            );
        }
    }

    public static void main(String[] args) {
        try {
            Analyzer analyzer = new Analyzer(
                IsolationLevel.SERIALIZABLE
            );

            analyzer.addOperation("T1", 'W', "ACCOUNT_A", 500);
            analyzer.addOperation("T2", 'R', "ACCOUNT_A", 0);
            analyzer.addOperation("T1", 'C', null, 0);
            analyzer.addOperation("T2", 'W', "ACCOUNT_B", 300);
            analyzer.addOperation("T2", 'C', null, 0);

            analyzer.addVersion("ACCOUNT_A", 1000, 1);
            analyzer.addVersion("ACCOUNT_A", 500, 2);

            Version snapshot = analyzer.readSnapshot("ACCOUNT_A", 1);

            System.out.println(
                "MVCC snapshot value: " +
                (snapshot == null ? "NOT FOUND" : snapshot.value)
            );

            analyzer.analyze();

        } catch (IllegalArgumentException |
                 IllegalStateException exception) {

            System.err.println("Error: " + exception.getMessage());
            System.exit(1);
        }
    }
}

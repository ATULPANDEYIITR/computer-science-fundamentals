import java.util.*;

/* Day 113: commit DAG, branch pointers, ancestry queries and merge commits. */
class Day113VersionControl {
    record Commit(String id, String message, List<String> parents) {}
    static final class Repository {
        final Map<String, Commit> commits = new LinkedHashMap<>();
        final Map<String, String> branches = new HashMap<>();

        void addCommit(String id, String message, List<String> parents) {
            if (id == null || id.isBlank() || commits.containsKey(id) ||
                    message == null || message.isBlank())
                throw new IllegalArgumentException("Invalid or duplicate commit");
            if (!commits.keySet().containsAll(parents))
                throw new IllegalArgumentException("Unknown parent commit");
            commits.put(id, new Commit(id, message, List.copyOf(parents)));
        }
        void createBranch(String name, String commitId) {
            if (branches.containsKey(name) || !commits.containsKey(commitId))
                throw new IllegalArgumentException("Invalid branch");
            branches.put(name, commitId);
        }
        void commitOn(String branch, String id, String message) {
            String tip = branches.get(branch);
            if (tip == null) throw new IllegalArgumentException("Unknown branch");
            addCommit(id, message, List.of(tip));
            branches.put(branch, id);
        }
        boolean isAncestor(String ancestor, String descendant) {
            if (!commits.containsKey(ancestor) || !commits.containsKey(descendant))
                throw new IllegalArgumentException("Unknown commit");
            Deque<String> pending = new ArrayDeque<>();
            Set<String> visited = new HashSet<>();
            pending.push(descendant);
            while (!pending.isEmpty()) {
                String current = pending.pop();
                if (current.equals(ancestor)) return true;
                if (visited.add(current))
                    commits.get(current).parents().forEach(pending::push);
            }
            return false;
        }
        void merge(String target, String source, String mergeId) {
            String targetTip = branches.get(target), sourceTip = branches.get(source);
            if (targetTip == null || sourceTip == null)
                throw new IllegalArgumentException("Unknown branch");
            if (isAncestor(sourceTip, targetTip)) return;
            addCommit(mergeId, "Merge " + source + " into " + target,
                    List.of(targetTip, sourceTip));
            branches.put(target, mergeId);
        }
    }
    public static void main(String[] args) {
        Repository repo = new Repository();
        repo.addCommit("c1", "Initial project", List.of());
        repo.createBranch("main", "c1");
        repo.commitOn("main", "c2", "Add API contract");
        repo.createBranch("feature/report", "c2");
        repo.commitOn("feature/report", "c3", "Implement report export");
        repo.commitOn("main", "c4", "Update documentation");
        System.out.println("Feature based on main: " + repo.isAncestor("c2", "c3"));
        System.out.println("Main contains feature tip: " + repo.isAncestor("c3", "c4"));
        repo.merge("main", "feature/report", "c5");
        System.out.println("Main after merge: " + repo.branches.get("main"));
        System.out.println("Merge parents: " + repo.commits.get("c5").parents());
    }
}

#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 113: commit graph and branch references, not a full Git implementation. */
struct Commit {
    string message;
    vector<string> parents;
};
class Repository {
    map<string, Commit> commits;
    map<string, string> branches;
public:
    void addCommit(const string& id, const string& message,
                   const vector<string>& parents = {}) {
        if (id.empty() || message.empty() || commits.count(id))
            throw invalid_argument("Invalid or duplicate commit");
        for (const auto& parent : parents)
            if (!commits.count(parent)) throw invalid_argument("Unknown parent");
        commits.emplace(id, Commit{message, parents});
    }
    void createBranch(const string& name, const string& commitId) {
        if (name.empty() || branches.count(name) || !commits.count(commitId))
            throw invalid_argument("Invalid or duplicate branch");
        branches[name] = commitId;
    }
    void commitOn(const string& branch, const string& id, const string& message) {
        if (!branches.count(branch)) throw out_of_range("Unknown branch");
        addCommit(id, message, {branches.at(branch)});
        branches[branch] = id;
    }
    bool isAncestor(const string& ancestor, const string& descendant) const {
        if (!commits.count(ancestor) || !commits.count(descendant))
            throw out_of_range("Unknown commit");
        vector<string> pending{descendant};
        set<string> visited;
        while (!pending.empty()) {
            string current = pending.back();
            pending.pop_back();
            if (current == ancestor) return true;
            if (!visited.insert(current).second) continue;
            for (const auto& parent : commits.at(current).parents)
                pending.push_back(parent);
        }
        return false;
    }
    void merge(const string& target, const string& source, const string& mergeId) {
        if (!branches.count(target) || !branches.count(source))
            throw out_of_range("Unknown branch");
        string targetTip = branches.at(target);
        string sourceTip = branches.at(source);
        if (isAncestor(sourceTip, targetTip)) return;
        addCommit(mergeId, "Merge " + source + " into " + target,
                  {targetTip, sourceTip});
        branches[target] = mergeId;
        cout << "Merge parents: " << targetTip << ", " << sourceTip << '\\n';
    }
    string branchTip(const string& branch) const { return branches.at(branch); }
};
int main() {
    try {
        Repository repo;
        repo.addCommit("c1", "Initial project");
        repo.createBranch("main", "c1");
        repo.commitOn("main", "c2", "Add API contract");
        repo.createBranch("feature/report", "c2");
        repo.commitOn("feature/report", "c3", "Implement report export");
        repo.commitOn("main", "c4", "Update documentation");
        cout << boolalpha << "Feature based on main: "
             << repo.isAncestor("c2", "c3") << '\\n';
        cout << "Main contains feature tip: " << repo.isAncestor("c3", "c4") << '\\n';
        repo.merge("main", "feature/report", "c5");
        cout << "Main after merge: " << repo.branchTip("main") << '\\n';
    } catch (const exception& error) {
        cerr << "Version control lab error: " << error.what() << '\\n';
        return 1;
    }
}

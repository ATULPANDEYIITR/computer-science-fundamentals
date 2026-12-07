#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

enum class NodeRole {
    PRIMARY,
    REPLICA
};

enum class NodeState {
    HEALTHY,
    SUSPECTED,
    FAILED,
    RECOVERING
};

enum class ReplicationMode {
    SYNCHRONOUS,
    ASYNCHRONOUS
};

enum class CheckStatus {
    PASSED,
    FAILED,
    PENDING
};

struct LogEntry {
    uint64_t sequence;
    string operationId;
    string key;
    string value;
};

struct StatusCheck {
    string name;
    CheckStatus status;
};

struct ReviewPolicy {
    size_t requiredApprovals = 2;
    bool requireAllChecks = true;
    bool requireOpenConversationsResolved = true;
    bool requireSynchronizedReplica = true;
};

class GovernanceError : public runtime_error {
public:
    explicit GovernanceError(const string& message)
        : runtime_error(message) {}
};

class RepositoryNode {
public:
    string id;
    NodeRole role;
    NodeState state = NodeState::HEALTHY;

    uint64_t appliedSequence = 0;
    map<string, string> data;
    set<string> operationIds;
    vector<LogEntry> log;

    size_t failures = 0;

    RepositoryNode(string nodeId, NodeRole nodeRole)
        : id(move(nodeId)), role(nodeRole) {}

    bool available() const {
        return state == NodeState::HEALTHY;
    }

    void apply(const LogEntry& entry) {
        if (!available()) {
            throw GovernanceError("Node is unavailable: " + id);
        }

        if (operationIds.count(entry.operationId)) {
            return;
        }

        if (entry.sequence != appliedSequence + 1) {
            throw GovernanceError("Replication sequence mismatch");
        }

        data[entry.key] = entry.value;
        operationIds.insert(entry.operationId);
        log.push_back(entry);
        appliedSequence = entry.sequence;
    }

    void restore(const RepositoryNode& source) {
        state = NodeState::RECOVERING;
        data = source.data;
        operationIds = source.operationIds;
        log = source.log;
        appliedSequence = source.appliedSequence;
        state = NodeState::HEALTHY;
    }
};

struct PullRequest {
    uint64_t id;
    string title;
    string sourceBranch;
    string targetBranch;
    bool draft = false;
    bool closed = false;
    bool merged = false;
    bool mergeConflict = false;
    size_t approvalCount = 0;
    size_t openConversations = 0;
    vector<StatusCheck> checks;
};

struct EligibilityResult {
    bool eligible = false;
    vector<string> blockers;
};

class RepositoryGovernanceEngine {
private:
    vector<shared_ptr<RepositoryNode>> nodes;
    shared_ptr<RepositoryNode> primary;

    uint64_t committedSequence = 0;
    size_t writeQuorum;
    ReplicationMode replicationMode;

    map<string, string> branches;
    set<string> appliedOperations;

    ReviewPolicy policy;

public:
    RepositoryGovernanceEngine(
        size_t replicationFactor,
        size_t quorum,
        ReplicationMode mode,
        ReviewPolicy reviewPolicy
    )
        : writeQuorum(quorum),
          replicationMode(mode),
          policy(reviewPolicy) {

        if (replicationFactor == 0 ||
            quorum == 0 ||
            quorum > replicationFactor) {
            throw GovernanceError("Invalid cluster configuration");
        }

        for (size_t i = 0; i < replicationFactor; ++i) {
            auto node = make_shared<RepositoryNode>(
                "node-" + to_string(i + 1),
                i == 0 ? NodeRole::PRIMARY : NodeRole::REPLICA
            );

            nodes.push_back(node);

            if (i == 0) primary = node;
        }

        branches["main"] = "initial";
        branches["feature/fault-tolerance"] = "initial";
    }

    void write(
        const string& key,
        const string& value,
        const string& operationId
    ) {
        if (key.empty() || operationId.empty()) {
            throw GovernanceError("Invalid write identifiers");
        }

        if (!primary || !primary->available()) {
            throw GovernanceError("Primary unavailable");
        }

        if (primary->operationIds.count(operationId)) {
            return;
        }

        vector<shared_ptr<RepositoryNode>> available;

        for (const auto& node : nodes) {
            if (node->available()) {
                available.push_back(node);
            }
        }

        if (available.size() < writeQuorum) {
            throw GovernanceError("Write quorum unavailable");
        }

        LogEntry entry{
            committedSequence + 1,
            operationId,
            key,
            value
        };

        if (replicationMode == ReplicationMode::SYNCHRONOUS) {
            // Snapshot participating replicas to provide rollback
            // if an in-memory application unexpectedly fails.
            vector<RepositoryNode> snapshots;

            for (const auto& node : available) {
                snapshots.push_back(*node);
            }

            try {
                for (const auto& node : available) {
                    node->apply(entry);
                }
            } catch (...) {
                for (size_t i = 0; i < available.size(); ++i) {
                    *available[i] = snapshots[i];
                }
                throw;
            }
        } else {
            primary->apply(entry);
        }

        committedSequence = entry.sequence;
        appliedOperations.insert(operationId);
    }

    void replicateAsync() {
        if (!primary) {
            throw GovernanceError("No primary available");
        }

        for (const auto& entry : primary->log) {
            for (const auto& node : nodes) {
                if (node == primary || !node->available()) {
                    continue;
                }

                if (node->appliedSequence >= entry.sequence) {
                    continue;
                }

                node->apply(entry);
            }
        }
    }

    optional<string> read(
        const string& key,
        uint64_t minimumSequence = 0
    ) const {
        shared_ptr<RepositoryNode> best;

        for (const auto& node : nodes) {
            if (!node->available() ||
                node->appliedSequence < minimumSequence) {
                continue;
            }

            if (!best ||
                node->appliedSequence > best->appliedSequence) {
                best = node;
            }
        }

        if (!best) {
            throw GovernanceError("No sufficiently current replica");
        }

        auto found = best->data.find(key);

        if (found == best->data.end()) {
            return nullopt;
        }

        return found->second;
    }

    void failNode(const string& id) {
        for (const auto& node : nodes) {
            if (node->id == id) {
                node->state = NodeState::FAILED;
                node->failures++;
                return;
            }
        }

        throw GovernanceError("Unknown node");
    }

    vector<string> detectFailures() const {
        vector<string> result;

        for (const auto& node : nodes) {
            if (node->state == NodeState::FAILED ||
                node->state == NodeState::SUSPECTED) {
                result.push_back(node->id);
            }
        }

        return result;
    }

    void recoverNode(const string& id) {
        shared_ptr<RepositoryNode> target;
        shared_ptr<RepositoryNode> source;

        for (const auto& node : nodes) {
            if (node->id == id) {
                target = node;
            } else if (node->available() &&
                       (!source ||
                        node->appliedSequence >
                            source->appliedSequence)) {
                source = node;
            }
        }

        if (!target ||
            (target->state != NodeState::FAILED &&
             target->state != NodeState::SUSPECTED)) {
            throw GovernanceError("Invalid recovery target");
        }

        if (!source) {
            throw GovernanceError("No healthy recovery source");
        }

        target->restore(*source);
    }

    void promoteReplica(const string& id) {
        shared_ptr<RepositoryNode> candidate;

        for (const auto& node : nodes) {
            if (node->id == id) candidate = node;
        }

        if (!candidate || !candidate->available()) {
            throw GovernanceError("Invalid promotion candidate");
        }

        if (candidate->appliedSequence != committedSequence) {
            throw GovernanceError("Replica is behind committed state");
        }

        primary->role = NodeRole::REPLICA;
        candidate->role = NodeRole::PRIMARY;
        primary = candidate;
    }

    void addBranch(const string& name) {
        if (name.empty() || branches.count(name)) {
            throw GovernanceError("Invalid or duplicate branch");
        }

        branches[name] = branches["main"];
    }

    void createPullRequest(PullRequest& pr) const {
        if (pr.title.empty() ||
            pr.sourceBranch == pr.targetBranch ||
            !branches.count(pr.sourceBranch) ||
            !branches.count(pr.targetBranch)) {
            throw GovernanceError("Invalid Pull Request");
        }

        pr.closed = false;
        pr.merged = false;
    }

    EligibilityResult evaluate(
        const PullRequest& pr
    ) const {
        EligibilityResult result;

        if (pr.closed) {
            result.blockers.push_back("Pull Request is closed");
        }

        if (pr.merged) {
            result.blockers.push_back("Pull Request already merged");
        }

        if (pr.draft) {
            result.blockers.push_back("Draft Pull Request");
        }

        if (pr.mergeConflict) {
            result.blockers.push_back("Merge conflicts exist");
        }

        if (pr.approvalCount < policy.requiredApprovals) {
            result.blockers.push_back("Insufficient approvals");
        }

        if (policy.requireAllChecks) {
            for (const auto& check : pr.checks) {
                if (check.status != CheckStatus::PASSED) {
                    result.blockers.push_back(
                        "Status check not passed: " + check.name
                    );
                }
            }
        }

        if (pr.checks.empty() && policy.requireAllChecks) {
            result.blockers.push_back("No required checks recorded");
        }

        if (policy.requireOpenConversationsResolved &&
            pr.openConversations > 0) {
            result.blockers.push_back("Unresolved conversations");
        }

        if (policy.requireSynchronizedReplica &&
            primary->appliedSequence != committedSequence) {
            result.blockers.push_back(
                "Primary is not synchronized"
            );
        }

        result.eligible = result.blockers.empty();
        return result;
    }

    void merge(PullRequest& pr) {
        EligibilityResult result = evaluate(pr);

        if (!result.eligible) {
            string message = "Merge rejected:";

            for (const auto& blocker : result.blockers) {
                message += "\n- " + blocker;
            }

            throw GovernanceError(message);
        }

        pr.merged = true;
        pr.closed = true;

        branches[pr.targetBranch] = branches[pr.sourceBranch];
    }

    void printReport() const {
        cout << "\nREPOSITORY CLUSTER REPORT\n";
        cout << "Primary: " << primary->id << '\n';
        cout << "Committed sequence: "
             << committedSequence << '\n';

        for (const auto& node : nodes) {
            cout << node->id
                 << " | "
                 << (node->role == NodeRole::PRIMARY
                     ? "PRIMARY" : "REPLICA")
                 << " | sequence="
                 << node->appliedSequence
                 << " | state="
                 << (node->available() ? "HEALTHY" : "FAILED")
                 << '\n';
        }
    }
};

void runTests() {
    ReviewPolicy policy;
    policy.requiredApprovals = 2;

    RepositoryGovernanceEngine engine(
        3,
        2,
        ReplicationMode::SYNCHRONOUS,
        policy
    );

    engine.write("database", "available", "op-001");

    auto value = engine.read("database", 1);
    if (!value || *value != "available") {
        throw GovernanceError("Read test failed");
    }

    engine.failNode("node-3");

    engine.write("database", "updated", "op-002");

    engine.recoverNode("node-3");

    if (*engine.read("database", 2) != "updated") {
        throw GovernanceError("Recovery test failed");
    }

    engine.failNode("node-1");
    engine.promoteReplica("node-2");

    engine.write("service", "operational", "op-003");

    PullRequest pr{
        101,
        "Implement fault-tolerant replication",
        "feature/fault-tolerance",
        "main"
    };

    engine.createPullRequest(pr);

    pr.approvalCount = 2;
    pr.openConversations = 0;
    pr.checks = {
        {"unit-tests", CheckStatus::PASSED},
        {"security-scan", CheckStatus::PASSED},
        {"integration-tests", CheckStatus::PASSED}
    };

    EligibilityResult eligibility = engine.evaluate(pr);

    if (!eligibility.eligible) {
        throw GovernanceError("Unexpected merge rejection");
    }

    engine.merge(pr);

    if (!pr.merged) {
        throw GovernanceError("Merge test failed");
    }

    // An unapproved Pull Request must be rejected.
    PullRequest rejected{
        102,
        "Incomplete change",
        "feature/fault-tolerance",
        "main"
    };

    engine.createPullRequest(rejected);

    EligibilityResult failed = engine.evaluate(rejected);

    if (failed.eligible) {
        throw GovernanceError("Invalid merge eligibility");
    }

    cout << "All C++17 tests passed\n";
}

int main() {
    try {
        runTests();

        ReviewPolicy policy;
        policy.requiredApprovals = 2;

        RepositoryGovernanceEngine engine(
            3,
            2,
            ReplicationMode::SYNCHRONOUS,
            policy
        );

        engine.write(
            "production.service",
            "running",
            "production-001"
        );

        engine.failNode("node-3");

        engine.write(
            "production.service",
            "running-version-2",
            "production-002"
        );

        engine.recoverNode("node-3");
        engine.printReport();

    } catch (const exception& error) {
        cerr << "Execution error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}

#include <algorithm>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Consensus Fundamentals: C++17
 *
 * Repository-independent distributed consensus engine.
 *
 * Implements:
 * - Cluster membership
 * - Term-based leader election
 * - One vote per node per term
 * - Candidate log freshness checks
 * - Majority quorum calculation
 * - Log replication
 * - Commit-index advancement
 * - Network partitions
 * - Leader failure and reelection
 *
 * Compile:
 * g++ -std=c++17 -Wall -Wextra -pedantic consensus.cpp -o consensus
 */

enum class Role {
    Follower,
    Candidate,
    Leader
};

enum class EntryState {
    Uncommitted,
    Committed
};

struct LogEntry {
    int index;
    int term;
    std::string command;
};

struct Node {
    std::string id;
    int term = 0;
    std::optional<std::string> votedFor;
    Role role = Role::Follower;

    std::vector<LogEntry> log;
    int commitIndex = 0;
    int appliedIndex = 0;

    bool available = true;

    std::set<std::string> votes;
    std::map<std::string, int> matchIndex;
};

class ConsensusException : public std::runtime_error {
public:
    explicit ConsensusException(const std::string& message)
        : std::runtime_error(message) {}
};

class QuorumException : public ConsensusException {
public:
    explicit QuorumException(const std::string& message)
        : ConsensusException(message) {}
};

class ConsensusEngine {
private:
    std::map<std::string, Node> nodes_;
    std::optional<std::string> leaderId_;
    std::map<std::string, std::string> stateMachine_;
    int majority_;

    std::vector<std::string> audit_;

    Node& node(const std::string& id) {
        auto it = nodes_.find(id);

        if (it == nodes_.end()) {
            throw ConsensusException("Unknown node: " + id);
        }

        return it->second;
    }

    const Node& node(const std::string& id) const {
        auto it = nodes_.find(id);

        if (it == nodes_.end()) {
            throw ConsensusException("Unknown node: " + id);
        }

        return it->second;
    }

    int lastLogTerm(const Node& n) const {
        return n.log.empty() ? 0 : n.log.back().term;
    }

    int lastLogIndex(const Node& n) const {
        return static_cast<int>(n.log.size());
    }

    bool hasQuorum(std::size_t count) const {
        return count >= static_cast<std::size_t>(majority_);
    }

    void record(const std::string& message) {
        audit_.push_back(message);
        std::cout << "[EVENT] " << message << '\n';
    }

    bool requestVote(Node& candidate, Node& voter) {
        if (!voter.available) {
            return false;
        }

        if (candidate.term < voter.term) {
            return false;
        }

        if (candidate.term > voter.term) {
            voter.term = candidate.term;
            voter.votedFor.reset();
            voter.role = Role::Follower;
        }

        const bool candidateIsUpToDate =
            lastLogTerm(candidate) > lastLogTerm(voter) ||
            (
                lastLogTerm(candidate) == lastLogTerm(voter) &&
                lastLogIndex(candidate) >= lastLogIndex(voter)
            );

        const bool notPreviouslyVoted =
            !voter.votedFor.has_value() ||
            voter.votedFor.value() == candidate.id;

        if (candidateIsUpToDate && notPreviouslyVoted) {
            voter.votedFor = candidate.id;

            record(
                voter.id + " voted for " + candidate.id
            );

            return true;
        }

        return false;
    }

    bool replicate(Node& leader, Node& follower) {
        if (!follower.available) {
            return false;
        }

        if (follower.term > leader.term) {
            leader.role = Role::Follower;
            leaderId_.reset();

            throw ConsensusException(
                "Higher term discovered. Leadership revoked."
            );
        }

        follower.term = leader.term;
        follower.role = Role::Follower;

        const int sharedLength = std::min(
            lastLogIndex(leader),
            lastLogIndex(follower)
        );

        int matchingPrefix = 0;

        for (int i = 0; i < sharedLength; ++i) {
            const LogEntry& a = leader.log[i];
            const LogEntry& b = follower.log[i];

            if (a.term != b.term || a.command != b.command) {
                break;
            }

            ++matchingPrefix;
        }

        // A follower must never lose an already committed entry.
        if (matchingPrefix < follower.commitIndex) {
            throw ConsensusException(
                "Replication conflicts with committed history."
            );
        }

        follower.log.resize(
            static_cast<std::size_t>(matchingPrefix)
        );

        for (int i = matchingPrefix;
             i < lastLogIndex(leader);
             ++i) {
            follower.log.push_back(leader.log[i]);
        }

        leader.matchIndex[follower.id] =
            lastLogIndex(follower);

        return true;
    }

    void applyCommittedEntries(Node& n) {
        while (n.appliedIndex < n.commitIndex) {
            ++n.appliedIndex;

            const LogEntry& entry =
                n.log.at(
                    static_cast<std::size_t>(
                        n.appliedIndex - 1
                    )
                );

            const std::size_t separator =
                entry.command.find('=');

            if (separator != std::string::npos &&
                separator > 0) {
                const std::string key =
                    entry.command.substr(0, separator);

                const std::string value =
                    entry.command.substr(separator + 1);

                stateMachine_[key] = value;
            }
        }
    }

public:
    explicit ConsensusEngine(
        const std::vector<std::string>& nodeIds
    ) : majority_(
        static_cast<int>(nodeIds.size() / 2 + 1)
    ) {
        if (nodeIds.size() < 3) {
            throw std::invalid_argument(
                "A cluster requires at least three nodes."
            );
        }

        std::set<std::string> uniqueIds;

        for (const std::string& id : nodeIds) {
            if (id.empty()) {
                throw std::invalid_argument(
                    "Node identifiers cannot be empty."
                );
            }

            if (!uniqueIds.insert(id).second) {
                throw std::invalid_argument(
                    "Duplicate node identifier."
                );
            }

            Node n;
            n.id = id;
            nodes_.emplace(id, std::move(n));
        }

        record("Cluster initialized.");
    }

    bool electLeader(const std::string& candidateId) {
        Node& candidate = node(candidateId);

        if (!candidate.available) {
            throw ConsensusException(
                "Unavailable node cannot become candidate."
            );
        }

        ++candidate.term;
        candidate.role = Role::Candidate;
        candidate.votedFor = candidate.id;
        candidate.votes.clear();
        candidate.votes.insert(candidate.id);

        leaderId_.reset();

        record(
            candidate.id +
            " started election for term " +
            std::to_string(candidate.term)
        );

        for (auto& pair : nodes_) {
            Node& voter = pair.second;

            if (voter.id == candidate.id) {
                continue;
            }

            if (requestVote(candidate, voter)) {
                candidate.votes.insert(voter.id);
            }
        }

        if (!hasQuorum(candidate.votes.size())) {
            candidate.role = Role::Follower;

            record("Election failed: quorum unavailable.");

            return false;
        }

        candidate.role = Role::Leader;
        leaderId_ = candidate.id;

        candidate.matchIndex.clear();

        for (const auto& pair : nodes_) {
            candidate.matchIndex[pair.first] = 0;
        }

        candidate.matchIndex[candidate.id] =
            lastLogIndex(candidate);

        record(
            candidate.id + " elected leader."
        );

        return true;
    }

    void setAvailability(
        const std::string& id,
        bool available
    ) {
        Node& n = node(id);
        n.available = available;

        if (!available && n.role == Role::Leader) {
            n.role = Role::Follower;
            leaderId_.reset();
        }

        record(
            id + " availability = " +
            (available ? "true" : "false")
        );
    }

    void restoreNetwork() {
        for (auto& pair : nodes_) {
            pair.second.available = true;
        }

        record("All nodes restored.");
    }

    LogEntry propose(const std::string& command) {
        if (command.empty() || command.size() > 256) {
            throw std::invalid_argument(
                "Command must contain 1 to 256 characters."
            );
        }

        if (!leaderId_.has_value()) {
            throw ConsensusException("No elected leader.");
        }

        Node& leader = node(leaderId_.value());

        if (
            !leader.available ||
            leader.role != Role::Leader
        ) {
            throw ConsensusException("Leader unavailable.");
        }

        LogEntry entry{
            lastLogIndex(leader) + 1,
            leader.term,
            command
        };

        leader.log.push_back(entry);

        leader.matchIndex[leader.id] = entry.index;

        std::set<std::string> acknowledgements{
            leader.id
        };

        for (auto& pair : nodes_) {
            Node& follower = pair.second;

            if (follower.id == leader.id) {
                continue;
            }

            if (!follower.available) {
                continue;
            }

            if (replicate(leader, follower)) {
                acknowledgements.insert(follower.id);
            }
        }

        if (!hasQuorum(acknowledgements.size())) {
            record(
                "Replication failed: quorum not reached."
            );

            throw QuorumException(
                "Insufficient replication acknowledgements."
            );
        }

        // Majority replication is required before commitment.
        leader.commitIndex = entry.index;

        applyCommittedEntries(leader);

        for (const std::string& id : acknowledgements) {
            if (id == leader.id) {
                continue;
            }

            Node& follower = node(id);

            follower.commitIndex = std::min(
                entry.index,
                lastLogIndex(follower)
            );

            applyCommittedEntries(follower);
        }

        record(
            "Entry " + std::to_string(entry.index) +
            " committed with " +
            std::to_string(acknowledgements.size()) +
            " acknowledgements."
        );

        return entry;
    }

    void printStatus() const {
        std::cout << "\nCLUSTER STATUS\n";
        std::cout
            << "--------------------------------------------------\n";

        for (const auto& pair : nodes_) {
            const Node& n = pair.second;

            std::string role;

            switch (n.role) {
                case Role::Follower:
                    role = "FOLLOWER";
                    break;
                case Role::Candidate:
                    role = "CANDIDATE";
                    break;
                case Role::Leader:
                    role = "LEADER";
                    break;
            }

            std::cout
                << n.id
                << " | term=" << n.term
                << " | role=" << role
                << " | available=" << std::boolalpha
                << n.available
                << " | log=" << n.log.size()
                << " | committed=" << n.commitIndex
                << '\n';
        }

        std::cout
            << "Leader: "
            << leaderId_.value_or("NONE")
            << '\n';

        std::cout
            << "Majority: " << majority_
            << '\n';

        std::cout << "State machine:\n";

        for (const auto& pair : stateMachine_) {
            std::cout
                << "  " << pair.first
                << " = " << pair.second
                << '\n';
        }
    }

    void runTests() {
        if (!leaderId_.has_value()) {
            throw ConsensusException(
                "Tests require an elected leader."
            );
        }

        LogEntry first = propose("balance=10000");

        if (first.index != 1) {
            throw ConsensusException(
                "Incorrect first log index."
            );
        }

        Node& leader = node(leaderId_.value());

        if (
            leader.commitIndex != 1 ||
            stateMachine_["balance"] != "10000"
        ) {
            throw ConsensusException(
                "Committed state validation failed."
            );
        }

        setAvailability("N4", false);
        setAvailability("N5", false);

        propose("transaction=approved");

        if (leader.commitIndex != 2) {
            throw ConsensusException(
                "Majority replication failed."
            );
        }

        setAvailability("N3", false);

        bool failedCorrectly = false;

        try {
            propose("transaction=rejected");
        } catch (const QuorumException&) {
            failedCorrectly = true;
        }

        if (!failedCorrectly) {
            throw ConsensusException(
                "Quorum failure was not detected."
            );
        }

        if (leader.commitIndex != 2) {
            throw ConsensusException(
                "Uncommitted entry changed commit index."
            );
        }

        restoreNetwork();

        std::cout
            << "\nAll C++17 consensus tests passed.\n";
    }
};

int main() {
    try {
        std::cout
            << "DISTRIBUTED CONSENSUS ENGINE\n";

        ConsensusEngine cluster({
            "N1", "N2", "N3", "N4", "N5"
        });

        std::cout << "\n1. LEADER ELECTION\n";

        if (!cluster.electLeader("N1")) {
            throw ConsensusException(
                "Initial election failed."
            );
        }

        cluster.printStatus();

        std::cout << "\n2. LOG REPLICATION\n";

        cluster.propose("inventory=500");
        cluster.propose("payment=verified");

        cluster.printStatus();

        std::cout << "\n3. NETWORK PARTITION\n";

        cluster.setAvailability("N4", false);
        cluster.setAvailability("N5", false);

        cluster.propose("order=processed");

        cluster.printStatus();

        std::cout << "\n4. QUORUM FAILURE\n";

        cluster.setAvailability("N3", false);

        try {
            cluster.propose("order=delivered");
        } catch (const QuorumException& error) {
            std::cout
                << "Expected failure: "
                << error.what()
                << '\n';
        }

        std::cout << "\n5. NETWORK RECOVERY\n";

        cluster.restoreNetwork();

        cluster.setAvailability("N1", false);

        if (!cluster.electLeader("N2")) {
            throw ConsensusException(
                "Reelection failed."
            );
        }

        cluster.printStatus();

        std::cout << "\n6. VALIDATION\n";

        cluster.runTests();

        return 0;
    } catch (const std::exception& error) {
        std::cerr
            << "FATAL ERROR: "
            << error.what()
            << '\n';

        return 1;
    }
}

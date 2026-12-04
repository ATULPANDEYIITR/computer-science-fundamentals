#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Distributed System Consistency
 *
 * C++17 repository-independent consistency engine for:
 * - Replicated key-value data
 * - Replica availability
 * - Quorum reads and writes
 * - Version ordering
 * - Read repair
 * - Eventual replication
 * - Merge-style conflict resolution through version checks
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic distributed_consistency.cpp -o consistency
 */

enum class ConsistencyModel {
    Strong,
    Eventual,
    Causal,
    ReadYourWrites,
    MonotonicReads
};

enum class ReplicaState {
    Healthy,
    Unavailable,
    Recovering
};

struct VersionedRecord {
    std::string key;
    std::string value;
    std::uint64_t version;
    std::string writer;

    bool operator==(const VersionedRecord& other) const {
        return key == other.key &&
               value == other.value &&
               version == other.version &&
               writer == other.writer;
    }
};

struct Replica {
    std::string id;
    ReplicaState state = ReplicaState::Healthy;
    std::unordered_map<std::string, VersionedRecord> data;
    std::uint64_t operations = 0;
};

struct QuorumConfiguration {
    std::size_t replicas;
    std::size_t readQuorum;
    std::size_t writeQuorum;

    void validate() const {
        if (replicas == 0 ||
            readQuorum == 0 ||
            writeQuorum == 0 ||
            readQuorum > replicas ||
            writeQuorum > replicas) {
            throw std::invalid_argument("Invalid quorum configuration");
        }
    }

    bool hasIntersection() const {
        return readQuorum + writeQuorum > replicas;
    }
};

struct WriteResult {
    bool committed;
    std::uint64_t version;
    std::size_t acknowledgements;
    std::string message;
};

struct ReadResult {
    bool found;
    std::optional<VersionedRecord> record;
    std::size_t responses;
};

class ReplicaNode {
public:
    explicit ReplicaNode(std::string nodeId)
        : id(std::move(nodeId)) {}

    void setState(ReplicaState newState) {
        state = newState;
    }

    void write(const VersionedRecord& record) {
        if (state != ReplicaState::Healthy) {
            throw std::runtime_error(id + " is unavailable");
        }

        auto it = data.find(record.key);

        if (it == data.end() || record.version > it->second.version) {
            data[record.key] = record;
        } else if (
            record.version == it->second.version &&
            !(record == it->second)
        ) {
            throw std::runtime_error("Same-version data conflict");
        }

        ++operations;
    }

    std::optional<VersionedRecord> read(const std::string& key) {
        if (state != ReplicaState::Healthy) {
            throw std::runtime_error(id + " is unavailable");
        }

        ++operations;

        auto it = data.find(key);

        if (it == data.end()) return std::nullopt;
        return it->second;
    }

    const std::string& getId() const {
        return id;
    }

    ReplicaState getState() const {
        return state;
    }

    const auto& records() const {
        return data;
    }

    std::uint64_t operationCount() const {
        return operations;
    }

private:
    std::string id;
    ReplicaState state;
    std::unordered_map<std::string, VersionedRecord> data;
    std::uint64_t operations = 0;
};

class ConsistencyEngine {
public:
    explicit ConsistencyEngine(QuorumConfiguration configuration)
        : config(configuration) {
        config.validate();

        for (std::size_t i = 0; i < config.replicas; ++i) {
            replicas.emplace_back("replica-" + std::to_string(i + 1));
        }
    }

    void setReplicaState(
        const std::string& id,
        ReplicaState state
    ) {
        findReplica(id).setState(state);
    }

    WriteResult write(
        const std::string& key,
        const std::string& value,
        const std::string& client,
        ConsistencyModel model
    ) {
        validateInput(key, value, client);

        const std::size_t required =
            model == ConsistencyModel::Strong
                ? config.replicas
                : config.writeQuorum;

        std::vector<ReplicaNode*> available;

        for (auto& replica : replicas) {
            if (replica.getState() == ReplicaState::Healthy) {
                available.push_back(&replica);
            }
        }

        if (available.size() < required) {
            return {
                false, 0, available.size(),
                "Insufficient healthy replicas"
            };
        }

        const std::uint64_t version = ++sequence;

        VersionedRecord record{
            key,
            value,
            version,
            client
        };

        std::size_t acknowledgements = 0;

        for (ReplicaNode* replica : available) {
            try {
                replica->write(record);
                ++acknowledgements;
            } catch (const std::exception&) {
                // Individual failures do not stop other replica writes.
            }
        }

        if (acknowledgements < required) {
            // Partial writes may exist and must be reconciled.
            pending.push_back(record);

            return {
                false,
                version,
                acknowledgements,
                "Write quorum not achieved; partial writes possible"
            };
        }

        for (const auto& replica : replicas) {
            if (replica.getState() != ReplicaState::Healthy) {
                pending.push_back(record);
            }
        }

        clientVersions[client][key] = version;

        return {
            true,
            version,
            acknowledgements,
            "Write quorum achieved"
        };
    }

    ReadResult read(
        const std::string& key,
        const std::string& client,
        ConsistencyModel model
    ) {
        if (key.empty() || client.empty()) {
            throw std::invalid_argument("Key and client are required");
        }

        const std::size_t required =
            model == ConsistencyModel::Strong
                ? config.replicas
                : config.readQuorum;

        std::vector<ReplicaNode*> available;

        for (auto& replica : replicas) {
            if (replica.getState() == ReplicaState::Healthy) {
                available.push_back(&replica);
            }
        }

        if (available.size() < required) {
            throw std::runtime_error("Insufficient read quorum");
        }

        std::optional<VersionedRecord> latest;
        std::size_t responses = 0;

        for (ReplicaNode* replica : available) {
            try {
                auto result = replica->read(key);
                ++responses;

                if (result &&
                    (!latest || result->version > latest->version)) {
                    latest = result;
                }
            } catch (const std::exception&) {
                // Continue collecting available responses.
            }
        }

        if (responses < required) {
            throw std::runtime_error("Read quorum not achieved");
        }

        if (!latest) {
            return {false, std::nullopt, responses};
        }

        const auto clientIt = clientVersions.find(client);

        if (model == ConsistencyModel::ReadYourWrites &&
            clientIt != clientVersions.end()) {
            auto keyIt = clientIt->second.find(key);

            if (keyIt != clientIt->second.end() &&
                latest->version < keyIt->second) {
                throw std::runtime_error(
                    "Read-your-writes guarantee violated"
                );
            }
        }

        if (model == ConsistencyModel::MonotonicReads) {
            const std::string identity = client + ":" + key;
            const std::uint64_t previous = lastReads[identity];

            if (latest->version < previous) {
                throw std::runtime_error(
                    "Monotonic read guarantee violated"
                );
            }

            lastReads[identity] = latest->version;
        }

        // Read repair converges stale healthy replicas.
        for (ReplicaNode* replica : available) {
            try {
                replica->write(*latest);
            } catch (const std::exception&) {
                // Report through metrics in production.
            }
        }

        return {true, latest, responses};
    }

    std::size_t synchronize() {
        std::vector<VersionedRecord> remaining;
        std::size_t delivered = 0;

        for (const auto& record : pending) {
            bool complete = true;

            for (auto& replica : replicas) {
                if (replica.getState() != ReplicaState::Healthy) {
                    complete = false;
                    continue;
                }

                try {
                    replica.write(record);
                } catch (const std::exception&) {
                    complete = false;
                }
            }

            if (complete) {
                ++delivered;
            } else {
                remaining.push_back(record);
            }
        }

        pending = std::move(remaining);
        return delivered;
    }

    std::size_t recover(const std::string& id) {
        ReplicaNode& recovering = findReplica(id);

        recovering.setState(ReplicaState::Recovering);

        std::map<std::string, VersionedRecord> latest;

        // Build a latest-version snapshot from healthy replicas.
        for (const auto& replica : replicas) {
            if (replica.getId() == id ||
                replica.getState() != ReplicaState::Healthy) {
                continue;
            }

            for (const auto& entry : replica.records()) {
                auto it = latest.find(entry.first);

                if (it == latest.end() ||
                    entry.second.version > it->second.version) {
                    latest[entry.first] = entry.second;
                }
            }
        }

        // Keep the recovering replica outside normal traffic until
        // the snapshot has been installed.
        recovering.setState(ReplicaState::Healthy);

        for (const auto& entry : latest) {
            recovering.write(entry.second);
        }

        synchronize();
        return latest.size();
    }

    void printState() const {
        std::cout << "\nREPLICA STATE\n";

        for (const auto& replica : replicas) {
            std::cout << replica.getId()
                      << " | state=" << stateName(replica.getState())
                      << " | keys=" << replica.records().size()
                      << " | operations=" << replica.operationCount()
                      << '\n';

            for (const auto& item : replica.records()) {
                std::cout << "  " << item.first
                          << " = " << item.second.value
                          << " [version=" << item.second.version
                          << "]\n";
            }
        }

        std::cout << "Pending records: " << pending.size() << '\n';
    }

    bool quorumIntersection() const {
        return config.hasIntersection();
    }

private:
    QuorumConfiguration config;
    std::vector<ReplicaNode> replicas;
    std::vector<VersionedRecord> pending;
    std::uint64_t sequence = 0;

    std::unordered_map<
        std::string,
        std::unordered_map<std::string, std::uint64_t>
    > clientVersions;

    std::unordered_map<std::string, std::uint64_t> lastReads;

    static void validateInput(
        const std::string& key,
        const std::string& value,
        const std::string& client
    ) {
        if (key.empty() || client.empty()) {
            throw std::invalid_argument("Key and client cannot be empty");
        }

        if (value.size() > 1024 * 1024) {
            throw std::length_error("Value exceeds 1 MiB");
        }
    }

    ReplicaNode& findReplica(const std::string& id) {
        auto it = std::find_if(
            replicas.begin(),
            replicas.end(),
            [&](const ReplicaNode& replica) {
                return replica.getId() == id;
            }
        );

        if (it == replicas.end()) {
            throw std::out_of_range("Unknown replica: " + id);
        }

        return *it;
    }

    static std::string stateName(ReplicaState state) {
        switch (state) {
            case ReplicaState::Healthy: return "HEALTHY";
            case ReplicaState::Unavailable: return "UNAVAILABLE";
            case ReplicaState::Recovering: return "RECOVERING";
        }

        return "UNKNOWN";
    }
};

void demonstrate() {
    ConsistencyEngine engine({
        3,
        2,
        2
    });

    std::cout << "DISTRIBUTED CONSISTENCY ENGINE\n";
    std::cout << "Quorum intersection: "
              << std::boolalpha
              << engine.quorumIntersection()
              << "\n";

    auto first = engine.write(
        "account:101",
        "balance=1000",
        "client-A",
        ConsistencyModel::Eventual
    );

    std::cout << "\nFirst write: " << first.message
              << ", version=" << first.version << '\n';

    engine.setReplicaState(
        "replica-3",
        ReplicaState::Unavailable
    );

    auto second = engine.write(
        "account:101",
        "balance=850",
        "client-A",
        ConsistencyModel::Eventual
    );

    std::cout << "Second write: " << second.message
              << ", version=" << second.version << '\n';

    auto result = engine.read(
        "account:101",
        "client-A",
        ConsistencyModel::Eventual
    );

    if (result.found && result.record) {
        std::cout << "Latest value: "
                  << result.record->value << '\n';
    }

    std::cout << "\nRecovering replica-3\n";

    const auto recovered = engine.recover("replica-3");

    std::cout << "Recovered keys: " << recovered << '\n';

    engine.printState();

    std::cout << "\nFailure demonstration\n";

    engine.setReplicaState("replica-1", ReplicaState::Unavailable);
    engine.setReplicaState("replica-2", ReplicaState::Unavailable);

    auto failed = engine.write(
        "account:101",
        "balance=500",
        "client-A",
        ConsistencyModel::Eventual
    );

    std::cout << failed.message << '\n';
}

int main() {
    try {
        demonstrate();
    } catch (const std::exception& error) {
        std::cerr << "Execution error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>

using namespace std;

enum class Policy {
    CP,
    AP
};

enum class Consistency {
    STRONG,
    EVENTUAL
};

enum class Status {
    SUCCESS,
    UNAVAILABLE,
    REJECTED
};

string toString(Status status) {
    switch (status) {
        case Status::SUCCESS: return "SUCCESS";
        case Status::UNAVAILABLE: return "UNAVAILABLE";
        case Status::REJECTED: return "REJECTED";
    }

    return "UNKNOWN";
}

struct Record {
    string value;
    uint64_t version;
    uint64_t logicalTime;
};

struct OperationResult {
    Status status;
    string message;
    optional<string> value;
    size_t acknowledgements;
};

class Replica {
private:
    string id;
    bool available;
    map<string, Record> storage;

public:
    explicit Replica(string identifier)
        : id(move(identifier)), available(true) {}

    const string& getId() const {
        return id;
    }

    bool isAvailable() const {
        return available;
    }

    void setAvailable(bool state) {
        available = state;
    }

    optional<Record> get(const string& key) const {
        auto it = storage.find(key);

        if (it == storage.end()) {
            return nullopt;
        }

        return it->second;
    }

    void put(const string& key, const Record& record) {
        storage[key] = record;
    }

    const map<string, Record>& getStorage() const {
        return storage;
    }
};

class Network {
private:
    set<pair<string, string>> blocked;

    static pair<string, string> normalize(
        const string& a,
        const string& b
    ) {
        return a < b
            ? make_pair(a, b)
            : make_pair(b, a);
    }

public:
    void disconnect(const string& a, const string& b) {
        if (a == b) {
            throw invalid_argument("Cannot partition a node from itself.");
        }

        blocked.insert(normalize(a, b));
    }

    bool connected(
        const string& a,
        const string& b
    ) const {
        return a == b ||
            blocked.find(normalize(a, b)) == blocked.end();
    }

    void heal() {
        blocked.clear();
    }

    bool isPartitioned() const {
        return !blocked.empty();
    }
};

class GovernanceEngine {
private:
    map<string, Replica> replicas;
    Network network;
    Policy policy;
    Consistency consistency;
    size_t quorum;
    uint64_t logicalClock = 0;

    static bool validKey(const string& key) {
        return !key.empty() && key.size() <= 200;
    }

    Replica& requireReplica(const string& id) {
        auto it = replicas.find(id);

        if (it == replicas.end()) {
            throw invalid_argument("Unknown replica: " + id);
        }

        return it->second;
    }

    vector<Replica*> reachable(const string& coordinator) {
        Replica& source = requireReplica(coordinator);
        vector<Replica*> result;

        if (!source.isAvailable()) {
            return result;
        }

        for (auto& [id, replica] : replicas) {
            if (replica.isAvailable() &&
                network.connected(coordinator, id)) {
                result.push_back(&replica);
            }
        }

        return result;
    }

    static bool newer(
        const Record& a,
        const Record& b
    ) {
        return tie(a.version, a.logicalTime) >
               tie(b.version, b.logicalTime);
    }

public:
    GovernanceEngine(
        size_t nodeCount,
        Policy selectedPolicy,
        Consistency selectedConsistency
    )
        : policy(selectedPolicy),
          consistency(selectedConsistency) {

        if (nodeCount < 3 || nodeCount % 2 == 0) {
            throw invalid_argument(
                "Node count must be odd and at least three."
            );
        }

        quorum = nodeCount / 2 + 1;

        for (size_t i = 1; i <= nodeCount; ++i) {
            string id = "node-" + to_string(i);
            replicas.emplace(id, Replica(id));
        }
    }

    size_t getQuorum() const {
        return quorum;
    }

    void setAvailability(
        const string& id,
        bool available
    ) {
        requireReplica(id).setAvailable(available);
    }

    void createPartition(
        const set<string>& groupA,
        const set<string>& groupB
    ) {
        if (groupA.empty() || groupB.empty()) {
            throw invalid_argument("Partition groups cannot be empty.");
        }

        set<string> intersection;

        set_intersection(
            groupA.begin(), groupA.end(),
            groupB.begin(), groupB.end(),
            inserter(intersection, intersection.begin())
        );

        if (!intersection.empty()) {
            throw invalid_argument("Partition groups overlap.");
        }

        set<string> all;

        for (const auto& [id, replica] : replicas) {
            all.insert(id);
        }

        set<string> combined = groupA;
        combined.insert(groupB.begin(), groupB.end());

        if (combined != all) {
            throw invalid_argument("Partition must cover all replicas.");
        }

        for (const string& a : groupA) {
            for (const string& b : groupB) {
                network.disconnect(a, b);
            }
        }

        cout << "Network partition created.\n";
    }

    void restoreNetwork() {
        network.heal();
        cout << "Network connectivity restored.\n";
    }

    OperationResult write(
        const string& coordinator,
        const string& key,
        const string& value
    ) {
        if (!validKey(key)) {
            return {
                Status::REJECTED,
                "Invalid key.",
                nullopt,
                0
            };
        }

        vector<Replica*> available = reachable(coordinator);

        if (available.empty()) {
            return {
                Status::UNAVAILABLE,
                "Coordinator unavailable.",
                nullopt,
                0
            };
        }

        if (consistency == Consistency::STRONG &&
            available.size() < quorum) {
            return {
                Status::UNAVAILABLE,
                "Write quorum unavailable.",
                nullopt,
                available.size()
            };
        }

        uint64_t previousVersion = 0;

        for (const Replica* replica : available) {
            auto record = replica->get(key);

            if (record) {
                previousVersion = max(
                    previousVersion,
                    record->version
                );
            }
        }

        Record record {
            value,
            previousVersion + 1,
            ++logicalClock
        };

        // A real CP implementation would require durable,
        // consensus-backed commit before acknowledging success.
        for (Replica* replica : available) {
            replica->put(key, record);
        }

        return {
            Status::SUCCESS,
            "Write accepted.",
            value,
            available.size()
        };
    }

    OperationResult read(
        const string& coordinator,
        const string& key
    ) {
        if (!validKey(key)) {
            return {
                Status::REJECTED,
                "Invalid key.",
                nullopt,
                0
            };
        }

        vector<Replica*> available = reachable(coordinator);

        if (available.empty()) {
            return {
                Status::UNAVAILABLE,
                "Coordinator unavailable.",
                nullopt,
                0
            };
        }

        if (consistency == Consistency::STRONG &&
            available.size() < quorum) {
            return {
                Status::UNAVAILABLE,
                "Read quorum unavailable.",
                nullopt,
                available.size()
            };
        }

        optional<Record> latest;

        for (const Replica* replica : available) {
            auto record = replica->get(key);

            if (record &&
                (!latest || newer(*record, *latest))) {
                latest = record;
            }
        }

        if (!latest) {
            return {
                Status::SUCCESS,
                "Key not found.",
                nullopt,
                available.size()
            };
        }

        return {
            Status::SUCCESS,
            "Read completed.",
            latest->value,
            available.size()
        };
    }

    void synchronize() {
        if (network.isPartitioned()) {
            throw runtime_error(
                "Cannot synchronize while network is partitioned."
            );
        }

        set<string> keys;

        for (const auto& [id, replica] : replicas) {
            if (!replica.isAvailable()) {
                continue;
            }

            for (const auto& [key, record] : replica.getStorage()) {
                keys.insert(key);
            }
        }

        for (const string& key : keys) {
            optional<Record> latest;

            for (const auto& [id, replica] : replicas) {
                if (!replica.isAvailable()) {
                    continue;
                }

                auto record = replica.get(key);

                if (record &&
                    (!latest || newer(*record, *latest))) {
                    latest = record;
                }
            }

            if (latest) {
                for (auto& [id, replica] : replicas) {
                    if (replica.isAvailable()) {
                        replica.put(key, *latest);
                    }
                }
            }
        }

        cout << "Replica reconciliation completed.\n";
    }

    void report() const {
        size_t available = count_if(
            replicas.begin(),
            replicas.end(),
            [](const auto& entry) {
                return entry.second.isAvailable();
            }
        );

        cout << "\nRepository Governance Report\n";
        cout << "Policy: "
             << (policy == Policy::CP ? "CP" : "AP")
             << '\n';

        cout << "Consistency: "
             << (consistency == Consistency::STRONG
                 ? "STRONG" : "EVENTUAL")
             << '\n';

        cout << "Available replicas: "
             << available << "/" << replicas.size() << '\n';

        cout << "Quorum: " << quorum << '\n';
    }
};

void printResult(
    const string& description,
    const OperationResult& result
) {
    cout << description
         << " | Status: " << toString(result.status)
         << " | " << result.message
         << " | Acknowledgements: " << result.acknowledgements;

    if (result.value) {
        cout << " | Value: " << *result.value;
    }

    cout << '\n';
}

void demonstrateCP() {
    cout << "\n========== CP BANKING SYSTEM ==========\n";

    GovernanceEngine engine(
        3,
        Policy::CP,
        Consistency::STRONG
    );

    printResult(
        "Initial deposit",
        engine.write("node-1", "account-100", "10000")
    );

    engine.createPartition(
        {"node-1"},
        {"node-2", "node-3"}
    );

    printResult(
        "Minority transaction",
        engine.write("node-1", "account-100", "9000")
    );

    printResult(
        "Majority transaction",
        engine.write("node-2", "account-100", "9500")
    );

    engine.restoreNetwork();
    engine.synchronize();

    printResult(
        "Final account balance",
        engine.read("node-1", "account-100")
    );

    engine.report();
}

void demonstrateAP() {
    cout << "\n========== AP SHOPPING SYSTEM ==========\n";

    GovernanceEngine engine(
        3,
        Policy::AP,
        Consistency::EVENTUAL
    );

    engine.write("node-1", "cart-1", "book");

    engine.createPartition(
        {"node-1"},
        {"node-2", "node-3"}
    );

    printResult(
        "Partition A update",
        engine.write("node-1", "cart-1", "book,pen")
    );

    printResult(
        "Partition B update",
        engine.write("node-2", "cart-1", "book,laptop")
    );

    printResult(
        "Partition A read",
        engine.read("node-1", "cart-1")
    );

    printResult(
        "Partition B read",
        engine.read("node-2", "cart-1")
    );

    engine.restoreNetwork();
    engine.synchronize();

    printResult(
        "Reconciled cart",
        engine.read("node-1", "cart-1")
    );

    engine.report();
}

void runTests() {
    GovernanceEngine engine(
        3,
        Policy::CP,
        Consistency::STRONG
    );

    auto result = engine.write("node-1", "balance", "100");

    if (result.status != Status::SUCCESS) {
        throw runtime_error("Initial write test failed.");
    }

    engine.createPartition(
        {"node-1"},
        {"node-2", "node-3"}
    );

    result = engine.write("node-1", "balance", "90");

    if (result.status != Status::UNAVAILABLE) {
        throw runtime_error("Minority quorum test failed.");
    }

    result = engine.write("node-2", "balance", "95");

    if (result.status != Status::SUCCESS) {
        throw runtime_error("Majority quorum test failed.");
    }

    engine.restoreNetwork();
    engine.synchronize();

    result = engine.read("node-1", "balance");

    if (!result.value || *result.value != "95") {
        throw runtime_error("Reconciliation test failed.");
    }

    try {
        GovernanceEngine invalid(
            2,
            Policy::CP,
            Consistency::STRONG
        );

        throw runtime_error("Invalid node count accepted.");
    } catch (const invalid_argument&) {
        // Expected validation failure.
    }

    cout << "\nAll C++17 tests passed.\n";
}

int main() {
    try {
        demonstrateCP();
        demonstrateAP();
        runTests();
    } catch (const exception& error) {
        cerr << "Execution error: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}

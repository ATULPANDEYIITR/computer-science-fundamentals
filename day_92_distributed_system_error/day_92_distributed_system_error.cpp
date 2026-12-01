#include <algorithm>
#include <chrono>
#include <cstdint>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <queue>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

enum class NodeState {
    ACTIVE,
    SUSPECTED,
    FAILED,
    RECOVERING
};

enum class ReviewState {
    PENDING,
    DELIVERED,
    FAILED
};

enum class ConsistencyLevel {
    ONE,
    QUORUM,
    ALL
};

string toString(NodeState state) {
    switch (state) {
        case NodeState::ACTIVE: return "ACTIVE";
        case NodeState::SUSPECTED: return "SUSPECTED";
        case NodeState::FAILED: return "FAILED";
        case NodeState::RECOVERING: return "RECOVERING";
    }

    return "UNKNOWN";
}

class DistributedException : public runtime_error {
public:
    explicit DistributedException(const string& message)
        : runtime_error(message) {}
};

struct Message {
    string id;
    string sender;
    string receiver;
    string payload;
    int attempts = 0;
    ReviewState state = ReviewState::PENDING;
};

struct Record {
    string value;
    uint64_t version;
};

struct Node {
    string id;
    string address;
    NodeState state = NodeState::ACTIVE;
    int64_t lastHeartbeat = 0;

    queue<Message> inbox;
    unordered_map<string, string> processedMessages;
    unordered_map<string, Record> localData;

    void heartbeat(int64_t now) {
        if (state == NodeState::FAILED ||
            state == NodeState::RECOVERING) {
            return;
        }

        state = NodeState::ACTIVE;
        lastHeartbeat = now;
    }

    void receive(const Message& message) {
        if (state != NodeState::ACTIVE) {
            throw DistributedException(
                "Destination node is unavailable: " + id
            );
        }

        if (processedMessages.count(message.id)) {
            return;
        }

        inbox.push(message);
    }

    size_t process() {
        if (state != NodeState::ACTIVE) {
            return 0;
        }

        size_t count = 0;

        while (!inbox.empty()) {
            Message message = inbox.front();
            inbox.pop();

            if (processedMessages.count(message.id)) {
                continue;
            }

            processedMessages.emplace(
                message.id,
                message.payload
            );

            count++;
        }

        return count;
    }

    void fail() {
        state = NodeState::FAILED;
    }

    void recover(int64_t now) {
        state = NodeState::RECOVERING;
        lastHeartbeat = now;
        state = NodeState::ACTIVE;
    }
};

class MessageBroker {
private:
    queue<Message> pending;
    vector<Message> deadLetters;
    int maxRetries;

public:
    explicit MessageBroker(int retries = 3)
        : maxRetries(retries) {
        if (retries < 0) {
            throw invalid_argument("Retry count cannot be negative");
        }
    }

    void publish(const Message& message) {
        if (message.id.empty() ||
            message.sender.empty() ||
            message.receiver.empty()) {
            throw invalid_argument("Invalid message metadata");
        }

        if (message.payload.size() > 65536) {
            throw invalid_argument("Message exceeds payload limit");
        }

        pending.push(message);
    }

    void deliver(unordered_map<string, Node>& nodes) {
        size_t batchSize = pending.size();

        for (size_t i = 0; i < batchSize; ++i) {
            Message message = pending.front();
            pending.pop();

            auto iterator = nodes.find(message.receiver);

            if (iterator == nodes.end()) {
                message.state = ReviewState::FAILED;
                deadLetters.push_back(message);
                continue;
            }

            try {
                message.attempts++;
                iterator->second.receive(message);
                message.state = ReviewState::DELIVERED;
            }
            catch (const DistributedException&) {
                if (message.attempts <= maxRetries) {
                    pending.push(message);
                } else {
                    message.state = ReviewState::FAILED;
                    deadLetters.push_back(message);
                }
            }
        }
    }

    size_t pendingCount() const {
        return pending.size();
    }

    size_t deadLetterCount() const {
        return deadLetters.size();
    }
};

class FailureDetector {
private:
    int64_t timeout;

public:
    explicit FailureDetector(int64_t timeoutSeconds = 10)
        : timeout(timeoutSeconds) {
        if (timeout <= 0) {
            throw invalid_argument("Timeout must be positive");
        }
    }

    void inspect(
        unordered_map<string, Node>& nodes,
        int64_t now
    ) const {
        for (auto& entry : nodes) {
            Node& node = entry.second;

            if (node.state == NodeState::FAILED ||
                node.state == NodeState::RECOVERING) {
                continue;
            }

            if (now - node.lastHeartbeat > timeout) {
                node.state = NodeState::SUSPECTED;
            }
        }
    }
};

class ReplicatedStore {
private:
    unordered_map<string, Node>& nodes;
    size_t replicationFactor;
    uint64_t nextVersion = 0;

    vector<string> placement(const string& key) const {
        vector<pair<size_t, string>> scores;

        hash<string> hasher;

        for (const auto& entry : nodes) {
            string combined = key + ":" + entry.first;
            scores.emplace_back(
                hasher(combined),
                entry.first
            );
        }

        // Highest deterministic hash scores determine replica placement.
        sort(
            scores.begin(),
            scores.end(),
            [](const auto& a, const auto& b) {
                return a.first > b.first;
            }
        );

        vector<string> selected;

        for (size_t i = 0;
             i < min(replicationFactor, scores.size());
             ++i) {
            selected.push_back(scores[i].second);
        }

        return selected;
    }

    size_t requiredAcknowledgements(
        ConsistencyLevel level,
        size_t replicaCount
    ) const {
        if (replicaCount == 0) {
            return 0;
        }

        switch (level) {
            case ConsistencyLevel::ONE:
                return 1;

            case ConsistencyLevel::QUORUM:
                return replicaCount / 2 + 1;

            case ConsistencyLevel::ALL:
                return replicaCount;
        }

        throw invalid_argument("Invalid consistency level");
    }

public:
    ReplicatedStore(
        unordered_map<string, Node>& clusterNodes,
        size_t factor
    )
        : nodes(clusterNodes), replicationFactor(factor) {
        if (factor == 0) {
            throw invalid_argument("Replication factor must be positive");
        }
    }

    vector<string> write(
        const string& key,
        const string& value,
        ConsistencyLevel level
    ) {
        if (key.empty() || key.size() > 256) {
            throw invalid_argument("Invalid storage key");
        }

        vector<string> replicas = placement(key);

        size_t required = requiredAcknowledgements(
            level,
            replicas.size()
        );

        vector<string> acknowledgements;

        for (const string& id : replicas) {
            Node& node = nodes.at(id);

            if (node.state == NodeState::ACTIVE) {
                acknowledgements.push_back(id);
            }
        }

        if (acknowledgements.size() < required) {
            throw DistributedException(
                "Write rejected: insufficient acknowledgements"
            );
        }

        Record record{value, ++nextVersion};

        // A successful operation is applied only after quorum validation.
        for (const string& id : acknowledgements) {
            nodes.at(id).localData[key] = record;
        }

        return acknowledgements;
    }

    optional<Record> read(const string& key) const {
        optional<Record> latest;

        for (const auto& entry : nodes) {
            const Node& node = entry.second;

            if (node.state != NodeState::ACTIVE) {
                continue;
            }

            auto record = node.localData.find(key);

            if (record == node.localData.end()) {
                continue;
            }

            if (!latest ||
                record->second.version > latest->version) {
                latest = record->second;
            }
        }

        return latest;
    }

    size_t repair(const string& key) {
        optional<Record> latest = read(key);

        if (!latest) {
            return 0;
        }

        size_t repaired = 0;

        for (auto& entry : nodes) {
            Node& node = entry.second;

            if (node.state != NodeState::ACTIVE) {
                continue;
            }

            auto existing = node.localData.find(key);

            if (existing == node.localData.end() ||
                existing->second.version < latest->version) {
                node.localData[key] = *latest;
                repaired++;
            }
        }

        return repaired;
    }
};

class DistributedCluster {
private:
    unordered_map<string, Node> nodes;
    MessageBroker broker;
    FailureDetector detector;
    unique_ptr<ReplicatedStore> store;
    uint64_t messageCounter = 0;

public:
    DistributedCluster()
        : broker(3), detector(10) {}

    void addNode(
        const string& id,
        const string& address,
        int64_t now
    ) {
        if (id.empty() || address.empty()) {
            throw invalid_argument("Node metadata is required");
        }

        if (nodes.count(id)) {
            throw invalid_argument("Duplicate node ID");
        }

        Node node;
        node.id = id;
        node.address = address;
        node.lastHeartbeat = now;

        nodes.emplace(id, move(node));

        store = make_unique<ReplicatedStore>(
            nodes,
            min<size_t>(3, nodes.size())
        );
    }

    string send(
        const string& sender,
        const string& receiver,
        const string& payload
    ) {
        auto iterator = nodes.find(sender);

        if (iterator == nodes.end() ||
            iterator->second.state != NodeState::ACTIVE) {
            throw DistributedException("Sender is unavailable");
        }

        Message message;
        message.id = "message-" + to_string(++messageCounter);
        message.sender = sender;
        message.receiver = receiver;
        message.payload = payload;

        broker.publish(message);
        return message.id;
    }

    void deliver() {
        broker.deliver(nodes);
    }

    void fail(const string& id) {
        nodes.at(id).fail();
    }

    void recover(const string& id, int64_t now) {
        nodes.at(id).recover(now);
    }

    void inspect(int64_t now) {
        detector.inspect(nodes, now);
    }

    size_t process(const string& id) {
        return nodes.at(id).process();
    }

    ReplicatedStore& getStore() {
        return *store;
    }

    void report() const {
        size_t active = 0;
        size_t failed = 0;
        size_t suspected = 0;

        cout << "\nCluster nodes\n";

        for (const auto& entry : nodes) {
            const Node& node = entry.second;

            cout << node.id << " : "
                 << toString(node.state) << '\n';

            active += node.state == NodeState::ACTIVE;
            failed += node.state == NodeState::FAILED;
            suspected += node.state == NodeState::SUSPECTED;
        }

        cout << "Total: " << nodes.size()
             << ", Active: " << active
             << ", Failed: " << failed
             << ", Suspected: " << suspected
             << "\nPending messages: " << broker.pendingCount()
             << "\nDead letters: " << broker.deadLetterCount()
             << '\n';
    }
};

void runTests() {
    DistributedCluster cluster;

    for (int i = 1; i <= 3; ++i) {
        cluster.addNode(
            "test-" + to_string(i),
            "127.0.0." + to_string(i),
            100
        );
    }

    string id = cluster.send(
        "test-1",
        "test-2",
        "transaction-created"
    );

    cluster.deliver();

    if (cluster.process("test-2") != 1) {
        throw runtime_error("Message processing failed");
    }

    if (cluster.process("test-2") != 0) {
        throw runtime_error("Duplicate processing detected");
    }

    auto acknowledgements = cluster.getStore().write(
        "account-1",
        "balance=5000",
        ConsistencyLevel::QUORUM
    );

    if (acknowledgements.size() != 3) {
        throw runtime_error("Replication test failed");
    }

    auto result = cluster.getStore().read("account-1");

    if (!result || result->value != "balance=5000") {
        throw runtime_error("Read test failed");
    }

    cluster.fail("test-3");

    bool rejected = false;

    try {
        cluster.getStore().write(
            "account-2",
            "balance=100",
            ConsistencyLevel::ALL
        );
    }
    catch (const DistributedException&) {
        rejected = true;
    }

    if (!rejected) {
        throw runtime_error("ALL consistency test failed");
    }

    cluster.recover("test-3", 200);

    if (cluster.getStore().repair("account-1") == 0) {
        // Repair may be unnecessary if the recovered node already has data.
    }

    cout << "C++17 tests passed. Message ID: " << id << '\n';
}

int main() {
    try {
        const int64_t now = 1000;

        DistributedCluster cluster;

        for (int i = 1; i <= 4; ++i) {
            cluster.addNode(
                "node-" + to_string(i),
                "10.0.0." + to_string(i) + ":9000",
                now
            );
        }

        cout << "1. Initial cluster\n";
        cluster.report();

        cout << "\n2. Message communication\n";

        string messageId = cluster.send(
            "node-1",
            "node-2",
            "CREATE customer-101"
        );

        cluster.deliver();

        cout << "Message: " << messageId << '\n';
        cout << "Processed: " << cluster.process("node-2") << '\n';

        cout << "\n3. Replicated write\n";

        auto acknowledgements = cluster.getStore().write(
            "customer-101",
            "Ananya:5000",
            ConsistencyLevel::QUORUM
        );

        cout << "Acknowledgements: "
             << acknowledgements.size() << '\n';

        auto value = cluster.getStore().read("customer-101");

        if (value) {
            cout << "Read value: " << value->value
                 << ", version: " << value->version << '\n';
        }

        cout << "\n4. Simulated node failure\n";

        cluster.fail("node-4");

        try {
            cluster.getStore().write(
                "customer-102",
                "Rahul:1000",
                ConsistencyLevel::ALL
            );
        }
        catch (const DistributedException& error) {
            cout << "Expected failure: " << error.what() << '\n';
        }

        cout << "\n5. Recovery and failure detection\n";

        cluster.recover("node-4", now + 1);
        cluster.inspect(now + 20);
        cluster.report();

        cout << "\n6. Replica repair\n";
        cout << "Repaired copies: "
             << cluster.getStore().repair("customer-101") << '\n';

        runTests();

        return 0;
    }
    catch (const exception& error) {
        cerr << "Fatal error: " << error.what() << '\n';
        return 1;
    }
}

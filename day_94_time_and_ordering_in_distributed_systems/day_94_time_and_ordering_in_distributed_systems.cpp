#include <algorithm>
#include <cmath>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

/*
 * Distributed time and ordering engine.
 *
 * Features:
 * - Physical clocks
 * - Clock offset and drift
 * - Lamport logical clocks
 * - Vector clocks
 * - Causal relationships
 * - Concurrent event detection
 * - Message exchange
 * - Merge eligibility for causal delivery
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic main.cpp -o clock_engine
 */

enum class EventType {
    LOCAL,
    SEND,
    RECEIVE
};

enum class CausalOrder {
    BEFORE,
    AFTER,
    EQUAL,
    CONCURRENT
};

string toString(EventType type) {
    switch (type) {
        case EventType::LOCAL: return "LOCAL";
        case EventType::SEND: return "SEND";
        case EventType::RECEIVE: return "RECEIVE";
    }

    throw runtime_error("Unknown event type");
}

string toString(CausalOrder order) {
    switch (order) {
        case CausalOrder::BEFORE: return "BEFORE";
        case CausalOrder::AFTER: return "AFTER";
        case CausalOrder::EQUAL: return "EQUAL";
        case CausalOrder::CONCURRENT: return "CONCURRENT";
    }

    throw runtime_error("Unknown causal order");
}

struct PhysicalClock {
    double offset;
    double drift;

    PhysicalClock(double offset = 0.0, double drift = 0.0)
        : offset(offset), drift(drift) {
        if (!isfinite(offset) || !isfinite(drift) ||
            drift <= -1.0) {
            throw invalid_argument("Invalid clock configuration");
        }
    }

    double read(double realTime) const {
        if (!isfinite(realTime) || realTime < 0) {
            throw invalid_argument("Invalid real time");
        }

        return realTime * (1.0 + drift) + offset;
    }

    void synchronize(double observedOffset) {
        if (!isfinite(observedOffset)) {
            throw invalid_argument("Invalid offset");
        }

        offset -= observedOffset;
    }
};

class LamportClock {
private:
    uint64_t counter = 0;

public:
    uint64_t tick() {
        if (counter == UINT64_MAX) {
            throw overflow_error("Lamport clock overflow");
        }

        return ++counter;
    }

    uint64_t send() {
        return tick();
    }

    uint64_t receive(uint64_t remote) {
        counter = max(counter, remote);

        if (counter == UINT64_MAX) {
            throw overflow_error("Lamport clock overflow");
        }

        return ++counter;
    }

    uint64_t value() const {
        return counter;
    }
};

class VectorClock {
private:
    string nodeId;
    map<string, uint64_t> values;

public:
    VectorClock(
        const string& node,
        const vector<string>& members
    ) : nodeId(node) {

        set<string> uniqueMembers(
            members.begin(),
            members.end()
        );

        if (uniqueMembers.size() != members.size() ||
            uniqueMembers.find(node) == uniqueMembers.end()) {
            throw invalid_argument("Invalid cluster membership");
        }

        for (const auto& member : members) {
            values[member] = 0;
        }
    }

    void tick() {
        if (values.at(nodeId) == UINT64_MAX) {
            throw overflow_error("Vector clock overflow");
        }

        ++values[nodeId];
    }

    const map<string, uint64_t>& snapshot() const {
        return values;
    }

    void receive(const map<string, uint64_t>& remote) {
        if (remote.size() != values.size()) {
            throw invalid_argument("Vector dimension mismatch");
        }

        for (const auto& [node, value] : remote) {
            if (values.find(node) == values.end()) {
                throw invalid_argument("Unknown cluster member");
            }
        }

        for (auto& [node, value] : values) {
            value = max(value, remote.at(node));
        }

        tick();
    }

    CausalOrder compare(const VectorClock& other) const {
        if (values.size() != other.values.size()) {
            throw invalid_argument("Incompatible vector clocks");
        }

        bool less = false;
        bool greater = false;

        for (const auto& [node, value] : values) {
            auto found = other.values.find(node);

            if (found == other.values.end()) {
                throw invalid_argument("Different cluster membership");
            }

            if (value < found->second) less = true;
            if (value > found->second) greater = true;
        }

        if (!less && !greater) return CausalOrder::EQUAL;
        if (less && !greater) return CausalOrder::BEFORE;
        if (greater && !less) return CausalOrder::AFTER;

        return CausalOrder::CONCURRENT;
    }

    string serialize() const {
        string result = "{";

        for (auto it = values.begin(); it != values.end(); ++it) {
            if (it != values.begin()) result += ", ";

            result += it->first + ":" + to_string(it->second);
        }

        return result + "}";
    }
};

struct Message {
    string id;
    string sender;
    uint64_t lamportTime;
    map<string, uint64_t> vectorTime;
};

struct Event {
    string id;
    string node;
    EventType type;
    double physicalTime;
    uint64_t lamportTime;
    map<string, uint64_t> vectorTime;
};

class DistributedNode {
private:
    string id;
    PhysicalClock physical;
    LamportClock lamport;
    VectorClock vector;
    uint64_t sequence = 0;

    vector<Event> events;

    Event createEvent(
        EventType type,
        double realTime
    ) {
        if (sequence == UINT64_MAX) {
            throw overflow_error("Event sequence overflow");
        }

        vector.tick();

        Event event {
            id + "-" + to_string(++sequence),
            id,
            type,
            physical.read(realTime),
            lamport.tick(),
            vector.snapshot()
        };

        events.push_back(event);
        return event;
    }

public:
    DistributedNode(
        string nodeId,
        const vector<string>& members,
        PhysicalClock clock = PhysicalClock()
    )
        : id(move(nodeId)),
          physical(clock),
          vector(id, members) {}

    Event localEvent(double realTime) {
        return createEvent(EventType::LOCAL, realTime);
    }

    Message send(
        const string& messageId,
        double realTime
    ) {
        if (messageId.empty()) {
            throw invalid_argument("Message ID required");
        }

        Event event = createEvent(EventType::SEND, realTime);

        return Message {
            messageId,
            id,
            event.lamportTime,
            event.vectorTime
        };
    }

    Event receive(
        const Message& message,
        double realTime
    ) {
        if (message.id.empty() || message.sender == id) {
            throw invalid_argument("Invalid message");
        }

        lamport.receive(message.lamportTime);
        vector.receive(message.vectorTime);

        // The receive event is later than the send event.
        return createEvent(EventType::RECEIVE, realTime);
    }

    const vector<Event>& getEvents() const {
        return events;
    }

    const string& getId() const {
        return id;
    }
};

class GovernanceEngine {
private:
    map<string, DistributedNode*> nodes;

public:
    void registerNode(DistributedNode& node) {
        if (!nodes.emplace(node.getId(), &node).second) {
            throw invalid_argument("Duplicate node registration");
        }
    }

    vector<Event> collectEvents() const {
        vector<Event> result;

        for (const auto& [id, node] : nodes) {
            const auto& events = node->getEvents();

            result.insert(
                result.end(),
                events.begin(),
                events.end()
            );
        }

        return result;
    }

    vector<Event> deterministicOrder() const {
        auto result = collectEvents();

        // Lamport order is a total ordering with deterministic tie-breaking.
        // It does not establish causality for concurrent events.
        sort(
            result.begin(),
            result.end(),
            [](const Event& a, const Event& b) {
                if (a.lamportTime != b.lamportTime) {
                    return a.lamportTime < b.lamportTime;
                }

                if (a.node != b.node) {
                    return a.node < b.node;
                }

                return a.id < b.id;
            }
        );

        return result;
    }

    void report() const {
        cout << "\nDETERMINISTIC EVENT ORDER\n";

        for (const auto& event : deterministicOrder()) {
            cout << left << setw(12) << event.id
                 << setw(10) << event.node
                 << setw(10) << toString(event.type)
                 << "Physical=" << fixed << setprecision(4)
                 << event.physicalTime
                 << " Lamport=" << event.lamportTime
                 << "\n";
        }
    }
};

int main() {
    try {
        const vector<string> members = {"A", "B", "C"};

        DistributedNode a(
            "A",
            members,
            PhysicalClock(2.5, 0.0001)
        );

        DistributedNode b(
            "B",
            members,
            PhysicalClock(-1.5, -0.00005)
        );

        DistributedNode c("C", members);

        GovernanceEngine engine;

        engine.registerNode(a);
        engine.registerNode(b);
        engine.registerNode(c);

        a.localEvent(10.0);

        Message message = a.send("MSG-001", 11.0);

        b.localEvent(11.5);

        Event received = b.receive(message, 12.0);

        c.localEvent(13.0);

        cout << "MESSAGE DELIVERY\n";
        cout << "Message: " << message.id << "\n";
        cout << "Sender Lamport: " << message.lamportTime << "\n";
        cout << "Receiver Lamport: " << received.lamportTime << "\n";

        VectorClock independentA("A", members);
        VectorClock independentB("B", members);

        independentA.tick();
        independentB.tick();

        cout << "\nCAUSALITY EVALUATION\n";

        cout << "Independent events: "
             << toString(independentA.compare(independentB))
             << "\n";

        VectorClock causalA("A", members);
        VectorClock causalB("B", members);

        causalA.tick();
        causalB.receive(causalA.snapshot());

        cout << "Causally related events: "
             << toString(causalA.compare(causalB))
             << "\n";

        engine.report();

        cout << "\nPHYSICAL CLOCK COMPARISON\n";

        cout << "Node A: " << a.getEvents()[0].physicalTime << "\n";
        cout << "Node B: " << b.getEvents()[0].physicalTime << "\n";

        cout << "\nSimulation completed successfully.\n";

    } catch (const exception& error) {
        cerr << "Execution failure: " << error.what() << "\n";
        return 1;
    }

    return 0;
}

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <queue>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

/*
 * Distributed System Architecture
 *
 * C++17 implementation of a distributed infrastructure
 * governance and routing engine.
 *
 * Models:
 * - Physical and logical nodes
 * - Client-server communication
 * - Peer-to-peer membership
 * - Microservice dependencies
 * - Service discovery
 * - Weighted request routing
 * - Circuit breakers
 * - Distributed health
 * - Replication
 * - Failure detection
 *
 * Build:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic distributed.cpp -o distributed
 */

namespace distributed {

// ============================================================
// 1. DOMAIN MODEL
// ============================================================

enum class NodeType {
    CLIENT,
    SERVER,
    PEER,
    MICROSERVICE,
    DATABASE,
    MESSAGE_BROKER
};

enum class NodeStatus {
    HEALTHY,
    DEGRADED,
    UNAVAILABLE
};

enum class CircuitState {
    CLOSED,
    OPEN,
    HALF_OPEN
};

enum class ConsistencyModel {
    STRONG,
    EVENTUAL
};

std::string toString(NodeStatus status) {
    switch (status) {
        case NodeStatus::HEALTHY: return "HEALTHY";
        case NodeStatus::DEGRADED: return "DEGRADED";
        case NodeStatus::UNAVAILABLE: return "UNAVAILABLE";
    }

    return "UNKNOWN";
}

struct Node {
    std::string id;
    NodeType type;
    NodeStatus status = NodeStatus::HEALTHY;
    double capacity = 1.0;
    double load = 0.0;
    std::uint64_t requests = 0;

    void validate() const {
        if (id.empty()) {
            throw std::invalid_argument("Node ID is required");
        }

        if (!std::isfinite(capacity) || capacity <= 0.0) {
            throw std::invalid_argument("Invalid node capacity");
        }

        if (!std::isfinite(load) || load < 0.0) {
            throw std::invalid_argument("Invalid node load");
        }
    }

    double utilization() const {
        return load / capacity;
    }
};

struct Request {
    std::string requestId;
    std::string source;
    std::string service;
    std::size_t payloadBytes = 0;
};

struct RoutingResult {
    bool accepted = false;
    std::string nodeId;
    std::string reason;
};


// ============================================================
// 2. CIRCUIT BREAKER
// ============================================================

class CircuitBreaker {
private:
    std::size_t threshold_;
    std::size_t failures_ = 0;
    CircuitState state_ = CircuitState::CLOSED;

    std::chrono::steady_clock::time_point openedAt_;
    std::chrono::seconds recoveryTimeout_;

    bool trialInProgress_ = false;

public:
    CircuitBreaker(
        std::size_t threshold = 3,
        std::chrono::seconds timeout = std::chrono::seconds(5)
    )
        : threshold_(threshold), recoveryTimeout_(timeout) {

        if (threshold_ == 0 || timeout.count() <= 0) {
            throw std::invalid_argument("Invalid breaker configuration");
        }
    }

    bool allowRequest() {
        using Clock = std::chrono::steady_clock;

        if (state_ == CircuitState::CLOSED) {
            return true;
        }

        if (state_ == CircuitState::OPEN) {
            if (Clock::now() - openedAt_ < recoveryTimeout_) {
                return false;
            }

            state_ = CircuitState::HALF_OPEN;
            trialInProgress_ = false;
        }

        if (state_ == CircuitState::HALF_OPEN) {
            if (trialInProgress_) {
                return false;
            }

            trialInProgress_ = true;
            return true;
        }

        return false;
    }

    void success() {
        failures_ = 0;
        state_ = CircuitState::CLOSED;
        trialInProgress_ = false;
    }

    void failure() {
        ++failures_;
        trialInProgress_ = false;

        if (
            state_ == CircuitState::HALF_OPEN ||
            failures_ >= threshold_
        ) {
            state_ = CircuitState::OPEN;
            openedAt_ = std::chrono::steady_clock::now();
        }
    }

    CircuitState state() const {
        return state_;
    }
};


// ============================================================
// 3. NODE REGISTRY
// ============================================================

class NodeRegistry {
private:
    std::unordered_map<std::string, Node> nodes_;

public:
    void registerNode(const Node& node) {
        node.validate();

        if (nodes_.count(node.id)) {
            throw std::runtime_error("Duplicate node ID: " + node.id);
        }

        nodes_.emplace(node.id, node);
    }

    void unregisterNode(const std::string& id) {
        if (nodes_.erase(id) == 0) {
            throw std::runtime_error("Node not found: " + id);
        }
    }

    Node& get(const std::string& id) {
        auto it = nodes_.find(id);

        if (it == nodes_.end()) {
            throw std::runtime_error("Unknown node: " + id);
        }

        return it->second;
    }

    const Node& get(const std::string& id) const {
        auto it = nodes_.find(id);

        if (it == nodes_.end()) {
            throw std::runtime_error("Unknown node: " + id);
        }

        return it->second;
    }

    std::vector<Node> list(NodeType type) const {
        std::vector<Node> result;

        for (const auto& [id, node] : nodes_) {
            if (node.type == type) {
                result.push_back(node);
            }
        }

        return result;
    }

    std::size_t size() const {
        return nodes_.size();
    }
};


// ============================================================
// 4. SERVICE DISCOVERY
// ============================================================

class ServiceDiscovery {
private:
    struct ServiceInstance {
        std::string nodeId;
        std::string serviceName;
        CircuitBreaker breaker;
    };

    std::unordered_map<
        std::string,
        std::vector<std::shared_ptr<ServiceInstance>>
    > instances_;

    NodeRegistry& registry_;
    std::unordered_map<std::string, std::size_t> cursor_;

public:
    explicit ServiceDiscovery(NodeRegistry& registry)
        : registry_(registry) {}

    void registerService(
        const std::string& service,
        const std::string& nodeId
    ) {
        if (service.empty()) {
            throw std::invalid_argument("Service name required");
        }

        const Node& node = registry_.get(nodeId);

        if (node.type != NodeType::MICROSERVICE) {
            throw std::invalid_argument(
                "Registered node must be a microservice"
            );
        }

        auto& instances = instances_[service];

        for (const auto& instance : instances) {
            if (instance->nodeId == nodeId) {
                return;
            }
        }

        instances.push_back(std::make_shared<ServiceInstance>(
            ServiceInstance{nodeId, service, CircuitBreaker()}
        ));
    }

    void removeService(
        const std::string& service,
        const std::string& nodeId
    ) {
        auto it = instances_.find(service);

        if (it == instances_.end()) {
            return;
        }

        auto& list = it->second;

        list.erase(
            std::remove_if(
                list.begin(),
                list.end(),
                [&](const auto& instance) {
                    return instance->nodeId == nodeId;
                }
            ),
            list.end()
        );
    }

    std::optional<std::string> resolve(
        const std::string& service
    ) {
        auto it = instances_.find(service);

        if (it == instances_.end() || it->second.empty()) {
            return std::nullopt;
        }

        auto& instances = it->second;
        const std::size_t count = instances.size();

        for (std::size_t attempt = 0; attempt < count; ++attempt) {
            std::size_t index = cursor_[service]++ % count;
            auto& instance = instances[index];

            Node& node = registry_.get(instance->nodeId);

            if (
                node.status == NodeStatus::UNAVAILABLE ||
                !instance->breaker.allowRequest()
            ) {
                continue;
            }

            return instance->nodeId;
        }

        return std::nullopt;
    }

    void recordSuccess(
        const std::string& service,
        const std::string& nodeId
    ) {
        for (auto& instance : instances_[service]) {
            if (instance->nodeId == nodeId) {
                instance->breaker.success();
                return;
            }
        }
    }

    void recordFailure(
        const std::string& service,
        const std::string& nodeId
    ) {
        for (auto& instance : instances_[service]) {
            if (instance->nodeId == nodeId) {
                instance->breaker.failure();
                return;
            }
        }
    }
};


// ============================================================
// 5. LOAD BALANCING
// ============================================================

class LoadBalancer {
private:
    NodeRegistry& registry_;
    ServiceDiscovery& discovery_;

public:
    LoadBalancer(
        NodeRegistry& registry,
        ServiceDiscovery& discovery
    )
        : registry_(registry), discovery_(discovery) {}

    RoutingResult route(const Request& request) {
        if (
            request.requestId.empty() ||
            request.source.empty() ||
            request.service.empty()
        ) {
            return {
                false, "", "Invalid request metadata"
            };
        }

        if (request.payloadBytes > 1024 * 1024) {
            return {
                false, "", "Request payload exceeds 1 MiB"
            };
        }

        auto selected = discovery_.resolve(request.service);

        if (!selected) {
            return {
                false, "", "No eligible service instance"
            };
        }

        Node& node = registry_.get(*selected);

        if (node.utilization() >= 1.0) {
            return {
                false, "", "Selected instance has no spare capacity"
            };
        }

        ++node.requests;
        node.load += 1.0;

        return {
            true, *selected, "Request routed successfully"
        };
    }

    void complete(const std::string& nodeId) {
        Node& node = registry_.get(nodeId);
        node.load = std::max(0.0, node.load - 1.0);
    }
};


// ============================================================
// 6. PEER-TO-PEER NETWORK
// ============================================================

class PeerNetwork {
private:
    std::unordered_map<std::string, std::set<std::string>> adjacency_;
    std::unordered_map<
        std::string,
        std::unordered_map<std::string, std::string>
    > storage_;

public:
    void addPeer(const std::string& peerId) {
        if (peerId.empty()) {
            throw std::invalid_argument("Peer ID required");
        }

        adjacency_.try_emplace(peerId);
    }

    void connect(
        const std::string& first,
        const std::string& second
    ) {
        if (first == second) {
            throw std::invalid_argument("Self connection forbidden");
        }

        if (!adjacency_.count(first) || !adjacency_.count(second)) {
            throw std::runtime_error("Both peers must be registered");
        }

        adjacency_[first].insert(second);
        adjacency_[second].insert(first);
    }

    void disconnect(
        const std::string& first,
        const std::string& second
    ) {
        adjacency_[first].erase(second);
        adjacency_[second].erase(first);
    }

    void publish(
        const std::string& source,
        const std::string& key,
        const std::string& value
    ) {
        if (!adjacency_.count(source) || key.empty()) {
            throw std::invalid_argument("Invalid replication request");
        }

        // Direct neighbors receive the update.
        storage_[source][key] = value;

        for (const auto& peer : adjacency_[source]) {
            storage_[peer][key] = value;
        }
    }

    std::optional<std::string> read(
        const std::string& peer,
        const std::string& key
    ) const {
        auto peerIt = storage_.find(peer);

        if (peerIt == storage_.end()) {
            return std::nullopt;
        }

        auto valueIt = peerIt->second.find(key);

        if (valueIt == peerIt->second.end()) {
            return std::nullopt;
        }

        return valueIt->second;
    }

    std::size_t degree(const std::string& peer) const {
        auto it = adjacency_.find(peer);

        if (it == adjacency_.end()) {
            return 0;
        }

        return it->second.size();
    }
};


// ============================================================
// 7. DISTRIBUTED REPLICATION
// ============================================================

struct VersionedValue {
    std::uint64_t version;
    std::string value;
};

class ReplicatedStore {
private:
    std::unordered_map<
        std::string,
        std::unordered_map<std::string, VersionedValue>
    > replicas_;

public:
    void addReplica(const std::string& nodeId) {
        if (nodeId.empty()) {
            throw std::invalid_argument("Replica ID required");
        }

        replicas_.try_emplace(nodeId);
    }

    void write(
        const std::string& source,
        const std::string& key,
        const std::string& value,
        std::uint64_t version
    ) {
        if (!replicas_.count(source) || key.empty() || version == 0) {
            throw std::invalid_argument("Invalid write");
        }

        auto& existing = replicas_[source][key];

        if (version <= existing.version) {
            throw std::runtime_error("Stale or duplicate write");
        }

        VersionedValue update{version, value};
        existing = update;

        // Eventual replication to all currently registered replicas.
        for (auto& [replica, data] : replicas_) {
            if (replica == source) {
                continue;
            }

            auto it = data.find(key);

            if (it == data.end() || it->second.version < version) {
                data[key] = update;
            }
        }
    }

    std::optional<VersionedValue> read(
        const std::string& replica,
        const std::string& key
    ) const {
        auto node = replicas_.find(replica);

        if (node == replicas_.end()) {
            return std::nullopt;
        }

        auto value = node->second.find(key);

        if (value == node->second.end()) {
            return std::nullopt;
        }

        return value->second;
    }
};


// ============================================================
// 8. DISTRIBUTED DEPENDENCY GRAPH
// ============================================================

class DependencyGraph {
private:
    std::unordered_map<
        std::string,
        std::vector<std::string>
    > edges_;

public:
    void addDependency(
        const std::string& service,
        const std::string& dependency
    ) {
        if (service.empty() || dependency.empty()) {
            throw std::invalid_argument("Service names required");
        }

        if (service == dependency) {
            throw std::invalid_argument("Self dependency forbidden");
        }

        edges_[service].push_back(dependency);

        if (hasCycle()) {
            edges_[service].pop_back();
            throw std::runtime_error("Dependency cycle detected");
        }
    }

    bool hasCycle() const {
        enum class Mark {
            NONE,
            VISITING,
            COMPLETE
        };

        std::unordered_map<std::string, Mark> marks;

        std::function<bool(const std::string&)> visit =
            [&](const std::string& node) {
                if (marks[node] == Mark::VISITING) {
                    return true;
                }

                if (marks[node] == Mark::COMPLETE) {
                    return false;
                }

                marks[node] = Mark::VISITING;

                auto it = edges_.find(node);

                if (it != edges_.end()) {
                    for (const auto& next : it->second) {
                        if (visit(next)) {
                            return true;
                        }
                    }
                }

                marks[node] = Mark::COMPLETE;
                return false;
            };

        for (const auto& [node, dependencies] : edges_) {
            if (visit(node)) {
                return true;
            }
        }

        return false;
    }

    std::size_t serviceCount() const {
        return edges_.size();
    }
};


// ============================================================
// 9. INTEGRATED DISTRIBUTED GOVERNANCE ENGINE
// ============================================================

class DistributedSystem {
private:
    NodeRegistry registry_;
    ServiceDiscovery discovery_;
    LoadBalancer balancer_;
    PeerNetwork peers_;
    ReplicatedStore storage_;
    DependencyGraph dependencies_;

public:
    DistributedSystem()
        : discovery_(registry_),
          balancer_(registry_, discovery_) {}

    void addNode(const Node& node) {
        registry_.registerNode(node);

        if (node.type == NodeType::PEER) {
            peers_.addPeer(node.id);
        }

        if (node.type == NodeType::DATABASE) {
            storage_.addReplica(node.id);
        }
    }

    void registerService(
        const std::string& name,
        const std::string& nodeId
    ) {
        discovery_.registerService(name, nodeId);
    }

    RoutingResult process(const Request& request) {
        return balancer_.route(request);
    }

    void completeRequest(const std::string& nodeId) {
        balancer_.complete(nodeId);
    }

    void peerConnect(
        const std::string& first,
        const std::string& second
    ) {
        peers_.connect(first, second);
    }

    void peerPublish(
        const std::string& source,
        const std::string& key,
        const std::string& value
    ) {
        peers_.publish(source, key, value);
    }

    std::optional<std::string> peerRead(
        const std::string& peer,
        const std::string& key
    ) const {
        return peers_.read(peer, key);
    }

    void addDependency(
        const std::string& service,
        const std::string& dependency
    ) {
        dependencies_.addDependency(service, dependency);
    }

    void replicate(
        const std::string& source,
        const std::string& key,
        const std::string& value,
        std::uint64_t version
    ) {
        storage_.write(source, key, value, version);
    }

    std::optional<VersionedValue> readReplica(
        const std::string& replica,
        const std::string& key
    ) const {
        return storage_.read(replica, key);
    }

    void setNodeStatus(
        const std::string& nodeId,
        NodeStatus status
    ) {
        registry_.get(nodeId).status = status;
    }

    void printReport() const {
        std::cout << "\nDISTRIBUTED INFRASTRUCTURE REPORT\n";
        std::cout << "---------------------------------\n";

        for (NodeType type : {
            NodeType::SERVER,
            NodeType::MICROSERVICE,
            NodeType::PEER,
            NodeType::DATABASE
        }) {
            for (const Node& node : registry_.list(type)) {
                std::cout
                    << std::left
                    << std::setw(20) << node.id
                    << std::setw(15) << toString(node.status)
                    << "requests=" << node.requests
                    << " utilization=" << std::fixed
                    << std::setprecision(2)
                    << node.utilization()
                    << '\n';
            }
        }

        std::cout
            << "Registered nodes: " << registry_.size()
            << '\n';
    }

    void completeAll() {
        // Requests in this simulation are completed synchronously.
        // Individual completion remains explicit through the balancer.
    }
};


// ============================================================
// 10. REALISTIC DISTRIBUTED WORKLOAD
// ============================================================

void runScenario() {
    DistributedSystem system;

    system.addNode({
        "api-01", NodeType::SERVER,
        NodeStatus::HEALTHY, 100.0, 0.0, 0
    });

    system.addNode({
        "inventory-01", NodeType::MICROSERVICE,
        NodeStatus::HEALTHY, 100.0, 0.0, 0
    });

    system.addNode({
        "inventory-02", NodeType::MICROSERVICE,
        NodeStatus::HEALTHY, 80.0, 0.0, 0
    });

    system.addNode({
        "payment-01", NodeType::MICROSERVICE,
        NodeStatus::HEALTHY, 60.0, 0.0, 0
    });

    system.addNode({
        "peer-01", NodeType::PEER
    });

    system.addNode({
        "peer-02", NodeType::PEER
    });

    system.addNode({
        "database-primary", NodeType::DATABASE
    });

    system.addNode({
        "database-replica", NodeType::DATABASE
    });

    system.registerService("inventory", "inventory-01");
    system.registerService("inventory", "inventory-02");
    system.registerService("payment", "payment-01");

    system.addDependency("checkout", "inventory");
    system.addDependency("checkout", "payment");

    std::cout << "\nCLIENT-SERVER AND MICROSERVICE ROUTING\n";

    for (int i = 1; i <= 5; ++i) {
        Request request{
            "REQ-" + std::to_string(i),
            "web-client",
            "inventory",
            512
        };

        RoutingResult result = system.process(request);

        std::cout
            << request.requestId
            << " accepted=" << std::boolalpha << result.accepted
            << " node=" << result.nodeId
            << " reason=" << result.reason
            << '\n';

        if (result.accepted) {
            system.completeRequest(result.nodeId);
        }
    }

    std::cout << "\nNODE FAILURE HANDLING\n";

    system.setNodeStatus(
        "inventory-01",
        NodeStatus::UNAVAILABLE
    );

    RoutingResult fallback = system.process({
        "REQ-FAILOVER",
        "web-client",
        "inventory",
        512
    });

    std::cout
        << "Failover accepted: " << fallback.accepted
        << ", destination: " << fallback.nodeId
        << '\n';

    if (fallback.accepted) {
        system.completeRequest(fallback.nodeId);
    }

    std::cout << "\nPEER-TO-PEER REPLICATION\n";

    system.peerConnect("peer-01", "peer-02");

    system.peerPublish(
        "peer-01",
        "document-100",
        "distributed-value"
    );

    auto peerValue = system.peerRead(
        "peer-02",
        "document-100"
    );

    std::cout
        << "Peer 02 received: "
        << peerValue.value_or("NOT FOUND")
        << '\n';

    std::cout << "\nDATABASE REPLICATION\n";

    system.replicate(
        "database-primary",
        "customer-100",
        "ACTIVE",
        1
    );

    auto replica = system.readReplica(
        "database-replica",
        "customer-100"
    );

    if (replica) {
        std::cout
            << "Replica version: " << replica->version
            << ", value: " << replica->value
            << '\n';
    }

    std::cout << "\nGOVERNANCE REPORT\n";
    system.printReport();
}


// ============================================================
// 11. SELF-TESTS
// ============================================================

void runTests() {
    NodeRegistry registry;

    registry.registerNode({
        "service-01", NodeType::MICROSERVICE
    });

    ServiceDiscovery discovery(registry);
    discovery.registerService("orders", "service-01");

    auto selected = discovery.resolve("orders");

    if (!selected || *selected != "service-01") {
        throw std::runtime_error("Service discovery test failed");
    }

    PeerNetwork network;

    network.addPeer("a");
    network.addPeer("b");
    network.connect("a", "b");

    network.publish("a", "key", "value");

    if (network.read("b", "key") != std::optional<std::string>("value")) {
        throw std::runtime_error("Peer replication test failed");
    }

    ReplicatedStore store;

    store.addReplica("primary");
    store.addReplica("secondary");

    store.write("primary", "key", "value", 1);

    auto value = store.read("secondary", "key");

    if (!value || value->value != "value") {
        throw std::runtime_error("Database replication test failed");
    }

    DependencyGraph graph;

    graph.addDependency("A", "B");
    graph.addDependency("B", "C");

    bool cycleRejected = false;

    try {
        graph.addDependency("C", "A");
    } catch (const std::runtime_error&) {
        cycleRejected = true;
    }

    if (!cycleRejected || graph.hasCycle()) {
        throw std::runtime_error("Dependency validation failed");
    }

    CircuitBreaker breaker(1);

    breaker.failure();

    if (breaker.state() != CircuitState::OPEN) {
        throw std::runtime_error("Circuit breaker test failed");
    }

    std::cout << "\nAll C++17 tests passed.\n";
}

} // namespace distributed


// ============================================================
// 12. MAIN
// ============================================================

int main() {
    try {
        distributed::runTests();
        distributed::runScenario();

        return 0;
    } catch (const std::exception& exception) {
        std::cerr
            << "Distributed system error: "
            << exception.what()
            << '\n';

        return 1;
    }
}

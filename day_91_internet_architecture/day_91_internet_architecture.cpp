#include <algorithm>
#include <cstdint>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>

using namespace std;

// ============================================================
// INTERNET ARCHITECTURE GOVERNANCE AND ROUTING ENGINE
// C++17, standard library only.
// ============================================================

class NetworkException : public runtime_error {
public:
    explicit NetworkException(const string& message)
        : runtime_error(message) {}
};

class ValidationException : public NetworkException {
public:
    explicit ValidationException(const string& message)
        : NetworkException(message) {}
};

class RoutingException : public NetworkException {
public:
    explicit RoutingException(const string& message)
        : NetworkException(message) {}
};

enum class ISPType {
    Tier1,
    Tier2,
    Tier3
};

enum class Relationship {
    Customer,
    Provider,
    Peer
};

enum class RouteState {
    Active,
    Withdrawn
};

string toString(ISPType type) {
    switch (type) {
        case ISPType::Tier1: return "Tier 1";
        case ISPType::Tier2: return "Tier 2";
        case ISPType::Tier3: return "Tier 3";
    }

    throw ValidationException("Unknown ISP type");
}


// ============================================================
// IPv4 AND CIDR OPERATIONS
// ============================================================

uint32_t parseIPv4(const string& address) {
    stringstream stream(address);
    string part;
    uint32_t result = 0;
    int count = 0;

    while (getline(stream, part, '.')) {
        if (part.empty() || part.size() > 3) {
            throw ValidationException("Invalid IPv4 address");
        }

        size_t position = 0;
        int octet;

        try {
            octet = stoi(part, &position);
        } catch (...) {
            throw ValidationException("Invalid IPv4 octet");
        }

        if (position != part.size() || octet < 0 || octet > 255) {
            throw ValidationException("IPv4 octet out of range");
        }

        result = (result << 8) | static_cast<uint32_t>(octet);
        count++;
    }

    if (count != 4) {
        throw ValidationException("IPv4 requires four octets");
    }

    return result;
}


struct Prefix {
    uint32_t network;
    int length;

    static Prefix parse(const string& cidr) {
        size_t separator = cidr.find('/');

        if (separator == string::npos) {
            throw ValidationException("CIDR prefix requires /length");
        }

        string address = cidr.substr(0, separator);
        string lengthText = cidr.substr(separator + 1);

        if (lengthText.empty()) {
            throw ValidationException("Missing prefix length");
        }

        size_t position = 0;
        int length;

        try {
            length = stoi(lengthText, &position);
        } catch (...) {
            throw ValidationException("Invalid prefix length");
        }

        if (position != lengthText.size() || length < 0 || length > 32) {
            throw ValidationException("Prefix length must be 0-32");
        }

        uint32_t ip = parseIPv4(address);

        uint32_t mask = length == 0
            ? 0
            : (0xFFFFFFFFu << (32 - length));

        return {
            ip & mask,
            length
        };
    }

    bool contains(uint32_t address) const {
        uint32_t mask = length == 0
            ? 0
            : (0xFFFFFFFFu << (32 - length));

        return (address & mask) == network;
    }

    string toString() const {
        return std::to_string(
            (network >> 24) & 255
        ) + "." + std::to_string(
            (network >> 16) & 255
        ) + "." + std::to_string(
            (network >> 8) & 255
        ) + "." + std::to_string(
            network & 255
        ) + "/" + std::to_string(length);
    }
};


// ============================================================
// DOMAIN MODELS
// ============================================================

struct AutonomousSystem {
    uint32_t asn;
    string name;
    ISPType type;
    string country;

    AutonomousSystem(
        uint32_t number,
        string systemName,
        ISPType ispType,
        string location
    ) : asn(number),
        name(move(systemName)),
        type(ispType),
        country(move(location)) {

        if (asn == 0) {
            throw ValidationException("ASN zero is invalid");
        }

        if (name.empty() || country.empty()) {
            throw ValidationException("AS metadata required");
        }
    }
};


struct BGPRoute {
    Prefix prefix;
    uint32_t nextHop;
    vector<uint32_t> asPath;
    int localPreference;
    int med;
    RouteState state;

    BGPRoute(
        const string& cidr,
        uint32_t nextHopASN,
        vector<uint32_t> path,
        int preference = 100,
        int metric = 0
    ) :
        prefix(Prefix::parse(cidr)),
        nextHop(nextHopASN),
        asPath(move(path)),
        localPreference(preference),
        med(metric),
        state(RouteState::Active) {

        if (nextHop == 0 || preference < 0 || metric < 0) {
            throw ValidationException("Invalid BGP route attributes");
        }

        for (uint32_t asn : asPath) {
            if (asn == 0) {
                throw ValidationException("Invalid AS path");
            }
        }
    }
};


struct CDNNode {
    string name;
    string region;
    string ip;
    double latencyMs;
    double capacityMbps;
    bool available;

    CDNNode(
        string nodeName,
        string nodeRegion,
        string address,
        double latency,
        double capacity
    ) :
        name(move(nodeName)),
        region(move(nodeRegion)),
        ip(move(address)),
        latencyMs(latency),
        capacityMbps(capacity),
        available(true) {

        parseIPv4(ip);

        if (latency < 0 || capacity <= 0) {
            throw ValidationException("Invalid CDN performance data");
        }
    }
};


// ============================================================
// AUTONOMOUS SYSTEM TOPOLOGY
// ============================================================

class InternetTopology {
private:
    map<uint32_t, AutonomousSystem> systems;

    struct Links {
        set<uint32_t> customers;
        set<uint32_t> providers;
        set<uint32_t> peers;
    };

    map<uint32_t, Links> links;

public:
    void addSystem(const AutonomousSystem& system) {
        if (systems.count(system.asn)) {
            throw ValidationException("Duplicate ASN");
        }

        systems.emplace(system.asn, system);
        links.emplace(system.asn, Links{});
    }

    void connect(
        uint32_t first,
        uint32_t second,
        Relationship relationship
    ) {
        if (!systems.count(first) || !systems.count(second)) {
            throw NetworkException("Unknown AS in connection");
        }

        if (first == second) {
            throw ValidationException("Self-connection prohibited");
        }

        if (relationship == Relationship::Customer) {
            links[first].customers.insert(second);
            links[second].providers.insert(first);
        } else if (relationship == Relationship::Provider) {
            links[first].providers.insert(second);
            links[second].customers.insert(first);
        } else {
            links[first].peers.insert(second);
            links[second].peers.insert(first);
        }
    }

    bool connected(uint32_t first, uint32_t second) const {
        if (!links.count(first)) return false;

        const auto& entry = links.at(first);

        return entry.customers.count(second) ||
               entry.providers.count(second) ||
               entry.peers.count(second);
    }

    void printTopology() const {
        cout << "\nAUTONOMOUS SYSTEM TOPOLOGY\n";

        for (const auto& [asn, system] : systems) {
            cout << "AS" << asn
                 << " | " << system.name
                 << " | " << toString(system.type)
                 << " | " << system.country
                 << "\n";

            cout << "  Customers: ";

            for (auto customer : links.at(asn).customers) {
                cout << customer << " ";
            }

            cout << "\n  Providers: ";

            for (auto provider : links.at(asn).providers) {
                cout << provider << " ";
            }

            cout << "\n  Peers: ";

            for (auto peer : links.at(asn).peers) {
                cout << peer << " ";
            }

            cout << "\n";
        }
    }
};


// ============================================================
// BGP ROUTING TABLE
// ============================================================

class BGPRouter {
private:
    uint32_t localASN;
    vector<BGPRoute> routes;

    static bool betterPath(
        const BGPRoute& first,
        const BGPRoute& second
    ) {
        return tuple<int, size_t, int, uint32_t>(
            -first.localPreference,
            first.asPath.size(),
            first.med,
            first.nextHop
        ) <
        tuple<int, size_t, int, uint32_t>(
            -second.localPreference,
            second.asPath.size(),
            second.med,
            second.nextHop
        );
    }

public:
    explicit BGPRouter(uint32_t asn) : localASN(asn) {
        if (asn == 0) {
            throw ValidationException("Invalid local ASN");
        }
    }

    void advertise(const BGPRoute& incoming) {
        if (find(
            incoming.asPath.begin(),
            incoming.asPath.end(),
            localASN
        ) != incoming.asPath.end()) {
            throw RoutingException("AS path loop detected");
        }

        BGPRoute route = incoming;

        route.asPath.insert(
            route.asPath.begin(),
            localASN
        );

        routes.erase(
            remove_if(
                routes.begin(),
                routes.end(),
                [&](const BGPRoute& existing) {
                    return existing.prefix.toString() ==
                           route.prefix.toString() &&
                           existing.nextHop == route.nextHop;
                }
            ),
            routes.end()
        );

        routes.push_back(move(route));
    }

    void withdraw(const string& cidr, uint32_t nextHop) {
        Prefix prefix = Prefix::parse(cidr);

        auto oldSize = routes.size();

        routes.erase(
            remove_if(
                routes.begin(),
                routes.end(),
                [&](const BGPRoute& route) {
                    return route.prefix.network == prefix.network &&
                           route.prefix.length == prefix.length &&
                           route.nextHop == nextHop;
                }
            ),
            routes.end()
        );

        if (oldSize == routes.size()) {
            throw RoutingException("No matching route to withdraw");
        }
    }

    optional<BGPRoute> bestRoute(const string& destination) const {
        uint32_t address = parseIPv4(destination);

        vector<const BGPRoute*> candidates;

        int longestPrefix = -1;

        for (const auto& route : routes) {
            if (route.state != RouteState::Active) {
                continue;
            }

            if (route.prefix.contains(address)) {
                if (route.prefix.length > longestPrefix) {
                    longestPrefix = route.prefix.length;
                    candidates.clear();
                }

                if (route.prefix.length == longestPrefix) {
                    candidates.push_back(&route);
                }
            }
        }

        if (candidates.empty()) {
            return nullopt;
        }

        auto best = *min_element(
            candidates.begin(),
            candidates.end(),
            [](const BGPRoute* a, const BGPRoute* b) {
                return betterPath(*a, *b);
            }
        );

        return *best;
    }

    void display() const {
        cout << "\nBGP ROUTING TABLE FOR AS"
             << localASN << "\n";

        for (const auto& route : routes) {
            cout << route.prefix.toString()
                 << " | Next hop: " << route.nextHop
                 << " | Local preference: " << route.localPreference
                 << " | AS_PATH: ";

            for (auto asn : route.asPath) {
                cout << asn << " ";
            }

            cout << "\n";
        }
    }
};


// ============================================================
// DNS HIERARCHY AND CACHE
// ============================================================

class DNSResolver {
private:
    struct Record {
        string value;
        unsigned ttl;
    };

    struct CacheEntry {
        string value;
        uint64_t expiresAt;
    };

    map<string, Record> records;
    map<string, CacheEntry> cache;
    uint64_t currentTime = 0;

public:
    void addARecord(
        const string& domain,
        const string& ip,
        unsigned ttl
    ) {
        parseIPv4(ip);

        if (ttl == 0) {
            throw ValidationException("Use a positive DNS TTL");
        }

        if (records.count(domain)) {
            throw ValidationException("Duplicate DNS record");
        }

        records.emplace(domain, Record{ip, ttl});
    }

    string resolve(const string& domain) {
        auto cached = cache.find(domain);

        if (cached != cache.end() &&
            cached->second.expiresAt > currentTime) {
            return cached->second.value;
        }

        auto record = records.find(domain);

        if (record == records.end()) {
            throw NetworkException("DNS record not found");
        }

        cache[domain] = {
            record->second.value,
            currentTime + record->second.ttl
        };

        return record->second.value;
    }

    void advanceTime(uint64_t seconds) {
        if (seconds > UINT64_MAX - currentTime) {
            throw ValidationException("DNS clock overflow");
        }

        currentTime += seconds;
    }

    void clearCache() {
        cache.clear();
    }

    static vector<string> hierarchy(const string& domain) {
        vector<string> labels;
        stringstream stream(domain);
        string label;

        while (getline(stream, label, '.')) {
            if (label.empty()) {
                throw ValidationException("Invalid domain");
            }

            labels.push_back(label);
        }

        if (labels.size() < 2) {
            throw ValidationException("Domain must include TLD");
        }

        vector<string> result = {
            ".",
            labels.back()
        };

        string registered = labels[labels.size() - 2]
                         + "." + labels.back();

        result.push_back(registered);
        result.push_back(domain);

        return result;
    }
};


// ============================================================
// CDN EDGE SELECTION
// ============================================================

class CDNManager {
private:
    vector<CDNNode> nodes;

public:
    void addNode(const CDNNode& node) {
        auto duplicate = find_if(
            nodes.begin(),
            nodes.end(),
            [&](const CDNNode& existing) {
                return existing.name == node.name;
            }
        );

        if (duplicate != nodes.end()) {
            throw ValidationException("Duplicate CDN node");
        }

        nodes.push_back(node);
    }

    void setAvailability(const string& name, bool available) {
        auto found = find_if(
            nodes.begin(),
            nodes.end(),
            [&](const CDNNode& node) {
                return node.name == name;
            }
        );

        if (found == nodes.end()) {
            throw NetworkException("Unknown CDN node");
        }

        found->available = available;
    }

    const CDNNode& select(
        const string& region,
        double requiredBandwidth
    ) const {
        if (requiredBandwidth <= 0) {
            throw ValidationException("Invalid bandwidth requirement");
        }

        vector<const CDNNode*> candidates;

        for (const auto& node : nodes) {
            if (node.available &&
                node.capacityMbps >= requiredBandwidth) {
                candidates.push_back(&node);
            }
        }

        if (candidates.empty()) {
            throw NetworkException("No available CDN edge");
        }

        sort(
            candidates.begin(),
            candidates.end(),
            [&](const CDNNode* a, const CDNNode* b) {
                bool aLocal = a->region == region;
                bool bLocal = b->region == region;

                if (aLocal != bLocal) return aLocal > bLocal;

                if (a->latencyMs != b->latencyMs) {
                    return a->latencyMs < b->latencyMs;
                }

                return a->capacityMbps > b->capacityMbps;
            }
        );

        return *candidates.front();
    }

    static double estimateTransferSeconds(
        const CDNNode& node,
        double sizeMB
    ) {
        if (sizeMB <= 0 || !node.available) {
            throw NetworkException("Invalid delivery request");
        }

        return node.latencyMs / 1000.0 +
               (sizeMB * 8.0 / node.capacityMbps);
    }
};


// ============================================================
// INTERNET REQUEST PROCESSOR
// ============================================================

class InternetRequestProcessor {
private:
    BGPRouter& router;
    DNSResolver& dns;
    CDNManager& cdn;

public:
    InternetRequestProcessor(
        BGPRouter& bgp,
        DNSResolver& resolver,
        CDNManager& delivery
    ) :
        router(bgp),
        dns(resolver),
        cdn(delivery) {}

    void process(
        const string& domain,
        const string& region,
        double sizeMB,
        double bandwidth
    ) {
        cout << "\nINTERNET REQUEST\n";

        // DNS determines the destination address.
        string destination = dns.resolve(domain);

        cout << "DNS destination: " << destination << "\n";

        // BGP selects the best matching route.
        auto route = router.bestRoute(destination);

        if (!route) {
            throw RoutingException("No route to destination");
        }

        cout << "Selected prefix: "
             << route->prefix.toString() << "\n";

        cout << "AS_PATH: ";

        for (auto asn : route->asPath) {
            cout << asn << " ";
        }

        cout << "\n";

        // CDN directs content delivery to an edge node.
        const CDNNode& node = cdn.select(region, bandwidth);

        cout << "Selected CDN: " << node.name << "\n";
        cout << "Edge latency: " << node.latencyMs << " ms\n";

        cout << "Estimated delivery time: "
             << CDNManager::estimateTransferSeconds(node, sizeMB)
             << " seconds\n";
    }
};


// ============================================================
// TESTING
// ============================================================

void runTests() {
    assert(parseIPv4("192.0.2.1") == 0xC0000201u);

    Prefix prefix = Prefix::parse("203.0.113.0/24");

    assert(prefix.contains(parseIPv4("203.0.113.10")));
    assert(!prefix.contains(parseIPv4("203.0.114.10")));

    BGPRouter router(300);

    router.advertise(
        BGPRoute(
            "203.0.113.0/24",
            200,
            {200, 100, 400},
            150,
            20
        )
    );

    router.advertise(
        BGPRoute(
            "203.0.113.0/25",
            200,
            {200, 100, 500},
            100,
            10
        )
    );

    auto result = router.bestRoute("203.0.113.10");

    assert(result.has_value());
    assert(result->prefix.length == 25);

    DNSResolver dns;

    dns.addARecord("test.example.com", "192.0.2.10", 60);

    assert(dns.resolve("test.example.com") == "192.0.2.10");

    dns.advanceTime(61);

    assert(dns.resolve("test.example.com") == "192.0.2.10");

    try {
        dns.resolve("missing.example.com");
        throw runtime_error("DNS failure test did not fail");
    } catch (const NetworkException&) {
    }

    try {
        parseIPv4("999.1.1.1");
        throw runtime_error("Invalid IPv4 test did not fail");
    } catch (const ValidationException&) {
    }

    cout << "All C++17 tests passed.\n";
}


// ============================================================
// MAIN
// ============================================================

int main() {
    try {
        runTests();

        InternetTopology topology;

        topology.addSystem(
            AutonomousSystem(
                100, "Global Transit", ISPType::Tier1, "US"
            )
        );

        topology.addSystem(
            AutonomousSystem(
                200, "Regional ISP", ISPType::Tier2, "IN"
            )
        );

        topology.addSystem(
            AutonomousSystem(
                300, "Local ISP", ISPType::Tier3, "IN"
            )
        );

        topology.addSystem(
            AutonomousSystem(
                400, "Content Network", ISPType::Tier2, "US"
            )
        );

        topology.connect(100, 200, Relationship::Customer);
        topology.connect(200, 300, Relationship::Customer);
        topology.connect(100, 400, Relationship::Customer);

        topology.printTopology();

        BGPRouter bgp(300);

        bgp.advertise(
            BGPRoute(
                "203.0.113.0/24",
                200,
                {200, 100, 400},
                150,
                20
            )
        );

        bgp.display();

        DNSResolver dns;

        dns.addARecord(
            "www.example.com",
            "203.0.113.10",
            300
        );

        CDNManager cdn;

        cdn.addNode(
            CDNNode(
                "Mumbai-Edge",
                "India",
                "203.0.113.20",
                12,
                1000
            )
        );

        cdn.addNode(
            CDNNode(
                "Singapore-Edge",
                "Singapore",
                "203.0.113.30",
                35,
                1500
            )
        );

        cdn.addNode(
            CDNNode(
                "London-Edge",
                "UK",
                "203.0.113.40",
                120,
                2000
            )
        );

        InternetRequestProcessor processor(bgp, dns, cdn);

        processor.process(
            "www.example.com",
            "India",
            25,
            100
        );

        cout << "\nDNS hierarchy:\n";

        for (const auto& level :
             DNSResolver::hierarchy("www.example.com")) {
            cout << level << "\n";
        }

        // Demonstrate edge failure and CDN failover.
        cdn.setAvailability("Mumbai-Edge", false);

        const CDNNode& fallback = cdn.select("India", 100);

        cout << "\nCDN failover selected: "
             << fallback.name << "\n";

        // Demonstrate route withdrawal.
        bgp.withdraw("203.0.113.0/24", 200);

        auto withdrawn = bgp.bestRoute("203.0.113.10");

        if (!withdrawn) {
            cout << "Route successfully withdrawn.\n";
        }

    } catch (const exception& error) {
        cerr << "Network simulation error: "
             << error.what() << "\n";

        return 1;
    }

    return 0;
}

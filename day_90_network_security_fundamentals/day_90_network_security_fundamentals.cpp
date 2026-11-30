#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

using namespace std;

enum class Action {
    ALLOW,
    DENY
};

enum class Protocol {
    TCP,
    UDP,
    ICMP
};

enum class ThreatType {
    PORT_SCAN,
    BRUTE_FORCE,
    MALICIOUS_IP,
    UNAUTHORIZED_ACCESS
};

enum class VPNStatus {
    CONNECTED,
    DISCONNECTED,
    BLOCKED
};

string toString(Action action) {
    return action == Action::ALLOW ? "ALLOW" : "DENY";
}

string toString(VPNStatus status) {
    switch (status) {
        case VPNStatus::CONNECTED:
            return "CONNECTED";
        case VPNStatus::DISCONNECTED:
            return "DISCONNECTED";
        default:
            return "BLOCKED";
    }
}

uint32_t parseIPv4(const string& address) {
    stringstream stream(address);
    string segment;

    uint32_t result = 0;
    int count = 0;

    while (getline(stream, segment, '.')) {
        if (segment.empty() || segment.size() > 3) {
            throw invalid_argument("Invalid IPv4 address");
        }

        if (!all_of(segment.begin(), segment.end(), ::isdigit)) {
            throw invalid_argument("Invalid IPv4 segment");
        }

        int value = stoi(segment);

        if (value < 0 || value > 255) {
            throw invalid_argument("IPv4 segment out of range");
        }

        result = (result << 8) | static_cast<uint32_t>(value);
        count++;
    }

    if (count != 4) {
        throw invalid_argument("IPv4 requires four segments");
    }

    return result;
}

struct Network {
    uint32_t address;
    int prefix;

    static Network parse(const string& cidr) {
        size_t separator = cidr.find('/');

        if (separator == string::npos) {
            throw invalid_argument("CIDR prefix required");
        }

        string addressText = cidr.substr(0, separator);
        int prefix = stoi(cidr.substr(separator + 1));

        if (prefix < 0 || prefix > 32) {
            throw invalid_argument("Invalid CIDR prefix");
        }

        uint32_t address = parseIPv4(addressText);

        uint32_t mask = prefix == 0
            ? 0
            : (0xFFFFFFFFu << (32 - prefix));

        return {address & mask, prefix};
    }

    bool contains(const string& ip) const {
        uint32_t value = parseIPv4(ip);

        uint32_t mask = prefix == 0
            ? 0
            : (0xFFFFFFFFu << (32 - prefix));

        return (value & mask) == address;
    }
};

struct Packet {
    string source;
    string destination;
    Protocol protocol;
    optional<int> port;

    void validate() const {
        parseIPv4(source);
        parseIPv4(destination);

        if (port && (*port < 1 || *port > 65535)) {
            throw invalid_argument("Invalid destination port");
        }

        if (protocol == Protocol::ICMP && port.has_value()) {
            throw invalid_argument("ICMP has no TCP/UDP port");
        }
    }
};

struct FirewallRule {
    int id;
    Network source;
    Network destination;
    optional<Protocol> protocol;
    optional<int> port;
    Action action;
    bool enabled = true;

    bool matches(const Packet& packet) const {
        return enabled
            && source.contains(packet.source)
            && destination.contains(packet.destination)
            && (!protocol || *protocol == packet.protocol)
            && (!port || port == packet.port);
    }
};

class Firewall {
private:
    vector<FirewallRule> rules;
    map<string, int> statistics;

public:
    explicit Firewall(vector<FirewallRule> inputRules)
        : rules(move(inputRules)) {

        sort(
            rules.begin(),
            rules.end(),
            [](const auto& a, const auto& b) {
                return a.id < b.id;
            }
        );

        for (size_t i = 1; i < rules.size(); i++) {
            if (rules[i - 1].id == rules[i].id) {
                throw invalid_argument("Duplicate firewall rule");
            }
        }
    }

    Action evaluate(const Packet& packet) {
        packet.validate();

        for (const auto& rule : rules) {
            if (rule.matches(packet)) {
                statistics[toString(rule.action)]++;
                return rule.action;
            }
        }

        statistics["DEFAULT_DENY"]++;
        return Action::DENY;
    }

    void displayStatistics() const {
        for (const auto& [key, value] : statistics) {
            cout << key << ": " << value << '\n';
        }
    }
};

struct VPNConnection {
    string username;
    string clientIP;
    string gatewayIP;
    string encryption;
    bool authenticated;
    VPNStatus status;
};

class VPNManager {
private:
    set<string> approvedAlgorithms = {
        "AES-256-GCM",
        "CHACHA20-POLY1305"
    };

    map<string, VPNConnection> connections;

public:
    VPNStatus connect(VPNConnection connection) {
        parseIPv4(connection.clientIP);
        parseIPv4(connection.gatewayIP);

        if (
            !connection.authenticated ||
            approvedAlgorithms.count(connection.encryption) == 0
        ) {
            connection.status = VPNStatus::BLOCKED;
        } else {
            connection.status = VPNStatus::CONNECTED;
        }

        connections[connection.username] = connection;
        return connection.status;
    }

    void disconnect(const string& username) {
        auto it = connections.find(username);

        if (it != connections.end()) {
            it->second.status = VPNStatus::DISCONNECTED;
        }
    }

    void display() const {
        for (const auto& [username, connection] : connections) {
            cout << username << ": "
                 << toString(connection.status) << '\n';
        }
    }
};

struct ThreatEvent {
    ThreatType type;
    string sourceIP;
    string description;
};

class ThreatDetector {
private:
    size_t scanThreshold;
    size_t bruteForceThreshold;

    unordered_map<string, set<int>> scannedPorts;
    unordered_map<string, int> failedLogins;

    set<string> blockedIPs;
    vector<ThreatEvent> events;

public:
    ThreatDetector(
        size_t scanLimit = 10,
        size_t loginLimit = 5
    )
        : scanThreshold(scanLimit),
          bruteForceThreshold(loginLimit) {}

    void recordPortAttempt(
        const string& source,
        int destinationPort
    ) {
        parseIPv4(source);

        if (destinationPort < 1 || destinationPort > 65535) {
            throw invalid_argument("Invalid destination port");
        }

        if (blockedIPs.count(source)) {
            return;
        }

        auto& ports = scannedPorts[source];
        ports.insert(destinationPort);

        if (ports.size() >= scanThreshold) {
            blockedIPs.insert(source);

            events.push_back({
                ThreatType::PORT_SCAN,
                source,
                "Multiple destination ports scanned"
            });
        }
    }

    void recordFailedLogin(const string& source) {
        parseIPv4(source);

        if (blockedIPs.count(source)) {
            return;
        }

        int attempts = ++failedLogins[source];

        if (attempts >= static_cast<int>(bruteForceThreshold)) {
            blockedIPs.insert(source);

            events.push_back({
                ThreatType::BRUTE_FORCE,
                source,
                "Repeated authentication failures"
            });
        }
    }

    bool isBlocked(const string& source) const {
        return blockedIPs.count(source) > 0;
    }

    void display() const {
        cout << "\nBlocked IP addresses:\n";

        for (const auto& ip : blockedIPs) {
            cout << ip << '\n';
        }

        cout << "Detected threats: " << events.size() << '\n';
    }
};

struct ApprovalPolicy {
    int requiredApprovals = 2;
    bool requireVPN = true;
    bool requireMFA = true;
    bool requireEncryption = true;
};

struct SecurityContext {
    bool authenticated = false;
    bool mfaVerified = false;
    bool vpnConnected = false;
    bool encryptionVerified = false;
};

class NetworkGovernance {
private:
    ApprovalPolicy policy;

public:
    explicit NetworkGovernance(ApprovalPolicy input)
        : policy(input) {}

    vector<string> evaluate(
        const SecurityContext& context
    ) const {
        vector<string> violations;

        if (!context.authenticated) {
            violations.push_back("Authentication required");
        }

        if (policy.requireMFA && !context.mfaVerified) {
            violations.push_back("MFA verification required");
        }

        if (policy.requireVPN && !context.vpnConnected) {
            violations.push_back("VPN connection required");
        }

        if (
            policy.requireEncryption &&
            !context.encryptionVerified
        ) {
            violations.push_back("Approved encryption required");
        }

        return violations;
    }

    bool eligible(const SecurityContext& context) const {
        return evaluate(context).empty();
    }
};

vector<FirewallRule> createRules() {
    return {
        {
            1,
            Network::parse("10.0.0.0/8"),
            Network::parse("10.0.0.0/8"),
            Protocol::TCP,
            443,
            Action::ALLOW
        },
        {
            2,
            Network::parse("10.0.0.0/8"),
            Network::parse("10.0.0.0/8"),
            Protocol::TCP,
            5432,
            Action::ALLOW
        },
        {
            3,
            Network::parse("0.0.0.0/0"),
            Network::parse("10.0.0.0/8"),
            nullopt,
            nullopt,
            Action::DENY
        }
    };
}

int main() {
    try {
        cout << "NETWORK SECURITY GOVERNANCE ENGINE\n";
        cout << "===================================\n";

        // Firewall configuration
        Firewall firewall(createRules());

        vector<Packet> packets = {
            {
                "10.10.1.20",
                "10.10.2.10",
                Protocol::TCP,
                443
            },
            {
                "203.0.113.20",
                "10.10.2.10",
                Protocol::TCP,
                22
            },
            {
                "10.10.1.20",
                "10.10.2.10",
                Protocol::TCP,
                5432
            }
        };

        cout << "\nFirewall decisions:\n";

        for (const auto& packet : packets) {
            cout << packet.source << " -> "
                 << packet.destination << ": "
                 << toString(firewall.evaluate(packet))
                 << '\n';
        }

        // VPN management
        VPNManager vpn;

        VPNConnection connection {
            "network_admin",
            "10.10.1.20",
            "10.10.1.1",
            "AES-256-GCM",
            true,
            VPNStatus::DISCONNECTED
        };

        cout << "\nVPN status: "
             << toString(vpn.connect(connection))
             << '\n';

        VPNConnection rejected {
            "external_user",
            "203.0.113.40",
            "10.10.1.1",
            "DES",
            true,
            VPNStatus::DISCONNECTED
        };

        cout << "Rejected VPN: "
             << toString(vpn.connect(rejected))
             << '\n';

        // Threat detection
        ThreatDetector detector(10, 5);

        for (int port = 20; port < 35; port++) {
            detector.recordPortAttempt(
                "198.51.100.50",
                port
            );
        }

        for (int i = 0; i < 6; i++) {
            detector.recordFailedLogin("203.0.113.90");
        }

        detector.display();

        // Repository-wide security governance
        NetworkGovernance governance({
            2,
            true,
            true,
            true
        });

        SecurityContext context {
            true,
            true,
            true,
            true
        };

        cout << "\nNetwork access eligibility: "
             << (governance.eligible(context) ? "APPROVED" : "REJECTED")
             << '\n';

        context.vpnConnected = false;

        auto violations = governance.evaluate(context);

        cout << "\nPolicy violations:\n";

        for (const auto& violation : violations) {
            cout << "- " << violation << '\n';
        }

        // Invalid packet handling
        try {
            Packet invalid {
                "999.1.1.1",
                "10.0.0.1",
                Protocol::TCP,
                443
            };

            firewall.evaluate(invalid);
        } catch (const exception& error) {
            cout << "\nValidation rejected invalid packet: "
                 << error.what() << '\n';
        }

        cout << "\nFirewall statistics:\n";
        firewall.displayStatistics();

        cout << "\nVPN connections:\n";
        vpn.display();

        cout << "\nAll security checks completed.\n";

    } catch (const exception& error) {
        cerr << "Fatal security error: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}

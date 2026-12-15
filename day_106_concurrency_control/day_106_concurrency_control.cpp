#include <algorithm>
#include <cstdint>
#include <iostream>
#include <map>
#include <queue>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

enum class IsolationLevel {
    READ_UNCOMMITTED,
    READ_COMMITTED,
    REPEATABLE_READ,
    SERIALIZABLE
};

struct Operation {
    string transaction;
    char action;
    string item;
    int64_t value = 0;
};

struct Version {
    int64_t value;
    int64_t timestamp;
};

class ConcurrencyAnalyzer {
private:
    IsolationLevel isolation;

    vector<Operation> history;

    set<string> transactions;
    set<string> committed;
    set<string> aborted;

    map<string, vector<Version>> versions;

    vector<string> warnings;

    using Graph = map<string, set<string>>;

public:
    explicit ConcurrencyAnalyzer(
        IsolationLevel level = IsolationLevel::SERIALIZABLE
    ) : isolation(level) {}

    void addOperation(
        const string& transaction,
        char action,
        const string& item = "",
        int64_t value = 0
    ) {
        if (transaction.empty() || transaction.size() > 100) {
            throw invalid_argument("Invalid transaction identifier");
        }

        if (action != 'R' && action != 'W' &&
            action != 'C' && action != 'A') {
            throw invalid_argument("Invalid operation");
        }

        if ((action == 'R' || action == 'W') &&
            (item.empty() || item.size() > 100)) {
            throw invalid_argument("Invalid data item");
        }

        if (committed.count(transaction) || aborted.count(transaction)) {
            throw invalid_argument("Transaction already terminated");
        }

        history.push_back({transaction, action, item, value});
        transactions.insert(transaction);
    }

    Graph buildPrecedenceGraph() const {
        Graph graph;

        for (const auto& transaction : transactions) {
            graph[transaction];
        }

        map<string, vector<Operation>> previous;

        for (const auto& current : history) {
            if (current.action != 'R' && current.action != 'W') {
                continue;
            }

            for (const auto& old : previous[current.item]) {
                if (old.transaction == current.transaction) continue;

                if (old.action == 'W' || current.action == 'W') {
                    graph[old.transaction].insert(current.transaction);
                }
            }

            previous[current.item].push_back(current);
        }

        return graph;
    }

    pair<bool, vector<string>> checkSerializability(
        const Graph& graph
    ) const {
        map<string, int> indegree;

        for (const auto& [node, edges] : graph) {
            indegree[node] = 0;
        }

        for (const auto& [node, edges] : graph) {
            for (const auto& target : edges) {
                indegree[target]++;
            }
        }

        queue<string> ready;

        for (const auto& [node, degree] : indegree) {
            if (degree == 0) ready.push(node);
        }

        vector<string> order;

        while (!ready.empty()) {
            string current = ready.front();
            ready.pop();

            order.push_back(current);

            for (const auto& neighbor : graph.at(current)) {
                if (--indegree[neighbor] == 0) {
                    ready.push(neighbor);
                }
            }
        }

        return {
            order.size() == graph.size(),
            order
        };
    }

    vector<string> detectDirtyReads() const {
        map<string, string> writers;
        vector<string> violations;

        set<string> completed = committed;
        set<string> rolledBack = aborted;

        for (size_t i = 0; i < history.size(); ++i) {
            const auto& operation = history[i];

            if (operation.action == 'W') {
                writers[operation.item] = operation.transaction;
            }

            if (operation.action == 'R') {
                auto it = writers.find(operation.item);

                if (it != writers.end() &&
                    it->second != operation.transaction &&
                    !completed.count(it->second)) {
                    violations.push_back(
                        "Dirty read: " + operation.transaction +
                        " read " + operation.item +
                        " written by " + it->second
                    );
                }
            }

            if (operation.action == 'C') {
                completed.insert(operation.transaction);
            }

            if (operation.action == 'A') {
                rolledBack.insert(operation.transaction);
            }
        }

        return violations;
    }

    vector<string> detectNonrepeatableReads() const {
        map<string, set<string>> reads;
        vector<string> violations;

        for (const auto& operation : history) {
            if (operation.action == 'R') {
                reads[operation.transaction].insert(operation.item);
            }

            if (operation.action == 'W') {
                for (const auto& [transaction, items] : reads) {
                    if (transaction != operation.transaction &&
                        items.count(operation.item)) {
                        violations.push_back(
                            "Potential non-repeatable read: " +
                            transaction + ", " + operation.item
                        );
                    }
                }
            }
        }

        return violations;
    }

    pair<bool, vector<string>> checkTwoPhaseLocking() const {
        map<string, map<string, char>> held;
        set<string> released;
        vector<string> violations;

        for (const auto& operation : history) {
            if (operation.action != 'R' && operation.action != 'W') {
                continue;
            }

            const string& transaction = operation.transaction;
            char requested = operation.action == 'W' ? 'X' : 'S';

            auto existing = held[transaction].find(operation.item);

            if (existing != held[transaction].end()) {
                if (existing->second == 'X' ||
                    existing->second == requested) {
                    continue;
                }
            }

            if (released.count(transaction)) {
                violations.push_back(transaction);
            }

            held[transaction][operation.item] = requested;
        }

        return {violations.empty(), violations};
    }

    vector<string> checkLockCompatibility() const {
        map<string, map<string, char>> locks;
        vector<string> violations;

        for (size_t i = 0; i < history.size(); ++i) {
            const auto& operation = history[i];

            if (operation.action != 'R' && operation.action != 'W') {
                continue;
            }

            char requested = operation.action == 'W' ? 'X' : 'S';

            for (const auto& [owner, mode] : locks[operation.item]) {
                if (owner == operation.transaction) continue;

                if (requested == 'X' || mode == 'X') {
                    violations.push_back(
                        "Conflict at position " + to_string(i)
                    );
                }
            }

            locks[operation.item][operation.transaction] = requested;
        }

        return violations;
    }

    void addVersion(
        const string& item,
        int64_t value,
        int64_t timestamp
    ) {
        if (item.empty() || timestamp < 0) {
            throw invalid_argument("Invalid MVCC version");
        }

        auto& chain = versions[item];

        if (!chain.empty() &&
            timestamp <= chain.back().timestamp) {
            throw invalid_argument("Timestamps must increase");
        }

        chain.push_back({value, timestamp});
    }

    bool readSnapshot(
        const string& item,
        int64_t timestamp,
        int64_t& result
    ) const {
        if (timestamp < 0) {
            throw invalid_argument("Invalid snapshot timestamp");
        }

        auto it = versions.find(item);

        if (it == versions.end()) return false;

        const auto& chain = it->second;

        auto position = upper_bound(
            chain.begin(),
            chain.end(),
            timestamp,
            [](int64_t time, const Version& version) {
                return time < version.timestamp;
            }
        );

        if (position == chain.begin()) return false;

        result = prev(position)->value;
        return true;
    }

    void analyze() {
        Graph graph = buildPrecedenceGraph();

        auto serial = checkSerializability(graph);
        auto dirty = detectDirtyReads();
        auto repeated = detectNonrepeatableReads();
        auto twoPL = checkTwoPhaseLocking();
        auto locks = checkLockCompatibility();

        cout << "\nCONCURRENCY CONTROL ANALYSIS\n";
        cout << "============================\n";

        cout << "Transactions: ";

        for (const auto& transaction : transactions) {
            cout << transaction << " ";
        }

        cout << "\nConflict serializable: "
             << (serial.first ? "YES" : "NO") << "\n";

        if (serial.first) {
            cout << "Serial order: ";

            for (const auto& transaction : serial.second) {
                cout << transaction << " ";
            }

            cout << "\n";
        }

        cout << "2PL compliant: "
             << (twoPL.first ? "YES" : "NO") << "\n";

        cout << "Lock compatible: "
             << (locks.empty() ? "YES" : "NO") << "\n";

        cout << "Dirty reads: " << dirty.size() << "\n";

        for (const auto& message : dirty) {
            cout << "  " << message << "\n";
        }

        cout << "Non-repeatable reads: "
             << repeated.size() << "\n";

        for (const auto& message : repeated) {
            cout << "  " << message << "\n";
        }

        cout << "\nPrecedence graph:\n";

        for (const auto& [node, edges] : graph) {
            cout << node << " -> ";

            for (const auto& target : edges) {
                cout << target << " ";
            }

            cout << "\n";
        }

        cout << "\nIsolation level: ";

        switch (isolation) {
            case IsolationLevel::READ_UNCOMMITTED:
                cout << "READ_UNCOMMITTED";
                break;

            case IsolationLevel::READ_COMMITTED:
                cout << "READ_COMMITTED";
                break;

            case IsolationLevel::REPEATABLE_READ:
                cout << "REPEATABLE_READ";
                break;

            case IsolationLevel::SERIALIZABLE:
                cout << "SERIALIZABLE";
                break;
        }

        cout << "\n";
    }
};

int main() {
    try {
        ConcurrencyAnalyzer analyzer(
            IsolationLevel::SERIALIZABLE
        );

        analyzer.addOperation("T1", 'W', "ACCOUNT_A", 500);
        analyzer.addOperation("T2", 'R', "ACCOUNT_A");
        analyzer.addOperation("T1", 'C');
        analyzer.addOperation("T2", 'W', "ACCOUNT_B", 300);
        analyzer.addOperation("T2", 'C');

        analyzer.addVersion("ACCOUNT_A", 1000, 1);
        analyzer.addVersion("ACCOUNT_A", 500, 2);

        int64_t snapshotValue = 0;

        if (analyzer.readSnapshot(
            "ACCOUNT_A", 1, snapshotValue
        )) {
            cout << "MVCC snapshot value: "
                 << snapshotValue << "\n";
        }

        analyzer.analyze();

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << "\n";
        return 1;
    }

    return 0;
}

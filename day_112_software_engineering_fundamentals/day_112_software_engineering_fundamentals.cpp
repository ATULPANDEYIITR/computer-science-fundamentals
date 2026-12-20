#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 112: a state-gated software delivery lifecycle. */
enum class State { Proposed, Approved, Designed, Implemented, Tested, Released };
string stateName(State state) {
    switch (state) {
        case State::Proposed: return "PROPOSED";
        case State::Approved: return "APPROVED";
        case State::Designed: return "DESIGNED";
        case State::Implemented: return "IMPLEMENTED";
        case State::Tested: return "TESTED";
        case State::Released: return "RELEASED";
    }
    throw logic_error("Unknown state");
}
struct Requirement {
    string id, description, testId;
    int priority;
};
class DeliveryItem {
    string name;
    vector<Requirement> requirements;
    State state = State::Proposed;
    map<string, bool> testResults;
public:
    vector<string> history{stateName(state)};
    DeliveryItem(string itemName, vector<Requirement> items)
        : name(move(itemName)), requirements(move(items)) {
        if (name.empty() || requirements.empty())
            throw invalid_argument("Name and requirements are required");
        set<string> ids;
        for (const auto& req : requirements) {
            if (req.id.empty() || req.description.empty() || req.testId.empty() ||
                req.priority < 1 || req.priority > 5 || !ids.insert(req.id).second)
                throw invalid_argument("Invalid or duplicate requirement");
        }
    }
    void recordTest(const string& testId, bool passed) {
        bool linked = false;
        for (const auto& req : requirements) linked |= req.testId == testId;
        if (!linked) throw invalid_argument("Test is not linked to a requirement");
        testResults[testId] = passed;
    }
    void advance() {
        State target;
        switch (state) {
            case State::Proposed: target = State::Approved; break;
            case State::Approved: target = State::Designed; break;
            case State::Designed: target = State::Implemented; break;
            case State::Implemented: target = State::Tested; break;
            case State::Tested: target = State::Released; break;
            default: throw logic_error("Item is already released");
        }
        if (target == State::Tested || target == State::Released) {
            for (const auto& req : requirements) {
                auto result = testResults.find(req.testId);
                if (result == testResults.end() || !result->second)
                    throw logic_error("All linked tests must pass before progression");
            }
        }
        state = target;
        history.push_back(stateName(state));
    }
    size_t gaps() const {
        size_t count = 0;
        for (const auto& req : requirements) if (req.testId.empty()) ++count;
        return count;
    }
};
int main() {
    try {
        DeliveryItem item("Reporting service", {
            {"REQ-01", "Secure sign-in", "TEST-AUTH-01", 5},
            {"REQ-02", "Export a report", "TEST-REPORT-02", 3}
        });
        item.advance(); item.advance(); item.advance();
        item.recordTest("TEST-AUTH-01", true);
        item.recordTest("TEST-REPORT-02", true);
        item.advance(); item.advance();
        cout << "Lifecycle: ";
        for (size_t i = 0; i < item.history.size(); ++i)
            cout << (i ? " -> " : "") << item.history[i];
        cout << "\\nTraceability gaps: " << item.gaps() << '\\n';
        try { item.advance(); }
        catch (const exception& error) { cout << "Expected gate: " << error.what() << '\\n'; }
    } catch (const exception& error) {
        cerr << "SDLC lab error: " << error.what() << '\\n';
        return 1;
    }
}

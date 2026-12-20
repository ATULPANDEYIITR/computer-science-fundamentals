#include <iostream>
#include <map>
#include <set>
#include <string>
#include <tuple>
#include <vector>
using namespace std;

/* Day 111: deterministic RBAC authorization with session and MFA checks. */
struct User { string id, role; bool active; };
struct Session { string id, userId; long long expiresAt; bool active, mfaVerified; };
using Permission = tuple<string, string>;

class PolicyEngine {
    map<string, User> users;
    map<string, Session> sessions;
    map<string, set<Permission>> permissions;
public:
    vector<string> audit;
    void addUser(const User& user) { users[user.id] = user; }
    void addSession(const Session& session) { sessions[session.id] = session; }
    void grant(const string& role, const string& resource, const string& action) {
        permissions[role].insert({resource, action});
    }
    bool authorize(const string& sessionId, const string& resource,
                   const string& action, long long now, bool sensitive) {
        string reason = "ALLOW";
        auto s = sessions.find(sessionId);
        if (s == sessions.end() || !s->second.active) {
            reason = "DENY: invalid or revoked session";
        } else {
            auto u = users.find(s->second.userId);
            if (u == users.end() || !u->second.active)
                reason = "DENY: inactive or unknown user";
            else if (s->second.expiresAt <= now)
                reason = "DENY: session expired";
            else if (sensitive && !s->second.mfaVerified)
                reason = "DENY: step-up MFA required";
            else if (!permissions[u->second.role].count({resource, action}))
                reason = "DENY: permission not granted";
        }
        bool allowed = reason == "ALLOW";
        audit.push_back(sessionId + " " + resource + " " + action + " " + reason);
        return allowed;
    }
};

int main() {
    PolicyEngine engine;
    engine.addUser({"u-admin", "admin", true});
    engine.addUser({"u-analyst", "analyst", true});
    engine.addUser({"u-viewer", "viewer", true});
    engine.addSession({"s-admin", "u-admin", 2000, true, true});
    engine.addSession({"s-analyst", "u-analyst", 2000, true, false});
    engine.addSession({"s-viewer", "u-viewer", 2000, true, true});
    engine.addSession({"s-expired", "u-viewer", 900, true, true});
    engine.grant("admin", "reports", "read");
    engine.grant("admin", "reports", "update");
    engine.grant("admin", "users", "manage");
    engine.grant("analyst", "reports", "read");
    engine.grant("analyst", "reports", "update");
    engine.grant("viewer", "reports", "read");

    struct Check { string session, resource, action; bool sensitive; };
    vector<Check> checks{
        {"s-viewer","reports","update",false},
        {"s-analyst","reports","read",false},
        {"s-analyst","reports","update",true},
        {"s-admin","users","manage",true},
        {"s-expired","reports","read",false},
        {"missing-session","reports","read",false}
    };
    for (const auto& check : checks) {
        bool allowed = engine.authorize(check.session, check.resource,
                                        check.action, 1000, check.sensitive);
        cout << (allowed ? "ALLOW " : "DENY  ") << check.session << " "
             << check.resource << " " << check.action << '\\n';
    }
    cout << "Audit decisions: " << engine.audit.size() << '\\n';
}

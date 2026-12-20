import java.util.*;

/* Day 111: server-side RBAC decisions with session expiry and MFA gates. */
class Day111AuthenticationAndAuthorization {
    record User(String id, String role, boolean active) {}
    record Session(String id, String userId, long expiresAt,
                   boolean active, boolean mfaVerified) {}
    record Permission(String resource, String action) {}

    static final class PolicyEngine {
        final Map<String, User> users = new HashMap<>();
        final Map<String, Session> sessions = new HashMap<>();
        final Map<String, Set<Permission>> permissions = new HashMap<>();
        final List<String> audit = new ArrayList<>();

        void authorizeGrant(String role, String resource, String action) {
            permissions.computeIfAbsent(role, ignored -> new HashSet<>())
                    .add(new Permission(resource, action));
        }

        boolean authorize(String sessionId, String resource, String action,
                          long now, boolean sensitive) {
            Session session = sessions.get(sessionId);
            User user = session == null ? null : users.get(session.userId());
            String reason = "ALLOW";
            if (session == null || !session.active()) reason = "DENY: invalid or revoked session";
            else if (user == null || !user.active()) reason = "DENY: inactive or unknown user";
            else if (session.expiresAt() <= now) reason = "DENY: session expired";
            else if (sensitive && !session.mfaVerified()) reason = "DENY: step-up MFA required";
            else if (!permissions.getOrDefault(user.role(), Set.of())
                    .contains(new Permission(resource, action))) {
                reason = "DENY: permission not granted";
            }
            boolean allowed = reason.equals("ALLOW");
            audit.add(sessionId + " " + resource + " " + action + " " + reason);
            return allowed;
        }
    }

    public static void main(String[] args) {
        PolicyEngine engine = new PolicyEngine();
        engine.users.put("u-admin", new User("u-admin", "admin", true));
        engine.users.put("u-analyst", new User("u-analyst", "analyst", true));
        engine.users.put("u-viewer", new User("u-viewer", "viewer", true));
        engine.sessions.put("s-admin", new Session("s-admin", "u-admin", 2000, true, true));
        engine.sessions.put("s-analyst", new Session("s-analyst", "u-analyst", 2000, true, false));
        engine.sessions.put("s-viewer", new Session("s-viewer", "u-viewer", 2000, true, true));
        engine.sessions.put("s-expired", new Session("s-expired", "u-viewer", 900, true, true));

        engine.authorizeGrant("admin", "reports", "read");
        engine.authorizeGrant("admin", "reports", "update");
        engine.authorizeGrant("admin", "users", "manage");
        engine.authorizeGrant("analyst", "reports", "read");
        engine.authorizeGrant("analyst", "reports", "update");
        engine.authorizeGrant("viewer", "reports", "read");

        Object[][] checks = {
            {"s-viewer", "reports", "update", false},
            {"s-analyst", "reports", "read", false},
            {"s-analyst", "reports", "update", true},
            {"s-admin", "users", "manage", true},
            {"s-expired", "reports", "read", false},
            {"missing-session", "reports", "read", false}
        };
        for (Object[] check : checks) {
            String session = (String) check[0];
            String resource = (String) check[1];
            String action = (String) check[2];
            boolean sensitive = (Boolean) check[3];
            boolean allowed = engine.authorize(session, resource, action, 1000, sensitive);
            System.out.println((allowed ? "ALLOW " : "DENY  ") +
                    session + " " + resource + " " + action);
        }
        System.out.println("Audit decisions: " + engine.audit.size());
    }
}

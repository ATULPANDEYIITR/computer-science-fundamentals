"use strict";

/* Day 111: server-side role-based access control and session policy checks. */
class PolicyEngine {
    constructor(users, sessions, permissions) {
        this.users = new Map(users.map(user => [user.id, Object.freeze({...user})]));
        this.sessions = new Map(sessions.map(session =>
            [session.id, Object.freeze({...session})]));
        this.permissions = permissions;
        this.audit = [];
    }

    authorize(sessionId, resource, action, now, sensitive = false) {
        const session = this.sessions.get(sessionId);
        const user = session ? this.users.get(session.userId) : undefined;
        let reason = "ALLOW";
        if (!session || !session.active) reason = "DENY: invalid or revoked session";
        else if (!user || !user.active) reason = "DENY: inactive or unknown user";
        else if (session.expiresAt <= now) reason = "DENY: session expired";
        else if (sensitive && !session.mfaVerified) reason = "DENY: step-up MFA required";
        else {
            const allowed = this.permissions[user.role] || [];
            if (!allowed.some(item => item.resource === resource && item.action === action)) {
                reason = "DENY: permission not granted";
            }
        }
        const allowed = reason === "ALLOW";
        this.audit.push(Object.freeze({sessionId, resource, action, allowed, reason}));
        return allowed;
    }
}

const users = [
    {id: "u-admin", role: "admin", active: true},
    {id: "u-analyst", role: "analyst", active: true},
    {id: "u-viewer", role: "viewer", active: true}
];
const sessions = [
    {id: "s-admin", userId: "u-admin", expiresAt: 2000, active: true, mfaVerified: true},
    {id: "s-analyst", userId: "u-analyst", expiresAt: 2000, active: true, mfaVerified: false},
    {id: "s-viewer", userId: "u-viewer", expiresAt: 2000, active: true, mfaVerified: true},
    {id: "s-expired", userId: "u-viewer", expiresAt: 900, active: true, mfaVerified: true}
];
const permissions = {
    admin: [{resource: "reports", action: "read"},
        {resource: "reports", action: "update"}, {resource: "users", action: "manage"}],
    analyst: [{resource: "reports", action: "read"},
        {resource: "reports", action: "update"}],
    viewer: [{resource: "reports", action: "read"}]
};
const engine = new PolicyEngine(users, sessions, permissions);
const checks = [
    ["s-viewer", "reports", "update", false],
    ["s-analyst", "reports", "read", false],
    ["s-analyst", "reports", "update", true],
    ["s-admin", "users", "manage", true],
    ["s-expired", "reports", "read", false],
    ["missing-session", "reports", "read", false]
];
for (const [session, resource, action, sensitive] of checks) {
    const allowed = engine.authorize(session, resource, action, 1000, sensitive);
    console.log((allowed ? "ALLOW " : "DENY  ") + session + " " + resource + " " + action);
}
console.log("Audit decisions:", engine.audit.length);

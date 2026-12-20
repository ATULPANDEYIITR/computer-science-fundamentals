#!/usr/bin/env python3
"""Day 111: a small RBAC engine with session expiry, MFA gates and audit reasons."""
from dataclasses import dataclass
from typing import FrozenSet, Dict


@dataclass(frozen=True)
class User:
    user_id: str
    role: str
    active: bool


@dataclass(frozen=True)
class Session:
    session_id: str
    user_id: str
    expires_at: int
    active: bool
    mfa_verified: bool


class PolicyEngine:
    def __init__(self, users: Dict[str, User], sessions: Dict[str, Session],
                 permissions: Dict[str, FrozenSet[tuple]]):
        self.users = users
        self.sessions = sessions
        self.permissions = permissions
        self.audit = []

    def authorize(self, session_id: str, resource: str, action: str,
                  now: int, sensitive: bool = False) -> bool:
        session = self.sessions.get(session_id)
        reason = "ALLOW"
        user = self.users.get(session.user_id) if session else None
        if session is None or not session.active:
            reason = "DENY: invalid or revoked session"
        elif user is None or not user.active:
            reason = "DENY: inactive or unknown user"
        elif session.expires_at <= now:
            reason = "DENY: session expired"
        elif sensitive and not session.mfa_verified:
            reason = "DENY: step-up MFA required"
        elif (resource, action) not in self.permissions.get(user.role, frozenset()):
            reason = "DENY: permission not granted"
        allowed = reason == "ALLOW"
        self.audit.append((session_id, resource, action, allowed, reason))
        return allowed


def main() -> None:
    users = {
        "u-admin": User("u-admin", "admin", True),
        "u-analyst": User("u-analyst", "analyst", True),
        "u-viewer": User("u-viewer", "viewer", True),
    }
    sessions = {
        "s-admin": Session("s-admin", "u-admin", 2000, True, True),
        "s-analyst": Session("s-analyst", "u-analyst", 2000, True, False),
        "s-expired": Session("s-expired", "u-viewer", 900, True, True),
    }
    permissions = {
        "admin": frozenset({("reports", "read"), ("reports", "update"),
                            ("users", "manage")}),
        "analyst": frozenset({("reports", "read"), ("reports", "update")}),
        "viewer": frozenset({("reports", "read")}),
    }
    engine = PolicyEngine(users, sessions, permissions)
    checks = [
        ("s-viewer", "reports", "update", False),
        ("s-analyst", "reports", "read", False),
        ("s-analyst", "reports", "update", True),
        ("s-admin", "users", "manage", True),
        ("s-expired", "reports", "read", False),
        ("missing-session", "reports", "read", False),
    ]
    # Add a valid viewer session so the role-only denial is easy to compare.
    engine.sessions["s-viewer"] = Session("s-viewer", "u-viewer", 2000, True, True)
    for session, resource, action, sensitive in checks:
        allowed = engine.authorize(session, resource, action, now=1000,
                                   sensitive=sensitive)
        print(("ALLOW" if allowed else "DENY "), session, resource, action)
    print("Audit decisions:", len(engine.audit))


if __name__ == "__main__":
    main()

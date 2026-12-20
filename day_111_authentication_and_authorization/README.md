# Authentication and Authorization: Passwords, MFA, Sessions, Tokens and RBAC

## 1. Learning objectives
Authentication establishes which identity is making a request. Authorization decides whether that identity may perform a particular action on a resource. This lab implements a small role-based access-control (RBAC) policy engine with session state, expiry, MFA requirements, and an audit decision.

## 2. Authentication versus authorization
Authentication answers “who are you?” Authorization answers “what may you do?” A successful login must not automatically grant access to every resource. Authorization should be checked on every protected operation and enforced by the server, not trusted to a browser interface.

## 3. Password and MFA fundamentals
Never store plaintext passwords. Use a dedicated password-hashing function such as Argon2id, scrypt, or appropriately configured PBKDF2 with unique salts and parameters selected for the environment. A fast digest such as SHA-256 is not an appropriate password-storage design. Multi-factor authentication combines independent factor categories, such as something known, something possessed, and a biometric inherence factor. Recovery codes, device enrollment and reset flows also need protection.

## 4. Sessions and tokens
A server-side session should have an unpredictable identifier, a defined lifetime, rotation after authentication or privilege changes, revocation, and secure cookie settings when cookies are used (Secure, HttpOnly and an appropriate SameSite policy). Bearer tokens should have limited scope and lifetime, be validated for issuer, audience, expiry and signature, and be protected from logs and client-side disclosure. Token format does not replace authorization checks.

## 5. RBAC model
The example defines users, roles, permissions, role-permission mappings, and active sessions. A request is allowed only if:
1. the user exists and is active;
2. the session belongs to that user and has not expired;
3. the role grants the requested resource/action pair; and
4. an MFA flag is present for a sensitive write operation.

The MFA flag is synthetic test data, not a method of verifying a real second factor. The model demonstrates policy decisions only.

## 6. Implementations
Each program creates three sample identities (administrator, analyst and read-only viewer), several permissions, and sessions with different security properties. It prints allow/deny outcomes and an audit reason.
- Python: typed dataclasses and a policy engine. Run: python day_111_authentication_and_authorization.py
- JavaScript: immutable policy records and explicit session checks. Run: node day_111_authentication_and_authorization.js
- C++17: enums, structures and a deterministic authorization function. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_111_authentication_and_authorization.cpp -o auth_lab; run ./auth_lab.
- Java 17: records, immutable permission sets and a policy evaluator. Compile: javac day_111_authentication_and_authorization.java; run java Day111AuthenticationAndAuthorization.
- PostgreSQL: isolated cs_day111 tables for users, roles, permissions, sessions and access audit. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_111_authentication_and_authorization.sql.

## 7. Database exploration
Query the authorization decisions and audit trail:
    SELECT * FROM cs_day111.access_audit ORDER BY event_id;
    SELECT * FROM cs_day111.user_role_permissions ORDER BY user_id, resource, action;
The SQL dataset stores only fictional identities and synthetic session markers. It contains no passwords or usable bearer tokens.

## 8. Security principles
Apply least privilege, deny by default, separate duties, check authorization server-side, validate token claims, protect session cookies, rotate secrets, revoke compromised sessions, log security-relevant decisions, and avoid logging credentials. Protect administrative actions with stronger authentication and monitoring. Do not expose internal policy errors to unauthenticated clients.

## 9. Complexity
With hash-based maps and sets, user lookup, session lookup, and permission membership are average O(1). A real policy engine may also evaluate resource ownership, tenant boundaries, contextual attributes, and policy inheritance. Audit storage grows with the number of decisions and needs retention and access controls.

## 10. Testing exercises
- Confirm a viewer can read but cannot update.
- Confirm an analyst cannot perform a privileged administrative action.
- Expire a session and verify access is denied.
- Disable MFA and test a sensitive update.
- Disable the account and verify all sessions are rejected.
- Discuss why hiding a button in the frontend is not authorization.

## 11. Learning outcomes
You can distinguish authentication from authorization, explain password hashing and MFA, model secure sessions, implement RBAC checks, and create an auditable deny-by-default policy decision.
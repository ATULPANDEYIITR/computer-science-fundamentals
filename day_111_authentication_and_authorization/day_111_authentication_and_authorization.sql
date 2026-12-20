/*
Day 111 - Authentication and Authorization.
Fictional users and synthetic session markers only. No password or real token
is stored. Authentication should be delegated to a secure identity system.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day111;
CREATE TABLE IF NOT EXISTS cs_day111.app_users (
    user_id TEXT PRIMARY KEY,
    display_name TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE IF NOT EXISTS cs_day111.roles (
    role_id TEXT PRIMARY KEY,
    role_name TEXT NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS cs_day111.permissions (
    permission_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource TEXT NOT NULL,
    action TEXT NOT NULL,
    UNIQUE(resource, action)
);
CREATE TABLE IF NOT EXISTS cs_day111.user_roles (
    user_id TEXT NOT NULL REFERENCES cs_day111.app_users(user_id),
    role_id TEXT NOT NULL REFERENCES cs_day111.roles(role_id),
    PRIMARY KEY(user_id, role_id)
);
CREATE TABLE IF NOT EXISTS cs_day111.role_permissions (
    role_id TEXT NOT NULL REFERENCES cs_day111.roles(role_id),
    permission_id BIGINT NOT NULL REFERENCES cs_day111.permissions(permission_id),
    PRIMARY KEY(role_id, permission_id)
);
CREATE TABLE IF NOT EXISTS cs_day111.sessions (
    session_id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES cs_day111.app_users(user_id),
    expires_at TIMESTAMPTZ NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    mfa_verified BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE TABLE IF NOT EXISTS cs_day111.access_audit (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id TEXT NOT NULL,
    resource TEXT NOT NULL,
    action TEXT NOT NULL,
    allowed BOOLEAN NOT NULL,
    decision_reason TEXT NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO cs_day111.app_users VALUES
('u-admin','Administrator',TRUE),('u-analyst','Analyst',TRUE),('u-viewer','Viewer',TRUE)
ON CONFLICT (user_id) DO NOTHING;
INSERT INTO cs_day111.roles VALUES ('admin','Administrator'),('analyst','Analyst'),('viewer','Read only viewer')
ON CONFLICT (role_id) DO NOTHING;
INSERT INTO cs_day111.permissions(resource,action) VALUES
('reports','read'),('reports','update'),('users','manage')
ON CONFLICT DO NOTHING;
INSERT INTO cs_day111.user_roles VALUES
('u-admin','admin'),('u-analyst','analyst'),('u-viewer','viewer')
ON CONFLICT DO NOTHING;
INSERT INTO cs_day111.role_permissions(role_id,permission_id)
SELECT 'admin', permission_id FROM cs_day111.permissions
ON CONFLICT DO NOTHING;
INSERT INTO cs_day111.role_permissions(role_id,permission_id)
SELECT 'analyst', permission_id FROM cs_day111.permissions
WHERE resource='reports'
ON CONFLICT DO NOTHING;
INSERT INTO cs_day111.role_permissions(role_id,permission_id)
SELECT 'viewer', permission_id FROM cs_day111.permissions
WHERE resource='reports' AND action='read'
ON CONFLICT DO NOTHING;
INSERT INTO cs_day111.sessions VALUES
('s-admin','u-admin',CURRENT_TIMESTAMP + INTERVAL '1 hour',TRUE,TRUE),
('s-analyst','u-analyst',CURRENT_TIMESTAMP + INTERVAL '1 hour',TRUE,FALSE),
('s-expired','u-viewer',CURRENT_TIMESTAMP - INTERVAL '1 hour',TRUE,TRUE)
ON CONFLICT (session_id) DO NOTHING;

CREATE OR REPLACE VIEW cs_day111.user_role_permissions AS
SELECT u.user_id, r.role_id, p.resource, p.action
FROM cs_day111.app_users u
JOIN cs_day111.user_roles ur ON ur.user_id=u.user_id
JOIN cs_day111.roles r ON r.role_id=ur.role_id
JOIN cs_day111.role_permissions rp ON rp.role_id=r.role_id
JOIN cs_day111.permissions p ON p.permission_id=rp.permission_id;

-- Example policy query: expired sessions and inactive users must be denied.
SELECT s.session_id, s.user_id, s.active, s.expires_at,
       (s.active AND u.active AND s.expires_at > CURRENT_TIMESTAMP) AS session_valid,
       s.mfa_verified
FROM cs_day111.sessions s
JOIN cs_day111.app_users u ON u.user_id=s.user_id
ORDER BY s.session_id;

SELECT * FROM cs_day111.user_role_permissions ORDER BY user_id, resource, action;
COMMIT;

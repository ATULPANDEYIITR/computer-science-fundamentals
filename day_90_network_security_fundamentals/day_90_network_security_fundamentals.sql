-- ============================================================
-- NETWORK SECURITY FUNDAMENTALS
-- PostgreSQL 15+
--
-- Firewall management
-- VPN connections
-- Encryption policies
-- Authentication and MFA
-- Threat detection
-- Network security monitoring
-- Access eligibility
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS network_security;

SET search_path TO network_security, public;

-- ------------------------------------------------------------
-- ENUM TYPES
-- ------------------------------------------------------------

CREATE TYPE firewall_action AS ENUM (
    'ALLOW',
    'DENY'
);

CREATE TYPE network_protocol AS ENUM (
    'TCP',
    'UDP',
    'ICMP',
    'ANY'
);

CREATE TYPE vpn_status AS ENUM (
    'CONNECTED',
    'DISCONNECTED',
    'BLOCKED'
);

CREATE TYPE threat_type AS ENUM (
    'PORT_SCAN',
    'BRUTE_FORCE',
    'MALICIOUS_IP',
    'UNAUTHORIZED_ACCESS',
    'SUSPICIOUS_TRAFFIC'
);

CREATE TYPE threat_severity AS ENUM (
    'LOW',
    'MEDIUM',
    'HIGH',
    'CRITICAL'
);

CREATE TYPE account_status AS ENUM (
    'ACTIVE',
    'LOCKED',
    'DISABLED'
);

CREATE TYPE check_status AS ENUM (
    'PASS',
    'FAIL',
    'PENDING'
);

-- ------------------------------------------------------------
-- REPOSITORY-STYLE SECURITY DOMAIN
-- ------------------------------------------------------------

CREATE TABLE security_zones (
    zone_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    zone_name VARCHAR(100) NOT NULL UNIQUE,
    description TEXT,
    trust_level SMALLINT NOT NULL
        CHECK (trust_level BETWEEN 1 AND 5),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE network_devices (
    device_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    device_name VARCHAR(120) NOT NULL UNIQUE,
    ip_address INET NOT NULL UNIQUE,
    zone_id BIGINT NOT NULL
        REFERENCES security_zones(zone_id),
    device_type VARCHAR(50) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_devices_zone
    ON network_devices(zone_id);

CREATE TABLE encryption_algorithms (
    algorithm_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    algorithm_name VARCHAR(80) NOT NULL UNIQUE,
    encryption_type VARCHAR(30) NOT NULL
        CHECK (
            encryption_type IN (
                'SYMMETRIC',
                'ASYMMETRIC',
                'AEAD',
                'HASH',
                'MAC'
            )
        ),
    key_size SMALLINT,
    approved BOOLEAN NOT NULL DEFAULT FALSE,
    deprecated BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE security_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(80) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    password_salt TEXT NOT NULL,
    account_state account_status NOT NULL DEFAULT 'ACTIVE',
    mfa_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    failed_attempts INTEGER NOT NULL DEFAULT 0
        CHECK (failed_attempts >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE security_roles (
    role_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role_name VARCHAR(50) NOT NULL UNIQUE,
    description TEXT
);

CREATE TABLE user_roles (
    user_id BIGINT NOT NULL
        REFERENCES security_users(user_id) ON DELETE CASCADE,
    role_id BIGINT NOT NULL
        REFERENCES security_roles(role_id) ON DELETE CASCADE,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, role_id)
);

-- ------------------------------------------------------------
-- FIREWALL RULE MANAGEMENT
-- ------------------------------------------------------------

CREATE TABLE firewall_rules (
    rule_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rule_name VARCHAR(120) NOT NULL UNIQUE,
    source_network CIDR NOT NULL,
    destination_network CIDR NOT NULL,
    protocol network_protocol NOT NULL,
    destination_port INTEGER,
    action firewall_action NOT NULL,
    priority INTEGER NOT NULL CHECK (priority > 0),
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_firewall_port CHECK (
        destination_port IS NULL OR
        destination_port BETWEEN 1 AND 65535
    ),

    CONSTRAINT icmp_port_validation CHECK (
        protocol <> 'ICMP' OR destination_port IS NULL
    )
);

CREATE INDEX idx_firewall_priority
    ON firewall_rules(priority)
    WHERE enabled = TRUE;

CREATE TABLE firewall_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rule_id BIGINT REFERENCES firewall_rules(rule_id),
    source_ip INET NOT NULL,
    destination_ip INET NOT NULL,
    protocol network_protocol NOT NULL,
    destination_port INTEGER,
    action firewall_action NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_firewall_source_time
    ON firewall_events(source_ip, event_time DESC);

CREATE INDEX idx_firewall_action_time
    ON firewall_events(action, event_time DESC);

-- ------------------------------------------------------------
-- VPN MANAGEMENT
-- ------------------------------------------------------------

CREATE TABLE vpn_gateways (
    gateway_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    gateway_name VARCHAR(100) NOT NULL UNIQUE,
    gateway_ip INET NOT NULL UNIQUE,
    zone_id BIGINT REFERENCES security_zones(zone_id),
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE vpn_connections (
    connection_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL
        REFERENCES security_users(user_id),
    gateway_id BIGINT NOT NULL
        REFERENCES vpn_gateways(gateway_id),
    client_ip INET NOT NULL,
    algorithm_id BIGINT NOT NULL
        REFERENCES encryption_algorithms(algorithm_id),
    status vpn_status NOT NULL DEFAULT 'DISCONNECTED',
    authenticated BOOLEAN NOT NULL DEFAULT FALSE,
    connected_at TIMESTAMPTZ,
    disconnected_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_vpn_dates CHECK (
        disconnected_at IS NULL OR
        connected_at IS NULL OR
        disconnected_at >= connected_at
    )
);

CREATE INDEX idx_vpn_user_status
    ON vpn_connections(user_id, status);

CREATE INDEX idx_vpn_active
    ON vpn_connections(status)
    WHERE status = 'CONNECTED';

-- ------------------------------------------------------------
-- NETWORK SECURITY POLICIES
-- ------------------------------------------------------------

CREATE TABLE security_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    policy_name VARCHAR(120) NOT NULL UNIQUE,
    require_authentication BOOLEAN NOT NULL DEFAULT TRUE,
    require_mfa BOOLEAN NOT NULL DEFAULT TRUE,
    require_vpn BOOLEAN NOT NULL DEFAULT TRUE,
    require_approved_encryption BOOLEAN NOT NULL DEFAULT TRUE,
    maximum_failed_attempts INTEGER NOT NULL DEFAULT 5
        CHECK (maximum_failed_attempts > 0),
    minimum_password_length INTEGER NOT NULL DEFAULT 12
        CHECK (minimum_password_length >= 8),
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE security_policy_zones (
    policy_id BIGINT NOT NULL
        REFERENCES security_policies(policy_id) ON DELETE CASCADE,
    zone_id BIGINT NOT NULL
        REFERENCES security_zones(zone_id) ON DELETE CASCADE,
    PRIMARY KEY (policy_id, zone_id)
);

-- ------------------------------------------------------------
-- AUTHENTICATION AUDIT
-- ------------------------------------------------------------

CREATE TABLE authentication_events (
    authentication_event_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    user_id BIGINT REFERENCES security_users(user_id),
    username_attempted VARCHAR(80) NOT NULL,
    source_ip INET NOT NULL,
    password_valid BOOLEAN NOT NULL,
    mfa_verified BOOLEAN NOT NULL DEFAULT FALSE,
    success BOOLEAN NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_auth_source_time
    ON authentication_events(source_ip, event_time DESC);

CREATE INDEX idx_auth_failures
    ON authentication_events(user_id, event_time DESC)
    WHERE success = FALSE;

-- ------------------------------------------------------------
-- THREAT DETECTION
-- ------------------------------------------------------------

CREATE TABLE threat_events (
    threat_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_ip INET NOT NULL,
    destination_ip INET,
    threat threat_type NOT NULL,
    severity threat_severity NOT NULL,
    description TEXT NOT NULL,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    blocked BOOLEAN NOT NULL DEFAULT FALSE,
    resolved BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE INDEX idx_threat_source
    ON threat_events(source_ip, detected_at DESC);

CREATE INDEX idx_threat_severity
    ON threat_events(severity, detected_at DESC);

CREATE TABLE blocked_addresses (
    blocked_address_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    network CIDR NOT NULL UNIQUE,
    reason TEXT NOT NULL,
    threat_id BIGINT REFERENCES threat_events(threat_id),
    blocked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    active BOOLEAN NOT NULL DEFAULT TRUE
);

-- ------------------------------------------------------------
-- SECURITY STATUS CHECKS
-- ------------------------------------------------------------

CREATE TABLE security_checks (
    check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    device_id BIGINT REFERENCES network_devices(device_id),
    check_name VARCHAR(120) NOT NULL,
    status check_status NOT NULL,
    details TEXT,
    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_security_checks_device
    ON security_checks(device_id, checked_at DESC);

-- ------------------------------------------------------------
-- ACCESS EVALUATION AUDIT
-- ------------------------------------------------------------

CREATE TABLE access_decisions (
    decision_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES security_users(user_id),
    policy_id BIGINT NOT NULL REFERENCES security_policies(policy_id),
    source_ip INET NOT NULL,
    authenticated BOOLEAN NOT NULL,
    mfa_verified BOOLEAN NOT NULL,
    vpn_connected BOOLEAN NOT NULL,
    encryption_verified BOOLEAN NOT NULL,
    eligible BOOLEAN NOT NULL,
    reasons JSONB NOT NULL DEFAULT '[]'::jsonb,
    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_access_decisions_user
    ON access_decisions(user_id, evaluated_at DESC);

-- ------------------------------------------------------------
-- VALIDATION FUNCTIONS
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_vpn_connection()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_algorithm_approved BOOLEAN;
    v_algorithm_deprecated BOOLEAN;
    v_gateway_active BOOLEAN;
    v_user_active BOOLEAN;
BEGIN
    SELECT approved, deprecated
    INTO v_algorithm_approved, v_algorithm_deprecated
    FROM encryption_algorithms
    WHERE algorithm_id = NEW.algorithm_id;

    SELECT active
    INTO v_gateway_active
    FROM vpn_gateways
    WHERE gateway_id = NEW.gateway_id;

    SELECT account_state = 'ACTIVE'
    INTO v_user_active
    FROM security_users
    WHERE user_id = NEW.user_id;

    IF NEW.status = 'CONNECTED' THEN

        IF NOT NEW.authenticated THEN
            RAISE EXCEPTION
                'VPN connection requires authentication';
        END IF;

        IF NOT COALESCE(v_algorithm_approved, FALSE)
           OR COALESCE(v_algorithm_deprecated, TRUE) THEN
            RAISE EXCEPTION
                'VPN encryption algorithm is not approved';
        END IF;

        IF NOT COALESCE(v_gateway_active, FALSE) THEN
            RAISE EXCEPTION
                'VPN gateway is inactive';
        END IF;

        IF NOT COALESCE(v_user_active, FALSE) THEN
            RAISE EXCEPTION
                'User account is not active';
        END IF;

        IF NEW.connected_at IS NULL THEN
            NEW.connected_at := NOW();
        END IF;

    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_vpn
BEFORE INSERT OR UPDATE ON vpn_connections
FOR EACH ROW
EXECUTE FUNCTION validate_vpn_connection();

-- ------------------------------------------------------------
-- ACCOUNT LOCKOUT TRIGGER
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION enforce_account_lockout()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_threshold INTEGER;
BEGIN
    SELECT COALESCE(
        MAX(maximum_failed_attempts),
        5
    )
    INTO v_threshold
    FROM security_policies
    WHERE enabled = TRUE;

    IF NEW.failed_attempts >= v_threshold THEN
        NEW.account_state := 'LOCKED';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_account_lockout
BEFORE UPDATE OF failed_attempts ON security_users
FOR EACH ROW
EXECUTE FUNCTION enforce_account_lockout();

-- ------------------------------------------------------------
-- AUTHENTICATION PROCEDURE
-- Password hashing is performed by the application.
-- The database stores hashes and authentication outcomes.
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE record_authentication(
    p_username VARCHAR,
    p_source_ip INET,
    p_password_valid BOOLEAN,
    p_mfa_verified BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_user_id BIGINT;
    v_success BOOLEAN;
    v_account_state account_status;
BEGIN
    SELECT user_id, account_state
    INTO v_user_id, v_account_state
    FROM security_users
    WHERE username = p_username
    FOR UPDATE;

    IF v_user_id IS NULL THEN
        INSERT INTO authentication_events (
            user_id,
            username_attempted,
            source_ip,
            password_valid,
            mfa_verified,
            success
        )
        VALUES (
            NULL,
            p_username,
            p_source_ip,
            FALSE,
            FALSE,
            FALSE
        );

        RETURN;
    END IF;

    IF v_account_state <> 'ACTIVE' THEN
        RAISE EXCEPTION 'Account is not active';
    END IF;

    v_success := p_password_valid AND p_mfa_verified;

    INSERT INTO authentication_events (
        user_id,
        username_attempted,
        source_ip,
        password_valid,
        mfa_verified,
        success
    )
    VALUES (
        v_user_id,
        p_username,
        p_source_ip,
        p_password_valid,
        p_mfa_verified,
        v_success
    );

    IF v_success THEN
        UPDATE security_users
        SET failed_attempts = 0
        WHERE user_id = v_user_id;
    ELSE
        UPDATE security_users
        SET failed_attempts = failed_attempts + 1
        WHERE user_id = v_user_id;
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- ACCESS ELIGIBILITY FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_network_access(
    p_user_id BIGINT,
    p_policy_id BIGINT,
    p_source_ip INET,
    p_authenticated BOOLEAN,
    p_mfa_verified BOOLEAN,
    p_vpn_connected BOOLEAN,
    p_encryption_verified BOOLEAN
)
RETURNS TABLE (
    eligible BOOLEAN,
    reasons JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_policy security_policies%ROWTYPE;
    v_account_state account_status;
    v_reasons JSONB := '[]'::jsonb;
BEGIN
    SELECT *
    INTO v_policy
    FROM security_policies
    WHERE policy_id = p_policy_id
      AND enabled = TRUE;

    IF NOT FOUND THEN
        RETURN QUERY
        SELECT FALSE, '["Policy unavailable"]'::jsonb;
        RETURN;
    END IF;

    SELECT account_state
    INTO v_account_state
    FROM security_users
    WHERE user_id = p_user_id;

    IF NOT FOUND OR v_account_state <> 'ACTIVE' THEN
        v_reasons := v_reasons || '["Account inactive or missing"]'::jsonb;
    END IF;

    IF v_policy.require_authentication AND NOT p_authenticated THEN
        v_reasons := v_reasons || '["Authentication required"]'::jsonb;
    END IF;

    IF v_policy.require_mfa AND NOT p_mfa_verified THEN
        v_reasons := v_reasons || '["MFA required"]'::jsonb;
    END IF;

    IF v_policy.require_vpn AND NOT p_vpn_connected THEN
        v_reasons := v_reasons || '["VPN connection required"]'::jsonb;
    END IF;

    IF v_policy.require_approved_encryption
       AND NOT p_encryption_verified THEN
        v_reasons := v_reasons ||
            '["Approved encryption required"]'::jsonb;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM blocked_addresses
        WHERE active = TRUE
          AND p_source_ip <<= network
    ) THEN
        v_reasons := v_reasons || '["Source IP is blocked"]'::jsonb;
    END IF;

    RETURN QUERY
    SELECT
        jsonb_array_length(v_reasons) = 0,
        v_reasons;
END;
$$;

-- ------------------------------------------------------------
-- REPORTING VIEW
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW network_security_dashboard AS
SELECT
    (SELECT COUNT(*)
     FROM network_devices
     WHERE active) AS active_devices,

    (SELECT COUNT(*)
     FROM vpn_connections
     WHERE status = 'CONNECTED') AS active_vpn_connections,

    (SELECT COUNT(*)
     FROM threat_events
     WHERE resolved = FALSE) AS unresolved_threats,

    (SELECT COUNT(*)
     FROM security_users
     WHERE account_state = 'LOCKED') AS locked_accounts,

    (SELECT COUNT(*)
     FROM firewall_events
     WHERE action = 'DENY'
       AND event_time >= NOW() - INTERVAL '24 hours')
       AS denied_connections_24h;

-- ------------------------------------------------------------
-- SAMPLE SECURITY CONFIGURATION
-- ------------------------------------------------------------

INSERT INTO security_zones (
    zone_name,
    description,
    trust_level
)
VALUES
    ('INTERNAL', 'Trusted internal enterprise network', 5),
    ('DMZ', 'Public-facing services zone', 3),
    ('EXTERNAL', 'Untrusted external network', 1),
    ('ADMIN', 'Privileged administration zone', 5);

INSERT INTO network_devices (
    device_name,
    ip_address,
    zone_id,
    device_type
)
SELECT
    values_table.device_name,
    values_table.ip_address::inet,
    zones.zone_id,
    values_table.device_type
FROM (
    VALUES
        ('INTERNAL-WEB', '10.10.2.10', 'INTERNAL', 'WEB_SERVER'),
        ('INTERNAL-DB', '10.10.2.20', 'INTERNAL', 'DATABASE'),
        ('DMZ-GATEWAY', '192.0.2.10', 'DMZ', 'GATEWAY'),
        ('ADMIN-DEVICE', '10.10.1.20', 'ADMIN', 'WORKSTATION')
) AS values_table(device_name, ip_address, zone_name, device_type)
JOIN security_zones zones
    ON zones.zone_name = values_table.zone_name;

INSERT INTO encryption_algorithms (
    algorithm_name,
    encryption_type,
    key_size,
    approved,
    deprecated
)
VALUES
    ('AES-256-GCM', 'AEAD', 256, TRUE, FALSE),
    ('CHACHA20-POLY1305', 'AEAD', 256, TRUE, FALSE),
    ('RSA-3072', 'ASYMMETRIC', 3072, TRUE, FALSE),
    ('SHA-256', 'HASH', NULL, TRUE, FALSE),
    ('HMAC-SHA256', 'MAC', 256, TRUE, FALSE),
    ('DES', 'SYMMETRIC', 56, FALSE, TRUE);

INSERT INTO security_users (
    username,
    password_hash,
    password_salt,
    mfa_enabled
)
VALUES
    (
        'network_admin',
        'PBKDF2_HASH_GENERATED_BY_APPLICATION',
        'APPLICATION_GENERATED_SALT',
        TRUE
    ),
    (
        'security_analyst',
        'PBKDF2_HASH_GENERATED_BY_APPLICATION',
        'APPLICATION_GENERATED_SALT',
        TRUE
    ),
    (
        'temporary_user',
        'PBKDF2_HASH_GENERATED_BY_APPLICATION',
        'APPLICATION_GENERATED_SALT',
        FALSE
    );

INSERT INTO security_roles (
    role_name,
    description
)
VALUES
    ('NETWORK_ADMIN', 'Network security administrator'),
    ('SECURITY_ANALYST', 'Security monitoring analyst'),
    ('STANDARD_USER', 'Standard network user');

INSERT INTO user_roles(user_id, role_id)
SELECT u.user_id, r.role_id
FROM security_users u
JOIN security_roles r
    ON (
        (u.username = 'network_admin' AND r.role_name = 'NETWORK_ADMIN')
        OR
        (u.username = 'security_analyst'
            AND r.role_name = 'SECURITY_ANALYST')
        OR
        (u.username = 'temporary_user'
            AND r.role_name = 'STANDARD_USER')
    );

INSERT INTO firewall_rules (
    rule_name,
    source_network,
    destination_network,
    protocol,
    destination_port,
    action,
    priority,
    description
)
VALUES
    (
        'ALLOW-INTERNAL-HTTPS',
        '10.0.0.0/8',
        '10.0.0.0/8',
        'TCP',
        443,
        'ALLOW',
        10,
        'Allow internal HTTPS traffic'
    ),
    (
        'ALLOW-INTERNAL-DATABASE',
        '10.0.0.0/8',
        '10.0.0.0/8',
        'TCP',
        5432,
        'ALLOW',
        20,
        'Allow approved database connections'
    ),
    (
        'DENY-UNTRUSTED-INBOUND',
        '0.0.0.0/0',
        '10.0.0.0/8',
        'ANY',
        NULL,
        'DENY',
        100,
        'Default untrusted inbound restriction'
    );

INSERT INTO vpn_gateways (
    gateway_name,
    gateway_ip,
    zone_id
)
SELECT
    'CORPORATE-VPN',
    '10.10.1.1'::inet,
    zone_id
FROM security_zones
WHERE zone_name = 'ADMIN';

INSERT INTO security_policies (
    policy_name,
    require_authentication,
    require_mfa,
    require_vpn,
    require_approved_encryption,
    maximum_failed_attempts,
    minimum_password_length
)
VALUES (
    'ENTERPRISE-STRICT',
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    5,
    12
);

-- ------------------------------------------------------------
-- VPN CONNECTION RECORDS
-- ------------------------------------------------------------

INSERT INTO vpn_connections (
    user_id,
    gateway_id,
    client_ip,
    algorithm_id,
    status,
    authenticated,
    connected_at
)
SELECT
    u.user_id,
    g.gateway_id,
    '10.10.1.20'::inet,
    a.algorithm_id,
    'CONNECTED',
    TRUE,
    NOW()
FROM security_users u
JOIN vpn_gateways g
    ON g.gateway_name = 'CORPORATE-VPN'
JOIN encryption_algorithms a
    ON a.algorithm_name = 'AES-256-GCM'
WHERE u.username = 'network_admin';

-- ------------------------------------------------------------
-- FIREWALL EVENT RECORDS
-- ------------------------------------------------------------

INSERT INTO firewall_events (
    rule_id,
    source_ip,
    destination_ip,
    protocol,
    destination_port,
    action
)
SELECT
    rule_id,
    '10.10.1.20'::inet,
    '10.10.2.10'::inet,
    'TCP',
    443,
    'ALLOW'
FROM firewall_rules
WHERE rule_name = 'ALLOW-INTERNAL-HTTPS';

INSERT INTO firewall_events (
    rule_id,
    source_ip,
    destination_ip,
    protocol,
    destination_port,
    action
)
SELECT
    rule_id,
    '203.0.113.50'::inet,
    '10.10.2.10'::inet,
    'TCP',
    22,
    'DENY'
FROM firewall_rules
WHERE rule_name = 'DENY-UNTRUSTED-INBOUND';

-- ------------------------------------------------------------
-- THREAT EVENTS
-- ------------------------------------------------------------

INSERT INTO threat_events (
    source_ip,
    destination_ip,
    threat,
    severity,
    description,
    blocked
)
VALUES
    (
        '198.51.100.50',
        '10.10.2.10',
        'PORT_SCAN',
        'HIGH',
        'Multiple destination ports scanned',
        TRUE
    ),
    (
        '203.0.113.90',
        '10.10.2.10',
        'BRUTE_FORCE',
        'CRITICAL',
        'Repeated failed login attempts',
        TRUE
    ),
    (
        '192.0.2.90',
        '10.10.2.20',
        'SUSPICIOUS_TRAFFIC',
        'MEDIUM',
        'Unusual connection pattern',
        FALSE
    );

INSERT INTO blocked_addresses (
    network,
    reason,
    threat_id
)
SELECT
    source_ip::text || '/32',
    description,
    threat_id
FROM threat_events
WHERE blocked = TRUE;

-- ------------------------------------------------------------
-- AUTHENTICATION AUDIT RECORDS
-- ------------------------------------------------------------

INSERT INTO authentication_events (
    user_id,
    username_attempted,
    source_ip,
    password_valid,
    mfa_verified,
    success
)
SELECT
    user_id,
    username,
    '10.10.1.20'::inet,
    TRUE,
    TRUE,
    TRUE
FROM security_users
WHERE username = 'network_admin';

INSERT INTO authentication_events (
    user_id,
    username_attempted,
    source_ip,
    password_valid,
    mfa_verified,
    success
)
SELECT
    user_id,
    username,
    '203.0.113.90'::inet,
    FALSE,
    FALSE,
    FALSE
FROM security_users
WHERE username = 'temporary_user';

-- ------------------------------------------------------------
-- DEVICE SECURITY CHECKS
-- ------------------------------------------------------------

INSERT INTO security_checks (
    device_id,
    check_name,
    status,
    details
)
SELECT
    device_id,
    'TLS_CONFIGURATION',
    'PASS',
    'Approved TLS configuration verified'
FROM network_devices
WHERE device_name = 'INTERNAL-WEB';

INSERT INTO security_checks (
    device_id,
    check_name,
    status,
    details
)
SELECT
    device_id,
    'UNPATCHED_SOFTWARE',
    'FAIL',
    'Pending security patch installation'
FROM network_devices
WHERE device_name = 'INTERNAL-DB';

INSERT INTO security_checks (
    device_id,
    check_name,
    status,
    details
)
SELECT
    device_id,
    'FIREWALL_CONFIGURATION',
    'PASS',
    'Inbound restrictions verified'
FROM network_devices
WHERE device_name = 'DMZ-GATEWAY';

-- ------------------------------------------------------------
-- ACCESS DECISION EXAMPLES
-- ------------------------------------------------------------

INSERT INTO access_decisions (
    user_id,
    policy_id,
    source_ip,
    authenticated,
    mfa_verified,
    vpn_connected,
    encryption_verified,
    eligible,
    reasons
)
SELECT
    u.user_id,
    p.policy_id,
    '10.10.1.20'::inet,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    result.eligible,
    result.reasons
FROM security_users u
CROSS JOIN security_policies p
CROSS JOIN LATERAL evaluate_network_access(
    u.user_id,
    p.policy_id,
    '10.10.1.20'::inet,
    TRUE,
    TRUE,
    TRUE,
    TRUE
) result
WHERE u.username = 'network_admin'
  AND p.policy_name = 'ENTERPRISE-STRICT';

-- ------------------------------------------------------------
-- REPORTING AND EVALUATION QUERIES
-- ------------------------------------------------------------

-- 1. Firewall rule retrieval and priority.
SELECT
    rule_id,
    rule_name,
    source_network,
    destination_network,
    protocol,
    destination_port,
    action,
    priority
FROM firewall_rules
WHERE enabled = TRUE
ORDER BY priority;

-- 2. Firewall traffic aggregation.
SELECT
    action,
    COUNT(*) AS total_events,
    COUNT(DISTINCT source_ip) AS unique_sources
FROM firewall_events
GROUP BY action
ORDER BY total_events DESC;

-- 3. Threat intelligence report.
SELECT
    source_ip,
    threat,
    severity,
    COUNT(*) AS occurrence_count,
    MAX(detected_at) AS last_detected
FROM threat_events
GROUP BY source_ip, threat, severity
ORDER BY
    CASE severity
        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'MEDIUM' THEN 3
        ELSE 4
    END,
    occurrence_count DESC;

-- 4. Authentication failure analysis.
SELECT
    username_attempted,
    source_ip,
    COUNT(*) AS failed_attempts
FROM authentication_events
WHERE success = FALSE
GROUP BY username_attempted, source_ip
HAVING COUNT(*) >= 1
ORDER BY failed_attempts DESC;

-- 5. VPN security evaluation.
SELECT
    u.username,
    v.client_ip,
    g.gateway_name,
    a.algorithm_name,
    v.status,
    a.approved,
    a.deprecated
FROM vpn_connections v
JOIN security_users u
    ON u.user_id = v.user_id
JOIN vpn_gateways g
    ON g.gateway_id = v.gateway_id
JOIN encryption_algorithms a
    ON a.algorithm_id = v.algorithm_id;

-- 6. Device compliance evaluation.
SELECT
    d.device_name,
    COUNT(*) FILTER (
        WHERE sc.status = 'PASS'
    ) AS passed_checks,
    COUNT(*) FILTER (
        WHERE sc.status = 'FAIL'
    ) AS failed_checks,
    COUNT(*) FILTER (
        WHERE sc.status = 'PENDING'
    ) AS pending_checks
FROM network_devices d
LEFT JOIN security_checks sc
    ON sc.device_id = d.device_id
GROUP BY d.device_id, d.device_name
ORDER BY d.device_name;

-- 7. Access eligibility.
SELECT
    u.username,
    result.eligible,
    result.reasons
FROM security_users u
CROSS JOIN security_policies p
CROSS JOIN LATERAL evaluate_network_access(
    u.user_id,
    p.policy_id,
    '10.10.1.20'::inet,
    TRUE,
    TRUE,
    TRUE,
    TRUE
) result
WHERE p.policy_name = 'ENTERPRISE-STRICT';

-- 8. Dashboard.
SELECT *
FROM network_security_dashboard;

-- 9. Common table expression for recent threat activity.
WITH recent_threats AS (
    SELECT
        source_ip,
        threat,
        severity,
        detected_at
    FROM threat_events
    WHERE detected_at >= NOW() - INTERVAL '7 days'
),
threat_summary AS (
    SELECT
        source_ip,
        COUNT(*) AS total_threats,
        COUNT(*) FILTER (
            WHERE severity = 'CRITICAL'
        ) AS critical_threats
    FROM recent_threats
    GROUP BY source_ip
)
SELECT
    source_ip,
    total_threats,
    critical_threats
FROM threat_summary
ORDER BY critical_threats DESC, total_threats DESC;

-- ------------------------------------------------------------
-- WORKFLOW TRANSACTION EXAMPLE
-- ------------------------------------------------------------

COMMIT;

-- Failed-login transaction.
-- The procedure updates the authentication audit and account state.
BEGIN;

CALL record_authentication(
    'temporary_user',
    '203.0.113.90'::inet,
    FALSE,
    FALSE
);

COMMIT;

-- Verify account state.
SELECT
    username,
    account_state,
    failed_attempts
FROM security_users
ORDER BY username;

-- ------------------------------------------------------------
-- FINAL INTEGRITY CHECKS
-- ------------------------------------------------------------

SELECT
    'Firewall rules' AS component,
    COUNT(*) AS records
FROM firewall_rules

UNION ALL

SELECT
    'VPN connections',
    COUNT(*)
FROM vpn_connections

UNION ALL

SELECT
    'Threat events',
    COUNT(*)
FROM threat_events

UNION ALL

SELECT
    'Security users',
    COUNT(*)
FROM security_users

UNION ALL

SELECT
    'Security checks',
    COUNT(*)
FROM security_checks;

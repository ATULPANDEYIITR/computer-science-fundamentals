-- ============================================================
-- DISTRIBUTED SYSTEM CONSISTENCY
-- PostgreSQL 15+
--
-- Models:
-- Replicated storage, consistency policies, replica health,
-- versioned records, quorum operations, causal dependencies,
-- replication events, read repair, recovery, and monitoring.
--
-- Execute using psql:
-- psql -v ON_ERROR_STOP=1 -f distributed_consistency.sql
--
-- The database models distributed coordination metadata.
-- It does not itself provide network replication or consensus.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS distributed;

SET search_path TO distributed, public;

-- ------------------------------------------------------------
-- 1. Enumerations
-- ------------------------------------------------------------

CREATE TYPE consistency_model AS ENUM (
    'strong',
    'eventual',
    'causal',
    'read_your_writes',
    'monotonic_reads'
);

CREATE TYPE replica_status AS ENUM (
    'online',
    'offline',
    'recovering'
);

CREATE TYPE operation_type AS ENUM (
    'read',
    'write',
    'repair',
    'recovery'
);

CREATE TYPE operation_status AS ENUM (
    'committed',
    'rejected',
    'partial'
);

-- ------------------------------------------------------------
-- 2. Cluster and replica configuration
-- ------------------------------------------------------------

CREATE TABLE clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_name VARCHAR(100) NOT NULL UNIQUE,
    consistency consistency_model NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    CHECK (length(trim(cluster_name)) > 0)
);

CREATE TABLE replicas (
    replica_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,
    replica_name VARCHAR(100) NOT NULL,
    region VARCHAR(100) NOT NULL,
    status replica_status NOT NULL DEFAULT 'online',
    last_heartbeat TIMESTAMPTZ,
    last_applied_version BIGINT NOT NULL DEFAULT 0,
    operation_count BIGINT NOT NULL DEFAULT 0,
    UNIQUE (cluster_id, replica_name),
    CHECK (last_applied_version >= 0),
    CHECK (operation_count >= 0)
);

CREATE INDEX idx_replicas_cluster_status
    ON replicas(cluster_id, status);

CREATE INDEX idx_replicas_heartbeat
    ON replicas(last_heartbeat);

-- ------------------------------------------------------------
-- 3. Quorum and replication policy
-- ------------------------------------------------------------

CREATE TABLE consistency_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL UNIQUE
        REFERENCES clusters(cluster_id) ON DELETE CASCADE,
    model consistency_model NOT NULL,
    read_quorum INTEGER NOT NULL,
    write_quorum INTEGER NOT NULL,
    replica_count INTEGER NOT NULL,
    require_quorum_intersection BOOLEAN NOT NULL DEFAULT TRUE,
    allow_degraded_reads BOOLEAN NOT NULL DEFAULT FALSE,
    allow_degraded_writes BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CHECK (replica_count > 0),
    CHECK (read_quorum BETWEEN 1 AND replica_count),
    CHECK (write_quorum BETWEEN 1 AND replica_count),

    CHECK (
        NOT require_quorum_intersection
        OR read_quorum + write_quorum > replica_count
    )
);

-- A policy must be adjusted when membership changes.
CREATE OR REPLACE FUNCTION validate_replica_membership()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT count(*) INTO v_count
        FROM replicas
        WHERE cluster_id = NEW.cluster_id;

        UPDATE consistency_policies
        SET replica_count = v_count + 1,
            updated_at = clock_timestamp()
        WHERE cluster_id = NEW.cluster_id;

    ELSIF TG_OP = 'DELETE' THEN
        SELECT count(*) INTO v_count
        FROM replicas
        WHERE cluster_id = OLD.cluster_id;

        UPDATE consistency_policies
        SET replica_count = v_count - 1,
            updated_at = clock_timestamp()
        WHERE cluster_id = OLD.cluster_id;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_replica_membership
AFTER INSERT OR DELETE ON replicas
FOR EACH ROW
EXECUTE FUNCTION validate_replica_membership();

-- ------------------------------------------------------------
-- 4. Logical keys and versioned records
-- ------------------------------------------------------------

CREATE TABLE data_keys (
    key_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,
    object_key VARCHAR(500) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (cluster_id, object_key),
    CHECK (length(trim(object_key)) > 0)
);

CREATE TABLE versions (
    version_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    key_id BIGINT NOT NULL REFERENCES data_keys(key_id)
        ON DELETE CASCADE,
    version_number BIGINT NOT NULL,
    value_data JSONB NOT NULL,
    writer_id VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    content_hash VARCHAR(128),
    UNIQUE (key_id, version_number),
    CHECK (version_number > 0),
    CHECK (length(trim(writer_id)) > 0)
);

CREATE INDEX idx_versions_key_version
    ON versions(key_id, version_number DESC);

CREATE TABLE replica_records (
    replica_id BIGINT NOT NULL REFERENCES replicas(replica_id)
        ON DELETE CASCADE,
    version_id BIGINT NOT NULL REFERENCES versions(version_id)
        ON DELETE CASCADE,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (replica_id, version_id)
);

CREATE INDEX idx_replica_records_version
    ON replica_records(version_id);

-- ------------------------------------------------------------
-- 5. Client session tracking
-- ------------------------------------------------------------

CREATE TABLE clients (
    client_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_name VARCHAR(100) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE client_observations (
    observation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id BIGINT NOT NULL REFERENCES clients(client_id)
        ON DELETE CASCADE,
    key_id BIGINT NOT NULL REFERENCES data_keys(key_id)
        ON DELETE CASCADE,
    last_written_version BIGINT NOT NULL DEFAULT 0,
    last_read_version BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (client_id, key_id),
    CHECK (last_written_version >= 0),
    CHECK (last_read_version >= 0)
);

-- ------------------------------------------------------------
-- 6. Operation audit trail
-- ------------------------------------------------------------

CREATE TABLE operations (
    operation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id),
    key_id BIGINT REFERENCES data_keys(key_id),
    client_id BIGINT REFERENCES clients(client_id),
    operation operation_type NOT NULL,
    consistency consistency_model NOT NULL,
    status operation_status NOT NULL,
    required_acknowledgements INTEGER NOT NULL,
    received_acknowledgements INTEGER NOT NULL DEFAULT 0,
    version_id BIGINT REFERENCES versions(version_id),
    failure_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CHECK (required_acknowledgements >= 1),
    CHECK (received_acknowledgements >= 0),
    CHECK (
        status <> 'committed'
        OR received_acknowledgements >= required_acknowledgements
    )
);

CREATE INDEX idx_operations_cluster_created
    ON operations(cluster_id, created_at DESC);

CREATE INDEX idx_operations_status
    ON operations(status, created_at DESC);

-- ------------------------------------------------------------
-- 7. Causal dependencies
-- ------------------------------------------------------------

CREATE TABLE causal_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id),
    event_name VARCHAR(150) NOT NULL,
    event_payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    applied BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (cluster_id, event_name)
);

CREATE TABLE causal_dependencies (
    event_id BIGINT NOT NULL REFERENCES causal_events(event_id)
        ON DELETE CASCADE,
    depends_on_event_id BIGINT NOT NULL
        REFERENCES causal_events(event_id) ON DELETE CASCADE,
    PRIMARY KEY (event_id, depends_on_event_id),
    CHECK (event_id <> depends_on_event_id)
);

CREATE INDEX idx_causal_pending
    ON causal_events(cluster_id, applied);

-- ------------------------------------------------------------
-- 8. Replication queue
-- ------------------------------------------------------------

CREATE TABLE replication_queue (
    queue_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    replica_id BIGINT NOT NULL REFERENCES replicas(replica_id)
        ON DELETE CASCADE,
    version_id BIGINT NOT NULL REFERENCES versions(version_id)
        ON DELETE CASCADE,
    attempts INTEGER NOT NULL DEFAULT 0,
    scheduled_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    completed_at TIMESTAMPTZ,
    last_error TEXT,
    UNIQUE (replica_id, version_id),
    CHECK (attempts >= 0)
);

CREATE INDEX idx_replication_pending
    ON replication_queue(scheduled_at)
    WHERE completed_at IS NULL;

-- ------------------------------------------------------------
-- 9. Replica health and lag monitoring
-- ------------------------------------------------------------

CREATE TABLE replica_health_history (
    health_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    replica_id BIGINT NOT NULL REFERENCES replicas(replica_id)
        ON DELETE CASCADE,
    status replica_status NOT NULL,
    observed_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    lag_versions BIGINT NOT NULL DEFAULT 0,
    latency_ms NUMERIC(12, 3),
    CHECK (lag_versions >= 0),
    CHECK (latency_ms IS NULL OR latency_ms >= 0)
);

CREATE INDEX idx_health_replica_time
    ON replica_health_history(replica_id, observed_at DESC);

-- ------------------------------------------------------------
-- 10. Replica status trigger
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION audit_replica_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status THEN
        INSERT INTO replica_health_history (
            replica_id,
            status,
            observed_at,
            lag_versions
        )
        VALUES (
            NEW.replica_id,
            NEW.status,
            clock_timestamp(),
            GREATEST(
                0,
                COALESCE(
                    (
                        SELECT max(v.version_number)
                        FROM versions v
                        JOIN data_keys k ON k.key_id = v.key_id
                        WHERE k.cluster_id = NEW.cluster_id
                    ),
                    0
                ) - NEW.last_applied_version
            )
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_replica_status_audit
AFTER UPDATE OF status ON replicas
FOR EACH ROW
EXECUTE FUNCTION audit_replica_status();

-- ------------------------------------------------------------
-- 11. Quorum evaluation function
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_quorum(
    p_cluster_id BIGINT,
    p_operation operation_type,
    p_model consistency_model
)
RETURNS TABLE (
    available_replicas BIGINT,
    required_acknowledgements INTEGER,
    quorum_available BOOLEAN,
    quorum_intersection BOOLEAN
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        count(r.replica_id),
        CASE
            WHEN p_model = 'strong' THEN cp.replica_count
            WHEN p_operation = 'read' THEN cp.read_quorum
            ELSE cp.write_quorum
        END,
        count(r.replica_id) >= CASE
            WHEN p_model = 'strong' THEN cp.replica_count
            WHEN p_operation = 'read' THEN cp.read_quorum
            ELSE cp.write_quorum
        END,
        cp.read_quorum + cp.write_quorum > cp.replica_count
    FROM consistency_policies cp
    LEFT JOIN replicas r
        ON r.cluster_id = cp.cluster_id
       AND r.status = 'online'
    WHERE cp.cluster_id = p_cluster_id
    GROUP BY cp.replica_count, cp.read_quorum, cp.write_quorum;
$$;

-- ------------------------------------------------------------
-- 12. Write operation procedure
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE register_write(
    p_cluster_id BIGINT,
    p_key VARCHAR(500),
    p_value JSONB,
    p_client_name VARCHAR(100),
    p_model consistency_model
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_key_id BIGINT;
    v_client_id BIGINT;
    v_version_id BIGINT;
    v_version BIGINT;
    v_required INTEGER;
    v_available INTEGER;
    v_acknowledged INTEGER := 0;
    v_replica RECORD;
    v_status operation_status;
BEGIN
    IF p_key IS NULL OR length(trim(p_key)) = 0 THEN
        RAISE EXCEPTION 'Object key cannot be empty';
    END IF;

    IF p_client_name IS NULL OR length(trim(p_client_name)) = 0 THEN
        RAISE EXCEPTION 'Client name cannot be empty';
    END IF;

    IF p_value IS NULL THEN
        RAISE EXCEPTION 'Value cannot be null';
    END IF;

    SELECT key_id INTO v_key_id
    FROM data_keys
    WHERE cluster_id = p_cluster_id
      AND object_key = p_key;

    IF v_key_id IS NULL THEN
        INSERT INTO data_keys(cluster_id, object_key)
        VALUES (p_cluster_id, p_key)
        RETURNING key_id INTO v_key_id;
    END IF;

    INSERT INTO clients(client_name)
    VALUES (p_client_name)
    ON CONFLICT (client_name) DO NOTHING;

    SELECT client_id INTO v_client_id
    FROM clients
    WHERE client_name = p_client_name;

    SELECT cp.replica_count,
           CASE
               WHEN p_model = 'strong' THEN cp.replica_count
               ELSE cp.write_quorum
           END
    INTO v_available, v_required
    FROM consistency_policies cp
    WHERE cp.cluster_id = p_cluster_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No consistency policy for cluster %',
            p_cluster_id;
    END IF;

    SELECT count(*) INTO v_available
    FROM replicas
    WHERE cluster_id = p_cluster_id
      AND status = 'online';

    IF v_available < v_required THEN
        INSERT INTO operations (
            cluster_id, key_id, client_id, operation,
            consistency, status, required_acknowledgements,
            received_acknowledgements, failure_reason
        )
        VALUES (
            p_cluster_id, v_key_id, v_client_id, 'write',
            p_model, 'rejected', v_required, 0,
            'Insufficient online replicas'
        );

        RAISE EXCEPTION
            'Write rejected: required %, available %',
            v_required, v_available;
    END IF;

    SELECT COALESCE(max(version_number), 0) + 1
    INTO v_version
    FROM versions
    WHERE key_id = v_key_id
    FOR UPDATE;

    INSERT INTO versions (
        key_id, version_number, value_data, writer_id
    )
    VALUES (
        v_key_id, v_version, p_value, p_client_name
    )
    RETURNING version_id INTO v_version_id;

    FOR v_replica IN
        SELECT replica_id
        FROM replicas
        WHERE cluster_id = p_cluster_id
          AND status = 'online'
        ORDER BY replica_id
    LOOP
        INSERT INTO replica_records(replica_id, version_id)
        VALUES (v_replica.replica_id, v_version_id)
        ON CONFLICT DO NOTHING;

        UPDATE replicas
        SET last_applied_version = GREATEST(
                last_applied_version, v_version
            ),
            operation_count = operation_count + 1
        WHERE replica_id = v_replica.replica_id;

        v_acknowledged := v_acknowledged + 1;
    END LOOP;

    IF v_acknowledged < v_required THEN
        v_status := 'partial';
    ELSE
        v_status := 'committed';
    END IF;

    -- Offline replicas receive queued updates.
    INSERT INTO replication_queue(replica_id, version_id)
    SELECT r.replica_id, v_version_id
    FROM replicas r
    WHERE r.cluster_id = p_cluster_id
      AND r.status <> 'online'
    ON CONFLICT DO NOTHING;

    INSERT INTO client_observations (
        client_id, key_id, last_written_version
    )
    VALUES (v_client_id, v_key_id, v_version)
    ON CONFLICT (client_id, key_id)
    DO UPDATE SET
        last_written_version = EXCLUDED.last_written_version,
        updated_at = clock_timestamp();

    INSERT INTO operations (
        cluster_id, key_id, client_id, operation,
        consistency, status, required_acknowledgements,
        received_acknowledgements, version_id
    )
    VALUES (
        p_cluster_id, v_key_id, v_client_id, 'write',
        p_model, v_status, v_required,
        v_acknowledged, v_version_id
    );

    IF v_status <> 'committed' THEN
        RAISE EXCEPTION 'Write did not achieve quorum';
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- 13. Read evaluation function
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION read_latest(
    p_cluster_id BIGINT,
    p_key VARCHAR(500),
    p_client_name VARCHAR(100),
    p_model consistency_model
)
RETURNS TABLE (
    object_key VARCHAR(500),
    value_data JSONB,
    version_number BIGINT,
    writer_id VARCHAR(100)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_key_id BIGINT;
    v_client_id BIGINT;
    v_required INTEGER;
    v_available INTEGER;
    v_latest BIGINT;
    v_written BIGINT;
    v_previous_read BIGINT;
BEGIN
    SELECT key_id INTO v_key_id
    FROM data_keys
    WHERE cluster_id = p_cluster_id
      AND data_keys.object_key = p_key;

    IF v_key_id IS NULL THEN
        RETURN;
    END IF;

    SELECT client_id INTO v_client_id
    FROM clients
    WHERE client_name = p_client_name;

    SELECT count(*) INTO v_available
    FROM replicas
    WHERE cluster_id = p_cluster_id
      AND status = 'online';

    SELECT CASE
        WHEN p_model = 'strong' THEN cp.replica_count
        ELSE cp.read_quorum
    END
    INTO v_required
    FROM consistency_policies cp
    WHERE cp.cluster_id = p_cluster_id;

    IF v_available < v_required THEN
        RAISE EXCEPTION 'Read quorum unavailable';
    END IF;

    SELECT max(v.version_number)
    INTO v_latest
    FROM versions v
    WHERE v.key_id = v_key_id
      AND EXISTS (
          SELECT 1
          FROM replica_records rr
          JOIN replicas r ON r.replica_id = rr.replica_id
          WHERE rr.version_id = v.version_id
            AND r.status = 'online'
      );

    IF v_latest IS NULL THEN
        RETURN;
    END IF;

    SELECT COALESCE(last_written_version, 0),
           COALESCE(last_read_version, 0)
    INTO v_written, v_previous_read
    FROM client_observations
    WHERE client_id = v_client_id
      AND key_id = v_key_id;

    IF NOT FOUND THEN
        v_written := 0;
        v_previous_read := 0;
    END IF;

    IF p_model = 'read_your_writes'
       AND v_latest < v_written THEN
        RAISE EXCEPTION 'Read-your-writes guarantee violated';
    END IF;

    IF p_model = 'monotonic_reads'
       AND v_latest < v_previous_read THEN
        RAISE EXCEPTION 'Monotonic reads guarantee violated';
    END IF;

    INSERT INTO client_observations (
        client_id, key_id, last_read_version
    )
    VALUES (
        v_client_id, v_key_id, v_latest
    )
    ON CONFLICT (client_id, key_id)
    DO UPDATE SET
        last_read_version = GREATEST(
            client_observations.last_read_version,
            EXCLUDED.last_read_version
        ),
        updated_at = clock_timestamp();

    RETURN QUERY
    SELECT k.object_key, v.value_data,
           v.version_number, v.writer_id
    FROM versions v
    JOIN data_keys k ON k.key_id = v.key_id
    WHERE v.key_id = v_key_id
      AND v.version_number = v_latest;
END;
$$;

-- ------------------------------------------------------------
-- 14. Replication queue processing
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE process_replication_queue(
    p_cluster_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_item RECORD;
BEGIN
    FOR v_item IN
        SELECT q.queue_id, q.replica_id, q.version_id
        FROM replication_queue q
        JOIN replicas r ON r.replica_id = q.replica_id
        WHERE r.cluster_id = p_cluster_id
          AND r.status = 'online'
          AND q.completed_at IS NULL
        ORDER BY q.scheduled_at, q.queue_id
        FOR UPDATE OF q SKIP LOCKED
    LOOP
        INSERT INTO replica_records(replica_id, version_id)
        VALUES (v_item.replica_id, v_item.version_id)
        ON CONFLICT DO NOTHING;

        UPDATE replicas
        SET operation_count = operation_count + 1,
            last_applied_version = GREATEST(
                last_applied_version,
                (
                    SELECT version_number
                    FROM versions
                    WHERE version_id = v_item.version_id
                )
            )
        WHERE replica_id = v_item.replica_id;

        UPDATE replication_queue
        SET completed_at = clock_timestamp(),
            attempts = attempts + 1,
            last_error = NULL
        WHERE queue_id = v_item.queue_id;
    END LOOP;
END;
$$;

-- ------------------------------------------------------------
-- 15. Causal event eligibility
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION causal_event_ready(
    p_event_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
    SELECT NOT EXISTS (
        SELECT 1
        FROM causal_dependencies d
        JOIN causal_events dependency
          ON dependency.event_id = d.depends_on_event_id
        WHERE d.event_id = p_event_id
          AND dependency.applied = FALSE
    );
$$;

-- ------------------------------------------------------------
-- 16. Operational reporting views
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW replica_lag_report AS
SELECT
    c.cluster_name,
    r.replica_name,
    r.region,
    r.status,
    r.last_applied_version,
    COALESCE(v.latest_version, 0) AS latest_version,
    GREATEST(
        0,
        COALESCE(v.latest_version, 0) - r.last_applied_version
    ) AS lag_versions,
    r.last_heartbeat
FROM replicas r
JOIN clusters c ON c.cluster_id = r.cluster_id
LEFT JOIN LATERAL (
    SELECT max(ver.version_number) AS latest_version
    FROM versions ver
    JOIN data_keys k ON k.key_id = ver.key_id
    WHERE k.cluster_id = r.cluster_id
) v ON TRUE;

CREATE OR REPLACE VIEW cluster_availability_report AS
SELECT
    c.cluster_id,
    c.cluster_name,
    cp.model,
    cp.replica_count,
    cp.read_quorum,
    cp.write_quorum,
    count(r.replica_id) FILTER (
        WHERE r.status = 'online'
    ) AS online_replicas,
    cp.read_quorum + cp.write_quorum > cp.replica_count
        AS quorum_intersection,
    count(r.replica_id) FILTER (
        WHERE r.status = 'online'
    ) >= cp.read_quorum AS reads_available,
    count(r.replica_id) FILTER (
        WHERE r.status = 'online'
    ) >= cp.write_quorum AS writes_available
FROM clusters c
JOIN consistency_policies cp ON cp.cluster_id = c.cluster_id
LEFT JOIN replicas r ON r.cluster_id = c.cluster_id
GROUP BY
    c.cluster_id,
    c.cluster_name,
    cp.model,
    cp.replica_count,
    cp.read_quorum,
    cp.write_quorum;

CREATE OR REPLACE VIEW operation_summary AS
SELECT
    cluster_id,
    operation,
    consistency,
    status,
    count(*) AS operation_count,
    avg(received_acknowledgements::NUMERIC) AS average_acknowledgements
FROM operations
GROUP BY cluster_id, operation, consistency, status;

-- ------------------------------------------------------------
-- 17. Demonstration data
-- ------------------------------------------------------------

INSERT INTO clusters(cluster_name, consistency)
VALUES
    ('payments-cluster', 'eventual'),
    ('inventory-cluster', 'strong');

INSERT INTO replicas (
    cluster_id, replica_name, region, status, last_heartbeat
)
SELECT
    c.cluster_id,
    names.replica_name,
    names.region,
    'online',
    clock_timestamp()
FROM clusters c
CROSS JOIN (
    VALUES
        ('replica-east', 'ap-south-1'),
        ('replica-west', 'ap-south-2'),
        ('replica-central', 'ap-south-3')
) AS names(replica_name, region)
WHERE c.cluster_name = 'payments-cluster';

INSERT INTO replicas (
    cluster_id, replica_name, region, status, last_heartbeat
)
SELECT
    c.cluster_id,
    names.replica_name,
    names.region,
    'online',
    clock_timestamp()
FROM clusters c
CROSS JOIN (
    VALUES
        ('inventory-east', 'ap-south-1'),
        ('inventory-west', 'ap-south-2'),
        ('inventory-central', 'ap-south-3')
) AS names(replica_name, region)
WHERE c.cluster_name = 'inventory-cluster';

INSERT INTO consistency_policies (
    cluster_id,
    model,
    read_quorum,
    write_quorum,
    replica_count,
    require_quorum_intersection
)
SELECT
    cluster_id,
    'eventual',
    2,
    2,
    3,
    TRUE
FROM clusters
WHERE cluster_name = 'payments-cluster';

INSERT INTO consistency_policies (
    cluster_id,
    model,
    read_quorum,
    write_quorum,
    replica_count,
    require_quorum_intersection
)
SELECT
    cluster_id,
    'strong',
    3,
    3,
    3,
    TRUE
FROM clusters
WHERE cluster_name = 'inventory-cluster';

INSERT INTO clients(client_name)
VALUES
    ('payment-service'),
    ('inventory-service'),
    ('reporting-service');

-- ------------------------------------------------------------
-- 18. Demonstrate versioned writes
-- ------------------------------------------------------------

DO $$
DECLARE
    v_cluster BIGINT;
BEGIN
    SELECT cluster_id INTO v_cluster
    FROM clusters
    WHERE cluster_name = 'payments-cluster';

    CALL register_write(
        v_cluster,
        'account:1001',
        '{"balance": 10000, "currency": "INR"}'::jsonb,
        'payment-service',
        'eventual'
    );

    CALL register_write(
        v_cluster,
        'account:1001',
        '{"balance": 8500, "currency": "INR"}'::jsonb,
        'payment-service',
        'eventual'
    );

    CALL register_write(
        v_cluster,
        'account:1002',
        '{"balance": 5000, "currency": "INR"}'::jsonb,
        'payment-service',
        'eventual'
    );
END;
$$;

-- ------------------------------------------------------------
-- 19. Simulate a failed replica
-- ------------------------------------------------------------

UPDATE replicas
SET status = 'offline'
WHERE replica_name = 'replica-central';

DO $$
DECLARE
    v_cluster BIGINT;
BEGIN
    SELECT cluster_id INTO v_cluster
    FROM clusters
    WHERE cluster_name = 'payments-cluster';

    -- Two of three replicas remain online, so the quorum write
    -- can succeed and the offline replica receives queued work.
    CALL register_write(
        v_cluster,
        'account:1001',
        '{"balance": 8000, "currency": "INR"}'::jsonb,
        'payment-service',
        'eventual'
    );
END;
$$;

-- ------------------------------------------------------------
-- 20. Simulate recovery and queue processing
-- ------------------------------------------------------------

UPDATE replicas
SET status = 'online',
    last_heartbeat = clock_timestamp()
WHERE replica_name = 'replica-central';

DO $$
DECLARE
    v_cluster BIGINT;
BEGIN
    SELECT cluster_id INTO v_cluster
    FROM clusters
    WHERE cluster_name = 'payments-cluster';

    CALL process_replication_queue(v_cluster);
END;
$$;

-- ------------------------------------------------------------
-- 21. Causal dependency example
-- ------------------------------------------------------------

INSERT INTO causal_events (
    cluster_id, event_name, event_payload
)
SELECT cluster_id, 'order-created',
       '{"order_id": "ORD-100"}'::jsonb
FROM clusters
WHERE cluster_name = 'payments-cluster';

INSERT INTO causal_events (
    cluster_id, event_name, event_payload
)
SELECT cluster_id, 'payment-authorized',
       '{"order_id": "ORD-100"}'::jsonb
FROM clusters
WHERE cluster_name = 'payments-cluster';

INSERT INTO causal_dependencies (
    event_id,
    depends_on_event_id
)
SELECT child.event_id, parent.event_id
FROM causal_events child
JOIN causal_events parent
  ON parent.cluster_id = child.cluster_id
WHERE child.event_name = 'payment-authorized'
  AND parent.event_name = 'order-created';

UPDATE causal_events
SET applied = TRUE
WHERE event_name = 'order-created';

UPDATE causal_events
SET applied = TRUE
WHERE event_name = 'payment-authorized'
  AND causal_event_ready(event_id);

-- ------------------------------------------------------------
-- 22. Retrieval queries
-- ------------------------------------------------------------

-- Latest logical value for every key.
SELECT DISTINCT ON (k.key_id)
    k.object_key,
    v.value_data,
    v.version_number,
    v.writer_id,
    v.created_at
FROM data_keys k
JOIN versions v ON v.key_id = k.key_id
ORDER BY k.key_id, v.version_number DESC;

-- Replica-specific versions.
SELECT
    r.replica_name,
    k.object_key,
    v.version_number,
    v.value_data
FROM replica_records rr
JOIN replicas r ON r.replica_id = rr.replica_id
JOIN versions v ON v.version_id = rr.version_id
JOIN data_keys k ON k.key_id = v.key_id
ORDER BY r.replica_name, k.object_key, v.version_number;

-- ------------------------------------------------------------
-- 23. Quorum evaluation
-- ------------------------------------------------------------

SELECT *
FROM cluster_availability_report
ORDER BY cluster_name;

SELECT *
FROM evaluate_quorum(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'payments-cluster'
    ),
    'write',
    'eventual'
);

-- ------------------------------------------------------------
-- 24. Read and client-consistency validation
-- ------------------------------------------------------------

SELECT *
FROM read_latest(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'payments-cluster'
    ),
    'account:1001',
    'payment-service',
    'read_your_writes'
);

-- ------------------------------------------------------------
-- 25. Replication and availability reports
-- ------------------------------------------------------------

SELECT *
FROM replica_lag_report
ORDER BY cluster_name, replica_name;

SELECT
    cluster_name,
    count(*) AS replica_count,
    count(*) FILTER (WHERE status = 'online') AS online,
    count(*) FILTER (WHERE status = 'offline') AS offline,
    count(*) FILTER (WHERE status = 'recovering') AS recovering
FROM replicas r
JOIN clusters c ON c.cluster_id = r.cluster_id
GROUP BY cluster_name;

-- ------------------------------------------------------------
-- 26. Operation aggregation
-- ------------------------------------------------------------

SELECT *
FROM operation_summary
ORDER BY cluster_id, operation, status;

SELECT
    c.cluster_name,
    count(o.operation_id) AS total_operations,
    count(*) FILTER (
        WHERE o.status = 'committed'
    ) AS successful_operations,
    count(*) FILTER (
        WHERE o.status = 'rejected'
    ) AS rejected_operations,
    count(*) FILTER (
        WHERE o.status = 'partial'
    ) AS partial_operations
FROM clusters c
LEFT JOIN operations o ON o.cluster_id = c.cluster_id
GROUP BY c.cluster_name;

-- ------------------------------------------------------------
-- 27. Causal readiness validation
-- ------------------------------------------------------------

SELECT
    e.event_name,
    e.applied,
    causal_event_ready(e.event_id) AS dependencies_satisfied
FROM causal_events e
ORDER BY e.event_id;

-- ------------------------------------------------------------
-- 28. Pending replication queue
-- ------------------------------------------------------------

SELECT
    q.queue_id,
    r.replica_name,
    k.object_key,
    v.version_number,
    q.attempts,
    q.scheduled_at,
    q.last_error
FROM replication_queue q
JOIN replicas r ON r.replica_id = q.replica_id
JOIN versions v ON v.version_id = q.version_id
JOIN data_keys k ON k.key_id = v.key_id
WHERE q.completed_at IS NULL
ORDER BY q.scheduled_at;

COMMIT;

-- ============================================================
-- Operational notes:
--
-- 1. PostgreSQL transactions provide local atomicity, not
--    distributed consensus across independent database nodes.
--
-- 2. Quorum intersection is necessary for common quorum-based
--    designs, but not sufficient for linearizability.
--
-- 3. Strong consistency requires a coordination protocol,
--    leader or consensus rules, fencing, and safe failover.
--
-- 4. Version numbers in this demonstration are scoped to a
--    logical key and allocated transactionally.
--
-- 5. A production system must prevent concurrent writers from
--    allocating duplicate versions. Use row locking, a
--    dedicated sequence, or consensus-backed version allocation.
--
-- 6. Replication queue processing uses SKIP LOCKED to allow
--    concurrent workers without claiming the same queue row.
--
-- 7. JSONB values should be validated against application
--    schemas before being accepted.
--
-- 8. Access to procedures, tables, and functions should be
--    restricted through database roles and least privilege.
--
-- 9. Production recovery must also handle tombstones, deletion
--    propagation, snapshots, retention, and split-brain cases.
-- ============================================================

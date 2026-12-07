-- ============================================================
-- FAULT TOLERANCE MANAGEMENT SYSTEM
-- PostgreSQL 15+
--
-- Domain:
-- 1. Replication
-- 2. Redundancy
-- 3. Failure detection
-- 4. Recovery
-- 5. Quorum evaluation
-- 6. Leader promotion
-- 7. Recovery auditing
-- 8. Service health reporting
--
-- All timestamps use TIMESTAMPTZ.
-- Replication sequence numbers provide ordering.
-- Transactions protect state transitions.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS fault_tolerance;

SET search_path TO fault_tolerance, public;

-- ------------------------------------------------------------
-- ENUM TYPES
-- ------------------------------------------------------------

CREATE TYPE node_role AS ENUM (
    'PRIMARY',
    'REPLICA'
);

CREATE TYPE node_state AS ENUM (
    'HEALTHY',
    'SUSPECTED',
    'FAILED',
    'RECOVERING'
);

CREATE TYPE replication_mode AS ENUM (
    'SYNCHRONOUS',
    'ASYNCHRONOUS'
);

CREATE TYPE operation_state AS ENUM (
    'PENDING',
    'COMMITTED',
    'FAILED'
);

CREATE TYPE recovery_state AS ENUM (
    'REQUESTED',
    'IN_PROGRESS',
    'COMPLETED',
    'FAILED'
);

CREATE TYPE health_level AS ENUM (
    'HEALTHY',
    'DEGRADED',
    'UNAVAILABLE'
);

-- ------------------------------------------------------------
-- SERVICE CONFIGURATION
-- ------------------------------------------------------------

CREATE TABLE service_config (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_name VARCHAR(120) NOT NULL UNIQUE,
    replication_factor INTEGER NOT NULL,
    write_quorum INTEGER NOT NULL,
    read_quorum INTEGER NOT NULL,
    replication_mode replication_mode NOT NULL,
    heartbeat_timeout_seconds INTEGER NOT NULL,
    max_replication_lag BIGINT NOT NULL DEFAULT 2,
    require_durable_commit BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_replication_factor
        CHECK (replication_factor >= 1),

    CONSTRAINT valid_write_quorum
        CHECK (
            write_quorum >= 1
            AND write_quorum <= replication_factor
        ),

    CONSTRAINT valid_read_quorum
        CHECK (
            read_quorum >= 1
            AND read_quorum <= replication_factor
        ),

    CONSTRAINT valid_heartbeat_timeout
        CHECK (heartbeat_timeout_seconds > 0),

    CONSTRAINT valid_replication_lag
        CHECK (max_replication_lag >= 0)
);

-- ------------------------------------------------------------
-- DISTRIBUTED NODES
-- ------------------------------------------------------------

CREATE TABLE cluster_nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL REFERENCES service_config(service_id),
    node_name VARCHAR(120) NOT NULL,
    availability_zone VARCHAR(120) NOT NULL,
    role node_role NOT NULL,
    state node_state NOT NULL DEFAULT 'HEALTHY',
    applied_sequence BIGINT NOT NULL DEFAULT 0,
    last_heartbeat TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    failure_count INTEGER NOT NULL DEFAULT 0,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_node_name
        UNIQUE (service_id, node_name),

    CONSTRAINT nonnegative_sequence
        CHECK (applied_sequence >= 0),

    CONSTRAINT nonnegative_failure_count
        CHECK (failure_count >= 0)
);

CREATE UNIQUE INDEX one_healthy_primary_per_service
ON cluster_nodes(service_id)
WHERE role = 'PRIMARY'
AND state = 'HEALTHY';

CREATE INDEX node_health_lookup
ON cluster_nodes(service_id, state, applied_sequence DESC);

CREATE INDEX node_heartbeat_lookup
ON cluster_nodes(state, last_heartbeat);

CREATE INDEX node_zone_lookup
ON cluster_nodes(service_id, availability_zone);

-- ------------------------------------------------------------
-- REPLICATION LOG
-- ------------------------------------------------------------

CREATE TABLE replication_log (
    log_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL REFERENCES service_config(service_id),
    sequence_number BIGINT NOT NULL,
    operation_id UUID NOT NULL,
    record_key VARCHAR(256) NOT NULL,
    record_value JSONB NOT NULL,
    checksum TEXT NOT NULL,
    committed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_service_sequence
        UNIQUE(service_id, sequence_number),

    CONSTRAINT unique_service_operation
        UNIQUE(service_id, operation_id),

    CONSTRAINT positive_sequence
        CHECK (sequence_number > 0)
);

CREATE INDEX replication_log_order
ON replication_log(service_id, sequence_number DESC);

CREATE INDEX replication_log_key
ON replication_log(service_id, record_key);

-- ------------------------------------------------------------
-- REPLICATION ACKNOWLEDGEMENTS
-- ------------------------------------------------------------

CREATE TABLE replication_acknowledgements (
    acknowledgement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    log_id BIGINT NOT NULL REFERENCES replication_log(log_id),
    node_id BIGINT NOT NULL REFERENCES cluster_nodes(node_id),
    acknowledged_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_node_acknowledgement
        UNIQUE(log_id, node_id)
);

CREATE INDEX acknowledgement_log_lookup
ON replication_acknowledgements(log_id);

-- ------------------------------------------------------------
-- NODE DATA
-- ------------------------------------------------------------

CREATE TABLE replicated_data (
    service_id BIGINT NOT NULL REFERENCES service_config(service_id),
    node_id BIGINT NOT NULL REFERENCES cluster_nodes(node_id),
    record_key VARCHAR(256) NOT NULL,
    record_value JSONB NOT NULL,
    sequence_number BIGINT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY(node_id, record_key),

    CONSTRAINT valid_data_sequence
        CHECK (sequence_number >= 0)
);

CREATE INDEX replicated_data_service_key
ON replicated_data(service_id, record_key);

-- ------------------------------------------------------------
-- FAILURE DETECTION
-- ------------------------------------------------------------

CREATE TABLE failure_events (
    failure_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    node_id BIGINT NOT NULL REFERENCES cluster_nodes(node_id),
    failure_type VARCHAR(80) NOT NULL,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ,
    detection_details JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT valid_resolution_time
        CHECK (
            resolved_at IS NULL
            OR resolved_at >= detected_at
        )
);

CREATE INDEX unresolved_failures
ON failure_events(node_id, detected_at DESC)
WHERE resolved_at IS NULL;

-- ------------------------------------------------------------
-- RECOVERY EXECUTIONS
-- ------------------------------------------------------------

CREATE TABLE recovery_jobs (
    recovery_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    node_id BIGINT NOT NULL REFERENCES cluster_nodes(node_id),
    source_node_id BIGINT REFERENCES cluster_nodes(node_id),
    strategy VARCHAR(30) NOT NULL,
    state recovery_state NOT NULL DEFAULT 'REQUESTED',
    starting_sequence BIGINT NOT NULL DEFAULT 0,
    ending_sequence BIGINT,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    error_message TEXT,

    CONSTRAINT valid_recovery_strategy
        CHECK (strategy IN ('SNAPSHOT', 'LOG_REPLAY')),

    CONSTRAINT valid_recovery_sequence
        CHECK (
            ending_sequence IS NULL
            OR ending_sequence >= starting_sequence
        )
);

CREATE INDEX recovery_state_lookup
ON recovery_jobs(state, started_at);

-- ------------------------------------------------------------
-- AUDIT EVENTS
-- ------------------------------------------------------------

CREATE TABLE audit_events (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT REFERENCES service_config(service_id),
    node_id BIGINT REFERENCES cluster_nodes(node_id),
    event_type VARCHAR(100) NOT NULL,
    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX audit_service_timeline
ON audit_events(service_id, occurred_at DESC);

-- ------------------------------------------------------------
-- TRIGGER: AUDIT NODE STATE CHANGES
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION audit_node_state_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.state IS DISTINCT FROM NEW.state
       OR OLD.role IS DISTINCT FROM NEW.role THEN

        INSERT INTO audit_events(
            service_id,
            node_id,
            event_type,
            event_details
        )
        VALUES (
            NEW.service_id,
            NEW.node_id,
            'NODE_CONFIGURATION_CHANGED',
            jsonb_build_object(
                'old_state', OLD.state,
                'new_state', NEW.state,
                'old_role', OLD.role,
                'new_role', NEW.role
            )
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER node_state_audit_trigger
AFTER UPDATE OF state, role ON cluster_nodes
FOR EACH ROW
EXECUTE FUNCTION audit_node_state_change();

-- ------------------------------------------------------------
-- TRIGGER: REJECT INVALID NODE SEQUENCE REGRESSION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_node_sequence()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.applied_sequence < OLD.applied_sequence
       AND NEW.state <> 'RECOVERING' THEN
        RAISE EXCEPTION
            'Sequence regression is not allowed for node %',
            OLD.node_name;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER sequence_validation_trigger
BEFORE UPDATE OF applied_sequence ON cluster_nodes
FOR EACH ROW
EXECUTE FUNCTION validate_node_sequence();

-- ------------------------------------------------------------
-- FUNCTION: CURRENT CLUSTER HEALTH
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION get_service_health(
    p_service_id BIGINT
)
RETURNS health_level
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_total INTEGER;
    v_healthy INTEGER;
    v_required INTEGER;
BEGIN
    SELECT
        replication_factor,
        replication_factor
    INTO v_required, v_total
    FROM service_config
    WHERE service_id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown service ID %', p_service_id;
    END IF;

    SELECT COUNT(*)
    INTO v_healthy
    FROM cluster_nodes
    WHERE service_id = p_service_id
      AND state = 'HEALTHY';

    IF v_healthy = 0 THEN
        RETURN 'UNAVAILABLE';
    END IF;

    IF v_healthy < v_required THEN
        RETURN 'DEGRADED';
    END IF;

    RETURN 'HEALTHY';
END;
$$;

-- ------------------------------------------------------------
-- FUNCTION: WRITE ELIGIBILITY
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_write_quorum(
    p_service_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_required INTEGER;
    v_available INTEGER;
BEGIN
    SELECT write_quorum
    INTO v_required
    FROM service_config
    WHERE service_id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown service ID %', p_service_id;
    END IF;

    SELECT COUNT(*)
    INTO v_available
    FROM cluster_nodes
    WHERE service_id = p_service_id
      AND state = 'HEALTHY';

    RETURN v_available >= v_required;
END;
$$;

-- ------------------------------------------------------------
-- PROCEDURE: RECORD REPLICATION WRITE
--
-- SERIALIZABLE isolation is used by the caller where needed.
-- Row locking serializes sequence allocation for each service.
-- Acknowledgements represent participating replicas.
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE record_replication_write(
    p_service_id BIGINT,
    p_operation_id UUID,
    p_key VARCHAR(256),
    p_value JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_sequence BIGINT;
    v_quorum INTEGER;
    v_mode replication_mode;
    v_primary BIGINT;
    v_primary_sequence BIGINT;
    v_log_id BIGINT;
    v_node RECORD;
    v_acknowledgements INTEGER := 0;
BEGIN
    IF p_key IS NULL OR length(trim(p_key)) = 0 THEN
        RAISE EXCEPTION 'Record key cannot be empty';
    END IF;

    IF p_operation_id IS NULL OR p_value IS NULL THEN
        RAISE EXCEPTION 'Operation ID and value are required';
    END IF;

    SELECT write_quorum, replication_mode
    INTO v_quorum, v_mode
    FROM service_config
    WHERE service_id = p_service_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown service';
    END IF;

    -- Idempotency: an operation is accepted only once.
    IF EXISTS (
        SELECT 1
        FROM replication_log
        WHERE service_id = p_service_id
          AND operation_id = p_operation_id
    ) THEN
        RETURN;
    END IF;

    SELECT node_id, applied_sequence
    INTO v_primary, v_primary_sequence
    FROM cluster_nodes
    WHERE service_id = p_service_id
      AND role = 'PRIMARY'
      AND state = 'HEALTHY'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No healthy primary available';
    END IF;

    IF NOT evaluate_write_quorum(p_service_id) THEN
        RAISE EXCEPTION 'Write quorum unavailable';
    END IF;

    SELECT COALESCE(MAX(sequence_number), 0) + 1
    INTO v_sequence
    FROM replication_log
    WHERE service_id = p_service_id;

    INSERT INTO replication_log(
        service_id,
        sequence_number,
        operation_id,
        record_key,
        record_value,
        checksum
    )
    VALUES (
        p_service_id,
        v_sequence,
        p_operation_id,
        p_key,
        p_value,
        md5(p_value::TEXT)
    )
    RETURNING log_id INTO v_log_id;

    IF v_mode = 'SYNCHRONOUS' THEN

        FOR v_node IN
            SELECT node_id, applied_sequence
            FROM cluster_nodes
            WHERE service_id = p_service_id
              AND state = 'HEALTHY'
            ORDER BY
                CASE WHEN node_id = v_primary
                    THEN 0 ELSE 1 END,
                node_id
            FOR UPDATE
        LOOP
            IF v_node.applied_sequence <> v_sequence - 1 THEN
                CONTINUE;
            END IF;

            INSERT INTO replication_acknowledgements(
                log_id,
                node_id
            )
            VALUES (
                v_log_id,
                v_node.node_id
            );

            INSERT INTO replicated_data(
                service_id,
                node_id,
                record_key,
                record_value,
                sequence_number
            )
            VALUES (
                p_service_id,
                v_node.node_id,
                p_key,
                p_value,
                v_sequence
            )
            ON CONFLICT(node_id, record_key)
            DO UPDATE SET
                record_value = EXCLUDED.record_value,
                sequence_number = EXCLUDED.sequence_number,
                updated_at = NOW();

            UPDATE cluster_nodes
            SET applied_sequence = v_sequence,
                last_heartbeat = NOW()
            WHERE node_id = v_node.node_id;

            v_acknowledgements :=
                v_acknowledgements + 1;
        END LOOP;

        IF v_acknowledgements < v_quorum THEN
            RAISE EXCEPTION
                'Synchronous replication quorum not reached';
        END IF;

        UPDATE replication_log
        SET committed_at = NOW()
        WHERE log_id = v_log_id;

    ELSE
        -- Asynchronous mode acknowledges the primary.
        INSERT INTO replication_acknowledgements(
            log_id,
            node_id
        )
        VALUES (
            v_log_id,
            v_primary
        );

        INSERT INTO replicated_data(
            service_id,
            node_id,
            record_key,
            record_value,
            sequence_number
        )
        VALUES (
            p_service_id,
            v_primary,
            p_key,
            p_value,
            v_sequence
        )
        ON CONFLICT(node_id, record_key)
        DO UPDATE SET
            record_value = EXCLUDED.record_value,
            sequence_number = EXCLUDED.sequence_number,
            updated_at = NOW();

        UPDATE cluster_nodes
        SET applied_sequence = v_sequence,
            last_heartbeat = NOW()
        WHERE node_id = v_primary;

        UPDATE replication_log
        SET committed_at = NOW()
        WHERE log_id = v_log_id;
    END IF;

    INSERT INTO audit_events(
        service_id,
        node_id,
        event_type,
        event_details
    )
    VALUES (
        p_service_id,
        v_primary,
        'REPLICATION_WRITE',
        jsonb_build_object(
            'sequence', v_sequence,
            'key', p_key,
            'acknowledgements', v_acknowledgements,
            'mode', v_mode
        )
    );
END;
$$;

-- ------------------------------------------------------------
-- PROCEDURE: DETECT FAILED NODES
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE detect_failed_nodes(
    p_service_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_timeout INTEGER;
    v_node RECORD;
BEGIN
    SELECT heartbeat_timeout_seconds
    INTO v_timeout
    FROM service_config
    WHERE service_id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown service';
    END IF;

    FOR v_node IN
        SELECT node_id, node_name
        FROM cluster_nodes
        WHERE service_id = p_service_id
          AND state = 'HEALTHY'
          AND last_heartbeat <
              NOW() - make_interval(secs => v_timeout)
        FOR UPDATE
    LOOP
        UPDATE cluster_nodes
        SET state = 'SUSPECTED',
            failure_count = failure_count + 1
        WHERE node_id = v_node.node_id;

        INSERT INTO failure_events(
            node_id,
            failure_type,
            detection_details
        )
        VALUES (
            v_node.node_id,
            'HEARTBEAT_TIMEOUT',
            jsonb_build_object(
                'node_name', v_node.node_name,
                'timeout_seconds', v_timeout
            )
        );
    END LOOP;
END;
$$;

-- ------------------------------------------------------------
-- PROCEDURE: PROMOTE SYNCHRONIZED REPLICA
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE promote_replica(
    p_service_id BIGINT,
    p_candidate_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_latest_sequence BIGINT;
    v_candidate_sequence BIGINT;
    v_candidate_state node_state;
BEGIN
    PERFORM 1
    FROM service_config
    WHERE service_id = p_service_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown service';
    END IF;

    SELECT COALESCE(MAX(sequence_number), 0)
    INTO v_latest_sequence
    FROM replication_log
    WHERE service_id = p_service_id;

    SELECT applied_sequence, state
    INTO v_candidate_sequence, v_candidate_state
    FROM cluster_nodes
    WHERE node_id = p_candidate_id
      AND service_id = p_service_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown promotion candidate';
    END IF;

    IF v_candidate_state <> 'HEALTHY' THEN
        RAISE EXCEPTION 'Candidate is not healthy';
    END IF;

    IF v_candidate_sequence <> v_latest_sequence THEN
        RAISE EXCEPTION
            'Candidate is behind committed sequence';
    END IF;

    UPDATE cluster_nodes
    SET role = 'REPLICA'
    WHERE service_id = p_service_id
      AND role = 'PRIMARY';

    UPDATE cluster_nodes
    SET role = 'PRIMARY'
    WHERE node_id = p_candidate_id;

    INSERT INTO audit_events(
        service_id,
        node_id,
        event_type,
        event_details
    )
    VALUES (
        p_service_id,
        p_candidate_id,
        'PRIMARY_PROMOTED',
        jsonb_build_object(
            'sequence', v_candidate_sequence
        )
    );
END;
$$;

-- ------------------------------------------------------------
-- PROCEDURE: RECOVER A FAILED NODE
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE recover_node(
    p_node_id BIGINT,
    p_source_node_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_service_id BIGINT;
    v_target_sequence BIGINT;
    v_source_sequence BIGINT;
    v_state node_state;
    v_recovery_id BIGINT;
BEGIN
    SELECT service_id, applied_sequence, state
    INTO v_service_id, v_target_sequence, v_state
    FROM cluster_nodes
    WHERE node_id = p_node_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown recovery target';
    END IF;

    IF v_state NOT IN ('FAILED', 'SUSPECTED') THEN
        RAISE EXCEPTION 'Invalid recovery state';
    END IF;

    SELECT applied_sequence
    INTO v_source_sequence
    FROM cluster_nodes
    WHERE node_id = p_source_node_id
      AND service_id = v_service_id
      AND state = 'HEALTHY'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Recovery source unavailable';
    END IF;

    IF p_node_id = p_source_node_id THEN
        RAISE EXCEPTION 'Recovery source cannot equal target';
    END IF;

    INSERT INTO recovery_jobs(
        node_id,
        source_node_id,
        strategy,
        state,
        starting_sequence,
        started_at
    )
    VALUES (
        p_node_id,
        p_source_node_id,
        'SNAPSHOT',
        'IN_PROGRESS',
        v_target_sequence,
        NOW()
    )
    RETURNING recovery_id INTO v_recovery_id;

    UPDATE cluster_nodes
    SET state = 'RECOVERING'
    WHERE node_id = p_node_id;

    -- Replace the target's data with a consistent source snapshot.
    DELETE FROM replicated_data
    WHERE node_id = p_node_id;

    INSERT INTO replicated_data(
        service_id,
        node_id,
        record_key,
        record_value,
        sequence_number
    )
    SELECT
        service_id,
        p_node_id,
        record_key,
        record_value,
        sequence_number
    FROM replicated_data
    WHERE node_id = p_source_node_id;

    UPDATE cluster_nodes
    SET applied_sequence = v_source_sequence,
        last_heartbeat = NOW(),
        state = 'HEALTHY'
    WHERE node_id = p_node_id;

    UPDATE recovery_jobs
    SET state = 'COMPLETED',
        ending_sequence = v_source_sequence,
        completed_at = NOW()
    WHERE recovery_id = v_recovery_id;

    UPDATE failure_events
    SET resolved_at = NOW()
    WHERE node_id = p_node_id
      AND resolved_at IS NULL;

    INSERT INTO audit_events(
        service_id,
        node_id,
        event_type,
        event_details
    )
    VALUES (
        v_service_id,
        p_node_id,
        'NODE_RECOVERED',
        jsonb_build_object(
            'source_node_id', p_source_node_id,
            'recovery_id', v_recovery_id,
            'sequence', v_source_sequence
        )
    );
END;
$$;

-- ------------------------------------------------------------
-- VIEW: CLUSTER HEALTH
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW cluster_health_report AS
SELECT
    s.service_id,
    s.service_name,
    s.replication_factor,
    s.write_quorum,
    s.replication_mode,
    COUNT(n.node_id) AS total_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'HEALTHY'
    ) AS healthy_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'FAILED'
    ) AS failed_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'SUSPECTED'
    ) AS suspected_nodes,
    MAX(n.applied_sequence) AS highest_sequence,
    MIN(n.applied_sequence) FILTER (
        WHERE n.state = 'HEALTHY'
    ) AS lowest_healthy_sequence,
    get_service_health(s.service_id) AS health
FROM service_config s
LEFT JOIN cluster_nodes n
    ON n.service_id = s.service_id
GROUP BY
    s.service_id,
    s.service_name,
    s.replication_factor,
    s.write_quorum,
    s.replication_mode;

-- ------------------------------------------------------------
-- VIEW: REPLICATION LAG
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW replication_lag_report AS
SELECT
    n.node_id,
    n.node_name,
    n.service_id,
    n.role,
    n.state,
    n.applied_sequence,
    COALESCE(
        latest.sequence_number,
        0
    ) AS latest_sequence,
    COALESCE(
        latest.sequence_number,
        0
    ) - n.applied_sequence AS replication_lag
FROM cluster_nodes n
LEFT JOIN LATERAL (
    SELECT MAX(sequence_number) AS sequence_number
    FROM replication_log l
    WHERE l.service_id = n.service_id
) latest ON TRUE;

-- ------------------------------------------------------------
-- VIEW: FAILURE AND RECOVERY SUMMARY
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW recovery_summary AS
SELECT
    n.node_name,
    n.state AS current_state,
    COUNT(f.failure_id) AS failure_events,
    COUNT(r.recovery_id) AS recovery_attempts,
    COUNT(r.recovery_id) FILTER (
        WHERE r.state = 'COMPLETED'
    ) AS successful_recoveries,
    MAX(r.completed_at) AS last_recovery
FROM cluster_nodes n
LEFT JOIN failure_events f
    ON f.node_id = n.node_id
LEFT JOIN recovery_jobs r
    ON r.node_id = n.node_id
GROUP BY
    n.node_id,
    n.node_name,
    n.state;

-- ------------------------------------------------------------
-- SAMPLE DATA
-- ------------------------------------------------------------

INSERT INTO service_config(
    service_name,
    replication_factor,
    write_quorum,
    read_quorum,
    replication_mode,
    heartbeat_timeout_seconds,
    max_replication_lag
)
VALUES
(
    'payment-service',
    3,
    2,
    2,
    'SYNCHRONOUS',
    30,
    0
),
(
    'inventory-service',
    3,
    1,
    1,
    'ASYNCHRONOUS',
    15,
    2
);

INSERT INTO cluster_nodes(
    service_id,
    node_name,
    availability_zone,
    role
)
SELECT
    service_id,
    node_name,
    zone,
    role::node_role
FROM service_config
CROSS JOIN (
    VALUES
        ('node-a', 'zone-a', 'PRIMARY'),
        ('node-b', 'zone-b', 'REPLICA'),
        ('node-c', 'zone-c', 'REPLICA')
) AS nodes(node_name, zone, role);

-- ------------------------------------------------------------
-- TRANSACTION: SYNCHRONOUS REPLICATION
-- ------------------------------------------------------------

DO $$
DECLARE
    v_service_id BIGINT;
BEGIN
    SELECT service_id
    INTO v_service_id
    FROM service_config
    WHERE service_name = 'payment-service';

    CALL record_replication_write(
        v_service_id,
        '11111111-1111-4111-8111-111111111111',
        'account:1001',
        '{"balance":5000,"currency":"INR"}'::JSONB
    );

    CALL record_replication_write(
        v_service_id,
        '22222222-2222-4222-8222-222222222222',
        'account:1001',
        '{"balance":4500,"currency":"INR"}'::JSONB
    );
END;
$$;

-- ------------------------------------------------------------
-- TRANSACTION: ASYNCHRONOUS REPLICATION
-- ------------------------------------------------------------

DO $$
DECLARE
    v_service_id BIGINT;
BEGIN
    SELECT service_id
    INTO v_service_id
    FROM service_config
    WHERE service_name = 'inventory-service';

    CALL record_replication_write(
        v_service_id,
        '33333333-3333-4333-8333-333333333333',
        'product:1001',
        '{"quantity":250}'::JSONB
    );
END;
$$;

-- ------------------------------------------------------------
-- SIMULATED FAILURE
-- ------------------------------------------------------------

DO $$
DECLARE
    v_node_id BIGINT;
BEGIN
    SELECT node_id
    INTO v_node_id
    FROM cluster_nodes
    WHERE node_name = 'node-c'
      AND service_id = (
          SELECT service_id
          FROM service_config
          WHERE service_name = 'payment-service'
      );

    UPDATE cluster_nodes
    SET state = 'FAILED',
        failure_count = failure_count + 1
    WHERE node_id = v_node_id;

    INSERT INTO failure_events(
        node_id,
        failure_type,
        detection_details
    )
    VALUES (
        v_node_id,
        'HARDWARE_FAILURE',
        '{"component":"storage","severity":"high"}'::JSONB
    );
END;
$$;

-- ------------------------------------------------------------
-- QUORUM VALIDATION
-- ------------------------------------------------------------

SELECT
    service_name,
    evaluate_write_quorum(service_id) AS write_available,
    get_service_health(service_id) AS health
FROM service_config;

-- ------------------------------------------------------------
-- RECOVERY
-- ------------------------------------------------------------

DO $$
DECLARE
    v_target BIGINT;
    v_source BIGINT;
    v_service BIGINT;
BEGIN
    SELECT service_id
    INTO v_service
    FROM service_config
    WHERE service_name = 'payment-service';

    SELECT node_id
    INTO v_target
    FROM cluster_nodes
    WHERE service_id = v_service
      AND node_name = 'node-c';

    SELECT node_id
    INTO v_source
    FROM cluster_nodes
    WHERE service_id = v_service
      AND node_name = 'node-b';

    CALL recover_node(v_target, v_source);
END;
$$;

-- ------------------------------------------------------------
-- FAILURE DETECTION
-- ------------------------------------------------------------

CALL detect_failed_nodes(
    (
        SELECT service_id
        FROM service_config
        WHERE service_name = 'inventory-service'
    )
);

-- ------------------------------------------------------------
-- REPLICATION REPORTING
-- ------------------------------------------------------------

SELECT *
FROM cluster_health_report
ORDER BY service_name;

SELECT *
FROM replication_lag_report
ORDER BY service_id, node_name;

SELECT *
FROM recovery_summary
ORDER BY node_name;

-- ------------------------------------------------------------
-- REPLICATION LOG RETRIEVAL
-- ------------------------------------------------------------

SELECT
    s.service_name,
    l.sequence_number,
    l.operation_id,
    l.record_key,
    l.record_value,
    l.committed_at
FROM replication_log l
JOIN service_config s
    ON s.service_id = l.service_id
ORDER BY
    s.service_name,
    l.sequence_number;

-- ------------------------------------------------------------
-- ACKNOWLEDGEMENT AGGREGATION
-- ------------------------------------------------------------

SELECT
    l.sequence_number,
    l.record_key,
    COUNT(a.acknowledgement_id) AS acknowledgement_count
FROM replication_log l
LEFT JOIN replication_acknowledgements a
    ON a.log_id = l.log_id
GROUP BY
    l.log_id,
    l.sequence_number,
    l.record_key
ORDER BY l.sequence_number;

-- ------------------------------------------------------------
-- FAILURE REPORT
-- ------------------------------------------------------------

SELECT
    n.node_name,
    f.failure_type,
    f.detected_at,
    f.resolved_at,
    CASE
        WHEN f.resolved_at IS NULL THEN 'UNRESOLVED'
        ELSE 'RESOLVED'
    END AS failure_status
FROM failure_events f
JOIN cluster_nodes n
    ON n.node_id = f.node_id
ORDER BY f.detected_at DESC;

-- ------------------------------------------------------------
-- AUDIT REPORT
-- ------------------------------------------------------------

SELECT
    event_type,
    resource,
    event_details,
    occurred_at
FROM (
    SELECT
        event_type,
        COALESCE(node_id::TEXT, 'SERVICE') AS resource,
        event_details,
        occurred_at
    FROM audit_events
) events
ORDER BY occurred_at DESC;

-- ------------------------------------------------------------
-- CTE: REPLICA CONSISTENCY ANALYSIS
-- ------------------------------------------------------------

WITH service_maximum AS (
    SELECT
        service_id,
        MAX(sequence_number) AS latest_sequence
    FROM replication_log
    GROUP BY service_id
),
replica_status AS (
    SELECT
        n.node_id,
        n.node_name,
        n.service_id,
        n.state,
        n.applied_sequence,
        COALESCE(m.latest_sequence, 0) AS latest_sequence
    FROM cluster_nodes n
    LEFT JOIN service_maximum m
        ON m.service_id = n.service_id
)
SELECT
    node_name,
    state,
    applied_sequence,
    latest_sequence,
    latest_sequence - applied_sequence AS lag,
    CASE
        WHEN state <> 'HEALTHY' THEN 'UNAVAILABLE'
        WHEN applied_sequence = latest_sequence THEN 'CONSISTENT'
        ELSE 'BEHIND'
    END AS consistency_status
FROM replica_status
ORDER BY service_id, node_name;

-- ------------------------------------------------------------
-- TRANSACTION ROLLBACK EXAMPLE
--
-- Demonstrates that an invalid write cannot leave a partial
-- replication record.
-- ------------------------------------------------------------

DO $$
DECLARE
    v_service_id BIGINT;
BEGIN
    SELECT service_id
    INTO v_service_id
    FROM service_config
    WHERE service_name = 'payment-service';

    BEGIN
        CALL record_replication_write(
            v_service_id,
            '44444444-4444-4444-8444-444444444444',
            '',
            '{"value":1}'::JSONB
        );
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Expected rejected transaction: %', SQLERRM;
    END;
END;
$$;

-- ------------------------------------------------------------
-- OPERATIONAL NOTES
--
-- 1. The service_config row lock serializes sequence allocation.
-- 2. Synchronous acknowledgements are recorded in the same
--    transaction as replicated data.
-- 3. Asynchronous mode acknowledges the primary only.
-- 4. Recovery uses a transactionally consistent database
--    snapshot of a healthy source.
-- 5. Production leader election requires distributed fencing
--    or consensus to prevent split-brain.
-- 6. Database roles and GRANT/REVOKE permissions must restrict
--    execution of recovery and promotion procedures.
-- ------------------------------------------------------------

COMMIT;

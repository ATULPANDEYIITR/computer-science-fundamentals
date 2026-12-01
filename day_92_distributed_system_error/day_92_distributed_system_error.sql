-- Distributed Systems Introduction
-- PostgreSQL 15+
-- Demonstrates node management, communication, failure detection,
-- replication, delivery attempts, and consistency evaluation.

BEGIN;

CREATE SCHEMA IF NOT EXISTS distributed_systems;

SET search_path TO distributed_systems, public;

-- ------------------------------------------------------------
-- 1. Domain types
-- ------------------------------------------------------------

CREATE TYPE node_state AS ENUM (
    'ACTIVE',
    'SUSPECTED',
    'FAILED',
    'RECOVERING'
);

CREATE TYPE message_state AS ENUM (
    'PENDING',
    'DELIVERED',
    'FAILED',
    'DEAD_LETTER'
);

CREATE TYPE consistency_level AS ENUM (
    'ONE',
    'QUORUM',
    'ALL'
);

CREATE TYPE operation_state AS ENUM (
    'PENDING',
    'COMMITTED',
    'REJECTED'
);

-- ------------------------------------------------------------
-- 2. Nodes and cluster configuration
-- ------------------------------------------------------------

CREATE TABLE clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_name VARCHAR(100) NOT NULL UNIQUE,
    replication_factor INTEGER NOT NULL DEFAULT 3,
    heartbeat_timeout_seconds INTEGER NOT NULL DEFAULT 10,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT positive_replication_factor
        CHECK (replication_factor > 0),

    CONSTRAINT positive_heartbeat_timeout
        CHECK (heartbeat_timeout_seconds > 0)
);

CREATE TABLE nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),
    node_name VARCHAR(100) NOT NULL,
    network_address INET NOT NULL,
    service_port INTEGER NOT NULL,
    state node_state NOT NULL DEFAULT 'ACTIVE',
    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_heartbeat_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT unique_node_name
        UNIQUE (cluster_id, node_name),

    CONSTRAINT unique_node_endpoint
        UNIQUE (cluster_id, network_address, service_port),

    CONSTRAINT valid_service_port
        CHECK (service_port BETWEEN 1 AND 65535),

    CONSTRAINT valid_metadata
        CHECK (jsonb_typeof(metadata) = 'object')
);

CREATE INDEX idx_nodes_cluster_state
    ON nodes(cluster_id, state);

CREATE INDEX idx_nodes_heartbeat
    ON nodes(last_heartbeat_at);

-- ------------------------------------------------------------
-- 3. Distributed messages
-- ------------------------------------------------------------

CREATE TABLE messages (
    message_id UUID PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),
    sender_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    receiver_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    payload JSONB NOT NULL,
    payload_size_bytes INTEGER NOT NULL,
    state message_state NOT NULL DEFAULT 'PENDING',
    attempt_count INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 3,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    delivered_at TIMESTAMPTZ,
    error_message TEXT,

    CONSTRAINT positive_payload_size
        CHECK (
            payload_size_bytes BETWEEN 1 AND 65536
        ),

    CONSTRAINT valid_attempt_count
        CHECK (
            attempt_count >= 0
            AND max_attempts >= 0
        ),

    CONSTRAINT different_message_endpoints
        CHECK (sender_node_id <> receiver_node_id),

    CONSTRAINT valid_payload
        CHECK (jsonb_typeof(payload) = 'object'),

    CONSTRAINT valid_delivery_timestamp
        CHECK (
            (state = 'DELIVERED' AND delivered_at IS NOT NULL)
            OR
            (state <> 'DELIVERED' AND delivered_at IS NULL)
        )
);

CREATE INDEX idx_messages_pending
    ON messages(created_at)
    WHERE state = 'PENDING';

CREATE INDEX idx_messages_receiver
    ON messages(receiver_node_id, created_at DESC);

CREATE INDEX idx_messages_cluster_state
    ON messages(cluster_id, state);

-- ------------------------------------------------------------
-- 4. Delivery attempts
-- ------------------------------------------------------------

CREATE TABLE message_deliveries (
    delivery_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    message_id UUID NOT NULL
        REFERENCES messages(message_id) ON DELETE CASCADE,
    attempt_number INTEGER NOT NULL,
    destination_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    successful BOOLEAN NOT NULL DEFAULT FALSE,
    error_message TEXT,
    attempted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_message_attempt
        UNIQUE (message_id, attempt_number),

    CONSTRAINT positive_attempt_number
        CHECK (attempt_number > 0)
);

CREATE INDEX idx_deliveries_message
    ON message_deliveries(message_id, attempted_at DESC);

-- ------------------------------------------------------------
-- 5. Idempotency and processed-message tracking
-- ------------------------------------------------------------

CREATE TABLE processed_messages (
    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    message_id UUID NOT NULL
        REFERENCES messages(message_id),
    processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processing_result JSONB NOT NULL DEFAULT '{}'::JSONB,

    PRIMARY KEY (node_id, message_id)
);

CREATE INDEX idx_processed_timestamp
    ON processed_messages(processed_at DESC);

-- ------------------------------------------------------------
-- 6. Heartbeat history and failure detection
-- ------------------------------------------------------------

CREATE TABLE heartbeat_events (
    heartbeat_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    latency_ms INTEGER,
    healthy BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT valid_latency
        CHECK (latency_ms IS NULL OR latency_ms >= 0)
);

CREATE INDEX idx_heartbeat_node_time
    ON heartbeat_events(node_id, received_at DESC);

CREATE TABLE node_state_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    previous_state node_state,
    new_state node_state NOT NULL,
    reason TEXT NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- 7. Replicated key-value storage
-- ------------------------------------------------------------

CREATE TABLE distributed_records (
    record_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),
    record_key VARCHAR(256) NOT NULL,
    record_value JSONB NOT NULL,
    record_version BIGINT NOT NULL,
    checksum TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_record_version
        UNIQUE (cluster_id, record_key, record_version),

    CONSTRAINT positive_record_version
        CHECK (record_version > 0),

    CONSTRAINT nonempty_record_key
        CHECK (length(record_key) > 0)
);

CREATE INDEX idx_records_latest
    ON distributed_records(
        cluster_id,
        record_key,
        record_version DESC
    );

CREATE TABLE record_replicas (
    replica_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    record_id BIGINT NOT NULL
        REFERENCES distributed_records(record_id) ON DELETE CASCADE,
    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    replica_state VARCHAR(20) NOT NULL DEFAULT 'CURRENT',
    replicated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_replica_state
        CHECK (
            replica_state IN (
                'CURRENT',
                'STALE',
                'REPAIRING',
                'FAILED'
            )
        ),

    CONSTRAINT unique_record_replica
        UNIQUE (record_id, node_id)
);

CREATE INDEX idx_replicas_node_state
    ON record_replicas(node_id, replica_state);

-- ------------------------------------------------------------
-- 8. Write consistency and transaction tracking
-- ------------------------------------------------------------

CREATE TABLE write_operations (
    operation_id UUID PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),
    record_key VARCHAR(256) NOT NULL,
    requested_consistency consistency_level NOT NULL,
    replication_factor INTEGER NOT NULL,
    required_acknowledgements INTEGER NOT NULL,
    received_acknowledgements INTEGER NOT NULL DEFAULT 0,
    state operation_state NOT NULL DEFAULT 'PENDING',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_operation_counts
        CHECK (
            replication_factor > 0
            AND required_acknowledgements > 0
            AND required_acknowledgements <= replication_factor
            AND received_acknowledgements >= 0
            AND received_acknowledgements <= replication_factor
        ),

    CONSTRAINT valid_operation_completion
        CHECK (
            (state = 'PENDING' AND completed_at IS NULL)
            OR
            (state <> 'PENDING' AND completed_at IS NOT NULL)
        )
);

CREATE TABLE write_acknowledgements (
    acknowledgement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    operation_id UUID NOT NULL
        REFERENCES write_operations(operation_id) ON DELETE CASCADE,
    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),
    acknowledged_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_operation_ack
        UNIQUE (operation_id, node_id)
);

-- ------------------------------------------------------------
-- 9. Auditing
-- ------------------------------------------------------------

CREATE TABLE system_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),
    event_type VARCHAR(80) NOT NULL,
    entity_type VARCHAR(80) NOT NULL,
    entity_identifier TEXT NOT NULL,
    details JSONB NOT NULL DEFAULT '{}'::JSONB,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_cluster_time
    ON system_audit(cluster_id, occurred_at DESC);

-- ------------------------------------------------------------
-- 10. State-transition trigger
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION log_node_state_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.state IS DISTINCT FROM NEW.state THEN
        INSERT INTO node_state_events (
            node_id,
            previous_state,
            new_state,
            reason
        )
        VALUES (
            NEW.node_id,
            OLD.state,
            NEW.state,
            'Node state transition'
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_node_state_change
AFTER UPDATE OF state ON nodes
FOR EACH ROW
EXECUTE FUNCTION log_node_state_change();

-- ------------------------------------------------------------
-- 11. Heartbeat registration
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION register_heartbeat(
    p_node_id BIGINT,
    p_latency_ms INTEGER DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    current_node_state node_state;
BEGIN
    IF p_latency_ms IS NOT NULL AND p_latency_ms < 0 THEN
        RAISE EXCEPTION 'Heartbeat latency cannot be negative';
    END IF;

    SELECT state
    INTO current_node_state
    FROM nodes
    WHERE node_id = p_node_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown node: %', p_node_id;
    END IF;

    IF current_node_state = 'FAILED' THEN
        RAISE EXCEPTION 'Failed node must be recovered explicitly';
    END IF;

    UPDATE nodes
    SET last_heartbeat_at = NOW(),
        state = 'ACTIVE'
    WHERE node_id = p_node_id;

    INSERT INTO heartbeat_events (
        node_id,
        latency_ms,
        healthy
    )
    VALUES (
        p_node_id,
        p_latency_ms,
        TRUE
    );
END;
$$;

-- ------------------------------------------------------------
-- 12. Timeout-based failure detection
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION detect_failed_nodes(
    p_cluster_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    changed_count INTEGER;
BEGIN
    UPDATE nodes n
    SET state = 'SUSPECTED'
    FROM clusters c
    WHERE n.cluster_id = p_cluster_id
      AND n.cluster_id = c.cluster_id
      AND n.state = 'ACTIVE'
      AND n.last_heartbeat_at <
          NOW() - MAKE_INTERVAL(
              secs => c.heartbeat_timeout_seconds
          );

    GET DIAGNOSTICS changed_count = ROW_COUNT;

    RETURN changed_count;
END;
$$;

-- ------------------------------------------------------------
-- 13. Message publishing
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION publish_message(
    p_message_id UUID,
    p_cluster_id BIGINT,
    p_sender BIGINT,
    p_receiver BIGINT,
    p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    sender_state node_state;
    receiver_state node_state;
    payload_size INTEGER;
BEGIN
    IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
        RAISE EXCEPTION 'Message payload must be a JSON object';
    END IF;

    payload_size := octet_length(p_payload::TEXT);

    IF payload_size > 65536 THEN
        RAISE EXCEPTION 'Payload exceeds 64 KB';
    END IF;

    IF p_sender = p_receiver THEN
        RAISE EXCEPTION 'Sender and receiver must differ';
    END IF;

    SELECT state INTO sender_state
    FROM nodes
    WHERE node_id = p_sender
      AND cluster_id = p_cluster_id;

    IF NOT FOUND OR sender_state <> 'ACTIVE' THEN
        RAISE EXCEPTION 'Sender is unavailable';
    END IF;

    SELECT state INTO receiver_state
    FROM nodes
    WHERE node_id = p_receiver
      AND cluster_id = p_cluster_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Receiver does not belong to cluster';
    END IF;

    INSERT INTO messages (
        message_id,
        cluster_id,
        sender_node_id,
        receiver_node_id,
        payload,
        payload_size_bytes
    )
    VALUES (
        p_message_id,
        p_cluster_id,
        p_sender,
        p_receiver,
        p_payload,
        payload_size
    );

    INSERT INTO system_audit (
        cluster_id,
        event_type,
        entity_type,
        entity_identifier,
        details
    )
    VALUES (
        p_cluster_id,
        'MESSAGE_PUBLISHED',
        'MESSAGE',
        p_message_id::TEXT,
        jsonb_build_object(
            'sender', p_sender,
            'receiver', p_receiver
        )
    );

    RETURN p_message_id;
END;
$$;

-- ------------------------------------------------------------
-- 14. Message delivery with idempotency
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION deliver_message(
    p_message_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    message_row messages%ROWTYPE;
    receiver_state node_state;
    next_attempt INTEGER;
BEGIN
    SELECT *
    INTO message_row
    FROM messages
    WHERE message_id = p_message_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Message not found';
    END IF;

    IF message_row.state = 'DELIVERED' THEN
        RETURN TRUE;
    END IF;

    IF message_row.state IN ('FAILED', 'DEAD_LETTER') THEN
        RETURN FALSE;
    END IF;

    next_attempt := message_row.attempt_count + 1;

    SELECT state
    INTO receiver_state
    FROM nodes
    WHERE node_id = message_row.receiver_node_id
    FOR UPDATE;

    IF receiver_state IS DISTINCT FROM 'ACTIVE' THEN
        UPDATE messages
        SET attempt_count = next_attempt,
            state = CASE
                WHEN next_attempt > max_attempts
                    THEN 'DEAD_LETTER'::message_state
                ELSE 'PENDING'::message_state
            END,
            error_message = 'Destination node unavailable'
        WHERE message_id = p_message_id;

        INSERT INTO message_deliveries (
            message_id,
            attempt_number,
            destination_node_id,
            successful,
            error_message
        )
        VALUES (
            p_message_id,
            next_attempt,
            message_row.receiver_node_id,
            FALSE,
            'Destination node unavailable'
        );

        RETURN FALSE;
    END IF;

    -- A unique key prevents repeated business processing.
    INSERT INTO processed_messages (
        node_id,
        message_id,
        processing_result
    )
    VALUES (
        message_row.receiver_node_id,
        p_message_id,
        jsonb_build_object('status', 'PROCESSED')
    )
    ON CONFLICT (node_id, message_id) DO NOTHING;

    UPDATE messages
    SET state = 'DELIVERED',
        attempt_count = next_attempt,
        delivered_at = NOW(),
        error_message = NULL
    WHERE message_id = p_message_id;

    INSERT INTO message_deliveries (
        message_id,
        attempt_number,
        destination_node_id,
        successful
    )
    VALUES (
        p_message_id,
        next_attempt,
        message_row.receiver_node_id,
        TRUE
    );

    RETURN TRUE;
END;
$$;

-- ------------------------------------------------------------
-- 15. Consistency evaluation
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION required_acknowledgements(
    p_level consistency_level,
    p_replication_factor INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_replication_factor < 1 THEN
        RAISE EXCEPTION 'Replication factor must be positive';
    END IF;

    RETURN CASE p_level
        WHEN 'ONE' THEN 1
        WHEN 'QUORUM' THEN p_replication_factor / 2 + 1
        WHEN 'ALL' THEN p_replication_factor
    END;
END;
$$;

-- ------------------------------------------------------------
-- 16. Transactional replicated write
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION write_replicated_record(
    p_operation_id UUID,
    p_cluster_id BIGINT,
    p_key VARCHAR(256),
    p_value JSONB,
    p_level consistency_level
)
RETURNS operation_state
LANGUAGE plpgsql
AS $$
DECLARE
    factor INTEGER;
    required_count INTEGER;
    active_count INTEGER;
    acknowledged_count INTEGER;
    current_version BIGINT;
    new_record_id BIGINT;
    current_state operation_state;
    selected_node RECORD;
BEGIN
    IF p_key IS NULL OR length(p_key) = 0 THEN
        RAISE EXCEPTION 'Record key is required';
    END IF;

    IF p_value IS NULL THEN
        RAISE EXCEPTION 'Record value is required';
    END IF;

    SELECT replication_factor
    INTO factor
    FROM clusters
    WHERE cluster_id = p_cluster_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cluster does not exist';
    END IF;

    factor := LEAST(
        factor,
        (
            SELECT COUNT(*)::INTEGER
            FROM nodes
            WHERE cluster_id = p_cluster_id
        )
    );

    IF factor = 0 THEN
        RAISE EXCEPTION 'Cluster has no registered nodes';
    END IF;

    required_count := required_acknowledgements(
        p_level,
        factor
    );

    SELECT COUNT(*)::INTEGER
    INTO active_count
    FROM nodes
    WHERE cluster_id = p_cluster_id
      AND state = 'ACTIVE';

    -- The write is rejected before any replica is modified.
    IF active_count < required_count THEN
        INSERT INTO write_operations (
            operation_id,
            cluster_id,
            record_key,
            requested_consistency,
            replication_factor,
            required_acknowledgements,
            received_acknowledgements,
            state,
            completed_at
        )
        VALUES (
            p_operation_id,
            p_cluster_id,
            p_key,
            p_level,
            factor,
            required_count,
            0,
            'REJECTED',
            NOW()
        );

        RETURN 'REJECTED';
    END IF;

    INSERT INTO write_operations (
        operation_id,
        cluster_id,
        record_key,
        requested_consistency,
        replication_factor,
        required_acknowledgements,
        received_acknowledgements,
        state
    )
    VALUES (
        p_operation_id,
        p_cluster_id,
        p_key,
        p_level,
        factor,
        required_count,
        0,
        'PENDING'
    );

    -- This example uses a database sequence-like version based on
    -- the latest committed record version for the specified key.
    SELECT COALESCE(MAX(record_version), 0) + 1
    INTO current_version
    FROM distributed_records
    WHERE cluster_id = p_cluster_id
      AND record_key = p_key;

    INSERT INTO distributed_records (
        cluster_id,
        record_key,
        record_value,
        record_version,
        checksum
    )
    VALUES (
        p_cluster_id,
        p_key,
        p_value,
        current_version,
        md5(p_value::TEXT)
    )
    RETURNING record_id INTO new_record_id;

    acknowledged_count := 0;

    -- Deterministic ordering is used for this demonstration.
    FOR selected_node IN
        SELECT node_id
        FROM nodes
        WHERE cluster_id = p_cluster_id
          AND state = 'ACTIVE'
        ORDER BY md5(p_key || ':' || node_id::TEXT)
        LIMIT factor
        FOR UPDATE
    LOOP
        INSERT INTO record_replicas (
            record_id,
            node_id,
            replica_state
        )
        VALUES (
            new_record_id,
            selected_node.node_id,
            'CURRENT'
        );

        INSERT INTO write_acknowledgements (
            operation_id,
            node_id
        )
        VALUES (
            p_operation_id,
            selected_node.node_id
        );

        acknowledged_count := acknowledged_count + 1;
    END LOOP;

    current_state := CASE
        WHEN acknowledged_count >= required_count
            THEN 'COMMITTED'::operation_state
        ELSE 'REJECTED'::operation_state
    END;

    UPDATE write_operations
    SET received_acknowledgements = acknowledged_count,
        state = current_state,
        completed_at = NOW()
    WHERE operation_id = p_operation_id;

    RETURN current_state;
END;
$$;

-- ------------------------------------------------------------
-- 17. Replica repair
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION repair_stale_replicas(
    p_cluster_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    repair_count INTEGER;
BEGIN
    WITH latest_records AS (
        SELECT DISTINCT ON (record_key)
            record_id,
            cluster_id,
            record_key
        FROM distributed_records
        WHERE cluster_id = p_cluster_id
        ORDER BY record_key, record_version DESC
    ),
    active_nodes AS (
        SELECT node_id
        FROM nodes
        WHERE cluster_id = p_cluster_id
          AND state = 'ACTIVE'
    ),
    inserted AS (
        INSERT INTO record_replicas (
            record_id,
            node_id,
            replica_state
        )
        SELECT
            lr.record_id,
            an.node_id,
            'CURRENT'
        FROM latest_records lr
        CROSS JOIN active_nodes an
        ON CONFLICT (record_id, node_id)
        DO UPDATE SET
            replica_state = 'CURRENT',
            replicated_at = NOW()
        WHERE record_replicas.replica_state <> 'CURRENT'
        RETURNING replica_id
    )
    SELECT COUNT(*)::INTEGER
    INTO repair_count
    FROM inserted;

    RETURN repair_count;
END;
$$;

-- ------------------------------------------------------------
-- 18. Reporting views
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW cluster_health AS
SELECT
    c.cluster_id,
    c.cluster_name,
    COUNT(n.node_id) AS total_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'ACTIVE'
    ) AS active_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'SUSPECTED'
    ) AS suspected_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'FAILED'
    ) AS failed_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.state = 'RECOVERING'
    ) AS recovering_nodes
FROM clusters c
LEFT JOIN nodes n
    ON n.cluster_id = c.cluster_id
GROUP BY c.cluster_id, c.cluster_name;

CREATE OR REPLACE VIEW message_delivery_report AS
SELECT
    m.message_id,
    m.sender_node_id,
    m.receiver_node_id,
    m.state,
    m.attempt_count,
    COUNT(d.delivery_id) AS recorded_attempts,
    MAX(d.attempted_at) AS last_attempt_at,
    m.created_at,
    m.delivered_at
FROM messages m
LEFT JOIN message_deliveries d
    ON d.message_id = m.message_id
GROUP BY m.message_id;

CREATE OR REPLACE VIEW replica_distribution AS
SELECT
    c.cluster_id,
    c.cluster_name,
    n.node_id,
    n.node_name,
    COUNT(rr.replica_id) AS replica_count,
    COUNT(rr.replica_id) FILTER (
        WHERE rr.replica_state = 'CURRENT'
    ) AS current_replicas,
    COUNT(rr.replica_id) FILTER (
        WHERE rr.replica_state = 'STALE'
    ) AS stale_replicas
FROM clusters c
JOIN nodes n
    ON n.cluster_id = c.cluster_id
LEFT JOIN record_replicas rr
    ON rr.node_id = n.node_id
GROUP BY
    c.cluster_id,
    c.cluster_name,
    n.node_id,
    n.node_name;

-- ------------------------------------------------------------
-- 19. Sample cluster and nodes
-- ------------------------------------------------------------

INSERT INTO clusters (
    cluster_name,
    replication_factor,
    heartbeat_timeout_seconds
)
VALUES (
    'customer-platform',
    3,
    10
);

INSERT INTO nodes (
    cluster_id,
    node_name,
    network_address,
    service_port,
    state,
    metadata
)
SELECT
    cluster_id,
    data.node_name,
    data.address::INET,
    9000,
    data.state::node_state,
    data.metadata::JSONB
FROM clusters
CROSS JOIN (
    VALUES
        ('node-1', '10.0.0.1', 'ACTIVE',
         '{"region":"north","zone":"a"}'),
        ('node-2', '10.0.0.2', 'ACTIVE',
         '{"region":"north","zone":"b"}'),
        ('node-3', '10.0.0.3', 'ACTIVE',
         '{"region":"south","zone":"a"}'),
        ('node-4', '10.0.0.4', 'FAILED',
         '{"region":"south","zone":"b"}')
) AS data(node_name, address, state, metadata)
WHERE cluster_name = 'customer-platform';

-- ------------------------------------------------------------
-- 20. Sample heartbeat records
-- ------------------------------------------------------------

INSERT INTO heartbeat_events (
    node_id,
    latency_ms,
    healthy
)
SELECT node_id, 15, TRUE
FROM nodes
WHERE node_name IN ('node-1', 'node-2', 'node-3');

-- ------------------------------------------------------------
-- 21. Sample message workflow
-- ------------------------------------------------------------

INSERT INTO messages (
    message_id,
    cluster_id,
    sender_node_id,
    receiver_node_id,
    payload,
    payload_size_bytes
)
SELECT
    '11111111-1111-4111-8111-111111111111'::UUID,
    c.cluster_id,
    sender.node_id,
    receiver.node_id,
    '{"operation":"CREATE","customer_id":101}'::JSONB,
    octet_length(
        '{"operation":"CREATE","customer_id":101}'::TEXT
    )
FROM clusters c
JOIN nodes sender
    ON sender.cluster_id = c.cluster_id
   AND sender.node_name = 'node-1'
JOIN nodes receiver
    ON receiver.cluster_id = c.cluster_id
   AND receiver.node_name = 'node-2'
WHERE c.cluster_name = 'customer-platform';

-- Successful delivery.
SELECT deliver_message(
    '11111111-1111-4111-8111-111111111111'
);

-- Repeated delivery is idempotent.
SELECT deliver_message(
    '11111111-1111-4111-8111-111111111111'
);

-- Simulate a message sent to an unavailable node.
INSERT INTO messages (
    message_id,
    cluster_id,
    sender_node_id,
    receiver_node_id,
    payload,
    payload_size_bytes
)
SELECT
    '22222222-2222-4222-8222-222222222222'::UUID,
    c.cluster_id,
    sender.node_id,
    receiver.node_id,
    '{"operation":"UPDATE","customer_id":101}'::JSONB,
    octet_length(
        '{"operation":"UPDATE","customer_id":101}'::TEXT
    )
FROM clusters c
JOIN nodes sender
    ON sender.cluster_id = c.cluster_id
   AND sender.node_name = 'node-1'
JOIN nodes receiver
    ON receiver.cluster_id = c.cluster_id
   AND receiver.node_name = 'node-4'
WHERE c.cluster_name = 'customer-platform';

SELECT deliver_message(
    '22222222-2222-4222-8222-222222222222'
);

-- ------------------------------------------------------------
-- 22. Sample replicated writes
-- ------------------------------------------------------------

SELECT write_replicated_record(
    'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    cluster_id,
    'customer-101',
    '{"name":"Ananya","balance":5000}'::JSONB,
    'QUORUM'
)
FROM clusters
WHERE cluster_name = 'customer-platform';

-- Rejected operation: only three configured replicas are required,
-- but ALL cannot be achieved with the failed node when it is selected.
-- The selected placement is deterministic, so the actual result
-- depends on which three nodes receive this key.

SELECT write_replicated_record(
    'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
    cluster_id,
    'customer-102',
    '{"name":"Rahul","balance":1000}'::JSONB,
    'ALL'
)
FROM clusters
WHERE cluster_name = 'customer-platform';

-- ------------------------------------------------------------
-- 23. Transaction demonstration
-- ------------------------------------------------------------

SAVEPOINT before_recovery;

UPDATE nodes
SET state = 'RECOVERING'
WHERE node_name = 'node-4';

UPDATE nodes
SET state = 'ACTIVE',
    last_heartbeat_at = NOW()
WHERE node_name = 'node-4';

INSERT INTO heartbeat_events (
    node_id,
    latency_ms,
    healthy
)
SELECT node_id, 20, TRUE
FROM nodes
WHERE node_name = 'node-4';

RELEASE SAVEPOINT before_recovery;

-- ------------------------------------------------------------
-- 24. Recovery and replica repair
-- ------------------------------------------------------------

SELECT repair_stale_replicas(cluster_id)
FROM clusters
WHERE cluster_name = 'customer-platform';

-- ------------------------------------------------------------
-- 25. Retrieval queries
-- ------------------------------------------------------------

SELECT
    node_name,
    network_address,
    service_port,
    state,
    last_heartbeat_at
FROM nodes
ORDER BY node_id;

SELECT *
FROM message_delivery_report
ORDER BY created_at DESC;

SELECT *
FROM cluster_health;

-- ------------------------------------------------------------
-- 26. Validation and eligibility queries
-- ------------------------------------------------------------

SELECT
    operation_id,
    record_key,
    requested_consistency,
    replication_factor,
    required_acknowledgements,
    received_acknowledgements,
    state,
    CASE
        WHEN state = 'COMMITTED'
             AND received_acknowledgements >=
                 required_acknowledgements
            THEN TRUE
        ELSE FALSE
    END AS write_eligible
FROM write_operations;

SELECT
    cluster_name,
    replication_factor,
    required_acknowledgements(
        'QUORUM',
        replication_factor
    ) AS quorum_size,
    required_acknowledgements(
        'ALL',
        replication_factor
    ) AS all_replica_requirement
FROM clusters;

-- ------------------------------------------------------------
-- 27. Aggregation and performance reporting
-- ------------------------------------------------------------

SELECT
    n.node_name,
    COUNT(h.heartbeat_id) AS heartbeat_count,
    ROUND(AVG(h.latency_ms), 2) AS average_latency_ms,
    COUNT(h.heartbeat_id) FILTER (
        WHERE h.healthy = FALSE
    ) AS unhealthy_heartbeats
FROM nodes n
LEFT JOIN heartbeat_events h
    ON h.node_id = n.node_id
GROUP BY n.node_id, n.node_name
ORDER BY n.node_name;

SELECT
    state,
    COUNT(*) AS message_count,
    AVG(attempt_count) AS average_attempts
FROM messages
GROUP BY state;

SELECT *
FROM replica_distribution
ORDER BY node_name;

-- ------------------------------------------------------------
-- 28. Latest-value retrieval using a CTE
-- ------------------------------------------------------------

WITH ranked_records AS (
    SELECT
        record_key,
        record_value,
        record_version,
        ROW_NUMBER() OVER (
            PARTITION BY cluster_id, record_key
            ORDER BY record_version DESC
        ) AS version_rank
    FROM distributed_records
)
SELECT
    record_key,
    record_value,
    record_version
FROM ranked_records
WHERE version_rank = 1;

-- ------------------------------------------------------------
-- 29. Failed and delayed message report
-- ------------------------------------------------------------

SELECT
    message_id,
    receiver_node_id,
    attempt_count,
    max_attempts,
    state,
    error_message
FROM messages
WHERE state IN ('PENDING', 'FAILED', 'DEAD_LETTER')
ORDER BY created_at;

-- ------------------------------------------------------------
-- 30. Audit retrieval
-- ------------------------------------------------------------

SELECT
    event_type,
    entity_type,
    entity_identifier,
    details,
    occurred_at
FROM system_audit
ORDER BY occurred_at DESC;

COMMIT;

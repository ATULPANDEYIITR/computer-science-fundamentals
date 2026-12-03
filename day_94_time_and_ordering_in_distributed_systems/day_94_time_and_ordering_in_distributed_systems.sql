/*
 * TIME AND ORDERING IN DISTRIBUTED SYSTEMS
 *
 * PostgreSQL 15+
 *
 * Models:
 * - Distributed nodes
 * - Physical clock configurations
 * - Clock synchronization observations
 * - Lamport logical clocks
 * - Vector clocks
 * - Distributed events
 * - Messages
 * - Causal relationships
 * - Concurrent events
 * - Event ordering
 * - Clock validation
 * - Transactional message delivery
 *
 * Execute as a database owner in a development database.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS distributed_time;

SET search_path TO distributed_time, public;

-- ---------------------------------------------------------
-- ENUM TYPES
-- ---------------------------------------------------------

CREATE TYPE event_type AS ENUM (
    'LOCAL',
    'SEND',
    'RECEIVE',
    'SYNC'
);

CREATE TYPE causal_relation AS ENUM (
    'BEFORE',
    'AFTER',
    'EQUAL',
    'CONCURRENT'
);

CREATE TYPE message_status AS ENUM (
    'PENDING',
    'DELIVERED',
    'REJECTED'
);

-- ---------------------------------------------------------
-- NODE REGISTRY
-- ---------------------------------------------------------

CREATE TABLE nodes (
    node_id TEXT PRIMARY KEY,
    node_name TEXT NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CHECK (length(trim(node_id)) > 0),
    CHECK (length(trim(node_name)) > 0)
);

-- ---------------------------------------------------------
-- PHYSICAL CLOCK CONFIGURATION
-- ---------------------------------------------------------

CREATE TABLE physical_clocks (
    node_id TEXT PRIMARY KEY REFERENCES nodes(node_id),
    clock_offset DOUBLE PRECISION NOT NULL DEFAULT 0,
    drift_rate DOUBLE PRECISION NOT NULL DEFAULT 0,
    uncertainty DOUBLE PRECISION NOT NULL DEFAULT 0,
    last_sync_at TIMESTAMPTZ,

    CHECK (
        clock_offset > '-Infinity'::DOUBLE PRECISION
        AND clock_offset < 'Infinity'::DOUBLE PRECISION
    ),

    CHECK (
        drift_rate > -1
        AND drift_rate < 'Infinity'::DOUBLE PRECISION
    ),

    CHECK (
        uncertainty >= 0
        AND uncertainty < 'Infinity'::DOUBLE PRECISION
    )
);

CREATE TABLE clock_sync_observations (
    observation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    node_id TEXT NOT NULL REFERENCES nodes(node_id),
    observed_offset DOUBLE PRECISION NOT NULL,
    measured_uncertainty DOUBLE PRECISION NOT NULL,
    observed_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CHECK (
        observed_offset > '-Infinity'::DOUBLE PRECISION
        AND observed_offset < 'Infinity'::DOUBLE PRECISION
    ),

    CHECK (
        measured_uncertainty >= 0
        AND measured_uncertainty < 'Infinity'::DOUBLE PRECISION
    )
);

-- ---------------------------------------------------------
-- LAMPORT CLOCK STATE
-- ---------------------------------------------------------

CREATE TABLE lamport_clock_state (
    node_id TEXT PRIMARY KEY REFERENCES nodes(node_id),
    logical_counter BIGINT NOT NULL DEFAULT 0,

    CHECK (logical_counter >= 0)
);

-- ---------------------------------------------------------
-- VECTOR CLOCK STATE
-- ---------------------------------------------------------

CREATE TABLE vector_clock_components (
    node_id TEXT NOT NULL REFERENCES nodes(node_id),
    member_node_id TEXT NOT NULL REFERENCES nodes(node_id),
    logical_counter BIGINT NOT NULL DEFAULT 0,

    PRIMARY KEY (node_id, member_node_id),

    CHECK (logical_counter >= 0)
);

-- ---------------------------------------------------------
-- DISTRIBUTED MESSAGES
-- ---------------------------------------------------------

CREATE TABLE messages (
    message_id UUID PRIMARY KEY,
    sender_node_id TEXT NOT NULL REFERENCES nodes(node_id),
    receiver_node_id TEXT NOT NULL REFERENCES nodes(node_id),
    send_event_id BIGINT,
    status message_status NOT NULL DEFAULT 'PENDING',
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    delivered_at TIMESTAMPTZ,

    CHECK (sender_node_id <> receiver_node_id),

    CHECK (
        (status = 'DELIVERED' AND delivered_at IS NOT NULL)
        OR
        (status <> 'DELIVERED' AND delivered_at IS NULL)
    )
);

-- ---------------------------------------------------------
-- DISTRIBUTED EVENT LOG
-- ---------------------------------------------------------

CREATE TABLE distributed_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_uuid UUID NOT NULL UNIQUE,
    node_id TEXT NOT NULL REFERENCES nodes(node_id),
    event_type event_type NOT NULL,

    physical_timestamp TIMESTAMPTZ NOT NULL,
    physical_clock_value DOUBLE PRECISION NOT NULL,

    lamport_timestamp BIGINT NOT NULL,
    message_id UUID REFERENCES messages(message_id),

    recorded_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CHECK (lamport_timestamp > 0),

    CHECK (
        physical_clock_value > '-Infinity'::DOUBLE PRECISION
        AND physical_clock_value < 'Infinity'::DOUBLE PRECISION
    ),

    UNIQUE (event_id, node_id)
);

ALTER TABLE messages
ADD CONSTRAINT fk_message_send_event
FOREIGN KEY (send_event_id)
REFERENCES distributed_events(event_id);

CREATE TABLE event_vector_clocks (
    event_id BIGINT NOT NULL REFERENCES distributed_events(event_id),
    member_node_id TEXT NOT NULL REFERENCES nodes(node_id),
    logical_counter BIGINT NOT NULL,

    PRIMARY KEY (event_id, member_node_id),

    CHECK (logical_counter >= 0)
);

-- ---------------------------------------------------------
-- CAUSAL RELATIONSHIPS
-- ---------------------------------------------------------

CREATE TABLE causal_dependencies (
    predecessor_event_id BIGINT NOT NULL
        REFERENCES distributed_events(event_id),

    successor_event_id BIGINT NOT NULL
        REFERENCES distributed_events(event_id),

    PRIMARY KEY (
        predecessor_event_id,
        successor_event_id
    ),

    CHECK (predecessor_event_id <> successor_event_id)
);

CREATE INDEX idx_events_node_time
ON distributed_events(node_id, physical_timestamp);

CREATE INDEX idx_events_lamport
ON distributed_events(lamport_timestamp, node_id);

CREATE INDEX idx_events_message
ON distributed_events(message_id);

CREATE INDEX idx_vector_event_member
ON event_vector_clocks(event_id, member_node_id);

CREATE INDEX idx_causal_successor
ON causal_dependencies(successor_event_id);

CREATE INDEX idx_sync_node_time
ON clock_sync_observations(node_id, observed_at DESC);

-- ---------------------------------------------------------
-- INITIALIZE A NODE
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION register_distributed_node(
    p_node_id TEXT,
    p_node_name TEXT,
    p_offset DOUBLE PRECISION DEFAULT 0,
    p_drift DOUBLE PRECISION DEFAULT 0,
    p_uncertainty DOUBLE PRECISION DEFAULT 0
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_node_id IS NULL OR length(trim(p_node_id)) = 0 THEN
        RAISE EXCEPTION 'Node ID is required';
    END IF;

    IF p_offset IS NULL
       OR p_offset = 'Infinity'::DOUBLE PRECISION
       OR p_offset = '-Infinity'::DOUBLE PRECISION
       OR p_offset = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid clock offset';
    END IF;

    IF p_drift IS NULL OR p_drift <= -1
       OR p_drift = 'Infinity'::DOUBLE PRECISION
       OR p_drift = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid clock drift';
    END IF;

    IF p_uncertainty IS NULL OR p_uncertainty < 0
       OR p_uncertainty = 'Infinity'::DOUBLE PRECISION
       OR p_uncertainty = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid uncertainty';
    END IF;

    INSERT INTO nodes(node_id, node_name)
    VALUES (p_node_id, p_node_name);

    INSERT INTO physical_clocks(
        node_id,
        clock_offset,
        drift_rate,
        uncertainty
    )
    VALUES (
        p_node_id,
        p_offset,
        p_drift,
        p_uncertainty
    );

    INSERT INTO lamport_clock_state(node_id)
    VALUES (p_node_id);

    -- Initialize vector components for all currently registered nodes.
    INSERT INTO vector_clock_components(
        node_id,
        member_node_id,
        logical_counter
    )
    SELECT p_node_id, node_id, 0
    FROM nodes;

    -- Existing nodes must learn about the newly registered member.
    INSERT INTO vector_clock_components(
        node_id,
        member_node_id,
        logical_counter
    )
    SELECT node_id, p_node_id, 0
    FROM nodes
    WHERE node_id <> p_node_id;
END;
$$;

-- ---------------------------------------------------------
-- PHYSICAL CLOCK READING
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION read_physical_clock(
    p_node_id TEXT,
    p_real_time DOUBLE PRECISION
)
RETURNS DOUBLE PRECISION
LANGUAGE plpgsql
AS $$
DECLARE
    v_offset DOUBLE PRECISION;
    v_drift DOUBLE PRECISION;
BEGIN
    IF p_real_time IS NULL OR p_real_time < 0
       OR p_real_time = 'Infinity'::DOUBLE PRECISION
       OR p_real_time = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid reference time';
    END IF;

    SELECT clock_offset, drift_rate
    INTO v_offset, v_drift
    FROM physical_clocks
    WHERE node_id = p_node_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Physical clock not registered: %', p_node_id;
    END IF;

    RETURN p_real_time * (1 + v_drift) + v_offset;
END;
$$;

-- ---------------------------------------------------------
-- CLOCK SYNCHRONIZATION
-- ---------------------------------------------------------

CREATE OR REPLACE PROCEDURE synchronize_physical_clock(
    p_node_id TEXT,
    p_measured_offset DOUBLE PRECISION,
    p_uncertainty DOUBLE PRECISION
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_measured_offset IS NULL
       OR p_measured_offset = 'Infinity'::DOUBLE PRECISION
       OR p_measured_offset = '-Infinity'::DOUBLE PRECISION
       OR p_measured_offset = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid synchronization offset';
    END IF;

    IF p_uncertainty IS NULL OR p_uncertainty < 0
       OR p_uncertainty = 'Infinity'::DOUBLE PRECISION
       OR p_uncertainty = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid synchronization uncertainty';
    END IF;

    UPDATE physical_clocks
    SET
        clock_offset = clock_offset - p_measured_offset,
        uncertainty = p_uncertainty,
        last_sync_at = clock_timestamp()
    WHERE node_id = p_node_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown node: %', p_node_id;
    END IF;

    INSERT INTO clock_sync_observations(
        node_id,
        observed_offset,
        measured_uncertainty
    )
    VALUES (
        p_node_id,
        p_measured_offset,
        p_uncertainty
    );
END;
$$;

-- ---------------------------------------------------------
-- LAMPORT EVENT REGISTRATION
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION register_lamport_event(
    p_node_id TEXT,
    p_remote_timestamp BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_counter BIGINT;
BEGIN
    UPDATE lamport_clock_state
    SET logical_counter =
        CASE
            WHEN p_remote_timestamp IS NULL
                THEN logical_counter + 1
            ELSE GREATEST(logical_counter, p_remote_timestamp) + 1
        END
    WHERE node_id = p_node_id
    RETURNING logical_counter INTO v_counter;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown node: %', p_node_id;
    END IF;

    RETURN v_counter;
END;
$$;

-- ---------------------------------------------------------
-- EVENT REGISTRATION
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION record_distributed_event(
    p_event_uuid UUID,
    p_node_id TEXT,
    p_event_type event_type,
    p_physical_time TIMESTAMPTZ,
    p_physical_value DOUBLE PRECISION,
    p_remote_lamport BIGINT DEFAULT NULL,
    p_message_id UUID DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_lamport BIGINT;
    v_event_id BIGINT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM nodes
        WHERE node_id = p_node_id AND is_active
    ) THEN
        RAISE EXCEPTION 'Node is unknown or inactive';
    END IF;

    IF p_event_uuid IS NULL OR p_physical_time IS NULL
       OR p_physical_value IS NULL
       OR p_physical_value = 'Infinity'::DOUBLE PRECISION
       OR p_physical_value = '-Infinity'::DOUBLE PRECISION
       OR p_physical_value = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid event data';
    END IF;

    IF p_remote_lamport IS NOT NULL AND p_remote_lamport < 0 THEN
        RAISE EXCEPTION 'Invalid remote Lamport timestamp';
    END IF;

    IF p_event_type = 'RECEIVE' AND p_remote_lamport IS NULL THEN
        RAISE EXCEPTION 'Receive event requires remote timestamp';
    END IF;

    v_lamport := register_lamport_event(
        p_node_id,
        p_remote_lamport
    );

    INSERT INTO distributed_events(
        event_uuid,
        node_id,
        event_type,
        physical_timestamp,
        physical_clock_value,
        lamport_timestamp,
        message_id
    )
    VALUES (
        p_event_uuid,
        p_node_id,
        p_event_type,
        p_physical_time,
        p_physical_value,
        v_lamport,
        p_message_id
    )
    RETURNING event_id INTO v_event_id;

    -- Increment the local vector component.
    UPDATE vector_clock_components
    SET logical_counter = logical_counter + 1
    WHERE node_id = p_node_id
      AND member_node_id = p_node_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Local vector component is missing';
    END IF;

    -- Save an immutable snapshot of the vector clock.
    INSERT INTO event_vector_clocks(
        event_id,
        member_node_id,
        logical_counter
    )
    SELECT
        v_event_id,
        member_node_id,
        logical_counter
    FROM vector_clock_components
    WHERE node_id = p_node_id;

    RETURN v_event_id;
END;
$$;

-- ---------------------------------------------------------
-- VECTOR CLOCK COMPARISON
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION compare_vector_clocks(
    p_event_a BIGINT,
    p_event_b BIGINT
)
RETURNS causal_relation
LANGUAGE plpgsql
AS $$
DECLARE
    v_less BOOLEAN;
    v_greater BOOLEAN;
    v_dimensions BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO v_dimensions
    FROM event_vector_clocks
    WHERE event_id = p_event_a;

    IF v_dimensions = 0 OR (
        SELECT COUNT(*)
        FROM event_vector_clocks
        WHERE event_id = p_event_b
    ) <> v_dimensions THEN
        RAISE EXCEPTION 'Missing or incompatible vector clocks';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM event_vector_clocks a
        FULL JOIN event_vector_clocks b
            ON a.member_node_id = b.member_node_id
        WHERE a.event_id = p_event_a
          AND b.event_id = p_event_b
          AND (
              a.logical_counter IS NULL
              OR b.logical_counter IS NULL
          )
    ) THEN
        RAISE EXCEPTION 'Incompatible vector dimensions';
    END IF;

    SELECT
        COALESCE(BOOL_OR(a.logical_counter < b.logical_counter), FALSE),
        COALESCE(BOOL_OR(a.logical_counter > b.logical_counter), FALSE)
    INTO v_less, v_greater
    FROM event_vector_clocks a
    JOIN event_vector_clocks b
      ON a.member_node_id = b.member_node_id
    WHERE a.event_id = p_event_a
      AND b.event_id = p_event_b;

    IF NOT v_less AND NOT v_greater THEN
        RETURN 'EQUAL';
    ELSIF v_less AND NOT v_greater THEN
        RETURN 'BEFORE';
    ELSIF v_greater AND NOT v_less THEN
        RETURN 'AFTER';
    ELSE
        RETURN 'CONCURRENT';
    END IF;
END;
$$;

-- ---------------------------------------------------------
-- MESSAGE CREATION
-- ---------------------------------------------------------

CREATE OR REPLACE PROCEDURE create_distributed_message(
    p_message_id UUID,
    p_sender TEXT,
    p_receiver TEXT,
    p_send_event_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_event_node TEXT;
    v_event_type event_type;
BEGIN
    SELECT node_id, event_type
    INTO v_event_node, v_event_type
    FROM distributed_events
    WHERE event_id = p_send_event_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Send event does not exist';
    END IF;

    IF v_event_node <> p_sender OR v_event_type <> 'SEND' THEN
        RAISE EXCEPTION 'Event is not a valid sender event';
    END IF;

    INSERT INTO messages(
        message_id,
        sender_node_id,
        receiver_node_id,
        send_event_id
    )
    VALUES (
        p_message_id,
        p_sender,
        p_receiver,
        p_send_event_id
    );
END;
$$;

-- ---------------------------------------------------------
-- CAUSAL MESSAGE DELIVERY
-- ---------------------------------------------------------

CREATE OR REPLACE PROCEDURE deliver_distributed_message(
    p_message_id UUID,
    p_receive_event_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_sender TEXT;
    v_receiver TEXT;
    v_send_event BIGINT;
    v_receive_node TEXT;
    v_receive_type event_type;
BEGIN
    SELECT
        sender_node_id,
        receiver_node_id,
        send_event_id
    INTO
        v_sender,
        v_receiver,
        v_send_event
    FROM messages
    WHERE message_id = p_message_id
      AND status = 'PENDING'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Message unavailable or already processed';
    END IF;

    SELECT node_id, event_type
    INTO v_receive_node, v_receive_type
    FROM distributed_events
    WHERE event_id = p_receive_event_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Receive event not found';
    END IF;

    IF v_receive_node <> v_receiver OR v_receive_type <> 'RECEIVE' THEN
        RAISE EXCEPTION 'Invalid receiver event';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM event_vector_clocks send_vector
        JOIN event_vector_clocks receive_vector
          ON send_vector.member_node_id = receive_vector.member_node_id
        WHERE send_vector.event_id = v_send_event
          AND receive_vector.event_id = p_receive_event_id
          AND (
              SELECT COUNT(*)
              FROM event_vector_clocks
              WHERE event_id = v_send_event
          ) = (
              SELECT COUNT(*)
              FROM event_vector_clocks
              WHERE event_id = p_receive_event_id
          )
          AND send_vector.member_node_id = v_sender
    ) THEN
        RAISE EXCEPTION 'Vector clock information is incomplete';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM event_vector_clocks s
        JOIN event_vector_clocks r
          ON s.member_node_id = r.member_node_id
        WHERE s.event_id = v_send_event
          AND r.event_id = p_receive_event_id
          AND s.logical_counter <= r.logical_counter
    ) THEN
        RAISE EXCEPTION 'Receive event violates causal ordering';
    END IF;

    INSERT INTO causal_dependencies(
        predecessor_event_id,
        successor_event_id
    )
    VALUES (
        v_send_event,
        p_receive_event_id
    );

    UPDATE messages
    SET
        status = 'DELIVERED',
        delivered_at = clock_timestamp()
    WHERE message_id = p_message_id;
END;
$$;

-- ---------------------------------------------------------
-- EVENT REPORTING VIEW
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW event_ordering_report AS
SELECT
    e.event_id,
    e.event_uuid,
    e.node_id,
    e.event_type,
    e.physical_timestamp,
    e.physical_clock_value,
    e.lamport_timestamp,
    e.message_id,
    jsonb_object_agg(
        v.member_node_id,
        v.logical_counter
        ORDER BY v.member_node_id
    ) AS vector_clock
FROM distributed_events e
JOIN event_vector_clocks v
    ON e.event_id = v.event_id
GROUP BY e.event_id;

-- ---------------------------------------------------------
-- CAUSALITY EVALUATION REPORT
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW causal_event_report AS
SELECT
    a.event_id AS first_event,
    b.event_id AS second_event,
    a.node_id AS first_node,
    b.node_id AS second_node,
    compare_vector_clocks(
        a.event_id,
        b.event_id
    ) AS causal_relationship
FROM distributed_events a
JOIN distributed_events b
    ON a.event_id < b.event_id;

-- ---------------------------------------------------------
-- SAMPLE DATA
-- ---------------------------------------------------------

CALL register_distributed_node(
    'NODE-A',
    'Primary Application Node',
    2.5,
    0.0001,
    0.001
);

CALL register_distributed_node(
    'NODE-B',
    'Secondary Application Node',
    -1.5,
    -0.00005,
    0.002
);

CALL register_distributed_node(
    'NODE-C',
    'Analytics Node',
    0,
    0,
    0.001
);

-- Local event on NODE-A.
SELECT record_distributed_event(
    '00000000-0000-0000-0000-000000000001',
    'NODE-A',
    'LOCAL',
    '2026-12-03 10:00:00+00',
    12.5
) AS event_a_local;

-- Send event on NODE-A.
SELECT record_distributed_event(
    '00000000-0000-0000-0000-000000000002',
    'NODE-A',
    'SEND',
    '2026-12-03 10:00:01+00',
    13.5
) AS event_a_send;

-- Independent local event on NODE-B.
SELECT record_distributed_event(
    '00000000-0000-0000-0000-000000000003',
    'NODE-B',
    'LOCAL',
    '2026-12-03 10:00:01.500+00',
    0.000075
) AS event_b_local;

-- Receive event on NODE-B.
SELECT record_distributed_event(
    '00000000-0000-0000-0000-000000000004',
    'NODE-B',
    'RECEIVE',
    '2026-12-03 10:00:02+00',
    0.0001,
    2
) AS event_b_receive;

-- Independent event on NODE-C.
SELECT record_distributed_event(
    '00000000-0000-0000-0000-000000000005',
    'NODE-C',
    'LOCAL',
    '2026-12-03 10:00:03+00',
    3
) AS event_c_local;

-- Create a message referencing the send event.
CALL create_distributed_message(
    '10000000-0000-0000-0000-000000000001',
    'NODE-A',
    'NODE-B',
    2
);

-- Register the send-to-receive dependency.
CALL deliver_distributed_message(
    '10000000-0000-0000-0000-000000000001',
    4
);

-- ---------------------------------------------------------
-- SYNCHRONIZATION EXAMPLE
-- ---------------------------------------------------------

CALL synchronize_physical_clock(
    'NODE-B',
    -0.5,
    0.0005
);

-- ---------------------------------------------------------
-- RETRIEVAL
-- ---------------------------------------------------------

SELECT *
FROM event_ordering_report
ORDER BY lamport_timestamp, node_id;

-- ---------------------------------------------------------
-- VALIDATION
-- ---------------------------------------------------------

SELECT
    node_id,
    logical_counter,
    logical_counter >= 0 AS valid_counter
FROM lamport_clock_state;

SELECT
    node_id,
    member_node_id,
    logical_counter
FROM vector_clock_components
ORDER BY node_id, member_node_id;

-- ---------------------------------------------------------
-- CAUSALITY EVALUATION
-- ---------------------------------------------------------

SELECT
    compare_vector_clocks(2, 4) AS send_before_receive;

SELECT *
FROM causal_event_report
ORDER BY first_event, second_event;

-- ---------------------------------------------------------
-- AGGREGATION
-- ---------------------------------------------------------

SELECT
    node_id,
    COUNT(*) AS event_count,
    MIN(lamport_timestamp) AS minimum_lamport,
    MAX(lamport_timestamp) AS maximum_lamport,
    AVG(physical_clock_value) AS average_clock_value
FROM distributed_events
GROUP BY node_id
ORDER BY node_id;

-- ---------------------------------------------------------
-- MESSAGE PROCESSING REPORT
-- ---------------------------------------------------------

SELECT
    status,
    COUNT(*) AS message_count
FROM messages
GROUP BY status
ORDER BY status;

-- ---------------------------------------------------------
-- WORKFLOW AND DEPENDENCY REPORT
-- ---------------------------------------------------------

WITH RECURSIVE dependency_chain AS (
    SELECT
        predecessor_event_id,
        successor_event_id,
        1 AS depth
    FROM causal_dependencies

    UNION ALL

    SELECT
        d.predecessor_event_id,
        c.successor_event_id,
        c.depth + 1
    FROM dependency_chain c
    JOIN causal_dependencies d
      ON d.successor_event_id = c.predecessor_event_id
    WHERE c.depth < 100
)
SELECT DISTINCT
    predecessor_event_id,
    successor_event_id,
    depth
FROM dependency_chain
ORDER BY depth;

-- ---------------------------------------------------------
-- PHYSICAL CLOCK DIAGNOSTICS
-- ---------------------------------------------------------

SELECT
    node_id,
    clock_offset,
    drift_rate,
    uncertainty,
    last_sync_at
FROM physical_clocks
ORDER BY node_id;

-- ---------------------------------------------------------
-- ELIGIBILITY DETERMINATION
-- ---------------------------------------------------------

SELECT
    m.message_id,
    m.sender_node_id,
    m.receiver_node_id,
    m.status,
    CASE
        WHEN m.status = 'DELIVERED'
             AND EXISTS (
                 SELECT 1
                 FROM causal_dependencies d
                 WHERE d.predecessor_event_id = m.send_event_id
             )
            THEN 'CAUSALLY DELIVERED'
        WHEN m.status = 'PENDING'
            THEN 'AWAITING DELIVERY'
        ELSE 'REQUIRES REVIEW'
    END AS delivery_evaluation
FROM messages m;

-- ---------------------------------------------------------
-- TRANSACTIONAL FAILURE HANDLING
-- ---------------------------------------------------------

-- A failed transaction must not partially update clock state,
-- event records, message state, or causal dependencies.
-- Application operations should execute inside an explicit
-- transaction and roll back on any exception.

COMMIT;

/*
 * DISTRIBUTED SYSTEM ARCHITECTURE
 *
 * PostgreSQL 14+
 *
 * Relational architecture model:
 * - Organizations and distributed clusters
 * - Nodes and network membership
 * - Services and service instances
 * - Client-server requests
 * - Peer-to-peer connections
 * - Microservice dependencies
 * - Distributed events
 * - Message delivery and retries
 * - Replicated data
 * - Circuit breakers
 * - Health monitoring
 * - Request routing
 * - Distributed failure reporting
 *
 * Execute as a database administrator or a role authorized
 * to create schemas and database objects.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS distributed_architecture;

SET search_path TO distributed_architecture, public;


-- ==========================================================
-- 1. ENUMERATED DOMAIN TYPES
-- ==========================================================

CREATE TYPE node_type AS ENUM (
    'CLIENT',
    'SERVER',
    'PEER',
    'MICROSERVICE',
    'DATABASE',
    'MESSAGE_BROKER'
);

CREATE TYPE node_status AS ENUM (
    'HEALTHY',
    'DEGRADED',
    'UNAVAILABLE'
);

CREATE TYPE architecture_pattern AS ENUM (
    'CLIENT_SERVER',
    'PEER_TO_PEER',
    'MICROSERVICES',
    'EVENT_DRIVEN'
);

CREATE TYPE request_status AS ENUM (
    'RECEIVED',
    'ROUTED',
    'PROCESSING',
    'COMPLETED',
    'FAILED',
    'TIMED_OUT',
    'REJECTED'
);

CREATE TYPE delivery_status AS ENUM (
    'PENDING',
    'DELIVERED',
    'FAILED',
    'DEAD_LETTER'
);

CREATE TYPE circuit_state AS ENUM (
    'CLOSED',
    'OPEN',
    'HALF_OPEN'
);

CREATE TYPE consistency_model AS ENUM (
    'STRONG',
    'EVENTUAL'
);

CREATE TYPE replication_status AS ENUM (
    'PENDING',
    'REPLICATED',
    'FAILED'
);


-- ==========================================================
-- 2. ORGANIZATIONS AND CLUSTERS
-- ==========================================================

CREATE TABLE organizations (
    organization_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    organization_name VARCHAR(150) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    organization_id BIGINT NOT NULL
        REFERENCES organizations(organization_id),

    cluster_name VARCHAR(120) NOT NULL,
    region VARCHAR(100) NOT NULL,

    architecture architecture_pattern NOT NULL,

    max_nodes INTEGER NOT NULL DEFAULT 100,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (organization_id, cluster_name),

    CHECK (max_nodes BETWEEN 1 AND 100000)
);


-- ==========================================================
-- 3. DISTRIBUTED NODES
-- ==========================================================

CREATE TABLE nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    node_name VARCHAR(120) NOT NULL UNIQUE,

    node_type node_type NOT NULL,

    status node_status NOT NULL DEFAULT 'HEALTHY',

    endpoint TEXT,

    region VARCHAR(100) NOT NULL,

    capacity NUMERIC(12,2) NOT NULL DEFAULT 100,

    current_load NUMERIC(12,2) NOT NULL DEFAULT 0,

    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    last_heartbeat TIMESTAMPTZ,

    version VARCHAR(40),

    UNIQUE (cluster_id, node_name),

    CHECK (capacity > 0),
    CHECK (current_load >= 0),
    CHECK (endpoint IS NULL OR endpoint ~ '^https?://')
);

CREATE INDEX idx_nodes_cluster_status
    ON nodes(cluster_id, status);

CREATE INDEX idx_nodes_type_status
    ON nodes(node_type, status);

CREATE INDEX idx_nodes_heartbeat
    ON nodes(last_heartbeat)
    WHERE status <> 'UNAVAILABLE';


-- ==========================================================
-- 4. PEER-TO-PEER MEMBERSHIP
-- ==========================================================

CREATE TABLE peer_connections (
    connection_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    source_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    target_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    connected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    last_seen TIMESTAMPTZ,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    CHECK (source_node_id <> target_node_id),

    UNIQUE (source_node_id, target_node_id)
);

CREATE INDEX idx_peer_connections_source
    ON peer_connections(source_node_id, active);

CREATE INDEX idx_peer_connections_target
    ON peer_connections(target_node_id, active);


-- ==========================================================
-- 5. MICROSERVICE DEFINITIONS
-- ==========================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    service_name VARCHAR(120) NOT NULL,

    description TEXT,

    version VARCHAR(40) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (cluster_id, service_name)
);

CREATE TABLE service_instances (
    instance_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    instance_status node_status NOT NULL DEFAULT 'HEALTHY',

    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    last_health_check TIMESTAMPTZ,

    active_requests INTEGER NOT NULL DEFAULT 0,

    UNIQUE (service_id, node_id),

    CHECK (active_requests >= 0)
);

CREATE INDEX idx_service_instances_health
    ON service_instances(service_id, instance_status);


-- ==========================================================
-- 6. SERVICE DEPENDENCIES
-- ==========================================================

CREATE TABLE service_dependencies (
    dependency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    depends_on_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    is_critical BOOLEAN NOT NULL DEFAULT TRUE,

    timeout_ms INTEGER NOT NULL DEFAULT 3000,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (service_id <> depends_on_service_id),

    CHECK (timeout_ms BETWEEN 1 AND 300000),

    UNIQUE (service_id, depends_on_service_id)
);

CREATE INDEX idx_service_dependencies_parent
    ON service_dependencies(service_id);


-- ==========================================================
-- 7. CLIENT-SERVER AND MICROSERVICE REQUESTS
-- ==========================================================

CREATE TABLE distributed_requests (
    request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    client_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    service_id BIGINT
        REFERENCES services(service_id),

    selected_instance_id BIGINT
        REFERENCES service_instances(instance_id),

    request_method VARCHAR(10) NOT NULL DEFAULT 'POST',

    endpoint TEXT NOT NULL,

    idempotency_key VARCHAR(160),

    status request_status NOT NULL DEFAULT 'RECEIVED',

    payload_size_bytes INTEGER NOT NULL DEFAULT 0,

    response_code INTEGER,

    latency_ms NUMERIC(12,3),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    error_message TEXT,

    CHECK (
        request_method IN (
            'GET', 'POST', 'PUT', 'PATCH', 'DELETE'
        )
    ),

    CHECK (payload_size_bytes >= 0),

    CHECK (latency_ms IS NULL OR latency_ms >= 0),

    CHECK (
        completed_at IS NULL OR completed_at >= created_at
    ),

    UNIQUE (cluster_id, idempotency_key)
);

CREATE INDEX idx_requests_cluster_status
    ON distributed_requests(cluster_id, status, created_at DESC);

CREATE INDEX idx_requests_service_time
    ON distributed_requests(service_id, created_at DESC);

CREATE INDEX idx_requests_failed
    ON distributed_requests(created_at DESC)
    WHERE status IN ('FAILED', 'TIMED_OUT', 'REJECTED');


-- ==========================================================
-- 8. CIRCUIT BREAKER STATE
-- ==========================================================

CREATE TABLE circuit_breakers (
    breaker_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    instance_id BIGINT NOT NULL UNIQUE
        REFERENCES service_instances(instance_id),

    state circuit_state NOT NULL DEFAULT 'CLOSED',

    failure_count INTEGER NOT NULL DEFAULT 0,

    failure_threshold INTEGER NOT NULL DEFAULT 3,

    opened_at TIMESTAMPTZ,

    recovery_timeout_seconds INTEGER NOT NULL DEFAULT 30,

    last_state_change TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (failure_count >= 0),

    CHECK (failure_threshold >= 1),

    CHECK (recovery_timeout_seconds > 0)
);


-- ==========================================================
-- 9. DISTRIBUTED EVENTS
-- ==========================================================

CREATE TABLE distributed_events (
    event_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    source_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    event_type VARCHAR(100) NOT NULL,

    event_payload JSONB NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    correlation_id UUID,

    CHECK (jsonb_typeof(event_payload) = 'object')
);

CREATE INDEX idx_events_type_created
    ON distributed_events(event_type, created_at DESC);

CREATE INDEX idx_events_payload
    ON distributed_events USING GIN(event_payload);


-- ==========================================================
-- 10. EVENT DELIVERY AND DEAD-LETTER TRACKING
-- ==========================================================

CREATE TABLE event_deliveries (
    delivery_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_id UUID NOT NULL
        REFERENCES distributed_events(event_id),

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    status delivery_status NOT NULL DEFAULT 'PENDING',

    attempts INTEGER NOT NULL DEFAULT 0,

    max_attempts INTEGER NOT NULL DEFAULT 5,

    last_attempt_at TIMESTAMPTZ,

    delivered_at TIMESTAMPTZ,

    error_message TEXT,

    UNIQUE (event_id, consumer_service_id),

    CHECK (attempts >= 0),

    CHECK (max_attempts >= 1),

    CHECK (attempts <= max_attempts)
);

CREATE INDEX idx_event_deliveries_pending
    ON event_deliveries(status, last_attempt_at)
    WHERE status IN ('PENDING', 'FAILED');


-- ==========================================================
-- 11. REPLICATED DATABASE STRUCTURES
-- ==========================================================

CREATE TABLE data_objects (
    object_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    object_key VARCHAR(200) NOT NULL,

    object_value JSONB NOT NULL,

    version BIGINT NOT NULL DEFAULT 1,

    consistency consistency_model NOT NULL DEFAULT 'EVENTUAL',

    primary_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (cluster_id, object_key),

    CHECK (version >= 1),

    CHECK (jsonb_typeof(object_value) = 'object')
);

CREATE TABLE replication_records (
    replication_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    object_id BIGINT NOT NULL
        REFERENCES data_objects(object_id),

    replica_node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    version BIGINT NOT NULL,

    status replication_status NOT NULL DEFAULT 'PENDING',

    attempted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    replicated_at TIMESTAMPTZ,

    error_message TEXT,

    UNIQUE (object_id, replica_node_id, version),

    CHECK (version >= 1)
);

CREATE INDEX idx_replication_status
    ON replication_records(status, attempted_at);


-- ==========================================================
-- 12. NODE HEALTH HISTORY
-- ==========================================================

CREATE TABLE node_health_history (
    health_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    node_id BIGINT NOT NULL
        REFERENCES nodes(node_id),

    status node_status NOT NULL,

    cpu_percent NUMERIC(5,2),

    memory_percent NUMERIC(5,2),

    response_latency_ms NUMERIC(12,3),

    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (cpu_percent IS NULL OR cpu_percent BETWEEN 0 AND 100),

    CHECK (memory_percent IS NULL OR memory_percent BETWEEN 0 AND 100),

    CHECK (
        response_latency_ms IS NULL OR response_latency_ms >= 0
    )
);

CREATE INDEX idx_health_node_time
    ON node_health_history(node_id, recorded_at DESC);


-- ==========================================================
-- 13. INTEGRITY TRIGGERS
-- ==========================================================

CREATE OR REPLACE FUNCTION validate_service_node()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    actual_type node_type;
    actual_cluster BIGINT;
    service_cluster BIGINT;
BEGIN
    SELECT node_type, cluster_id
    INTO actual_type, actual_cluster
    FROM nodes
    WHERE node_id = NEW.node_id;

    SELECT cluster_id
    INTO service_cluster
    FROM services
    WHERE service_id = NEW.service_id;

    IF actual_type <> 'MICROSERVICE' THEN
        RAISE EXCEPTION
            'Service instance node must have MICROSERVICE type';
    END IF;

    IF actual_cluster <> service_cluster THEN
        RAISE EXCEPTION
            'Service and instance must belong to the same cluster';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_service_node
BEFORE INSERT OR UPDATE ON service_instances
FOR EACH ROW
EXECUTE FUNCTION validate_service_node();


-- Reject stale versions during data-object updates.
CREATE OR REPLACE FUNCTION enforce_monotonic_version()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.version <= OLD.version THEN
        RAISE EXCEPTION
            'New version must exceed existing version';
    END IF;

    NEW.updated_at := NOW();

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_monotonic_version
BEFORE UPDATE ON data_objects
FOR EACH ROW
EXECUTE FUNCTION enforce_monotonic_version();


-- ==========================================================
-- 14. NODE LOAD VALIDATION
-- ==========================================================

CREATE OR REPLACE FUNCTION validate_node_load()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.current_load < 0 THEN
        RAISE EXCEPTION 'Node load cannot be negative';
    END IF;

    IF NEW.capacity <= 0 THEN
        RAISE EXCEPTION 'Node capacity must be positive';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_node_load
BEFORE INSERT OR UPDATE OF capacity, current_load
ON nodes
FOR EACH ROW
EXECUTE FUNCTION validate_node_load();


-- ==========================================================
-- 15. SERVICE DEPENDENCY CYCLE VALIDATION
-- ==========================================================

CREATE OR REPLACE FUNCTION prevent_dependency_cycle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    cycle_found BOOLEAN;
BEGIN
    WITH RECURSIVE dependency_path(service_id) AS (
        SELECT NEW.depends_on_service_id

        UNION

        SELECT dependency.depends_on_service_id
        FROM service_dependencies dependency
        INNER JOIN dependency_path path
            ON dependency.service_id = path.service_id
        WHERE dependency.dependency_id <> COALESCE(
            NEW.dependency_id, -1
        )
    )
    SELECT EXISTS (
        SELECT 1
        FROM dependency_path
        WHERE service_id = NEW.service_id
    )
    INTO cycle_found;

    IF cycle_found THEN
        RAISE EXCEPTION
            'Circular microservice dependency rejected';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_dependency_cycle
BEFORE INSERT OR UPDATE ON service_dependencies
FOR EACH ROW
EXECUTE FUNCTION prevent_dependency_cycle();


-- ==========================================================
-- 16. SERVICE DISCOVERY FUNCTION
-- ==========================================================

CREATE OR REPLACE FUNCTION discover_service(
    p_service_id BIGINT
)
RETURNS TABLE (
    instance_id BIGINT,
    node_id BIGINT,
    node_name VARCHAR,
    instance_status node_status,
    active_requests INTEGER
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        instance.instance_id,
        instance.node_id,
        node.node_name,
        instance.instance_status,
        instance.active_requests
    FROM service_instances instance
    JOIN nodes node
        ON node.node_id = instance.node_id
    WHERE instance.service_id = p_service_id
      AND instance.instance_status = 'HEALTHY'
      AND node.status = 'HEALTHY'
    ORDER BY
        instance.active_requests ASC,
        instance.instance_id ASC;
$$;


-- ==========================================================
-- 17. ATOMIC LOAD-AWARE SERVICE ROUTING
-- ==========================================================

CREATE OR REPLACE FUNCTION route_request(
    p_request_id UUID,
    p_service_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    selected_instance BIGINT;
    selected_node BIGINT;
BEGIN
    -- Lock the least-loaded eligible instance to prevent
    -- concurrent allocation from using the same stale load value.
    SELECT instance.instance_id, instance.node_id
    INTO selected_instance, selected_node
    FROM service_instances instance
    JOIN nodes node
        ON node.node_id = instance.node_id
    WHERE instance.service_id = p_service_id
      AND instance.instance_status = 'HEALTHY'
      AND node.status = 'HEALTHY'
      AND node.current_load < node.capacity
    ORDER BY
        instance.active_requests ASC,
        instance.instance_id
    FOR UPDATE OF instance, node SKIP LOCKED
    LIMIT 1;

    IF selected_instance IS NULL THEN
        UPDATE distributed_requests
        SET status = 'REJECTED',
            error_message = 'No available service instance'
        WHERE request_id = p_request_id;

        RETURN NULL;
    END IF;

    UPDATE service_instances
    SET active_requests = active_requests + 1
    WHERE instance_id = selected_instance;

    UPDATE nodes
    SET current_load = current_load + 1
    WHERE node_id = selected_node;

    UPDATE distributed_requests
    SET selected_instance_id = selected_instance,
        service_id = p_service_id,
        status = 'ROUTED'
    WHERE request_id = p_request_id
      AND status = 'RECEIVED';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Request is not in RECEIVED state';
    END IF;

    RETURN selected_instance;
END;
$$;


-- ==========================================================
-- 18. REQUEST COMPLETION PROCEDURE
-- ==========================================================

CREATE OR REPLACE PROCEDURE complete_request(
    p_request_id UUID,
    p_status request_status,
    p_latency_ms NUMERIC,
    p_response_code INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    selected_instance BIGINT;
    selected_node BIGINT;
BEGIN
    IF p_status NOT IN ('COMPLETED', 'FAILED', 'TIMED_OUT') THEN
        RAISE EXCEPTION 'Invalid terminal request status';
    END IF;

    IF p_latency_ms < 0 THEN
        RAISE EXCEPTION 'Latency cannot be negative';
    END IF;

    SELECT request.selected_instance_id, instance.node_id
    INTO selected_instance, selected_node
    FROM distributed_requests request
    LEFT JOIN service_instances instance
        ON instance.instance_id = request.selected_instance_id
    WHERE request.request_id = p_request_id
      AND request.status IN ('ROUTED', 'PROCESSING')
    FOR UPDATE OF request;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Request not found or already terminal';
    END IF;

    UPDATE distributed_requests
    SET status = p_status,
        latency_ms = p_latency_ms,
        response_code = p_response_code,
        completed_at = NOW()
    WHERE request_id = p_request_id;

    IF selected_instance IS NOT NULL THEN
        UPDATE service_instances
        SET active_requests = GREATEST(active_requests - 1, 0)
        WHERE instance_id = selected_instance;
    END IF;

    IF selected_node IS NOT NULL THEN
        UPDATE nodes
        SET current_load = GREATEST(current_load - 1, 0)
        WHERE node_id = selected_node;
    END IF;
END;
$$;


-- ==========================================================
-- 19. EVENT DELIVERY PROCESSING
-- ==========================================================

CREATE OR REPLACE FUNCTION process_event_delivery(
    p_delivery_id BIGINT,
    p_success BOOLEAN,
    p_error TEXT DEFAULT NULL
)
RETURNS delivery_status
LANGUAGE plpgsql
AS $$
DECLARE
    current_attempts INTEGER;
    maximum_attempts INTEGER;
    final_status delivery_status;
BEGIN
    SELECT attempts, max_attempts
    INTO current_attempts, maximum_attempts
    FROM event_deliveries
    WHERE delivery_id = p_delivery_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown delivery ID';
    END IF;

    IF p_success THEN
        final_status := 'DELIVERED';

        UPDATE event_deliveries
        SET status = final_status,
            attempts = current_attempts + 1,
            last_attempt_at = NOW(),
            delivered_at = NOW(),
            error_message = NULL
        WHERE delivery_id = p_delivery_id;

    ELSE
        current_attempts := current_attempts + 1;

        IF current_attempts >= maximum_attempts THEN
            final_status := 'DEAD_LETTER';
        ELSE
            final_status := 'FAILED';
        END IF;

        UPDATE event_deliveries
        SET status = final_status,
            attempts = current_attempts,
            last_attempt_at = NOW(),
            error_message = p_error
        WHERE delivery_id = p_delivery_id;
    END IF;

    RETURN final_status;
END;
$$;


-- ==========================================================
-- 20. VIEWS FOR DISTRIBUTED MONITORING
-- ==========================================================

CREATE VIEW v_cluster_health AS
SELECT
    cluster.cluster_id,
    cluster.cluster_name,
    cluster.region,
    COUNT(node.node_id) AS total_nodes,

    COUNT(node.node_id) FILTER (
        WHERE node.status = 'HEALTHY'
    ) AS healthy_nodes,

    COUNT(node.node_id) FILTER (
        WHERE node.status = 'DEGRADED'
    ) AS degraded_nodes,

    COUNT(node.node_id) FILTER (
        WHERE node.status = 'UNAVAILABLE'
    ) AS unavailable_nodes,

    COALESCE(SUM(node.current_load), 0) AS total_load,

    COALESCE(SUM(node.capacity), 0) AS total_capacity

FROM clusters cluster
LEFT JOIN nodes node
    ON node.cluster_id = cluster.cluster_id
GROUP BY
    cluster.cluster_id,
    cluster.cluster_name,
    cluster.region;


CREATE VIEW v_service_availability AS
SELECT
    service.service_id,
    service.service_name,

    COUNT(instance.instance_id) AS total_instances,

    COUNT(instance.instance_id) FILTER (
        WHERE instance.instance_status = 'HEALTHY'
          AND node.status = 'HEALTHY'
    ) AS healthy_instances,

    COALESCE(SUM(instance.active_requests), 0)
        AS active_requests

FROM services service
LEFT JOIN service_instances instance
    ON instance.service_id = service.service_id
LEFT JOIN nodes node
    ON node.node_id = instance.node_id

GROUP BY
    service.service_id,
    service.service_name;


CREATE VIEW v_request_performance AS
SELECT
    service.service_name,
    COUNT(request.request_id) AS total_requests,

    COUNT(request.request_id) FILTER (
        WHERE request.status = 'COMPLETED'
    ) AS completed_requests,

    COUNT(request.request_id) FILTER (
        WHERE request.status = 'FAILED'
    ) AS failed_requests,

    COUNT(request.request_id) FILTER (
        WHERE request.status = 'TIMED_OUT'
    ) AS timed_out_requests,

    ROUND(AVG(request.latency_ms), 3) AS average_latency_ms,

    ROUND(
        percentile_cont(0.95)
        WITHIN GROUP (ORDER BY request.latency_ms)::NUMERIC,
        3
    ) AS p95_latency_ms

FROM services service
LEFT JOIN distributed_requests request
    ON request.service_id = service.service_id

GROUP BY
    service.service_id,
    service.service_name;


-- ==========================================================
-- 21. ELIGIBILITY DETERMINATION
-- ==========================================================

CREATE OR REPLACE FUNCTION is_service_available(
    p_service_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM service_instances instance
        JOIN nodes node
            ON node.node_id = instance.node_id
        WHERE instance.service_id = p_service_id
          AND instance.instance_status = 'HEALTHY'
          AND node.status = 'HEALTHY'
          AND node.current_load < node.capacity
    );
$$;


-- ==========================================================
-- 22. SAMPLE DATA
-- ==========================================================

INSERT INTO organizations (organization_name)
VALUES ('Enterprise Distributed Systems')
RETURNING organization_id;

INSERT INTO clusters (
    organization_id,
    cluster_name,
    region,
    architecture,
    max_nodes
)
VALUES (
    1,
    'production-cluster',
    'ap-south-1',
    'MICROSERVICES',
    200
);

INSERT INTO nodes (
    cluster_id,
    node_name,
    node_type,
    status,
    endpoint,
    region,
    capacity,
    current_load,
    last_heartbeat
)
VALUES
(
    1, 'api-server-01', 'SERVER', 'HEALTHY',
    'https://api.example.internal',
    'ap-south-1', 100, 10, NOW()
),
(
    1, 'inventory-node-01', 'MICROSERVICE', 'HEALTHY',
    'https://inventory-01.internal',
    'ap-south-1', 100, 15, NOW()
),
(
    1, 'inventory-node-02', 'MICROSERVICE', 'HEALTHY',
    'https://inventory-02.internal',
    'ap-south-1', 80, 10, NOW()
),
(
    1, 'payment-node-01', 'MICROSERVICE', 'DEGRADED',
    'https://payment-01.internal',
    'ap-south-1', 60, 20, NOW()
),
(
    1, 'peer-node-01', 'PEER', 'HEALTHY',
    NULL, 'ap-south-1', 50, 0, NOW()
),
(
    1, 'peer-node-02', 'PEER', 'HEALTHY',
    NULL, 'ap-south-1', 50, 0, NOW()
),
(
    1, 'database-primary', 'DATABASE', 'HEALTHY',
    NULL, 'ap-south-1', 200, 30, NOW()
),
(
    1, 'database-replica', 'DATABASE', 'HEALTHY',
    NULL, 'ap-south-1', 200, 20, NOW()
),
(
    1, 'notification-broker', 'MESSAGE_BROKER', 'HEALTHY',
    NULL, 'ap-south-1', 100, 5, NOW()
);


INSERT INTO services (
    cluster_id,
    service_name,
    description,
    version
)
VALUES
(
    1,
    'inventory-service',
    'Product availability and stock management',
    '2.1.0'
),
(
    1,
    'payment-service',
    'Payment processing and transaction management',
    '1.8.0'
),
(
    1,
    'order-service',
    'Order orchestration and checkout management',
    '3.0.0'
),
(
    1,
    'notification-service',
    'Customer notification processing',
    '1.2.0'
);


INSERT INTO service_instances (
    service_id,
    node_id,
    instance_status
)
VALUES
(1, 2, 'HEALTHY'),
(1, 3, 'HEALTHY'),
(2, 4, 'DEGRADED');


INSERT INTO circuit_breakers (
    instance_id,
    state,
    failure_count,
    failure_threshold,
    recovery_timeout_seconds
)
VALUES
(1, 'CLOSED', 0, 3, 30),
(2, 'CLOSED', 0, 3, 30),
(3, 'OPEN', 4, 3, 30);


INSERT INTO service_dependencies (
    service_id,
    depends_on_service_id,
    is_critical,
    timeout_ms
)
VALUES
(3, 1, TRUE, 3000),
(3, 2, TRUE, 5000),
(3, 4, FALSE, 2000);


-- ==========================================================
-- 23. PEER MEMBERSHIP DATA
-- ==========================================================

INSERT INTO peer_connections (
    source_node_id,
    target_node_id,
    active,
    last_seen
)
VALUES
(5, 6, TRUE, NOW()),
(6, 5, TRUE, NOW());


-- ==========================================================
-- 24. REQUEST AND EVENT SAMPLE RECORDS
-- ==========================================================

INSERT INTO distributed_requests (
    cluster_id,
    client_node_id,
    service_id,
    request_method,
    endpoint,
    idempotency_key,
    status,
    payload_size_bytes
)
VALUES
(
    1, 1, 1, 'GET',
    '/inventory/ITEM-101',
    'inventory-request-001',
    'RECEIVED', 512
),
(
    1, 1, 2, 'POST',
    '/payments',
    'payment-request-001',
    'FAILED', 1024
),
(
    1, 1, 3, 'POST',
    '/orders',
    'order-request-001',
    'COMPLETED', 2048
);


INSERT INTO distributed_events (
    cluster_id,
    source_node_id,
    event_type,
    event_payload,
    correlation_id
)
VALUES
(
    1,
    1,
    'order.created',
    '{"order_id":"ORD-1001","amount":2500}',
    gen_random_uuid()
),
(
    1,
    2,
    'inventory.updated',
    '{"item_id":"ITEM-101","quantity":150}',
    gen_random_uuid()
);


INSERT INTO event_deliveries (
    event_id,
    consumer_service_id,
    status,
    attempts,
    max_attempts
)
SELECT
    event.event_id,
    service.service_id,
    'PENDING',
    0,
    5
FROM distributed_events event
CROSS JOIN services service
WHERE event.event_type = 'order.created'
  AND service.service_name IN (
      'notification-service',
      'order-service'
  );


-- ==========================================================
-- 25. REPLICATION SAMPLE RECORDS
-- ==========================================================

INSERT INTO data_objects (
    cluster_id,
    object_key,
    object_value,
    version,
    consistency,
    primary_node_id
)
VALUES
(
    1,
    'customer-100',
    '{"status":"ACTIVE","region":"India"}',
    1,
    'EVENTUAL',
    7
),
(
    1,
    'customer-101',
    '{"status":"PENDING","region":"Europe"}',
    1,
    'STRONG',
    7
);


INSERT INTO replication_records (
    object_id,
    replica_node_id,
    version,
    status
)
VALUES
(1, 8, 1, 'REPLICATED'),
(2, 8, 1, 'PENDING');


-- ==========================================================
-- 26. HEALTH MONITORING DATA
-- ==========================================================

INSERT INTO node_health_history (
    node_id,
    status,
    cpu_percent,
    memory_percent,
    response_latency_ms
)
VALUES
(1, 'HEALTHY', 35.5, 48.0, 25.2),
(2, 'HEALTHY', 42.0, 55.0, 31.5),
(3, 'HEALTHY', 28.0, 40.0, 22.0),
(4, 'DEGRADED', 94.0, 91.0, 850.0),
(5, 'HEALTHY', 20.0, 35.0, 12.0),
(6, 'HEALTHY', 25.0, 38.0, 15.0);


-- ==========================================================
-- 27. TRANSACTIONAL REQUEST PROCESSING
-- ==========================================================

-- Demonstrates atomic routing and completion.
-- Run as one transaction to prevent partial state updates.

DO $$
DECLARE
    new_request UUID;
    chosen_instance BIGINT;
BEGIN
    INSERT INTO distributed_requests (
        cluster_id,
        client_node_id,
        service_id,
        request_method,
        endpoint,
        status
    )
    VALUES (
        1,
        1,
        1,
        'GET',
        '/inventory/ITEM-102',
        'RECEIVED'
    )
    RETURNING request_id INTO new_request;

    chosen_instance := route_request(new_request, 1);

    IF chosen_instance IS NOT NULL THEN
        UPDATE distributed_requests
        SET status = 'PROCESSING'
        WHERE request_id = new_request;

        CALL complete_request(
            new_request,
            'COMPLETED',
            35.75,
            200
        );
    END IF;

    RAISE NOTICE
        'Request %, selected instance %',
        new_request,
        chosen_instance;
END;
$$;


-- ==========================================================
-- 28. EVENT RETRY PROCESSING
-- ==========================================================

DO $$
DECLARE
    selected_delivery BIGINT;
    result_status delivery_status;
BEGIN
    SELECT delivery_id
    INTO selected_delivery
    FROM event_deliveries
    WHERE status = 'PENDING'
    ORDER BY delivery_id
    LIMIT 1
    FOR UPDATE SKIP LOCKED;

    IF selected_delivery IS NOT NULL THEN
        result_status := process_event_delivery(
            selected_delivery,
            FALSE,
            'Consumer temporarily unavailable'
        );

        RAISE NOTICE
            'Delivery % moved to %',
            selected_delivery,
            result_status;
    END IF;
END;
$$;


-- ==========================================================
-- 29. REPLICATION VERSION UPDATE
-- ==========================================================

UPDATE data_objects
SET object_value = '{"status":"ACTIVE","region":"India","verified":true}',
    version = version + 1
WHERE object_key = 'customer-100';


-- ==========================================================
-- 30. RETRIEVAL QUERIES
-- ==========================================================

-- Registered nodes and infrastructure status.
SELECT
    node_name,
    node_type,
    status,
    region,
    capacity,
    current_load
FROM nodes
ORDER BY node_type, node_name;


-- Service instances and availability.
SELECT *
FROM v_service_availability
ORDER BY service_name;


-- Available service instances.
SELECT *
FROM discover_service(1);


-- Peer topology.
SELECT
    source.node_name AS source_peer,
    target.node_name AS connected_peer,
    connection.active,
    connection.last_seen
FROM peer_connections connection
JOIN nodes source
    ON source.node_id = connection.source_node_id
JOIN nodes target
    ON target.node_id = connection.target_node_id;


-- ==========================================================
-- 31. VALIDATION QUERIES
-- ==========================================================

-- Identify overloaded nodes.
SELECT
    node_name,
    current_load,
    capacity,
    ROUND(
        current_load / capacity * 100,
        2
    ) AS utilization_percent
FROM nodes
WHERE current_load >= capacity * 0.80
ORDER BY utilization_percent DESC;


-- Identify unhealthy service instances.
SELECT
    service.service_name,
    node.node_name,
    instance.instance_status,
    node.status AS node_status
FROM service_instances instance
JOIN services service
    ON service.service_id = instance.service_id
JOIN nodes node
    ON node.node_id = instance.node_id
WHERE instance.instance_status <> 'HEALTHY'
   OR node.status <> 'HEALTHY';


-- Identify pending and failed replication.
SELECT
    object.object_key,
    node.node_name AS replica,
    replication.version,
    replication.status
FROM replication_records replication
JOIN data_objects object
    ON object.object_id = replication.object_id
JOIN nodes node
    ON node.node_id = replication.replica_node_id
WHERE replication.status <> 'REPLICATED';


-- ==========================================================
-- 32. AGGREGATION AND PERFORMANCE REPORTING
-- ==========================================================

SELECT *
FROM v_cluster_health;


SELECT *
FROM v_request_performance
ORDER BY average_latency_ms DESC NULLS LAST;


-- Service failure rate.
SELECT
    service.service_name,

    COUNT(request.request_id) AS total_requests,

    COUNT(request.request_id) FILTER (
        WHERE request.status = 'FAILED'
    ) AS failed_requests,

    ROUND(
        100.0 *
        COUNT(request.request_id) FILTER (
            WHERE request.status = 'FAILED'
        ) /
        NULLIF(COUNT(request.request_id), 0),
        2
    ) AS failure_percentage

FROM services service
LEFT JOIN distributed_requests request
    ON request.service_id = service.service_id

GROUP BY
    service.service_id,
    service.service_name;


-- ==========================================================
-- 33. CIRCUIT BREAKER REPORT
-- ==========================================================

SELECT
    service.service_name,
    node.node_name,
    breaker.state,
    breaker.failure_count,
    breaker.failure_threshold,
    breaker.opened_at,
    breaker.recovery_timeout_seconds
FROM circuit_breakers breaker
JOIN service_instances instance
    ON instance.instance_id = breaker.instance_id
JOIN services service
    ON service.service_id = instance.service_id
JOIN nodes node
    ON node.node_id = instance.node_id
ORDER BY breaker.failure_count DESC;


-- ==========================================================
-- 34. EVENT DELIVERY REPORT
-- ==========================================================

SELECT
    event.event_type,
    service.service_name,
    delivery.status,
    delivery.attempts,
    delivery.max_attempts,
    delivery.error_message
FROM event_deliveries delivery
JOIN distributed_events event
    ON event.event_id = delivery.event_id
JOIN services service
    ON service.service_id = delivery.consumer_service_id
ORDER BY event.created_at DESC;


-- ==========================================================
-- 35. ELIGIBILITY EVALUATION
-- ==========================================================

SELECT
    service.service_id,
    service.service_name,
    is_service_available(service.service_id) AS eligible_for_routing
FROM services service
ORDER BY service.service_name;


-- ==========================================================
-- 36. DISTRIBUTED ARCHITECTURE SUMMARY
-- ==========================================================

SELECT
    cluster.cluster_name,
    cluster.architecture,

    COUNT(DISTINCT node.node_id) AS total_nodes,

    COUNT(DISTINCT service.service_id) AS total_services,

    COUNT(DISTINCT request.request_id) AS total_requests,

    COUNT(DISTINCT event.event_id) AS total_events

FROM clusters cluster

LEFT JOIN nodes node
    ON node.cluster_id = cluster.cluster_id

LEFT JOIN services service
    ON service.cluster_id = cluster.cluster_id

LEFT JOIN distributed_requests request
    ON request.cluster_id = cluster.cluster_id

LEFT JOIN distributed_events event
    ON event.cluster_id = cluster.cluster_id

GROUP BY
    cluster.cluster_id,
    cluster.cluster_name,
    cluster.architecture;


COMMIT;

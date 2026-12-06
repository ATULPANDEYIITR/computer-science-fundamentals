-- ============================================================
-- CAP THEOREM: DISTRIBUTED DATABASE MANAGEMENT AND ANALYSIS
-- PostgreSQL 15+
--
-- Domain:
--   Distributed clusters
--   Replicas
--   Network partitions
--   CP and AP policies
--   Strong and eventual consistency
--   Read/write operations
--   Quorum evaluation
--   Conflict reconciliation
--   Availability reporting
--
-- Execute using psql against a PostgreSQL database.
-- ============================================================

BEGIN;

DROP SCHEMA IF EXISTS cap_lab CASCADE;

CREATE SCHEMA cap_lab;

SET search_path TO cap_lab, public;

-- ------------------------------------------------------------
-- 1. ENUMERATED DOMAIN TYPES
-- ------------------------------------------------------------

CREATE TYPE availability_policy AS ENUM ('CP', 'AP');

CREATE TYPE consistency_mode AS ENUM (
    'STRONG',
    'EVENTUAL'
);

CREATE TYPE replica_status AS ENUM (
    'AVAILABLE',
    'UNAVAILABLE'
);

CREATE TYPE operation_type AS ENUM (
    'READ',
    'WRITE',
    'RECONCILIATION'
);

CREATE TYPE operation_status AS ENUM (
    'SUCCESS',
    'UNAVAILABLE',
    'REJECTED',
    'CONFLICT'
);

CREATE TYPE partition_status AS ENUM (
    'ACTIVE',
    'HEALED'
);

-- ------------------------------------------------------------
-- 2. DISTRIBUTED CLUSTERS
-- ------------------------------------------------------------

CREATE TABLE clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_name VARCHAR(150) NOT NULL UNIQUE,

    policy availability_policy NOT NULL,

    consistency consistency_mode NOT NULL,

    total_replicas INTEGER NOT NULL
        CHECK (total_replicas >= 3),

    quorum_size INTEGER GENERATED ALWAYS AS (
        total_replicas / 2 + 1
    ) STORED,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (total_replicas % 2 = 1)
);

-- ------------------------------------------------------------
-- 3. REPLICAS
-- ------------------------------------------------------------

CREATE TABLE replicas (
    replica_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    replica_name VARCHAR(100) NOT NULL,

    status replica_status NOT NULL DEFAULT 'AVAILABLE',

    region VARCHAR(100) NOT NULL,

    last_heartbeat TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(cluster_id, replica_name),

    UNIQUE(cluster_id, replica_id)
);

CREATE INDEX idx_replicas_cluster_status
    ON replicas(cluster_id, status);

-- ------------------------------------------------------------
-- 4. REPLICA DATA
-- ------------------------------------------------------------

CREATE TABLE replica_data (
    cluster_id BIGINT NOT NULL,
    replica_id BIGINT NOT NULL,

    data_key VARCHAR(200) NOT NULL,

    data_value JSONB NOT NULL,

    version BIGINT NOT NULL DEFAULT 1
        CHECK (version >= 1),

    logical_clock BIGINT NOT NULL DEFAULT 1
        CHECK (logical_clock >= 1),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    operation_id UUID NOT NULL,

    PRIMARY KEY(replica_id, data_key),

    FOREIGN KEY(cluster_id, replica_id)
        REFERENCES replicas(cluster_id, replica_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_replica_data_cluster_key
    ON replica_data(cluster_id, data_key);

CREATE INDEX idx_replica_data_version
    ON replica_data(data_key, version DESC);

-- ------------------------------------------------------------
-- 5. NETWORK PARTITIONS
-- ------------------------------------------------------------

CREATE TABLE network_partitions (
    partition_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    partition_name VARCHAR(150) NOT NULL,

    status partition_status NOT NULL DEFAULT 'ACTIVE',

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    healed_at TIMESTAMPTZ,

    UNIQUE(cluster_id, partition_name),

    CHECK (
        (status = 'ACTIVE' AND healed_at IS NULL)
        OR
        (status = 'HEALED' AND healed_at IS NOT NULL)
    )
);

CREATE TABLE partition_members (
    partition_id BIGINT NOT NULL
        REFERENCES network_partitions(partition_id)
        ON DELETE CASCADE,

    replica_id BIGINT NOT NULL
        REFERENCES replicas(replica_id)
        ON DELETE CASCADE,

    partition_group VARCHAR(20) NOT NULL
        CHECK (partition_group IN ('A', 'B')),

    PRIMARY KEY(partition_id, replica_id)
);

CREATE INDEX idx_partition_status
    ON network_partitions(cluster_id, status);

-- ------------------------------------------------------------
-- 6. DISTRIBUTED OPERATIONS
-- ------------------------------------------------------------

CREATE TABLE operations (
    operation_id UUID PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    replica_id BIGINT NOT NULL,

    operation operation_type NOT NULL,

    data_key VARCHAR(200) NOT NULL,

    requested_value JSONB,

    result_value JSONB,

    status operation_status NOT NULL,

    acknowledgements INTEGER NOT NULL DEFAULT 0
        CHECK (acknowledgements >= 0),

    required_quorum INTEGER NOT NULL
        CHECK (required_quorum >= 1),

    error_message TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    FOREIGN KEY(cluster_id, replica_id)
        REFERENCES replicas(cluster_id, replica_id)
);

CREATE INDEX idx_operations_cluster_time
    ON operations(cluster_id, created_at DESC);

CREATE INDEX idx_operations_failed
    ON operations(cluster_id, status)
    WHERE status <> 'SUCCESS';

-- ------------------------------------------------------------
-- 7. CONFLICT HISTORY
-- ------------------------------------------------------------

CREATE TABLE reconciliation_history (
    reconciliation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id),

    data_key VARCHAR(200) NOT NULL,

    winning_replica_id BIGINT NOT NULL
        REFERENCES replicas(replica_id),

    selected_version BIGINT NOT NULL,

    conflict_count INTEGER NOT NULL DEFAULT 0,

    resolution_strategy VARCHAR(50) NOT NULL,

    reconciled_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- 8. REPLICA COUNT INTEGRITY
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_replica_count()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    expected_count INTEGER;
    actual_count INTEGER;
BEGIN
    SELECT total_replicas
    INTO expected_count
    FROM clusters
    WHERE cluster_id = NEW.cluster_id;

    IF expected_count IS NULL THEN
        RAISE EXCEPTION 'Cluster does not exist.';
    END IF;

    SELECT COUNT(*)
    INTO actual_count
    FROM replicas
    WHERE cluster_id = NEW.cluster_id;

    IF actual_count >= expected_count THEN
        RAISE EXCEPTION
            'Cluster replica capacity exceeded.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_replica_count
BEFORE INSERT ON replicas
FOR EACH ROW
EXECUTE FUNCTION validate_replica_count();

-- ------------------------------------------------------------
-- 9. ACTIVE PARTITION MEMBERSHIP VALIDATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_partition_member()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    partition_cluster BIGINT;
    replica_cluster BIGINT;
    current_group_count INTEGER;
BEGIN
    SELECT cluster_id
    INTO partition_cluster
    FROM network_partitions
    WHERE partition_id = NEW.partition_id
      AND status = 'ACTIVE';

    IF partition_cluster IS NULL THEN
        RAISE EXCEPTION
            'Partition does not exist or is already healed.';
    END IF;

    SELECT cluster_id
    INTO replica_cluster
    FROM replicas
    WHERE replica_id = NEW.replica_id;

    IF replica_cluster <> partition_cluster THEN
        RAISE EXCEPTION
            'Replica belongs to another cluster.';
    END IF;

    SELECT COUNT(*)
    INTO current_group_count
    FROM partition_members
    WHERE partition_id = NEW.partition_id
      AND partition_group = NEW.partition_group;

    IF current_group_count > 0 THEN
        -- Membership is permitted for the same group.
        NULL;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_partition_member
BEFORE INSERT ON partition_members
FOR EACH ROW
EXECUTE FUNCTION validate_partition_member();

-- ------------------------------------------------------------
-- 10. REPLICA REACHABILITY
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION get_reachable_replicas(
    p_cluster_id BIGINT,
    p_coordinator_id BIGINT
)
RETURNS TABLE (
    replica_id BIGINT,
    replica_name VARCHAR(100)
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM replicas
        WHERE replicas.replica_id = p_coordinator_id
          AND replicas.cluster_id = p_cluster_id
          AND status = 'AVAILABLE'
    ) THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT r.replica_id, r.replica_name
    FROM replicas r
    WHERE r.cluster_id = p_cluster_id
      AND r.status = 'AVAILABLE'
      AND (
          r.replica_id = p_coordinator_id
          OR NOT EXISTS (
              SELECT 1
              FROM network_partitions np
              JOIN partition_members pm1
                ON pm1.partition_id = np.partition_id
              JOIN partition_members pm2
                ON pm2.partition_id = np.partition_id
              WHERE np.cluster_id = p_cluster_id
                AND np.status = 'ACTIVE'
                AND pm1.replica_id = p_coordinator_id
                AND pm2.replica_id = r.replica_id
                AND pm1.partition_group <> pm2.partition_group
          )
      );
END;
$$;

-- ------------------------------------------------------------
-- 11. CAP REQUEST EVALUATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_request(
    p_cluster_id BIGINT,
    p_coordinator_id BIGINT,
    p_operation operation_type,
    p_data_key VARCHAR(200),
    p_value JSONB DEFAULT NULL
)
RETURNS TABLE (
    result_status operation_status,
    result_message TEXT,
    reachable_count BIGINT,
    required_quorum INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_policy availability_policy;
    v_consistency consistency_mode;
    v_quorum INTEGER;
    v_reachable BIGINT;
    v_coordinator_available BOOLEAN;
BEGIN
    IF p_data_key IS NULL
       OR LENGTH(TRIM(p_data_key)) = 0
       OR LENGTH(p_data_key) > 200 THEN

        RETURN QUERY
        SELECT
            'REJECTED'::operation_status,
            'Invalid data key.'::TEXT,
            0::BIGINT,
            0;

        RETURN;
    END IF;

    SELECT policy, consistency, quorum_size
    INTO v_policy, v_consistency, v_quorum
    FROM clusters
    WHERE cluster_id = p_cluster_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown cluster.';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM replicas
        WHERE replica_id = p_coordinator_id
          AND cluster_id = p_cluster_id
          AND status = 'AVAILABLE'
    )
    INTO v_coordinator_available;

    IF NOT v_coordinator_available THEN
        RETURN QUERY
        SELECT
            'UNAVAILABLE'::operation_status,
            'Coordinator unavailable.'::TEXT,
            0::BIGINT,
            v_quorum;

        RETURN;
    END IF;

    SELECT COUNT(*)
    INTO v_reachable
    FROM get_reachable_replicas(
        p_cluster_id,
        p_coordinator_id
    );

    IF v_consistency = 'STRONG'
       AND v_reachable < v_quorum THEN

        RETURN QUERY
        SELECT
            'UNAVAILABLE'::operation_status,
            'Strong consistency quorum unavailable.'::TEXT,
            v_reachable,
            v_quorum;

        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        'SUCCESS'::operation_status,
        CASE
            WHEN v_policy = 'CP'
                THEN 'CP request passed quorum evaluation.'
            ELSE 'AP request accepted by reachable replicas.'
        END,
        v_reachable,
        v_quorum;
END;
$$;

-- ------------------------------------------------------------
-- 12. SAFE REPLICA WRITE PROCEDURE
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE execute_write(
    p_cluster_id BIGINT,
    p_coordinator_id BIGINT,
    p_data_key VARCHAR(200),
    p_value JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status operation_status;
    v_message TEXT;
    v_reachable BIGINT;
    v_quorum INTEGER;
    v_operation_id UUID := gen_random_uuid();
    v_version BIGINT;
    v_logical_clock BIGINT;
    v_replica RECORD;
BEGIN
    IF p_value IS NULL THEN
        RAISE EXCEPTION 'Write value cannot be NULL.';
    END IF;

    SELECT
        result_status,
        result_message,
        reachable_count,
        required_quorum
    INTO
        v_status,
        v_message,
        v_reachable,
        v_quorum
    FROM evaluate_request(
        p_cluster_id,
        p_coordinator_id,
        'WRITE',
        p_data_key,
        p_value
    );

    IF v_status <> 'SUCCESS' THEN
        INSERT INTO operations (
            operation_id,
            cluster_id,
            replica_id,
            operation,
            data_key,
            requested_value,
            status,
            required_quorum,
            error_message
        )
        VALUES (
            v_operation_id,
            p_cluster_id,
            p_coordinator_id,
            'WRITE',
            p_data_key,
            p_value,
            v_status,
            v_quorum,
            v_message
        );

        RAISE NOTICE 'Write rejected: %', v_message;
        RETURN;
    END IF;

    SELECT COALESCE(MAX(version), 0) + 1
    INTO v_version
    FROM replica_data
    WHERE cluster_id = p_cluster_id
      AND data_key = p_data_key;

    SELECT COALESCE(MAX(logical_clock), 0) + 1
    INTO v_logical_clock
    FROM replica_data
    WHERE cluster_id = p_cluster_id
      AND data_key = p_data_key;

    -- Each replica update and the operation record are atomic
    -- within the caller's PostgreSQL transaction.
    FOR v_replica IN
        SELECT replica_id
        FROM get_reachable_replicas(
            p_cluster_id,
            p_coordinator_id
        )
    LOOP
        INSERT INTO replica_data (
            cluster_id,
            replica_id,
            data_key,
            data_value,
            version,
            logical_clock,
            operation_id
        )
        VALUES (
            p_cluster_id,
            v_replica.replica_id,
            p_data_key,
            p_value,
            v_version,
            v_logical_clock,
            v_operation_id
        )
        ON CONFLICT (replica_id, data_key)
        DO UPDATE SET
            data_value = EXCLUDED.data_value,
            version = EXCLUDED.version,
            logical_clock = EXCLUDED.logical_clock,
            updated_at = NOW(),
            operation_id = EXCLUDED.operation_id;
    END LOOP;

    INSERT INTO operations (
        operation_id,
        cluster_id,
        replica_id,
        operation,
        data_key,
        requested_value,
        result_value,
        status,
        acknowledgements,
        required_quorum
    )
    VALUES (
        v_operation_id,
        p_cluster_id,
        p_coordinator_id,
        'WRITE',
        p_data_key,
        p_value,
        p_value,
        'SUCCESS',
        v_reachable,
        v_quorum
    );

    RAISE NOTICE
        'Write committed. Version: %, acknowledgements: %',
        v_version,
        v_reachable;
END;
$$;

-- ------------------------------------------------------------
-- 13. REPLICA RECONCILIATION
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE reconcile_cluster(
    p_cluster_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_key RECORD;
    v_winner RECORD;
    v_conflict_count INTEGER;
    v_operation_id UUID;
BEGIN
    IF EXISTS (
        SELECT 1
        FROM network_partitions
        WHERE cluster_id = p_cluster_id
          AND status = 'ACTIVE'
    ) THEN
        RAISE EXCEPTION
            'Active network partitions prevent reconciliation.';
    END IF;

    FOR v_key IN
        SELECT DISTINCT rd.data_key
        FROM replica_data rd
        JOIN replicas r USING (replica_id)
        WHERE rd.cluster_id = p_cluster_id
          AND r.status = 'AVAILABLE'
    LOOP
        SELECT
            rd.replica_id,
            rd.data_value,
            rd.version,
            rd.logical_clock,
            rd.operation_id
        INTO v_winner
        FROM replica_data rd
        JOIN replicas r USING (replica_id)
        WHERE rd.cluster_id = p_cluster_id
          AND rd.data_key = v_key.data_key
          AND r.status = 'AVAILABLE'
        ORDER BY
            rd.version DESC,
            rd.logical_clock DESC,
            rd.operation_id DESC
        LIMIT 1;

        SELECT COUNT(DISTINCT data_value)
        INTO v_conflict_count
        FROM replica_data rd
        JOIN replicas r USING (replica_id)
        WHERE rd.cluster_id = p_cluster_id
          AND rd.data_key = v_key.data_key
          AND r.status = 'AVAILABLE';

        UPDATE replica_data rd
        SET
            data_value = v_winner.data_value,
            version = v_winner.version,
            logical_clock = v_winner.logical_clock,
            operation_id = v_winner.operation_id,
            updated_at = NOW()
        FROM replicas r
        WHERE rd.replica_id = r.replica_id
          AND rd.cluster_id = p_cluster_id
          AND rd.data_key = v_key.data_key
          AND r.status = 'AVAILABLE';

        INSERT INTO reconciliation_history (
            cluster_id,
            data_key,
            winning_replica_id,
            selected_version,
            conflict_count,
            resolution_strategy
        )
        VALUES (
            p_cluster_id,
            v_key.data_key,
            v_winner.replica_id,
            v_winner.version,
            GREATEST(v_conflict_count - 1, 0),
            'VERSION_LOGICAL_CLOCK_LAST_WRITER_WINS'
        );

        v_operation_id := gen_random_uuid();

        INSERT INTO operations (
            operation_id,
            cluster_id,
            replica_id,
            operation,
            data_key,
            result_value,
            status,
            acknowledgements,
            required_quorum
        )
        VALUES (
            v_operation_id,
            p_cluster_id,
            v_winner.replica_id,
            'RECONCILIATION',
            v_key.data_key,
            v_winner.data_value,
            'SUCCESS',
            (
                SELECT COUNT(*)
                FROM replicas
                WHERE cluster_id = p_cluster_id
                  AND status = 'AVAILABLE'
            ),
            (
                SELECT quorum_size
                FROM clusters
                WHERE cluster_id = p_cluster_id
            )
        );
    END LOOP;
END;
$$;

-- ------------------------------------------------------------
-- 14. AVAILABILITY REPORT
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW cluster_availability_report AS
SELECT
    c.cluster_id,
    c.cluster_name,
    c.policy,
    c.consistency,
    c.total_replicas,
    c.quorum_size,
    COUNT(r.replica_id) AS registered_replicas,
    COUNT(r.replica_id) FILTER (
        WHERE r.status = 'AVAILABLE'
    ) AS available_replicas,
    COUNT(r.replica_id) FILTER (
        WHERE r.status = 'UNAVAILABLE'
    ) AS unavailable_replicas,
    COUNT(DISTINCT np.partition_id) FILTER (
        WHERE np.status = 'ACTIVE'
    ) AS active_partitions
FROM clusters c
LEFT JOIN replicas r
    ON r.cluster_id = c.cluster_id
LEFT JOIN network_partitions np
    ON np.cluster_id = c.cluster_id
GROUP BY
    c.cluster_id,
    c.cluster_name,
    c.policy,
    c.consistency,
    c.total_replicas,
    c.quorum_size;

-- ------------------------------------------------------------
-- 15. REQUEST PERFORMANCE REPORT
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW operation_performance_report AS
SELECT
    c.cluster_name,
    o.operation,
    o.status,
    COUNT(*) AS operation_count,
    AVG(o.acknowledgements) AS average_acknowledgements,
    MAX(o.created_at) AS last_operation
FROM operations o
JOIN clusters c USING (cluster_id)
GROUP BY
    c.cluster_name,
    o.operation,
    o.status;

-- ------------------------------------------------------------
-- 16. SAMPLE CLUSTERS
-- ------------------------------------------------------------

INSERT INTO clusters (
    cluster_name,
    policy,
    consistency,
    total_replicas
)
VALUES
(
    'Banking Ledger',
    'CP',
    'STRONG',
    3
),
(
    'Shopping Cart',
    'AP',
    'EVENTUAL',
    3
),
(
    'Inventory Management',
    'CP',
    'STRONG',
    5
);

-- ------------------------------------------------------------
-- 17. SAMPLE REPLICAS
-- ------------------------------------------------------------

INSERT INTO replicas (
    cluster_id,
    replica_name,
    region
)
SELECT
    c.cluster_id,
    'replica-' || n,
    CASE n
        WHEN 1 THEN 'Mumbai'
        WHEN 2 THEN 'Delhi'
        WHEN 3 THEN 'Bengaluru'
        WHEN 4 THEN 'Hyderabad'
        ELSE 'Chennai'
    END
FROM clusters c
CROSS JOIN generate_series(
    1,
    5
) AS n
WHERE n <= c.total_replicas;

-- ------------------------------------------------------------
-- 18. INITIAL BANKING DATA
-- ------------------------------------------------------------

INSERT INTO replica_data (
    cluster_id,
    replica_id,
    data_key,
    data_value,
    version,
    logical_clock,
    operation_id
)
SELECT
    c.cluster_id,
    r.replica_id,
    'account-100',
    '{"balance": 10000}'::JSONB,
    1,
    1,
    '10000000-0000-4000-8000-000000000001'::UUID
FROM clusters c
JOIN replicas r USING (cluster_id)
WHERE c.cluster_name = 'Banking Ledger';

-- ------------------------------------------------------------
-- 19. INITIAL SHOPPING DATA
-- ------------------------------------------------------------

INSERT INTO replica_data (
    cluster_id,
    replica_id,
    data_key,
    data_value,
    version,
    logical_clock,
    operation_id
)
SELECT
    c.cluster_id,
    r.replica_id,
    'cart-100',
    '{"items": ["book"]}'::JSONB,
    1,
    1,
    '20000000-0000-4000-8000-000000000001'::UUID
FROM clusters c
JOIN replicas r USING (cluster_id)
WHERE c.cluster_name = 'Shopping Cart';

-- ------------------------------------------------------------
-- 20. INITIAL PARTITION
-- ------------------------------------------------------------

INSERT INTO network_partitions (
    cluster_id,
    partition_name
)
SELECT
    cluster_id,
    'banking-network-isolation'
FROM clusters
WHERE cluster_name = 'Banking Ledger';

INSERT INTO partition_members (
    partition_id,
    replica_id,
    partition_group
)
SELECT
    np.partition_id,
    r.replica_id,
    CASE
        WHEN r.replica_name = 'replica-1'
            THEN 'A'
        ELSE 'B'
    END
FROM network_partitions np
JOIN replicas r
    ON r.cluster_id = np.cluster_id
WHERE np.partition_name = 'banking-network-isolation';

-- ------------------------------------------------------------
-- 21. DEMONSTRATE CP AND AP REQUEST EVALUATION
-- ------------------------------------------------------------

-- Banking minority partition: unavailable under strong consistency.
SELECT *
FROM evaluate_request(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Banking Ledger'
    ),
    (
        SELECT replica_id
        FROM replicas
        WHERE replica_name = 'replica-1'
          AND cluster_id = (
              SELECT cluster_id
              FROM clusters
              WHERE cluster_name = 'Banking Ledger'
          )
    ),
    'WRITE',
    'account-100',
    '{"balance": 9000}'::JSONB
);

-- Banking majority partition: sufficient quorum.
SELECT *
FROM evaluate_request(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Banking Ledger'
    ),
    (
        SELECT replica_id
        FROM replicas
        WHERE replica_name = 'replica-2'
          AND cluster_id = (
              SELECT cluster_id
              FROM clusters
              WHERE cluster_name = 'Banking Ledger'
          )
    ),
    'WRITE',
    'account-100',
    '{"balance": 9500}'::JSONB
);

-- AP shopping partition: reachable replicas can accept writes.
SELECT *
FROM evaluate_request(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Shopping Cart'
    ),
    (
        SELECT replica_id
        FROM replicas
        WHERE replica_name = 'replica-1'
          AND cluster_id = (
              SELECT cluster_id
              FROM clusters
              WHERE cluster_name = 'Shopping Cart'
          )
    ),
    'WRITE',
    'cart-100',
    '{"items": ["book", "pen"]}'::JSONB
);

-- ------------------------------------------------------------
-- 22. TRANSACTIONAL WRITE EXAMPLE
-- ------------------------------------------------------------

-- Banking partition currently permits the majority group.
CALL execute_write(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Banking Ledger'
    ),
    (
        SELECT replica_id
        FROM replicas
        WHERE replica_name = 'replica-2'
          AND cluster_id = (
              SELECT cluster_id
              FROM clusters
              WHERE cluster_name = 'Banking Ledger'
          )
    ),
    'account-100',
    '{"balance": 9500}'::JSONB
);

-- AP partition permits a write from the isolated replica.
CALL execute_write(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Shopping Cart'
    ),
    (
        SELECT replica_id
        FROM replicas
        WHERE replica_name = 'replica-1'
          AND cluster_id = (
              SELECT cluster_id
              FROM clusters
              WHERE cluster_name = 'Shopping Cart'
          )
    ),
    'cart-100',
    '{"items": ["book", "pen"]}'::JSONB
);

-- ------------------------------------------------------------
-- 23. SIMULATE AN AP CONFLICT
-- ------------------------------------------------------------

-- Second partition independently changes the shopping cart.
INSERT INTO replica_data (
    cluster_id,
    replica_id,
    data_key,
    data_value,
    version,
    logical_clock,
    operation_id
)
SELECT
    c.cluster_id,
    r.replica_id,
    'cart-100',
    '{"items": ["book", "laptop"]}'::JSONB,
    2,
    2,
    '30000000-0000-4000-8000-000000000001'::UUID
FROM clusters c
JOIN replicas r USING (cluster_id)
WHERE c.cluster_name = 'Shopping Cart'
  AND r.replica_name = 'replica-2'
ON CONFLICT (replica_id, data_key)
DO UPDATE SET
    data_value = EXCLUDED.data_value,
    version = EXCLUDED.version,
    logical_clock = EXCLUDED.logical_clock,
    operation_id = EXCLUDED.operation_id,
    updated_at = NOW();

-- ------------------------------------------------------------
-- 24. REPAIR THE BANKING NETWORK
-- ------------------------------------------------------------

UPDATE network_partitions
SET
    status = 'HEALED',
    healed_at = NOW()
WHERE partition_name = 'banking-network-isolation'
  AND status = 'ACTIVE';

-- ------------------------------------------------------------
-- 25. RECONCILE CLUSTERS
-- ------------------------------------------------------------

CALL reconcile_cluster(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Banking Ledger'
    )
);

CALL reconcile_cluster(
    (
        SELECT cluster_id
        FROM clusters
        WHERE cluster_name = 'Shopping Cart'
    )
);

-- ------------------------------------------------------------
-- 26. RETRIEVAL QUERIES
-- ------------------------------------------------------------

SELECT
    c.cluster_name,
    r.replica_name,
    rd.data_key,
    rd.data_value,
    rd.version,
    rd.updated_at
FROM replica_data rd
JOIN replicas r USING (replica_id)
JOIN clusters c USING (cluster_id)
ORDER BY
    c.cluster_name,
    rd.data_key,
    r.replica_name;

-- ------------------------------------------------------------
-- 27. VALIDATION QUERIES
-- ------------------------------------------------------------

-- Verify that registered replica counts match configuration.
SELECT
    c.cluster_name,
    c.total_replicas,
    COUNT(r.replica_id) AS actual_replicas,
    COUNT(r.replica_id) = c.total_replicas AS valid_count
FROM clusters c
LEFT JOIN replicas r USING (cluster_id)
GROUP BY
    c.cluster_id,
    c.cluster_name,
    c.total_replicas;

-- Identify clusters with insufficient available replicas.
SELECT
    cluster_name,
    policy,
    consistency,
    available_replicas,
    quorum_size,
    available_replicas >= quorum_size AS has_quorum
FROM cluster_availability_report;

-- ------------------------------------------------------------
-- 28. AGGREGATION QUERIES
-- ------------------------------------------------------------

SELECT
    policy,
    consistency,
    COUNT(*) AS cluster_count,
    SUM(total_replicas) AS total_replicas
FROM clusters
GROUP BY policy, consistency
ORDER BY policy, consistency;

SELECT
    cluster_name,
    operation,
    status,
    operation_count,
    average_acknowledgements
FROM operation_performance_report
ORDER BY cluster_name, operation, status;

-- ------------------------------------------------------------
-- 29. EVALUATION QUERIES
-- ------------------------------------------------------------

-- Evaluate every available replica as a possible coordinator.
SELECT
    c.cluster_name,
    r.replica_name,
    e.result_status,
    e.result_message,
    e.reachable_count,
    e.required_quorum
FROM clusters c
JOIN replicas r USING (cluster_id)
CROSS JOIN LATERAL evaluate_request(
    c.cluster_id,
    r.replica_id,
    'READ',
    'account-100',
    NULL
) e
ORDER BY c.cluster_name, r.replica_name;

-- ------------------------------------------------------------
-- 30. WORKFLOW REPORTING
-- ------------------------------------------------------------

SELECT
    c.cluster_name,
    o.operation_id,
    o.operation,
    o.data_key,
    o.status,
    o.acknowledgements,
    o.required_quorum,
    o.error_message,
    o.created_at
FROM operations o
JOIN clusters c USING (cluster_id)
ORDER BY o.created_at DESC;

-- ------------------------------------------------------------
-- 31. CONFLICT RECONCILIATION REPORT
-- ------------------------------------------------------------

SELECT
    c.cluster_name,
    h.data_key,
    r.replica_name AS winning_replica,
    h.selected_version,
    h.conflict_count,
    h.resolution_strategy,
    h.reconciled_at
FROM reconciliation_history h
JOIN clusters c USING (cluster_id)
JOIN replicas r
    ON r.replica_id = h.winning_replica_id
ORDER BY h.reconciled_at DESC;

-- ------------------------------------------------------------
-- 32. JSONB DATA ANALYSIS
-- ------------------------------------------------------------

SELECT
    c.cluster_name,
    rd.data_key,
    rd.data_value -> 'balance' AS account_balance,
    rd.data_value -> 'items' AS cart_items
FROM replica_data rd
JOIN clusters c USING (cluster_id)
WHERE rd.data_value ? 'balance'
   OR rd.data_value ? 'items';

-- ------------------------------------------------------------
-- 33. TRANSACTION COMPLETION
-- ------------------------------------------------------------

COMMIT;

-- ------------------------------------------------------------
-- 34. OPERATIONAL NOTES
-- ------------------------------------------------------------
--
-- CAP is a property of distributed request behavior during
-- network partitions, not a permanent choice of two features.
--
-- This schema provides a deterministic educational simulator.
--
-- Important production distinctions:
--
-- 1. PostgreSQL transactions provide atomic database changes,
--    not distributed consensus across independent databases.
--
-- 2. The simulated CP quorum is not Raft or Paxos.
--
-- 3. A production system must handle leader election,
--    durable replication, write ordering, and crash recovery.
--
-- 4. Last-writer-wins can lose concurrent application updates.
--    Financial systems generally require stronger conflict rules.
--
-- 5. Eventual consistency requires explicit convergence,
--    conflict resolution, and application-level semantics.
--
-- 6. Real network partitions require transport-level monitoring
--    and failure detection rather than database membership alone.
--
-- 7. Availability measurements should include request latency,
--    timeouts, retries, and successful-response rates.
--
-- ============================================================

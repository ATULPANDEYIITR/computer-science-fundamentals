/*
    CONCURRENCY CONTROL ANALYZER
    PostgreSQL 14+

    Features:
    1. Transaction history management
    2. Shared and exclusive lock compatibility
    3. Two-Phase Locking analysis
    4. Conflict serializability
    5. Dirty-read detection
    6. Non-repeatable-read detection
    7. Isolation-level configuration
    8. MVCC version visibility
    9. Database-native transaction demonstrations

    Run:
        psql -U postgres -d concurrency_db -f concurrency.sql
*/

CREATE SCHEMA IF NOT EXISTS concurrency_control;

SET search_path TO concurrency_control, public;

-- -----------------------------------------------------
-- 1. TRANSACTION METADATA
-- -----------------------------------------------------

CREATE TABLE IF NOT EXISTS transactions (
    transaction_id VARCHAR(100) PRIMARY KEY,
    isolation_level VARCHAR(30) NOT NULL DEFAULT 'SERIALIZABLE',
    transaction_status VARCHAR(15) NOT NULL DEFAULT 'ACTIVE',
    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_isolation_level CHECK (
        isolation_level IN (
            'READ_UNCOMMITTED',
            'READ_COMMITTED',
            'REPEATABLE_READ',
            'SERIALIZABLE'
        )
    ),

    CONSTRAINT valid_transaction_status CHECK (
        transaction_status IN ('ACTIVE', 'COMMITTED', 'ABORTED')
    )
);

-- -----------------------------------------------------
-- 2. TRANSACTION HISTORY
-- -----------------------------------------------------

CREATE TABLE IF NOT EXISTS transaction_history (
    operation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    transaction_id VARCHAR(100) NOT NULL
        REFERENCES transactions(transaction_id),

    operation_type CHAR(1) NOT NULL,

    data_item VARCHAR(100),

    operation_value BIGINT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_operation CHECK (
        operation_type IN ('R', 'W', 'C', 'A')
    ),

    CONSTRAINT valid_operation_data CHECK (
        (
            operation_type IN ('R', 'W')
            AND data_item IS NOT NULL
            AND LENGTH(data_item) > 0
        )
        OR
        (
            operation_type IN ('C', 'A')
            AND data_item IS NULL
        )
    ),

    CONSTRAINT valid_write_value CHECK (
        operation_type <> 'W'
        OR operation_value IS NOT NULL
    )
);

CREATE INDEX IF NOT EXISTS idx_history_item
ON transaction_history(data_item, operation_id);

CREATE INDEX IF NOT EXISTS idx_history_transaction
ON transaction_history(transaction_id, operation_id);

-- -----------------------------------------------------
-- 3. LOCK TABLE
-- -----------------------------------------------------

CREATE TABLE IF NOT EXISTS transaction_locks (
    lock_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    transaction_id VARCHAR(100) NOT NULL
        REFERENCES transactions(transaction_id),

    data_item VARCHAR(100) NOT NULL,

    lock_mode CHAR(1) NOT NULL,

    acquired_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    released_at TIMESTAMPTZ,

    CONSTRAINT valid_lock_mode CHECK (lock_mode IN ('S', 'X'))
);

CREATE INDEX IF NOT EXISTS idx_active_locks
ON transaction_locks(data_item)
WHERE released_at IS NULL;

-- -----------------------------------------------------
-- 4. MVCC VERSION STORE
-- -----------------------------------------------------

CREATE TABLE IF NOT EXISTS mvcc_versions (
    version_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    data_item VARCHAR(100) NOT NULL,

    version_value BIGINT NOT NULL,

    created_timestamp BIGINT NOT NULL,

    committed BOOLEAN NOT NULL DEFAULT FALSE,

    CONSTRAINT valid_timestamp CHECK (created_timestamp >= 0),

    UNIQUE(data_item, created_timestamp)
);

CREATE INDEX IF NOT EXISTS idx_mvcc_visibility
ON mvcc_versions(data_item, created_timestamp DESC)
WHERE committed = TRUE;

-- -----------------------------------------------------
-- 5. REGISTER TRANSACTION
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION register_transaction(
    p_transaction_id VARCHAR,
    p_isolation_level VARCHAR DEFAULT 'SERIALIZABLE'
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_transaction_id IS NULL
       OR LENGTH(TRIM(p_transaction_id)) = 0
       OR LENGTH(p_transaction_id) > 100 THEN
        RAISE EXCEPTION 'Invalid transaction identifier';
    END IF;

    IF p_isolation_level NOT IN (
        'READ_UNCOMMITTED',
        'READ_COMMITTED',
        'REPEATABLE_READ',
        'SERIALIZABLE'
    ) THEN
        RAISE EXCEPTION 'Invalid isolation level';
    END IF;

    INSERT INTO transactions (
        transaction_id,
        isolation_level
    )
    VALUES (
        p_transaction_id,
        p_isolation_level
    );
END;
$$;

-- -----------------------------------------------------
-- 6. RECORD OPERATION
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION record_operation(
    p_transaction_id VARCHAR,
    p_operation CHAR(1),
    p_data_item VARCHAR DEFAULT NULL,
    p_value BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(15);
    v_id BIGINT;
BEGIN
    SELECT transaction_status
    INTO v_status
    FROM transactions
    WHERE transaction_id = p_transaction_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown transaction: %', p_transaction_id;
    END IF;

    IF v_status <> 'ACTIVE' THEN
        RAISE EXCEPTION 'Transaction is not active';
    END IF;

    IF p_operation NOT IN ('R', 'W', 'C', 'A') THEN
        RAISE EXCEPTION 'Invalid operation';
    END IF;

    IF p_operation IN ('R', 'W') THEN
        IF p_data_item IS NULL OR LENGTH(TRIM(p_data_item)) = 0 THEN
            RAISE EXCEPTION 'Data item is required';
        END IF;
    END IF;

    IF p_operation = 'W' AND p_value IS NULL THEN
        RAISE EXCEPTION 'Write value is required';
    END IF;

    INSERT INTO transaction_history (
        transaction_id,
        operation_type,
        data_item,
        operation_value
    )
    VALUES (
        p_transaction_id,
        p_operation,
        p_data_item,
        p_value
    )
    RETURNING operation_id INTO v_id;

    IF p_operation = 'C' THEN
        UPDATE transactions
        SET transaction_status = 'COMMITTED',
            completed_at = CURRENT_TIMESTAMP
        WHERE transaction_id = p_transaction_id;

    ELSIF p_operation = 'A' THEN
        UPDATE transactions
        SET transaction_status = 'ABORTED',
            completed_at = CURRENT_TIMESTAMP
        WHERE transaction_id = p_transaction_id;
    END IF;

    RETURN v_id;
END;
$$;

-- -----------------------------------------------------
-- 7. LOCK COMPATIBILITY
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION check_lock_compatibility()
RETURNS TABLE (
    requesting_transaction VARCHAR,
    conflicting_transaction VARCHAR,
    data_item VARCHAR,
    requested_mode CHAR(1),
    existing_mode CHAR(1)
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        requested.transaction_id,
        existing.transaction_id,
        requested.data_item,
        requested.lock_mode,
        existing.lock_mode
    FROM transaction_locks requested
    JOIN transaction_locks existing
      ON requested.data_item = existing.data_item
     AND requested.transaction_id <> existing.transaction_id
    WHERE requested.released_at IS NULL
      AND existing.released_at IS NULL
      AND (
          requested.lock_mode = 'X'
          OR existing.lock_mode = 'X'
      );
$$;

-- -----------------------------------------------------
-- 8. TWO-PHASE LOCKING ANALYSIS
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION analyze_two_phase_locking()
RETURNS TABLE (
    transaction_id VARCHAR,
    two_phase_compliant BOOLEAN,
    first_release TIMESTAMPTZ,
    first_later_acquisition TIMESTAMPTZ
)
LANGUAGE SQL
STABLE
AS $$
    WITH releases AS (
        SELECT
            transaction_id,
            MIN(released_at) AS release_time
        FROM transaction_locks
        WHERE released_at IS NOT NULL
        GROUP BY transaction_id
    ),
    reacquisitions AS (
        SELECT
            l.transaction_id,
            MIN(l.acquired_at) AS acquisition_time
        FROM transaction_locks l
        JOIN releases r
          ON r.transaction_id = l.transaction_id
        WHERE l.acquired_at > r.release_time
        GROUP BY l.transaction_id
    )
    SELECT
        t.transaction_id,
        (a.acquisition_time IS NULL) AS two_phase_compliant,
        r.release_time,
        a.acquisition_time
    FROM transactions t
    LEFT JOIN releases r
      ON t.transaction_id = r.transaction_id
    LEFT JOIN reacquisitions a
      ON t.transaction_id = a.transaction_id;
$$;

-- -----------------------------------------------------
-- 9. CONFLICT SERIALIZABILITY
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION analyze_serializability()
RETURNS TABLE (
    source_transaction VARCHAR,
    target_transaction VARCHAR,
    conflicting_item VARCHAR
)
LANGUAGE SQL
STABLE
AS $$
    SELECT DISTINCT
        first.transaction_id,
        second.transaction_id,
        first.data_item
    FROM transaction_history first
    JOIN transaction_history second
      ON first.data_item = second.data_item
     AND first.operation_id < second.operation_id
     AND first.transaction_id <> second.transaction_id
    WHERE first.operation_type IN ('R', 'W')
      AND second.operation_type IN ('R', 'W')
      AND (
          first.operation_type = 'W'
          OR second.operation_type = 'W'
      )
    ORDER BY first.transaction_id,
             second.transaction_id,
             first.data_item;
$$;

-- -----------------------------------------------------
-- 10. DIRTY READ DETECTION
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION detect_dirty_reads()
RETURNS TABLE (
    reader_transaction VARCHAR,
    writer_transaction VARCHAR,
    data_item VARCHAR,
    read_operation BIGINT
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        reader.transaction_id,
        writer.transaction_id,
        reader.data_item,
        reader.operation_id
    FROM transaction_history reader
    JOIN LATERAL (
        SELECT
            h.transaction_id,
            h.operation_id
        FROM transaction_history h
        WHERE h.data_item = reader.data_item
          AND h.operation_type = 'W'
          AND h.operation_id < reader.operation_id
        ORDER BY h.operation_id DESC
        LIMIT 1
    ) writer ON TRUE
    JOIN transactions writer_transaction
      ON writer_transaction.transaction_id = writer.transaction_id
    WHERE reader.operation_type = 'R'
      AND reader.transaction_id <> writer.transaction_id
      AND writer_transaction.transaction_status <> 'COMMITTED';
$$;

-- -----------------------------------------------------
-- 11. NON-REPEATABLE READ DETECTION
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION detect_nonrepeatable_reads()
RETURNS TABLE (
    reader_transaction VARCHAR,
    data_item VARCHAR,
    intervening_writer VARCHAR
)
LANGUAGE SQL
STABLE
AS $$
    SELECT DISTINCT
        first_read.transaction_id,
        first_read.data_item,
        writer.transaction_id
    FROM transaction_history first_read
    JOIN transaction_history writer
      ON writer.data_item = first_read.data_item
     AND writer.operation_id > first_read.operation_id
     AND writer.transaction_id <> first_read.transaction_id
     AND writer.operation_type = 'W'
    JOIN transaction_history second_read
      ON second_read.transaction_id = first_read.transaction_id
     AND second_read.data_item = first_read.data_item
     AND second_read.operation_type = 'R'
     AND second_read.operation_id > writer.operation_id
    WHERE first_read.operation_type = 'R';
$$;

-- -----------------------------------------------------
-- 12. MVCC SNAPSHOT READ
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION mvcc_snapshot_read(
    p_data_item VARCHAR,
    p_snapshot_timestamp BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_value BIGINT;
BEGIN
    IF p_data_item IS NULL OR p_snapshot_timestamp < 0 THEN
        RAISE EXCEPTION 'Invalid snapshot parameters';
    END IF;

    SELECT version_value
    INTO v_value
    FROM mvcc_versions
    WHERE data_item = p_data_item
      AND created_timestamp <= p_snapshot_timestamp
      AND committed = TRUE
    ORDER BY created_timestamp DESC
    LIMIT 1;

    RETURN v_value;
END;
$$;

-- -----------------------------------------------------
-- 13. SERIALIZABILITY SUMMARY
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION serializability_summary()
RETURNS TABLE (
    transaction_count BIGINT,
    dependency_count BIGINT,
    conflict_serializable BOOLEAN
)
LANGUAGE SQL
STABLE
AS $$
    WITH RECURSIVE
    edges AS (
        SELECT DISTINCT
            source_transaction AS source,
            target_transaction AS target
        FROM analyze_serializability()
    ),
    paths(source, target) AS (
        SELECT source, target FROM edges

        UNION

        SELECT paths.source, edges.target
        FROM paths
        JOIN edges ON paths.target = edges.source
    ),
    cycle_check AS (
        SELECT EXISTS (
            SELECT 1
            FROM paths
            WHERE source = target
        ) AS has_cycle
    )
    SELECT
        (SELECT COUNT(*) FROM transactions),
        (SELECT COUNT(*) FROM edges),
        NOT cycle_check.has_cycle
    FROM cycle_check;
$$;

-- -----------------------------------------------------
-- 14. ISOLATION LEVEL GUARANTEES
-- -----------------------------------------------------

CREATE OR REPLACE FUNCTION isolation_guarantees(
    p_level VARCHAR
)
RETURNS TABLE (
    dirty_read_prevention BOOLEAN,
    nonrepeatable_read_prevention BOOLEAN,
    phantom_prevention BOOLEAN
)
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_level NOT IN (
        'READ_UNCOMMITTED',
        'READ_COMMITTED',
        'REPEATABLE_READ',
        'SERIALIZABLE'
    ) THEN
        RAISE EXCEPTION 'Invalid isolation level';
    END IF;

    RETURN QUERY
    SELECT
        p_level <> 'READ_UNCOMMITTED',
        p_level IN ('REPEATABLE_READ', 'SERIALIZABLE'),
        p_level = 'SERIALIZABLE';
END;
$$;

-- -----------------------------------------------------
-- 15. DEMONSTRATION DATA
-- -----------------------------------------------------

INSERT INTO transactions (
    transaction_id,
    isolation_level
)
VALUES
    ('T1', 'SERIALIZABLE'),
    ('T2', 'SERIALIZABLE')
ON CONFLICT (transaction_id) DO NOTHING;

-- Record the schedule only when the transactions are new.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM transaction_history
        WHERE transaction_id = 'T1'
    ) THEN
        PERFORM record_operation('T1', 'W', 'ACCOUNT_A', 500);
        PERFORM record_operation('T1', 'C');
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM transaction_history
        WHERE transaction_id = 'T2'
    ) THEN
        PERFORM record_operation('T2', 'R', 'ACCOUNT_A');
        PERFORM record_operation('T2', 'W', 'ACCOUNT_B', 300);
        PERFORM record_operation('T2', 'C');
    END IF;
END;
$$;

-- MVCC versions.
INSERT INTO mvcc_versions (
    data_item,
    version_value,
    created_timestamp,
    committed
)
VALUES
    ('ACCOUNT_A', 1000, 1, TRUE),
    ('ACCOUNT_A', 500, 2, TRUE)
ON CONFLICT (data_item, created_timestamp) DO NOTHING;

-- -----------------------------------------------------
-- 16. REPORTS
-- -----------------------------------------------------

SELECT * FROM analyze_serializability();

SELECT * FROM serializability_summary();

SELECT * FROM detect_dirty_reads();

SELECT * FROM detect_nonrepeatable_reads();

SELECT * FROM analyze_two_phase_locking();

SELECT * FROM check_lock_compatibility();

SELECT * FROM isolation_guarantees('SERIALIZABLE');

SELECT mvcc_snapshot_read('ACCOUNT_A', 1)
    AS account_a_snapshot_value;

-- -----------------------------------------------------
-- 17. NATIVE POSTGRESQL CONCURRENCY DEMONSTRATION
-- -----------------------------------------------------

/*
    PostgreSQL uses MVCC internally.

    Execute the following examples in separate sessions
    to observe actual database concurrency behavior.

    SESSION 1:

    BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;

    SELECT * FROM concurrency_control.mvcc_versions
    WHERE data_item = 'ACCOUNT_A';

    SESSION 2:

    BEGIN;

    UPDATE concurrency_control.mvcc_versions
    SET version_value = 700
    WHERE data_item = 'ACCOUNT_A'
      AND created_timestamp = 2;

    COMMIT;

    SESSION 1:

    SELECT * FROM concurrency_control.mvcc_versions
    WHERE data_item = 'ACCOUNT_A';

    COMMIT;

    The first session retains its transaction snapshot.

    SERIALIZABLE EXAMPLE:

    BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    SELECT COUNT(*)
    FROM concurrency_control.transactions;

    COMMIT;

    LOCK EXAMPLE:

    BEGIN;

    LOCK TABLE concurrency_control.mvcc_versions
    IN SHARE ROW EXCLUSIVE MODE;

    COMMIT;

    Row-level locking example:

    BEGIN;

    SELECT *
    FROM concurrency_control.mvcc_versions
    WHERE data_item = 'ACCOUNT_A'
    FOR UPDATE;

    COMMIT;
*/

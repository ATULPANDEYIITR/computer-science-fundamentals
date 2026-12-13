/*
 * ACID TRANSACTIONS DEMONSTRATION
 * PostgreSQL 14+
 *
 * Demonstrates:
 * Atomicity, Consistency, Isolation and Durability.
 *
 * Run this script using psql.
 */

-- =========================================================
-- 1. DATABASE TABLES
-- =========================================================

CREATE TABLE IF NOT EXISTS bank_accounts (
    account_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_name VARCHAR(100) NOT NULL,
    balance NUMERIC(18, 2) NOT NULL DEFAULT 0,

    CONSTRAINT positive_balance
        CHECK (balance >= 0)
);

CREATE TABLE IF NOT EXISTS bank_transactions (
    transaction_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    source_account BIGINT NOT NULL
        REFERENCES bank_accounts(account_id),

    destination_account BIGINT NOT NULL
        REFERENCES bank_accounts(account_id),

    amount NUMERIC(18, 2) NOT NULL,

    status VARCHAR(20) NOT NULL DEFAULT 'COMMITTED',

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT positive_transaction_amount
        CHECK (amount > 0),

    CONSTRAINT different_accounts
        CHECK (source_account <> destination_account),

    CONSTRAINT valid_transaction_status
        CHECK (status IN ('COMMITTED'))
);

-- =========================================================
-- 2. INITIAL ACCOUNT DATA
-- =========================================================

INSERT INTO bank_accounts (account_id, owner_name, balance)
OVERRIDING SYSTEM VALUE
VALUES
    (1, 'Alice', 10000.00),
    (2, 'Bob', 5000.00)
ON CONFLICT (account_id) DO NOTHING;

-- =========================================================
-- 3. TRANSACTION FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION transfer_money(
    p_source BIGINT,
    p_destination BIGINT,
    p_amount NUMERIC,
    p_simulate_failure BOOLEAN DEFAULT FALSE
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_source_balance NUMERIC(18, 2);
    v_transaction_id BIGINT;
BEGIN

    -- Input validation.
    IF p_source IS NULL OR p_destination IS NULL THEN
        RAISE EXCEPTION 'Account IDs cannot be NULL.';
    END IF;

    IF p_source <= 0 OR p_destination <= 0 THEN
        RAISE EXCEPTION 'Account IDs must be positive.';
    END IF;

    IF p_source = p_destination THEN
        RAISE EXCEPTION 'Source and destination must differ.';
    END IF;

    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'Transfer amount must be positive.';
    END IF;

    IF p_amount <> ROUND(p_amount, 2) THEN
        RAISE EXCEPTION 'Maximum two decimal places are allowed.';
    END IF;

    -- Lock both account rows in a consistent order.
    -- This reduces deadlock risk for simultaneous transfers.
    PERFORM account_id
    FROM bank_accounts
    WHERE account_id IN (p_source, p_destination)
    ORDER BY account_id
    FOR UPDATE;

    IF NOT FOUND OR (
        SELECT COUNT(*)
        FROM bank_accounts
        WHERE account_id IN (p_source, p_destination)
    ) <> 2 THEN
        RAISE EXCEPTION 'One or both accounts do not exist.';
    END IF;

    SELECT balance
    INTO v_source_balance
    FROM bank_accounts
    WHERE account_id = p_source;

    IF v_source_balance < p_amount THEN
        RAISE EXCEPTION 'Insufficient funds.';
    END IF;

    -- Debit.
    UPDATE bank_accounts
    SET balance = balance - p_amount
    WHERE account_id = p_source;

    -- Failure injection to demonstrate atomicity.
    IF p_simulate_failure THEN
        RAISE EXCEPTION 'Simulated transaction failure.';
    END IF;

    -- Credit.
    UPDATE bank_accounts
    SET balance = balance + p_amount
    WHERE account_id = p_destination;

    -- Record successful transaction.
    INSERT INTO bank_transactions (
        source_account,
        destination_account,
        amount,
        status
    )
    VALUES (
        p_source,
        p_destination,
        p_amount,
        'COMMITTED'
    )
    RETURNING transaction_id INTO v_transaction_id;

    RETURN v_transaction_id;

END;
$$;

-- =========================================================
-- 4. SUCCESSFUL TRANSACTION
-- =========================================================

BEGIN;

SELECT transfer_money(
    1,
    2,
    500.00,
    FALSE
);

COMMIT;

-- =========================================================
-- 5. ROLLBACK DEMONSTRATION
-- =========================================================

BEGIN;

DO $$
BEGIN
    PERFORM transfer_money(
        1,
        2,
        200.00,
        TRUE
    );

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Transaction failed: %', SQLERRM;
END;
$$;

-- The failed operation is rolled back.
-- The outer transaction remains usable because the
-- exception was handled inside the DO block.
ROLLBACK;

-- =========================================================
-- 6. ISOLATION LEVEL DEMONSTRATION
-- =========================================================

BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;

SELECT account_id, owner_name, balance
FROM bank_accounts
ORDER BY account_id;

COMMIT;

-- =========================================================
-- 7. VERIFY ACCOUNT BALANCES
-- =========================================================

SELECT
    account_id,
    owner_name,
    balance
FROM bank_accounts
ORDER BY account_id;

-- =========================================================
-- 8. VERIFY TRANSACTION HISTORY
-- =========================================================

SELECT
    transaction_id,
    source_account,
    destination_account,
    amount,
    status,
    created_at
FROM bank_transactions
ORDER BY transaction_id;

-- =========================================================
-- 9. TRANSACTION SUMMARY
-- =========================================================

SELECT
    COUNT(*) AS total_committed_transactions,
    COALESCE(SUM(amount), 0) AS total_transferred
FROM bank_transactions;

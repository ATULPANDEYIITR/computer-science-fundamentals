/*
Day 116 - Concurrency and Parallelism Advanced.
Illustrative transaction schedule and lock compatibility catalog.
Use separate psql sessions to experiment with BEGIN, SELECT FOR UPDATE,
lock waits and transaction isolation on your own disposable test database.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day116;
CREATE TABLE IF NOT EXISTS cs_day116.accounts (
    account_id BIGINT PRIMARY KEY,
    balance NUMERIC(14,2) NOT NULL CHECK (balance >= 0),
    version BIGINT NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS cs_day116.transaction_schedule (
    step_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_id TEXT NOT NULL,
    operation TEXT NOT NULL,
    resource_name TEXT NOT NULL,
    lock_mode TEXT CHECK (lock_mode IN ('SHARED','EXCLUSIVE','NONE')),
    description TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS cs_day116.lock_compatibility (
    held_lock TEXT NOT NULL,
    requested_lock TEXT NOT NULL,
    compatible BOOLEAN NOT NULL,
    PRIMARY KEY(held_lock, requested_lock)
);
INSERT INTO cs_day116.accounts VALUES (1,1000,0),(2,500,0)
ON CONFLICT (account_id) DO NOTHING;
INSERT INTO cs_day116.lock_compatibility VALUES
('SHARED','SHARED',TRUE),('SHARED','EXCLUSIVE',FALSE),
('EXCLUSIVE','SHARED',FALSE),('EXCLUSIVE','EXCLUSIVE',FALSE)
ON CONFLICT DO NOTHING;
INSERT INTO cs_day116.transaction_schedule(transaction_id,operation,resource_name,lock_mode,description)
VALUES
('T1','BEGIN','account:1','NONE','Start transfer transaction'),
('T1','SELECT FOR UPDATE','account:1','EXCLUSIVE','Lock source account row'),
('T2','BEGIN','account:1','NONE','Concurrent transaction starts'),
('T2','UPDATE','account:1','EXCLUSIVE','Must wait while T1 holds conflicting row lock'),
('T1','COMMIT','account:1','NONE','Release row lock')
ON CONFLICT DO NOTHING;

-- Optimistic concurrency: update only if the observed version still matches.
UPDATE cs_day116.accounts
SET balance = balance - 100, version = version + 1
WHERE account_id = 1 AND version = 0;
SELECT * FROM cs_day116.accounts ORDER BY account_id;
SELECT * FROM cs_day116.lock_compatibility ORDER BY held_lock, requested_lock;
SELECT * FROM cs_day116.transaction_schedule ORDER BY step_id;
COMMIT;

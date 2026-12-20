/*
Day 108 - Database Internals (PostgreSQL)
These relations describe page metadata, buffer events and WAL concepts.
wal_records is a teaching model. PostgreSQL's actual WAL is server-managed.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day108;

CREATE TABLE IF NOT EXISTS cs_day108.storage_pages (
    page_id BIGINT PRIMARY KEY CHECK (page_id > 0),
    relation_name TEXT NOT NULL,
    row_count INTEGER NOT NULL DEFAULT 0 CHECK (row_count >= 0),
    page_lsn BIGINT NOT NULL DEFAULT 0 CHECK (page_lsn >= 0),
    is_dirty BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day108.wal_records (
    lsn BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_id BIGINT NOT NULL,
    page_id BIGINT NOT NULL REFERENCES cs_day108.storage_pages(page_id),
    operation TEXT NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE', 'COMMIT')),
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day108.buffer_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    page_id BIGINT NOT NULL REFERENCES cs_day108.storage_pages(page_id),
    event_type TEXT NOT NULL CHECK (event_type IN ('HIT', 'MISS', 'EVICT', 'FLUSH')),
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day108.orders (
    order_id BIGINT PRIMARY KEY,
    customer_id BIGINT NOT NULL,
    amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    status TEXT NOT NULL CHECK (status IN ('NEW', 'PAID', 'SHIPPED', 'CANCELLED'))
);
INSERT INTO cs_day108.storage_pages(page_id, relation_name, row_count, page_lsn)
VALUES (1, 'orders', 3, 10), (2, 'orders', 2, 12), (3, 'orders', 1, 15)
ON CONFLICT (page_id) DO NOTHING;
INSERT INTO cs_day108.orders(order_id, customer_id, amount, status)
VALUES (1001, 42, 120.00, 'PAID'), (1002, 42, 85.50, 'NEW'),
       (1003, 77, 310.00, 'SHIPPED'), (1004, 18, 45.00, 'CANCELLED')
ON CONFLICT (order_id) DO NOTHING;

INSERT INTO cs_day108.wal_records(transaction_id, page_id, operation, payload)
SELECT 9001, 1, 'UPDATE', '{"order_id":1001,"status":"PAID"}'::jsonb
WHERE NOT EXISTS (SELECT 1 FROM cs_day108.wal_records WHERE transaction_id = 9001);
INSERT INTO cs_day108.buffer_events(page_id, event_type)
SELECT 1, 'MISS'
WHERE NOT EXISTS (SELECT 1 FROM cs_day108.buffer_events);
INSERT INTO cs_day108.buffer_events(page_id, event_type)
VALUES (1, 'HIT'), (2, 'MISS'), (1, 'FLUSH');

CREATE INDEX IF NOT EXISTS idx_day108_orders_customer
    ON cs_day108.orders(customer_id);
ANALYZE cs_day108.orders;

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, amount, status FROM cs_day108.orders
WHERE customer_id = 42 ORDER BY order_id;

SELECT lsn, transaction_id, page_id, operation, payload
FROM cs_day108.wal_records ORDER BY lsn;
SELECT page_id, relation_name, row_count, page_lsn, is_dirty
FROM cs_day108.storage_pages ORDER BY page_id;
SELECT event_type, COUNT(*) AS event_count
FROM cs_day108.buffer_events GROUP BY event_type ORDER BY event_type;
COMMIT;

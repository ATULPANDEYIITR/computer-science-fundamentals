/*
Day 120 - Computer Science Fundamentals Capstone.
Secure inventory/order workflow. Uses a transaction and row-level lock.
All identities, products and order values are fictional demonstration data.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day120;

CREATE TABLE IF NOT EXISTS cs_day120.app_users (
    user_id TEXT PRIMARY KEY,
    role_name TEXT NOT NULL CHECK (role_name IN ('admin','sales','viewer')),
    active BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE IF NOT EXISTS cs_day120.products (
    sku TEXT PRIMARY KEY,
    product_name TEXT NOT NULL,
    stock_quantity INTEGER NOT NULL CHECK (stock_quantity >= 0),
    version BIGINT NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS cs_day120.orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES cs_day120.app_users(user_id),
    idempotency_key TEXT NOT NULL UNIQUE,
    order_status TEXT NOT NULL CHECK (order_status IN ('CREATED','CANCELLED','FULFILLED')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day120.order_items (
    order_id BIGINT NOT NULL REFERENCES cs_day120.orders(order_id),
    sku TEXT NOT NULL REFERENCES cs_day120.products(sku),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0),
    PRIMARY KEY(order_id,sku)
);
CREATE TABLE IF NOT EXISTS cs_day120.inventory_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sku TEXT NOT NULL REFERENCES cs_day120.products(sku),
    order_id BIGINT REFERENCES cs_day120.orders(order_id),
    quantity_delta INTEGER NOT NULL,
    reason TEXT NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day120.security_audit (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id TEXT,
    action TEXT NOT NULL,
    decision TEXT NOT NULL CHECK (decision IN ('ALLOW','DENY')),
    details TEXT NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO cs_day120.app_users VALUES
('alice','sales',TRUE),('root','admin',TRUE),('guest','viewer',TRUE)
ON CONFLICT (user_id) DO NOTHING;
INSERT INTO cs_day120.products VALUES
('KB-001','Mechanical keyboard',5,0),('MS-002','Wireless mouse',2,0)
ON CONFLICT (sku) DO NOTHING;

-- Idempotent transactional order creation. A row lock serializes changes to
-- the selected SKU. The unique key prevents the same request from applying twice.
DO $$
DECLARE
    v_user TEXT := 'alice';
    v_sku TEXT := 'KB-001';
    v_qty INTEGER := 2;
    v_key TEXT := 'request-2026-001';
    v_role TEXT;
    v_stock INTEGER;
    v_order BIGINT;
    v_price NUMERIC(12,2) := 79.00;
BEGIN
    SELECT role_name INTO v_role
    FROM cs_day120.app_users
    WHERE user_id = v_user AND active = TRUE;

    IF v_role NOT IN ('admin','sales') OR v_role IS NULL THEN
        INSERT INTO cs_day120.security_audit(user_id,action,decision,details)
        VALUES (v_user,'CREATE_ORDER','DENY','Role not permitted');
        RAISE EXCEPTION 'Unauthorized order request';
    END IF;

    IF v_qty <= 0 OR v_key IS NULL OR LENGTH(v_key) = 0 THEN
        RAISE EXCEPTION 'Invalid quantity or idempotency key';
    END IF;

    SELECT order_id INTO v_order FROM cs_day120.orders
    WHERE idempotency_key = v_key;

    IF v_order IS NULL THEN
        SELECT stock_quantity INTO v_stock
        FROM cs_day120.products WHERE sku = v_sku FOR UPDATE;

        IF v_stock IS NULL THEN RAISE EXCEPTION 'Unknown SKU'; END IF;
        IF v_stock < v_qty THEN RAISE EXCEPTION 'Insufficient stock'; END IF;

        UPDATE cs_day120.products
        SET stock_quantity = stock_quantity - v_qty,
            version = version + 1
        WHERE sku = v_sku;

        INSERT INTO cs_day120.orders(user_id,idempotency_key,order_status)
        VALUES (v_user,v_key,'CREATED')
        RETURNING order_id INTO v_order;

        INSERT INTO cs_day120.order_items(order_id,sku,quantity,unit_price)
        VALUES (v_order,v_sku,v_qty,v_price);

        INSERT INTO cs_day120.inventory_events(sku,order_id,quantity_delta,reason)
        VALUES (v_sku,v_order,-v_qty,'Order created');

        INSERT INTO cs_day120.security_audit(user_id,action,decision,details)
        VALUES (v_user,'CREATE_ORDER','ALLOW','Order ID ' || v_order);
    END IF;
END $$;

SELECT p.sku, p.product_name, p.stock_quantity, p.version
FROM cs_day120.products p ORDER BY p.sku;
SELECT o.order_id, o.user_id, o.idempotency_key, i.sku, i.quantity, i.unit_price
FROM cs_day120.orders o JOIN cs_day120.order_items i USING(order_id)
ORDER BY o.order_id;
SELECT * FROM cs_day120.inventory_events ORDER BY event_id;
SELECT * FROM cs_day120.security_audit ORDER BY event_id;
COMMIT;

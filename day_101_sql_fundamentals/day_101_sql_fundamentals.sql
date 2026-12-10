/*
===============================================================================
SQL FUNDAMENTALS
PostgreSQL 14+

Topics:
1. DDL: CREATE, ALTER, DROP
2. DML: INSERT, UPDATE, DELETE
3. SELECT and column projection
4. WHERE and comparison operators
5. AND, OR, NOT
6. IN, BETWEEN, LIKE, IS NULL
7. ORDER BY, LIMIT, OFFSET
8. DISTINCT
9. COUNT, SUM, AVG, MIN, MAX
10. GROUP BY and HAVING
11. INNER JOIN, LEFT JOIN and self-contained subqueries
12. Common Table Expressions
13. Views
14. Functions and procedures
15. Constraints, indexes and triggers
16. Transactions and rollback
17. Query plans and performance

Execution:
psql -U postgres -d postgres -f sql_fundamentals.sql

The script creates a dedicated schema named sql_fundamentals.
===============================================================================
*/

-- ============================================================================
-- 1. DATABASE SCHEMA
-- ============================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS sql_fundamentals;

SET search_path TO sql_fundamentals, public;

-- CUSTOMER TABLE
CREATE TABLE IF NOT EXISTS customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name VARCHAR(120) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    city VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_customer_name
        CHECK (length(trim(full_name)) > 0),

    CONSTRAINT chk_customer_email
        CHECK (position('@' IN email) > 1),

    CONSTRAINT chk_customer_city
        CHECK (length(trim(city)) > 0)
);

-- PRODUCT TABLE
CREATE TABLE IF NOT EXISTS products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_name VARCHAR(150) NOT NULL UNIQUE,
    category VARCHAR(100) NOT NULL,
    price NUMERIC(12, 2) NOT NULL,
    stock INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_product_price
        CHECK (price >= 0),

    CONSTRAINT chk_product_stock
        CHECK (stock >= 0),

    CONSTRAINT chk_product_name
        CHECK (length(trim(product_name)) > 0)
);

-- ORDER TABLE
CREATE TABLE IF NOT EXISTS orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id BIGINT NOT NULL,
    order_date DATE NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING',

    CONSTRAINT fk_order_customer
        FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_order_status
        CHECK (
            status IN ('PENDING', 'COMPLETED', 'CANCELLED')
        )
);

-- ORDER ITEM TABLE
CREATE TABLE IF NOT EXISTS order_items (
    order_item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id BIGINT NOT NULL,
    product_id BIGINT NOT NULL,
    quantity INTEGER NOT NULL,
    unit_price NUMERIC(12, 2) NOT NULL,

    CONSTRAINT fk_item_order
        FOREIGN KEY (order_id)
        REFERENCES orders(order_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_item_product
        FOREIGN KEY (product_id)
        REFERENCES products(product_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_item_quantity
        CHECK (quantity > 0),

    CONSTRAINT chk_item_price
        CHECK (unit_price >= 0),

    CONSTRAINT uq_order_product
        UNIQUE(order_id, product_id)
);

COMMIT;


-- ============================================================================
-- 2. INDEXES
-- ============================================================================

-- Supports city-based customer filtering.
CREATE INDEX IF NOT EXISTS idx_customers_city
ON customers(city);

-- Supports category filtering and price ordering.
CREATE INDEX IF NOT EXISTS idx_products_category_price
ON products(category, price DESC);

-- Supports customer order history.
CREATE INDEX IF NOT EXISTS idx_orders_customer_date
ON orders(customer_id, order_date DESC);

-- Supports order status filtering.
CREATE INDEX IF NOT EXISTS idx_orders_status
ON orders(status);

-- Supports product-based order item retrieval.
CREATE INDEX IF NOT EXISTS idx_order_items_product
ON order_items(product_id);


-- ============================================================================
-- 3. ALTER TABLE
-- ============================================================================

ALTER TABLE customers
ADD COLUMN IF NOT EXISTS country VARCHAR(100)
NOT NULL DEFAULT 'India';


-- ============================================================================
-- 4. INSERT: SAMPLE DATA
-- ============================================================================

INSERT INTO customers(full_name, email, city, country)
VALUES
    ('Atul Pandey', 'atul@example.com', 'Lucknow', 'India'),
    ('Priya Sharma', 'priya@example.com', 'Delhi', 'India'),
    ('Rahul Verma', 'rahul@example.com', 'Mumbai', 'India'),
    ('Neha Singh', 'neha@example.com', 'Lucknow', 'India'),
    ('Amit Kumar', 'amit@example.com', 'Pune', 'India')
ON CONFLICT(email) DO NOTHING;


INSERT INTO products(product_name, category, price, stock)
VALUES
    ('Laptop', 'Electronics', 65000.00, 12),
    ('Keyboard', 'Electronics', 1500.00, 50),
    ('Monitor', 'Electronics', 12000.00, 20),
    ('Office Chair', 'Furniture', 8500.00, 15),
    ('Desk', 'Furniture', 15000.00, 8),
    ('Notebook', 'Stationery', 100.00, 200),
    ('Pen', 'Stationery', 25.00, 500)
ON CONFLICT(product_name) DO NOTHING;


INSERT INTO orders(customer_id, order_date, status)
SELECT c.customer_id, sample.order_date::DATE, sample.status
FROM (
    VALUES
        ('atul@example.com', '2026-12-01', 'COMPLETED'),
        ('priya@example.com', '2026-12-02', 'COMPLETED'),
        ('rahul@example.com', '2026-12-03', 'PENDING'),
        ('atul@example.com', '2026-12-04', 'COMPLETED'),
        ('neha@example.com', '2026-12-05', 'CANCELLED'),
        ('amit@example.com', '2026-12-06', 'COMPLETED')
) AS sample(email, order_date, status)
JOIN customers c ON c.email = sample.email
WHERE NOT EXISTS (
    SELECT 1
    FROM orders existing
    WHERE existing.customer_id = c.customer_id
      AND existing.order_date = sample.order_date::DATE
);


INSERT INTO order_items(
    order_id,
    product_id,
    quantity,
    unit_price
)
SELECT
    o.order_id,
    p.product_id,
    sample.quantity,
    sample.unit_price
FROM (
    VALUES
        ('atul@example.com', '2026-12-01', 'Laptop', 1, 65000.00),
        ('atul@example.com', '2026-12-01', 'Keyboard', 2, 1500.00),
        ('priya@example.com', '2026-12-02', 'Monitor', 1, 12000.00),
        ('rahul@example.com', '2026-12-03', 'Office Chair', 2, 8500.00),
        ('atul@example.com', '2026-12-04', 'Desk', 1, 15000.00),
        ('neha@example.com', '2026-12-05', 'Notebook', 3, 100.00),
        ('amit@example.com', '2026-12-06', 'Pen', 5, 25.00)
) AS sample(
    email,
    order_date,
    product_name,
    quantity,
    unit_price
)
JOIN customers c ON c.email = sample.email
JOIN orders o
    ON o.customer_id = c.customer_id
    AND o.order_date = sample.order_date::DATE
JOIN products p ON p.product_name = sample.product_name
ON CONFLICT(order_id, product_id) DO NOTHING;


-- ============================================================================
-- 5. SELECT: BASIC RETRIEVAL
-- ============================================================================

-- Retrieve every customer.
SELECT *
FROM customers;

-- Retrieve selected columns.
SELECT
    customer_id,
    full_name,
    email
FROM customers;

-- Retrieve products.
SELECT
    product_name,
    category,
    price,
    stock
FROM products;


-- ============================================================================
-- 6. WHERE: FILTERING
-- ============================================================================

-- Equality.
SELECT *
FROM customers
WHERE city = 'Lucknow';

-- Greater than.
SELECT product_name, price
FROM products
WHERE price > 10000;

-- Less than or equal.
SELECT product_name, stock
FROM products
WHERE stock <= 20;

-- AND.
SELECT *
FROM products
WHERE category = 'Electronics'
  AND price > 1000;

-- OR.
SELECT *
FROM customers
WHERE city = 'Delhi'
   OR city = 'Mumbai';

-- NOT.
SELECT *
FROM orders
WHERE NOT status = 'CANCELLED';

-- BETWEEN: inclusive range.
SELECT *
FROM products
WHERE price BETWEEN 1000 AND 15000;

-- IN: multiple possible values.
SELECT *
FROM products
WHERE category IN ('Electronics', 'Furniture');

-- LIKE: case-sensitive pattern matching.
SELECT *
FROM customers
WHERE full_name LIKE 'A%';

-- ILIKE: case-insensitive pattern matching.
SELECT *
FROM customers
WHERE full_name ILIKE '%pandey%';

-- IS NULL.
SELECT *
FROM customers
WHERE country IS NULL;

-- IS NOT NULL.
SELECT *
FROM customers
WHERE country IS NOT NULL;


-- ============================================================================
-- 7. DISTINCT, ORDER BY, LIMIT AND OFFSET
-- ============================================================================

-- Unique city values.
SELECT DISTINCT city
FROM customers
ORDER BY city ASC;

-- Ascending order.
SELECT product_name, price
FROM products
ORDER BY price ASC;

-- Descending order with a secondary sort.
SELECT product_name, category, price
FROM products
ORDER BY price DESC, product_name ASC;

-- Top three expensive products.
SELECT product_name, price
FROM products
ORDER BY price DESC
LIMIT 3;

-- Pagination.
SELECT product_id, product_name, price
FROM products
ORDER BY product_id
LIMIT 3 OFFSET 3;


-- ============================================================================
-- 8. AGGREGATE FUNCTIONS
-- ============================================================================

-- COUNT, SUM, AVG, MIN, MAX.
SELECT
    COUNT(*) AS product_count,
    SUM(stock) AS total_stock,
    ROUND(AVG(price), 2) AS average_price,
    MIN(price) AS minimum_price,
    MAX(price) AS maximum_price
FROM products;

-- Count only electronics products.
SELECT COUNT(*) AS electronics_count
FROM products
WHERE category = 'Electronics';

-- Count distinct customer cities.
SELECT COUNT(DISTINCT city) AS distinct_city_count
FROM customers;


-- ============================================================================
-- 9. GROUP BY AND HAVING
-- ============================================================================

-- Category-wise statistics.
SELECT
    category,
    COUNT(*) AS product_count,
    SUM(stock) AS total_stock,
    ROUND(AVG(price), 2) AS average_price,
    MIN(price) AS minimum_price,
    MAX(price) AS maximum_price
FROM products
GROUP BY category
ORDER BY average_price DESC;

-- HAVING filters groups after aggregation.
SELECT
    category,
    AVG(price) AS average_price
FROM products
GROUP BY category
HAVING AVG(price) > 5000
ORDER BY average_price DESC;

-- Conditional aggregation.
SELECT
    category,
    COUNT(*) AS total_products,
    COUNT(*) FILTER (WHERE stock > 0) AS available_products,
    COUNT(*) FILTER (WHERE stock = 0) AS unavailable_products
FROM products
GROUP BY category
ORDER BY category;


-- ============================================================================
-- 10. INNER JOIN
-- ============================================================================

-- Retrieve orders with customer details.
SELECT
    o.order_id,
    c.full_name,
    c.city,
    o.order_date,
    o.status
FROM orders o
INNER JOIN customers c
    ON o.customer_id = c.customer_id
ORDER BY o.order_date;


-- ============================================================================
-- 11. LEFT JOIN
-- ============================================================================

-- Include customers who have no orders.
SELECT
    c.customer_id,
    c.full_name,
    COUNT(o.order_id) AS total_orders
FROM customers c
LEFT JOIN orders o
    ON c.customer_id = o.customer_id
GROUP BY c.customer_id, c.full_name
ORDER BY total_orders DESC, c.full_name;


-- ============================================================================
-- 12. MULTIPLE JOINS AND REVENUE
-- ============================================================================

SELECT
    o.order_id,
    c.full_name,
    p.product_name,
    oi.quantity,
    oi.unit_price,
    oi.quantity * oi.unit_price AS line_total,
    o.status
FROM orders o
INNER JOIN customers c
    ON c.customer_id = o.customer_id
INNER JOIN order_items oi
    ON oi.order_id = o.order_id
INNER JOIN products p
    ON p.product_id = oi.product_id
ORDER BY o.order_id, p.product_name;


-- Revenue from completed orders only.
SELECT
    c.customer_id,
    c.full_name,
    COALESCE(
        SUM(oi.quantity * oi.unit_price),
        0
    ) AS completed_revenue
FROM customers c
LEFT JOIN orders o
    ON o.customer_id = c.customer_id
    AND o.status = 'COMPLETED'
LEFT JOIN order_items oi
    ON oi.order_id = o.order_id
GROUP BY c.customer_id, c.full_name
ORDER BY completed_revenue DESC;


-- ============================================================================
-- 13. SUBQUERIES
-- ============================================================================

-- Products above average price.
SELECT product_name, price
FROM products
WHERE price > (
    SELECT AVG(price)
    FROM products
)
ORDER BY price DESC;

-- Customers with at least one completed order.
SELECT customer_id, full_name
FROM customers c
WHERE EXISTS (
    SELECT 1
    FROM orders o
    WHERE o.customer_id = c.customer_id
      AND o.status = 'COMPLETED'
);

-- Customers without any orders.
SELECT customer_id, full_name
FROM customers c
WHERE NOT EXISTS (
    SELECT 1
    FROM orders o
    WHERE o.customer_id = c.customer_id
);


-- ============================================================================
-- 14. COMMON TABLE EXPRESSIONS
-- ============================================================================

WITH customer_revenue AS (
    SELECT
        o.customer_id,
        SUM(oi.quantity * oi.unit_price) AS revenue
    FROM orders o
    INNER JOIN order_items oi
        ON oi.order_id = o.order_id
    WHERE o.status = 'COMPLETED'
    GROUP BY o.customer_id
)
SELECT
    c.full_name,
    COALESCE(cr.revenue, 0) AS revenue
FROM customers c
LEFT JOIN customer_revenue cr
    ON cr.customer_id = c.customer_id
ORDER BY revenue DESC;


-- ============================================================================
-- 15. CASE EXPRESSIONS
-- ============================================================================

SELECT
    product_name,
    stock,
    CASE
        WHEN stock = 0 THEN 'OUT OF STOCK'
        WHEN stock < 10 THEN 'LOW STOCK'
        WHEN stock < 50 THEN 'NORMAL STOCK'
        ELSE 'HIGH STOCK'
    END AS stock_status
FROM products
ORDER BY stock;


-- ============================================================================
-- 16. VIEW
-- ============================================================================

CREATE OR REPLACE VIEW order_details AS
SELECT
    o.order_id,
    c.full_name,
    p.product_name,
    p.category,
    oi.quantity,
    oi.unit_price,
    oi.quantity * oi.unit_price AS line_total,
    o.order_date,
    o.status
FROM orders o
INNER JOIN customers c
    ON c.customer_id = o.customer_id
INNER JOIN order_items oi
    ON oi.order_id = o.order_id
INNER JOIN products p
    ON p.product_id = oi.product_id;

-- Retrieve data from the view.
SELECT *
FROM order_details
ORDER BY order_id;


-- ============================================================================
-- 17. FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_order_total(
    p_order_id BIGINT
)
RETURNS NUMERIC(14, 2)
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(
        SUM(quantity * unit_price),
        0
    )
    FROM order_items
    WHERE order_id = p_order_id;
$$;

-- Function execution.
SELECT
    order_id,
    calculate_order_total(order_id) AS order_total
FROM orders
ORDER BY order_id;


-- ============================================================================
-- 18. PROCEDURE
-- ============================================================================

CREATE OR REPLACE PROCEDURE update_product_price(
    p_product_id BIGINT,
    p_new_price NUMERIC
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_new_price IS NULL OR p_new_price < 0 THEN
        RAISE EXCEPTION 'Price must be non-negative.';
    END IF;

    UPDATE products
    SET price = p_new_price
    WHERE product_id = p_product_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product % does not exist.', p_product_id;
    END IF;
END;
$$;

-- Execute inside a transaction.
BEGIN;

CALL update_product_price(2, 1600.00);

SELECT product_id, product_name, price
FROM products
WHERE product_id = 2;

ROLLBACK;


-- ============================================================================
-- 19. TRIGGER: AUDIT PRODUCT PRICE CHANGES
-- ============================================================================

CREATE TABLE IF NOT EXISTS product_price_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id BIGINT NOT NULL,
    old_price NUMERIC(12, 2) NOT NULL,
    new_price NUMERIC(12, 2) NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE OR REPLACE FUNCTION audit_product_price_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.price IS DISTINCT FROM NEW.price THEN
        INSERT INTO product_price_audit(
            product_id,
            old_price,
            new_price
        )
        VALUES (
            OLD.product_id,
            OLD.price,
            NEW.price
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_product_price_audit ON products;

CREATE TRIGGER trg_product_price_audit
AFTER UPDATE OF price ON products
FOR EACH ROW
EXECUTE FUNCTION audit_product_price_change();


-- ============================================================================
-- 20. DML: UPDATE AND DELETE
-- ============================================================================

-- UPDATE example.
BEGIN;

UPDATE products
SET price = 1600.00,
    stock = 45
WHERE product_name = 'Keyboard';

SELECT product_name, price, stock
FROM products
WHERE product_name = 'Keyboard';

ROLLBACK;

-- DELETE example.
BEGIN;

DELETE FROM products
WHERE product_name = 'Pen';

SELECT *
FROM products
WHERE product_name = 'Pen';

ROLLBACK;


-- ============================================================================
-- 21. TRANSACTION AND SAVEPOINT
-- ============================================================================

BEGIN;

UPDATE products
SET stock = stock - 1
WHERE product_id = 1
  AND stock > 0;

SAVEPOINT stock_updated;

UPDATE products
SET price = -100
WHERE product_id = 1;

-- The CHECK constraint rejects the invalid update.
-- A PL/pgSQL exception block is used in the next example to demonstrate
-- recovery from a failed statement without aborting the outer transaction.

ROLLBACK TO SAVEPOINT stock_updated;

COMMIT;


-- ============================================================================
-- 22. TRANSACTION FAILURE HANDLING
-- ============================================================================

DO $$
DECLARE
    original_price NUMERIC(12, 2);
    final_price NUMERIC(12, 2);
BEGIN
    SELECT price
    INTO original_price
    FROM products
    WHERE product_id = 1;

    BEGIN
        UPDATE products
        SET price = -500
        WHERE product_id = 1;

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'Invalid price rejected by CHECK constraint.';
    END;

    SELECT price
    INTO final_price
    FROM products
    WHERE product_id = 1;

    IF original_price IS DISTINCT FROM final_price THEN
        RAISE EXCEPTION 'Unexpected price modification.';
    END IF;

    RAISE NOTICE 'Transaction integrity verified.';
END;
$$;


-- ============================================================================
-- 23. VALIDATION QUERIES
-- ============================================================================

-- Detect products with invalid stock.
SELECT *
FROM products
WHERE stock < 0;

-- Detect duplicate emails.
SELECT
    email,
    COUNT(*) AS occurrences
FROM customers
GROUP BY email
HAVING COUNT(*) > 1;

-- Detect orders without matching customers.
SELECT o.*
FROM orders o
LEFT JOIN customers c
    ON c.customer_id = o.customer_id
WHERE c.customer_id IS NULL;

-- Detect order items without matching products.
SELECT oi.*
FROM order_items oi
LEFT JOIN products p
    ON p.product_id = oi.product_id
WHERE p.product_id IS NULL;

-- These queries should return zero rows.


-- ============================================================================
-- 24. REPORTING
-- ============================================================================

-- Total revenue by order status.
SELECT
    o.status,
    COUNT(DISTINCT o.order_id) AS order_count,
    COALESCE(
        SUM(oi.quantity * oi.unit_price),
        0
    ) AS order_value
FROM orders o
LEFT JOIN order_items oi
    ON oi.order_id = o.order_id
GROUP BY o.status
ORDER BY order_value DESC;

-- Monthly revenue.
SELECT
    DATE_TRUNC('month', o.order_date)::DATE AS month,
    SUM(oi.quantity * oi.unit_price) AS revenue
FROM orders o
JOIN order_items oi
    ON oi.order_id = o.order_id
WHERE o.status = 'COMPLETED'
GROUP BY DATE_TRUNC('month', o.order_date)
ORDER BY month;

-- Top customers by completed revenue.
SELECT
    c.full_name,
    SUM(oi.quantity * oi.unit_price) AS revenue
FROM customers c
JOIN orders o
    ON o.customer_id = c.customer_id
JOIN order_items oi
    ON oi.order_id = o.order_id
WHERE o.status = 'COMPLETED'
GROUP BY c.customer_id, c.full_name
ORDER BY revenue DESC
LIMIT 5;


-- ============================================================================
-- 25. QUERY PERFORMANCE
-- ============================================================================

-- Review the query execution plan.
EXPLAIN
SELECT
    product_name,
    price
FROM products
WHERE category = 'Electronics'
ORDER BY price DESC;

-- Gather table statistics for the query planner.
ANALYZE customers;
ANALYZE products;
ANALYZE orders;
ANALYZE order_items;


-- ============================================================================
-- 26. SCHEMA INSPECTION
-- ============================================================================

-- Inspect application tables.
SELECT
    table_name,
    table_type
FROM information_schema.tables
WHERE table_schema = 'sql_fundamentals'
ORDER BY table_name;

-- Inspect product columns.
SELECT
    column_name,
    data_type,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_schema = 'sql_fundamentals'
  AND table_name = 'products'
ORDER BY ordinal_position;

-- Inspect indexes.
SELECT
    tablename,
    indexname,
    indexdef
FROM pg_indexes
WHERE schemaname = 'sql_fundamentals'
ORDER BY tablename, indexname;


-- ============================================================================
-- 27. DROP TABLE DEMONSTRATION
-- ============================================================================

CREATE TABLE IF NOT EXISTS temporary_sql_demo (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    description TEXT NOT NULL
);

INSERT INTO temporary_sql_demo(description)
VALUES ('Temporary DDL demonstration');

SELECT *
FROM temporary_sql_demo;

DROP TABLE temporary_sql_demo;


-- ============================================================================
-- 28. FINAL DATABASE REPORT
-- ============================================================================

SELECT
    (SELECT COUNT(*) FROM customers) AS total_customers,
    (SELECT COUNT(*) FROM products) AS total_products,
    (SELECT COUNT(*) FROM orders) AS total_orders,
    (SELECT COUNT(*) FROM order_items) AS total_order_items,
    (
        SELECT COALESCE(SUM(stock), 0)
        FROM products
    ) AS total_stock,
    (
        SELECT COALESCE(SUM(oi.quantity * oi.unit_price), 0)
        FROM orders o
        JOIN order_items oi
            ON oi.order_id = o.order_id
        WHERE o.status = 'COMPLETED'
    ) AS completed_order_revenue;

-- ============================================================================
-- END OF SQL FUNDAMENTALS
-- ============================================================================

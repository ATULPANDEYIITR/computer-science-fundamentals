#!/usr/bin/env python3
"""
Advanced SQL Concepts: Joins, Subqueries, CTEs, and Window Functions.

A self-contained sales analytics implementation using SQLite.
Demonstrates relational queries, correlated subqueries, recursive CTEs,
window functions, transactions, indexing, validation, and testing.
"""

import sqlite3
import logging
from dataclasses import dataclass
from datetime import date
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("advanced_sql")


@dataclass(frozen=True)
class Customer:
    customer_id: int
    name: str
    city: str
    segment: str


@dataclass(frozen=True)
class Product:
    product_id: int
    name: str
    category: str
    price: float


@dataclass(frozen=True)
class Order:
    order_id: int
    customer_id: int
    order_date: str
    status: str


class DatabaseError(Exception):
    """Raised when a database operation fails."""


class ValidationError(Exception):
    """Raised when input data is invalid."""


class AdvancedSQLAnalytics:

    def __init__(self, database: str = ":memory:"):
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.create_schema()

    def create_schema(self) -> None:
        schema = """
        CREATE TABLE IF NOT EXISTS customers (
            customer_id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            city TEXT NOT NULL,
            segment TEXT NOT NULL
                CHECK(segment IN ('Retail', 'Business', 'Enterprise'))
        );

        CREATE TABLE IF NOT EXISTS products (
            product_id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            price REAL NOT NULL CHECK(price >= 0)
        );

        CREATE TABLE IF NOT EXISTS orders (
            order_id INTEGER PRIMARY KEY,
            customer_id INTEGER NOT NULL,
            order_date TEXT NOT NULL,
            status TEXT NOT NULL
                CHECK(status IN ('Pending', 'Completed', 'Cancelled')),
            FOREIGN KEY(customer_id)
                REFERENCES customers(customer_id)
        );

        CREATE TABLE IF NOT EXISTS order_items (
            order_item_id INTEGER PRIMARY KEY,
            order_id INTEGER NOT NULL,
            product_id INTEGER NOT NULL,
            quantity INTEGER NOT NULL CHECK(quantity > 0),
            unit_price REAL NOT NULL CHECK(unit_price >= 0),
            FOREIGN KEY(order_id) REFERENCES orders(order_id),
            FOREIGN KEY(product_id) REFERENCES products(product_id)
        );

        CREATE INDEX IF NOT EXISTS idx_orders_customer
            ON orders(customer_id);

        CREATE INDEX IF NOT EXISTS idx_orders_date
            ON orders(order_date);

        CREATE INDEX IF NOT EXISTS idx_items_order
            ON order_items(order_id);

        CREATE INDEX IF NOT EXISTS idx_items_product
            ON order_items(product_id);
        """
        self.connection.executescript(schema)

    def seed_data(self) -> None:
        customers = [
            (1, "Aarav Sharma", "Delhi", "Enterprise"),
            (2, "Priya Verma", "Mumbai", "Business"),
            (3, "Rahul Singh", "Lucknow", "Retail"),
            (4, "Neha Gupta", "Bengaluru", "Business"),
            (5, "Kabir Mehta", "Pune", "Enterprise"),
            (6, "Ananya Das", "Kolkata", "Retail"),
        ]

        products = [
            (1, "Laptop", "Electronics", 75000),
            (2, "Monitor", "Electronics", 18000),
            (3, "Keyboard", "Accessories", 2500),
            (4, "Chair", "Furniture", 12000),
            (5, "Desk", "Furniture", 22000),
        ]

        orders = [
            (101, 1, "2026-01-10", "Completed"),
            (102, 1, "2026-02-12", "Completed"),
            (103, 2, "2026-02-15", "Completed"),
            (104, 2, "2026-03-05", "Pending"),
            (105, 3, "2026-03-10", "Completed"),
            (106, 4, "2026-03-15", "Cancelled"),
            (107, 5, "2026-04-01", "Completed"),
        ]

        items = [
            (1, 101, 1, 2, 75000),
            (2, 101, 2, 2, 18000),
            (3, 102, 3, 5, 2500),
            (4, 102, 4, 1, 12000),
            (5, 103, 1, 1, 75000),
            (6, 103, 5, 2, 22000),
            (7, 104, 2, 3, 18000),
            (8, 105, 3, 2, 2500),
            (9, 107, 1, 1, 75000),
            (10, 107, 5, 1, 22000),
        ]

        try:
            with self.connection:
                self.connection.executemany(
                    "INSERT OR REPLACE INTO customers VALUES (?, ?, ?, ?)",
                    customers
                )
                self.connection.executemany(
                    "INSERT OR REPLACE INTO products VALUES (?, ?, ?, ?)",
                    products
                )
                self.connection.executemany(
                    "INSERT OR REPLACE INTO orders VALUES (?, ?, ?, ?)",
                    orders
                )
                self.connection.executemany(
                    "INSERT OR REPLACE INTO order_items VALUES (?, ?, ?, ?, ?)",
                    items
                )
            logger.info("Sample database initialized")
        except sqlite3.Error as exc:
            raise DatabaseError(str(exc)) from exc

    def query(self, sql: str, parameters: tuple = ()) -> list[dict[str, Any]]:
        try:
            cursor = self.connection.execute(sql, parameters)
            return [dict(row) for row in cursor.fetchall()]
        except sqlite3.Error as exc:
            logger.exception("Query execution failed")
            raise DatabaseError(str(exc)) from exc

    def inner_join(self) -> list[dict]:
        """Return completed orders with customer details."""
        return self.query("""
            SELECT
                o.order_id,
                c.name,
                c.city,
                o.order_date,
                o.status
            FROM orders AS o
            INNER JOIN customers AS c
                ON c.customer_id = o.customer_id
            WHERE o.status = ?
            ORDER BY o.order_date
        """, ("Completed",))

    def left_join(self) -> list[dict]:
        """Retain customers even when they have no orders."""
        return self.query("""
            SELECT
                c.customer_id,
                c.name,
                COUNT(o.order_id) AS total_orders
            FROM customers AS c
            LEFT JOIN orders AS o
                ON c.customer_id = o.customer_id
            GROUP BY c.customer_id, c.name
            ORDER BY total_orders DESC, c.customer_id
        """)

    def multiple_table_join(self) -> list[dict]:
        """Combine customers, orders, items, and products."""
        return self.query("""
            SELECT
                c.name AS customer,
                o.order_id,
                p.name AS product,
                oi.quantity,
                oi.unit_price,
                oi.quantity * oi.unit_price AS line_total
            FROM customers c
            JOIN orders o
                ON c.customer_id = o.customer_id
            JOIN order_items oi
                ON oi.order_id = o.order_id
            JOIN products p
                ON p.product_id = oi.product_id
            WHERE o.status = 'Completed'
            ORDER BY o.order_id, p.name
        """)

    def subquery_above_average(self) -> list[dict]:
        """Find products priced above the average product price."""
        return self.query("""
            SELECT product_id, name, category, price
            FROM products
            WHERE price > (
                SELECT AVG(price)
                FROM products
            )
            ORDER BY price DESC
        """)

    def correlated_subquery(self) -> list[dict]:
        """Find customers whose completed-order count exceeds zero."""
        return self.query("""
            SELECT
                c.customer_id,
                c.name
            FROM customers c
            WHERE EXISTS (
                SELECT 1
                FROM orders o
                WHERE o.customer_id = c.customer_id
                  AND o.status = 'Completed'
            )
            ORDER BY c.customer_id
        """)

    def scalar_subquery(self) -> list[dict]:
        """Compare each customer with average customer spending."""
        return self.query("""
            WITH customer_totals AS (
                SELECT
                    c.customer_id,
                    c.name,
                    COALESCE(SUM(oi.quantity * oi.unit_price), 0)
                        AS revenue
                FROM customers c
                LEFT JOIN orders o
                    ON o.customer_id = c.customer_id
                   AND o.status = 'Completed'
                LEFT JOIN order_items oi
                    ON oi.order_id = o.order_id
                GROUP BY c.customer_id, c.name
            )
            SELECT *
            FROM customer_totals
            WHERE revenue > (
                SELECT AVG(revenue)
                FROM customer_totals
            )
            ORDER BY revenue DESC
        """)

    def cte_revenue_analysis(self) -> list[dict]:
        """Calculate revenue by customer using multiple CTEs."""
        return self.query("""
            WITH completed_orders AS (
                SELECT order_id, customer_id
                FROM orders
                WHERE status = 'Completed'
            ),
            order_revenue AS (
                SELECT
                    co.customer_id,
                    SUM(oi.quantity * oi.unit_price) AS revenue
                FROM completed_orders co
                JOIN order_items oi
                    ON oi.order_id = co.order_id
                GROUP BY co.customer_id
            )
            SELECT
                c.name,
                COALESCE(r.revenue, 0) AS revenue
            FROM customers c
            LEFT JOIN order_revenue r
                ON r.customer_id = c.customer_id
            ORDER BY revenue DESC
        """)

    def recursive_cte(self) -> list[dict]:
        """Generate a sequence of monthly reporting periods."""
        return self.query("""
            WITH RECURSIVE months(month_number) AS (
                SELECT 1
                UNION ALL
                SELECT month_number + 1
                FROM months
                WHERE month_number < 12
            )
            SELECT
                month_number,
                printf('2026-%02d', month_number) AS reporting_month
            FROM months
        """)

    def row_number_analysis(self) -> list[dict]:
        """Rank orders by revenue within each customer."""
        return self.query("""
            WITH order_totals AS (
                SELECT
                    o.customer_id,
                    o.order_id,
                    SUM(oi.quantity * oi.unit_price) AS revenue
                FROM orders o
                JOIN order_items oi
                    ON oi.order_id = o.order_id
                WHERE o.status = 'Completed'
                GROUP BY o.customer_id, o.order_id
            )
            SELECT
                customer_id,
                order_id,
                revenue,
                ROW_NUMBER() OVER (
                    PARTITION BY customer_id
                    ORDER BY revenue DESC, order_id
                ) AS order_rank
            FROM order_totals
            ORDER BY customer_id, order_rank
        """)

    def ranking_functions(self) -> list[dict]:
        """Compare ROW_NUMBER, RANK, and DENSE_RANK."""
        return self.query("""
            WITH product_sales AS (
                SELECT
                    p.product_id,
                    p.name,
                    SUM(oi.quantity * oi.unit_price) AS revenue
                FROM products p
                JOIN order_items oi
                    ON oi.product_id = p.product_id
                JOIN orders o
                    ON o.order_id = oi.order_id
                WHERE o.status = 'Completed'
                GROUP BY p.product_id, p.name
            )
            SELECT
                name,
                revenue,
                ROW_NUMBER() OVER (
                    ORDER BY revenue DESC, product_id
                ) AS row_number_rank,
                RANK() OVER (
                    ORDER BY revenue DESC
                ) AS rank_value,
                DENSE_RANK() OVER (
                    ORDER BY revenue DESC
                ) AS dense_rank_value
            FROM product_sales
        """)

    def running_total(self) -> list[dict]:
        """Calculate cumulative monthly completed-order revenue."""
        return self.query("""
            WITH monthly_revenue AS (
                SELECT
                    substr(o.order_date, 1, 7) AS month,
                    SUM(oi.quantity * oi.unit_price) AS revenue
                FROM orders o
                JOIN order_items oi
                    ON oi.order_id = o.order_id
                WHERE o.status = 'Completed'
                GROUP BY substr(o.order_date, 1, 7)
            )
            SELECT
                month,
                revenue,
                SUM(revenue) OVER (
                    ORDER BY month
                    ROWS BETWEEN UNBOUNDED PRECEDING
                    AND CURRENT ROW
                ) AS cumulative_revenue
            FROM monthly_revenue
            ORDER BY month
        """)

    def lag_lead_analysis(self) -> list[dict]:
        """Compare monthly revenue with previous and following months."""
        return self.query("""
            WITH monthly_revenue AS (
                SELECT
                    substr(o.order_date, 1, 7) AS month,
                    SUM(oi.quantity * oi.unit_price) AS revenue
                FROM orders o
                JOIN order_items oi
                    ON oi.order_id = o.order_id
                WHERE o.status = 'Completed'
                GROUP BY substr(o.order_date, 1, 7)
            )
            SELECT
                month,
                revenue,
                LAG(revenue) OVER (ORDER BY month) AS previous_revenue,
                LEAD(revenue) OVER (ORDER BY month) AS next_revenue
            FROM monthly_revenue
            ORDER BY month
        """)

    def aggregate_filter(self) -> list[dict]:
        """Use HAVING to filter grouped customer revenue."""
        return self.query("""
            SELECT
                c.name,
                COUNT(DISTINCT o.order_id) AS order_count,
                SUM(oi.quantity * oi.unit_price) AS revenue
            FROM customers c
            JOIN orders o
                ON o.customer_id = c.customer_id
            JOIN order_items oi
                ON oi.order_id = o.order_id
            WHERE o.status = 'Completed'
            GROUP BY c.customer_id, c.name
            HAVING SUM(oi.quantity * oi.unit_price) > ?
            ORDER BY revenue DESC
        """, (50000,))

    def transaction_example(self) -> None:
        """Demonstrate atomic database modifications."""
        try:
            with self.connection:
                self.connection.execute("""
                    UPDATE products
                    SET price = price * 1.05
                    WHERE category = 'Accessories'
                """)
                self.connection.execute("""
                    INSERT INTO orders
                    VALUES (?, ?, ?, ?)
                """, (108, 6, "2026-04-10", "Pending"))
            logger.info("Transaction committed")
        except sqlite3.Error as exc:
            logger.error("Transaction rolled back: %s", exc)
            raise DatabaseError(str(exc)) from exc

    def test_integrity(self) -> None:
        """Verify important analytical and relational properties."""
        assert len(self.inner_join()) > 0
        assert len(self.left_join()) == 6
        assert len(self.multiple_table_join()) > 0
        assert len(self.recursive_cte()) == 12

        rankings = self.ranking_functions()
        assert all(row["row_number_rank"] > 0 for row in rankings)

        running = self.running_total()
        assert all(
            running[i]["cumulative_revenue"]
            >= running[i - 1]["cumulative_revenue"]
            for i in range(1, len(running))
        )

        # A foreign-key violation must be rejected.
        try:
            with self.connection:
                self.connection.execute("""
                    INSERT INTO orders
                    VALUES (999, 9999, '2026-04-01', 'Pending')
                """)
        except sqlite3.IntegrityError:
            pass
        else:
            raise AssertionError("Foreign-key constraint was not enforced")

        logger.info("All integrity tests passed")

    @staticmethod
    def display(title: str, rows: list[dict]) -> None:
        print(f"\n{'=' * 65}")
        print(title)
        print("=" * 65)

        if not rows:
            print("No matching records")
            return

        for row in rows:
            print(row)

    def run(self) -> None:
        self.seed_data()
        self.test_integrity()

        analyses = [
            ("INNER JOIN", self.inner_join),
            ("LEFT JOIN", self.left_join),
            ("MULTI-TABLE JOIN", self.multiple_table_join),
            ("NON-CORRELATED SUBQUERY", self.subquery_above_average),
            ("CORRELATED SUBQUERY", self.correlated_subquery),
            ("CUSTOMER SPENDING CTE", self.cte_revenue_analysis),
            ("RECURSIVE CTE", self.recursive_cte),
            ("ROW NUMBER", self.row_number_analysis),
            ("RANKING FUNCTIONS", self.ranking_functions),
            ("RUNNING TOTAL", self.running_total),
            ("LAG AND LEAD", self.lag_lead_analysis),
            ("HAVING", self.aggregate_filter),
        ]

        for title, operation in analyses:
            self.display(title, operation())

        self.transaction_example()
        self.display("CUSTOMER REVENUE AFTER TRANSACTION",
                     self.cte_revenue_analysis())

    def close(self) -> None:
        self.connection.close()


def main() -> None:
    database = AdvancedSQLAnalytics()

    try:
        database.run()
    except (DatabaseError, ValidationError, AssertionError) as exc:
        logger.error("Application failure: %s", exc)
        raise
    finally:
        database.close()


if __name__ == "__main__":
    main()

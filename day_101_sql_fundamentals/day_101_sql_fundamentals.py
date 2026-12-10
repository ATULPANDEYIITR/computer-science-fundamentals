#!/usr/bin/env python3
"""
SQL FUNDAMENTALS
Demonstrates DDL, DML, SELECT, filtering, sorting, aggregation,
joins, constraints, transactions, indexes, views and parameterized queries.

Runtime: Python 3.10+
Dependencies: Python standard library only.
"""

from __future__ import annotations

import logging
import sqlite3
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Any, Sequence


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("sql_fundamentals")


@dataclass(frozen=True)
class Product:
    name: str
    category: str
    price: float
    stock: int


class DatabaseError(Exception):
    """Application-level database error."""


class SQLFundamentals:
    def __init__(self, database: str = ":memory:") -> None:
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.create_schema()

    def create_schema(self) -> None:
        """DDL: Create relational tables and indexes."""

        statements = [
            """
            CREATE TABLE IF NOT EXISTS customers (
                customer_id INTEGER PRIMARY KEY AUTOINCREMENT,
                full_name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                city TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                CHECK(length(trim(full_name)) > 0),
                CHECK(length(trim(city)) > 0)
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS products (
                product_id INTEGER PRIMARY KEY AUTOINCREMENT,
                product_name TEXT NOT NULL UNIQUE,
                category TEXT NOT NULL,
                price REAL NOT NULL CHECK(price >= 0),
                stock INTEGER NOT NULL CHECK(stock >= 0),
                CHECK(length(trim(product_name)) > 0)
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS orders (
                order_id INTEGER PRIMARY KEY AUTOINCREMENT,
                customer_id INTEGER NOT NULL,
                order_date TEXT NOT NULL,
                status TEXT NOT NULL
                    CHECK(status IN ('PENDING', 'COMPLETED', 'CANCELLED')),
                FOREIGN KEY(customer_id)
                    REFERENCES customers(customer_id)
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS order_items (
                order_item_id INTEGER PRIMARY KEY AUTOINCREMENT,
                order_id INTEGER NOT NULL,
                product_id INTEGER NOT NULL,
                quantity INTEGER NOT NULL CHECK(quantity > 0),
                unit_price REAL NOT NULL CHECK(unit_price >= 0),
                FOREIGN KEY(order_id)
                    REFERENCES orders(order_id) ON DELETE CASCADE,
                FOREIGN KEY(product_id)
                    REFERENCES products(product_id),
                UNIQUE(order_id, product_id)
            )
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_customers_city
            ON customers(city)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_products_category_price
            ON products(category, price)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_orders_customer_date
            ON orders(customer_id, order_date)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_orders_status
            ON orders(status)
            """,
            """
            CREATE VIEW IF NOT EXISTS order_details AS
            SELECT
                o.order_id,
                c.full_name,
                p.product_name,
                oi.quantity,
                oi.unit_price,
                oi.quantity * oi.unit_price AS line_total,
                o.status,
                o.order_date
            FROM orders o
            JOIN customers c ON c.customer_id = o.customer_id
            JOIN order_items oi ON oi.order_id = o.order_id
            JOIN products p ON p.product_id = oi.product_id
            """
        ]

        try:
            with self.connection:
                for statement in statements:
                    self.connection.execute(statement)
        except sqlite3.Error as exc:
            raise DatabaseError(f"Schema creation failed: {exc}") from exc

    def execute(
        self,
        sql: str,
        parameters: Sequence[Any] = ()
    ) -> sqlite3.Cursor:
        """Execute parameterized SQL."""
        try:
            return self.connection.execute(sql, parameters)
        except sqlite3.Error as exc:
            raise DatabaseError(f"SQL execution failed: {exc}") from exc

    def insert_sample_data(self) -> None:
        """DML: INSERT realistic records."""

        customers = [
            ("Atul Pandey", "atul@example.com", "Lucknow"),
            ("Priya Sharma", "priya@example.com", "Delhi"),
            ("Rahul Verma", "rahul@example.com", "Mumbai"),
            ("Neha Singh", "neha@example.com", "Lucknow"),
            ("Amit Kumar", "amit@example.com", "Pune")
        ]

        products = [
            ("Laptop", "Electronics", 65000, 12),
            ("Keyboard", "Electronics", 1500, 50),
            ("Monitor", "Electronics", 12000, 20),
            ("Office Chair", "Furniture", 8500, 15),
            ("Desk", "Furniture", 15000, 8),
            ("Notebook", "Stationery", 100, 200),
            ("Pen", "Stationery", 25, 500)
        ]

        try:
            with self.connection:
                self.connection.executemany(
                    """
                    INSERT INTO customers(full_name, email, city)
                    VALUES (?, ?, ?)
                    """,
                    customers
                )

                self.connection.executemany(
                    """
                    INSERT INTO products(
                        product_name, category, price, stock
                    )
                    VALUES (?, ?, ?, ?)
                    """,
                    products
                )

                orders = [
                    (1, "2026-12-01", "COMPLETED"),
                    (2, "2026-12-02", "COMPLETED"),
                    (3, "2026-12-03", "PENDING"),
                    (1, "2026-12-04", "COMPLETED"),
                    (4, "2026-12-05", "CANCELLED"),
                    (5, "2026-12-06", "COMPLETED")
                ]

                self.connection.executemany(
                    """
                    INSERT INTO orders(customer_id, order_date, status)
                    VALUES (?, ?, ?)
                    """,
                    orders
                )

                items = [
                    (1, 1, 1, 65000),
                    (1, 2, 2, 1500),
                    (2, 3, 1, 12000),
                    (3, 4, 2, 8500),
                    (4, 5, 1, 15000),
                    (5, 6, 3, 100),
                    (6, 7, 5, 25)
                ]

                self.connection.executemany(
                    """
                    INSERT INTO order_items(
                        order_id, product_id, quantity, unit_price
                    )
                    VALUES (?, ?, ?, ?)
                    """,
                    items
                )

            logger.info("Sample data inserted successfully.")

        except sqlite3.Error as exc:
            raise DatabaseError(f"Sample insertion failed: {exc}") from exc

    def display(
        self,
        title: str,
        sql: str,
        parameters: Sequence[Any] = ()
    ) -> list[sqlite3.Row]:
        """Execute a SELECT statement and display its result."""

        print(f"\n{'=' * 65}")
        print(title)
        print("=" * 65)

        cursor = self.execute(sql, parameters)
        rows = cursor.fetchall()

        if not rows:
            print("No records found.")
            return []

        columns = rows[0].keys()
        print(" | ".join(columns))
        print("-" * 65)

        for row in rows:
            print(" | ".join(str(row[column]) for column in columns))

        print(f"\nRecords: {len(rows)}")
        return rows

    def demonstrate_ddl(self) -> None:
        """Demonstrate CREATE, ALTER and DROP."""

        print("\nDDL OPERATIONS")

        with self.connection:
            self.execute(
                """
                CREATE TABLE IF NOT EXISTS database_audit (
                    audit_id INTEGER PRIMARY KEY,
                    event_name TEXT NOT NULL
                )
                """
            )

            self.execute(
                """
                ALTER TABLE database_audit
                ADD COLUMN event_time TEXT
                """
            )

        print("CREATE TABLE: successful")
        print("ALTER TABLE: successful")

        with self.connection:
            self.execute("DROP TABLE database_audit")

        print("DROP TABLE: successful")

    def demonstrate_dml(self) -> None:
        """Demonstrate INSERT, UPDATE and DELETE."""

        print("\nDML OPERATIONS")

        with self.connection:
            self.execute(
                """
                INSERT INTO products(
                    product_name, category, price, stock
                )
                VALUES (?, ?, ?, ?)
                """,
                ("Temporary Product", "Testing", 50, 10)
            )

            self.execute(
                """
                UPDATE products
                SET price = ?, stock = ?
                WHERE product_name = ?
                """,
                (60, 20, "Temporary Product")
            )

            self.execute(
                """
                DELETE FROM products
                WHERE product_name = ?
                """,
                ("Temporary Product",)
            )

        print("INSERT, UPDATE and DELETE completed.")

    @contextmanager
    def transaction(self):
        """Provide an explicit transaction with rollback on failure."""

        try:
            self.connection.execute("BEGIN")
            yield
            self.connection.commit()
        except Exception:
            self.connection.rollback()
            raise

    def demonstrate_transactions(self) -> None:
        print("\nTRANSACTION MANAGEMENT")

        initial_stock = self.execute(
            "SELECT stock FROM products WHERE product_id = 1"
        ).fetchone()["stock"]

        try:
            with self.transaction():
                self.execute(
                    """
                    UPDATE products
                    SET stock = stock - 1
                    WHERE product_id = 1 AND stock > 0
                    """
                )

                raise RuntimeError("Simulated transaction failure")

        except RuntimeError:
            logger.info("Transaction rolled back.")

        final_stock = self.execute(
            "SELECT stock FROM products WHERE product_id = 1"
        ).fetchone()["stock"]

        assert initial_stock == final_stock
        print(f"Stock before rollback: {initial_stock}")
        print(f"Stock after rollback:  {final_stock}")

    def run_queries(self) -> None:
        """Demonstrate SELECT, filtering, sorting and aggregation."""

        self.display(
            "1. SELECT: Retrieve all customers",
            "SELECT * FROM customers"
        )

        self.display(
            "2. WHERE: Filter customers by city",
            "SELECT full_name, city FROM customers WHERE city = ?",
            ("Lucknow",)
        )

        self.display(
            "3. AND / OR: Multiple conditions",
            """
            SELECT product_name, price, stock
            FROM products
            WHERE category = ? AND price > ?
            """,
            ("Electronics", 1000)
        )

        self.display(
            "4. BETWEEN: Price range",
            """
            SELECT product_name, price
            FROM products
            WHERE price BETWEEN ? AND ?
            """,
            (1000, 15000)
        )

        self.display(
            "5. IN: Multiple categories",
            """
            SELECT product_name, category
            FROM products
            WHERE category IN (?, ?)
            """,
            ("Electronics", "Furniture")
        )

        self.display(
            "6. LIKE: Pattern matching",
            """
            SELECT full_name
            FROM customers
            WHERE full_name LIKE ?
            """,
            ("A%",)
        )

        self.display(
            "7. ORDER BY: Descending price",
            """
            SELECT product_name, price
            FROM products
            ORDER BY price DESC, product_name ASC
            """
        )

        self.display(
            "8. LIMIT: Top three expensive products",
            """
            SELECT product_name, price
            FROM products
            ORDER BY price DESC
            LIMIT 3
            """
        )

        self.display(
            "9. COUNT, SUM, AVG, MIN and MAX",
            """
            SELECT
                COUNT(*) AS product_count,
                SUM(stock) AS total_stock,
                ROUND(AVG(price), 2) AS average_price,
                MIN(price) AS minimum_price,
                MAX(price) AS maximum_price
            FROM products
            """
        )

        self.display(
            "10. GROUP BY: Category statistics",
            """
            SELECT
                category,
                COUNT(*) AS product_count,
                ROUND(AVG(price), 2) AS average_price,
                SUM(stock) AS available_stock
            FROM products
            GROUP BY category
            ORDER BY average_price DESC
            """
        )

        self.display(
            "11. HAVING: Categories with average price above 5000",
            """
            SELECT category, AVG(price) AS average_price
            FROM products
            GROUP BY category
            HAVING AVG(price) > ?
            ORDER BY average_price DESC
            """,
            (5000,)
        )

        self.display(
            "12. INNER JOIN: Orders with customer information",
            """
            SELECT
                o.order_id,
                c.full_name,
                o.order_date,
                o.status
            FROM orders o
            INNER JOIN customers c
                ON o.customer_id = c.customer_id
            ORDER BY o.order_date
            """
        )

        self.display(
            "13. LEFT JOIN: Customers and their orders",
            """
            SELECT
                c.full_name,
                COUNT(o.order_id) AS order_count
            FROM customers c
            LEFT JOIN orders o
                ON c.customer_id = o.customer_id
            GROUP BY c.customer_id, c.full_name
            ORDER BY order_count DESC, c.full_name
            """
        )

        self.display(
            "14. Subquery: Products above average price",
            """
            SELECT product_name, price
            FROM products
            WHERE price > (SELECT AVG(price) FROM products)
            ORDER BY price DESC
            """
        )

        self.display(
            "15. CASE: Stock classification",
            """
            SELECT
                product_name,
                stock,
                CASE
                    WHEN stock = 0 THEN 'OUT OF STOCK'
                    WHEN stock < 10 THEN 'LOW STOCK'
                    ELSE 'AVAILABLE'
                END AS stock_status
            FROM products
            ORDER BY stock
            """
        )

        self.display(
            "16. DISTINCT: Unique customer cities",
            """
            SELECT DISTINCT city
            FROM customers
            ORDER BY city
            """
        )

        self.display(
            "17. VIEW: Detailed order information",
            """
            SELECT *
            FROM order_details
            ORDER BY order_id
            """
        )

        self.display(
            "18. CTE: Revenue by customer",
            """
            WITH customer_revenue AS (
                SELECT
                    o.customer_id,
                    SUM(oi.quantity * oi.unit_price) AS revenue
                FROM orders o
                JOIN order_items oi
                    ON o.order_id = oi.order_id
                WHERE o.status = 'COMPLETED'
                GROUP BY o.customer_id
            )
            SELECT
                c.full_name,
                COALESCE(cr.revenue, 0) AS revenue
            FROM customers c
            LEFT JOIN customer_revenue cr
                ON c.customer_id = cr.customer_id
            ORDER BY revenue DESC
            """
        )

    def demonstrate_constraints(self) -> None:
        """Verify that database constraints reject invalid data."""

        print("\nCONSTRAINT VALIDATION")

        invalid_operations = [
            (
                "Negative product price",
                """
                INSERT INTO products(
                    product_name, category, price, stock
                )
                VALUES ('Invalid Product', 'Testing', -10, 5)
                """
            ),
            (
                "Duplicate customer email",
                """
                INSERT INTO customers(full_name, email, city)
                VALUES ('Duplicate', 'atul@example.com', 'Delhi')
                """
            ),
            (
                "Invalid foreign key",
                """
                INSERT INTO orders(customer_id, order_date, status)
                VALUES (99999, '2026-12-10', 'PENDING')
                """
            )
        ]

        for description, statement in invalid_operations:
            try:
                with self.connection:
                    self.execute(statement)
            except sqlite3.IntegrityError:
                print(f"Rejected correctly: {description}")
            else:
                raise AssertionError(
                    f"Constraint did not reject: {description}"
                )

    def close(self) -> None:
        self.connection.close()


def main() -> None:
    database = SQLFundamentals()

    try:
        database.demonstrate_ddl()
        database.insert_sample_data()
        database.demonstrate_dml()
        database.run_queries()
        database.demonstrate_constraints()
        database.demonstrate_transactions()

        print("\nSQL FUNDAMENTALS EXECUTION COMPLETED.")

    except (DatabaseError, sqlite3.Error) as exc:
        logger.exception("Database operation failed: %s", exc)
        raise

    finally:
        database.close()


if __name__ == "__main__":
    main()

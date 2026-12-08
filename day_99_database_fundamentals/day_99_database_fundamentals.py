
import sqlite3
from dataclasses import dataclass
from typing import Any


@dataclass
class DatabaseConfig:
    name: str = ":memory:"
    timeout: float = 5.0


class DatabaseError(Exception):
    pass


class LibraryDatabase:
    """Demonstrates relational database fundamentals using SQLite."""

    def __init__(self, config: DatabaseConfig):
        self.connection = sqlite3.connect(
            config.name,
            timeout=config.timeout
        )
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA journal_mode = MEMORY")
        self.connection.execute("PRAGMA busy_timeout = 5000")

    def create_schema(self) -> None:
        self.connection.executescript("""
            CREATE TABLE IF NOT EXISTS authors (
                author_id INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE
            );

            CREATE TABLE IF NOT EXISTS books (
                book_id INTEGER PRIMARY KEY,
                title TEXT NOT NULL,
                author_id INTEGER NOT NULL,
                publication_year INTEGER CHECK (
                    publication_year BETWEEN 1000 AND 2100
                ),
                price NUMERIC NOT NULL CHECK (price >= 0),
                FOREIGN KEY (author_id)
                    REFERENCES authors(author_id)
                    ON DELETE RESTRICT
            );

            CREATE TABLE IF NOT EXISTS members (
                member_id INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE
            );

            CREATE TABLE IF NOT EXISTS loans (
                loan_id INTEGER PRIMARY KEY,
                book_id INTEGER NOT NULL,
                member_id INTEGER NOT NULL,
                loan_date TEXT NOT NULL,
                return_date TEXT,
                FOREIGN KEY (book_id)
                    REFERENCES books(book_id),
                FOREIGN KEY (member_id)
                    REFERENCES members(member_id),
                CHECK (
                    return_date IS NULL
                    OR return_date >= loan_date
                )
            );

            CREATE INDEX IF NOT EXISTS idx_books_author
                ON books(author_id);

            CREATE INDEX IF NOT EXISTS idx_books_title
                ON books(title);

            CREATE INDEX IF NOT EXISTS idx_loans_member
                ON loans(member_id);

            CREATE INDEX IF NOT EXISTS idx_loans_active
                ON loans(book_id)
                WHERE return_date IS NULL;
        """)

    def insert_sample_data(self) -> None:
        authors = [
            ("Martin Fowler", "martin@example.com"),
            ("Robert C. Martin", "robert@example.com"),
            ("Andrew Tanenbaum", "andrew@example.com")
        ]

        books = [
            ("Database Systems", 3, 2020, 750.00),
            ("Clean Architecture", 2, 2017, 650.00),
            ("Refactoring", 1, 2018, 800.00),
            ("Distributed Systems", 3, 2022, 900.00)
        ]

        members = [
            ("Aarav Sharma", "aarav@example.com"),
            ("Priya Verma", "priya@example.com"),
            ("Rahul Singh", "rahul@example.com")
        ]

        with self.connection:
            self.connection.executemany(
                "INSERT INTO authors(name, email) VALUES (?, ?)",
                authors
            )

            self.connection.executemany(
                """
                INSERT INTO books(
                    title, author_id, publication_year, price
                ) VALUES (?, ?, ?, ?)
                """,
                books
            )

            self.connection.executemany(
                "INSERT INTO members(name, email) VALUES (?, ?)",
                members
            )

    def execute_query(
        self,
        sql: str,
        parameters: tuple[Any, ...] = ()
    ) -> list[sqlite3.Row]:
        try:
            return self.connection.execute(
                sql, parameters
            ).fetchall()
        except sqlite3.Error as error:
            raise DatabaseError(str(error)) from error

    def create_loan(
        self,
        book_id: int,
        member_id: int,
        loan_date: str
    ) -> int:
        try:
            with self.connection:
                cursor = self.connection.execute(
                    """
                    INSERT INTO loans(
                        book_id, member_id, loan_date
                    ) VALUES (?, ?, ?)
                    """,
                    (book_id, member_id, loan_date)
                )
                return cursor.lastrowid
        except sqlite3.Error as error:
            raise DatabaseError(
                f"Loan creation failed: {error}"
            ) from error

    def return_book(self, loan_id: int, return_date: str) -> None:
        try:
            with self.connection:
                cursor = self.connection.execute(
                    """
                    UPDATE loans
                    SET return_date = ?
                    WHERE loan_id = ?
                      AND return_date IS NULL
                    """,
                    (return_date, loan_id)
                )

                if cursor.rowcount == 0:
                    raise DatabaseError(
                        "Loan does not exist or is already closed"
                    )
        except sqlite3.Error as error:
            raise DatabaseError(str(error)) from error

    def demonstrate_transaction_rollback(self) -> None:
        try:
            with self.connection:
                self.connection.execute(
                    """
                    INSERT INTO members(name, email)
                    VALUES (?, ?)
                    """,
                    ("Temporary Member", "temporary@example.com")
                )

                # Duplicate email violates UNIQUE.
                self.connection.execute(
                    """
                    INSERT INTO members(name, email)
                    VALUES (?, ?)
                    """,
                    ("Duplicate Member", "temporary@example.com")
                )
        except sqlite3.IntegrityError:
            print("Transaction rolled back after constraint violation.")

    def demonstrate_normalization(self) -> None:
        print("\nNORMALIZED RELATIONAL STRUCTURE")
        print("Authors: author_id, name, email")
        print("Books: book_id, title, author_id, price")
        print("Members: member_id, name, email")
        print("Loans: loan_id, book_id, member_id, dates")
        print("Relationships use foreign keys instead of repeated data.")

    def inspect_schema(self) -> None:
        print("\nDATABASE SCHEMA")
        rows = self.execute_query("""
            SELECT name, type
            FROM sqlite_master
            WHERE type IN ('table', 'index', 'view')
              AND name NOT LIKE 'sqlite_%'
            ORDER BY type, name
        """)

        for row in rows:
            print(f"{row['type']}: {row['name']}")

    def list_books(self) -> None:
        print("\nBOOK CATALOG")

        rows = self.execute_query("""
            SELECT
                b.book_id,
                b.title,
                a.name AS author,
                b.publication_year,
                b.price
            FROM books b
            JOIN authors a
                ON b.author_id = a.author_id
            ORDER BY b.title
        """)

        for row in rows:
            print(
                f"{row['book_id']}: {row['title']} | "
                f"{row['author']} | "
                f"{row['publication_year']} | "
                f"₹{row['price']}"
            )

    def aggregate_report(self) -> None:
        print("\nAUTHOR STATISTICS")

        rows = self.execute_query("""
            SELECT
                a.name,
                COUNT(b.book_id) AS total_books,
                COALESCE(AVG(b.price), 0) AS average_price
            FROM authors a
            LEFT JOIN books b
                ON a.author_id = b.author_id
            GROUP BY a.author_id, a.name
            ORDER BY total_books DESC
        """)

        for row in rows:
            print(
                f"{row['name']}: "
                f"{row['total_books']} books, "
                f"average price ₹{row['average_price']:.2f}"
            )

    def active_loans(self) -> None:
        print("\nACTIVE LOANS")

        rows = self.execute_query("""
            SELECT
                l.loan_id,
                b.title,
                m.name AS member,
                l.loan_date
            FROM loans l
            JOIN books b ON l.book_id = b.book_id
            JOIN members m ON l.member_id = m.member_id
            WHERE l.return_date IS NULL
            ORDER BY l.loan_date
        """)

        for row in rows:
            print(
                f"Loan {row['loan_id']}: "
                f"{row['title']} -> {row['member']}"
            )

    def demonstrate_cte(self) -> None:
        print("\nCOMMON TABLE EXPRESSION")

        rows = self.execute_query("""
            WITH author_totals AS (
                SELECT
                    author_id,
                    COUNT(*) AS book_count
                FROM books
                GROUP BY author_id
            )
            SELECT
                a.name,
                at.book_count
            FROM authors a
            JOIN author_totals at
                ON a.author_id = at.author_id
            WHERE at.book_count >= 2
        """)

        for row in rows:
            print(f"{row['name']}: {row['book_count']} books")

    def demonstrate_parameterized_queries(self) -> None:
        print("\nPARAMETERIZED SEARCH")

        search_term = "Database"

        rows = self.execute_query(
            """
            SELECT book_id, title
            FROM books
            WHERE title LIKE ?
            """,
            (f"%{search_term}%",)
        )

        for row in rows:
            print(f"{row['book_id']}: {row['title']}")

    def demonstrate_constraints(self) -> None:
        print("\nCONSTRAINT VALIDATION")

        invalid_operations = [
            (
                "Negative price",
                """
                INSERT INTO books(
                    title, author_id, publication_year, price
                ) VALUES (?, ?, ?, ?)
                """,
                ("Invalid Book", 1, 2020, -100)
            ),
            (
                "Unknown author",
                """
                INSERT INTO books(
                    title, author_id, publication_year, price
                ) VALUES (?, ?, ?, ?)
                """,
                ("Unknown Author Book", 999, 2020, 100)
            )
        ]

        for description, sql, values in invalid_operations:
            try:
                with self.connection:
                    self.connection.execute(sql, values)
            except sqlite3.IntegrityError as error:
                print(f"{description} rejected: {error}")

    def run(self) -> None:
        try:
            self.create_schema()
            self.insert_sample_data()

            self.demonstrate_normalization()
            self.inspect_schema()
            self.list_books()
            self.aggregate_report()
            self.demonstrate_cte()
            self.demonstrate_parameterized_queries()

            loan_id = self.create_loan(
                book_id=1,
                member_id=1,
                loan_date="2026-12-08"
            )

            self.active_loans()
            self.return_book(loan_id, "2026-12-10")

            self.demonstrate_transaction_rollback()
            self.demonstrate_constraints()

            remaining = self.execute_query(
                """
                SELECT COUNT(*) AS total
                FROM members
                WHERE email = ?
                """,
                ("temporary@example.com",)
            )

            assert remaining[0]["total"] == 0

            print("\nAll database demonstrations completed.")

        finally:
            self.connection.close()


def main() -> None:
    config = DatabaseConfig()
    database = LibraryDatabase(config)
    database.run()


if __name__ == "__main__":
    main()

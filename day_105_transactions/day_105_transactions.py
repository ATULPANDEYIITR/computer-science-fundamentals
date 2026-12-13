#!/usr/bin/env python3
"""
ACID Transactions Demonstration
Python 3 | Standard Library Only

Demonstrates:
- Atomicity
- Consistency
- Isolation
- Durability
- Transaction lifecycle
- Commit and rollback
- Concurrent transaction protection
"""

import sqlite3
import threading
import logging
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Optional

DATABASE = Path("acid_transactions.db")
INITIAL_BALANCE = Decimal("10000.00")
MIN_TRANSFER = Decimal("0.01")

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)


class TransactionError(Exception):
    """Raised when a transaction cannot be completed."""


class AccountNotFoundError(TransactionError):
    pass


class InsufficientFundsError(TransactionError):
    pass


class BankDatabase:
    def __init__(self, database: Path = DATABASE):
        self.database = str(database)
        self.lock = threading.RLock()
        self.initialize()

    def connect(self):
        connection = sqlite3.connect(
            self.database,
            timeout=10,
            isolation_level=None
        )
        connection.execute("PRAGMA foreign_keys = ON")
        connection.execute("PRAGMA busy_timeout = 10000")
        return connection

    def initialize(self):
        with self.connect() as connection:
            connection.execute("""
                CREATE TABLE IF NOT EXISTS accounts (
                    account_id INTEGER PRIMARY KEY,
                    owner TEXT NOT NULL,
                    balance_cents INTEGER NOT NULL
                        CHECK(balance_cents >= 0)
                )
            """)

            connection.execute("""
                CREATE TABLE IF NOT EXISTS transactions (
                    transaction_id INTEGER PRIMARY KEY AUTOINCREMENT,
                    source_account INTEGER NOT NULL,
                    destination_account INTEGER NOT NULL,
                    amount_cents INTEGER NOT NULL
                        CHECK(amount_cents > 0),
                    status TEXT NOT NULL
                        CHECK(status IN ('COMMITTED', 'ROLLED_BACK')),
                    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    FOREIGN KEY(source_account)
                        REFERENCES accounts(account_id),
                    FOREIGN KEY(destination_account)
                        REFERENCES accounts(account_id)
                )
            """)

            connection.execute("""
                INSERT OR IGNORE INTO accounts
                (account_id, owner, balance_cents)
                VALUES
                (1, 'Alice', 1000000),
                (2, 'Bob', 500000)
            """)

    @staticmethod
    def to_cents(amount: Decimal) -> int:
        if not amount.is_finite() or amount <= 0:
            raise ValueError("Amount must be a positive finite number.")

        if amount.as_tuple().exponent < -2:
            raise ValueError("Amount cannot contain more than two decimal places.")

        return int(amount * 100)

    def get_balance(self, account_id: int) -> Decimal:
        with self.connect() as connection:
            row = connection.execute(
                "SELECT balance_cents FROM accounts WHERE account_id = ?",
                (account_id,)
            ).fetchone()

        if row is None:
            raise AccountNotFoundError("Account does not exist.")

        return Decimal(row[0]) / 100

    def transfer(
        self,
        source_id: int,
        destination_id: int,
        amount: Decimal,
        simulate_failure: bool = False
    ) -> int:
        if source_id == destination_id:
            raise ValueError("Source and destination must differ.")

        if source_id <= 0 or destination_id <= 0:
            raise ValueError("Account IDs must be positive.")

        amount_cents = self.to_cents(amount)

        with self.lock:
            connection = self.connect()

            try:
                # BEGIN IMMEDIATE acquires a write reservation.
                connection.execute("BEGIN IMMEDIATE")

                source = connection.execute(
                    "SELECT balance_cents FROM accounts WHERE account_id = ?",
                    (source_id,)
                ).fetchone()

                destination = connection.execute(
                    "SELECT balance_cents FROM accounts WHERE account_id = ?",
                    (destination_id,)
                ).fetchone()

                if source is None or destination is None:
                    raise AccountNotFoundError("One or both accounts do not exist.")

                if source[0] < amount_cents:
                    raise InsufficientFundsError("Insufficient account balance.")

                connection.execute(
                    """
                    UPDATE accounts
                    SET balance_cents = balance_cents - ?
                    WHERE account_id = ?
                    """,
                    (amount_cents, source_id)
                )

                if simulate_failure:
                    raise TransactionError("Simulated failure after debit.")

                connection.execute(
                    """
                    UPDATE accounts
                    SET balance_cents = balance_cents + ?
                    WHERE account_id = ?
                    """,
                    (amount_cents, destination_id)
                )

                cursor = connection.execute(
                    """
                    INSERT INTO transactions (
                        source_account,
                        destination_account,
                        amount_cents,
                        status
                    )
                    VALUES (?, ?, ?, 'COMMITTED')
                    """,
                    (source_id, destination_id, amount_cents)
                )

                connection.execute("COMMIT")

                logging.info("Transaction committed.")
                return cursor.lastrowid

            except Exception:
                if connection.in_transaction:
                    connection.execute("ROLLBACK")

                logging.warning("Transaction rolled back.")
                raise

            finally:
                connection.close()

    def transaction_history(self):
        with self.connect() as connection:
            return connection.execute("""
                SELECT transaction_id,
                       source_account,
                       destination_account,
                       amount_cents,
                       status,
                       created_at
                FROM transactions
                ORDER BY transaction_id DESC
            """).fetchall()


def main():
    bank = BankDatabase()

    print("\nINITIAL ACCOUNT BALANCES")
    print("Alice:", bank.get_balance(1))
    print("Bob:", bank.get_balance(2))

    print("\nSUCCESSFUL TRANSACTION")

    try:
        transaction_id = bank.transfer(
            1, 2, Decimal("500.00")
        )
        print("Committed transaction:", transaction_id)
    except TransactionError as error:
        print("Transaction failed:", error)

    print("\nSIMULATED FAILURE")

    try:
        bank.transfer(
            1, 2, Decimal("200.00"),
            simulate_failure=True
        )
    except TransactionError as error:
        print("Rollback executed:", error)

    print("\nFINAL ACCOUNT BALANCES")
    print("Alice:", bank.get_balance(1))
    print("Bob:", bank.get_balance(2))

    print("\nTRANSACTION HISTORY")

    for transaction in bank.transaction_history():
        print(transaction)


if __name__ == "__main__":
    main()

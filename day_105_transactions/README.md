# ACID Transactions: Commit, Rollback and Transaction Lifecycle

## 1. Overview

This project demonstrates database transaction management through a
banking money-transfer application.

It implements the four fundamental ACID properties:

1. Atomicity
2. Consistency
3. Isolation
4. Durability

The application transfers money between two accounts while ensuring
that incomplete operations do not leave inconsistent account balances.

The same underlying transaction problem is implemented independently
in:

- Python 3
- JavaScript (Node.js)
- C++17
- Java 17
- PostgreSQL

## 2. Problem Statement

Consider two bank accounts:

| Account | Initial Balance |
|---------|----------------:|
| Alice   | 10,000.00       |
| Bob     | 5,000.00        |

Alice transfers 500.00 to Bob.

The expected result is:

| Account | Final Balance |
|---------|--------------:|
| Alice   | 9,500.00      |
| Bob     | 5,500.00      |

The operation contains two essential updates:

1. Deduct money from Alice.
2. Add the same amount to Bob.

Both updates must succeed together.

If the application fails after deducting money from Alice but before
crediting Bob, the original account balances must be restored.

This is the central problem solved by database transactions.

## 3. ACID Properties

### 3.1 Atomicity

Atomicity means all operations within a transaction succeed together
or fail together.

Example:

- Debit Alice: successful.
- Credit Bob: unsuccessful.
- Transaction: rolled back.

The debit must not remain permanently applied.

SQL commands:

    BEGIN;
    UPDATE bank_accounts SET balance = balance - 500 WHERE account_id = 1;
    UPDATE bank_accounts SET balance = balance + 500 WHERE account_id = 2;
    COMMIT;

If an error occurs:

    ROLLBACK;

### 3.2 Consistency

Consistency ensures that every committed transaction preserves
database rules and constraints.

Examples:

- Account balances cannot become negative.
- Transfer amounts must be positive.
- Source and destination accounts must differ.
- Account references must identify existing accounts.

The implementations validate inputs and enforce balance constraints.

PostgreSQL also uses database-level CHECK constraints and foreign keys.

### 3.3 Isolation

Isolation controls how concurrent transactions interact.

Consider two transactions attempting to withdraw money from the
same account.

Without appropriate concurrency control, both operations could
read the same initial balance and produce an incorrect result.

The implementations demonstrate isolation through:

- Python: SQLite write transactions and application locking.
- JavaScript: asynchronous mutex.
- C++17: mutex-based synchronization.
- Java 17: ReentrantLock.
- PostgreSQL: row-level locks and transaction isolation levels.

PostgreSQL supports these isolation levels:

| Isolation Level | Description |
|-----------------|-------------|
| READ UNCOMMITTED | PostgreSQL treats this as READ COMMITTED. |
| READ COMMITTED | Each statement sees a committed snapshot. |
| REPEATABLE READ | The transaction maintains a consistent snapshot. |
| SERIALIZABLE | Concurrent execution is restricted to serializable outcomes. |

### 3.4 Durability

Durability ensures that committed database changes survive failures
according to the database's configured persistence guarantees.

PostgreSQL provides durability through its write-ahead logging
mechanism.

SQLite also provides persistent storage and transaction recovery.

The Python and PostgreSQL implementations use persistent database
storage.

The JavaScript, C++17 and Java implementations use in-memory data
structures. Their demonstrations provide logical commit and rollback
behavior but do not provide crash-safe persistent durability.

A production implementation should use a persistent transactional
database.

## 4. Transaction Lifecycle

A transaction follows this general lifecycle:

1. Begin transaction.
2. Read required records.
3. Validate business rules.
4. Execute updates.
5. Check consistency.
6. Commit if every operation succeeds.
7. Roll back if an operation fails.

Transaction state flow:

    BEGIN
      |
      v
    ACTIVE
      |
      v
    EXECUTING
      |
      v
    VALIDATING
      |
      +----------+
      |          |
      v          v
    COMMIT    ROLLBACK
      |          |
      v          v
    COMMITTED  ABORTED

### COMMIT

COMMIT permanently accepts the changes made by the transaction
according to the database's durability configuration.

### ROLLBACK

ROLLBACK cancels uncommitted changes and restores the transaction's
previous database state.

## 5. Project Structure

    acid-transactions/
    |
    |-- acid_transactions.py
    |-- acid_transactions.js
    |-- acid_transactions.cpp
    |-- AcidTransactions.java
    |-- acid_transactions.sql
    |
    |-- README.md

Each implementation is independent.

## 6. Requirements

### Python

- Python 3.9 or newer.
- SQLite support from the Python standard library.

No external packages are required.

### JavaScript

- Node.js 18 or newer.
- Built-in crypto module.

No npm packages are required.

### C++17

- C++17-compatible compiler.
- Standard C++ library.
- Thread support.

### Java

- JDK 17 or newer.

### PostgreSQL

- PostgreSQL 14 or newer.
- psql command-line client.

## 7. Execution Instructions

### 7.1 Python

Save the Python implementation as:

    acid_transactions.py

Execute:

    python acid_transactions.py

The program creates:

    acid_transactions.db

The database contains account and transaction tables.

### 7.2 JavaScript

Save the JavaScript implementation as:

    acid_transactions.js

Execute:

    node acid_transactions.js

The application uses Node.js built-in modules.

### 7.3 C++17

Save the implementation as:

    acid_transactions.cpp

Compile:

    g++ -std=c++17 -O2 -pthread acid_transactions.cpp -o acid_transactions

Execute:

    ./acid_transactions

On Windows:

    g++ -std=c++17 -O2 -pthread acid_transactions.cpp -o acid_transactions.exe

    .\acid_transactions.exe

### 7.4 Java 17

Save the Java implementation as:

    AcidTransactions.java

Compile:

    javac AcidTransactions.java

Execute:

    java AcidTransactions

### 7.5 PostgreSQL

Save the SQL implementation as:

    acid_transactions.sql

Execute:

    psql -U postgres -d postgres -f acid_transactions.sql

The PostgreSQL database user must have permission to create tables,
functions and execute transactions.

## 8. Testing Scenarios

### Test 1: Successful Transaction

Input:

    Source Account: 1
    Destination Account: 2
    Amount: 500.00

Expected result:

    Alice: 9500.00
    Bob:   5500.00

Expected status:

    COMMITTED

### Test 2: Simulated Failure

Input:

    Source Account: 1
    Destination Account: 2
    Amount: 200.00
    Simulate Failure: TRUE

Expected result:

    Transaction rolled back.

Account balances must remain unchanged from their pre-transaction
values.

### Test 3: Insufficient Funds

Input:

    Source Account: 1
    Destination Account: 2
    Amount: 999999.00

Expected result:

    Insufficient funds.

No account balance should change.

### Test 4: Invalid Amount

Input:

    Amount: -100.00

Expected result:

    Validation error.

### Test 5: Missing Account

Input:

    Source Account: 999
    Destination Account: 2

Expected result:

    Account not found.

### Test 6: Same Account Transfer

Input:

    Source Account: 1
    Destination Account: 1

Expected result:

    Source and destination must differ.

### Test 7: Precision Validation

Input:

    Amount: 100.123

Expected result:

    Maximum two decimal places are allowed.

## 9. Implementation Details

### Python

Uses SQLite with:

- Explicit transaction control.
- BEGIN IMMEDIATE.
- COMMIT.
- ROLLBACK.
- Foreign-key constraints.
- Parameterized SQL queries.
- Integer-based monetary storage.
- Thread synchronization.

BEGIN IMMEDIATE obtains a write reservation before performing
the transaction.

### JavaScript

Uses:

- Map for account storage.
- Promise-based mutex.
- Immutable transaction history records.
- UUID transaction identifiers.
- Snapshot-based rollback.
- Integer cents for monetary calculations.

This implementation demonstrates logical transaction behavior
without an external database.

### C++17

Uses:

- unordered_map for account lookup.
- vector for transaction history.
- mutex and lock_guard.
- Integer-based currency representation.
- State snapshots for rollback.
- Exception-based error handling.

### Java 17

Uses:

- HashMap for account storage.
- ArrayList for transaction history.
- ReentrantLock for synchronization.
- BigDecimal for monetary input validation.
- Integer cents for account balances.
- Records for transaction representation.
- UUID transaction identifiers.

### PostgreSQL

Uses:

- Relational tables.
- Primary keys.
- Foreign keys.
- CHECK constraints.
- PL/pgSQL transaction function.
- Explicit BEGIN and COMMIT.
- ROLLBACK.
- SELECT FOR UPDATE.
- SERIALIZABLE isolation demonstration.

The database performs transaction management and maintains
persistent records.

## 10. Complexity Analysis

Let:

- N = number of accounts.
- T = number of transactions.
- A = number of account updates in a transfer.

| Operation | Expected Complexity |
|-----------|---------------------|
| Account lookup using hash maps | O(1) |
| Account update using hash maps | O(1) |
| Transfer with indexed account access | O(1) |
| Transaction history append | O(1) amortized |
| Transaction history retrieval | O(T) |
| Full account snapshot | O(N) |

The in-memory implementations use complete account snapshots
for straightforward rollback demonstrations.

Their snapshot-based rollback requires O(N) time and space
per transaction.

The Python and PostgreSQL implementations use database-managed
transaction mechanisms instead of copying the entire account table.

With appropriate primary-key indexes, account lookup is
typically O(log N).

Database transaction costs also depend on locking, indexes,
logging, storage and concurrent workload.

## 11. Security and Reliability Considerations

Production transaction systems should implement:

1. Parameterized SQL queries.
2. Authentication and authorization.
3. Least-privilege database access.
4. Atomic database updates.
5. Database-level integrity constraints.
6. Deadlock detection and retry policies.
7. Transaction timeouts.
8. Idempotency keys for duplicate request protection.
9. Audit logging.
10. Encrypted network communication.
11. Backup and recovery procedures.
12. Monitoring and alerting.

Money should never be represented using ordinary binary floating-point
arithmetic in production financial systems.

Use integer minor currency units or an appropriate decimal type.

## 12. Important Technical Considerations

### Database Transactions vs Application-Level Simulation

The JavaScript, C++17 and Java examples demonstrate transaction
principles using in-memory state.

A mutex prevents simultaneous modifications within the same
application process, but it does not provide database isolation
across multiple application instances.

Snapshot restoration demonstrates rollback but is not equivalent
to database-managed transaction logging.

For production systems, use a transactional database.

### PostgreSQL Exception Handling

PostgreSQL automatically aborts the current transaction when
an unhandled SQL error occurs.

The example catches the simulated error inside a PL/pgSQL
exception block, allowing the outer transaction to remain usable.

### Isolation and Deadlocks

Concurrent transactions may produce deadlocks when they lock
resources in conflicting orders.

Locking account rows in ascending account ID order reduces
the possibility of deadlocks in this transfer operation.

Production systems should still implement deadlock handling
and bounded retries.

### Durability Configuration

PostgreSQL durability depends on its configuration, storage
reliability and commit settings.

For stronger crash-safety guarantees, review:

- fsync
- synchronous_commit
- full_page_writes
- WAL configuration
- Backup and recovery policies

## 13. Learning Outcomes

After completing this project, learners should understand:

- What a database transaction is.
- Why ACID properties are necessary.
- How atomicity prevents partial updates.
- How consistency protects business rules.
- How isolation controls concurrent operations.
- How durability protects committed changes.
- How BEGIN starts a transaction.
- How COMMIT accepts changes.
- How ROLLBACK reverses uncommitted changes.
- How locks prevent conflicting updates.
- How database constraints protect data integrity.
- Why application-level rollback differs from database rollback.

## 14. Conclusion

This project provides five independent implementations of the
same banking transaction problem.

The examples demonstrate transaction lifecycle management,
commit, rollback, validation, concurrency control and ACID
principles.

The PostgreSQL implementation provides the database-backed
transaction model, while the other implementations demonstrate
the underlying concepts using their respective language features.

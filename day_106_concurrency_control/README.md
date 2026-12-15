# Concurrency Control: Locks, Isolation Levels, Serializability and MVCC

## 1. Problem description

Concurrency control is a database management mechanism that coordinates simultaneous transactions while maintaining data consistency and transaction isolation.

When multiple transactions access or modify the same database records, several problems can occur:

- Dirty reads: A transaction reads data written by another uncommitted transaction.
- Non-repeatable reads: A transaction reads the same record twice and obtains different values.
- Phantom reads: Repeated queries return different sets of records because another transaction inserts or deletes matching rows.
- Lost updates: Concurrent transactions overwrite each other's changes.
- Write conflicts: Multiple transactions attempt incompatible modifications.
- Serialization anomalies: Concurrent execution produces a result that cannot be explained by an equivalent serial execution.

This project implements a concurrency control analyzer in five technologies:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

All implementations analyze transaction schedules and examine the fundamental mechanisms used to maintain database consistency.

## 2. Core concepts

### 2.1 Lock-based concurrency control

Locks regulate access to shared database resources.

Two fundamental lock modes are supported.

**Shared lock (S)**

- Allows multiple transactions to read the same resource.
- Prevents another transaction from acquiring an exclusive lock.

**Exclusive lock (X)**

- Allows a transaction to modify a resource.
- Prevents other transactions from obtaining shared or exclusive locks on that resource.

Lock compatibility:

| Existing lock | Requested shared | Requested exclusive |
|---|---|---|
| Shared | Compatible | Conflict |
| Exclusive | Conflict | Conflict |

A database lock manager must also handle waiting transactions, deadlocks, lock upgrades and lock release.

### 2.2 Two-Phase Locking

Two-Phase Locking (2PL) divides transaction execution into two phases.

**Growing phase**

Transactions acquire locks but do not release them.

**Shrinking phase**

Transactions release locks but cannot acquire new locks.

Strict 2PL retains exclusive locks until transaction completion. Rigorous 2PL retains both shared and exclusive locks until completion.

The analyzers examine lock acquisition patterns and identify potential violations of the growing-phase and shrinking-phase rules.

### 2.3 Isolation levels

The implementations support four standard SQL isolation levels.

| Isolation level | Dirty reads | Non-repeatable reads | Phantom reads |
|---|---|---|---|
| Read Uncommitted | Possible | Possible | Possible |
| Read Committed | Prevented | Possible | Possible |
| Repeatable Read | Prevented | Prevented | Database-dependent |
| Serializable | Prevented | Prevented | Prevented |

PostgreSQL implements READ UNCOMMITTED using READ COMMITTED behavior.

PostgreSQL REPEATABLE READ uses snapshot isolation and prevents phantom reads in its implementation, although snapshot isolation is not equivalent to full serializability.

SERIALIZABLE provides the strongest standard isolation guarantee.

### 2.4 Conflict serializability

A transaction schedule is conflict-serializable when its operations can be rearranged into a serial execution without changing the outcome of conflicting operations.

Two operations conflict when:

- They belong to different transactions.
- They access the same data item.
- At least one operation is a write.

Three important conflicts are:

- Read-Write
- Write-Read
- Write-Write

The precedence graph represents transaction dependencies.

A directed edge T1 → T2 indicates that T1 must execute before T2 to preserve the ordering of conflicting operations.

A schedule is conflict-serializable if and only if its precedence graph is acyclic.

The implementations use topological sorting to identify a valid serial order.

### 2.5 Multi-Version Concurrency Control

Multi-Version Concurrency Control (MVCC) maintains multiple versions of database records.

Instead of forcing every reader to wait for a writer, MVCC allows readers to access an appropriate committed version.

A version contains:

- Data item identifier
- Stored value
- Commit timestamp
- Visibility information

For a snapshot timestamp S, the visible version is the newest committed version whose timestamp does not exceed S.

The Python, JavaScript, C++ and Java implementations provide an in-memory MVCC version lookup.

PostgreSQL provides native MVCC functionality through its transaction engine.

## 3. Implementation architecture

### Python

The Python implementation uses:

- Dataclasses for transaction operations.
- Enumerations for isolation levels.
- Dictionaries for dependency graphs.
- Sets for transaction states.
- Deques for topological sorting.
- Version lists for MVCC visibility.

The implementation is suitable for learning, schedule analysis and experimentation.

### JavaScript

The JavaScript implementation uses:

- ES6 classes.
- Maps and Sets.
- Array-based transaction histories.
- Binary search for MVCC version selection.
- Native exception handling.

It runs directly in Node.js without external packages.

### C++17

The C++ implementation uses:

- STL maps and sets.
- Vectors for transaction histories.
- Queues for topological sorting.
- Upper-bound binary search for MVCC.
- Strongly typed enumerations.
- Exception-based validation.

It uses standard C++17 facilities without third-party dependencies.

### Java 17

The Java implementation uses:

- Object-oriented transaction models.
- ArrayList and LinkedHashSet.
- HashMap for lock and version management.
- ArrayDeque for graph traversal.
- Encapsulated analyzer functionality.
- Exception-based input validation.

It uses only the Java standard library.

### PostgreSQL

The SQL implementation creates a dedicated schema named concurrency_control.

Its database objects include:

- transactions
- transaction_history
- transaction_locks
- mvcc_versions

It provides PostgreSQL functions for:

- Transaction registration.
- Operation recording.
- Lock compatibility analysis.
- 2PL validation.
- Precedence graph generation.
- Dirty-read detection.
- Non-repeatable-read detection.
- MVCC snapshot reads.
- Serializability summaries.
- Isolation-level guarantees.

The SQL implementation also demonstrates native PostgreSQL transactions and locking.

## 4. Execution instructions

### 4.1 Python

Requirements:

- Python 3.9 or later.

Save the implementation as:

    concurrency_control.py

Run:

    python concurrency_control.py

No external packages are required.

### 4.2 JavaScript

Requirements:

- Node.js 18 or later.

Save the implementation as:

    concurrency_control.js

Run:

    node concurrency_control.js

No external packages are required.

### 4.3 C++17

Requirements:

- GCC or Clang with C++17 support.

Save the implementation as:

    concurrency_control.cpp

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic concurrency_control.cpp -o concurrency_control

Run:

    ./concurrency_control

On Windows PowerShell:

    .\concurrency_control.exe

### 4.4 Java 17

Requirements:

- JDK 17.

Save the implementation as:

    ConcurrencyControlAnalyzer.java

Compile:

    javac ConcurrencyControlAnalyzer.java

Run:

    java ConcurrencyControlAnalyzer

### 4.5 PostgreSQL

Requirements:

- PostgreSQL 14 or later.
- A database user with permission to create schemas, tables and functions.

Create a database:

    createdb concurrency_db

Execute:

    psql -U postgres -d concurrency_db -f concurrency.sql

Inspect the analysis:

    SELECT * FROM concurrency_control.analyze_serializability();

    SELECT * FROM concurrency_control.serializability_summary();

    SELECT * FROM concurrency_control.detect_dirty_reads();

    SELECT * FROM concurrency_control.detect_nonrepeatable_reads();

    SELECT * FROM concurrency_control.analyze_two_phase_locking();

    SELECT * FROM concurrency_control.check_lock_compatibility();

    SELECT concurrency_control.mvcc_snapshot_read('ACCOUNT_A', 1);

## 5. Demonstration workload

The implementations use the following example schedule:

| Position | Transaction | Operation | Data item |
|---|---|---|---|
| 1 | T1 | Write | ACCOUNT_A |
| 2 | T2 | Read | ACCOUNT_A |
| 3 | T1 | Commit | - |
| 4 | T2 | Write | ACCOUNT_B |
| 5 | T2 | Commit | - |

The schedule demonstrates transaction dependencies and the importance of commit visibility.

T2 reads ACCOUNT_A before T1 commits its modification. This represents a potential dirty read.

The schedule is not a valid execution under the stated SERIALIZABLE isolation guarantee.

The analyzer identifies the dependency between T1 and T2 and reports the dirty-read condition.

## 6. Validation and security

The implementations incorporate several validation mechanisms.

### Input validation

- Transaction identifiers must be nonempty.
- Data item identifiers must be valid.
- Operation types are restricted to R, W, C and A.
- Write operations require values.
- Invalid isolation levels are rejected.
- Transactions cannot be terminated twice through the operation interface.
- MVCC timestamps must be nonnegative and strictly increasing for each item.

### Data integrity

- PostgreSQL uses primary keys and foreign keys.
- Database constraints restrict valid operation types.
- Isolation levels are checked against an allowed set.
- Database indexes improve access to transaction histories.
- MVCC version timestamps are unique per data item.

### Security considerations

A production implementation should also include:

- Parameterized SQL queries.
- Role-based database permissions.
- Authentication and authorization.
- Transaction timeouts.
- Deadlock detection and recovery.
- Resource limits.
- Audit logging.
- Input size restrictions.
- Protection against unauthorized transaction manipulation.

The demonstration analyzers are educational schedule-analysis tools, not production database lock managers.

The in-memory lock checks inspect recorded operations. They do not implement a complete concurrent lock acquisition and waiting mechanism.

The SQL analysis tables record illustrative schedules. They are separate from PostgreSQL's actual internal lock manager.

## 7. Complexity analysis

Let:

- N = Number of operations in a transaction history.
- T = Number of transactions.
- E = Number of dependency edges.
- V = Number of versions for a particular data item.

| Operation | Time complexity |
|---|---|
| Add transaction operation | O(1) amortized |
| Build precedence graph | O(N²) worst case |
| Topological sorting | O(T + E) |
| Dirty-read detection | O(N) with indexed state |
| Non-repeatable-read detection | O(N × T) worst case |
| Lock compatibility analysis | O(N × T) worst case |
| MVCC snapshot lookup | O(log V) |
| MVCC version insertion | O(1) amortized for append |

The precedence graph implementation examines earlier operations on the same data item. Its worst-case complexity is quadratic when many operations access one item.

A production analyzer can improve this using:

- Per-item reader and writer tracking.
- Indexed transaction histories.
- Incremental graph construction.
- Efficient lock tables.
- Ordered version chains.

## 8. Important technical limitations

These implementations intentionally focus on educational transaction schedule analysis.

The following distinctions are important:

**Conflict serializability versus view serializability**

Conflict serializability is checked using the precedence graph. View serializability is a broader concept and is not implemented.

**2PL versus strict 2PL**

The analyzers examine the two-phase locking pattern. A complete strict 2PL implementation must retain exclusive locks until commit or rollback.

**Isolation-level analysis**

Isolation checks describe standard guarantees. Detecting every anomaly requires a complete execution model, including transaction boundaries, predicates, database-specific behavior and actual read/write values.

**Dirty reads**

The schedule analyzer uses the most recent preceding writer to identify potential dirty reads. A complete implementation must also account for rollback, multiple writes, version visibility and transaction lifecycles.

**Non-repeatable reads**

The analyzer identifies intervening writes between reads. It does not compare actual returned values.

**Phantom reads**

Predicate-based reads and range locking are not implemented in the in-memory analyzers.

**MVCC**

The in-memory implementation models committed version visibility. It does not implement vacuuming, transaction IDs, write-write conflict resolution or garbage collection.

**PostgreSQL**

PostgreSQL uses its own MVCC implementation, transaction snapshots, heavyweight locks, tuple-level locking and Serializable Snapshot Isolation.

Its SERIALIZABLE mode can detect serialization anomalies and abort transactions that must be retried.

## 9. Practical applications

Concurrency control is essential in:

- Banking and financial transactions.
- Payment processing.
- Inventory management.
- Reservation systems.
- Distributed databases.
- Enterprise resource planning.
- Healthcare information systems.
- E-commerce applications.
- Multi-user applications.
- Cloud database platforms.
- Transaction processing systems.

For financial applications, transaction isolation, atomicity, consistency and reliable recovery are particularly important.

## 10. Further engineering improvements

Possible extensions include:

1. Implement a complete lock manager with blocking and waiting queues.
2. Add deadlock detection using a wait-for graph.
3. Implement deadlock prevention using Wait-Die and Wound-Wait.
4. Implement strict 2PL and rigorous 2PL.
5. Add timestamp-ordering concurrency control.
6. Implement optimistic concurrency control.
7. Add predicate locking and phantom detection.
8. Implement transaction rollback and recovery.
9. Add concurrent workload generation.
10. Benchmark lock-based execution against MVCC.
11. Add distributed transaction coordination.
12. Implement transaction retry handling for serialization failures.

## 11. Expected learning outcomes

After completing this project, learners should understand:

- Why concurrent database transactions require coordination.
- How shared and exclusive locks work.
- How Two-Phase Locking maintains transaction consistency.
- How isolation levels affect concurrent reads and writes.
- How precedence graphs determine conflict serializability.
- How dirty reads and non-repeatable reads occur.
- How MVCC provides snapshot-based visibility.
- How PostgreSQL manages transaction isolation.
- Why serializable transactions may require retries.
- How concurrency control affects database performance and scalability.

## 12. References

1. PostgreSQL Documentation: Transaction Isolation  
   https://www.postgresql.org/docs/current/transaction-iso.html

2. PostgreSQL Documentation: Explicit Locking  
   https://www.postgresql.org/docs/current/explicit-locking.html

3. PostgreSQL Documentation: MVCC Introduction  
   https://www.postgresql.org/docs/current/mvcc-intro.html

4. Jim Gray and Andreas Reuter, Transaction Processing: Concepts and Techniques.

5. Abraham Silberschatz, Henry F. Korth and S. Sudarshan, Database System Concepts.

6. Philip A. Bernstein, Vassos Hadzilacos and Nathan Goodman, Concurrency Control and Recovery in Database Systems.

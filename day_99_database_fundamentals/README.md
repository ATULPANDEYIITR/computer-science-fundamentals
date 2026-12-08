
# Database Fundamentals

## 1. Database Concepts

A database is an organized collection of data stored electronically. It provides a structured way to store, retrieve, update, and manage information.

A Database Management System (DBMS) is software that manages databases and provides controlled access to their contents.

A relational database management system (RDBMS) represents data using relations, commonly implemented as tables.

### Core terminology

| Term | Meaning |
|---|---|
| Data | Raw facts, values, and observations |
| Database | Organized collection of related data |
| DBMS | Software responsible for database management |
| RDBMS | DBMS based on the relational model |
| Relation | Mathematical representation of a table |
| Table | Structure containing rows and columns |
| Row | Individual record or tuple |
| Column | Attribute describing a property |
| Schema | Definition and organization of database objects |
| Instance | Actual database contents at a particular time |
| Query | Request to retrieve or manipulate data |
| Constraint | Rule restricting permissible database values |
| Transaction | Logical unit of database operations |
| Index | Data structure that accelerates selected queries |

A database schema defines the structure of database objects. A database instance represents the data currently stored within that structure.

Changing a schema is a structural operation. Inserting a record changes the database contents without necessarily changing its schema.

## 2. Database and DBMS Architecture

A database is the managed data collection. A DBMS is the software that operates on that collection.

The DBMS provides several important capabilities:

- Data definition through DDL.
- Data manipulation through DML.
- Data retrieval through queries.
- Transaction processing.
- Constraint enforcement.
- Access control.
- Concurrency management.
- Recovery and durability.
- Query optimization.
- Metadata management.

### Database architecture

The implementations represent different approaches to database management.

| Architecture | Implementation |
|---|---|
| Embedded relational database | Python with SQLite |
| Event-driven data model | JavaScript |
| In-memory relational engine | C++17 |
| Enterprise domain model | Java 17 |
| Production relational database | PostgreSQL |

SQLite is an embedded relational database. PostgreSQL is a client-server RDBMS with advanced transaction, concurrency, security, and database-management features.

The JavaScript, C++, and Java implementations are educational in-memory database models. They demonstrate relational concepts and integrity mechanisms but do not replace a production DBMS.

## 3. Relational Data Model

The relational model organizes information into relations.

A relation consists of:

- Attributes representing properties.
- Tuples representing individual records.
- A defined domain of permissible values for each attribute.
- Integrity rules governing valid data.

For example, a library database contains separate relations for authors, books, members, and loans.

### Example relational structure

Authors:

| author_id | name | email |
|---|---|---|
| 1 | Martin Fowler | martin@example.com |
| 2 | Robert Martin | robert@example.com |

Books:

| book_id | title | author_id | price |
|---|---|---|---|
| 101 | Refactoring | 1 | 800 |
| 102 | Clean Architecture | 2 | 650 |

The author identifier in the Books relation references an existing record in Authors.

This relationship avoids storing the author's complete details repeatedly in every book record.

### Relationship types

**One-to-one**

One record in a table corresponds to at most one record in another table.

Example: an employee and an employee-specific identity record.

**One-to-many**

One record in the parent table can correspond to multiple records in the child table.

Example: one author can write several books.

**Many-to-many**

Multiple records in one table can relate to multiple records in another table.

Example: students can enroll in multiple courses, and courses can contain multiple students.

A junction table implements this relationship.

Example:

- Students
- Courses
- Enrollments

The Enrollments table contains foreign keys referencing both Students and Courses.

## 4. Schemas, Tables, and Database Objects

A schema is a logical namespace for organizing database objects.

A PostgreSQL database can contain multiple schemas, and each schema can contain tables, views, functions, and other objects.

The PostgreSQL implementation creates the `database_fundamentals` schema.

### Table structure

The Books table contains:

| Column | Data type | Constraint |
|---|---|---|
| book_id | BIGINT | Primary key |
| title | VARCHAR | Not null |
| author_id | BIGINT | Foreign key |
| publication_year | INTEGER | Check constraint |
| price | NUMERIC | Not null, nonnegative |
| available | BOOLEAN | Default true |

A column's data type determines which values it can represent.

Common SQL data types include:

- INTEGER: whole numbers.
- BIGINT: larger whole numbers.
- NUMERIC: exact decimal values.
- VARCHAR: variable-length text with a maximum length.
- TEXT: variable-length text.
- BOOLEAN: true or false.
- DATE: calendar dates.
- TIMESTAMP: date and time.
- TIMESTAMPTZ: timestamp with time-zone-aware handling.

Choosing suitable data types improves correctness, storage efficiency, and query behavior.

## 5. Keys and Integrity Constraints

Keys identify records and establish relationships.

### Primary key

A primary key uniquely identifies each record.

Properties:

- Must be unique.
- Cannot be NULL.
- Each table has one primary-key constraint.
- It can contain multiple columns.

The `author_id`, `book_id`, `member_id`, and `loan_id` fields identify records in their respective tables.

### Foreign key

A foreign key references a candidate key, usually a primary key, in another table.

The Books table references Authors through `author_id`.

This prevents a book from referencing a nonexistent author.

### Unique constraint

A UNIQUE constraint prevents duplicate values in the constrained column or column combination.

The Authors and Members tables use unique email addresses.

In PostgreSQL, ordinary UNIQUE constraints permit multiple NULL values by default. The examples also use NOT NULL where an email must be present.

### NOT NULL constraint

Ensures that a required column contains a value.

### CHECK constraint

Restricts values according to a Boolean condition.

Examples:

- Book prices cannot be negative.
- Publication years must fall within the permitted range.
- A return date cannot precede the loan date.

### DEFAULT constraint

Supplies a value when an INSERT statement omits a column.

The loan date and registration date use default values.

### Referential integrity

Referential integrity ensures that relationships between tables remain valid.

The PostgreSQL implementation uses foreign keys with explicit deletion behavior.

`ON DELETE RESTRICT` prevents deleting a referenced author, book, or member while dependent records exist.

## 6. Database Normalization

Normalization organizes relational data to reduce unnecessary duplication and prevent modification anomalies.

### First Normal Form (1NF)

A relation should contain atomic attribute values and avoid repeating groups.

An example of poor design is storing multiple author names in a single author column.

A normalized design stores individual author records and references them using identifiers.

### Second Normal Form (2NF)

A relation must satisfy 1NF, and every non-key attribute must depend on the whole candidate key rather than only part of a composite candidate key.

This is particularly important in tables with composite primary keys.

### Third Normal Form (3NF)

A relation must satisfy 2NF and avoid inappropriate transitive dependencies of non-key attributes on candidate keys.

For example, author email information belongs in the Authors table rather than being repeated in every Books record.

### Normalized library structure

Authors → Books

Members → Loans

Books → Loans

The Loans relation connects members and books through foreign keys.

This design reduces duplication and provides a consistent location for maintaining author and member information.

Normalization is a design technique, not a guarantee that every query will be faster. Some analytical workloads use carefully controlled denormalization to reduce expensive joins.

## 7. SQL and Database Operations

SQL is the standard language used to define, manipulate, query, and control relational databases.

### Data Definition Language (DDL)

DDL defines database structures.

Important commands:

- CREATE
- ALTER
- DROP
- TRUNCATE

The PostgreSQL implementation creates schemas, tables, indexes, views, procedures, functions, and triggers.

### Data Manipulation Language (DML)

DML changes stored records.

Important commands:

- INSERT
- UPDATE
- DELETE

### Data Query Language

SELECT retrieves data from relations.

Common query operations include:

- WHERE for filtering.
- ORDER BY for sorting.
- DISTINCT for removing duplicate result values.
- GROUP BY for grouping records.
- HAVING for filtering groups.
- JOIN for combining related relations.

### Data Control Language (DCL)

DCL manages database privileges.

Important commands:

- GRANT
- REVOKE

Production database access should follow least privilege. Application accounts should receive only the permissions required for their responsibilities.

### Transaction Control Language (TCL)

TCL manages transaction boundaries.

Important commands:

- BEGIN
- COMMIT
- ROLLBACK
- SAVEPOINT

## 8. Relational Algebra and JOIN Operations

Relational algebra provides the theoretical foundation for relational query processing.

Important operations include:

| Operation | Purpose |
|---|---|
| Selection | Filters rows |
| Projection | Selects attributes |
| Union | Combines compatible relations |
| Difference | Finds rows present in one relation but not another |
| Cartesian product | Combines every row from two relations |
| Join | Combines related records |
| Rename | Changes relation or attribute names |

### SQL joins

**INNER JOIN**

Returns rows with matching values in both relations.

**LEFT JOIN**

Returns all rows from the left relation and matching rows from the right relation. Unmatched right-side columns contain NULL.

**RIGHT JOIN**

Returns all rows from the right relation and matching rows from the left relation.

**FULL OUTER JOIN**

Returns matched records and unmatched records from both relations.

**CROSS JOIN**

Returns the Cartesian product.

The Python, Java, C++, and PostgreSQL implementations demonstrate the relationship between Authors and Books.

## 9. Indexes and Query Performance

An index is an auxiliary data structure that allows a DBMS to locate selected records without examining every table row.

Indexes are useful for:

- Frequently filtered columns.
- Join columns.
- Unique-value enforcement.
- Sorting and range searches.
- Frequently accessed subsets of records.

PostgreSQL uses B-tree indexes by default for ordinary index creation.

The SQL implementation creates indexes for author identifiers, book titles, member references, and loan dates.

### Index trade-offs

Indexes improve selected read operations but introduce costs:

- Additional storage consumption.
- Slower INSERT operations.
- Slower UPDATE operations when indexed values change.
- Slower DELETE operations due to index maintenance.
- Additional maintenance overhead.

A partial index stores entries only for rows satisfying its predicate.

The active-loan index contains only loans that have not been returned.

The unique partial index also prevents multiple active loans for the same book.

### Query planning

PostgreSQL uses a query planner to select execution strategies.

`EXPLAIN` displays the planned execution strategy.

`EXPLAIN ANALYZE` executes the query and reports actual execution measurements.

An index existing in a database does not guarantee that the query planner will use it. The planner evaluates estimated costs and available statistics.

## 10. Views, CTEs, Functions, and Procedures

### Views

A view is a named query that presents data as a virtual table.

The PostgreSQL implementation defines:

- `book_catalog`
- `active_loans`

Views can simplify repeated queries and provide controlled access to selected columns.

An ordinary view does not automatically store a separate copy of its result.

A materialized view stores query results and requires refresh operations to reflect changes.

### Common Table Expressions

A CTE is a named temporary result defined within a SQL statement using WITH.

The author statistics query calculates book counts and average prices before joining the results with author information.

CTEs improve query organization and can also support recursive queries.

### Functions

A database function returns a value or a set of values.

The PostgreSQL function `get_author_book_count` calculates the number of books belonging to a particular author.

### Procedures

A stored procedure executes database operations through CALL.

The PostgreSQL procedures implement book issuance and return operations.

Functions and procedures have different invocation and return semantics. The appropriate choice depends on the required database operation.

## 11. Transactions and ACID Properties

A transaction is a logical unit of work that should be processed according to defined consistency requirements.

ACID describes four important transaction properties.

**Atomicity**

Either all operations in the transaction succeed or the transaction is rolled back.

**Consistency**

A transaction preserves database constraints and integrity rules.

**Isolation**

Concurrent transactions are controlled so that their operations do not produce unacceptable interference.

**Durability**

Committed transactions survive failures according to the database's durability configuration.

### Transaction example

Book issuance involves:

1. Checking that the book exists.
2. Checking that the book is available.
3. Checking that the member is active.
4. Creating a loan record.
5. Updating the book's availability.

If a required operation fails, the transaction should not leave the database in a partially updated state.

The Python implementation uses SQLite transaction contexts.

The JavaScript, C++, and Java implementations demonstrate snapshot-based rollback in educational in-memory models.

The PostgreSQL implementation uses native transaction control and database constraints.

Snapshot rollback in an in-memory model is not equivalent to a production DBMS transaction manager. Real systems must also handle concurrent transactions, isolation, locking, recovery, and durable storage.

## 12. Database Triggers

A trigger executes a database function automatically in response to specified table events.

PostgreSQL supports triggers associated with operations such as:

- INSERT
- UPDATE
- DELETE
- TRUNCATE

The library database uses triggers to:

- Validate loan eligibility.
- Maintain book availability after loan creation.
- Restore book availability after a return.

Triggers can centralize integrity logic, but excessive trigger dependencies make application behavior harder to understand and debug.

Trigger functions should have clearly defined side effects and must account for concurrent operations.

## 13. Database Metadata and Information Schema

Database metadata describes the database structure rather than its ordinary business records.

Examples include:

- Table names.
- Column names.
- Data types.
- Constraints.
- Index definitions.
- Views.
- Database objects.

PostgreSQL provides the `information_schema` views and system catalogs for metadata inspection.

The SQL implementation queries:

- `information_schema.tables`
- `information_schema.columns`
- `pg_indexes`

These facilities support schema discovery, auditing, database administration, and application introspection.

## 14. Implementation Comparison

| Feature | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Database model | SQLite | In-memory | In-memory | In-memory | Relational |
| Schema definition | SQL DDL | Column objects | Column structures | Schema records | SQL DDL |
| Primary keys | Yes | Yes | Yes | Yes | Yes |
| Foreign keys | Yes | Yes | Yes | Yes | Yes |
| Unique constraints | Yes | Yes | Yes | Yes | Yes |
| Indexes | SQLite indexes | Hash maps | Hash maps | Hash maps | Native indexes |
| Joins | SQL JOIN | Application logic | Application logic | Application logic | SQL JOIN |
| Aggregation | SQL | Application logic | STL maps | Streams | SQL aggregation |
| Transactions | SQLite | Snapshot simulation | Snapshot simulation | Snapshot simulation | Native transactions |
| Events | Not required | EventEmitter | Not required | Not required | Triggers |

### Python implementation

The Python script uses the standard-library `sqlite3` module.

It demonstrates:

- Database connection management.
- Table creation.
- Primary and foreign keys.
- Unique and check constraints.
- CRUD operations.
- Parameterized queries.
- Joins.
- CTEs.
- Aggregation.
- Transaction rollback.
- Schema inspection.

SQLite provides actual relational database functionality, including SQL execution and transaction management.

### JavaScript implementation

The JavaScript program models a relational database using Maps and objects.

It demonstrates:

- Table definitions.
- Column validation.
- Unique indexes.
- Foreign-key checks.
- Event-driven database notifications.
- Query operations.
- Transaction snapshots.
- Rollback and index reconstruction.

Its asynchronous transaction method serializes operations within the demonstration model. It is not a concurrent database transaction manager.

### C++17 implementation

The C++ program uses STL containers to implement an in-memory relational model.

It demonstrates:

- Domain-specific data structures.
- Data-type validation through variants.
- Primary-key and unique indexes.
- Foreign-key validation.
- Record retrieval.
- Relational joins.
- Aggregation.
- Snapshot-based rollback.

The implementation prioritizes explicit data representation and predictable container operations.

### Java 17 implementation

The Java program uses records, enums, immutable collection views, generics, streams, and service classes.

It demonstrates:

- Explicit schema definitions.
- Enterprise-oriented domain modeling.
- Validation rules.
- Relational integrity.
- Service-level database operations.
- Transaction snapshots.
- Grouped aggregation.
- Custom exception handling.

The model separates database structure, record storage, and business operations.

### PostgreSQL implementation

The PostgreSQL script provides a real relational database implementation.

It demonstrates:

- Schema creation.
- Relational table design.
- Data types.
- Keys and constraints.
- Indexes.
- Views.
- CTEs.
- Functions.
- Stored procedures.
- Triggers.
- Transactions.
- Query planning.
- Metadata inspection.
- Aggregation and reporting.

## 15. Complexity and Performance Considerations

The in-memory implementations use hash-based indexes.

Typical complexity characteristics:

| Operation | Typical complexity |
|---|---|
| Hash-map primary-key lookup | O(1) average |
| Hash-map unique-value lookup | O(1) average |
| Unindexed table scan | O(n) |
| Sorting n records | O(n log n) |
| Hash-based grouping | O(n) average |
| Nested-loop join | O(n × m) |
| Snapshot copying | O(n) in stored records |

These are expected or simplified model characteristics, not guaranteed execution times.

Actual database performance depends on:

- Dataset size.
- Data distribution.
- Available indexes.
- Query selectivity.
- Join strategy.
- Memory availability.
- Disk I/O.
- Transaction isolation.
- Concurrent workloads.
- Query-plan estimates.

The C++ and JavaScript demonstrations use nested-loop joins, which are suitable for small educational datasets but can become expensive for large relations.

Production RDBMS engines use query optimization and alternative join algorithms such as hash joins, merge joins, and nested-loop joins.

## 16. Security and Reliability

Database correctness includes both data integrity and access protection.

Important practices include:

- Use parameterized SQL queries.
- Never concatenate untrusted input into SQL statements.
- Apply least-privilege database accounts.
- Protect database credentials.
- Restrict network exposure.
- Validate data at appropriate application and database boundaries.
- Use database constraints to enforce essential invariants.
- Maintain tested backups.
- Monitor failed connections and queries.
- Use transactions for multi-operation changes.
- Review permissions on schemas, tables, views, and procedures.
- Avoid exposing sensitive data through application logs.

The Python implementation uses parameterized SQL statements.

The PostgreSQL implementation uses relational constraints and triggers to protect database consistency.

The educational in-memory implementations demonstrate integrity rules but do not provide authentication, authorization, encrypted storage, durable recovery, or production-grade concurrency control.

## 17. Limitations of the Implementations

The five source files provide complementary models of database fundamentals.

Their limitations are important.

| Implementation | Limitation |
|---|---|
| Python | SQLite behavior differs from PostgreSQL in SQL features and concurrency |
| JavaScript | No durable disk storage or full SQL parser |
| C++17 | Limited relational query functionality |
| Java 17 | In-memory model without native SQL execution |
| PostgreSQL | Demonstration dataset and simplified library business rules |

The JavaScript, C++, and Java programs do not implement complete DBMS engines. They model selected database concepts to make schema validation, indexing, relationships, and transactions explicit.

The PostgreSQL implementation is the authoritative relational database example among the five files.

## 18. Execution and Expected Behavior

### Python

Requires Python 3 and the standard library.

Run the file using `python database_fundamentals.py`.

The script creates an in-memory SQLite database, inserts sample records, executes SQL queries, tests integrity constraints, demonstrates rollback, and closes the connection.

### JavaScript

Requires Node.js.

Run the file using `node database_fundamentals.js`.

The program creates the in-memory database, emits table and insertion events, evaluates relationships, and demonstrates transaction rollback.

### C++17

Requires a C++17-compatible compiler.

Compile using the C++17 standard and run the resulting executable.

The program creates relational tables, inserts sample records, evaluates joins and aggregations, and tests integrity enforcement.

### Java 17

Requires JDK 17.

Compile the source file with `javac DatabaseFundamentals.java` and execute it using `java DatabaseFundamentals`.

The program demonstrates enterprise-oriented schema validation, relational operations, and transactional behavior.

### PostgreSQL

Execute the SQL script using a PostgreSQL client connected to a database where the executing role has the required schema and object privileges.

The script creates the `database_fundamentals` schema and its database objects, inserts sample records, demonstrates database operations, validates constraints, and commits the transaction.

The script drops an existing schema with the same name before recreating it. Existing objects and data in that schema are therefore destroyed.

## 19. Integrated Relational Workflow

The five implementations use the same library domain to illustrate how relational database concepts fit together.

Conceptual relationship:

Database
→ Schema
→ Tables
→ Columns and Data Types
→ Primary Keys
→ Foreign Keys
→ Constraints
→ Records
→ Queries
→ Joins
→ Aggregation
→ Indexes
→ Transactions
→ Database Reports

The central relationships are:

- Authors identify the creators of books.
- Books reference their authors.
- Members identify library users.
- Loans connect books and members.
- Foreign keys maintain referential integrity.
- Unique constraints prevent duplicate email addresses.
- Check constraints restrict invalid values.
- Indexes support selected retrieval operations.
- Transactions coordinate related changes.
- Views present frequently required query results.
- Triggers maintain selected database invariants.

These concepts establish the foundation for designing, implementing, querying, and maintaining relational database systems.

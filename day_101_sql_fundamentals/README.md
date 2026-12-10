# SQL Fundamentals

## 1. Database Concepts

SQL (Structured Query Language) is used to define, manipulate, retrieve, and manage data stored in relational database systems.

A relational database organizes information into tables. Each table contains columns representing attributes and rows representing individual records.

The implementations use a retail order-management scenario containing customers, products, orders, and order items.

### Relational data model

| Table | Purpose | Primary key |
|---|---|---|
| customers | Stores customer information | customer_id |
| products | Stores products and inventory | product_id |
| orders | Stores customer transactions | order_id |
| order_items | Stores individual products within orders | order_item_id |

### Entity relationships

- One customer can have multiple orders.
- One order belongs to one customer.
- One order can contain multiple products.
- One product can appear in multiple orders.
- The order_items table represents the many-to-many relationship between orders and products.

Relationship diagram:

    CUSTOMERS
        |
        | 1:N
        |
      ORDERS
        |
        | 1:N
        |
    ORDER_ITEMS
        |
        | N:1
        |
     PRODUCTS

The order_items table contains quantity and unit_price. This preserves the price recorded when an order was placed, even if the current product price changes.

## 2. SQL Language Categories

SQL statements are commonly classified into five categories.

| Category | Full form | Purpose | Main commands |
|---|---|---|---|
| DDL | Data Definition Language | Defines database structures | CREATE, ALTER, DROP |
| DML | Data Manipulation Language | Changes stored records | INSERT, UPDATE, DELETE |
| DQL | Data Query Language | Retrieves records | SELECT |
| DCL | Data Control Language | Manages permissions | GRANT, REVOKE |
| TCL | Transaction Control Language | Controls transactions | COMMIT, ROLLBACK, SAVEPOINT |

These categories describe different responsibilities within database management.

The PostgreSQL implementation concentrates on DDL, DML, DQL and TCL. DCL is relevant to database security and is explained separately.

## 3. DDL: Data Definition Language

DDL defines database objects, including schemas, tables, views, indexes, and constraints.

### CREATE

Creates a new database object.

The PostgreSQL implementation creates:

- The sql_fundamentals schema.
- Four relational tables.
- Primary and foreign keys.
- Unique and check constraints.
- Indexes.
- A reporting view.

### ALTER

Changes an existing database structure.

The implementation adds the country column to the customers table.

ALTER TABLE is useful when database requirements change without requiring the complete recreation of a table.

### DROP

Removes a database object.

The temporary demonstration table is created and subsequently removed using DROP TABLE.

DROP TABLE removes the table structure and its stored records. It is different from DELETE, which removes selected rows while preserving the table.

### Constraints

Constraints enforce data integrity at the database level.

| Constraint | Purpose | Example |
|---|---|---|
| PRIMARY KEY | Uniquely identifies a row | product_id |
| FOREIGN KEY | Enforces a relationship | orders.customer_id |
| UNIQUE | Prevents duplicate values | customers.email |
| NOT NULL | Requires a value | products.product_name |
| CHECK | Enforces a logical condition | price >= 0 |
| DEFAULT | Supplies a default value | status = PENDING |

Constraints protect data regardless of which application inserts or updates it.

## 4. DML: Data Manipulation Language

DML modifies records inside existing tables.

### INSERT

Adds new records.

The implementations insert customers, products, orders, and order items.

PostgreSQL supports multi-row INSERT statements, reducing the number of database operations required for bulk insertion.

The PostgreSQL script also demonstrates ON CONFLICT DO NOTHING to make sample-data insertion repeatable.

### UPDATE

Changes existing records.

The product example changes the price and available stock of a keyboard.

An UPDATE statement should normally contain a WHERE condition. Without that condition, every row in the table may be modified.

### DELETE

Removes records.

The demonstration removes a temporary product.

Foreign-key restrictions prevent deleting products referenced by existing order items. This protects historical transaction information.

DELETE differs from DROP:

- DELETE removes rows.
- DROP removes database objects.
- TRUNCATE removes all rows while retaining the table structure.

## 5. SELECT: Data Retrieval

SELECT retrieves information from one or more tables.

Its main components include:

| Component | Function |
|---|---|
| SELECT | Chooses output columns |
| FROM | Specifies the source table |
| WHERE | Filters individual records |
| GROUP BY | Groups records |
| HAVING | Filters groups |
| ORDER BY | Sorts the result |
| LIMIT | Restricts the number of returned rows |
| OFFSET | Skips a specified number of rows |

A conceptual SQL processing order is:

    FROM / JOIN
          |
        WHERE
          |
       GROUP BY
          |
        HAVING
          |
       SELECT
          |
       DISTINCT
          |
       ORDER BY
          |
       LIMIT / OFFSET

The written order of SQL clauses differs from their logical processing order.

### Column selection

SELECT * retrieves all columns.

Selecting specific columns is generally preferable in production because it reduces unnecessary data retrieval and makes application dependencies clearer.

### DISTINCT

DISTINCT eliminates duplicate rows from the result.

The customer example retrieves unique cities rather than returning the same city multiple times.

## 6. Filtering with WHERE

WHERE determines which individual records qualify for retrieval or modification.

### Comparison operators

| Operator | Meaning |
|---|---|
| = | Equal |
| <> | Not equal |
| != | Not equal |
| > | Greater than |
| < | Less than |
| >= | Greater than or equal |
| <= | Less than or equal |

### Logical operators

AND requires every connected condition to be true.

OR requires at least one condition to be true.

NOT reverses a logical condition.

Parentheses should be used when combining AND and OR to make the intended evaluation explicit.

### BETWEEN

BETWEEN checks whether a value lies within an inclusive range.

The product example uses a minimum and maximum price.

### IN

IN checks whether a value matches any member of a specified collection.

It is useful when filtering by multiple categories or identifiers.

### LIKE and ILIKE

LIKE performs pattern matching.

ILIKE is PostgreSQL's case-insensitive pattern-matching operator.

Common wildcard characters:

| Character | Meaning |
|---|---|
| % | Zero or more characters |
| _ | Exactly one character |

For example, the pattern `A%` matches strings beginning with A.

### NULL

NULL represents missing or unknown information.

It must be tested using IS NULL or IS NOT NULL.

A comparison such as `column = NULL` does not correctly test for missing values.

SQL uses three-valued logic:

- TRUE
- FALSE
- UNKNOWN

Conditions involving NULL may evaluate to UNKNOWN rather than TRUE or FALSE.

## 7. Sorting and Pagination

### ORDER BY

ORDER BY controls the presentation order of query results.

- ASC sorts in ascending order.
- DESC sorts in descending order.

Multiple sorting columns allow deterministic secondary ordering.

For example, products can be sorted by price descending and then product name ascending.

### LIMIT

LIMIT restricts the number of returned records.

It is commonly used for reports, dashboards, and top-N queries.

### OFFSET

OFFSET skips records before returning results.

LIMIT and OFFSET support basic pagination.

For large datasets, deep OFFSET pagination can become expensive because the database may still need to process skipped records. Keyset pagination is often more efficient for large ordered result sets.

## 8. Aggregate Functions

Aggregate functions calculate a result from multiple records.

| Function | Operation |
|---|---|
| COUNT | Counts records or non-NULL values |
| SUM | Calculates a total |
| AVG | Calculates an arithmetic average |
| MIN | Finds the smallest value |
| MAX | Finds the largest value |

The implementations calculate product counts, inventory totals, average prices, minimum prices, and maximum prices.

Most aggregate functions ignore NULL values. COUNT(*) counts rows, including rows containing NULL values.

SUM and AVG can return NULL when no applicable input values exist. COALESCE can provide a default result.

### COUNT variations

- COUNT(*) counts rows.
- COUNT(column) counts non-NULL values.
- COUNT(DISTINCT column) counts unique non-NULL values.

## 9. GROUP BY and HAVING

GROUP BY combines records sharing the same grouping values.

The product example groups products by category.

Each category produces:

- Product count.
- Total inventory.
- Average price.
- Minimum price.
- Maximum price.

HAVING filters the resulting groups using aggregate conditions.

The distinction is important:

| WHERE | HAVING |
|---|---|
| Filters individual rows | Filters grouped results |
| Applied before grouping | Applied after grouping |
| Usually uses row-level conditions | Commonly uses aggregate conditions |

For example, WHERE can select electronics products before aggregation, while HAVING can select categories whose average price exceeds a specified threshold.

## 10. JOIN Operations

JOIN combines related records from multiple tables.

### INNER JOIN

Returns matching records from both tables.

The customer and order example returns orders that have matching customers.

### LEFT JOIN

Returns all records from the left table and matching records from the right table.

When no matching right-side record exists, its columns contain NULL.

The customer order-count example uses LEFT JOIN to retain customers who have never placed an order.

### JOIN comparison

| Operation | Returned records |
|---|---|
| INNER JOIN | Matching records from both sides |
| LEFT JOIN | Every left-side record and matching right-side records |
| RIGHT JOIN | Every right-side record and matching left-side records |
| FULL OUTER JOIN | Matching and unmatched records from both sides |
| CROSS JOIN | Cartesian product of both tables |

### Multiple JOIN operations

The order-reporting query connects four tables:

    CUSTOMERS
        |
      ORDERS
        |
    ORDER_ITEMS
        |
     PRODUCTS

This provides customer names, order dates, product names, quantities, prices, and calculated line totals.

JOIN conditions should use appropriate keys to prevent accidental Cartesian products and duplicate results.

## 11. Subqueries and Common Table Expressions

### Subqueries

A subquery is a query nested inside another SQL statement.

The implementation retrieves products whose prices exceed the average price of all products.

Other examples use EXISTS and NOT EXISTS to identify customers with or without completed orders.

EXISTS evaluates whether a matching record exists. It is useful for relationship-based filtering.

### Common Table Expressions

A Common Table Expression, or CTE, is introduced using WITH.

It creates a named intermediate result that can be referenced by the main query.

The revenue example first calculates completed revenue by customer and then joins those results with customer information.

CTEs improve readability when a query involves several logical stages.

PostgreSQL also supports recursive CTEs for hierarchical and graph-like data processing.

## 12. CASE Expressions

CASE implements conditional logic inside SQL queries.

The inventory example assigns categories:

- OUT OF STOCK
- LOW STOCK
- NORMAL STOCK
- HIGH STOCK

CASE is useful for conditional reporting, data classification, and calculated output columns.

It does not modify the original stored values unless used inside an UPDATE statement.

## 13. Views

A view is a stored SQL query that behaves like a virtual table.

The order_details view combines customers, orders, order items, and products.

Its purpose is to simplify repeated reporting queries.

Views can provide:

- Reusable query definitions.
- Simplified reporting interfaces.
- Restricted access to selected columns.
- Consistent calculations.

A normal view does not independently store the underlying query results. PostgreSQL materialized views provide stored results that can be refreshed when necessary.

A view should not automatically be treated as a complete security boundary. Access permissions and underlying object privileges must be configured appropriately.

## 14. Functions and Procedures

PostgreSQL supports functions and procedures through different database execution mechanisms.

### Functions

The calculate_order_total function receives an order identifier and returns the total value of its order items.

Functions can return scalar values, rows, or sets of records.

The SQL function is marked STABLE because its result depends on database contents that remain unchanged within a single SQL statement.

### Procedures

The update_product_price procedure validates a new price and updates a selected product.

Procedures are invoked through CALL.

They are useful for database operations that require controlled procedural execution.

Functions and procedures are not interchangeable. Their return behavior, invocation mechanisms, and transaction-control capabilities differ.

## 15. Transactions and ACID

A transaction is a logical unit of database operations.

The PostgreSQL implementation demonstrates:

- BEGIN
- COMMIT
- ROLLBACK
- SAVEPOINT
- ROLLBACK TO SAVEPOINT

### ACID properties

| Property | Meaning |
|---|---|
| Atomicity | All transaction operations succeed or are rolled back |
| Consistency | Database constraints remain satisfied |
| Isolation | Concurrent transactions are controlled according to the isolation level |
| Durability | Committed changes survive failures according to database durability guarantees |

The stock-update example demonstrates why related operations should be performed transactionally.

A failed operation must not leave inventory in an inconsistent state.

### Savepoints

SAVEPOINT creates an intermediate recovery point inside a transaction.

ROLLBACK TO SAVEPOINT reverses operations performed after that point while preserving earlier transaction work.

PostgreSQL also provides exception blocks in PL/pgSQL for handling certain statement failures.

## 16. Constraints and Triggers

### Referential integrity

Foreign keys ensure that related records refer to existing parent records.

The order_items table cannot reference an unavailable product or order.

ON DELETE CASCADE removes dependent order items when their parent order is deleted.

ON DELETE RESTRICT prevents deletion of a product referenced by an order item.

### Triggers

A trigger automatically executes a database function when a specified event occurs.

The price-audit trigger records:

- Product identifier.
- Previous price.
- New price.
- Change timestamp.

It runs after a product price update.

Triggers are useful for audit requirements and database-level automation. Excessive trigger use can make data modifications harder to understand and debug.

## 17. Indexes and Query Performance

Indexes improve data retrieval by providing additional data structures for locating records.

The PostgreSQL implementation creates indexes for:

- Customer city.
- Product category and price.
- Customer order history.
- Order status.
- Product references in order items.

### Composite indexes

A composite index contains multiple columns.

The product category-price index supports queries that filter by category and retrieve products ordered by price.

Column order matters. A composite index should reflect the filtering and ordering patterns of actual queries.

### Index trade-offs

Indexes improve certain SELECT operations but require:

- Additional disk space.
- Maintenance during INSERT operations.
- Maintenance during UPDATE operations.
- Maintenance during DELETE operations.

Creating an index for every column is not an effective optimization strategy.

### EXPLAIN

EXPLAIN displays the execution plan selected by the PostgreSQL query planner.

It can reveal:

- Sequential scans.
- Index scans.
- Join algorithms.
- Estimated row counts.
- Sorting operations.
- Aggregate operations.

EXPLAIN ANALYZE executes the query and reports actual execution statistics. It should be used carefully with statements that modify data.

## 18. Security and Data Integrity

The implementations demonstrate several database security and integrity principles.

### Input validation

The Python implementation uses parameterized SQL queries rather than concatenating user-controlled values into SQL strings.

This reduces SQL injection risk.

The JavaScript and Java implementations validate records before inserting them into their relational models.

### Database constraints

Validation should not exist exclusively in application code.

PostgreSQL constraints provide an independent integrity layer.

### Access control

PostgreSQL supports GRANT and REVOKE for managing database privileges.

Production database access should follow least privilege.

Applications should not use database superuser accounts for normal operations.

### Additional security considerations

- Store credentials outside source code.
- Use encrypted database connections.
- Restrict access to sensitive columns.
- Audit privileged operations.
- Validate untrusted inputs.
- Use parameterized queries.
- Apply appropriate transaction isolation.
- Protect backups and database exports.

## 19. Implementation Comparison

The five source files demonstrate different approaches to relational data management.

| Implementation | Main approach | Important capabilities |
|---|---|---|
| Python | SQLite-backed relational database | Actual SQL execution, constraints, transactions, parameterized queries |
| JavaScript | In-memory relational engine | Maps, Sets, Promises, validation and event-driven execution |
| C++17 | STL-based repository engine | Structs, vectors, maps, algorithms and explicit rollback |
| Java 17 | Enterprise domain model | Records, interfaces, immutable collections, streams and services |
| PostgreSQL | Relational database implementation | DDL, DML, constraints, joins, views, indexes, functions, procedures and triggers |

### Python implementation

Python uses the standard-library sqlite3 module to execute real SQL statements.

It demonstrates schema creation, parameterized data operations, filtering, joins, aggregation, constraints, and transaction rollback.

SQLite provides a lightweight relational database for local execution.

The SQL script uses PostgreSQL-specific features and should not be assumed to be directly interchangeable with SQLite SQL.

### JavaScript implementation

JavaScript models relational tables using classes, Maps, Sets, and arrays.

The query engine implements filtering, ordering, joining, grouping, and aggregation.

Its transaction mechanism uses snapshots to restore state after failures.

This is an educational in-memory model rather than a complete SQL database engine. It does not implement SQL parsing, disk persistence, full relational constraints, or concurrent transaction isolation.

### C++17 implementation

C++ models records with structures and stores them using STL containers.

Unordered maps provide efficient identifier lookups, while sorting and aggregation use standard algorithms.

The transaction demonstration restores previous product state after a simulated failure.

The implementation focuses on explicit domain modeling and predictable data processing.

### Java 17 implementation

Java uses records for immutable domain entities and interfaces for repository abstraction.

Streams implement filtering, aggregation, grouping, and reporting.

The repository service separates data operations from business validation.

Transaction rollback is demonstrated through state snapshots. It does not provide database-level concurrency control or durable persistence.

### PostgreSQL implementation

PostgreSQL provides the actual relational database environment.

It implements the complete relational schema, database constraints, sample data, retrieval operations, aggregation, joins, reporting, transactions, and database automation.

Its functions, procedures, views, and triggers demonstrate database-native behavior that the in-memory implementations do not reproduce completely.

## 20. Important Technical Distinctions

| Concept | What it controls | What it does not control |
|---|---|---|
| DDL | Database structure | Individual business decisions |
| DML | Stored records | Database user permissions |
| SELECT | Data retrieval | Permanent data modification |
| WHERE | Individual record filtering | Group-level filtering |
| GROUP BY | Record grouping | Record sorting |
| HAVING | Group filtering | Initial row filtering |
| JOIN | Combining related records | Creating permanent relationships |
| INDEX | Retrieval performance | Data integrity by itself |
| CONSTRAINT | Data validity | Application authorization |
| TRANSACTION | Atomic execution | Automatic business-rule correctness |
| VIEW | Reusable query interface | Independent data storage in a normal view |
| TRIGGER | Automatic database event processing | Complete application workflow management |

## 21. Limitations of the Demonstrations

The five implementations are designed to demonstrate related SQL concepts, not to provide equivalent database products.

Important differences include:

- Python uses SQLite, while the SQL implementation uses PostgreSQL.
- JavaScript, C++, and Java use in-memory structures rather than persistent database engines.
- Application-level transaction snapshots are not equivalent to PostgreSQL transaction isolation.
- The in-memory implementations do not reproduce all SQL NULL semantics.
- SQL execution plans and physical indexes are demonstrated only in PostgreSQL.
- PostgreSQL supports concurrent transactions and database-level locking beyond the scope of the application simulations.
- Production monetary calculations should use decimal-safe representations rather than binary floating-point arithmetic.
- Real database applications require connection management, authorization, monitoring, backup policies, and operational recovery procedures.

The implementations should therefore be evaluated according to their respective technical responsibilities rather than assuming that every language file provides the complete capabilities of PostgreSQL.

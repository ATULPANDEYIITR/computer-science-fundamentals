# Advanced SQL: Joins, Subqueries, CTEs and Window Functions

## 1. Technical Scope

This project implements advanced relational data processing through five independent language-specific implementations.

The central database domain is enterprise sales analytics. Customers place orders, orders contain products, and analytical queries calculate revenue, customer activity, product performance, and monthly trends.

The main SQL concepts are:

| Concept | Primary purpose |
|---|---|
| Joins | Combine related records across tables |
| Subqueries | Use query results inside other queries |
| CTEs | Divide complex queries into named processing stages |
| Recursive CTEs | Traverse hierarchical relationships |
| Window functions | Calculate analytical values across related rows |
| Aggregation | Calculate grouped measures |
| HAVING | Filter aggregated groups |
| Indexes | Improve access to frequently queried data |

## 2. Relational Data Model

The implementation uses five main entities.

### Customers

Stores customer identity and business classification.

Important attributes:
- Customer ID
- Customer name
- City
- Customer segment
- Region

### Products

Stores product information.

Important attributes:
- Product ID
- Product name
- Category
- Unit price
- Active status

### Orders

Stores individual customer transactions.

Important attributes:
- Order ID
- Customer ID
- Order date
- Order status
- Sales channel

### Order Items

Connects orders with products.

Important attributes:
- Order item ID
- Order ID
- Product ID
- Quantity
- Transaction unit price

The transaction unit price is stored separately from the current product price. This preserves historical sales values when product prices change.

### Sales Regions

Represents a hierarchical geographical structure. Each region may have a parent region.

## 3. Joins

A join combines records using a relationship between tables.

The implementations distinguish between the following operations.

| Join | Result |
|---|---|
| INNER JOIN | Only matching records |
| LEFT JOIN | All left-side records and matching right-side records |
| RIGHT JOIN | All right-side records and matching left-side records |
| FULL OUTER JOIN | Matching and nonmatching records from both sides |
| CROSS JOIN | Cartesian product |
| SELF JOIN | A table joined with itself |

### INNER JOIN

The completed-order analysis joins customers with orders.

Only customers with matching completed orders appear.

### LEFT JOIN

The customer activity report retains customers without orders.

`COUNT(o.order_id)` is used instead of `COUNT(*)` because an unmatched customer still produces one joined row containing NULL order attributes.

### Multi-table JOIN

The revenue calculation joins four tables:

Customers → Orders → Order Items → Products.

Revenue is calculated using:

`quantity * unit_price`

This prevents the incorrect assumption that every order has only one product.

### SELF JOIN

The regional hierarchy uses a self-referencing foreign key.

A region is joined to its parent region to retrieve hierarchical relationships.

### Join cardinality

A one-to-many relationship can multiply rows.

For example, one customer with three orders and two items per order can produce six rows in a multi-table join.

Aggregations must account for this multiplication. Counting order rows after joining order items requires `COUNT(DISTINCT order_id)` when the intended metric is the number of orders.

## 4. Subqueries

A subquery is a query nested inside another SQL statement.

### Scalar subquery

Returns a single value.

Example application: finding products priced above the average product price.

The inner query calculates `AVG(unit_price)`. The outer query compares every product against that result.

### Multi-row subquery

Returns multiple values.

The `IN` operator checks whether a customer ID belongs to the set of customers with completed orders.

### Correlated subquery

References a column from the outer query.

Example:

- Select a customer.
- Count that customer's completed orders.
- Return the customer only when the count exceeds a specified threshold.

A correlated subquery is logically evaluated in relation to each outer row. PostgreSQL may transform or optimize it rather than physically executing it independently for every row.

### EXISTS

Checks whether at least one matching record exists.

`EXISTS` is useful when the requirement concerns the presence of related records rather than their complete contents.

### NOT EXISTS

Finds records without matching related records.

Applications include:
- Customers without orders.
- Products without completed sales.
- Orders without line items.

### ANY and ALL

`ANY` evaluates whether a comparison is true for at least one value in a subquery.

`ALL` requires the comparison to be true for every returned value.

NULL handling and empty-subquery behavior must be considered when using these operators.

## 5. Common Table Expressions

A Common Table Expression is a named query result introduced through `WITH`.

It separates a complex query into readable processing stages.

The customer revenue implementation uses two stages:

1. `completed_orders` selects eligible transactions.
2. `order_revenue` calculates customer-level revenue.

The final query joins the calculated revenue with customers.

### Why use CTEs?

- Separate complex calculations into logical stages.
- Reduce repeated expressions.
- Improve query readability.
- Support recursive processing.
- Make intermediate datasets easier to inspect.

A CTE is not automatically a performance optimization. PostgreSQL may inline or materialize CTEs depending on query structure, version, and explicit materialization instructions.

### Recursive CTEs

Recursive CTEs contain an initial query and a recursive query connected using `UNION ALL`.

The regional hierarchy follows this structure:

`Root Region → Child Region → Descendant Region`

The implementation carries a path array to prevent repeated traversal through a cyclic hierarchy.

A second recursive CTE generates monthly reporting periods.

## 6. Window Functions

Window functions calculate values across a related group of rows without collapsing those rows into a single aggregate result.

A typical structure is:

`FUNCTION() OVER (PARTITION BY ... ORDER BY ...)`

### PARTITION BY

Defines independent analytical groups.

For example, partitioning by customer calculates rankings separately for each customer.

### ORDER BY

Defines the order in which window calculations operate.

The ordering must be explicit when the calculation depends on sequence.

### ROW_NUMBER

Assigns a unique sequential number to every row in a partition.

Tied values receive different row numbers.

### RANK

Assigns equal ranks to tied values and leaves gaps after ties.

For example:

`1, 1, 3`

### DENSE_RANK

Assigns equal ranks to tied values without leaving gaps.

For example:

`1, 1, 2`

### NTILE

Divides an ordered dataset into approximately equal-sized groups.

The SQL implementation uses four groups for customer revenue segmentation.

### Running totals

`SUM(revenue) OVER (...)` calculates cumulative revenue.

The frame:

`ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`

includes all preceding rows and the current row.

### Moving averages

The three-period moving average uses:

`ROWS BETWEEN 2 PRECEDING AND CURRENT ROW`

This calculates an average across the current period and two preceding rows.

The first two results use smaller frames because insufficient preceding rows exist.

### LAG and LEAD

`LAG` retrieves a preceding row's value.

`LEAD` retrieves a following row's value.

Applications include:
- Month-over-month comparisons.
- Revenue changes.
- Previous transaction comparisons.
- Sequential activity analysis.

The first `LAG` result and final `LEAD` result are NULL when no corresponding row exists.

### FIRST_VALUE and LAST_VALUE

These functions retrieve values from the beginning and end of a window.

The `LAST_VALUE` example explicitly specifies:

`ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING`

Without an appropriate frame, `LAST_VALUE` can return the last value in the current frame rather than the final value in the entire partition.

## 7. SQL Processing and Query Design

A useful conceptual order of SQL processing is:

1. FROM and JOIN
2. WHERE
3. GROUP BY
4. HAVING
5. Window calculations
6. SELECT
7. DISTINCT
8. ORDER BY
9. LIMIT and OFFSET

This is a logical explanation, not a guarantee of physical execution order.

The database optimizer determines an execution plan based on statistics, indexes, cardinality estimates, and available operations.

### WHERE versus HAVING

| WHERE | HAVING |
|---|---|
| Filters individual rows | Filters grouped results |
| Applied before grouping | Applied after grouping |
| Can reduce input rows | Evaluates aggregate conditions |

## 8. PostgreSQL Implementation

The PostgreSQL script creates the `advanced_sql` schema and its relational tables.

It includes:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- Identity columns.
- Referential integrity.
- Performance indexes.
- Views.
- SQL functions.
- Stored procedures.
- Triggers.
- Recursive CTEs.
- Window functions.
- Transactions.

### Integrity controls

The database prevents invalid customer references, invalid product references, negative prices, nonpositive quantities, and duplicate order-product combinations.

The order-item trigger permits item insertion only while an order is pending.

The order-completion procedure uses row locking to protect the state transition against concurrent modifications.

### Transaction handling

The example demonstrates:

- Explicit transactions.
- Savepoints.
- Procedure execution.
- Transaction completion.

PostgreSQL constraints and transactions provide stronger integrity guarantees than application-only validation.

## 9. Python Implementation

File: `advanced_sql.py`

The Python implementation uses the standard-library `sqlite3` module.

It provides:

- A database management class.
- Dataclasses for domain records.
- Relational schema creation.
- Parameterized queries.
- Multiple join types.
- Correlated and scalar subqueries.
- Ordinary and recursive CTEs.
- Window functions.
- Transactions.
- Integrity assertions.
- Logging and exception handling.

### Engineering decisions

Parameterized SQL is used for values supplied to queries. This reduces SQL injection risk.

SQLite foreign-key enforcement is explicitly enabled because it is not enabled automatically in every SQLite configuration.

The connection uses transaction context managers to commit successful operations and roll back failed transactions.

The implementation uses an in-memory database by default, so it can execute without database installation or configuration.

## 10. JavaScript Implementation

File: `advanced_sql.js`

The JavaScript implementation uses Node.js standard-library functionality.

It demonstrates:

- Objects and classes.
- Maps and Sets.
- EventEmitter.
- Indexed relational lookups.
- Promise-based file operations.
- Asynchronous report persistence.
- Data validation.
- Window-style calculations.

The relational indexes use Maps to avoid repeatedly scanning entire collections when locating records by foreign key.

The report is persisted through a temporary file followed by a rename operation.

The implementation uses structured JSON for report output.

## 11. C++17 Implementation

File: `advanced_sql.cpp`

The C++ implementation emphasizes efficient relational processing through STL containers.

It uses:

- Structures for domain records.
- Enumerations for order states.
- Vectors for collections.
- Unordered maps for indexing.
- Sets for uniqueness validation.
- Algorithms for filtering and sorting.
- Exceptions for failure handling.

The implementation constructs indexes once and reuses them for multiple analytical operations.

This avoids repeated full scans for common relationship lookups.

## 12. Java 17 Implementation

File: `AdvancedSQL.java`

The Java implementation uses an enterprise-oriented domain model.

It includes:

- Records for immutable entities.
- Enums for order states.
- Repository and analytics service classes.
- Maps for foreign-key indexing.
- Streams for filtering and aggregation.
- Custom exceptions.
- Immutable collection results.

The repository is responsible for data integrity and record retrieval.

The analytics service performs business calculations independently of the repository's storage representation.

This separation improves maintainability and testing.

## 13. Performance Considerations

### Join performance

Indexes on foreign keys can reduce the cost of locating related records.

The PostgreSQL script indexes frequently used customer, order, and product relationships.

Indexes increase storage requirements and write overhead, so they should be justified by query patterns.

### Subquery performance

`EXISTS` is often suitable when only the existence of a related record matters.

A join may be preferable when the related columns are also required.

The optimizer's execution plan should determine the final choice.

### CTE performance

CTEs improve readability but do not guarantee faster execution.

Materialization can reduce repeated calculations in some workloads and increase temporary storage in others.

### Window performance

Window operations may require sorting and partitioning.

Large datasets can increase memory usage and cause temporary disk activity.

Filtering unnecessary rows before window calculations can reduce processing costs.

### Application indexing

The JavaScript and C++ implementations use hash-based indexes.

Expected lookup complexity is approximately O(1), although hash-table operations can degrade under unfavorable conditions.

Sorting analytical results generally costs O(n log n).

## 14. Security and Data Integrity

Important controls include:

- Parameterized database queries.
- Foreign-key enforcement.
- Unique constraints.
- Check constraints.
- Input validation.
- Transaction boundaries.
- Controlled file permissions.
- Explicit exception handling.

Database credentials should not be embedded in application source files.

Production database access should use restricted roles and least-privilege permissions.

Analytical reporting users should receive read-only access when they do not need to modify operational records.

## 15. Limitations

The implementations use different storage approaches.

| Implementation | Storage model |
|---|---|
| Python | SQLite |
| JavaScript | In-memory collections and JSON files |
| C++17 | In-memory STL containers |
| Java 17 | In-memory repository |
| PostgreSQL | Relational database |

The application-language examples reproduce analytical behavior. They are not database query engines and do not implement SQL parsing, query planning, locking, or transaction isolation.

The PostgreSQL script is the principal implementation for database-level execution and optimization.

The SQLite implementation uses SQLite-compatible SQL syntax. It is not intended to demonstrate every PostgreSQL-specific feature.

## 16. Execution

| File | Execution |
|---|---|
| Python | `python advanced_sql.py` |
| JavaScript | `node advanced_sql.js` |
| C++17 | `g++ -std=c++17 -O2 advanced_sql.cpp -o advanced_sql` followed by `./advanced_sql` |
| Java 17 | `javac AdvancedSQL.java` followed by `java AdvancedSQL` |
| PostgreSQL | `psql -v ON_ERROR_STOP=1 -f advanced_sql.sql` |

Python, JavaScript, C++17, and Java 17 implementations use their respective standard libraries without third-party dependencies.

The PostgreSQL implementation requires a PostgreSQL database and sufficient privileges to create a schema, tables, functions, procedures, indexes, and triggers.

## 17. Expected Analytical Outcomes

The sample dataset supports the following analyses:

- Customer revenue rankings.
- Completed, pending, and cancelled order counts.
- Customers without completed orders.
- Products without completed sales.
- Average product prices.
- Revenue by product category.
- Revenue by month.
- Cumulative revenue.
- Previous-period and next-period revenue.
- Customer-level order rankings.
- Revenue classification.
- Hierarchical regional reporting.

These analyses demonstrate how joins, subqueries, CTEs, and window functions solve different parts of the same relational analytics problem. 

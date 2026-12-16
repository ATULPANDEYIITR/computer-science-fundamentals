# Database Indexing: B-Trees, Hash Indexes, Clustered Indexes and Query Optimization

## 1. Project Overview

This project demonstrates database indexing techniques and their impact on data retrieval performance.

It implements four important database concepts:

1. B-Tree indexing
2. Hash indexing
3. Clustered indexing
4. Query optimization

The project provides independent implementations in Python, JavaScript, C++17, Java 17 and PostgreSQL.

Each implementation uses a demonstration dataset containing 10,000 product records.

Each record contains:

- ID: Unique primary key.
- Category: Product category.
- Price: Product price.

The objective is to understand how indexes reduce search costs and how database engines select appropriate execution strategies.

## 2. Problem Statement

Searching large datasets without indexes can require examining every record.

For a dataset containing N records, a conventional linear search has O(N) time complexity.

Database indexes introduce additional data structures that allow records to be located more efficiently.

Different indexes support different query patterns.

The project demonstrates how to select an appropriate indexing technique based on the query operation.

## 3. Database Indexing Concepts

### 3.1 B-Tree Indexing

A B-Tree is a balanced search tree used by relational database systems.

Its structure maintains keys in sorted order.

It supports:

- Equality searches.
- Range searches.
- Ordered traversal.
- Minimum and maximum queries.
- Sorting operations.

Typical search complexity is O(log N).

PostgreSQL uses B-Tree indexes by default when an index is created without specifying another access method.

Example:

    CREATE INDEX idx_products_price
    ON products USING BTREE (price);

A price-range query can use this index to locate matching records without examining every row.

### 3.2 Hash Indexing

Hash indexing uses a hash function to map a key to an indexed location.

It is primarily designed for equality comparisons.

Example:

    CREATE INDEX idx_products_category
    ON products USING HASH (category);

A query such as:

    SELECT *
    FROM products
    WHERE category = 'Books';

can potentially use a hash index.

Hash indexes do not provide sorted ordering and are not suitable for ordinary range queries.

Average hash lookup complexity is O(1), although collisions and implementation details affect actual performance.

### 3.3 Clustered Indexing

A clustered index determines the physical organization of table records according to an indexed key.

Records with nearby indexed values are stored near each other on disk.

This can improve range retrieval and reduce unnecessary page reads.

PostgreSQL supports physical table reorganization through CLUSTER.

Example:

    CLUSTER products USING products_pk;

Important PostgreSQL consideration:

CLUSTER is not continuously maintained.

New inserts and updates can change the physical ordering. Another CLUSTER operation may be needed to reorganize the table.

PostgreSQL also supports index-organized access patterns differently from systems such as SQL Server.

The C++, Java, JavaScript and Python implementations simulate clustered storage using records sorted by primary key.

They do not reproduce actual disk-page organization.

### 3.4 Query Optimization

Query optimization selects an execution strategy based on estimated costs.

Important considerations include:

- Table cardinality.
- Index selectivity.
- Data distribution.
- Available indexes.
- Estimated number of matching records.
- Table and index statistics.
- Disk I/O.
- Memory availability.
- Sorting requirements.
- Join operations.

PostgreSQL uses a cost-based query optimizer.

It evaluates possible execution plans and selects a plan estimated to be efficient.

Example:

    EXPLAIN ANALYZE
    SELECT *
    FROM products
    WHERE price BETWEEN 100 AND 500;

Possible execution strategies include:

- Sequential Scan.
- Index Scan.
- Index Only Scan.
- Bitmap Index Scan.
- Bitmap Heap Scan.

An index does not guarantee that the optimizer will use it.

For small tables or queries returning a large percentage of rows, a sequential scan may be more efficient.

## 4. System Architecture

The implementations use the following logical architecture:

    Input Records
          |
          v
    Data Validation
          |
          v
    Record Storage
          |
          +--------------------+
          |                    |
          v                    v
      B-Tree Index         Hash Index
          |                    |
          v                    v
      Range Search         Equality Search
          |                    |
          +---------+----------+
                    |
                    v
             Query Optimizer
                    |
                    v
             Query Execution
                    |
                    v
               Results

A separate clustered representation stores records in primary-key order.

## 5. Implementation Details

### Python

Technologies:

- Python 3.
- bisect.
- Dictionary.
- defaultdict.
- Dataclasses.
- perf_counter.

Data structures:

- Sorted list for B-Tree-style indexing.
- Dictionary-based hash indexing.
- Sorted price index.
- Clustered record list.

Run:

    python database_index.py

### JavaScript

Technologies:

- Node.js.
- Map.
- Array.
- Sorting.
- process.hrtime.bigint().

Data structures:

- Sorted array for B-Tree-style indexing.
- Map for hash indexing.
- Sorted secondary price index.
- Clustered record array.

Run:

    node database_index.js

### C++17

Technologies:

- STL map.
- unordered_map.
- vector.
- lower_bound.
- upper_bound.
- chrono.
- random.

Data structures:

- std::map for ordered indexing.
- std::unordered_map for hash indexing.
- Sorted vector for price-range searches.
- Sorted vector for clustered records.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra database_index.cpp -o database_index

Run:

    ./database_index

Windows:

    database_index.exe

### Java 17

Technologies:

- Java 17.
- TreeMap.
- HashMap.
- ArrayList.
- NavigableMap.
- Optional.
- System.nanoTime().

Data structures:

- TreeMap for ordered indexing.
- HashMap for equality indexing.
- NavigableMap for price-range retrieval.
- ArrayList for clustered records.

Compile:

    javac DatabaseIndex.java

Run:

    java DatabaseIndex

### PostgreSQL

Technologies:

- PostgreSQL.
- B-Tree indexes.
- Hash indexes.
- Composite indexes.
- CLUSTER.
- ANALYZE.
- EXPLAIN ANALYZE.
- REINDEX.

The SQL implementation creates a dedicated schema named indexing_demo.

It creates a products table and populates it with 10,000 records.

Run:

    psql -U postgres -d your_database -f database_index.sql

Replace your_database with an existing PostgreSQL database name.

The SQL script uses a transaction to group its schema and data changes.

## 6. Query Operations

The implementations demonstrate four main query operations.

| Operation | Index | Purpose |
|---|---|---|
| Primary-key lookup | B-Tree | Find a specific record |
| Category lookup | Hash | Find matching categories |
| Price range | B-Tree | Find records within a range |
| Clustered range scan | Clustered storage | Retrieve adjacent primary-key records |

### Primary-Key Search

Example:

    SELECT *
    FROM products
    WHERE id = 500;

Expected indexing strategy:

B-Tree Index Scan.

### Hash Search

Example:

    SELECT *
    FROM products
    WHERE category = 'Books';

Expected indexing strategy:

Hash Index Scan when the optimizer selects the hash index.

### Range Search

Example:

    SELECT *
    FROM products
    WHERE price BETWEEN 100 AND 500;

Expected indexing strategy:

B-Tree Range Index Scan or another suitable execution plan.

### Clustered Search

Example:

    SELECT *
    FROM products
    WHERE id BETWEEN 100 AND 200
    ORDER BY id;

Expected benefit:

Improved physical locality when the table has been clustered on the primary-key index.

## 7. Complexity Analysis

Let N represent the number of records and K represent the number of returned records.

| Operation | Typical complexity |
|---|---|
| B-Tree search | O(log N) |
| Hash lookup | O(1) average |
| B-Tree range search | O(log N + K) |
| Clustered range retrieval | O(log N + K) |
| B-Tree index construction | O(N log N) |
| Hash index construction | O(N) average |
| Clustered sorting | O(N log N) |

These are logical data-structure complexities.

Actual database performance also depends on disk I/O, memory, cache behavior, index height, page size, data distribution and query execution costs.

The four in-memory implementations use standard-library ordered maps, hash maps and sorted arrays to demonstrate index behavior.

They are not full B-Tree storage-engine implementations.

## 8. Performance Benchmarking

Each program executes four benchmark operations:

1. B-Tree equality lookup.
2. Hash equality lookup.
3. B-Tree range retrieval.
4. Clustered range retrieval.

The benchmark records execution time and the number of returned records.

To conduct meaningful comparisons:

- Use the same dataset size.
- Use identical query conditions.
- Repeat each benchmark.
- Exclude index construction time from query execution time.
- Consider warm-up effects.
- Compare median execution times.
- Run tests under similar system conditions.

The benchmark outputs should not be treated as universal performance rankings.

Different programming languages and data structures have different memory allocation and runtime characteristics.

## 9. Validation and Error Handling

The implementations validate:

- Positive record IDs.
- Unique primary keys.
- Valid categories.
- Non-negative prices.
- Finite numeric values.
- Valid range boundaries.
- Supported query types.
- Index availability before querying.

The SQL implementation also uses:

- NOT NULL constraints.
- PRIMARY KEY constraints.
- CHECK constraints.
- Appropriate numeric types.

These checks prevent invalid records from entering the demonstration database.

## 10. Security Considerations

Important production database security practices include:

1. Use parameterized SQL queries.
2. Apply least-privilege database permissions.
3. Validate external input.
4. Avoid dynamically constructing SQL from untrusted input.
5. Restrict access to sensitive tables.
6. Monitor expensive queries.
7. Apply database connection limits.
8. Maintain regular backups.
9. Protect database credentials.
10. Monitor index growth and storage consumption.

Indexes can also reveal information about data distribution through database metadata and statistics.

Access to database administration functions should therefore be restricted.

## 11. Index Selection Guidelines

| Query requirement | Recommended index |
|---|---|
| Primary-key lookup | B-Tree |
| Equality comparison | B-Tree or Hash |
| Range comparison | B-Tree |
| Ordered retrieval | B-Tree |
| Composite filtering | Composite B-Tree |
| Physical locality | Clustered organization |
| Full-text searching | Specialized text-search index |
| Geospatial queries | GiST or SP-GiST |

Index selection should be based on actual workload characteristics.

Creating too many indexes increases storage requirements and can slow down INSERT, UPDATE and DELETE operations.

## 12. PostgreSQL Technical Considerations

PostgreSQL provides multiple index access methods:

- B-Tree.
- Hash.
- GiST.
- SP-GiST.
- GIN.
- BRIN.

Important operational commands:

Inspect indexes:

    SELECT *
    FROM pg_indexes
    WHERE schemaname = 'indexing_demo';

Inspect query execution:

    EXPLAIN (ANALYZE, BUFFERS)
    SELECT *
    FROM indexing_demo.products
    WHERE price BETWEEN 100 AND 500;

Update statistics:

    ANALYZE indexing_demo.products;

Rebuild an index:

    REINDEX INDEX indexing_demo.idx_products_category_hash;

Inspect index usage statistics:

    SELECT *
    FROM pg_stat_user_indexes
    WHERE schemaname = 'indexing_demo';

EXPLAIN ANALYZE executes the query and reports actual execution information.

It should be used carefully with queries that modify data.

## 13. Testing Strategy

Recommended test cases:

| Test | Expected behavior |
|---|---|
| Search existing ID | Return one record |
| Search missing ID | Return no record |
| Search existing category | Return matching records |
| Search missing category | Return empty result |
| Search valid price range | Return matching records |
| Minimum greater than maximum | Reject input |
| Insert duplicate ID | Reject insertion |
| Insert negative price | Reject insertion |
| Insert invalid category | Reject insertion |
| Query before index construction | Reject operation |

Additional production-level testing should include concurrent transactions, large datasets, index fragmentation, query-plan stability and write-heavy workloads.

## 14. Learning Outcomes

After completing this project, the learner should understand:

- Why database indexes are necessary.
- How B-Tree indexes support efficient searching.
- How hash indexes support equality operations.
- How clustered storage improves physical data locality.
- How secondary indexes work.
- How composite indexes support multiple filtering conditions.
- How database optimizers select execution plans.
- How to inspect PostgreSQL execution plans.
- How indexing affects read and write performance.
- How to evaluate indexing strategies through benchmarks.

## 15. Conclusion

Database indexing is a fundamental technique for improving data retrieval efficiency.

B-Trees provide flexible support for equality, ordering and range queries. Hash indexes specialize in equality lookups. Clustered organization improves physical locality, while query optimizers evaluate available execution strategies to minimize estimated execution costs.

The five independent implementations provide a practical foundation for understanding these techniques across programming languages and a production-oriented relational database system.

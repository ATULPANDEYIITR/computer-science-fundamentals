# Database Internals: Storage Engines, Query Execution, Buffers and WAL

## 1. Learning objectives
This lab explains what happens after a database receives a query: SQL is parsed and planned, operators request rows, the storage layer locates pages, the buffer pool caches pages, and the write-ahead log protects committed changes. You will connect SQL-level behavior to storage-engine responsibilities.

## 2. Storage-engine concepts
A storage engine manages how records are represented on durable storage and retrieved or changed. Relational engines commonly group rows into pages, which are units transferred between storage and memory. Important concepts:
- Heap/table storage holds tuples in pages; a row identifier locates a tuple.
- An index maps search keys to row locations and can avoid scanning every page.
- A page header stores metadata; a slot directory helps locate tuples.
- A buffer pool caches frequently used pages in memory.
- A dirty page has changed in memory but has not yet been written to durable storage.
- A replacement policy selects a cached page to evict when the pool is full.
- A write-ahead log (WAL) records changes before changed data pages are allowed to reach durable storage.
- A checkpoint records a recovery point and can reduce the amount of log examined after a crash.

This repository implementation is an educational simulation. Its maps and lists stand in for pages and buffers. It does not implement PostgreSQL's on-disk page format, MVCC, concurrent buffer pins, checksums, or production WAL.

## 3. Query execution path
A simplified query pipeline is: parse SQL into a syntax tree; resolve table and column names and check permissions; rewrite the query; estimate possible plans; select operators such as sequential scan, index scan, join, sort, or aggregate; execute operators and request pages from the buffer manager; return rows. The optimizer estimates costs from statistics, row counts, selectivity, I/O, CPU, memory and sorting needs. A sequential scan can be better than an index scan when a query returns much of a table.

## 4. Buffer pool and LRU replacement
This lab uses Least Recently Used (LRU) replacement. A page hit moves the page to the most-recently-used position. A miss loads it from simulated durable storage. When capacity is reached, the oldest frame is evicted. A dirty page must be written safely before eviction. LRU is a teaching policy; production engines use more nuanced strategies to avoid scan pollution and support concurrent access.

## 5. Write-ahead logging and recovery
The fundamental WAL ordering rule is that the log record describing a page modification must be durable before the modified data page can be written. A log sequence number (LSN) identifies the log position. A page remembers the latest LSN applied to it. Recovery can replay committed changes newer than the durable page version. This lab models transaction identifiers, LSNs, page updates, commit state, dirty buffer frames, flush and redo recovery. Production recovery also handles checkpoints, torn writes, transaction status, log recycling, replication and concurrency.

## 6. Files and demonstrations
- Python: dataclasses and OrderedDict model pages, WAL and an LRU buffer pool. Run: python day_108_database_internals.py
- JavaScript: Map and insertion-ordered Map behavior model durable pages and LRU frames. Run: node day_108_database_internals.js
- C++17: STL maps and lists model durable pages, buffer frames and WAL. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_108_database_internals.cpp -o database_internals; run ./database_internals.
- Java 17: classes and LinkedHashMap model pages, frames and redo recovery. Compile: javac day_108_database_internals.java; run java Day108DatabaseInternals.
- PostgreSQL: creates an isolated cs_day108 schema with page metadata, conceptual WAL records, buffer events and an orders table. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_108_database_internals.sql.

## 7. Explore PostgreSQL
Run the SQL file, then inspect:
    SELECT * FROM cs_day108.storage_pages ORDER BY page_id;
    SELECT * FROM cs_day108.wal_records ORDER BY lsn;
    SELECT * FROM cs_day108.buffer_events ORDER BY event_id;
    EXPLAIN (ANALYZE, BUFFERS)
    SELECT * FROM cs_day108.orders WHERE customer_id = 42;
The wal_records relation is a teaching model, not PostgreSQL's actual WAL. PostgreSQL's own WAL is managed internally by the server. Other useful inspection surfaces include EXPLAIN (ANALYZE, BUFFERS), pg_stat_activity, pg_stat_database, and pg_buffercache when the optional extension is installed.

## 8. Complexity and trade-offs
| Operation | Educational model | Main cost |
|---|---|---|
| Buffer hit | Map lookup | Average O(1) |
| Buffer miss | Load from durable store | Includes I/O in a real engine |
| LRU touch | Ordered-list update | O(1) in this implementation |
| LRU eviction | Remove oldest frame | O(1) in this implementation |
| WAL append | Append record | O(1) amortized |
| Recovery scan | Examine log | O(W), W = log records |
| Predicate scan | Inspect rows | O(N) |

Real performance depends on page size, cache hit ratio, device latency, concurrency, checkpoint frequency, write amplification, data distribution and query selectivity. Big-O alone cannot predict database performance.

## 9. Validation and failure handling
The programs reject invalid page identifiers, duplicate pages, invalid buffer capacities, unknown pages, malformed updates and attempts to modify a committed transaction. Demonstrations include a buffer hit, miss, eviction, committed update and recovery after volatile state is discarded.

## 10. Security and operations
Protect database files and WAL with operating-system permissions and encryption at rest where required. Restrict database roles, keep credentials outside source code, use parameterized SQL, monitor storage growth and test backup restoration. WAL and backups can contain sensitive values even after an application deletes the corresponding row.

## 11. Experiments
1. Increase buffer capacity and compare hit, miss and eviction counts.
2. Change the access pattern to a sequential scan and discuss cache pollution.
3. Add a checkpoint marker and limit recovery to records after that point.
4. Compare a table scan with an index-assisted lookup using EXPLAIN (ANALYZE, BUFFERS).
5. Explain why production buffer managers require pin counts, latches, dirty-page tracking and concurrency-safe replacement.

## 12. Learning outcomes
You have connected SQL-level behavior to storage pages, caching, query operators, WAL ordering and crash recovery. These mechanisms explain how databases provide durable transactions while serving repeated queries efficiently.

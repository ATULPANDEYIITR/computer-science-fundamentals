# Computer Science Fundamentals Capstone and Revision: Secure Inventory and Order Management

## 1. Capstone objective
This final lab integrates concepts from the 120-day learning journey into a small inventory and order service. It is intentionally compact, but it demonstrates how algorithms, data structures, databases, operating systems, security, networks, concurrency, architecture and testing fit together in a working application.

## 2. Scenario and requirements
A sales user submits an order for a product using a stock-keeping unit (SKU). The service must:
1. validate the request and quantity;
2. authenticate the caller through an assumed trusted identity boundary;
3. authorize the sales role to create an order;
4. locate the product efficiently by SKU;
5. prevent duplicate orders using an idempotency key;
6. verify available stock;
7. atomically decrement stock and create the order;
8. record an inventory event and security audit decision;
9. return a stable order result.

The programs use fictional in-memory data. The SQL file creates an isolated PostgreSQL schema and demonstrates a row-locked transaction. No real credentials, network endpoints or personal data are included.

## 3. Architecture
The logical request path is:
Client → API boundary → input validation → authentication context → authorization policy → order service → inventory repository → transaction boundary → audit/event records → response.

The code uses a dictionary/map for SKU lookup, a lock for concurrent updates, a version counter for optimistic change tracking, and an idempotency map to avoid duplicate effects. These structures are teaching choices; a deployed service should use database constraints and transactions as the source of truth.

## 4. Security model
The caller identity is passed as an already authenticated principal. The capstone does not implement password handling or token issuance. Only the sales and administrator roles may create orders. The service validates quantity and SKU, denies unknown principals, limits stock changes to the transaction boundary, and records audit outcomes. Production systems also need TLS, secure sessions, MFA, secret management, rate limits, input-size limits, tenant isolation and protected logs.

## 5. Transaction and concurrency model
Creating an order changes more than one piece of state. The inventory decrement, order record, idempotency mapping and event record must succeed together. PostgreSQL can enforce this using a transaction and row-level locking such as SELECT ... FOR UPDATE, along with unique constraints. Application-level locks coordinate threads within one process only; they do not coordinate multiple application instances. Database transactions are required for distributed deployments.

## 6. Idempotency
A client can retry a request after a timeout without knowing whether the server completed the first attempt. An idempotency key allows the server to return the original order instead of applying the stock decrement twice. The key must be scoped appropriately, stored durably and associated with a request fingerprint in a production implementation.

## 7. Implementations
- Python: dataclasses, dictionary lookup, lock-protected order creation and assertions. Run: python day_120_computer_science_fundamentals_capstone_and_revision.py
- JavaScript: Map-based catalog, synchronous atomic section and idempotency lookup. Run: node day_120_computer_science_fundamentals_capstone_and_revision.js
- C++17: unordered_map, mutex, validated order operation and audit trail. Compile: g++ -std=c++17 -O2 -Wall -Wextra -pthread day_120_computer_science_fundamentals_capstone_and_revision.cpp -o cs_capstone; run ./cs_capstone.
- Java 17: records, Map, ReentrantLock and invariant checks. Compile: javac day_120_computer_science_fundamentals_capstone_and_revision.java; run java Day120ComputerScienceFundamentalsCapstoneAndRevision.
- PostgreSQL: isolated cs_day120 tables, constraints, idempotency key, audit records and a row-locked transaction example. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_120_computer_science_fundamentals_capstone_and_revision.sql.

## 8. Algorithms and data structures
SKU lookup is average O(1) with a hash map. Listing products in sorted order costs O(N log N). Order creation is O(1) expected for the in-memory data structures, excluding database, lock and I/O costs. The inventory invariant is stock >= 0. The order quantity invariant is quantity > 0. The idempotency invariant is that one key cannot create two effects.

## 9. Testing and failure cases
The examples check a successful order, retry with the same idempotency key, insufficient stock, invalid quantity and unauthorized role. Review that a failed operation leaves stock unchanged. Production tests should add simultaneous requests for the final unit, process crashes between writes, database deadlocks, duplicate keys with different payloads, timeout/retry behavior, schema migrations, load testing and backup restoration.

## 10. Deployment considerations
A production system can be packaged as a container and deployed to a managed platform or orchestrator. It should expose health endpoints, emit structured logs and traces, use environment-specific configuration, apply database migrations safely, and define resource requests and limits. The deployment architecture should include database backups, monitoring, alerting, recovery objectives and a rollback procedure.

## 11. Revision map
- Algorithms and data structures: hash lookup, validation and ordered reporting.
- Operating systems: process-level concurrency and lock discipline.
- Networks: API request/response boundary and retry behavior.
- Databases: relational constraints, transactions, row locks and idempotency.
- Security: role checks, deny-by-default behavior and audit logging.
- Distributed systems: retries, duplicate delivery and consistency.
- Software engineering: requirements, modular design and tests.
- Cloud: container packaging, service health, scaling and observability.

## 12. Final learning outcomes
You have completed a cross-topic implementation that links core computer science concepts to a realistic application workflow. Use the capstone to explain the design, identify its limitations, and propose the changes needed before production deployment.
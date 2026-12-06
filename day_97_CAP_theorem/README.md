# CAP Theorem: Consistency, Availability, and Partition Tolerance

## 1. Introduction

The CAP theorem describes a fundamental limitation of distributed data systems.

It states that when a network partition occurs, a distributed system cannot simultaneously guarantee both:

- **Consistency (C):** Every successful read returns the most recent successfully committed value, according to the system's consistency model.
- **Availability (A):** Every request received by a functioning system node receives a non-error response within a bounded time.
- **Partition Tolerance (P):** The system continues operating despite communication failures between groups of nodes.

The theorem is particularly important when databases distribute information across multiple servers, geographic regions, or independent infrastructure environments.

CAP does not mean that every distributed system permanently chooses only two properties. Its central implication is that when a network partition occurs, a system must make a trade-off between consistency and availability.

## 2. Distributed System Architecture

A distributed database maintains data across multiple replicas.

A simplified architecture is:

    Application
         |
         v
    Request Coordinator
         |
         v
    Distributed Network
         |
         +-------------------+
         |                   |
         v                   v
      Replica 1           Replica 2
         |                   |
         +---------+---------+
                   |
                   v
                Replica 3

Each replica stores information and participates in read or write operations.

The replicas communicate to coordinate updates and maintain an agreed state.

Three replicas are commonly used in educational quorum examples because a majority can be calculated as two out of three.

A network partition changes the communication structure:

    Partition A             Partition B

    Replica 1               Replica 2
                             Replica 3

    Communication between the two groups is unavailable.

The replicas may remain operational individually even though they cannot exchange information.

This situation creates the CAP trade-off.

## 3. Consistency

Consistency concerns the visibility and ordering of data updates across distributed replicas.

For example, consider a banking database containing:

| Replica | Account balance |
|---|---:|
| Replica 1 | ₹10,000 |
| Replica 2 | ₹10,000 |
| Replica 3 | ₹10,000 |

A transaction changes the balance to ₹9,500.

A strongly consistent system must ensure that successful reads follow the defined consistency guarantee. It cannot return an obsolete value after a newer committed write when the guarantee requires the latest value.

### 3.1 Strong consistency

Strong consistency generally requires coordination between participating replicas.

Typical mechanisms include:

- Consensus protocols.
- Leader-based replication.
- Quorum reads and writes.
- Synchronous replication.
- Ordered transaction commits.

A common majority quorum calculation is:

\[
Q = \left\lfloor \frac{N}{2} \right\rfloor + 1
\]

Where:

- \(Q\) = majority quorum.
- \(N\) = total number of replicas.

For three replicas:

\[
Q = \left\lfloor \frac{3}{2} \right\rfloor + 1 = 2
\]

At least two replicas must participate in the modeled majority operation.

Quorum intersection is useful because two majorities in the same replica configuration must share at least one member.

For a general quorum system, the read and write quorum sizes must satisfy:

\[
R + W > N
\]

Where:

- \(R\) = read quorum.
- \(W\) = write quorum.
- \(N\) = replica count.

This condition establishes quorum intersection, but it does not independently guarantee linearizability. Correct ordering, consensus, leader terms, and failure handling are also necessary.

### 3.2 Eventual consistency

Eventual consistency permits temporary differences between replicas.

If no new updates occur and communication is restored, replicas are expected to converge according to the system's reconciliation rules.

Example:

| Replica | Shopping cart |
|---|---|
| Replica 1 | Book, Pen |
| Replica 2 | Book, Laptop |
| Replica 3 | Book |

These differences can occur when independent replicas accept updates during a partition.

After connectivity returns, the system reconciles the data.

Possible reconciliation mechanisms include:

- Last-writer-wins.
- Version vectors.
- Conflict-free replicated data types.
- Application-specific conflict resolution.
- Event-log replay.

Eventual consistency does not mean that conflicts disappear automatically. The application must define how conflicting updates are resolved.

## 4. Availability

Availability concerns the ability to respond successfully to requests.

A highly available distributed system attempts to continue serving requests when individual nodes or communication paths fail.

Consider three replicas:

| Replica | Operational state |
|---|---|
| Replica 1 | Available |
| Replica 2 | Available |
| Replica 3 | Available |

If Replica 1 becomes unreachable, the remaining replicas may continue operating.

The exact behavior depends on the consistency requirements and coordination protocol.

### Availability mechanisms

Common availability mechanisms include:

- Replication.
- Automatic failover.
- Health monitoring.
- Request routing.
- Retry policies.
- Load balancing.
- Fault isolation.
- Recovery procedures.

Availability must not be confused with simply having multiple servers.

A system can have several operational servers and still reject requests because its consistency requirements cannot be satisfied.

## 5. Partition Tolerance

A network partition occurs when communication between groups of distributed nodes becomes unavailable.

For example:

    Group A                 Group B

    Node 1                  Node 2
                            Node 3

    Network communication interrupted

The nodes may still execute local processes, access local storage, and receive application requests.

The failure is in communication between the groups.

Partition tolerance means that the architecture is designed to operate in the presence of such failures.

It does not mean that communication is guaranteed to remain available.

### Causes of network partitions

- Network equipment failure.
- Routing problems.
- Geographic network outages.
- Firewall misconfiguration.
- Cloud networking failures.
- Data-center isolation.
- Communication timeouts.
- Infrastructure maintenance failures.

In practical distributed systems, partition tolerance is an essential architectural consideration.

## 6. CP Systems: Consistency and Partition Tolerance

A CP-oriented system prioritizes consistency during network partitions.

When a replica cannot establish the coordination required for a valid operation, the system may reject or delay requests.

Consider a three-node banking cluster:

    Partition A           Partition B

    Node 1                Node 2
                          Node 3

A majority quorum requires two replicas.

Node 1 cannot establish a majority.

Consequently, the system rejects its strong write request.

Nodes 2 and 3 can establish a majority and continue processing eligible operations.

### Characteristics

- Stronger consistency guarantees.
- Coordination between replicas.
- Possible request rejection during partitions.
- Quorum-based operation.
- Controlled transaction ordering.

### Practical applications

- Banking ledgers.
- Financial transactions.
- Inventory reservation.
- Payment processing.
- Critical account-management systems.

A CP-oriented architecture is appropriate when incorrect or conflicting data would have significant consequences.

## 7. AP Systems: Availability and Partition Tolerance

An AP-oriented system prioritizes successful responses during network partitions.

Independent groups of replicas may continue accepting operations without communicating with one another.

Consider a shopping-cart service:

    Partition A           Partition B

    Node 1                Node 2
                          Node 3

Node 1 accepts an update adding a pen.

Node 2 accepts another update adding a laptop.

Both groups can respond successfully, but their data may temporarily differ.

After communication is restored, reconciliation mechanisms attempt to converge the replicas.

### Characteristics

- Continued request processing during partitions.
- Temporary replica inconsistency.
- Conflict-resolution requirements.
- Eventual convergence.
- Application-level consistency considerations.

### Practical applications

- Shopping carts.
- Distributed session storage.
- Social-media interactions.
- Content distribution.
- Some geographically distributed catalog services.

An AP-oriented design is useful when uninterrupted request processing is more important than immediate consistency.

## 8. CP and AP Comparison

| Property | CP-oriented system | AP-oriented system |
|---|---|---|
| Partition tolerance | Yes | Yes |
| Consistency priority | Higher | Lower during partitions |
| Availability during partitions | May reject requests | Continues serving eligible requests |
| Replica coordination | Required for strong operations | May be temporarily absent |
| Data divergence | Restricted by consistency protocol | Can occur |
| Conflict resolution | Depends on protocol | Usually important |
| Typical application | Banking ledger | Shopping cart |

The labels CP and AP describe behavior under partition conditions. They do not imply that every operation in a production system always behaves identically.

## 9. CAP Is Not the Same as ACID

CAP and ACID address different concerns.

| CAP | ACID |
|---|---|
| Distributed-system properties | Database transaction properties |
| Addresses partition behavior | Addresses transaction correctness |
| Consistency, availability, partition tolerance | Atomicity, consistency, isolation, durability |
| Concerns communication and distributed operation | Concerns database transactions |

ACID consistency means that a transaction preserves defined database constraints.

CAP consistency concerns the visibility and ordering of data across distributed replicas.

These meanings should not be treated as interchangeable.

## 10. CAP and PACELC

PACELC extends the CAP discussion by considering system behavior when there is no network partition.

Its central idea is:

- If a Partition occurs, choose between Availability and Consistency.
- Else, choose between Latency and Consistency.

The conceptual expression is:

    P → A or C
    E → L or C

Where:

- P = Partition.
- A = Availability.
- C = Consistency.
- E = Else, meaning no partition.
- L = Latency.

For example, a distributed database might prioritize consistency during normal operation but accept higher network latency because it coordinates updates across geographic regions.

PACELC helps explain why CAP alone is insufficient for evaluating all distributed database design decisions.

## 11. Python Implementation

The Python implementation provides a repository-style simulation of distributed database behavior using object-oriented domain models.

### Main components

| Component | Responsibility |
|---|---|
| `DistributedSystem` | Coordinates distributed operations |
| `Node` | Represents an individual replica |
| `VersionedValue` | Stores versioned data |
| `OperationResult` | Represents request outcomes |
| `AvailabilityPolicy` | Defines CP or AP policy |
| `Consistency` | Defines strong or eventual consistency |
| `RequestStatus` | Defines operation outcomes |

### Implemented mechanisms

The simulation includes:

- Three or more odd-numbered replicas.
- Replica availability management.
- Network partition creation.
- Network restoration.
- Quorum calculation.
- Read and write operations.
- Version-based conflict resolution.
- Replica synchronization.
- Operation logging.
- Automated assertions.

The banking example demonstrates a CP-oriented workflow.

The shopping-cart example demonstrates an AP-oriented workflow.

The simulator uses Python dictionaries for replica storage, sets for partitioned network links, dataclasses for domain records, and enums for controlled state values.

### Important limitation

The implementation models quorum decisions but does not implement Raft, Paxos, durable distributed transactions, or linearizable consensus.

Its replica updates are synchronous simulation steps rather than a production distributed commit protocol.

## 12. JavaScript Implementation

The JavaScript implementation uses an event-driven architecture.

It models distributed operations as asynchronous requests and provides event notifications for operational monitoring.

### Main components

| Component | Responsibility |
|---|---|
| `DistributedDatabase` | Distributed request coordinator |
| `Replica` | Individual replica storage |
| `Network` | Communication availability |
| `EventEmitter` | Operational event notifications |
| `ValidationError` | Configuration and request validation |
| `Status` | Request outcomes |

### Implemented mechanisms

- Asynchronous reads and writes.
- Promise-based request handling.
- Replica reachability.
- Network partition management.
- Quorum validation.
- Event-driven audit records.
- Conflict reconciliation.
- JSON audit export.
- Runtime validation.

Events such as `write-committed`, `write-rejected`, and `network-restored` provide an observable operational workflow.

The use of `Map` supports direct replica lookup, while `Set` tracks network partitions and unique data keys.

The asynchronous operations use Node.js scheduling to demonstrate non-blocking request execution.

The implementation does not provide actual network transport or distributed consensus.

## 13. C++17 Implementation

The C++17 implementation focuses on a repository-independent governance engine for distributed request evaluation.

### Main components

| Component | Responsibility |
|---|---|
| `GovernanceEngine` | Evaluates requests and coordinates replicas |
| `Replica` | Stores versioned records |
| `Network` | Represents communication links |
| `Record` | Stores values and logical versions |
| `OperationResult` | Represents request decisions |
| `Policy` | Represents CP and AP behavior |

### Engineering decisions

The implementation uses:

- `std::map` for deterministic replica storage.
- `std::set` for network partitions.
- `std::vector` for reachable replicas.
- `std::optional` for missing records.
- STL algorithms for membership validation.
- Exceptions for invalid configurations.
- Logical clocks for deterministic version ordering.

The banking workflow demonstrates majority-quorum enforcement.

The shopping-cart workflow demonstrates writes to independent network partitions.

The reconciliation method applies a deterministic version-based resolution strategy.

The implementation has no third-party dependencies and compiles with the C++17 standard.

## 14. Java 17 Implementation

The Java implementation uses an enterprise-oriented domain model.

Its architecture separates configuration, replica management, network communication, reconciliation policies, and distributed database operations.

### Main components

| Component | Responsibility |
|---|---|
| `DistributedDatabase` | Coordinates distributed operations |
| `DatabaseConfiguration` | Validates cluster configuration |
| `Replica` | Manages individual replica state |
| `NetworkPartition` | Tracks communication failures |
| `VersionedRecord` | Immutable versioned data |
| `ReconciliationPolicy` | Defines conflict resolution |
| `LastWriterWinsPolicy` | Implements deterministic conflict resolution |
| `OperationResult` | Represents operation outcomes |

### Enterprise design characteristics

The implementation uses Java records for immutable data structures, interfaces for reconciliation policies, enums for controlled states, streams for replica evaluation, and `CompletableFuture` for asynchronous operations.

The reconciliation interface separates conflict-resolution policy from the distributed database service.

This makes it possible to introduce other policies without modifying the primary request-processing logic.

The implementation also demonstrates:

- Configuration validation.
- Replica state transitions.
- Asynchronous request handling.
- Strong-consistency quorum checks.
- Eventual-consistency reconciliation.
- Domain-specific exceptions.
- Automated tests.

## 15. PostgreSQL Implementation

The PostgreSQL implementation models CAP-related entities using a relational database.

### Database relationship

    Clusters
       |
       +---- Replicas
       |        |
       |        +---- Replica Data
       |
       +---- Network Partitions
       |        |
       |        +---- Partition Members
       |
       +---- Operations
       |
       +---- Reconciliation History

### Principal tables

| Table | Purpose |
|---|---|
| `clusters` | Distributed-system configuration |
| `replicas` | Individual database replicas |
| `replica_data` | Replica-specific values and versions |
| `network_partitions` | Network isolation events |
| `partition_members` | Replica membership in partition groups |
| `operations` | Distributed read and write records |
| `reconciliation_history` | Conflict-resolution history |

### Database mechanisms

The implementation includes:

- Enumerated domain types.
- Primary and foreign keys.
- Unique constraints.
- Check constraints.
- Generated quorum values.
- Partial and composite indexes.
- JSONB data storage.
- Views for availability reporting.
- PL/pgSQL functions.
- Stored procedures.
- Integrity triggers.
- Transaction management.
- Conflict reconciliation.

The `evaluate_request` function determines whether an operation satisfies the modeled availability and consistency requirements.

The `execute_write` procedure records accepted or rejected operations.

The `reconcile_cluster` procedure identifies winning records and synchronizes available replicas after partitions have been healed.

The reporting views provide operational information about replica availability and request outcomes.

### PostgreSQL limitation

The database simulates distributed replica behavior inside one PostgreSQL database.

A PostgreSQL transaction does not establish consensus between independently running database servers.

The implementation therefore does not replace production protocols such as Raft or Paxos.

## 16. Practical Distributed-System Scenarios

### Banking systems

A banking ledger requires careful control of concurrent updates.

Two disconnected replicas must not independently authorize incompatible financial transactions under a strong consistency guarantee.

A CP-oriented architecture can reject requests when the required coordination cannot be established.

### E-commerce systems

Shopping-cart operations can tolerate temporary differences.

A customer may add products while a regional service is disconnected.

The system can accept updates and reconcile them after connectivity returns.

An application must still define how conflicting updates are handled.

### Inventory systems

Inventory management requires more careful design.

Product browsing can tolerate stale information, but final stock reservation and payment authorization may require stronger coordination.

A single application can therefore use different consistency models for different operations.

### Geographic databases

A database distributed across multiple geographic regions must account for:

- Network latency.
- Regional outages.
- Replication delays.
- Failure detection.
- Data ownership.
- Recovery procedures.

The physical location of replicas affects latency and coordination costs.

## 17. Performance and Security Considerations

### Performance

Strong consistency can introduce additional coordination latency.

Quorum operations may require communication with multiple replicas.

Eventual consistency can improve request responsiveness during partitions but introduces reconciliation overhead.

Important performance measurements include:

| Metric | Purpose |
|---|---|
| Request latency | Measures response time |
| Throughput | Measures operations per second |
| Replica lag | Measures synchronization delay |
| Availability rate | Measures successful requests |
| Quorum failure rate | Measures coordination failures |
| Recovery time | Measures restoration duration |
| Conflict frequency | Measures concurrent update conflicts |

For larger systems, reconciliation should use incremental synchronization instead of repeatedly scanning every record.

### Security

Distributed systems must protect both data and communication.

Important controls include:

- Mutual TLS between nodes.
- Authentication of replica identities.
- Authorization of administrative operations.
- Encryption at rest.
- Signed audit records.
- Protection against replayed requests.
- Unique operation identifiers.
- Restricted administrative access.
- Secure backup and recovery.
- Monitoring of unusual replica behavior.

A network partition should not be interpreted as proof that a remote replica has permanently failed.

Failure detection can produce false suspicions when network latency increases.

Systems must distinguish communication failure from confirmed infrastructure failure.

## 18. Conflict Resolution and Data Integrity

Conflict resolution is one of the most important operational challenges in AP-oriented systems.

Consider two concurrent updates:

| Replica | Version | Value |
|---|---:|---|
| Replica 1 | 2 | Book, Pen |
| Replica 2 | 2 | Book, Laptop |

A simple last-writer-wins policy selects one record according to a deterministic ordering.

This approach is easy to implement but can discard legitimate application updates.

Other approaches include:

| Strategy | Mechanism |
|---|---|
| Last-writer-wins | Selects a record using a defined ordering |
| Version vectors | Tracks causal relationships between updates |
| CRDTs | Supports mathematically defined conflict-free merging |
| Application-level merge | Applies domain-specific business rules |
| Event sourcing | Reconstructs state from recorded operations |

For banking, inventory reservations, and financial transactions, conflict resolution should preserve business invariants rather than simply select the newest timestamp.

## 19. Important Terminology

| Term | Meaning |
|---|---|
| Distributed system | Multiple communicating computing nodes |
| Replica | A copy of distributed data |
| Network partition | Loss of communication between node groups |
| Quorum | Minimum number of participating replicas |
| Strong consistency | A defined guarantee about visibility and ordering of updates |
| Eventual consistency | A convergence guarantee when updates stop and communication recovers |
| Leader election | Selection of a node responsible for coordinating operations |
| Consensus | Agreement between distributed participants |
| Replication lag | Delay before updates reach another replica |
| Failover | Transfer of service responsibility after failure |
| Reconciliation | Resolution and synchronization of divergent data |
| Linearizability | Operations appear to occur atomically in an order consistent with real-time ordering |

## 20. Implementation Comparison

| Dimension | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Primary focus | Workflow simulation | Event-driven processing | Governance engine | Enterprise architecture | Relational workflow |
| Replica storage | Dictionaries | Maps | STL maps | Hash maps | Relational tables |
| Partition handling | Sets | Network class | Network class | Partition service | Partition tables |
| Quorum evaluation | Yes | Yes | Yes | Yes | SQL function |
| Strong consistency simulation | Yes | Yes | Yes | Yes | Yes |
| Eventual consistency simulation | Yes | Yes | Yes | Yes | Yes |
| Conflict resolution | Version ordering | Version ordering | Logical clocks | Policy interface | Stored procedure |
| Asynchronous operations | Not required | Promises | Not required | CompletableFuture | Transactional procedures |
| Automated validation | Assertions | Assertions | Exceptions | Assertions | Constraints and queries |

## 21. Limitations of the CAP Model

CAP is a useful architectural framework, but it does not describe every characteristic of a production distributed database.

Important limitations include:

- It does not independently specify transaction isolation.
- It does not define a replication protocol.
- It does not measure actual system availability percentages.
- It does not guarantee conflict-free data reconciliation.
- It does not describe all latency trade-offs.
- It does not specify leader election.
- It does not replace application-level business rules.
- It does not establish that every operation in a system must use the same consistency model.

Production architecture must also consider PACELC, replication protocols, transaction semantics, failure detection, data durability, and recovery behavior.

The most important architectural decision is to identify which operations require strict coordination and which operations can tolerate temporary divergence.

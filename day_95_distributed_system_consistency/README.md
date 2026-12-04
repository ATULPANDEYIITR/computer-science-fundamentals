# Distributed System Consistency

## 1. Domain and system architecture

Distributed system consistency describes the rules governing the visibility and ordering of operations when data is stored across multiple computers.

A distributed database commonly maintains multiple replicas of the same logical data. Replication improves fault tolerance, geographical availability, and read capacity. It also introduces coordination problems because replicas can temporarily contain different versions of a record.

The implementations model a replicated key-value storage system with three replicas, client operations, versioned records, quorum policies, asynchronous replication, and replica recovery.

The central distinction is between the logical value of an object and the physical copies maintained by individual replicas.

A logical record can have one authoritative version while individual replicas temporarily contain older versions.

### System architecture

    Client Applications
           |
           v
    Consistency Policy
           |
           v
    Distributed Storage Cluster
           |
       +---+---+
       |   |   |
       v   v   v
      R1  R2  R3
       |   |   |
       +---+---+
           |
           v
    Replication and Recovery
           |
           v
    Monitoring and Operation Logs

The architecture separates five responsibilities:

| Responsibility | Purpose |
|---|---|
| Storage | Maintains logical records and their versions |
| Replication | Copies updates across replicas |
| Consistency | Determines which values clients may observe |
| Availability | Determines whether operations can proceed |
| Recovery | Reconciles replicas after failures |

## 2. Consistency models

A consistency model defines the guarantees provided to clients when they access distributed data.

The appropriate model depends on application requirements, coordination costs, failure tolerance, and acceptable data visibility delays.

### Strong consistency

Strong consistency requires operations to behave according to a globally valid ordering that respects the system's specified real-time constraints.

For example, after a successful account-balance update, a subsequent read must not return an older balance.

Linearizability is a particularly strong consistency guarantee. Each operation appears to occur at a single instant between its invocation and completion, while respecting real-time ordering.

Strong consistency commonly requires coordination through a leader, consensus protocol, or another mechanism that safely orders operations.

A system that simply writes to every currently available replica does not automatically implement linearizability.

The Python, C++, and Java examples use all-replica acknowledgement as a simplified strong-write policy. This demonstrates strict availability requirements but is not a complete consensus implementation.

### Eventual consistency

Eventual consistency allows replicas to temporarily contain different values.

If updates stop and replication continues successfully, replicas should eventually converge.

Example:

| Time | Replica 1 | Replica 2 | Replica 3 |
|---|---|---|---|
| T1 | 100 | 100 | 100 |
| T2 | 80 | 100 | 100 |
| T3 | 80 | 80 | 100 |
| T4 | 80 | 80 | 80 |

Eventual consistency is useful when availability and geographically distributed operations are important.

It requires mechanisms for detecting, propagating, and resolving conflicting updates.

It does not mean that every read immediately returns the newest value.

### Causal consistency

Causal consistency preserves the ordering of causally related operations.

If operation B depends on operation A, a replica must not expose B before A.

For example:

- An order is created.
- Payment authorization depends on the order.
- Shipment processing depends on payment authorization.

The event processor in the Python, JavaScript, and Java implementations maintains dependency sets. Events remain pending until their dependencies have been applied.

Causal consistency does not necessarily impose a single global ordering on independent operations.

### Read-your-writes consistency

Read-your-writes guarantees that a client can observe its own successfully completed writes in subsequent reads.

This is particularly useful in applications where users immediately inspect information they have just modified.

The implementations maintain client-specific version information and compare returned versions with the latest version written by that client.

A production implementation must route reads to sufficiently up-to-date replicas or wait until replication catches up.

### Monotonic reads

Monotonic reads guarantee that a client does not observe an older version after it has already observed a newer version.

For example:

    Client reads version 12.
    Client reads version 15.
    Client must not subsequently read version 11.

The implementations track each client's last observed version for each key.

### Comparison of models

| Model | Main guarantee | Coordination requirements |
|---|---|---|
| Strong | Globally valid operation ordering | Usually substantial |
| Eventual | Replicas converge after updates stop | Can be asynchronous |
| Causal | Causal dependencies remain ordered | Dependency tracking |
| Read-your-writes | Client observes its own writes | Session tracking or routing |
| Monotonic reads | Client does not move backward in version | Session version tracking |

These models are not interchangeable. A distributed system may combine different guarantees for different operations or data categories.

## 3. Replication architecture

Replication maintains copies of data on multiple nodes.

Each replica contains some or all of the logical records maintained by the cluster.

The implementations use a simplified full-replication architecture.

### Replica responsibilities

Each replica maintains:

- A unique node identifier.
- A health state.
- A collection of versioned records.
- An operation counter.
- Its locally applied data versions.

Three replica states are modeled:

| State | Meaning |
|---|---|
| Healthy or online | Available for normal operations |
| Unavailable or offline | Cannot currently serve operations |
| Recovering | Reconstructing its state before normal participation |

A production cluster would also track network connectivity, storage health, replication lag, leadership, and heartbeat expiration.

### Versioned records

A record contains:

- Logical key.
- Stored value.
- Version number.
- Writer identity.
- Timestamp.

Version numbers allow replicas to distinguish newer updates from older updates.

The implementations reject a conflicting record when two different values have the same version.

A single monotonically increasing version counter simplifies the demonstration.

Real distributed systems may instead use:

- Leader-assigned log positions.
- Database transaction identifiers.
- Hybrid logical clocks.
- Lamport timestamps.
- Vector clocks.
- Multi-version concurrency control.

A timestamp alone is not necessarily a safe conflict-resolution mechanism because physical clocks can differ between machines.

### Synchronous and asynchronous replication

Synchronous replication waits for acknowledgements from required replicas before confirming an operation.

Asynchronous replication confirms an operation before every replica has received its update.

| Characteristic | Synchronous | Asynchronous |
|---|---|---|
| Write latency | Usually higher | Usually lower |
| Immediate replica agreement | Stronger under the defined protocol | Not guaranteed |
| Failure sensitivity | Depends on acknowledgement policy | More tolerant of temporary replica failures |
| Replication lag | Usually constrained | Can increase |
| Recovery complexity | Coordination dependent | Requires reconciliation |

The examples use a mixture of acknowledgement-based writes and queued asynchronous replication.

## 4. Quorum consistency

Quorum replication uses acknowledgement thresholds to determine whether reads and writes may proceed.

Let:

- N = total number of replicas.
- R = minimum successful read responses.
- W = minimum successful write acknowledgements.

A commonly used quorum intersection condition is:

\[
R + W > N
\]

This condition ensures that every read quorum intersects every write quorum, assuming the quorums refer to the same replica membership and the protocol correctly manages versions.

For example:

\[
N=3,\quad R=2,\quad W=2
\]

Therefore:

\[
R+W=4>3
\]

The read and write quorums must share at least one replica.

### Quorum configurations

| N | R | W | Intersection |
|---:|---:|---:|---|
| 3 | 2 | 2 | Yes |
| 3 | 1 | 2 | No |
| 5 | 3 | 3 | Yes |
| 5 | 2 | 2 | No |
| 5 | 1 | 5 | Yes |

Quorum intersection alone does not guarantee linearizability. The system also needs correct version selection, write ordering, concurrent-write handling, membership management, and coordination.

### Availability trade-offs

Suppose a cluster has three replicas and requires two write acknowledgements.

If one replica becomes unavailable, writes can still proceed.

If two replicas become unavailable, the write quorum cannot be achieved.

Increasing acknowledgement requirements improves the conditions under which an operation can be considered successful, but it can reduce availability during failures.

The implementations explicitly validate the number of available replicas before performing operations.

## 5. Availability and distributed failures

Availability describes whether a system can respond successfully to requests.

It is influenced by:

- Replica failures.
- Network partitions.
- Storage failures.
- Resource exhaustion.
- Coordination failures.
- Recovery operations.
- Configuration errors.

A replica being unavailable does not necessarily mean the complete cluster is unavailable.

The ability to continue depends on the consistency policy and the remaining replica count.

### Network partitions

A network partition divides a distributed cluster into groups that cannot communicate reliably.

For example:

    Partition A       Partition B

      R1                 R2
       \                 /
        \               /
         X             X
             R3

The groups may each have access to some local data, but they cannot safely assume that their observations represent the same global state.

A strongly coordinated system generally prevents conflicting operations from being committed on isolated sides without satisfying its coordination rules.

An availability-oriented system may permit more operations but require later conflict reconciliation.

This is a fundamental consistency and availability trade-off under network partition assumptions.

The CAP theorem states that, when a network partition occurs, a distributed data system cannot simultaneously guarantee both linearizable consistency and availability for every request.

It does not mean that a system must permanently choose only two of consistency, availability, and partition tolerance.

Outside partitions, a system can provide both strong consistency and availability.

### Failure handling

The implementations cover several failure scenarios:

| Failure | Response |
|---|---|
| Replica unavailable | Exclude it from available replica selection |
| Insufficient quorum | Reject the operation |
| Partial write | Preserve information for reconciliation |
| Stale replica | Apply a newer version through repair |
| Replica recovery | Reconstruct current state |
| Delayed replication | Retain pending updates |
| Unknown replica | Raise a validation error |
| Conflicting version | Reject inconsistent data |

Production systems also need timeouts, retries, idempotency keys, circuit breakers, backpressure, durable replication queues, and observability.

## 6. Read repair and recovery

Read repair is a mechanism that updates stale replicas after a read discovers a newer version.

Example:

    Replica 1: version 8
    Replica 2: version 9
    Replica 3: version 8

A read quorum returns versions 8 and 9.

The system selects version 9 and attempts to update stale replicas.

After successful repair:

    Replica 1: version 9
    Replica 2: version 9
    Replica 3: version 9

The implementations use version comparison to prevent older records from replacing newer ones.

Recovery is a separate process.

A recovering replica reconstructs its state from healthy replicas and outstanding replication records before returning to normal operation.

Production recovery must also account for:

- Tombstones representing deleted records.
- Snapshot consistency.
- Incremental log replay.
- Data corruption.
- Conflicting concurrent updates.
- Replica membership changes.
- Recovery bandwidth limits.
- Stale-node fencing.

Without tombstones, a deleted value could incorrectly reappear during replica synchronization.

## 7. Python implementation

The Python program provides a repository-independent simulation of replicated storage.

### Main components

| Component | Responsibility |
|---|---|
| `VersionedValue` | Immutable versioned data |
| `Replica` | Individual replica storage |
| `DistributedStore` | Cluster operations and consistency enforcement |
| `CausalTracker` | Dependency-aware event processing |
| `ConsistencyModel` | Supported consistency policies |
| `DistributedConsistencyTests` | Functional validation |

The `DistributedStore` class manages:

- Replica creation.
- Read and write quorums.
- Client version tracking.
- Replica failure simulation.
- Queued replication.
- Read repair.
- Replica recovery.
- Operational metrics.

The `threading.RLock` protects shared in-memory state during operations.

The `unittest` suite tests successful operations, quorum failures, recovery, and causal ordering.

The simulation uses a centralized version counter. This is appropriate for a controlled model but is not a distributed version-allocation protocol.

## 8. JavaScript implementation

The JavaScript implementation uses an event-driven architecture.

Its central abstraction is `ReplicatedDatabase`, which extends Node.js `EventEmitter`.

### Event-driven operations

The database emits events such as:

| Event | Meaning |
|---|---|
| `writeCommitted` | A write achieved its required acknowledgement threshold |
| `readRepair` | A stale replica received a newer record |
| `nodeStatusChanged` | A replica changed operational state |
| `replicationCompleted` | A replication batch finished |
| `nodeRecovered` | A replica completed recovery |

This design separates storage operations from monitoring and application-level event handlers.

### Asynchronous processing

The implementation uses:

- `Promise.allSettled()` to collect independent replica results.
- `Map` for key-value storage and session metadata.
- `Set` for causal dependencies.
- `EventEmitter` for operational notifications.
- `crypto.randomUUID()` for unique operation identifiers.

`Promise.allSettled()` allows one replica failure to be recorded without automatically cancelling other replica operations.

The implementation also distinguishes an unavailable replica from a recovering replica.

The JavaScript example is an asynchronous in-process model. It does not establish actual network communication or durable storage.

## 9. C++17 implementation

The C++ implementation emphasizes a domain-oriented consistency engine and explicit state management.

### Main components

| Component | Responsibility |
|---|---|
| `ReplicaNode` | Manages an individual replica |
| `VersionedRecord` | Represents immutable versioned data |
| `QuorumConfiguration` | Validates quorum parameters |
| `ConsistencyEngine` | Coordinates storage operations |
| `WriteResult` | Reports write acknowledgement outcomes |
| `ReadResult` | Reports read results |

The implementation uses:

- `std::vector` for replica membership.
- `std::unordered_map` for replica records.
- `std::map` for ordered recovery snapshots.
- `std::optional` for potentially missing records.
- STL algorithms for replica selection.
- Exceptions for invalid states and operations.

The engine returns explicit write results rather than treating every unsuccessful operation as an unexpected program failure.

A partial write is recorded as a pending reconciliation item.

The implementation has approximately linear replica-selection and quorum-evaluation costs in the number of replicas. Hash-based record access is expected constant time, subject to hashing and collision behavior.

The centralized counter and in-memory queues are deliberate simplifications. A production implementation would require durable state, concurrency control, distributed version allocation, and a safe coordination mechanism.

## 10. Java 17 implementation

The Java implementation uses an enterprise-oriented service architecture.

### Domain types

Java records represent immutable data structures:

- `QuorumPolicy`
- `DataRecord`
- `OperationResult`
- `ReadResult`

Enums represent consistency models, replica states, and operation outcomes.

### Service responsibilities

`ReplicationService` coordinates writes, reads, replica recovery, and replication queues.

`CausalDependencyService` independently handles event dependencies.

The `ReplicationListener` interface provides an extension point for operational monitoring.

`AtomicLong` supplies an atomic version counter within the application process.

Synchronized service methods protect shared collections from concurrent access within a single Java process.

The service validates records before storing them and uses typed exceptions to distinguish quorum failures from general consistency errors.

Java's collection interfaces and immutable records provide explicit domain boundaries.

The example is not a distributed transaction manager. A production enterprise service would need durable transaction processing, idempotency, retry policies, network communication, and coordination across independently running service instances.

## 11. PostgreSQL implementation

The SQL implementation models distributed consistency metadata in a relational database.

It uses the `distributed` schema to separate consistency-related objects from other application schemas.

### Relational model

| Table | Purpose |
|---|---|
| `clusters` | Distributed cluster definitions |
| `replicas` | Replica membership and health |
| `consistency_policies` | Quorum configuration |
| `data_keys` | Logical storage keys |
| `versions` | Versioned logical values |
| `replica_records` | Versions present on individual replicas |
| `clients` | Client identities |
| `client_observations` | Client-specific read and write versions |
| `operations` | Operation audit history |
| `causal_events` | Causally ordered events |
| `causal_dependencies` | Event dependency relationships |
| `replication_queue` | Pending replication operations |
| `replica_health_history` | Historical health and lag information |

### Referential integrity

Primary keys uniquely identify records.

Foreign keys maintain relationships between clusters, replicas, versions, keys, clients, and replication operations.

Check constraints validate quorum ranges, version numbers, acknowledgement counts, and other domain conditions.

Unique constraints prevent duplicate logical keys and duplicate version numbers within the same logical key.

### Functions and procedures

The implementation contains several database operations.

| Database object | Responsibility |
|---|---|
| `validate_replica_membership()` | Updates replica membership metadata |
| `audit_replica_status()` | Records replica state transitions |
| `evaluate_quorum()` | Calculates quorum availability |
| `register_write()` | Creates versioned writes and replication entries |
| `read_latest()` | Evaluates and retrieves the latest visible version |
| `process_replication_queue()` | Processes pending replica updates |
| `causal_event_ready()` | Checks causal dependencies |

### Indexing

Indexes support common operational access patterns:

- Cluster and replica status.
- Replica heartbeat information.
- Latest version retrieval.
- Pending replication queue processing.
- Operation history.
- Replica health history.
- Pending causal events.

The partial index on incomplete replication entries reduces the indexed working set for queue processing.

### Transaction behavior

The write procedure executes inside the calling PostgreSQL transaction.

A failed procedure call raises an exception. Unless the caller handles the failure with an appropriate savepoint or separate transaction, the current transaction cannot simply continue as though the failed statement had committed.

The queue processor uses `FOR UPDATE SKIP LOCKED` so multiple workers can process different queue records without claiming the same row simultaneously.

### Important limitation

The PostgreSQL implementation is a relational model of distributed consistency operations.

PostgreSQL transactions provide atomicity and isolation within the relevant database transaction boundary. They do not automatically coordinate independent database servers into a consensus-backed distributed system.

The SQL functions demonstrate quorum metadata and replication workflows. They are not a replacement for a distributed consensus protocol.

The sample version allocation is simplified. Concurrent production writers need appropriate serialization or a distributed version-allocation mechanism.

## 12. Distinguishing important mechanisms

Consistency, replication, and availability are related but describe different system properties.

| Mechanism | Question answered |
|---|---|
| Consistency model | What values may a client observe? |
| Replication | How are copies maintained across nodes? |
| Quorum | How many replicas must participate? |
| Availability | Can the system respond to a request? |
| Recovery | How does a failed replica rejoin safely? |
| Read repair | How are stale replicas corrected during reads? |
| Causal ordering | Which dependent events must be applied first? |
| Versioning | How are successive updates distinguished? |

A system can replicate data without guaranteeing strong consistency.

A system can be highly available without every read returning the newest value.

A quorum can improve the reliability of read and write decisions without independently providing linearizability.

These distinctions are essential when evaluating distributed database architectures.

## 13. Performance and security considerations

### Performance

The primary performance costs include:

- Network communication between replicas.
- Waiting for quorum acknowledgements.
- Version comparison.
- Replication queue processing.
- Recovery snapshot construction.
- Read repair.
- Session metadata maintenance.

A larger replication factor improves redundancy but increases storage requirements and coordination overhead.

A higher write quorum can increase write latency because operations may need to wait for more acknowledgements.

Asynchronous replication reduces the need to wait for every replica but increases the amount of stale data that may temporarily exist.

Indexes improve retrieval performance but increase write overhead and storage consumption.

### Security

Distributed storage systems should enforce:

- Authenticated node identities.
- Mutual authentication between replicas.
- Encryption in transit.
- Encryption at rest.
- Least-privilege database permissions.
- Authorization for administrative operations.
- Integrity checks for replicated records.
- Secure replication-channel configuration.
- Audit logging.
- Protection against replayed or duplicated operations.

Operational metadata should not expose credentials, authentication tokens, or sensitive customer information.

Application-level validation must occur before untrusted values are stored.

Replication endpoints must not accept arbitrary node identities or unauthenticated version updates.

### Reliability

Production systems should also provide:

- Durable replication logs.
- Idempotent operations.
- Retry limits and backoff.
- Request deadlines.
- Split-brain protection.
- Leader fencing.
- Membership-change coordination.
- Recovery verification.
- Tombstone propagation.
- Automated monitoring and alerting.

A failed acknowledgement does not necessarily prove that a write was never applied. This is why distributed write operations need explicit operation identifiers and idempotent retry behavior.

## 14. Execution requirements

| Deliverable | Runtime | Dependencies |
|---|---|---|
| Python | Python 3.10+ | Standard library |
| JavaScript | Node.js 18+ | Node.js standard library |
| C++17 | C++17 compiler | Standard library |
| Java | Java 17 | Java standard library |
| PostgreSQL | PostgreSQL 15+ | PostgreSQL server |

The implementations are independently executable and use in-memory state except for the PostgreSQL database script.

Each implementation demonstrates the same underlying distributed storage domain through a different engineering perspective:

- Python focuses on simulation and testing.
- JavaScript focuses on asynchronous event-driven processing.
- C++17 focuses on a consistency and quorum engine.
- Java 17 focuses on enterprise domain modeling and service boundaries.
- PostgreSQL focuses on relational integrity, transactions, and operational reporting.

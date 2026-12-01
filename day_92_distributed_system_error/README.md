# Distributed Systems Introduction

## 1. Introduction

A distributed system consists of multiple independent computing nodes that communicate through a network to perform coordinated operations.

Each node has its own processor, memory, execution environment, and local state. Nodes cooperate through message exchange, data replication, and coordination protocols.

Unlike a single-machine application, a distributed system must operate under conditions where:

- Network communication is delayed or interrupted.
- Individual nodes can fail independently.
- Messages can be duplicated or delivered late.
- Different nodes can temporarily maintain different data.
- Recovery may require synchronizing previously unavailable nodes.
- A successful operation may require acknowledgements from multiple participants.

The implementations model a distributed customer-management platform with four computing nodes, asynchronous communication, replicated storage, failure detection, and recovery.

## 2. Fundamental Concepts

### 2.1 Distributed Computing

Distributed computing divides computational responsibilities across multiple machines or processes.

A distributed application may use separate nodes for:

- Request processing.
- Data storage.
- Message handling.
- Authentication.
- Background processing.
- Monitoring and coordination.

The system can increase processing capacity by distributing work across multiple nodes.

This introduces coordination requirements that do not arise in the same way within a single process.

### 2.2 Nodes

A node is an independent participant in a distributed system.

Each node has:

| Attribute | Description |
|---|---|
| Node ID | Unique identifier |
| Address | Network endpoint |
| State | Current operational condition |
| Heartbeat | Most recent health signal |
| Inbox | Messages awaiting processing |
| Local storage | Data maintained by the node |

The implementations distinguish four node states:

| State | Meaning |
|---|---|
| ACTIVE | Node can participate in operations |
| SUSPECTED | Expected heartbeat has not arrived |
| FAILED | Node is considered unavailable |
| RECOVERING | Node is undergoing recovery |

A suspected node is not necessarily failed. A delayed network packet, temporary congestion, or scheduling delay can produce the same observation as a failed process.

### 2.3 Communication

Nodes exchange information using network communication mechanisms.

Common communication models include:

| Model | Characteristics |
|---|---|
| Request-response | Sender waits for a response |
| Asynchronous messaging | Sender and receiver operate independently |
| Publish-subscribe | Publishers distribute events to subscribers |
| Remote procedure call | A remote operation is exposed through an interface |
| Streaming | Continuous sequences of events are transmitted |

The implementations use asynchronous message queues.

A message contains:

- Unique message identifier.
- Sender node.
- Receiver node.
- Payload.
- Creation timestamp.
- Delivery attempts.
- Delivery state.

The sender publishes a message without requiring the receiver to process it immediately.

### 2.4 Message Delivery Guarantees

Message delivery guarantees describe how communication behaves when failures occur.

| Guarantee | Meaning |
|---|---|
| At-most-once | A message is delivered zero or one times |
| At-least-once | A message can be delivered multiple times |
| Exactly-once effect | Duplicate processing is prevented through coordinated mechanisms |

The broker implementations provide bounded at-least-once delivery attempts.

They use unique message identifiers to prevent repeated processing.

The database implementation enforces this property using the composite primary key:

`(node_id, message_id)`

A duplicate insertion does not create a second processed-message record.

This is an important distinction: exactly-once business effects require more than successful message transmission. They also require transactional processing, idempotency, and appropriate coordination with external side effects.

## 3. Distributed System Architecture

The example architecture contains four nodes.

| Node | Address | Initial state |
|---|---|---|
| node-1 | 10.0.0.1:9000 | ACTIVE |
| node-2 | 10.0.0.2:9000 | ACTIVE |
| node-3 | 10.0.0.3:9000 | ACTIVE |
| node-4 | 10.0.0.4:9000 | ACTIVE |

Logical architecture:

    +-------------------+
    |   Client Request  |
    +---------+---------+
              |
              v
    +-------------------+
    |   Message Broker  |
    +---------+---------+
              |
       +------+------+------+
       |      |      |      |
       v      v      v      v
     Node 1 Node 2 Node 3 Node 4
       |      |      |      |
       +------+------+------+
              |
              v
    +-------------------+
    | Replicated Storage|
    +-------------------+
              |
              v
    +-------------------+
    | Monitoring System |
    +-------------------+

The message broker handles asynchronous communication.

The replicated storage component maintains multiple copies of data.

The monitoring component evaluates node health and identifies suspected failures.

## 4. Communication and Message Processing

### 4.1 Message Lifecycle

A message passes through the following lifecycle:

    Message Creation
          |
          v
      Validation
          |
          v
       Publish
          |
          v
       Pending
          |
          v
    Destination Lookup
          |
      +---+---+
      |       |
   Available  Unavailable
      |       |
      v       v
   Delivery  Retry
      |       |
      v       v
  Processing  Retry Limit
      |       |
      v       v
  Completed  Dead Letter

The broker does not require the destination to be immediately available.

If the destination is unavailable, the message remains pending until another delivery attempt.

### 4.2 Message Validation

The implementations validate:

- Message identifiers.
- Sender and receiver identifiers.
- Payload structure.
- Payload size.
- Destination availability.
- Retry limits.

The maximum payload size is 64 KB.

These checks prevent malformed messages and uncontrolled message sizes from entering the processing workflow.

### 4.3 Retry Mechanism

A retry mechanism attempts delivery again after a failure.

The implementations use a maximum of three retries.

A production broker should normally implement exponential backoff:

\[
d_n = \min(d_{\max},d_0 \times 2^n)
\]

Where:

- \(d_n\) is the delay before attempt \(n\).
- \(d_0\) is the initial delay.
- \(d_{\max}\) is the maximum permitted delay.

Jitter can be added to avoid many clients retrying simultaneously.

A dead-letter queue retains messages that cannot be delivered within the configured retry policy.

### 4.4 Idempotency

Idempotency ensures that repeating an operation does not create additional business effects.

For example, processing a payment request twice must not charge the customer twice.

The implementations maintain processed-message identifiers.

Before processing a message, the receiver checks whether the identifier already exists.

The PostgreSQL implementation uses a primary key to enforce uniqueness even when multiple database transactions attempt to register the same message.

For production systems, the business update and idempotency record should be committed in the same transaction.

## 5. Distributed Failures

Failures are normal operating conditions in distributed environments.

### 5.1 Types of Failures

| Failure | Description |
|---|---|
| Node failure | A machine or process becomes unavailable |
| Network failure | Nodes cannot communicate |
| Message loss | A transmitted message does not arrive |
| Message duplication | A message is received more than once |
| Network partition | A group of nodes cannot communicate with another group |
| Slow node | A node responds later than expected |
| Data inconsistency | Replicas contain different versions |
| Partial failure | Some system components operate while others fail |

A distributed application must not assume that every component is available whenever another component is operating.

### 5.2 Heartbeats

A heartbeat is a periodic signal indicating that a node is responsive.

The failure detector tracks the most recent heartbeat timestamp.

If the time since the last heartbeat exceeds the configured timeout, the node becomes suspected.

\[
\text{Elapsed Time} =
\text{Current Time} - \text{Last Heartbeat}
\]

A node is suspected when:

\[
\text{Elapsed Time} > \text{Timeout}
\]

A timeout-based detector cannot reliably distinguish a failed node from a slow or disconnected node.

This limitation is fundamental to asynchronous distributed environments.

### 5.3 Recovery

Node recovery involves restoring a previously unavailable participant.

Typical recovery activities include:

1. Restarting the node.
2. Verifying its network connection.
3. Checking local storage integrity.
4. Registering a new heartbeat.
5. Synchronizing missing data.
6. Rejoining normal operations.

The examples demonstrate state transitions and replica repair.

They do not implement persistent disk recovery or complete cluster membership consensus.

## 6. Data Replication

Replication maintains multiple copies of information across different nodes.

For example, a customer record may exist on three separate nodes.

    Customer Record
          |
     +----+----+
     |    |    |
     v    v    v
   Node 1 Node 2 Node 3
   Copy A Copy A Copy A

Replication improves availability and provides redundancy.

It also introduces consistency problems.

A node may be unavailable during a write, resulting in replicas containing different versions.

### 6.1 Replication Factor

The replication factor specifies the number of intended copies of a record.

For a replication factor of three:

\[
RF = 3
\]

Three nodes are selected to maintain the record.

The implementations use deterministic hash-based placement to select replica nodes.

This approach provides a reproducible placement decision within a running cluster.

It is a simplified placement mechanism rather than a complete distributed hash-ring implementation.

### 6.2 Versioning

Each write receives a monotonically increasing version.

A read can select the available replica with the highest version.

Example:

| Node | Value | Version |
|---|---|---:|
| Node 1 | 5000 | 3 |
| Node 2 | 5000 | 3 |
| Node 3 | 4500 | 2 |

Version three represents the latest available record in this example.

Version numbers help identify stale replicas.

A production implementation may require per-key version coordination, durable write logs, and conflict-resolution mechanisms.

## 7. Consistency Levels

Consistency determines the acknowledgement requirements for replicated operations.

The implementations support three simplified consistency levels.

### 7.1 ONE

A write requires at least one replica acknowledgement.

\[
W = 1
\]

This offers greater write availability but provides weaker guarantees about immediate visibility across replicas.

### 7.2 QUORUM

A quorum requires a majority of intended replicas.

\[
W = \left\lfloor \frac{N}{2} \right\rfloor + 1
\]

For three replicas:

\[
W = 2
\]

A quorum prevents two disjoint majorities from independently forming within the same fixed replica set.

### 7.3 ALL

All intended replicas must acknowledge the operation.

\[
W = N
\]

This provides a stricter acknowledgement requirement but reduces write availability when any required replica is unavailable.

### 7.4 Consistency Comparison

| Level | Required acknowledgements for RF = 3 | Availability |
|---|---:|---|
| ONE | 1 | Higher |
| QUORUM | 2 | Moderate |
| ALL | 3 | Lower |

For a read quorum \(R\) and write quorum \(W\), the common intersection condition is:

\[
R + W > N
\]

This intersection is useful for coordinating reads and writes, but it does not independently guarantee linearizability.

The examples use a simplified latest-version read and write model. They do not implement consensus or a fully linearizable storage protocol.

## 8. The Four Implementations

### 8.1 Python: Repository-Style Simulation

The Python implementation uses object-oriented modeling and standard-library data structures.

| Component | Responsibility |
|---|---|
| `Node` | Maintains node state and message processing |
| `Message` | Represents communication data |
| `MessageBroker` | Queues messages and manages retries |
| `FailureDetector` | Identifies suspected nodes |
| `DistributedKeyValueStore` | Maintains replicated records |
| `DistributedCluster` | Coordinates system components |

Important Python mechanisms:

- `dataclass` for structured messages.
- `Enum` for operational states.
- `deque` for efficient message queues.
- Dictionaries for node registration and replica storage.
- Sets and unique identifiers for duplicate detection.
- Custom exceptions for operational failures.
- Assertions for executable validation.

The simulation uses in-memory state. Restarting the application loses the messages and records.

### 8.2 JavaScript: Event-Driven Architecture

The JavaScript implementation uses Node.js capabilities to model asynchronous communication.

| Component | Responsibility |
|---|---|
| `DistributedNode` | Processes incoming messages |
| `AsyncMessageBroker` | Coordinates asynchronous delivery |
| `FailureDetector` | Evaluates heartbeat status |
| `ReplicatedStore` | Evaluates consistency and replica placement |
| `DistributedCluster` | Coordinates nodes and services |

Important mechanisms:

- `EventEmitter` for event notifications.
- `async` and `await` for asynchronous processing.
- `Promises` for scheduling operations.
- `Map` for cluster membership and replica storage.
- `structuredClone` for copying message payloads.
- `crypto.randomUUID()` for unique identifiers.
- SHA-256 for deterministic record checksums.

The broker processes a bounded batch and yields control to the event loop between deliveries.

This avoids repeatedly processing newly retried messages in the same flush operation.

### 8.3 C++17: Explicit Distributed State Management

The C++ implementation emphasizes domain modeling and controlled resource management.

| Component | Responsibility |
|---|---|
| `Node` | Holds local node state |
| `MessageBroker` | Maintains pending and failed messages |
| `FailureDetector` | Evaluates node heartbeat timestamps |
| `ReplicatedStore` | Performs consistency-aware writes |
| `DistributedCluster` | Coordinates the distributed environment |

Important C++17 mechanisms:

- Structures for records and messages.
- Enumerations for system states.
- STL queues for asynchronous message simulation.
- Unordered maps for node and record lookup.
- Vectors for replica selection.
- Optional values for missing records.
- Smart pointers for managed service ownership.
- Exceptions for failed operations.

The implementation uses deterministic hash-based placement and version-based reads.

It intentionally avoids external dependencies.

### 8.4 Java 17: Enterprise-Oriented Architecture

The Java implementation separates domain models, infrastructure behavior, and service responsibilities.

| Component | Responsibility |
|---|---|
| `DistributedNode` | Manages individual node state |
| `MessageBroker` | Controls message delivery |
| `FailureDetector` | Evaluates node health |
| `ReplicatedStore` | Implements replicated storage |
| `ClusterService` | Coordinates cluster operations |
| `DeliveryResult` | Represents delivery outcomes |
| `WriteResult` | Represents write acknowledgements |

Java 17 features include:

- Records for immutable data transfer objects.
- Enums for explicit state definitions.
- Collections for domain state.
- Streams for replica selection and reporting.
- `Optional` for missing data.
- `CompletableFuture` for asynchronous health checks.
- `ExecutorService` for controlled concurrency.
- Atomic counters for version generation.
- Custom exceptions for operational failures.

The node methods use synchronization to protect shared mutable state within a process.

Java synchronization does not coordinate independent machines. Cross-node coordination requires network protocols and distributed synchronization mechanisms.

## 9. PostgreSQL Data Model

The database implementation models a relational distributed-system workflow.

### 9.1 Entity Relationships

    CLUSTERS
       |
       +---- NODES
       |       |
       |       +---- HEARTBEAT_EVENTS
       |       |
       |       +---- NODE_STATE_EVENTS
       |       |
       |       +---- PROCESSED_MESSAGES
       |
       +---- MESSAGES
       |       |
       |       +---- MESSAGE_DELIVERIES
       |
       +---- DISTRIBUTED_RECORDS
       |       |
       |       +---- RECORD_REPLICAS
       |
       +---- WRITE_OPERATIONS
       |       |
       |       +---- WRITE_ACKNOWLEDGEMENTS
       |
       +---- SYSTEM_AUDIT

### 9.2 Main Tables

| Table | Purpose |
|---|---|
| `clusters` | Stores cluster configuration |
| `nodes` | Stores node identity and state |
| `messages` | Stores distributed messages |
| `message_deliveries` | Records delivery attempts |
| `processed_messages` | Enforces message idempotency |
| `heartbeat_events` | Maintains heartbeat history |
| `node_state_events` | Audits state transitions |
| `distributed_records` | Stores versioned data |
| `record_replicas` | Tracks replica placement |
| `write_operations` | Tracks consistency requirements |
| `write_acknowledgements` | Records replica acknowledgements |
| `system_audit` | Stores operational events |

### 9.3 Integrity Enforcement

The database uses:

- Primary keys for entity identity.
- Foreign keys for relationships.
- Unique constraints for duplicate prevention.
- Check constraints for valid values.
- Enumerated types for controlled states.
- Triggers for node-state auditing.
- Functions for message and write operations.
- Transactions for atomic database changes.

The `processed_messages` table uses a composite primary key to prevent duplicate processing records for the same node and message.

### 9.4 Transactional Write Processing

The `write_replicated_record` function:

1. Validates the requested key and value.
2. Retrieves cluster configuration.
3. Determines the effective replication factor.
4. Calculates the acknowledgement requirement.
5. Checks available nodes.
6. Creates a write-operation record.
7. Creates a versioned data record.
8. Records replica placement.
9. Records acknowledgements.
10. Determines the final operation state.

PostgreSQL transaction handling ensures that database modifications within a successful transaction are committed together.

The function represents logical replica placement inside one PostgreSQL database. It does not transmit data to independent PostgreSQL servers.

The database version is also a simplified per-key versioning demonstration. A production implementation should serialize concurrent writes to the same key, for example through a dedicated key-version table with row-level locking.

## 10. Distributed Systems and Concurrency

Concurrency occurs when multiple operations execute during overlapping periods.

Examples include:

- Two nodes updating the same customer record.
- Multiple messages being delivered simultaneously.
- A heartbeat arriving during failure detection.
- A replica recovering during a write.
- Multiple clients requesting the same resource.

Concurrency creates challenges involving:

- Race conditions.
- Lost updates.
- Duplicate processing.
- Deadlocks.
- Stale reads.
- Conflicting writes.

The in-memory implementations provide limited synchronization. They do not implement a complete distributed locking protocol.

Production systems generally require explicit concurrency-control mechanisms.

## 11. Important Distributed Systems Principles

### 11.1 CAP Theorem

The CAP theorem concerns three properties:

| Property | Meaning |
|---|---|
| Consistency | Every successful read observes a value consistent with the selected consistency model |
| Availability | Every request to a non-failing node receives a response |
| Partition tolerance | The system continues operating despite network partitions |

During a network partition, a distributed system cannot guarantee both strong consistency and full availability for all operations.

A system must define how it behaves when nodes cannot communicate.

### 11.2 Fault Tolerance

Fault tolerance is the ability to continue providing specified services despite component failures.

Common mechanisms include:

- Replication.
- Redundant infrastructure.
- Automatic failover.
- Message retries.
- Durable queues.
- Health monitoring.
- Recovery procedures.
- Backup and restoration.

### 11.3 Scalability

Scalability describes how system capacity changes as resources increase.

Two common approaches are:

| Approach | Description |
|---|---|
| Vertical scaling | Increase resources on an existing machine |
| Horizontal scaling | Add more machines or nodes |

Horizontal scaling requires suitable load distribution, communication, storage, and coordination mechanisms.

### 11.4 Load Balancing

A load balancer distributes incoming requests across available nodes.

Common strategies include:

- Round robin.
- Weighted round robin.
- Least connections.
- Consistent hashing.
- Latency-aware routing.

The implementations use deterministic hashing for replica placement, not a complete request load-balancing algorithm.

### 11.5 Consensus

Consensus enables distributed participants to agree on a value or sequence of decisions.

Examples of consensus-based algorithms include:

- Raft.
- Paxos.

Consensus is used for operations such as leader election and replicated state-machine coordination.

The examples in these files do not implement Raft or Paxos.

A majority acknowledgement in the simplified storage implementation must not be confused with a consensus protocol.

## 12. Failure Scenarios and Handling

| Scenario | Expected behavior |
|---|---|
| Unknown destination | Message enters dead-letter handling |
| Failed destination | Message is retried |
| Retry limit exceeded | Message is marked failed |
| Duplicate message | Previously processed identifier is detected |
| Missing replica | Write may fail according to consistency level |
| Stale replica | Repair copies the latest available version |
| Delayed heartbeat | Node becomes suspected |
| Node recovery | Node returns to active state |
| Invalid payload | Validation rejects the message |
| Missing record | Read returns no value |

## 13. Performance Considerations

### 13.1 Message Processing

For \(M\) messages, processing all messages requires approximately:

\[
O(M)
\]

The queue operations use efficient insertion and removal.

The implementations process bounded batches to prevent repeated retry operations from creating unbounded processing loops.

### 13.2 Replica Selection

The examples sort nodes using deterministic hashes.

For \(N\) nodes, sorting requires approximately:

\[
O(N \log N)
\]

A consistent-hashing ring or indexed placement structure can reduce the work required when the cluster becomes large.

### 13.3 Storage Retrieval

The in-memory implementations use hash-based dictionaries and maps.

Average key lookup is approximately:

\[
O(1)
\]

The PostgreSQL implementation creates indexes on frequently accessed columns, particularly:

- Cluster membership.
- Node state.
- Heartbeat timestamps.
- Message delivery state.
- Record versions.
- Replica placement.

Indexes improve retrieval performance but introduce additional storage and write overhead.

### 13.4 Network Overhead

Replication increases network communication because a write must be propagated to multiple nodes.

For a replication factor of three, a successful replicated write generally involves three replica operations.

Actual network cost depends on payload size, topology, acknowledgement policy, and transport protocol.

## 14. Security Considerations

Distributed communication introduces security risks beyond those present in a single-process application.

Important controls include:

| Control | Purpose |
|---|---|
| TLS | Encrypts communication |
| Mutual TLS | Authenticates both communicating endpoints |
| Authentication | Establishes node and client identity |
| Authorization | Restricts operations by role |
| Network segmentation | Limits unnecessary connectivity |
| Input validation | Rejects malformed requests |
| Message signing | Helps verify message authenticity |
| Audit logging | Records sensitive operations |
| Secret management | Protects credentials and cryptographic keys |
| Rate limiting | Limits excessive requests |
| Replay protection | Prevents unauthorized message reuse |

The source implementations validate message structures and sizes but do not provide production network authentication, encryption, or authorization.

A production system must also protect message brokers, database credentials, service endpoints, and internal administrative operations.

## 15. Limitations of the Implementations

These programs are educational simulations rather than production distributed platforms.

| Capability | Implemented | Production limitation |
|---|---|---|
| Node registration | Yes | No dynamic membership protocol |
| Message queues | Yes | In-memory queues are not durable |
| Retry handling | Yes | Simplified retry scheduling |
| Idempotency | Yes | External side effects need transactional coordination |
| Heartbeat monitoring | Yes | Simplified timeout detection |
| Replication | Yes | Simplified replica placement |
| Versioning | Yes | No full conflict-resolution protocol |
| Consistency levels | Yes | No consensus-based linearizability |
| Recovery | Yes | No persistent state restoration |
| Database integrity | Yes | Logical replicas share one database |
| Encryption | No | Requires secure transport and key management |
| Authentication | No | Requires identity and access controls |
| Network partition handling | Partial | No complete partition-management protocol |

The implementations also assume a relatively small cluster and use simplified node membership.

They do not provide distributed leader election, durable consensus logs, transactional distributed commits, or automatic failover orchestration.

## 16. Execution Requirements

| Deliverable | Runtime |
|---|---|
| Python | Python 3.10 or later |
| JavaScript | Node.js 18 or later |
| C++17 | C++ compiler supporting C++17 |
| Java | Java 17 |
| PostgreSQL | PostgreSQL 15 or later |

The implementations use standard language libraries and avoid third-party programming dependencies.

The Python, JavaScript, C++, and Java examples execute their own demonstration scenarios and validation checks.

The PostgreSQL script creates the schema, tables, indexes, functions, triggers, sample data, and reporting queries within a transaction.

## 17. Key Terminology

| Term | Definition |
|---|---|
| Distributed system | Multiple independent computing participants coordinating through communication |
| Node | An individual participant in a distributed system |
| Cluster | A collection of cooperating nodes |
| Message broker | A component that manages asynchronous message distribution |
| Heartbeat | Periodic signal indicating node responsiveness |
| Failure detector | Mechanism that identifies potentially unavailable nodes |
| Network partition | Loss of communication between groups of nodes |
| Replication | Maintaining multiple copies of data |
| Replication factor | Number of intended data copies |
| Quorum | Majority or configured subset of participants required for an operation |
| Consistency | Rules governing the visibility and ordering of data |
| Idempotency | Property that repeated execution does not create additional effects |
| Dead-letter queue | Storage for messages that exceed delivery limits |
| Fault tolerance | Ability to continue operating despite component failures |
| Recovery | Process of restoring an unavailable participant |
| Consensus | Agreement among distributed participants |
| Horizontal scaling | Increasing capacity by adding nodes |
| Load balancing | Distributing requests across available resources |
| Eventual consistency | Replicas converge when updates stop and communication is restored |
| Stale replica | A replica containing an older version of data |

## 18. Relationship Between the Implemented Mechanisms

The central workflow connects communication, failure handling, and replicated storage.

A client operation first enters the distributed communication layer. The broker manages message delivery and retries. The destination processes the message using idempotency controls.

The failure detector independently evaluates node availability.

The storage layer distributes records across replicas and applies acknowledgement requirements. When a node becomes available again, replica repair attempts to synchronize its data.

These mechanisms serve different purposes:

| Mechanism | Primary responsibility |
|---|---|
| Communication | Transfer information |
| Message delivery | Manage transmission attempts |
| Idempotency | Prevent duplicate processing |
| Failure detection | Identify potentially unavailable nodes |
| Replication | Maintain redundant data copies |
| Consistency evaluation | Determine acknowledgement requirements |
| Recovery | Restore node participation |
| Replica repair | Synchronize outdated copies |

Together, these mechanisms form the foundation of a distributed computing environment in which independent components cooperate despite communication delays, partial failures, and inconsistent local state.

# Fault Tolerance: Replication, Redundancy, Failure Detection, and Recovery

## 1. Technical Scope

Fault tolerance is the ability of a computing system to continue providing an acceptable level of service when individual components fail.

A fault-tolerant architecture assumes that hardware, software, communication links, storage systems, and individual services can become unavailable independently.

The implementations model a distributed service consisting of multiple nodes that maintain replicated application data.

The principal engineering objectives are:

- Maintain service availability during individual node failures.
- Preserve committed data.
- Detect failures and distinguish suspected failures from confirmed failures.
- Restore failed nodes without introducing inconsistent state.
- Prevent duplicate execution of distributed operations.
- Control the conditions under which replicas can participate in reads and writes.
- Recover service operation after primary-node failure.

## 2. Fundamental Concepts

### Fault, Error, and Failure

These terms describe different stages of system malfunction.

| Term | Meaning | Example |
|---|---|---|
| Fault | Underlying defect or abnormal condition | Storage hardware malfunction |
| Error | Incorrect internal system state | Corrupted in-memory record |
| Failure | Observable inability to provide expected service | Database unavailable |
| Recovery | Restoration of acceptable operation | Replica rebuilt from a healthy node |

A fault does not necessarily cause an immediate service failure. Redundancy and fault detection can prevent an individual component fault from becoming a system-wide failure.

### Fault Tolerance and High Availability

Fault tolerance emphasizes continued correct operation despite failures.

High availability emphasizes minimizing service downtime.

They are related but not identical. A system can provide high availability while temporarily losing some functionality or consistency. Strong fault tolerance requires explicit treatment of data integrity, failure isolation, and recovery.

### Replication

Replication maintains multiple copies of data across independent nodes.

The implementations use a primary-replica architecture.

- Primary: Coordinates writes and maintains the authoritative sequence.
- Replica: Maintains a copy of the primary's committed data.
- Replication log: Records ordered operations.
- Replication acknowledgement: Records successful application of an operation by a node.
- Replication lag: Difference between the latest committed sequence and a replica's applied sequence.

A replication factor of three means that the cluster maintains three participating nodes.

Replication provides redundancy, but the number of copies alone does not guarantee durability. The acknowledgement policy, storage durability, failure independence, and recovery process determine the actual protection.

### Redundancy

Redundancy introduces alternative components so that a single failure does not necessarily interrupt service.

The implementations represent redundancy through multiple nodes.

Redundancy can exist at several levels:

| Level | Example |
|---|---|
| Hardware | Multiple storage devices |
| Network | Multiple communication paths |
| Compute | Multiple application servers |
| Storage | Multiple database replicas |
| Geographic | Replicas in separate availability zones |
| Service | Multiple instances of the same service |

Independent failure domains are important. Three replicas located on the same physical server do not provide the same protection as three replicas distributed across independent infrastructure.

## 3. Replication Strategies

### Synchronous Replication

In synchronous replication, a write is acknowledged only after the required participating replicas have applied the operation.

The Python, C++, Java, and SQL implementations model this through a write quorum.

For example:

| Node | Result |
|---|---|
| Primary | Acknowledged |
| Replica 1 | Acknowledged |
| Replica 2 | Failed |

With a write quorum of two, the operation can proceed.

Advantages:

- Reduced risk of acknowledged writes being lost during a single replica failure.
- Replicas can maintain closely synchronized state.
- Easier consistency validation.

Limitations:

- Increased write latency.
- Reduced write availability when insufficient nodes are reachable.
- Dependence on the durability of acknowledgement participants.

The in-memory implementations model acknowledgement and application, not durable disk commits. The PostgreSQL implementation uses database transactions for persistence.

### Asynchronous Replication

In asynchronous replication, the primary acknowledges a write before every replica has applied it.

The JavaScript and Python implementations maintain pending replication operations.

Advantages:

- Lower write latency.
- Reduced dependency on immediate replica availability.
- Better tolerance of temporary communication delays.

Limitations:

- Replicas can return stale data.
- A primary failure can cause acknowledged operations to be lost if they were not durably replicated.
- Recovery requires identifying and reconciling missing operations.

### Comparison

| Property | Synchronous | Asynchronous |
|---|---|---|
| Write acknowledgement | After required replication | After primary application |
| Replication lag | Usually minimal | Possible |
| Write latency | Higher | Lower |
| Stale replica reads | Less likely | Possible |
| Data-loss exposure | Depends on durable quorum | Higher before replication |
| Network dependency | Higher | Lower |

### Replication Factor and Quorum

For a cluster containing \(N\) replicas:

- \(W\): Required write acknowledgements.
- \(R\): Required read acknowledgements.
- \(N\): Total replicas.

A common quorum condition is:

\[
W+R>N
\]

This ensures that read and write quorums intersect, assuming the quorum protocol and replica membership remain consistent.

For example:

\[
N=3,\quad W=2,\quad R=2
\]

The write and read quorum sizes overlap.

This relationship alone does not guarantee linearizability. Version selection, concurrent writes, leader ownership, and failure handling must also be correctly implemented.

## 4. Failure Detection

Failure detection identifies nodes that may no longer be functioning correctly.

### Heartbeats

A heartbeat is a periodic signal indicating that a node is responsive.

Each node maintains a last-heartbeat timestamp.

The failure detector compares the elapsed time with a configured timeout:

\[
\text{Elapsed Time}
=
\text{Current Time}
-
\text{Last Heartbeat}
\]

A node is suspected when:

\[
\text{Elapsed Time} >
\text{Heartbeat Timeout}
\]

The implementations distinguish the following states:

| State | Meaning |
|---|---|
| HEALTHY | Node is available |
| SUSPECTED | Heartbeat timeout indicates possible failure |
| FAILED | Node is treated as unavailable |
| RECOVERING | Node is undergoing restoration |

A timeout does not prove that a node has permanently failed. Network congestion, temporary disconnection, scheduling delays, and process pauses can also prevent heartbeat delivery.

### Failure Detection Mechanisms

| Mechanism | Purpose |
|---|---|
| Heartbeat monitoring | Detect missing responses |
| Timeout detection | Identify unresponsive nodes |
| Health probes | Verify service functionality |
| Replication monitoring | Detect lagging replicas |
| Failure counters | Track repeated incidents |
| Audit logging | Preserve failure history |

A production implementation should use monotonic clocks for elapsed-time calculations and avoid depending exclusively on synchronized wall clocks.

## 5. Recovery and Failover

Recovery restores a failed component to an operational state.

### Snapshot-Based Recovery

A snapshot represents a consistent copy of the source node's state.

The recovery workflow is:

1. Identify an unhealthy target.
2. Find a healthy recovery source.
3. Obtain a consistent snapshot.
4. Restore application data.
5. Restore operation identifiers and replication history.
6. Synchronize the replication sequence.
7. Verify consistency.
8. Return the target to service.

The Python, JavaScript, C++, and Java implementations use snapshot copying.

The PostgreSQL implementation restores replicated records from a healthy source within a database transaction.

### Log-Based Recovery

Log-based recovery reconstructs state by replaying operations in sequence.

For a replica whose last applied sequence is 10, recovery can replay subsequent operations:

\[
11,12,13,\ldots,n
\]

Sequence validation prevents operations from being applied out of order.

Log replay can reduce recovery transfer costs when the replica is only slightly behind.

### Primary Failover

Failover transfers the primary role to another eligible replica.

The required conditions include:

- Candidate node is healthy.
- Candidate has the required committed state.
- Candidate is not behind the authoritative sequence.
- Previous primary cannot continue accepting conflicting writes.
- Cluster membership and leader ownership are updated consistently.

The implementations demonstrate synchronized replica promotion.

A production distributed system also requires leader fencing, leases, or consensus-based election to prevent split-brain operation.

### Split-Brain Failure

Split brain occurs when two nodes independently believe that they are authorized to act as primary.

Possible consequences include:

- Conflicting writes.
- Divergent replication histories.
- Lost updates.
- Inconsistent reads.
- Difficult recovery and reconciliation.

A production architecture must enforce a single authoritative leader through a suitable consensus or fencing mechanism.

## 6. Python Implementation

The Python file models repository-independent distributed service behavior.

### Main Components

| Component | Responsibility |
|---|---|
| `Node` | Stores node state and replicated records |
| `LogEntry` | Represents an ordered operation |
| `ClusterConfig` | Defines replication settings |
| `FaultTolerantCluster` | Coordinates cluster operations |
| `NodeRole` | Distinguishes primary and replica |
| `NodeState` | Represents operational state |
| `ReplicationMode` | Selects replication strategy |

### Important Mechanisms

**Dataclasses**

The `Node`, `LogEntry`, and `ClusterConfig` classes represent structured domain objects.

**Dictionaries and sets**

Node dictionaries store records. Sets track processed operation identifiers.

**Idempotency**

An operation identifier prevents duplicate application of the same transaction.

**Consistency validation**

The cluster checks whether participating synchronous replicas have matching sequence numbers.

**Atomic checkpointing**

The checkpoint is written to a temporary file before replacement of the destination.

**Failure injection**

The `fail_node()` method simulates an unavailable component.

**Recovery**

The `recover_node()` method restores a node from the most up-to-date available source.

### Execution

Run:

`python fault_tolerance.py`

The script executes assertions before running its demonstration scenario.

It creates a three-node cluster, performs writes, introduces a failure, restores the failed replica, promotes a synchronized replica, and saves a checkpoint.

## 7. JavaScript Implementation

The JavaScript file emphasizes event-driven behavior and asynchronous operations.

### Main Components

| Component | Responsibility |
|---|---|
| `ClusterNode` | Maintains node data and sequence |
| `DistributedCluster` | Coordinates distributed operations |
| `CircuitBreaker` | Controls repeated failed operations |
| `EventEmitter` | Publishes cluster events |
| `FaultToleranceError` | Represents operational errors |

### Event-Driven Architecture

The cluster emits events for:

- Committed writes.
- Node failures.
- Suspected failures.
- Completed replication.
- Recovery.
- Primary promotion.

Consumers can subscribe to these events for monitoring and operational reporting.

### Promises and Serialization

The asynchronous methods return promises.

The `serialized()` method prevents concurrent writes from interleaving inside one JavaScript process.

This is a local coordination mechanism, not distributed consensus.

Multiple application processes still require a shared transactional coordinator or consensus protocol.

### Circuit Breaker

The circuit breaker uses three states:

| State | Behavior |
|---|---|
| CLOSED | Requests are permitted |
| OPEN | Requests are rejected |
| HALF_OPEN | A limited recovery attempt is permitted |

The implementation tracks consecutive failures and uses a reset interval.

### Execution

Run:

`node fault_tolerance.js`

The implementation uses Node.js standard-library modules and requires no npm dependencies.

## 8. C++17 Implementation

The C++ implementation emphasizes explicit domain modeling, state management, and merge-eligibility evaluation.

### Main Components

| Component | Responsibility |
|---|---|
| `RepositoryNode` | Represents an individual cluster node |
| `RepositoryGovernanceEngine` | Controls cluster operations |
| `LogEntry` | Represents ordered replication data |
| `ReviewPolicy` | Defines operational eligibility conditions |
| `PullRequest` | Represents a proposed repository change |
| `EligibilityResult` | Records merge blockers |

### Engineering Decisions

**STL containers**

- `vector` stores nodes and ordered operations.
- `map` stores key-value data and branch references.
- `set` tracks processed operation identifiers.
- `shared_ptr` manages node ownership.

**Exceptions**

Invalid state transitions, unavailable nodes, quorum failures, and replication inconsistencies raise explicit exceptions.

**Transaction rollback**

Synchronous writes capture the previous node state before applying an operation.

If an operation fails, participating nodes are restored to their previous state.

**Merge eligibility**

The governance engine evaluates:

- Draft status.
- Pull Request closure.
- Merge conflicts.
- Required approvals.
- Required status checks.
- Unresolved conversations.
- Replication synchronization.

The governance example illustrates how repository-level controls can depend on the health of a supporting distributed service.

### Execution

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic fault_tolerance.cpp -o fault_tolerance`

Run:

`./fault_tolerance`

The program runs validation scenarios before printing the cluster report.

## 9. Java 17 Implementation

The Java implementation uses an enterprise-oriented service architecture.

### Main Components

| Component | Responsibility |
|---|---|
| `RepositoryNode` | Node state and data |
| `ReplicationCluster` | Replication coordination |
| `RecoveryService` | Recovery orchestration |
| `ServicePolicy` | Cluster configuration |
| `AuditEvent` | Operational audit record |
| `MergeEligibilityService` | Policy evaluation |
| `ApprovalPolicy` | Approval and check requirements |

### Records and Immutable Data

Java records represent immutable configuration and event structures.

`NodeSnapshot` captures a consistent logical representation of a node.

Collections are copied when snapshots are constructed to prevent external modification of the stored collection structure.

### Service Separation

Replication and recovery are separate responsibilities.

The `ReplicationCluster` coordinates operations, while `RecoveryService` handles restoration.

This separation makes it easier to test failure recovery independently from normal write processing.

### Health Evaluation

The cluster distinguishes:

- HEALTHY: Required nodes are available and no replication backlog exists.
- DEGRADED: Some required capacity is unavailable or replication is pending.
- UNAVAILABLE: No healthy nodes remain.

The `MergeEligibilityService` demonstrates policy-driven decisions using cluster health and synchronization state.

### Execution

Compile:

`javac FaultToleranceEnterprise.java`

Run:

`java FaultToleranceEnterprise`

The program uses Java 17 and standard-library features.

## 10. PostgreSQL Implementation

The PostgreSQL script provides a relational model for persistent fault-tolerance management.

### Database Structure

| Table | Purpose |
|---|---|
| `service_config` | Replication and quorum policies |
| `cluster_nodes` | Node identity, state, and role |
| `replication_log` | Ordered operations |
| `replication_acknowledgements` | Replica acknowledgements |
| `replicated_data` | Per-node replicated records |
| `failure_events` | Detected failure history |
| `recovery_jobs` | Recovery execution records |
| `audit_events` | Operational event history |

### Integrity Constraints

The schema uses:

- Primary keys for record identity.
- Foreign keys for relationships.
- Unique constraints for node and operation identity.
- Check constraints for valid sequence numbers and quorum values.
- Partial indexes for active primary nodes and unresolved failures.

### Stored Functions and Procedures

| Database mechanism | Purpose |
|---|---|
| `get_service_health()` | Calculates cluster health |
| `evaluate_write_quorum()` | Checks write availability |
| `record_replication_write()` | Records a replicated operation |
| `detect_failed_nodes()` | Identifies heartbeat timeouts |
| `promote_replica()` | Promotes an eligible replica |
| `recover_node()` | Restores a failed replica |

### Triggers

The node-state trigger records operational changes.

The sequence-validation trigger prevents unauthorized sequence regression outside recovery.

### Views

`cluster_health_report` summarizes service availability.

`replication_lag_report` identifies lagging nodes.

`recovery_summary` aggregates recovery attempts and outcomes.

### Transactions

Database transactions ensure that related updates are committed together.

For example, a synchronous replication operation records the log entry, acknowledgements, replicated records, and node sequence updates in one transaction.

If a required condition fails, the transaction can be rolled back.

The service configuration row is locked during sequence allocation to serialize operations for a service.

### Execution

Run the script using PostgreSQL:

`psql -U postgres -d postgres -f fault_tolerance.sql`

The script creates the `fault_tolerance` schema and its sample data.

It is designed for a fresh database where the schema does not already contain conflicting objects.

## 11. Failure Scenarios and Expected Behavior

| Scenario | Detection | Expected response |
|---|---|---|
| One replica fails | Heartbeat or health monitoring | Continue if the write quorum remains available |
| Primary fails | Health monitoring | Elect an eligible synchronized replica |
| Replica becomes stale | Sequence comparison | Prevent stale reads when a minimum sequence is required |
| Replication message is repeated | Operation identifier | Ignore duplicate application |
| Replication sequence is missing | Sequence validation | Reject out-of-order application |
| No write quorum exists | Quorum evaluation | Reject the write |
| Recovery source fails | Recovery validation | Abort recovery |
| Recovery is incomplete | Recovery state | Keep the target unavailable |
| Multiple primaries appear | Leader ownership checks | Reject conflicting ownership and apply fencing |
| All nodes fail | Cluster health evaluation | Mark the service unavailable |

## 12. Reliability and Performance Considerations

### Recovery Point Objective

Recovery Point Objective (RPO) specifies the maximum acceptable amount of data loss measured in time.

Asynchronous replication can have a non-zero RPO because some acknowledged operations may not yet exist on another durable replica.

Synchronous replication can reduce this exposure, provided acknowledgements represent durable commits.

### Recovery Time Objective

Recovery Time Objective (RTO) specifies the maximum acceptable time required to restore service.

Recovery time depends on:

- Failure detection timeout.
- Leader election duration.
- Snapshot size.
- Replication log length.
- Network throughput.
- Storage performance.
- Application validation.

### Snapshot Versus Log Replay

| Property | Snapshot | Log replay |
|---|---|---|
| Transfer | Complete state | Missing operations |
| Recovery cost | Depends on dataset size | Depends on missing log length |
| Implementation | Relatively simple | Requires ordered durable logs |
| Best use | Large recovery gaps | Small replication gaps |

### Write Performance

Synchronous replication adds acknowledgement latency.

Asynchronous replication can reduce the write-response time but requires careful treatment of pending operations.

The implementations use in-memory collections for clarity. Large production systems require bounded replication queues, persistent logs, batching, backpressure, and monitoring.

### Read Performance

Replica reads can distribute query load.

A replica must satisfy the requested consistency requirement before it is selected.

A read that does not enforce an appropriate sequence or version requirement can return stale data.

## 13. Security and Operational Controls

Fault tolerance must not weaken security.

Important controls include:

- Authenticate every node.
- Encrypt communication between replicas.
- Authorize primary promotion.
- Restrict recovery operations.
- Protect snapshots and backups.
- Validate operation identifiers.
- Maintain tamper-resistant audit records.
- Prevent unauthorized sequence manipulation.
- Apply least-privilege database permissions.
- Separate monitoring permissions from administrative permissions.
- Protect leader-election and fencing mechanisms.

Database recovery and promotion procedures should be executable only by authorized operational roles.

Sensitive application records should be encrypted at rest and in transit.

Audit logs should have controlled retention and access policies.

## 14. Important Limitations

The implementations are executable educational models, not production consensus systems.

Their limitations are deliberate and must be understood.

1. The Python, JavaScript, C++, and Java examples simulate replication within a single process.
2. Their in-memory state does not survive process termination.
3. The JavaScript mutex does not coordinate independent processes.
4. The examples do not implement Raft, Paxos, or another consensus algorithm.
5. Replica promotion does not independently provide distributed leader fencing.
6. Heartbeat timeouts cannot distinguish every network partition from a failed process.
7. The synchronous simulations model replica application but do not guarantee physical disk durability.
8. The PostgreSQL implementation uses a database transaction as its persistence boundary, but it does not implement distributed consensus.
9. The PostgreSQL recovery procedure copies records from a healthy source and assumes that the source represents the authoritative state.
10. Production deployments need replication membership management, backup verification, disaster-recovery testing, and operational monitoring.

These distinctions matter because replication, redundancy, failure detection, and recovery solve different parts of the reliability problem.

## 15. Cross-Language Implementation Comparison

| Dimension | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Main perspective | Simulation | Event-driven coordination | Governance engine | Enterprise services | Persistent relational model |
| Replication | Primary-replica | Promise-based queue | Explicit node state | Service-based | Stored procedures |
| Failure detection | Timeout model | Event-driven monitoring | State inspection | Heartbeat monitoring | SQL procedure |
| Recovery | Snapshot | Snapshot | State restoration | Recovery service | Transactional copy |
| Idempotency | Set | Set | Set | Set | Unique constraint |
| Consistency | Sequence validation | Sequence validation | Sequence validation | Sequence validation | Sequence constraints |
| Auditing | Event list | EventEmitter | Execution output | Audit records | Audit table |

## 16. Integrated Architecture

The overall architecture can be represented as:

    Distributed Application
             |
             v
       Primary Node
             |
       Replication Log
             |
       +-----+-----+
       |           |
       v           v
    Replica 1   Replica 2
       |           |
       +-----+-----+
             |
       Health Monitoring
             |
       Failure Detection
             |
       Recovery Controller
             |
       Snapshot / Log Replay
             |
       Consistency Verification
             |
       Replica Promotion
             |
       Service Restoration

The architecture separates normal operation from failure management.

Replication and redundancy maintain alternative copies of service state. Failure detection identifies unavailable components. Recovery restores their operational state. Consistency validation protects against introducing stale or incomplete data into the active cluster.

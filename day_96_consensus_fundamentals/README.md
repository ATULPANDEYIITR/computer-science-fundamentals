# Consensus Fundamentals: Distributed Coordination and Leader Election

## 1. Distributed Consensus

Distributed consensus is the process through which multiple independent computing nodes agree on a common value, decision, or sequence of operations.

Each node maintains its own local state. Nodes communicate through messages, exchange information, and coordinate decisions despite communication delays, unavailable machines, and network partitions.

A consensus protocol must address three fundamental properties:

| Property | Meaning |
|---|---|
| Agreement | Correct nodes do not commit conflicting decisions |
| Validity | A committed decision must originate from an acceptable proposal |
| Termination | The protocol should eventually reach a decision when its assumptions permit progress |

These properties describe the correctness of a consensus protocol. They do not guarantee progress under every possible network failure.

### Distributed system challenges

- Network messages can be delayed, lost, duplicated, or reordered.
- Nodes can crash and subsequently restart.
- Network partitions can isolate groups of nodes.
- Different nodes can observe different information temporarily.
- A leader can become unavailable while other nodes remain operational.
- Independent clocks cannot be assumed to provide a globally consistent ordering.

A distributed system therefore needs explicit coordination rules rather than relying on the assumption that all machines observe identical information.

## 2. Consensus Models and Protocol Families

Consensus algorithms use different mechanisms to establish agreement.

| Protocol | Coordination mechanism | Principal characteristic |
|---|---|---|
| Paxos | Proposal numbers and quorum acceptance | Safety through intersecting quorums |
| Multi-Paxos | Repeated Paxos decisions with a stable proposer | Efficient repeated decisions |
| Raft | Leader election, replicated logs, and terms | Understandable separation of protocol responsibilities |
| Viewstamped Replication | Primary-based replicated state | View changes and replicated operations |
| Byzantine Fault Tolerance | Agreement among potentially malicious participants | Handles specified Byzantine failures |

The Python, JavaScript, C++17, Java, and PostgreSQL implementations use a simplified Raft-inspired model.

They demonstrate leader election, voting, majority replication, and commit decisions. They are educational simulations, not complete implementations of the production Raft protocol.

## 3. Leader Election

Leader election selects one node to coordinate a distributed cluster.

The elected leader normally manages the ordering of client operations, replication requests, and commit decisions.

Other nodes operate as followers and participate in voting and replication.

### Node roles

| Role | Responsibility |
|---|---|
| Follower | Receives coordination messages and votes in elections |
| Candidate | Requests votes during an election |
| Leader | Coordinates replicated operations |

A node can change roles as the cluster evolves.

### Election procedure

1. A follower determines that its leader is unavailable or that an election should begin.
2. It increments its current term.
3. It becomes a candidate.
4. It votes for itself.
5. It requests votes from other nodes.
6. Each eligible voter evaluates the candidate.
7. The candidate becomes leader if it obtains a majority.
8. If the required majority is not achieved, the election fails.

A candidate must not receive multiple votes from the same node in one term.

### Terms

A term is a monotonically increasing logical generation number.

Terms help distinguish current leadership from previous leadership.

For example:

| Election | Term | Result |
|---|---:|---|
| First election | 1 | Node A elected |
| Second election | 2 | Node B elected |
| Third election | 3 | Node C elected |

A node receiving a message from a higher term must update its term and abandon outdated leadership or candidacy.

Terms are logical ordering information, not wall-clock timestamps.

### Log freshness

A voting node should not elect a candidate whose log is less up to date than its own.

The implementations compare:

1. The term of the last log entry.
2. The index of the last log entry when the terms are equal.

This prevents an outdated candidate from gaining leadership merely because it requested votes.

## 4. Majority Quorum

A quorum is the minimum number of participating nodes required to authorize a distributed decision.

For a cluster with `N` members:

`Quorum = floor(N / 2) + 1`

| Cluster members | Required quorum | Maximum unavailable nodes while retaining quorum |
|---:|---:|---:|
| 3 | 2 | 1 |
| 4 | 3 | 1 |
| 5 | 3 | 2 |
| 6 | 4 | 2 |
| 7 | 4 | 3 |
| 9 | 5 | 4 |

A majority ensures that any two majorities in the same fixed membership configuration intersect.

This intersection is important because it prevents two independent majorities from making conflicting decisions under the protocol's safety assumptions.

### Example

Consider five nodes:

`N1, N2, N3, N4, N5`

The required quorum is three.

If N4 and N5 become unavailable, N1, N2, and N3 can still make progress.

If another node becomes unavailable, only two nodes remain available.

The cluster cannot authorize a new majority-based operation.

This is an intentional safety restriction, not an implementation error.

## 5. Distributed Coordination

Distributed coordination manages how independent nodes perform related operations in a consistent order.

Typical applications include:

- Distributed databases.
- Financial transaction processing.
- Distributed configuration management.
- Container orchestration.
- Distributed locks and coordination services.
- Replicated storage systems.
- Cluster membership management.
- Service discovery.
- Distributed workflow execution.

A leader-based coordination model establishes an ordering authority while retaining multiple copies of the relevant information.

### Coordination lifecycle

Client request  
→ Leader validation  
→ Log entry creation  
→ Follower replication  
→ Replication acknowledgements  
→ Majority verification  
→ Commit decision  
→ State-machine application

Each stage has a different responsibility.

A successful local write is not automatically a successful distributed operation.

## 6. Replicated Logs

A replicated log is an ordered sequence of operations maintained by multiple nodes.

Each entry contains:

- Log index.
- Term.
- Command.
- Operation identity where applicable.
- Replication and commitment information.

Example:

| Index | Term | Command | Status |
|---:|---:|---|---|
| 1 | 1 | inventory=500 | Committed |
| 2 | 1 | payment=verified | Committed |
| 3 | 2 | order=processed | Proposed |

The index establishes ordering within the log.

The term identifies the leadership generation associated with an entry.

The command represents an operation that can be applied to the state machine.

### Proposed versus committed entries

A proposed entry has been accepted locally by the leader but has not necessarily achieved the required replication quorum.

A committed entry has satisfied the protocol's commitment conditions.

These states must remain distinct.

An unsuccessful replication attempt must not be treated as a successful distributed transaction.

### State-machine replication

A state machine applies committed operations in the same order.

For example:

| Operation | Resulting state |
|---|---|
| `balance=5000` | Balance becomes 5000 |
| `payment=approved` | Payment becomes approved |
| `inventory=100` | Inventory becomes 100 |

The deterministic state-machine model helps participating nodes reach equivalent application states.

Real systems require more sophisticated command semantics, transactional execution, recovery, and application-level validation.

## 7. Network Partitions and Failure Handling

A network partition occurs when communication between groups of nodes becomes unavailable.

Consider:

`Group A: N1, N2, N3`

`Group B: N4, N5`

With five configured members, the required quorum remains three.

Group A can continue majority-based operations.

Group B cannot independently commit new entries.

### Failure categories

| Failure | Expected response |
|---|---|
| Leader crash | Elect another leader |
| Follower crash | Continue if quorum remains |
| Network partition | Restrict operations to a group with quorum |
| Delayed message | Reject obsolete protocol information |
| Duplicate vote | Enforce one vote per voter per term |
| Stale candidate | Reject an outdated election request |
| Insufficient replication | Reject commitment |
| Higher term received | Revoke outdated leadership |

### Safety and availability

Consensus protocols make tradeoffs when communication is interrupted.

A system that requires agreement must not allow isolated groups to commit conflicting decisions.

The educational implementations therefore reject operations when they cannot establish a majority.

The simulations do not implement every failure detector, recovery mechanism, or timing rule required by production consensus protocols.

## 8. Python Implementation

The Python implementation models a deterministic cluster using object-oriented state management.

### Main components

| Component | Responsibility |
|---|---|
| `Node` | Maintains node-specific consensus state |
| `LogEntry` | Represents an immutable replicated operation |
| `NodeRole` | Defines follower, candidate, and leader roles |
| `Cluster` | Coordinates elections and replication |
| `ConsensusError` | Represents general protocol failures |
| `ElectionError` | Represents election failures |
| `ReplicationError` | Represents replication failures |

### Important mechanisms

The `elect_leader()` method increments the candidate's term, requests votes, and checks majority authorization.

The `request_vote()` method checks term freshness, previous voting decisions, and log freshness.

The `append_command()` method creates a log entry and requests replication.

The `replicate_to_follower()` method verifies the preceding log entry and handles conflicting uncommitted suffixes.

The `apply_committed_entries()` method updates the application state only after commitment.

### Validation scenarios

The automated assertions test:

- Successful leader election.
- Majority voting.
- Log replication.
- State-machine updates.
- Single-vote restrictions.
- Operation with two unavailable nodes.
- Rejection when quorum is unavailable.
- Leader replacement.
- Empty command rejection.

The implementation uses dictionaries, sets, dataclasses, enums, and exceptions to represent distributed protocol state.

## 9. JavaScript Implementation

The JavaScript implementation emphasizes event-driven communication and asynchronous operations.

### Main components

| Component | Responsibility |
|---|---|
| `MessageBus` | Simulates communication and partitions |
| `DistributedNode` | Maintains individual node state |
| `ConsensusCluster` | Coordinates the cluster |
| `EventEmitter` | Delivers protocol and audit events |
| `ConsensusError` | Base protocol error |
| `QuorumError` | Insufficient replication |
| `ElectionError` | Failed election |
| `ProtocolError` | Invalid protocol operation |

### Event-driven architecture

The message bus separates communication from node-specific processing.

Nodes receive messages through event listeners.

Asynchronous delivery allows operations to experience simulated network delays.

The implementation uses:

- `Map` for node and state-machine storage.
- `Set` for voting and acknowledgement membership.
- `Promise.all()` for concurrent message delivery.
- `EventEmitter` for message and vote events.
- `crypto.randomUUID()` for operation identification.

### Engineering perspective

Unlike the deterministic Python implementation, this version demonstrates asynchronous message delivery.

Network partitions are represented by blocked communication between node pairs.

A message that cannot reach its destination does not contribute an acknowledgement.

The simulation provides an event audit that records important coordination activities.

## 10. C++17 Consensus Engine

The C++ implementation focuses on an explicit governance engine for cluster membership, elections, replication, and commitment.

### Domain structures

| Structure | Purpose |
|---|---|
| `Node` | Represents an individual cluster participant |
| `LogEntry` | Stores a replicated operation |
| `Role` | Defines node responsibilities |
| `ConsensusEngine` | Controls protocol execution |

### Design decisions

The cluster uses `std::map` for predictable node lookup.

`std::set` prevents duplicate voting and acknowledgement identities.

`std::optional` represents the possibility that no leader exists.

The engine checks matching log prefixes before replacing conflicting uncommitted entries.

Committed history cannot be overwritten.

Exceptions distinguish quorum failures from general consensus errors.

### Complexity

For a cluster of `N` nodes:

| Operation | Approximate complexity |
|---|---|
| Node lookup using ordered map | O(log N) |
| Quorum calculation | O(1) |
| Election vote collection | O(N) |
| Majority verification | O(1) |
| Replication across followers | O(N + L) |
| State-machine update | O(log S) with an ordered map |

Here, `L` is the number of log entries examined during replication and `S` is the number of state-machine keys.

The implementation favors clarity and deterministic behavior rather than optimizing for high-throughput distributed communication.

## 11. Java 17 Enterprise Model

The Java implementation separates domain entities, policies, and coordination services.

### Domain types

- `Node` represents a cluster participant.
- `LogEntry` represents an immutable operation.
- `ElectionResult` represents the outcome of an election.
- `OperationResult` represents the result of a coordinated operation.
- `AuditEvent` records important actions.
- `NodeRole` represents participant responsibilities.
- `OperationStatus` represents operation progress.

Java records provide immutable data-transfer structures.

The `ElectionPolicy` interface separates voting rules from cluster coordination.

`StandardElectionPolicy` implements term and log-freshness validation.

`QuorumPolicy` centralizes majority calculations.

`DistributedCluster` provides the main application service.

### Enterprise considerations

The service maintains explicit operational states and validates transitions.

Operation identifiers provide unique references for auditing.

Audit events record election and replication decisions.

Immutable results prevent callers from changing returned acknowledgement collections.

The state snapshot is exposed as an immutable map.

The design separates policy evaluation from execution, making the model easier to test and extend.

## 12. PostgreSQL Data Model

The SQL implementation models consensus metadata using relational integrity constraints.

### Main relationships

| Table | Responsibility |
|---|---|
| `clusters` | Cluster registration |
| `nodes` | Membership and node state |
| `elections` | Election records |
| `votes` | Individual voting decisions |
| `leader_history` | Historical leadership |
| `log_entries` | Proposed and committed operations |
| `replication_acknowledgements` | Replication confirmations |
| `state_machine` | Applied application state |
| `coordination_operations` | Operation lifecycle |
| `consensus_audit` | Coordination audit trail |

### Database relationships

Cluster  
→ Nodes  
→ Elections  
→ Votes  
→ Leader history

Cluster  
→ Log entries  
→ Replication acknowledgements  
→ Coordination operations  
→ State machine

### Integrity mechanisms

Primary keys identify records.

Foreign keys enforce relationships between cluster members, elections, logs, and acknowledgements.

Unique constraints prevent duplicate membership names, repeated votes, and duplicate node acknowledgements.

Check constraints validate terms, indices, and operation states.

Partial indexes restrict each cluster to one active leader-history record.

The voting procedure locks the election and voter records before processing a decision.

The commit procedure verifies quorum before changing the entry's status.

### Reporting mechanisms

The SQL implementation provides:

- Cluster membership reports.
- Election reports.
- Replication reports.
- State-machine retrieval.
- Audit history.
- Aggregation of committed and proposed entries.
- CTE-based commit eligibility evaluation.

### Database limitations

A relational database cannot independently establish distributed consensus merely by storing votes and acknowledgements.

The database records and validates protocol decisions supplied by an application-level coordination service.

A production system also requires authenticated participants, secure communication, appropriate transaction isolation, reliable message delivery, and carefully designed concurrency controls.

The SQL script is an educational metadata and workflow model, not a substitute for a complete distributed consensus protocol.

## 13. Consensus Safety Rules

The implementations demonstrate several important safety rules.

| Rule | Purpose |
|---|---|
| One vote per term | Prevents conflicting voting decisions |
| Increasing terms | Distinguishes leadership generations |
| Log freshness validation | Prevents outdated candidates from being elected |
| Majority voting | Establishes election authorization |
| Majority replication | Establishes commitment authorization in the simplified model |
| Ordered log entries | Maintains operation ordering |
| Committed-entry protection | Prevents modification of established history |
| Higher-term recognition | Invalidates outdated leadership |

These rules work together.

No single mechanism independently provides complete distributed consensus.

## 14. Production Engineering Considerations

The implementations deliberately simplify several production requirements.

| Area | Educational model | Production consideration |
|---|---|---|
| Communication | Simulated messages | Authenticated network protocols |
| Elections | Explicit method invocation | Timeouts and randomized election delays |
| Heartbeats | Simplified coordination | Periodic heartbeat and failure detection |
| Log replication | Simplified prefix matching | Full AppendEntries handling and retry |
| Commitment | Majority acknowledgement | Raft current-term commitment restrictions |
| Membership | Fixed cluster membership | Joint consensus or another safe reconfiguration mechanism |
| Persistence | In-memory state | Durable write-ahead logs |
| Recovery | Availability restoration | Crash recovery and log reconciliation |
| Security | Input validation | Authentication, authorization, TLS, and audit integrity |
| State machine | Key-value updates | Deterministic transactional application |
| Concurrency | Controlled simulation | Atomic transitions and concurrency-safe state |

A production Raft implementation must also handle election timeouts, heartbeat processing, snapshot installation, log compaction, persistent term and vote information, leader completeness, and safe membership changes.

### Security considerations

Distributed coordination systems must protect both communication and decision authority.

Important controls include:

- Authenticate every participating node.
- Encrypt communication between cluster members.
- Validate protocol message terms and identities.
- Prevent unauthorized membership changes.
- Restrict access to administrative operations.
- Persist election and commitment information reliably.
- Maintain tamper-resistant audit records.
- Protect application commands against malformed input.
- Prevent replay of obsolete messages.
- Apply least-privilege database permissions.

## 15. Comparative Implementation Matrix

| Capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Node modeling | Dataclass | Class | Struct | Class | Table |
| Leader election | Yes | Yes | Yes | Yes | Procedure and function |
| Term management | Yes | Yes | Yes | Yes | Yes |
| Vote validation | Yes | Yes | Yes | Policy object | Procedure |
| Quorum evaluation | Yes | Yes | Yes | Policy class | Function |
| Log replication | Yes | Yes | Yes | Yes | Relational records |
| Commit processing | Yes | Yes | Yes | Yes | Transactional procedure |
| State-machine application | Yes | Yes | Yes | Yes | Table and procedure |
| Event handling | Logging | EventEmitter | Event log | Audit events | Audit table |
| Network simulation | Availability | Message bus | Availability | Availability | Node status |
| Automated validation | Assertions | Runtime tests | Test method | Validation service | SQL queries |

## 16. Practical Interpretation

Consensus is not simply the selection of a leader.

Leader election establishes coordination authority. Voting establishes election decisions. Quorum rules establish the minimum participation required for progress. Replication distributes operations across nodes. Commitment establishes which operations can be treated as agreed. State-machine application converts committed operations into application state.

These mechanisms have related but distinct responsibilities:

- **Leader election** determines which node coordinates operations.
- **Distributed voting** determines whether a candidate receives sufficient support.
- **Quorum** establishes the required participation threshold.
- **Log replication** distributes ordered operations.
- **Commitment** establishes that an operation satisfies the protocol's decision conditions.
- **State-machine replication** applies committed operations consistently.

A distributed system is reliable only when these responsibilities are implemented with appropriate safety, persistence, communication, and recovery guarantees.

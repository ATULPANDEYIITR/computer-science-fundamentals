# Distributed System Architecture

## 1. Architecture and System Model

Distributed system architecture describes how independent computing components communicate, coordinate, share resources, and execute operations across multiple networked machines.

Unlike a centralized application, a distributed system does not depend on one computing process to perform every operation. Processing, storage, communication, and application responsibilities can be distributed across different nodes.

A node is an independently identifiable computing participant. It may represent a client, application server, peer, microservice, database, or message broker.

A distributed application generally consists of the following elements:

- Computing nodes and network endpoints.
- Communication protocols and message formats.
- Service discovery and request routing.
- Distributed data storage and replication.
- Failure detection and recovery.
- Coordination and consistency mechanisms.
- Monitoring, security, and operational governance.

### Fundamental architecture

    Client Applications
           |
           v
    Application Gateway
           |
           v
    Service Discovery
           |
           +----------------------+
           |                      |
           v                      v
    Inventory Service       Payment Service
           |                      |
           v                      v
    Inventory Database      Transaction Database
           |
           v
    Replication Layer
           |
           v
    Distributed Storage

    Message Broker
           |
           +------ Notification Service
           |
           +------ Analytics Service
           |
           +------ Monitoring Service

This architecture separates application responsibilities while allowing components to communicate through defined interfaces.

## 2. Client-Server Architecture

### Definition

Client-server architecture divides an application into two primary roles.

**Client:** Initiates requests and consumes services.

**Server:** Receives requests, executes operations, and returns responses.

The client does not need direct access to the server's internal implementation. It communicates through an agreed interface.

### Communication workflow

    Client
      |
      | Request
      v
    Server
      |
      | Authentication
      v
    Request Validation
      |
      | Processing
      v
    Database / Business Logic
      |
      | Response
      v
    Client

### Implemented mechanisms

The Python implementation uses an `ApplicationServer` class to manage request handlers. The `Client` class communicates through the server's public request interface.

The JavaScript implementation models asynchronous request processing using Promises.

The Java implementation separates request handling through the `RequestHandler` interface.

The PostgreSQL implementation records requests in `distributed_requests`, including:

- Client identity.
- Requested service.
- Endpoint.
- Idempotency key.
- Request status.
- Response code.
- Processing latency.

### Characteristics

| Characteristic | Description |
|---|---|
| Control | Primarily server-managed |
| Communication | Request-response |
| State | May be maintained by the server |
| Scaling | Horizontal or vertical |
| Failure | Server failure may interrupt dependent clients |
| Security | Centralized authentication and authorization are practical |

### Advantages

- Clear separation of responsibilities.
- Centralized access control.
- Easier application monitoring.
- Consistent business logic.
- Straightforward client integration.

### Limitations

- A single server can become a bottleneck.
- Server failure can interrupt service.
- Network latency affects request-response operations.
- Horizontal scaling requires load balancing and state management.

Multiple server instances can reduce the impact of individual server failures.

## 3. Peer-to-Peer Architecture

### Definition

Peer-to-peer architecture allows network participants to communicate directly without requiring every interaction to pass through a centralized application server.

Each peer can act as both a service consumer and a service provider.

Peers may exchange information, replicate records, participate in resource sharing, and maintain network membership.

### Network structure

    Peer A -------- Peer B
       |               |
       |               |
       |               |
    Peer C -------- Peer D

A peer network may use different topologies:

| Topology | Structure | Main characteristic |
|---|---|---|
| Full mesh | Every peer connects to every other peer | High connectivity |
| Partial mesh | Selected peers maintain connections | Reduced network overhead |
| Structured | Peers follow a routing or identifier scheme | Efficient resource discovery |
| Unstructured | Peers connect without strict identifier organization | Flexible membership |

### Implemented mechanisms

The Python `PeerNode` class maintains:

- Peer membership.
- Local data.
- Sequence numbers.
- Direct replication.
- Peer disconnection.

The JavaScript `PeerNetwork` uses an event-driven network abstraction and message identifiers to reject duplicate deliveries.

The C++ implementation maintains an adjacency list using STL sets and unordered maps.

The Java implementation models individual peer objects and direct communication.

The PostgreSQL implementation uses `peer_connections` to represent network membership.

### Replication

When a peer publishes an update, connected participants receive the new value.

For example:

    Peer A:
    inventory:item-101 = quantity 150

             |
             v
    Replication Message

             |
       +-----+-----+
       |           |
       v           v
    Peer B       Peer C

    Both peers store the received value.

The implementations demonstrate direct-neighbor replication rather than a complete production gossip protocol.

### Advantages

- Reduced dependence on centralized infrastructure.
- Distributed resource ownership.
- Potentially improved fault tolerance.
- Direct communication between participants.
- Horizontal growth through additional peers.

### Limitations

- Peer discovery can become complicated.
- Membership changes affect routing.
- Replication may create conflicting versions.
- Security and participant authentication require careful design.
- Network partitions can prevent synchronization.

A peer network requires mechanisms for authentication, membership validation, message integrity, conflict resolution, and recovery.

## 4. Microservices Architecture

### Definition

Microservices architecture structures an application as independently deployable services organized around specific business capabilities.

Each service owns a defined responsibility and exposes an interface for communication.

For example, an enterprise order-processing application may contain:

| Service | Responsibility |
|---|---|
| Order Service | Order creation and lifecycle |
| Inventory Service | Stock availability |
| Payment Service | Transaction processing |
| Notification Service | Customer communication |
| Authentication Service | Identity verification |
| Reporting Service | Operational analytics |

### Architecture

    Web Application
          |
          v
    API Gateway
          |
          v
    Service Registry
          |
          +----------------+
          |                |
          v                v
    Order Service     Inventory Service
          |
          v
    Payment Service
          |
          v
    Event Broker
          |
          +------------------+
          |                  |
          v                  v
    Notification         Analytics

### Service independence

Each microservice should have:

- A defined business responsibility.
- A stable communication contract.
- Independent deployment capability.
- Explicit failure behavior.
- Appropriate resource limits.
- Independently managed operational monitoring.

Microservices should not be treated as ordinary functions separated into different processes without a clear architectural boundary.

Network communication introduces latency, serialization overhead, partial failure, and additional security requirements.

### Service discovery

Service discovery identifies available instances of a logical service.

For example:

    inventory-service
        |
        +---- inventory-01
        |
        +---- inventory-02
        |
        +---- inventory-03

The Python `ServiceRegistry` stores service instances and uses round-robin selection.

The JavaScript implementation uses a `Map` and maintains independent routing indices.

The C++ implementation separates service registration from load-balancing decisions.

The Java implementation uses concurrent collections and atomic counters.

The PostgreSQL `service_instances` table stores service-to-node relationships.

### Load balancing

Load balancing distributes requests among available instances.

Common strategies include:

| Strategy | Mechanism |
|---|---|
| Round robin | Selects instances sequentially |
| Least connections | Selects the instance with fewer active connections |
| Weighted round robin | Assigns requests according to capacity weights |
| Least response time | Considers observed response latency |
| Consistent hashing | Maps a key to a stable node |

The implementations demonstrate round-robin and load-aware routing.

A production load balancer must also consider instance health, capacity, request priority, geographic location, and failure domains.

### Circuit breakers

A circuit breaker prevents repeated calls to a dependency that is experiencing failures.

It has three states.

**Closed:** Requests are permitted. Failures are counted.

**Open:** Requests are rejected temporarily.

**Half-open:** A limited trial request determines whether the dependency has recovered.

    CLOSED
       |
       | Failure threshold reached
       v
     OPEN
       |
       | Recovery timeout
       v
   HALF-OPEN
       |
       +------ Success ------> CLOSED
       |
       +------ Failure ------> OPEN

The Python, JavaScript, C++, and Java implementations provide circuit breaker state management.

The PostgreSQL implementation persists breaker status, failure counts, thresholds, and recovery timing.

A production implementation should use concurrency-safe state transitions and bounded recovery probes.

### Retry and timeout policies

Retries can improve reliability when failures are temporary.

Exponential backoff increases the interval between attempts:

\[
t_n = \min(t_{\max},t_0 \times 2^n)
\]

Random jitter reduces the possibility of many clients retrying simultaneously.

Retries should not be applied indiscriminately. Retrying non-idempotent operations can produce duplicate transactions.

Timeouts limit the amount of time a caller waits for a dependency.

A practical service contract should define:

- Connection timeout.
- Request timeout.
- Retry limit.
- Backoff interval.
- Idempotency behavior.
- Failure response.
- Cancellation behavior.

## 5. Event-Driven Distributed Components

### Definition

Event-driven architecture allows components to communicate through events representing meaningful changes in system state.

A producer publishes an event without requiring direct knowledge of every consumer.

Consumers subscribe to relevant event types and process them independently.

### Communication model

    Order Service
         |
         | order.created
         v
    Message Broker
         |
         +----------------+
         |                |
         v                v
    Notification      Analytics
       Service          Service

### Event terminology

| Term | Meaning |
|---|---|
| Producer | Creates an event |
| Consumer | Processes an event |
| Event | Immutable record of something that occurred |
| Broker | Routes and distributes messages |
| Subscription | Defines which events a consumer receives |
| Dead-letter queue | Stores messages that cannot be processed successfully |
| Correlation ID | Connects related operations |
| Delivery attempt | One attempt to deliver an event |

### Implemented mechanisms

The Python `EventBus` provides subscription and publication with dead-letter tracking.

The JavaScript `DistributedEventBus` uses Node.js `EventEmitter` and `Promise.allSettled` to handle independent consumer outcomes.

The Java implementation defines immutable event records and consumer functions.

The PostgreSQL schema separates event creation from consumer delivery using `distributed_events` and `event_deliveries`.

### Delivery guarantees

Distributed messaging systems commonly provide different delivery semantics.

**At-most-once:** A message is delivered zero or one time. Duplicate processing is avoided at the expense of possible message loss.

**At-least-once:** A message is retried until delivery succeeds or retry limits are reached. Consumers must tolerate duplicates.

**Effectively-once business processing:** Duplicate delivery is controlled through durable idempotency records and transactional business operations.

Exactly-once processing across independent services cannot be assumed merely because a messaging platform advertises exactly-once delivery. Business-level guarantees require careful coordination between message acknowledgement and state changes.

## 6. Distributed Data Management

### Replication

Replication maintains copies of data across multiple nodes.

    Primary Database
          |
          | Data Update
          v
    Replication Layer
          |
          +----------------+
          |                |
          v                v
    Replica 01         Replica 02

Replication can improve:

- Read availability.
- Geographic access.
- Recovery after node failure.
- Workload distribution.
- Data redundancy.

### Strong consistency

Strong consistency aims to ensure that reads observe committed updates according to the system's consistency contract.

Achieving it across distributed nodes generally requires coordination, acknowledgements, and a suitable consensus or transaction protocol.

### Eventual consistency

Eventual consistency allows replicas to temporarily contain different values.

Provided updates stop and communication resumes, replicas should converge according to the conflict-resolution rules.

The Python and C++ implementations use version numbers to reject stale updates.

The Java implementation uses immutable `VersionedValue` records.

The PostgreSQL schema records:

- Object identity.
- Object version.
- Primary node.
- Consistency model.
- Replication status.
- Replication timestamps.

### Version control

A monotonically increasing version provides a simple mechanism for rejecting older updates.

For example:

| Replica | Version | Value |
|---|---:|---|
| Primary | 3 | ACTIVE |
| Replica A | 2 | PENDING |
| Replica B | 3 | ACTIVE |

An incoming version 2 update must not overwrite version 3.

Simple numeric versions do not fully resolve concurrent writes from independent nodes. Production systems may require logical clocks, hybrid logical clocks, vector clocks, conflict-free replicated data types, or consensus-based coordination.

## 7. Consistent Hashing

Consistent hashing distributes keys across a set of nodes using a hash ring.

Both node identifiers and data keys are mapped to positions on the ring.

A key is assigned to the next node clockwise from its position.

    Hash Ring

          Node A
             |
       +-----+-----+
       |           |
    Node D       Node B
       |           |
       +-----+-----+
             |
          Node C

When a node joins or leaves, only a subset of key assignments normally changes.

Virtual nodes improve distribution by allowing one physical node to occupy multiple positions on the ring.

The Python and JavaScript implementations use SHA-256 to calculate hash positions and binary search to find the destination.

For \(N\) virtual node positions:

- Hash lookup: \(O(\log N)\).
- Node insertion: \(O(N \log N)\) in the provided sorted-list implementation.
- Node removal: \(O(N)\).

Consistent hashing reduces unnecessary reassignment but does not itself provide replication, durability, or failure recovery.

## 8. Distributed Dependency Management

Microservices frequently depend on other services.

For example:

    Checkout
       |
       +------ Inventory
       |
       +------ Payment
       |
       +------ Notification

Dependency relationships influence:

- Deployment order.
- Service availability.
- Request latency.
- Failure propagation.
- Recovery procedures.

Circular dependencies create problematic service relationships.

The C++ and Java implementations use directed dependency graphs and depth-first search to detect cycles.

The PostgreSQL implementation uses a recursive common table expression to validate new dependency relationships.

A production dependency model should also distinguish synchronous dependencies, asynchronous event subscriptions, optional dependencies, and critical dependencies.

## 9. Failure Management and Fault Tolerance

Distributed systems must assume that failures can occur independently.

A network connection may fail while the remote server remains operational. A server may respond slowly without being completely unavailable. A database replica may fall behind its primary.

### Important failure categories

| Failure | Example | Response |
|---|---|---|
| Node failure | Application process stops | Failover |
| Network failure | Connection interruption | Retry with limits |
| Timeout | Dependency responds too slowly | Timeout and fallback |
| Overload | Requests exceed capacity | Backpressure |
| Duplicate message | Repeated event delivery | Idempotency |
| Stale replica | Old data version | Version validation |
| Service dependency failure | Payment unavailable | Circuit breaker |
| Split brain | Multiple nodes act as primary | Leadership and consensus controls |

### Idempotency

An idempotent operation produces the same intended business result when the same request is processed repeatedly.

For example, a payment request should not charge a customer twice because a network timeout caused the client to retry.

The JavaScript implementation uses an in-memory idempotency store and shares in-flight Promises for duplicate request keys.

The PostgreSQL implementation enforces uniqueness of idempotency keys within a cluster.

Production idempotency records should be durable, scoped correctly, and retained according to business and regulatory requirements.

### Backpressure

Backpressure prevents a fast producer from overwhelming a slower consumer.

Common techniques include:

- Bounded queues.
- Request admission control.
- Rate limiting.
- Consumer concurrency limits.
- Load shedding.
- Queue depth monitoring.

The C++ and Java models enforce capacity-based admission for selected operations.

## 10. PostgreSQL Relational Architecture

The SQL implementation models the distributed environment as a relational system.

### Entity relationships

    Organizations
         |
         v
       Clusters
         |
         +----------------------+
         |                      |
         v                      v
       Nodes                 Services
         |                      |
         |                 Service Instances
         |                      |
         +----------+-----------+
                    |
                    v
            Distributed Requests
                    |
                    v
             Request Processing

    Services
       |
       v
    Dependencies

    Nodes
       |
       +------ Peer Connections
       |
       +------ Health History
       |
       +------ Replication Records

    Distributed Events
       |
       v
    Event Deliveries

### Important tables

| Table | Responsibility |
|---|---|
| `organizations` | Organizational ownership |
| `clusters` | Logical distributed environments |
| `nodes` | Infrastructure participants |
| `peer_connections` | Peer membership |
| `services` | Logical application services |
| `service_instances` | Deployable service instances |
| `service_dependencies` | Inter-service relationships |
| `distributed_requests` | Request lifecycle |
| `circuit_breakers` | Failure-control state |
| `distributed_events` | Published events |
| `event_deliveries` | Consumer delivery tracking |
| `data_objects` | Versioned distributed objects |
| `replication_records` | Replica synchronization |
| `node_health_history` | Infrastructure monitoring |

### Integrity mechanisms

Primary keys provide record identity.

Foreign keys maintain relationships between distributed entities.

Unique constraints prevent duplicate service instances and duplicate delivery records.

Check constraints enforce valid capacities, versions, request sizes, and utilization inputs.

Triggers validate service-node compatibility, enforce increasing data versions, and reject dependency cycles.

Indexes accelerate frequent filtering and joining operations.

The SQL routing function uses row-level locks and `SKIP LOCKED` to reduce contention when multiple workers select service instances concurrently.

The request-completion procedure updates request state and releases allocated capacity in a transaction.

## 11. Implementation Comparison

The five implementations provide different perspectives on the same distributed architecture.

| Implementation | Primary engineering focus |
|---|---|
| Python | Architecture simulation and domain behavior |
| JavaScript | Asynchronous communication and event-driven execution |
| C++17 | Infrastructure modeling, routing, and resource governance |
| Java 17 | Enterprise service contracts and concurrent state management |
| PostgreSQL | Persistence, relational integrity, routing, and reporting |

### Python design

The Python script emphasizes readability and modular architecture.

Dataclasses represent messages and responses. Enums define node and circuit states. Dictionaries manage service discovery and peer membership.

The `ConsistentHashRing` demonstrates key placement, while the `CircuitBreaker` demonstrates dependency protection.

### JavaScript design

The JavaScript implementation emphasizes asynchronous behavior.

Promises, `async` functions, `EventEmitter`, Maps, and Sets support event processing and service communication.

Timeouts and retries are implemented with Node.js standard-library functionality.

The idempotency store demonstrates how concurrent duplicate requests can share an in-flight operation.

### C++17 design

The C++ implementation emphasizes explicit infrastructure state and routing decisions.

STL containers represent the node registry, peer graph, and replication state.

The dependency graph detects circular relationships through depth-first search.

The load balancer evaluates node availability and capacity before accepting a request.

### Java 17 design

The Java implementation emphasizes enterprise domain modeling.

Records represent immutable requests, events, and versioned values.

Interfaces define request-processing and microservice contracts.

Concurrent collections and atomic counters support shared infrastructure state.

The service registry provides instance discovery and round-robin routing.

### PostgreSQL design

The PostgreSQL implementation emphasizes durable state and database-enforced integrity.

Relational constraints prevent inconsistent relationships. Triggers enforce additional business rules. Functions implement service discovery and request routing. Procedures coordinate request completion.

Views provide operational reporting without requiring repeated application-side aggregation.

## 12. Security Considerations

Distributed infrastructure increases the number of network endpoints and trust boundaries.

Important controls include:

**Authentication:** Verify the identity of clients, services, and peers.

**Authorization:** Restrict operations according to service identity and permissions.

**Transport security:** Use TLS for network communication and authenticated service connections.

**Input validation:** Validate request formats, sizes, identifiers, and values before processing.

**Secret management:** Store credentials in protected secret-management systems rather than application source files.

**Network segmentation:** Limit communication between infrastructure zones.

**Audit logging:** Record security-relevant operations and administrative changes.

**Message integrity:** Authenticate event producers and validate message contents.

**Database security:** Use least-privilege roles, parameterized queries, and protected database connections.

**Availability protection:** Apply rate limits, request-size restrictions, and overload controls.

The demonstration programs simulate architecture behavior. They do not implement production authentication, TLS termination, durable message brokers, consensus, or distributed authorization.

## 13. Performance and Scalability

Distributed architecture does not automatically guarantee improved performance.

Communication between independent components introduces network latency and serialization costs.

Performance depends on the number of network hops, service boundaries, database access patterns, replication strategy, workload distribution, and failure-recovery behavior.

Important operational measurements include:

| Metric | Purpose |
|---|---|
| Throughput | Requests processed per second |
| Average latency | Typical request duration |
| P95 latency | Experience of slower requests |
| Error rate | Proportion of unsuccessful operations |
| CPU utilization | Processing demand |
| Memory utilization | Resource consumption |
| Queue depth | Backlog and consumer pressure |
| Replication lag | Delay between primary and replicas |
| Availability | Proportion of time a service is operational |
| Recovery time | Duration required to restore service |

### Complexity considerations

| Mechanism | Main complexity |
|---|---|
| Hash-map service lookup | Average \(O(1)\) |
| Round-robin selection | \(O(1)\) |
| Peer membership lookup | Average \(O(1)\) |
| Peer adjacency lookup | \(O(1)\) average |
| Consistent hash lookup | \(O(\log N)\) |
| Dependency cycle detection | \(O(V+E)\) |
| Database indexed lookup | Typically \(O(\log N)\) for B-tree indexes |

Here, \(V\) represents graph vertices, \(E\) represents graph edges, and \(N\) represents the relevant collection size.

## 14. Limitations of the Demonstrations

The implementations are educational architecture models rather than complete production distributed platforms.

| Area | Demonstrated behavior | Production requirement |
|---|---|---|
| Client-server | Request-response | Network protocol and authentication |
| Peer-to-peer | Direct-neighbor replication | Secure membership and gossip |
| Microservices | Service discovery | Distributed registry and orchestration |
| Load balancing | Round-robin and capacity selection | Health-aware traffic management |
| Circuit breaker | Local failure state | Distributed metrics and recovery coordination |
| Event delivery | In-process publication | Durable broker and acknowledgements |
| Replication | Version-based updates | Consensus and conflict resolution |
| Idempotency | In-memory request deduplication | Durable transactional storage |
| Monitoring | Local health reporting | Centralized telemetry and alerting |
| Dependency management | Cycle detection | Runtime dependency governance |

The Python and JavaScript peer models replicate only to direct neighbors.

The C++ and Java replication models demonstrate immediate update propagation rather than a complete distributed consensus protocol.

The SQL implementation provides transactional database behavior, but its routing and replication functions do not replace a distributed database cluster.

The JavaScript in-memory idempotency mechanism is not safe across independent processes or restarts. A production deployment requires shared durable storage.

The C++ routing model is a synchronous simulation rather than a networked execution engine.

## 15. Practical Architecture Decisions

Architecture selection should be based on business requirements rather than architectural popularity.

| Requirement | Suitable architectural consideration |
|---|---|
| Centralized business processing | Client-server |
| Direct resource sharing | Peer-to-peer |
| Independent business capabilities | Microservices |
| Asynchronous integration | Event-driven architecture |
| High-volume key distribution | Consistent hashing |
| Multiple data copies | Replication |
| Failure isolation | Circuit breakers |
| Independent service scaling | Service discovery and load balancing |
| Transactional business consistency | Appropriate database transaction and coordination model |

A distributed application may combine several architectural patterns.

For example, an enterprise commerce platform may use client-server communication for its web interface, microservices for business operations, event-driven communication for notifications, and replicated databases for data availability.

The correct architecture depends on required consistency, availability, latency, security, operational complexity, and acceptable failure behavior.

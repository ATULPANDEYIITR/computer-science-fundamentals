# Internet Architecture: ISPs, Autonomous Systems, BGP, CDNs and DNS

## 1. Introduction

Internet architecture describes the interconnected systems, protocols, organizations and infrastructure that enable communication between networks around the world.

The Internet is not operated by one central organization. It consists of independently administered networks that exchange traffic through commercial agreements, technical protocols and standardized addressing systems.

Five important components are examined in this project:

1. Internet Service Providers (ISPs)
2. Autonomous Systems (AS)
3. Border Gateway Protocol (BGP)
4. Content Delivery Networks (CDNs)
5. Domain Name System (DNS)

The implementations model how these components cooperate when a client requests an Internet resource.

The central processing sequence is:

Client
  |
  v
Local ISP
  |
  v
DNS Resolution
  |
  v
Destination IP Address
  |
  v
BGP Route Selection
  |
  v
Interconnected Autonomous Systems
  |
  v
Content Delivery Network
  |
  v
Content Delivered to Client

DNS identifies the destination address, BGP determines the network path, and CDN infrastructure helps determine where content is delivered.

These mechanisms have different responsibilities and should not be treated as interchangeable.

## 2. Internet Service Providers

### 2.1 Definition

An Internet Service Provider is an organization that provides Internet connectivity to individuals, businesses, institutions or other networks.

An ISP can operate physical and logical infrastructure such as:

- Optical fibre networks.
- Broadband access networks.
- Mobile communication infrastructure.
- Internet gateways.
- Routers and switches.
- Network operations centres.
- Data transport infrastructure.
- Peering and transit connections.

An ISP connects customer networks to other networks through its own infrastructure and commercial relationships.

### 2.2 ISP classification

ISPs are commonly discussed using Tier 1, Tier 2 and Tier 3 classifications.

| Classification | Operational characteristics |
|---|---|
| Tier 1 | Global networks with broad reachability through settlement-free peering relationships |
| Tier 2 | Networks that use peering and purchase transit when required |
| Tier 3 | Primarily access-oriented networks that generally purchase upstream connectivity |

These classifications describe business and connectivity relationships rather than a mandatory Internet protocol hierarchy.

A Tier 1 designation is associated with the ability to reach the global Internet without purchasing IP transit from another provider.

### 2.3 ISP relationships

Three important commercial and routing relationships are:

**Customer-provider relationship**

One network purchases Internet transit from another network.

**Peer relationship**

Two networks exchange traffic between their respective networks, normally under a peering agreement.

**Transit relationship**

A provider offers reachability beyond its own network and directly connected customers.

The distinction is important because routing policies commonly depend on the relationship between neighboring autonomous systems.

### 2.4 Implementation

The Python implementation defines `ISP` and `InternetNetwork` classes.

The JavaScript implementation uses `AutonomousSystem` objects and relationship sets.

The C++ implementation represents the topology through `InternetTopology`.

The Java implementation separates network registration and connectivity management into `ISPService`.

The PostgreSQL implementation stores ISP relationships in `isp_relationships`.

A relationship is represented using two AS identifiers and a relationship type.

This approach supports relationship retrieval, network analysis and policy evaluation.

## 3. Autonomous Systems

### 3.1 Definition

An Autonomous System is a collection of IP networks and routers administered by one organization or under a common routing policy.

An AS presents a consistent routing policy to other autonomous systems.

Each publicly identifiable autonomous system uses an Autonomous System Number.

An ASN is a 32-bit identifier.

The valid numerical range represented in the implementations is 1 to 4,294,967,295.

Examples of organizations that may operate autonomous systems include:

- Telecommunications providers.
- Large Internet service providers.
- Cloud service providers.
- Universities.
- Content delivery providers.
- Large enterprise networks.

An autonomous system is a logical routing domain. It is not necessarily one physical network or one geographical location.

### 3.2 Autonomous system relationships

Consider the following example:

| ASN | Organization | Classification |
|---|---|---|
| AS100 | Global Transit Network | Tier 1 |
| AS200 | Regional Internet Provider | Tier 2 |
| AS300 | Local Broadband Provider | Tier 3 |
| AS400 | Content Network | Tier 2 |
| AS500 | Independent Peering Network | Tier 2 |

A simplified topology is:

AS300
  |
  | Customer-provider
  |
AS200
  |
  | Customer-provider
  |
AS100
  |
  | Customer-provider
  |
AS400

AS200 -------- AS500
       Peering

This topology illustrates how independently administered networks can exchange traffic.

### 3.3 ASN validation

An ASN must be valid before it can participate in the routing model.

The implementations reject:

- ASN zero.
- Values outside the supported 32-bit range.
- Duplicate autonomous system registrations.
- Self-connections.
- Relationships referencing unknown systems.

The database enforces ASN uniqueness through its primary key.

The application implementations validate the same domain constraints before accepting network objects.

### 3.4 Relationship representation

An ISP relationship can be represented as:

`AS_A -> AS_B -> Relationship`

For example:

`AS200 -> AS300 -> CUSTOMER`

This means AS300 is a customer of AS200.

The relationship is also reflected in the opposite direction as a provider relationship.

The distinction between the two directions is important when evaluating routing policy.

## 4. Border Gateway Protocol

### 4.1 Definition

Border Gateway Protocol is the routing protocol used to exchange network reachability information between autonomous systems.

BGP is the principal inter-domain routing protocol of the Internet.

The current widely deployed protocol is BGP-4, specified in RFC 4271.

BGP operates through relationships between BGP speakers that establish sessions and exchange routing information.

It is a path-vector protocol.

Rather than simply advertising a destination and a numerical distance, BGP advertises network prefixes together with attributes that influence route selection and policy.

### 4.2 BGP terminology

| Term | Meaning |
|---|---|
| Prefix | A network address and its prefix length |
| AS_PATH | Sequence of AS numbers through which a route has been advertised |
| NEXT_HOP | Address identifying the next routing hop |
| LOCAL_PREF | Attribute expressing preference within an autonomous system |
| MED | Multi-Exit Discriminator used to influence entry-point selection |
| Route advertisement | Communication of reachability information |
| Route withdrawal | Removal of previously advertised reachability |
| BGP peer | Another BGP speaker |
| Routing table | Collection of installed routing information |

### 4.3 Network prefixes

A network prefix identifies an address range.

For example:

`203.0.113.0/24`

This represents an IPv4 network with a 24-bit network prefix.

The example address ranges used throughout this project are reserved documentation ranges. They are not intended to represent publicly reachable production services.

### 4.4 AS_PATH

AS_PATH records autonomous systems through which a route has passed.

Example:

`AS300 -> AS200 -> AS100 -> AS400`

The path provides routing information and helps prevent certain routing loops.

A BGP router rejects an advertised route when its own ASN already appears in the received AS_PATH.

This mechanism is implemented in all four programming-language routing models.

The PostgreSQL implementation checks the path using a trigger.

### 4.5 BGP route selection

BGP route selection is more complex than simply choosing the shortest path.

Policies can include:

- Local preference.
- AS_PATH length.
- Origin type.
- MED.
- eBGP versus iBGP route characteristics.
- Next-hop reachability.
- Administrative and vendor-specific selection rules.

The programming implementations deliberately use a simplified deterministic policy:

1. Highest LOCAL_PREF.
2. Shortest AS_PATH.
3. Lowest MED.
4. Lowest next-hop ASN as a tie-breaker.

This is a teaching model rather than a complete implementation of the BGP decision process.

### 4.6 Longest-prefix matching

Longest-prefix matching is the process of choosing the most specific network prefix that contains a destination address.

Consider:

| Prefix | Specificity |
|---|---:|
| 203.0.113.0/24 | 24 bits |
| 203.0.113.0/25 | 25 bits |

For destination `203.0.113.10`, both prefixes match.

The `/25` prefix is more specific and is selected before comparing BGP path attributes between routes at that same prefix length.

This distinction is important because longest-prefix matching is a forwarding-table operation, whereas BGP path selection is a routing-information selection process.

The Python, JavaScript, C++17 and Java implementations explicitly separate these operations.

PostgreSQL uses CIDR containment and `masklen()` to demonstrate the same behavior.

### 4.7 Route advertisement and withdrawal

A route advertisement introduces reachability information.

A route withdrawal communicates that previously advertised reachability should no longer be used.

A withdrawal does not necessarily mean that the physical network has been destroyed. It means the relevant routing information is no longer valid for use.

The implementations support route withdrawal and reject requests to withdraw nonexistent routes.

The SQL function `withdraw_bgp_route()` records the withdrawal time and updates the route state.

### 4.8 Route propagation and routing policy

BGP route propagation is affected by commercial and administrative policy.

A common simplified valley-free model is:

- Customer routes may be exported to providers and peers.
- Provider and peer routes are normally exported to customers.
- Provider-to-provider and peer-to-provider transit is generally restricted.

Actual policies vary by operator and agreement.

The Python implementation includes a simplified relationship-aware exportability method.

The JavaScript and other implementations concentrate on route installation, path validation and route selection.

The project does not implement a complete distributed BGP control plane, route-reflection architecture or live BGP sessions.

### 4.9 BGP security

BGP is vulnerable to routing incidents such as:

- Accidental route leaks.
- Prefix hijacking.
- Incorrect route advertisements.
- Configuration mistakes.
- AS_PATH manipulation.
- Session attacks.
- Excessive route propagation.

Important operational protections include:

- Prefix filtering.
- Maximum-prefix limits.
- AS_PATH filtering.
- Route-policy validation.
- RPKI-based Route Origin Validation.
- BGP session authentication.
- Monitoring and alerting.

RPKI Route Origin Validation checks whether an origin ASN is authorized to originate a particular prefix according to validated ROA information.

It does not independently prove that the complete AS_PATH is authentic.

The supplied implementations demonstrate AS_PATH loop prevention but do not claim to implement RPKI or complete BGP security.

## 5. Domain Name System

### 5.1 Definition

The Domain Name System translates human-readable domain names into information required by network applications.

A user normally accesses a service using a domain name rather than memorizing its IP address.

For example:

`www.example.com`

DNS can resolve this name to an IPv4 or IPv6 address.

DNS is a distributed hierarchical database rather than one centralized directory.

### 5.2 DNS hierarchy

The DNS namespace has a hierarchical structure.

Root
  |
  v
Top-Level Domain
  |
  v
Second-Level Domain
  |
  v
Subdomain

Example:

`www.example.com`

| Component | Value |
|---|---|
| Root | `.` |
| Top-level domain | `com` |
| Second-level domain | `example.com` |
| Host or subdomain | `www` |
| Complete domain | `www.example.com` |

The root DNS system delegates responsibility to top-level domain servers.

Top-level domain servers provide referrals to the appropriate authoritative DNS infrastructure.

Authoritative nameservers provide the records for their zones.

### 5.3 DNS resolution process

A simplified recursive DNS resolution sequence is:

Client
  |
  v
Stub Resolver
  |
  v
Recursive Resolver
  |
  v
Root Nameserver
  |
  v
TLD Nameserver
  |
  v
Authoritative Nameserver
  |
  v
DNS Response
  |
  v
Client

A recursive resolver can cache responses and reuse them while their TTL remains valid.

The actual process can be shorter when a valid cached answer is available.

### 5.4 DNS record types

| Record | Purpose |
|---|---|
| A | Maps a hostname to an IPv4 address |
| AAAA | Maps a hostname to an IPv6 address |
| CNAME | Creates an alias to another domain name |
| NS | Identifies authoritative nameservers |
| MX | Specifies mail-exchange servers |
| TXT | Stores text-based DNS information |

A CNAME record cannot normally coexist with other data records at the same owner name.

The Python, JavaScript and Java implementations validate this restriction.

The PostgreSQL trigger also checks for conflicting records.

### 5.5 TTL and caching

TTL means Time to Live.

It specifies how long a DNS response may be cached.

For example:

`www.example.com -> 203.0.113.10`

TTL:

`300 seconds`

A resolver may reuse the cached response for the permitted period.

Caching reduces repeated DNS queries and improves response efficiency.

A shorter TTL allows changes to be observed more quickly after cached entries expire, but can increase DNS query volume.

The implementations use expiration timestamps to manage cached DNS responses.

### 5.6 CNAME resolution

A CNAME record identifies an alias.

Example:

`cdn.example.com -> www.example.com`

The resolver follows the alias until it finds the requested record type.

The implementations impose a maximum resolution depth and detect loops.

This protects the resolver against circular references and excessive alias chains.

### 5.7 DNS security

Important DNS threats include:

- DNS cache poisoning.
- DNS spoofing.
- Unauthorized zone changes.
- DNS tunnelling.
- DNS amplification attacks.
- Domain hijacking.
- Malicious DNS redirection.

DNSSEC provides authentication and integrity for DNS data through cryptographic signatures and a chain of trust.

DNSSEC does not encrypt DNS queries.

DNS over HTTPS and DNS over TLS protect DNS transport between a client and a resolver, but they serve a different purpose from DNSSEC.

The implementations model DNS record validation and caching. They do not implement DNSSEC signature verification, encrypted DNS transport or a complete authoritative DNS server.

## 6. Content Delivery Networks

### 6.1 Definition

A Content Delivery Network is a geographically distributed system of servers that delivers content to users from locations selected to improve performance and availability.

CDNs are used for:

- Images.
- Videos.
- Software downloads.
- Static website assets.
- Application resources.
- Frequently accessed files.
- Streaming media.

A CDN reduces dependence on a single origin server and can reduce the distance between users and delivered content.

### 6.2 CDN architecture

Origin Server
  |
  v
CDN Distribution System
  |
  +----------------+
  |                |
  v                v
Mumbai Edge    Singapore Edge
  |                |
  v                v
Local Users    Regional Users

Additional edge locations can serve other geographical regions.

### 6.3 Edge servers

An edge server is a content delivery node positioned closer to users or their access networks.

An edge node may provide:

- Cached content.
- TLS termination.
- Request forwarding.
- Compression.
- Load balancing.
- Traffic filtering.
- Origin communication.

The selection of an edge location may depend on latency, capacity, network conditions, routing and CDN policy.

### 6.4 CDN selection algorithm

The implementations use a simplified selection policy:

1. Exclude unavailable nodes.
2. Exclude nodes without sufficient available capacity.
3. Prefer a node in the requested region.
4. Prefer lower latency.
5. Use capacity as a tie-breaker.

The selection policy is deliberately transparent.

Real CDN systems may use more complex measurements, including:

- Network latency.
- Packet loss.
- Available bandwidth.
- Connection quality.
- Cache-hit ratio.
- Load distribution.
- Routing topology.
- Geographic and contractual restrictions.

### 6.5 Delivery-time estimation

The implementations use a simplified estimate:

Transfer Time = Content Size in Megabits / Bandwidth in Mbps

For a content object of 25 MB and a link capacity of 1,000 Mbps:

Content size in megabits:

25 × 8 = 200 Mb

Estimated transfer time:

200 / 1000 = 0.2 seconds

The model adds the configured edge latency to estimate total delivery time.

This is not a complete network performance calculation. It excludes TCP or QUIC behavior, congestion, retransmissions, protocol overhead, TLS negotiation and origin-fetch delays.

### 6.6 CDN resilience

A CDN node can become unavailable because of:

- Hardware failure.
- Network outages.
- Maintenance.
- Capacity exhaustion.
- Software errors.
- Regional connectivity problems.

The implementations support node availability changes and alternative-node selection.

The database maintains current node state and a separate health history.

## 7. Relationship Between DNS, BGP, ISPs and CDNs

These components cooperate but perform separate functions.

| Component | Primary responsibility |
|---|---|
| ISP | Provides network connectivity |
| Autonomous System | Defines an independently administered routing domain |
| BGP | Exchanges inter-domain reachability information |
| DNS | Resolves domain names into DNS records |
| CDN | Distributes content through geographically distributed infrastructure |

Consider a request for:

`www.example.com`

The sequence is:

1. The client connects through its local ISP.
2. The DNS resolver obtains the destination IP address.
3. The local network uses its routing information to forward packets.
4. BGP-derived routes provide inter-domain reachability.
5. Packets traverse interconnected networks.
6. The service may direct the client to an appropriate CDN edge.
7. The CDN edge delivers cached content or retrieves content from the origin.

A DNS response does not itself establish the complete network path.

Similarly, a BGP route does not determine the complete application-level content delivery policy.

A CDN does not replace the Internet routing system. It operates using the underlying network infrastructure.

## 8. Python Implementation

### 8.1 Architecture

The Python implementation uses dataclasses, enums, dictionaries, sets and object-oriented domain models.

The main components are:

| Class | Responsibility |
|---|---|
| `AutonomousSystem` | Represents an AS and its ASN |
| `ISP` | Stores ISP connectivity relationships |
| `InternetNetwork` | Manages the AS topology and routing tables |
| `BGPRoute` | Represents advertised route information |
| `DNSRecord` | Represents a DNS resource record |
| `DNSResolver` | Resolves records and manages TTL caching |
| `CDNNode` | Represents a delivery edge |
| `CDN` | Selects suitable CDN nodes |
| `InternetSimulator` | Coordinates DNS, BGP and CDN operations |

### 8.2 Important implementation decisions

The routing table uses a dictionary indexed by ASN.

This allows direct access to the routes maintained for an autonomous system.

BGP route selection uses a tuple-based comparison function.

The DNS resolver uses a dictionary for resource records and another dictionary for cached responses.

Cache entries contain an expiration timestamp.

The CDN maintains a list of edge nodes and filters candidates according to availability, region and bandwidth.

The integrated simulator executes the following operations:

DNS resolution -> BGP selection -> CDN selection -> Delivery estimation.

### 8.3 Edge cases

The implementation handles:

- Invalid ASN values.
- Duplicate AS registration.
- Invalid IP addresses.
- Missing DNS records.
- CNAME chains exceeding the permitted depth.
- AS_PATH loops.
- Missing BGP routes.
- Withdrawn routes.
- Unavailable CDN nodes.
- Insufficient CDN capacity.
- Invalid content sizes.

The implementation includes executable assertions for important validation conditions.

## 9. JavaScript Implementation

### 9.1 Event-driven architecture

The JavaScript implementation uses Node.js event-driven capabilities.

Its main components extend or use `EventEmitter`.

Important events include:

| Event | Meaning |
|---|---|
| `route:advertised` | A route has been installed |
| `route:withdrawn` | A route has been removed |
| `node:availability` | A CDN node changes availability |
| `request:completed` | An Internet request succeeds |
| `request:failed` | An Internet request fails |

### 9.2 Asynchronous DNS resolution

DNS resolution is represented through asynchronous functions.

The `resolve()` method returns a Promise.

This allows the request-processing service to use `await` while coordinating different network operations.

The implementation separates:

- DNS record storage.
- Cache expiration.
- Route selection.
- CDN node selection.
- Request metrics.

### 9.3 IPv4 prefix processing

The JavaScript implementation converts IPv4 addresses into unsigned 32-bit integers.

It then uses bitwise operations to perform CIDR matching.

This provides an explicit implementation of prefix matching without an external networking package.

The implementation intentionally supports IPv4 routing only.

### 9.4 Event-driven CDN failover

The CDN manager emits availability events when an edge node changes state.

The selection algorithm excludes unavailable nodes and chooses an alternative.

This models the control logic behind a simplified content delivery failover mechanism.

### 9.5 Operational metrics

The request service records:

- Total requests.
- Failed requests.
- Success rate.

These metrics demonstrate how application-level monitoring can be integrated into network services.

## 10. C++17 Implementation

### 10.1 Domain-oriented design

The C++ implementation emphasizes explicit domain modeling, validation and efficient data structures.

Its main components are:

| Component | Responsibility |
|---|---|
| `AutonomousSystem` | AS metadata |
| `InternetTopology` | ISP relationship graph |
| `Prefix` | CIDR representation and matching |
| `BGPRoute` | Route attributes and state |
| `BGPRouter` | Route installation, withdrawal and selection |
| `DNSResolver` | DNS records and cache |
| `CDNManager` | Edge registration and selection |
| `InternetRequestProcessor` | Request orchestration |

### 10.2 IPv4 processing

IPv4 addresses are converted into unsigned 32-bit integers.

Prefix masks are calculated using bitwise operations.

The `Prefix::contains()` method performs network membership tests.

This approach avoids unnecessary string comparisons during route evaluation.

### 10.3 Routing table design

The routing table uses a vector of route objects.

The selection algorithm first determines the longest matching prefix and then evaluates the BGP path attributes.

The `optional` type represents the possibility that no route exists.

This avoids returning an invalid route object when destination reachability is unavailable.

### 10.4 CDN processing

The CDN manager uses STL algorithms to:

- Filter unavailable nodes.
- Check capacity.
- Prefer regional locations.
- Sort candidate nodes by latency.
- Estimate delivery time.

The implementation uses exceptions for invalid operations and unavailable resources.

## 11. Java 17 Implementation

### 11.1 Enterprise architecture

The Java implementation uses explicit domain types and separates operational services.

Its major service classes are:

- `ISPService`
- `BGPService`
- `BGPPolicy`
- `DNSService`
- `CDNService`
- `InternetGateway`
- `NetworkMonitor`

Java records provide immutable representations of important network objects.

Examples include:

- `AutonomousSystem`
- `Prefix`
- `BGPRoute`
- `DNSRecord`
- `CDNNode`
- `InternetRequest`
- `DeliveryResult`

### 11.2 Policy separation

`BGPPolicy` separates route acceptance and path preference from routing-table management.

This allows routing policy to evolve without embedding every decision inside the network service.

### 11.3 Concurrent infrastructure

The DNS cache and CDN infrastructure use concurrent collections.

Atomic counters track requests, failures and DNS queries.

The implementation demonstrates thread-aware data structures, although the complete request workflow is not a distributed production service.

### 11.4 Monitoring

`NetworkMonitor` records timestamped events and aggregates them by event category.

This represents a simplified operational monitoring mechanism.

Production network systems require additional telemetry, structured logs, metrics collection and distributed tracing.

## 12. PostgreSQL Implementation

### 12.1 Database architecture

The PostgreSQL implementation provides a relational model of Internet infrastructure.

The schema is named `internet_architecture`.

Its principal entities are:

| Table | Purpose |
|---|---|
| `autonomous_systems` | AS registrations and ISP metadata |
| `isp_relationships` | Customer, provider and peer relationships |
| `network_prefixes` | Origin AS and IP prefixes |
| `bgp_routes` | BGP route advertisements and withdrawals |
| `dns_zones` | DNS zone hierarchy |
| `dns_records` | DNS resource records |
| `dns_query_log` | DNS query audit |
| `cdn_nodes` | CDN edge infrastructure |
| `cdn_health_history` | CDN health measurements |
| `internet_requests` | End-to-end request processing |

### 12.2 Referential integrity

Foreign keys enforce relationships between:

- ISPs and autonomous systems.
- BGP routes and network prefixes.
- Routes and next-hop AS identifiers.
- DNS records and zones.
- CDN health observations and nodes.
- Internet requests and routing infrastructure.

Primary keys identify individual records.

Unique constraints prevent duplicate identifiers and relationships.

Check constraints validate important numerical and state-related conditions.

### 12.3 BGP route integrity

The `validate_bgp_route()` trigger checks:

- Whether the origin prefix exists.
- Whether the router ASN appears in AS_PATH.
- Whether the origin ASN is included in the path.
- Whether a withdrawal timestamp is maintained.

The `best_bgp_routes` view identifies a preferred route for each router and prefix using a simplified ranking policy.

The `withdraw_bgp_route()` function handles route withdrawal.

### 12.4 DNS database operations

The database stores DNS zones separately from resource records.

The `validate_dns_record()` trigger checks record consistency and zone membership.

The `resolve_dns()` function follows CNAME records until it finds the requested record type.

A maximum depth prevents excessive recursion.

The `dns_query_log` table stores successful and unsuccessful DNS query events.

### 12.5 CDN database operations

CDN nodes contain:

- Geographic region.
- Country.
- IP address.
- Latency.
- Capacity.
- Current load.
- Operational status.

The `select_cdn_node()` function selects a suitable edge using region, available capacity and latency.

The `cdn_health_history` table maintains historical measurements separately from the current node status.

### 12.6 Transactional request processing

The `process_internet_request()` procedure performs the following operations:

1. Locks the pending request.
2. Resolves the domain.
3. Finds an active BGP route.
4. Selects a suitable CDN node.
5. Calculates an estimated delivery time.
6. Updates the request state.

The procedure performs its database operations within the transaction of the caller.

The sample processing block isolates individual request failures using exception handling.

This prevents one unsuccessful request from stopping the processing of all sample requests.

### 12.7 Performance considerations

The schema uses indexes for frequently accessed fields.

Examples include:

- ASN-based lookups.
- Active BGP routes.
- Prefix containment.
- DNS record lookups.
- CDN region and status.
- Request status and timestamps.

The GiST index on network prefixes supports IP network operations.

The GIN index on AS_PATH supports array-oriented searches.

Partial indexes reduce index size when queries primarily operate on active records.

Query plans should be evaluated using actual data volumes and `EXPLAIN ANALYZE` before production deployment.

## 13. Important Technical Distinctions

### 13.1 Control plane and data plane

The control plane determines how network traffic should be forwarded.

BGP is a control-plane protocol that exchanges routing information.

The data plane forwards actual packets using installed forwarding information.

The implementations model simplified control-plane decisions and delivery estimates. They do not implement packet forwarding.

### 13.2 DNS and routing

DNS answers questions about names and resource records.

Routing determines how packets reach network destinations.

A successful DNS response does not guarantee that a destination is reachable.

Likewise, a valid route does not guarantee that an application service is operational.

### 13.3 BGP and CDN selection

BGP determines inter-domain network reachability.

CDN selection determines an appropriate content delivery location.

The two can influence each other operationally, but they solve different problems.

A CDN may use DNS-based traffic steering, anycast addressing or other mechanisms to direct clients to an edge.

### 13.4 ISP and autonomous system

An ISP is an organization providing Internet connectivity.

An autonomous system is a routing-policy domain.

An ISP may operate one or more autonomous systems. An autonomous system does not necessarily represent an entire ISP business.

### 13.5 DNS hierarchy and domain registration

A domain name is part of the DNS namespace.

Registration establishes rights to use a domain under the relevant registry and registrar arrangements.

DNS delegation identifies the nameservers responsible for authoritative information.

Domain registration and DNS resolution are related but separate processes.

## 14. Security and Reliability Considerations

Internet infrastructure depends on several layers of operational security.

| Area | Principal concern | Relevant protection |
|---|---|---|
| ISP infrastructure | Unauthorized access | Network segmentation and access controls |
| Autonomous systems | Incorrect routing configuration | Configuration validation and monitoring |
| BGP | Route hijacking and leaks | RPKI, prefix filtering and route policies |
| DNS | Cache poisoning and spoofing | DNSSEC and secure resolver configuration |
| CDN | Edge compromise and service outage | Access controls, health checks and failover |
| Database | Unauthorized modifications | Least-privilege roles and audit logging |
| Internet requests | Resource exhaustion | Rate limiting and capacity controls |

The implementations provide validation, route-loop detection, DNS consistency checks, CDN availability checks and operational failure reporting.

They are educational network models, not replacements for production-grade routing software, recursive resolvers, authoritative DNS servers or CDN platforms.

## 15. Limitations of the Models

The project intentionally simplifies several Internet architecture mechanisms.

| Component | Simplification |
|---|---|
| ISP topology | Uses a limited number of sample networks |
| BGP | Uses simplified path-selection rules |
| BGP propagation | Does not establish live BGP sessions |
| Route security | Does not implement complete RPKI validation |
| IPv4 | Some implementations do not support IPv6 routing |
| DNS | Does not implement the complete DNS wire protocol |
| DNSSEC | Cryptographic signature validation is not implemented |
| DNS caching | Uses simplified cache-expiration behavior |
| CDN | Uses configured latency and capacity rather than live measurements |
| Packet delivery | No real packets are transmitted |
| Performance | Delivery calculations exclude several transport-layer effects |

The differences between implementations are intentional.

Python emphasizes simulation and object modeling.

JavaScript emphasizes asynchronous processing and event-driven operations.

C++17 emphasizes explicit routing algorithms and efficient address processing.

Java 17 emphasizes service separation, immutable domain objects and enterprise monitoring.

PostgreSQL emphasizes persistence, relational integrity, reporting and transactional workflow processing.

## 16. Execution Requirements

| Deliverable | Runtime | External dependencies |
|---|---|---|
| Python | Python 3.10+ | None |
| JavaScript | Node.js 18+ | None |
| C++17 | C++17 compiler | None |
| Java | Java 17 | None |
| PostgreSQL | PostgreSQL 15+ | None |

### Python

Save the first implementation as `internet_architecture.py`.

Execute it using Python 3:

`python internet_architecture.py`

### JavaScript

Save the second implementation as `internet_architecture.js`.

Execute it using Node.js:

`node internet_architecture.js`

### C++17

Save the third implementation as `internet_architecture.cpp`.

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic internet_architecture.cpp -o internet_architecture`

Execute:

`./internet_architecture`

On Windows:

`.\internet_architecture.exe`

### Java 17

Save the fourth implementation as `InternetArchitecture.java`.

Compile:

`javac InternetArchitecture.java`

Execute:

`java InternetArchitecture`

### PostgreSQL

Save the fifth implementation as `internet_architecture.sql`.

Execute:

`psql -U postgres -d postgres -f internet_architecture.sql`

The script creates a dedicated schema and its objects. It requires a PostgreSQL account with sufficient permissions to create schemas, types, tables, functions, procedures and triggers.

The SQL script is transaction-wrapped. It is intended for an initial installation in a database where the specified schema objects do not already exist.

## 17. Technical Workflow

The five implementations demonstrate the following integrated architecture:

+------------------------------+
| Client and Application       |
+------------------------------+
               |
               v
+------------------------------+
| Local ISP and Access Network |
+------------------------------+
               |
               v
+------------------------------+
| DNS Resolution               |
| Domain -> IP Address         |
+------------------------------+
               |
               v
+------------------------------+
| BGP Route Selection          |
| Prefix and AS_PATH           |
+------------------------------+
               |
               v
+------------------------------+
| Interconnected AS Networks   |
+------------------------------+
               |
               v
+------------------------------+
| CDN Edge Selection           |
| Region, Latency, Capacity    |
+------------------------------+
               |
               v
+------------------------------+
| Content Delivery             |
+------------------------------+

The relational database stores the infrastructure information, routing decisions, DNS records, CDN state and request outcomes.

The programming-language implementations simulate the behavior of the major components independently and then coordinate them through an integrated request workflow.

The resulting architecture demonstrates the distinction between network connectivity, inter-domain routing, name resolution and distributed content delivery.

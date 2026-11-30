# Network Security Fundamentals

## 1. Domain Overview

Network security protects network infrastructure, communication channels, endpoints, applications, and sensitive information against unauthorized access, disclosure, modification, and disruption.

The implementations in this repository model five interconnected security capabilities:

- Firewall-based traffic filtering.
- Virtual Private Network (VPN) access.
- Cryptographic protection and integrity verification.
- Authentication and Multi-Factor Authentication (MFA).
- Network threat detection and security governance.

The implementations distinguish individual security mechanisms from the policies that coordinate them.

## 2. Network Security Architecture

The system uses an enterprise network with four security zones.

| Network zone | Example | Trust level | Purpose |
|---|---|---:|---|
| Internal | 10.0.0.0/8 | High | Enterprise systems |
| DMZ | 192.0.2.0/24 | Medium | Public-facing services |
| External | Untrusted networks | Low | Internet connectivity |
| Administration | 10.10.1.0/24 | High | Privileged operations |

A network security architecture separates trusted resources from untrusted communication channels.

A simplified traffic flow is:

Client device  
→ Authentication  
→ MFA verification  
→ VPN gateway  
→ Firewall inspection  
→ Destination network  
→ Security monitoring

Each stage has a different responsibility. Successful authentication does not automatically authorize every network connection.

## 3. Firewalls

### 3.1 Definition

A firewall controls network traffic according to predefined security rules.

It evaluates packet attributes and determines whether traffic should be permitted or rejected.

Important packet attributes include:

- Source IP address.
- Destination IP address.
- Transport protocol.
- Destination port.
- Connection direction.
- Associated security policy.

### 3.2 Firewall rule structure

The implementations represent firewall rules using the following attributes:

| Attribute | Purpose |
|---|---|
| Rule ID | Unique rule identifier |
| Source network | Permitted or restricted origin |
| Destination network | Target network |
| Protocol | TCP, UDP, ICMP, or any |
| Destination port | Application service port |
| Action | ALLOW or DENY |
| Priority | Rule evaluation order |
| Enabled | Whether the rule participates in evaluation |

### 3.3 Rule evaluation

The Python, JavaScript, C++, and Java implementations use first-match evaluation.

The firewall examines enabled rules in priority order. The first matching rule determines the result.

The final decision is DENY when no rule matches.

Example policy:

| Priority | Source | Destination | Protocol | Port | Action |
|---:|---|---|---|---:|---|
| 1 | 10.0.0.0/8 | 10.0.0.0/8 | TCP | 443 | ALLOW |
| 2 | 10.0.0.0/8 | 10.0.0.0/8 | TCP | 5432 | ALLOW |
| 3 | 0.0.0.0/0 | 10.0.0.0/8 | ANY | Any | DENY |

This configuration allows approved internal HTTPS and database connections while rejecting other inbound traffic.

Rule ordering matters. A broad ALLOW rule placed before a restrictive DENY rule can unintentionally expose protected services.

### 3.4 Firewall types

| Type | Operating principle |
|---|---|
| Packet-filtering firewall | Evaluates network and transport headers |
| Stateful firewall | Tracks connection state |
| Proxy firewall | Inspects application communication through an intermediary |
| Next-generation firewall | Combines traffic inspection with application and threat controls |
| Web Application Firewall | Protects HTTP-based applications |

The executable examples implement simplified stateless packet filtering. They do not implement full TCP connection tracking, deep packet inspection, or application-layer inspection.

### 3.5 Network addressing

The implementations support IPv4 network ranges and CIDR notation.

For example:

- `10.0.0.0/8` represents a large private network.
- `192.168.1.0/24` represents a smaller private subnet.
- `0.0.0.0/0` represents all IPv4 addresses.

The C++ implementation uses bitwise network masks. The Python implementation uses `ipaddress`. JavaScript uses integer-based IPv4 matching, while Java uses address-byte comparisons.

The Java implementation supports both IPv4 and IPv6 address parsing in its network-range model.

## 4. Virtual Private Networks

### 4.1 Definition

A Virtual Private Network establishes a protected communication channel over an underlying network.

VPNs are commonly used for:

- Remote employee access.
- Secure inter-office communication.
- Site-to-site connectivity.
- Administrative access to restricted infrastructure.
- Secure communication over public networks.

A VPN typically uses encryption, authentication, and integrity protection.

### 4.2 VPN connection lifecycle

The implementations model these connection states:

| State | Meaning |
|---|---|
| DISCONNECTED | No active connection |
| CONNECTED | Connection satisfies the modeled security requirements |
| BLOCKED | Connection fails security validation |

The connection process evaluates:

1. Client IP validity.
2. Gateway IP validity.
3. User authentication.
4. Approved encryption algorithm.
5. Connection state.

A failed authentication or unapproved encryption algorithm results in a blocked connection.

### 4.3 VPN protocols

| Protocol | Main characteristics |
|---|---|
| IPsec | Network-layer secure communication |
| IKEv2 | Security association negotiation and key management |
| OpenVPN | VPN implementation using TLS-based security |
| WireGuard | Modern VPN protocol with a compact cryptographic design |
| SSL/TLS VPN | Protected remote access using TLS |

The implementations do not establish real VPN tunnels. They evaluate connection metadata and security posture.

A production VPN requires a real protocol implementation, secure key exchange, peer authentication, tunnel management, routing controls, and cryptographic verification.

## 5. Encryption and Cryptographic Security

### 5.1 Encryption

Encryption transforms readable information into ciphertext using a cryptographic algorithm and key.

Its primary objective is confidentiality.

Two major categories are:

**Symmetric encryption**

The same secret key is used for encryption and decryption.

Examples include AES and ChaCha20.

**Asymmetric encryption**

A public-private key pair supports operations such as encryption, key establishment, and digital signatures.

Examples include RSA and elliptic-curve cryptography.

### 5.2 Authenticated encryption

Authenticated Encryption with Associated Data (AEAD) combines confidentiality and integrity protection.

Examples:

- AES-256-GCM.
- ChaCha20-Poly1305.

These algorithms protect encrypted information against unauthorized modification when used correctly.

Nonce uniqueness, key management, authentication-tag verification, and secure key storage are essential.

### 5.3 Hashing and message authentication

Hashing produces a fixed-length digest.

SHA-256 is a cryptographic hash function. It is not encryption and cannot directly recover the original message.

HMAC combines a cryptographic hash function with a secret key to provide message authentication and integrity verification.

The Python, JavaScript, C++, and Java demonstrations distinguish integrity verification from confidentiality.

The Python and JavaScript implementations use HMAC-SHA256. Java uses the standard cryptographic API.

The C++ program focuses on network governance and does not implement cryptographic encryption.

### 5.4 Password protection

Passwords should not be stored as plaintext or encrypted using reversible application encryption.

The implementations demonstrate password derivation using:

| Language | Mechanism |
|---|---|
| Python | Scrypt |
| JavaScript | Scrypt |
| Java | PBKDF2-HMAC-SHA256 |
| C++ | Authentication policy model |
| PostgreSQL | Stores application-generated password hashes |

Password hashing uses computationally expensive derivation functions and unique salts.

Production systems should use appropriately configured Argon2id, scrypt, or PBKDF2 according to their security requirements.

Passwords, salts, encryption keys, and authentication tokens must not be written to ordinary application logs.

## 6. Authentication and MFA

### 6.1 Authentication

Authentication establishes the identity of a user, device, or service.

The implementations support:

- Account registration.
- Password verification.
- Password hashing.
- Failed-login tracking.
- Account lockout.
- MFA enforcement.

### 6.2 Multi-Factor Authentication

MFA requires multiple independent authentication factors.

| Factor | Example |
|---|---|
| Knowledge | Password or PIN |
| Possession | Hardware security key |
| Inherence | Biometric characteristic |

A password and another password are not independent authentication factors.

The application models MFA as an additional verification requirement. The verification itself must be integrated with a real MFA provider or authenticator.

### 6.3 Account lockout

Repeated authentication failures can indicate password guessing or brute-force activity.

The examples use a configurable threshold.

When the threshold is reached, the account enters a locked state.

Production implementations should also consider:

- Temporary lockout periods.
- Progressive delays.
- Rate limiting.
- Password reset procedures.
- Account recovery.
- Distributed attack detection.
- Monitoring for account enumeration.

Permanent lockout without recovery controls can create an availability problem.

## 7. Network Threats

### 7.1 Port scanning

Port scanning examines network ports to identify available services.

It can be used for legitimate network inventory and security assessment, but unauthorized scanning can precede exploitation.

The implementations detect excessive attempts against different destination ports.

The C++ and Java models use distinct destination-port sets. Python and JavaScript use time-windowed connection-attempt tracking.

### 7.2 Brute-force attacks

A brute-force attack repeatedly attempts authentication using different password combinations.

The detection models count failed authentication attempts associated with source addresses.

A production detection system should correlate username, source address, device fingerprint, authentication method, and time window.

### 7.3 Unauthorized access

Unauthorized access occurs when a user or system attempts to reach a resource without satisfying its access requirements.

Possible causes include:

- Stolen credentials.
- Weak authentication.
- Missing MFA.
- Misconfigured firewall rules.
- Unapproved VPN access.
- Excessive privileges.

### 7.4 Malicious traffic

Suspicious traffic can indicate malware communication, exploitation attempts, command-and-control activity, or data exfiltration.

Traffic classification requires contextual analysis rather than relying exclusively on IP reputation or connection frequency.

### 7.5 Threat detection workflow

The implementations use the following basic workflow:

Traffic or authentication event  
→ Source identification  
→ Threshold evaluation  
→ Threat classification  
→ Security event creation  
→ Source blocking  
→ Reporting

The Python and JavaScript implementations use observation windows. The C++ and Java examples use accumulated counters or unique port sets.

These examples are educational detection models, not production intrusion detection systems.

## 8. Distinguishing Security Mechanisms

The security mechanisms address different problems.

| Mechanism | Primary responsibility |
|---|---|
| Firewall | Controls network traffic |
| VPN | Protects communication channels |
| Encryption | Provides confidentiality |
| Hashing | Produces integrity-related digests |
| HMAC | Verifies message authenticity and integrity |
| Authentication | Establishes identity |
| MFA | Strengthens identity verification |
| Threat detection | Identifies suspicious activity |
| Access policy | Determines whether security conditions are satisfied |

These mechanisms complement each other.

For example, an authenticated user may still be denied access because the connection does not use an approved VPN or because the firewall blocks the requested destination.

## 9. Python Implementation

**File:** `network_security.py`

The Python implementation provides a complete security simulation using standard-library features.

### Main components

| Component | Responsibility |
|---|---|
| FirewallRule | Models individual firewall rules |
| Firewall | Evaluates packets using first-match logic |
| AuthenticationService | Manages password verification and account lockout |
| VPNManager | Evaluates VPN connection posture |
| ThreatDetector | Detects repeated network and authentication activity |
| NetworkSecuritySystem | Coordinates the security components |

### Important implementation decisions

**Dataclasses**

Structured objects represent packets, firewall rules, VPN connections, and security events.

**Enums**

Enums prevent arbitrary values from being used for actions, protocols, and security states.

**IP validation**

The `ipaddress` module validates network addresses and CIDR ranges.

**Password security**

Scrypt derives password hashes using individual random salts.

**Constant-time comparison**

`hmac.compare_digest()` compares authentication values without ordinary early-exit comparison behavior.

**Reporting**

The system generates a JSON-compatible operational report containing firewall statistics, blocked addresses, threats, VPN states, and locked accounts.

### Complexity

Let:

- R represent the number of firewall rules.
- E represent the number of observed security events.
- U represent the number of registered users.

Firewall evaluation takes O(R) time per packet in the worst case.

Threat monitoring uses dictionaries and sets for efficient source-based tracking.

## 10. JavaScript Implementation

**File:** `network_security.js`

The JavaScript implementation emphasizes asynchronous authentication, event-driven monitoring, and modular security services.

### Main components

- `FirewallRule`
- `Firewall`
- `AuthenticationService`
- `VPNService`
- `ThreatMonitor`
- `SecurityApplication`

### Event-driven architecture

The implementation extends Node.js `EventEmitter`.

VPN connections generate connection events. Threat detection generates security-alert events.

This allows independent monitoring components to subscribe to security activity without tightly coupling their implementation to the firewall or authentication services.

### Asynchronous password verification

The authentication service uses asynchronous `crypto.scrypt()` operations.

This avoids treating password derivation as a synchronous operation on the main event loop.

### Data structures

| Structure | Purpose |
|---|---|
| Map | User accounts and counters |
| Set | Locked accounts and blocked IP addresses |
| EventEmitter | Security event distribution |
| Promise | Asynchronous password derivation |

The implementation also uses `crypto.timingSafeEqual()` for fixed-length HMAC comparison.

### Operational considerations

Event listeners should be monitored for failures. Production systems should also use durable event delivery, structured logging, rate limiting, and controlled event retention.

## 11. C++17 Implementation

**File:** `network_security.cpp`

The C++ implementation emphasizes network policy evaluation, efficient domain modeling, and explicit validation.

### Main components

| Component | Responsibility |
|---|---|
| Network | IPv4 CIDR matching |
| Packet | Network packet representation |
| FirewallRule | Traffic filtering criteria |
| Firewall | Rule evaluation |
| VPNManager | VPN state management |
| ThreatDetector | Source-based threat detection |
| NetworkGovernance | Access policy evaluation |

### CIDR evaluation

The `Network` structure converts IPv4 addresses into 32-bit integers.

A subnet mask is generated using bitwise operations.

The expression:

`(address & mask) == network_address`

determines whether an address belongs to a network.

### Domain modeling

The implementation uses enums to constrain security states and STL containers to manage rules, connections, and threats.

- `vector` stores ordered firewall rules.
- `map` stores deterministic reporting data.
- `unordered_map` stores threat counters.
- `set` prevents duplicate scanned ports and blocked addresses.

### Governance evaluation

The `NetworkGovernance` class evaluates multiple independent requirements.

It returns all policy violations rather than stopping after the first failure.

This makes the output useful for security diagnostics.

### Complexity

CIDR matching operates in constant time after address parsing.

Firewall evaluation takes O(R) time for R rules.

The threat detector uses ordered sets for unique destination ports, providing O(log P) insertion for P observed ports.

## 12. Java 17 Implementation

**File:** `NetworkSecuritySystem.java`

The Java implementation models an enterprise security architecture with explicit domain records, policy interfaces, services, and concurrent collections.

### Enterprise components

| Component | Responsibility |
|---|---|
| NetworkRange | CIDR representation and membership |
| Packet | Immutable packet representation |
| FirewallService | Firewall policy evaluation |
| AuthenticationService | Password derivation and MFA |
| VPNService | VPN connection management |
| ThreatDetectionService | Threat detection and blocking |
| EnterprisePolicyEvaluator | Central security-policy enforcement |
| NetworkSecurityApplication | Application orchestration |

### Java records

Records represent immutable domain values such as packets, network ranges, security events, and access contexts.

This reduces accidental modification of security-critical input objects.

### Interfaces

`PolicyEvaluator` defines a common policy-evaluation contract.

`EnterprisePolicyEvaluator` implements that contract.

This allows policy evaluation to be separated from authentication and network transport implementation.

### Concurrency

Concurrent maps and concurrent sets support thread-safe access to shared state.

Atomic counters support concurrent event counting.

These structures do not automatically provide transactional consistency across multiple independent security operations. Production systems need explicit concurrency controls for complex state transitions.

### Cryptographic API

The implementation uses:

- `SecureRandom` for salt generation.
- `SecretKeyFactory` for PBKDF2.
- `MessageDigest.isEqual()` for comparison.
- `Mac` for HMAC operations.

Passwords are handled as character arrays and cleared after processing.

## 13. PostgreSQL Implementation

**File:** `network_security.sql`

The database provides a relational model for enterprise network security management.

### Database architecture

The schema includes the following entities:

| Entity | Purpose |
|---|---|
| security_zones | Network segmentation |
| network_devices | Managed endpoints |
| encryption_algorithms | Cryptographic algorithm inventory |
| security_users | Account and authentication state |
| security_roles | Role definitions |
| user_roles | User-role assignments |
| firewall_rules | Traffic control policies |
| firewall_events | Firewall activity |
| vpn_gateways | VPN infrastructure |
| vpn_connections | VPN session records |
| security_policies | Enterprise security requirements |
| authentication_events | Authentication audit records |
| threat_events | Detected threats |
| blocked_addresses | Blocked network ranges |
| security_checks | Device compliance |
| access_decisions | Access evaluation results |

### Referential integrity

Primary keys identify individual records.

Foreign keys connect users, VPN gateways, encryption algorithms, security policies, and audit records.

Check constraints enforce valid ports, password-policy thresholds, and VPN timestamp relationships.

### Triggers

`trg_validate_vpn` validates VPN connection requirements before a connection enters the CONNECTED state.

It checks:

- User account state.
- Authentication.
- Gateway availability.
- Approved encryption algorithms.

`trg_account_lockout` locks an account when the configured failed-attempt threshold is reached.

### Stored procedure

`record_authentication()` records authentication outcomes and updates account failure counters.

It locks the account row during processing to prevent concurrent updates from silently overwriting each other.

### Access evaluation function

`evaluate_network_access()` checks:

- Account state.
- Authentication.
- MFA.
- VPN connectivity.
- Encryption verification.
- Blocked source addresses.

It returns an eligibility result and a JSONB collection of policy violations.

### Reporting

The database includes queries for:

- Firewall activity.
- Authentication failures.
- VPN configuration.
- Encryption approval.
- Threat analysis.
- Device compliance.
- Access eligibility.
- Recent threat aggregation.
- Security dashboard metrics.

### Transaction management

Transactions protect multi-operation database workflows.

The sample script uses transactions for database setup and authentication processing.

For production deployment, schema changes should be managed through versioned migrations.

## 14. Security Policy Evaluation

The central design principle is that network access requires multiple independent security conditions.

Consider an enterprise policy requiring authentication, MFA, VPN, and approved encryption.

| Authentication | MFA | VPN | Encryption | Decision |
|---|---|---|---|---|
| Valid | Valid | Valid | Approved | Eligible |
| Valid | Missing | Valid | Approved | Denied |
| Valid | Valid | Missing | Approved | Denied |
| Valid | Valid | Valid | Unapproved | Denied |
| Invalid | Valid | Valid | Approved | Denied |

A security decision should record the reasons for denial.

This improves incident investigation, troubleshooting, and governance reporting.

The decision models are policy simulations. Real authorization must also evaluate resource permissions, user roles, device posture, network segmentation, and session context.

## 15. Security Limitations and Production Considerations

The examples deliberately implement a simplified network security environment.

| Area | Current implementation | Production requirement |
|---|---|---|
| Firewall | Stateless first-match rules | Stateful inspection and policy lifecycle management |
| VPN | Connection metadata validation | Actual encrypted tunnel establishment |
| Encryption | Algorithm approval and HMAC examples | Authenticated encryption and secure key management |
| Authentication | Password verification and MFA flags | Integrated identity provider and verified MFA |
| Threat detection | Threshold-based detection | Correlation, behavioral analysis, and threat intelligence |
| IP blocking | In-memory or relational records | Distributed enforcement and expiration policies |
| Monitoring | Local event reports | Centralized logging and alert management |
| Authorization | Security condition evaluation | Resource-level authorization and least privilege |

Additional production controls include:

- Network segmentation.
- Secure DNS configuration.
- TLS certificate validation.
- Certificate lifecycle management.
- Secure key storage.
- Firewall configuration review.
- Privileged access management.
- Endpoint protection.
- Security patch management.
- Audit-log integrity.
- Incident response procedures.
- Backup and recovery.
- Denial-of-service protection.

The Python, JavaScript, C++, and Java examples do not establish real network tunnels, encrypt network packets, or provide complete intrusion prevention capabilities.

The PostgreSQL schema records security policies and outcomes. Password hashing, cryptographic operations, and real network enforcement remain application and infrastructure responsibilities.

## 16. Execution Requirements

| File | Runtime | Execution |
|---|---|---|
| Python | Python 3.10+ | `python network_security.py` |
| JavaScript | Node.js 18+ | `node network_security.js` |
| C++17 | C++17 compiler | `g++ -std=c++17 -O2 -Wall -Wextra -pedantic network_security.cpp -o network_security` |
| Java | Java 17 | `javac NetworkSecuritySystem.java` followed by `java NetworkSecuritySystem` |
| PostgreSQL | PostgreSQL 15+ | `psql -d database_name -f network_security.sql` |

The C++ program requires no external libraries.

The JavaScript implementation uses Node.js built-in modules.

The Python implementation uses the Python standard library.

The Java implementation uses Java 17 standard APIs.

The SQL script creates the `network_security` schema and its database objects.

## 17. Testing and Validation

The implementations include executable demonstrations and assertions or validation checks.

Important test scenarios include:

- Valid internal HTTPS traffic.
- Unauthorized inbound SSH traffic.
- Approved database access.
- Invalid IP addresses.
- Invalid network ports.
- Unsupported VPN encryption.
- Failed authentication.
- Missing MFA verification.
- Repeated authentication attempts.
- Port scanning.
- Blocked network sources.
- Ineligible access contexts.
- Unapproved encryption algorithms.

A useful security test should validate both successful and rejected operations.

Security testing should also verify that malformed input does not bypass policy enforcement and that failures do not expose credentials or sensitive cryptographic material.

## 18. Practical Learning Outcomes

The implementations establish the relationship between network traffic control, secure communication, identity verification, cryptographic integrity, threat monitoring, and enterprise access governance.

The most important architectural distinction is that no individual mechanism provides complete network security.

A firewall controls traffic. A VPN protects communication. Encryption protects information. Authentication verifies identity. MFA strengthens authentication. Threat detection identifies suspicious activity. Security policies coordinate these mechanisms into enforceable access decisions.

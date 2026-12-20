# Software Architecture: Monoliths, Layered Systems, Microservices and Modular Design

## 1. Learning objectives
Software architecture describes the major components of a system, their responsibilities, communication paths, constraints and quality goals. This lab compares common architectural styles and implements a circuit breaker to show how service boundaries affect failure behavior.

## 2. Architectural styles
- **Monolith:** one deployable application. It can be simple to build and operate for a small product, but poor modularity can make changes risky as the system grows.
- **Layered architecture:** separates responsibilities such as presentation/API, application services, domain logic and persistence. Dependencies should point toward stable abstractions rather than creating uncontrolled cycles.
- **Modular monolith:** one deployment with explicit internal modules and interfaces. It can preserve simple operations while improving boundaries.
- **Microservices:** independently deployable services communicate over network boundaries. They can support independent scaling and ownership, but add latency, partial failure, versioning, observability and data consistency challenges.
- **Event-driven architecture:** components communicate through events or messages, enabling loose temporal coupling but requiring delivery, ordering, duplication and schema-evolution strategies.

No style is automatically best. Choose based on team size, domain boundaries, deployment needs, operational maturity and measurable quality attributes.

## 3. Quality attributes and trade-offs
Architecture decisions affect performance, availability, security, modifiability, testability, deployability, scalability and cost. A design should state its assumptions and trade-offs. For example, splitting a monolith into services can improve independent deployment but introduces remote calls that can fail independently.

## 4. Resilience patterns
A circuit breaker prevents repeated calls to a dependency that is failing:
- **CLOSED:** calls are allowed; failures are counted.
- **OPEN:** calls fail fast while a cooldown is active.
- **HALF_OPEN:** one probe is allowed after cooldown; success closes the breaker, failure opens it again.

Related patterns include timeouts, bounded retries with backoff and jitter, bulkheads, rate limiting, load shedding, health checks, idempotency keys and fallbacks. Retrying non-idempotent operations without a deduplication strategy can create duplicate effects.

## 5. Program demonstration
Each implementation simulates an order service calling a payment dependency. Two failures open the circuit. A call during the cooldown is rejected without contacting the dependency. After the cooldown, one successful probe closes the circuit. A deterministic clock makes the state transitions testable.

## 6. Implementations
- Python: enum-based breaker with time-controlled calls. Run: python day_115_software_architecture.py
- JavaScript: explicit CLOSED/OPEN/HALF_OPEN states and a fake clock. Run: node day_115_software_architecture.js
- C++17: state enum, failure counter and deterministic probe. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_115_software_architecture.cpp -o architecture_lab; run ./architecture_lab.
- Java 17: enum state machine with a controlled clock. Compile: javac day_115_software_architecture.java; run java Day115SoftwareArchitecture.
- PostgreSQL: isolated cs_day115 service catalog, dependency edges, request traces and breaker events. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_115_software_architecture.sql.

## 7. SQL exploration
Inspect the dependency graph and sample request traces:
    SELECT * FROM cs_day115.service_dependencies ORDER BY source_service, target_service;
    SELECT * FROM cs_day115.request_traces ORDER BY trace_id;
    SELECT * FROM cs_day115.breaker_events ORDER BY event_id;

## 8. Design guidance
Start with a modular design and clear interfaces. Extract a service when there is a meaningful domain or operational reason, not merely to follow a trend. Define API contracts, ownership, failure semantics, data authority, security boundaries and observability before splitting a system. Prefer explicit timeouts and bounded retries. Measure whether a new architecture improves the quality attributes that matter.

## 9. Complexity and testing
Circuit-breaker state checks are O(1) per call. A service dependency graph with V services and E dependencies can be traversed in O(V + E). Test repeated failure, cooldown rejection, half-open success, half-open failure, and concurrent probe protection. This demo assumes a single caller; production breakers need thread-safe state transitions and often distributed or per-process policy decisions.

## 10. Learning outcomes
You can compare monoliths and services, describe layered and modular boundaries, explain common distributed failure modes, and implement a basic circuit-breaker state machine.
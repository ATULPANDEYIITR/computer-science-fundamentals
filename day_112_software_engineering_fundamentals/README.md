# Software Engineering Fundamentals: SDLC, Requirements, Design, Testing and Deployment

## 1. Learning objectives
Software engineering applies disciplined processes to build software that meets user needs and can be changed safely. This lab models a small development lifecycle with explicit entry criteria, requirement traceability, review, testing and release gates.

## 2. Software development life cycle
The SDLC is a way to organize work from a problem statement to an operated product. Typical activities include:
- **Discovery and requirements:** identify stakeholders, business goals, constraints, assumptions and acceptance criteria.
- **Analysis and design:** define interfaces, data models, architecture, security and failure behavior.
- **Implementation:** build small, reviewable changes and maintain readable code.
- **Verification and validation:** verify the implementation against specification and validate that it solves the user's problem.
- **Release and deployment:** promote a tested artifact through controlled environments.
- **Operation and maintenance:** monitor behavior, respond to incidents, patch dependencies and evolve the system.

The activities can be iterative. Agile teams may repeat them in short cycles rather than finish one large phase at a time.

## 3. Requirements quality and traceability
A good requirement is clear, testable, necessary, feasible, uniquely identified, and linked to an owner and acceptance test. Functional requirements describe behavior; non-functional requirements describe qualities such as security, performance, accessibility, reliability and maintainability. A traceability matrix connects each requirement to design decisions, implementation artifacts and tests so that omissions and change impact can be identified.

## 4. Design principles
Separation of concerns assigns distinct responsibilities to components. High cohesion keeps related behavior together. Low coupling reduces the number of assumptions components make about each other. Abstraction exposes stable interfaces while hiding internal details. Modularity makes change and testing easier. Secure design includes least privilege, input validation, safe error handling, and defense in depth from the beginning.

## 5. Change-control state machine
This lab demonstrates a controlled path: PROPOSED → APPROVED → DESIGNED → IMPLEMENTED → TESTED → RELEASED. A transition is permitted only when its gate is satisfied. For example, implementation requires an approved design; testing requires an implementation; release requires passing tests and an assigned release owner. Real projects may use different workflows, but the important idea is that a status label should represent evidence, not optimism.

## 6. Implementations
Each language program defines requirements, links them to test IDs, checks transition prerequisites, and rejects invalid lifecycle transitions.
- Python: dataclasses, a transition table and traceability checks. Run: python day_112_software_engineering_fundamentals.py
- JavaScript: immutable records and guarded state changes. Run: node day_112_software_engineering_fundamentals.js
- C++17: typed enums, structures and validation. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_112_software_engineering_fundamentals.cpp -o sdlc_lab; run ./sdlc_lab.
- Java 17: enums, records and lifecycle gate checks. Compile: javac day_112_software_engineering_fundamentals.java; run java Day112SoftwareEngineeringFundamentals.
- PostgreSQL: isolated cs_day112 requirements, design artifacts, tests and lifecycle event history. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_112_software_engineering_fundamentals.sql.

## 7. Engineering workflow and quality
Use version control, code review, automated tests, continuous integration, dependency scanning, reproducible builds, configuration separation, observability and rollback planning. A deployment should promote a known artifact rather than rebuild different source without traceability. Keep secrets out of repositories and use environment-specific configuration with access controls.

## 8. Complexity
Requirement-to-test coverage in this example is O(R + L) with hash-based lookup, where R is requirement count and L is traceability links. Sorting or reporting links can add O(L log L). Lifecycle transitions are O(1) per item using a transition map. Real delivery cost also depends on integration points, risk, team communication and system complexity.

## 9. Test exercises
- Attempt to release an item before tests pass.
- Remove the test link from a requirement and verify traceability reports the gap.
- Attempt an illegal lifecycle transition.
- Add a security acceptance criterion and assign a test.
- Discuss the difference between verification and validation.
- Explain why code review is valuable but does not replace automated tests.

## 10. Learning outcomes
You can describe the SDLC, write testable requirements, link requirements to evidence, apply design principles, and represent release readiness as a sequence of guarded engineering decisions.
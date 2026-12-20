# Computer Security Fundamentals: CIA Triad, Threat Modeling, Vulnerabilities and Attack Surfaces

## 1. Learning objectives
Security engineering protects systems and information against accidental and deliberate harm. This lab converts a simple threat model into explicit risk decisions. It covers the CIA triad, assets, threats, vulnerabilities, attack surfaces, likelihood, impact, and security controls.

## 2. CIA triad
- **Confidentiality:** information is available only to identities with a legitimate need. Examples include least-privilege access, encryption, and data classification.
- **Integrity:** information and system behavior remain accurate and protected against unauthorized modification. Examples include authorization checks, hashes for integrity verification, signed releases, and audit trails.
- **Availability:** authorized users can access a service when needed. Examples include redundancy, backups, capacity planning, rate limits, and recovery procedures.

A control can improve more than one property. The correct control depends on the asset, threat, and business impact.

## 3. Threat modeling vocabulary
An asset is something worth protecting, such as an account database, source repository, API, or operational service. A threat is a potential cause of harm. A vulnerability is a weakness that a threat may exploit. The attack surface is the set of exposed entry points, interfaces, identities, dependencies, and trust boundaries.

Threat modeling asks:
1. What are we building and what must be protected?
2. Where are the trust boundaries and entry points?
3. What can go wrong?
4. Which controls reduce the risk?
5. How will the controls be validated and monitored?

## 4. Risk scoring
The example uses a simple ordinal scale from 1 (low) to 5 (very high). Inherent risk is likelihood multiplied by impact. A control has an effectiveness score between 0 and 1; the demonstration estimates residual risk as inherent risk multiplied by one minus the effectiveness. This is an educational prioritization model, not a calibrated probability or a substitute for an organization's risk method. Risks with equal scores can still require different treatment because legal, safety, privacy, and service-criticality factors matter.

## 5. Security controls
Use defense in depth:
- Identity controls: MFA, unique accounts, least privilege, secure session handling.
- Data controls: classification, encryption, key management, backup protection, retention.
- Application controls: input validation, parameterized queries, output encoding, secure defaults.
- Infrastructure controls: patching, network segmentation, endpoint hardening, secrets management.
- Operational controls: logging, alerting, incident response, restore testing, vulnerability management.

A control must be implemented, tested, assigned an owner, and monitored. A written policy alone does not reduce technical risk.

## 6. Implementations
All programs use a consistent example with three information assets, plausible threats, and controls. They validate values, calculate inherent and residual scores, sort risks, and print recommended priorities.

- Python: dataclasses, explicit range validation, residual-risk calculation. Run: python day_109_computer_security_fundamentals.py
- JavaScript: immutable objects, finite-number validation and a risk-ranking function. Run: node day_109_computer_security_fundamentals.js
- C++17: typed structures, validation and stable risk ordering. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_109_computer_security_fundamentals.cpp -o security_lab; run ./security_lab.
- Java 17: immutable records, validation and comparator-based ranking. Compile: javac day_109_computer_security_fundamentals.java; run java Day109ComputerSecurityFundamentals.
- PostgreSQL: creates isolated cs_day109 asset, threat, control and mapping tables plus a residual-risk view. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_109_computer_security_fundamentals.sql.

## 7. Database exploration
Inspect the risk register:
    SELECT * FROM cs_day109.residual_risk_register ORDER BY residual_score DESC;
Change a control's effectiveness and rerun the view query. The view recalculates scores from source facts; it does not store a permanent risk assessment.

## 8. Complexity
For A assets, T threats and C control mappings, validation and scoring are O(T + C). Sorting threats is O(T log T). The sample program stores all records in memory, so space use is O(A + T + C). A production risk platform would also require authorization, history, evidence, ownership, approval and change tracking.

## 9. Validation and safe use
The examples reject missing identifiers, blank names, out-of-range scores, and invalid control effectiveness. They contain synthetic records only. Never insert real credentials, secret keys, exploit details, sensitive personal information, or confidential system topology into a public repository.

## 10. Testing exercises
- Check that likelihood and impact accept only values from 1 to 5.
- Compare two threats with different impact but equal likelihood.
- Set one control effectiveness to zero and confirm that residual risk equals inherent risk.
- Set effectiveness to one and discuss why a model must not imply real-world risk is literally eliminated.
- Add a threat affecting availability and identify a recovery control.
- Explain why a vulnerability scan alone is not a complete threat model.

## 11. Learning outcomes
You can distinguish threats from vulnerabilities, identify attack surfaces, explain the CIA triad, calculate a transparent illustrative risk score, and connect risk treatment to technical and operational controls.
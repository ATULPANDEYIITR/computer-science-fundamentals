# Software Testing: Unit, Integration, System and Regression Testing

## 1. Learning objectives
Testing provides evidence that software behavior matches its requirements and continues to work after changes. This lab implements a small test runner and classifies tests by scope. It demonstrates assertions, expected failures, test isolation, and the value of regression suites.

## 2. Levels of testing
- **Unit tests** exercise a small unit such as a function or class in isolation. They should be fast and precise.
- **Integration tests** verify that components collaborate correctly, including boundaries such as database repositories, APIs and message brokers.
- **System tests** exercise the complete application against end-to-end requirements in an environment representative of deployment.
- **Acceptance tests** establish whether the delivered behavior meets user or business acceptance criteria.
- **Regression tests** rerun previously valuable checks after a change to detect unintended breakage.

The levels describe scope, not a strict sequence. Teams often run many layers continuously.

## 3. Test design
A good test has a clear name, controlled inputs, an explicit expected result, and a useful failure message. Cover normal cases, boundary values, invalid inputs, error paths, and security-relevant behavior. Avoid tests that depend on execution order, local machine state, real secrets or unstable network services.

Test doubles such as stubs, fakes and mocks isolate dependencies. They are useful but should not replace all integration tests because a mock can reproduce the same incorrect assumption as the production code.

## 4. Test runner demonstration
The five implementations define test cases with a category, execute each case independently, catch expected exceptions, report pass/fail, and calculate a summary. The sample application calculates an order total with a discount and tax. Tests include normal arithmetic, zero quantity, invalid discounts, integration of line items, and a regression edge case.

## 5. Implementations and run commands
- Python: small reusable runner with callables and exception handling. Run: python day_114_software_testing.py
- JavaScript: test registry, strict assertions and per-test error isolation. Run: node day_114_software_testing.js
- C++17: function-based tests, exception assertions and summary counts. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_114_software_testing.cpp -o testing_lab; run ./testing_lab.
- Java 17: functional test cases, assertion helpers and summary reporting. Compile: javac day_114_software_testing.java; run java Day114SoftwareTesting.
- PostgreSQL: isolated cs_day114 test catalog and run results with a pass-rate query. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_114_software_testing.sql.

## 6. Quality measures
A passing test suite is evidence, not proof of correctness. Code coverage measures which lines or branches ran; it does not prove assertions are meaningful. Mutation testing checks whether tests detect deliberate changes. Property-based testing checks general properties over generated inputs. Fuzzing explores unexpected inputs. Static analysis and code review complement runtime tests.

## 7. CI pipeline
A practical pipeline can run formatting and linting, static analysis, unit tests, integration tests, security/dependency checks, build packaging, and deployment validation. Keep test environments reproducible and retain logs and artifact identifiers. A failed check should block promotion when it violates a required release criterion.

## 8. Complexity
The runner executes N tests sequentially, so total time is the sum of their durations plus setup overhead. If tests are independent, parallel execution can reduce wall-clock time, but it introduces resource contention and nondeterminism risks. The sample runner uses O(N) memory to retain results.

## 9. Exercises
- Add a test for rounding at a currency boundary.
- Introduce a deliberate arithmetic defect and confirm a regression test detects it.
- Add an integration test that uses a temporary database.
- Explain why a test can pass while a requirement remains untested.
- Compare stubs, fakes and mocks.
- Add a flaky test and identify the shared external dependency causing it.

## 10. Learning outcomes
You can classify test scope, write meaningful assertions, isolate failures, interpret a test summary, and explain why test coverage, integration testing and regression tests serve different purposes.
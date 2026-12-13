# Relational Database Normalization Analyzer

A cross-language implementation of relational database normalization using functional dependencies, attribute closures, candidate keys, and normal-form validation.

The project contains six independent implementations:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL
6. This README documentation

## 1. Problem Definition

Database normalization organizes relational data to reduce redundancy, prevent update anomalies, and improve data integrity.

Given:

- A relation containing a set of attributes.
- A collection of functional dependencies.
- Information about whether attribute values are atomic.

The program identifies:

- Attribute closures.
- Candidate keys.
- Prime attributes.
- Partial functional dependencies.
- Normal-form violations.
- Highest satisfied normal form.

It evaluates the relation against:

- First Normal Form (1NF)
- Second Normal Form (2NF)
- Third Normal Form (3NF)
- Boyce-Codd Normal Form (BCNF)

## 2. Mathematical Foundation

### Functional Dependencies

A functional dependency X -> Y means that the value of attribute set X uniquely determines the value of attribute set Y.

Example:

StudentID -> StudentName

This means that a particular StudentID determines exactly one StudentName.

Another example:

CourseID -> Instructor

A course determines its instructor.

### Attribute Closure

The closure of X, represented as X+, is the complete set of attributes functionally determined by X.

Algorithm:

1. Initialize X+ with X.
2. Find dependencies whose left-hand side is contained in X+.
3. Add their right-hand-side attributes.
4. Repeat until no additional attributes can be added.

If X+ contains every relation attribute, X is a superkey.

### Candidate Keys

A candidate key is a minimal superkey.

A candidate key must:

- Determine all attributes in the relation.
- Contain no unnecessary attribute.

An attribute is prime if it belongs to at least one candidate key.

### First Normal Form

A relation satisfies 1NF when its attributes contain atomic values and there are no repeating groups or non-atomic multivalued fields.

The programs require the user to explicitly declare whether attribute values are atomic.

Functional dependencies alone cannot establish 1NF.

### Second Normal Form

A relation satisfies 2NF when:

- It satisfies 1NF.
- Every non-prime attribute is fully functionally dependent on every candidate key.

A partial dependency occurs when a non-prime attribute depends on a proper subset of a candidate key.

### Third Normal Form

A relation satisfies 3NF when, for every nontrivial functional dependency X -> A:

- X is a superkey, or
- A is a prime attribute.

### Boyce-Codd Normal Form

A relation satisfies BCNF when every nontrivial functional dependency has a superkey as its determinant.

BCNF is stricter than 3NF.

## 3. Example Problem

Consider:

ENROLLMENT(
    StudentID,
    CourseID,
    StudentName,
    Instructor
)

Functional dependencies:

- StudentID -> StudentName
- CourseID -> Instructor

The candidate key is:

(StudentID, CourseID)

Prime attributes:

- StudentID
- CourseID

Non-prime attributes:

- StudentName
- Instructor

Partial dependencies:

- StudentID -> StudentName
- CourseID -> Instructor

Both dependencies violate 2NF because each determines a non-prime attribute using only part of the composite candidate key.

Expected analysis:

| Property | Result |
|---|---|
| 1NF | Satisfied, assuming atomic values |
| 2NF | Not satisfied |
| 3NF | Not satisfied |
| BCNF | Not satisfied |
| Candidate key | StudentID, CourseID |

The highest satisfied normal form is 1NF.

## 4. Implementation Architecture

### Python

Uses:

- Sets for attribute collections.
- Frozensets for immutable functional dependencies.
- itertools.combinations for candidate-key enumeration.
- Iterative attribute-closure computation.
- Structured exception handling.

Execution:

    python normalization.py

### JavaScript

Uses:

- Set for attribute management.
- Array for functional dependencies.
- Promise-based readline input.
- Recursive combination generation.
- Explicit error handling.

Execution:

    node normalization.js

### C++17

Uses:

- std::set for deterministic attribute collections.
- std::vector for dependencies.
- std::includes for subset testing.
- std::prev_permutation for subset enumeration.
- Exception-based validation.

Compilation:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic normalization.cpp -o normalization

Execution:

    ./normalization

On Windows:

    .\normalization.exe

### Java 17

Uses:

- Records for functional dependencies and analysis results.
- HashSet for efficient membership checks.
- ArrayList for candidate-key enumeration.
- Scanner for console input.
- Immutable collection copies where appropriate.

Compilation:

    javac NormalizationAnalyzer.java

Execution:

    java NormalizationAnalyzer

### PostgreSQL

Uses:

- PostgreSQL arrays for attribute sets.
- PL/pgSQL functions for closure computation.
- Recursive-style iterative closure expansion.
- Bit masks for subset generation.
- Temporary tables for candidate-key storage.
- Relational tables for dependencies and analysis results.

Execution:

    psql -U postgres -d normalization_db -f normalization.sql

The SQL implementation uses the demonstration relation and functional dependencies included in the script.

## 5. Input Instructions

The Python, JavaScript, C++17, and Java 17 implementations use interactive input.

Example:

    Enter relation attributes:
    StudentID,CourseID,StudentName,Instructor

    Are all attribute values atomic? (yes/no):
    yes

    Number of functional dependencies:
    2

    FD 1 (A,B -> C):
    StudentID -> StudentName

    FD 2 (A,B -> C):
    CourseID -> Instructor

Attribute names must follow identifier syntax:

- Start with a letter or underscore.
- Contain letters, digits, or underscores.
- Be unique within the relation.

Functional dependencies use the following syntax:

    A,B -> C,D

Multiple attributes are supported on both sides.

## 6. Validation and Error Handling

All implementations validate:

- Empty relation definitions.
- Duplicate attributes.
- Invalid attribute names.
- Unknown attributes in dependencies.
- Empty functional dependency sides.
- Invalid dependency counts.
- Invalid atomic-value declarations.
- Missing input.
- Maximum supported attribute count.

Candidate-key enumeration is limited to 20 attributes to prevent uncontrolled exponential computation.

The PostgreSQL implementation also validates the relation definition and functional dependency attributes during closure computation.

## 7. Complexity Analysis

Let:

- n = number of relation attributes.
- m = number of functional dependencies.
- k = number of attributes in the input closure.

### Attribute Closure

Each iteration processes all m dependencies.

A dependency can add attributes, and at most n new attributes can be added.

Worst-case time complexity:

O(nm)

Space complexity:

O(n)

### Candidate-Key Enumeration

The algorithm examines attribute subsets in increasing cardinality.

There are:

2^n - 1

nonempty subsets.

Each subset requires closure computation, with existing candidate keys used to eliminate unnecessary supersets.

Worst-case time complexity:

O(2^n * nm)

Space complexity:

O(2^n * n)

### Normal-Form Analysis

Each functional dependency is evaluated against candidate keys and attribute closures.

The total cost depends on the number of dependencies, candidate keys, and closure computations.

The algorithm is suitable for educational analysis and relatively small relation schemas.

## 8. Important Technical Considerations

### Functional Dependency Completeness

The analyzer evaluates the functional dependencies supplied by the user.

It does not automatically infer missing business rules.

The correctness of candidate keys and normal-form classifications depends on the completeness and correctness of the supplied dependencies.

### 1NF Limitation

1NF is not derivable from functional dependencies alone.

The user must declare whether all attribute values are atomic.

### Candidate-Key Enumeration

Finding candidate keys requires examining combinations of attributes.

This can become computationally expensive for large schemas.

The 20-attribute limit prevents excessively large searches.

### Dependency Representation

Each supplied functional dependency can have multiple attributes on its left-hand and right-hand sides.

The analyzer evaluates individual right-hand-side attributes when checking normal-form violations.

### BCNF and 3NF

A relation in BCNF is also in 3NF.

A relation in 3NF is not necessarily in BCNF.

BCNF decomposition can sometimes sacrifice dependency preservation, so normalization decisions must consider both data integrity and operational requirements.

### SQL Compatibility

The SQL script requires PostgreSQL 15 or newer because it uses PostgreSQL array operations, PL/pgSQL, temporary tables, and the bit_count function.

## 9. Testing Scenarios

### Scenario A: Single-Attribute Candidate Key

Relation:

    STUDENT(StudentID, StudentName, Email)

Dependencies:

    StudentID -> StudentName,Email

Expected candidate key:

    StudentID

With atomic values and no other nontrivial dependencies, the relation satisfies BCNF.

### Scenario B: Partial Dependency

Relation:

    ENROLLMENT(StudentID, CourseID, StudentName)

Dependencies:

    StudentID,CourseID -> StudentName
    StudentID -> StudentName

Candidate key:

    StudentID,CourseID

Expected result:

    1NF: Satisfied
    2NF: Not satisfied
    3NF: Not satisfied
    BCNF: Not satisfied

### Scenario C: 3NF but Not BCNF

Relation:

    R(A,B,C)

Dependencies:

    AB -> C
    C -> B

Candidate keys:

    AB
    AC

All attributes are prime.

The dependency C -> B satisfies 3NF because B is prime, but violates BCNF because C is not a superkey.

Expected result:

    1NF: Satisfied
    2NF: Satisfied
    3NF: Satisfied
    BCNF: Not satisfied

### Scenario D: BCNF

Relation:

    EMPLOYEE(EmployeeID, EmployeeName, DepartmentID)

Dependencies:

    EmployeeID -> EmployeeName,DepartmentID

Candidate key:

    EmployeeID

Expected result:

    1NF: Satisfied
    2NF: Satisfied
    3NF: Satisfied
    BCNF: Satisfied

## 10. Limitations

This implementation performs normalization analysis rather than automatically decomposing relations.

It does not:

- Infer business rules that were not supplied.
- Generate a minimal functional dependency cover.
- Automatically produce lossless decompositions.
- Automatically guarantee dependency preservation.
- Determine atomicity from database records.
- Analyze actual table data for duplicate or inconsistent records.

These are separate database-design and data-quality operations.

## 11. Learning Outcomes

After implementing and testing this project, the learner should understand:

1. Functional dependencies and their role in relational database design.
2. Attribute closure and superkey identification.
3. Candidate keys and prime attributes.
4. Partial functional dependencies.
5. Differences between 1NF, 2NF, 3NF, and BCNF.
6. The relationship between candidate keys and normalization.
7. The use of sets, arrays, collections, and iterative algorithms across programming languages.
8. PostgreSQL functions and PL/pgSQL for database-theory implementation.
9. Algorithmic complexity of candidate-key enumeration.
10. Practical database normalization validation.

## 12. Project Summary

This project provides five independent executable implementations of a relational database normalization analyzer, plus documentation.

All implementations follow the same underlying mathematical rules while using native language features and data structures.

The project demonstrates the practical connection between relational database theory, algorithm design, programming language implementation, and PostgreSQL database engineering.

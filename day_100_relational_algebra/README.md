# Relational Algebra: Operations, Query Processing and SQL Implementation

## 1. Technical Overview

Relational algebra is a formal mathematical system used to retrieve and manipulate data stored in relational databases.

It operates on relations and produces relations. This property is called **closure**.

A relation consists of:
- A schema containing attributes.
- A collection of tuples containing attribute values.
- A defined domain for each attribute.
- No duplicate tuples under classical set semantics.

For example, consider an employee relation:

| employee_id | name | department_id | salary |
|---|---|---:|---:|
| 101 | Amit | 10 | 85000 |
| 102 | Neha | 20 | 95000 |
| 103 | Rahul | 10 | 72000 |
| 104 | Priya | 30 | 110000 |

Its schema is:

`Employee(employee_id, name, department_id, salary)`

Its degree is four because it contains four attributes. Its cardinality is four because it contains four distinct tuples.

The implementations in this project use mathematical set semantics. Duplicate tuples are eliminated during relation construction and after projection and set operations.

## 2. Fundamental Concepts

| Term | Meaning |
|---|---|
| Relation | A mathematical set of tuples |
| Tuple | A single record in a relation |
| Attribute | A named property of a relation |
| Domain | Permitted values for an attribute |
| Schema | Relation name and attribute definitions |
| Degree | Number of attributes |
| Cardinality | Number of tuples |
| Closure | An operation produces another relation |
| Set semantics | Duplicate tuples are eliminated |
| Union compatibility | Compatible attributes and corresponding domains are required |

Classical relational algebra assumes relations contain sets rather than bags.

SQL frequently uses bag semantics, which means duplicate rows may remain in query results. SQL `DISTINCT`, `UNION`, `INTERSECT`, and `EXCEPT` provide set-oriented behavior.

## 3. Selection

**Symbol:** σ (sigma)

Selection retrieves tuples satisfying a specified logical condition.

General expression:

`σ condition (R)`

Example:

`σ salary >= 85000 (Employee)`

Result:

| employee_id | name | department_id | salary |
|---|---|---:|---:|
| 101 | Amit | 10 | 85000 |
| 102 | Neha | 20 | 95000 |
| 104 | Priya | 30 | 110000 |

Selection:
- Retains all original attributes.
- Reduces or preserves tuple cardinality.
- Does not change the relation schema.
- Supports comparison and logical predicates.

Common SQL equivalent:

`SELECT * FROM employee WHERE salary >= 85000;`

The Python implementation accepts a predicate function. JavaScript uses record-based predicate evaluation. C++ uses a typed tuple predicate. Java uses a functional interface. PostgreSQL uses `WHERE`.

**Performance:** Selection generally benefits from indexes on frequently filtered attributes. Predicate pushdown reduces the size of intermediate relations before joins.

## 4. Projection

**Symbol:** π (pi)

Projection retrieves specified attributes and eliminates duplicate resulting tuples.

General expression:

`π attribute1, attribute2 (R)`

Example:

`π department_id (Employee)`

Result:

| department_id |
|---:|
| 10 |
| 20 |
| 30 |

Although department 10 occurs more than once in the original relation, it appears once after projection.

Projection:
- Reduces the number of attributes.
- May reduce tuple cardinality.
- Removes duplicate projected tuples.
- Requires valid attribute names.

SQL equivalent:

`SELECT DISTINCT department_id FROM employee;`

The implementations validate attribute names before processing. They also reject duplicate attribute selections to prevent ambiguous schemas.

**Performance:** Projection can reduce memory consumption and network transfer by retrieving only required columns.

## 5. Cartesian Product

**Symbol:** ×

The Cartesian product combines every tuple from one relation with every tuple from another.

General expression:

`R × S`

If relation R contains 4 tuples and relation S contains 3 tuples, the result contains:

`4 × 3 = 12 tuples`

Example:

Employee × Department

Every employee is paired with every department.

A Cartesian product is useful for defining more complex relational operations, including joins.

The implementations reject overlapping attribute names instead of silently creating ambiguous schemas.

SQL equivalent:

`SELECT * FROM employee CROSS JOIN department;`

**Performance:** Cartesian products can produce extremely large intermediate relations. Their cardinality is the product of the input cardinalities.

## 6. Join Operations

A join combines related tuples from multiple relations.

Consider these relations.

**Employee**

| employee_id | name | department_id |
|---|---|---:|
| 101 | Amit | 10 |
| 102 | Neha | 20 |
| 103 | Rahul | 10 |

**Department**

| department_id | department_name |
|---:|---|
| 10 | Engineering |
| 20 | Research |
| 30 | Security |

### 6.1 Equi Join

An equi join combines tuples when specified attributes have equal values.

Expression:

`Employee ⋈ Employee.department_id = Department.department_id Department`

SQL:

`SELECT * FROM employee e JOIN department d ON e.department_id = d.department_id;`

The join condition explicitly identifies the matching attributes.

### 6.2 Natural Join

A natural join automatically matches all common attribute names.

Expression:

`Employee ⋈ Department`

Result:

| employee_id | name | department_id | department_name |
|---|---|---:|---|
| 101 | Amit | 10 | Engineering |
| 102 | Neha | 20 | Research |
| 103 | Rahul | 10 | Engineering |

The common `department_id` attribute appears only once in the result.

Natural joins are convenient for mathematical demonstrations. Explicit joins are generally safer in production SQL because an additional identically named column can unintentionally change the join condition.

### 6.3 Hash Join Implementation

The Python, JavaScript and Java implementations construct an index over the right relation.

The process is:

1. Identify common attributes.
2. Extract their values from right-side tuples.
3. Build a hash-based lookup structure.
4. Iterate through left-side tuples.
5. Locate matching right-side tuples.
6. Construct combined tuples.
7. Eliminate duplicates.

For relations containing M and N tuples, an indexed hash join has expected complexity approximately:

`O(M + N + K)`

Where K is the number of matching output tuples.

The C++ implementation uses an ordered map, giving logarithmic lookup costs rather than expected constant-time hash lookup.

## 7. Union

**Symbol:** ∪

Union returns every tuple appearing in either relation.

Expression:

`R ∪ S`

Example:

**Current employees**

| employee_id | name |
|---|---|
| 101 | Amit |
| 102 | Neha |

**Promoted employees**

| employee_id | name |
|---|---|
| 102 | Neha |
| 104 | Priya |

Union result:

| employee_id | name |
|---|---|
| 101 | Amit |
| 102 | Neha |
| 104 | Priya |

The repeated tuple for Neha appears once.

Requirements:
- Equal numbers of attributes.
- Corresponding attributes must have compatible domains.
- Corresponding attribute positions must represent compatible meanings.

SQL:

`SELECT employee_id, name FROM current_employees UNION SELECT employee_id, name FROM promoted_employees;`

`UNION ALL` differs because it preserves duplicate rows.

## 8. Intersection

**Symbol:** ∩

Intersection returns tuples appearing in both relations.

Expression:

`R ∩ S`

Using the current and promoted employee relations:

| employee_id | name |
|---|---|
| 102 | Neha |

Intersection identifies their common tuples.

SQL equivalent:

`SELECT employee_id, name FROM current_employees INTERSECT SELECT employee_id, name FROM promoted_employees;`

Intersection is useful for identifying common records, overlapping datasets and shared memberships.

## 9. Set Difference

**Symbol:** −

Difference returns tuples belonging to the first relation but not the second.

Expression:

`R − S`

Using the same relations:

| employee_id | name |
|---|---|
| 101 | Amit |

Difference is directional:

`R − S` is not necessarily equal to `S − R`.

SQL equivalent:

`SELECT employee_id, name FROM current_employees EXCEPT SELECT employee_id, name FROM promoted_employees;`

Typical applications include:
- Finding employees not assigned to a project.
- Identifying missing records.
- Comparing two datasets.
- Detecting incomplete registrations.
- Finding transactions absent from a reconciliation dataset.

## 10. Operator Relationships

The six principal operations have distinct purposes.

| Operation | Symbol | Main effect |
|---|---|---|
| Selection | σ | Filters tuples |
| Projection | π | Selects attributes |
| Cartesian product | × | Combines every tuple pair |
| Join | ⋈ | Combines matching tuples |
| Union | ∪ | Combines compatible relations |
| Intersection | ∩ | Finds common tuples |
| Difference | − | Finds tuples exclusive to the left relation |

Selection and projection are unary operations because they operate on one relation.

Union, intersection, difference, Cartesian product and joins are binary operations because they combine two relations.

### 10.1 Composing Operations

Relational algebra expressions can be combined into larger expressions.

Consider the requirement:

Find the names of active employees earning at least 85,000, together with their department names.

Expression:

`π name, department_name (σ salary >= 85000 AND status = ACTIVE (Employee ⋈ Department))`

An equivalent optimized execution can perform selection before joining:

`π name, department_name ((σ salary >= 85000 AND status = ACTIVE (Employee)) ⋈ Department)`

This reduces the number of tuples entering the join.

The operations remain mathematically equivalent when the selection predicate refers only to attributes available in the employee relation.

## 11. Relational Algebra and SQL

SQL is based on relational concepts, although practical SQL includes features beyond classical relational algebra.

| Relational algebra | SQL |
|---|---|
| Selection | WHERE |
| Projection | SELECT DISTINCT |
| Cartesian product | CROSS JOIN |
| Equi join | JOIN ON |
| Natural join | NATURAL JOIN |
| Union | UNION |
| Intersection | INTERSECT |
| Difference | EXCEPT |
| Renaming | AS |
| Grouped aggregation | GROUP BY |

Important distinctions:

- SQL normally preserves duplicates unless duplicate elimination is requested.
- Classical relational algebra operates on sets.
- SQL supports NULL values, while classical relational algebra assumes values belong to defined domains.
- SQL supports aggregation, grouping, sorting and window functions beyond the basic relational algebra operators.
- SQL query execution is not required to follow the written order of operations.

## 12. Implementation Architecture

The five source files implement the same mathematical foundations using different engineering approaches.

| Language | Main implementation approach |
|---|---|
| Python | Immutable dataclass-based relation model |
| JavaScript | Query-plan execution and asynchronous evaluation |
| C++17 | Strongly typed tuples and STL set algorithms |
| Java 17 | Immutable records and service-oriented operators |
| PostgreSQL | Relational tables, SQL operators, views and stored procedures |

### 12.1 Python

The Python implementation defines an immutable `Relation` dataclass.

Its important mechanisms include:
- Schema validation.
- Tuple cardinality validation.
- Duplicate elimination.
- Dictionary-based record access.
- Predicate-driven selection.
- Projection through attribute indexes.
- Hash-indexed natural joins.
- Explicit schema exceptions.

The `rename` operation demonstrates attribute renaming without modifying tuple values.

The example assertions verify expected results.

### 12.2 JavaScript

The JavaScript implementation uses:
- Immutable relation objects.
- `Map` for indexed tuple access.
- `Set` for membership validation.
- Functional operators.
- Query-plan composition.
- Promise-based concurrent plan execution.

The `QueryPlan` class separates query definition from execution.

The query is constructed as a sequence of operations and evaluated using `execute()`.

This demonstrates a basic query execution architecture rather than a collection of independent functions.

The concurrent execution wrapper is appropriate for independent in-memory query plans. It does not make individual CPU-intensive operations execute in parallel.

### 12.3 C++17

The C++ implementation uses `std::variant` to represent typed values.

This avoids storing every attribute as an untyped string.

Its primary structures are:
- `Value`: supported domain values.
- `Tuple`: ordered attribute values.
- `Schema`: ordered attribute names.
- `Relation`: validated set of tuples.
- `TupleLess`: deterministic tuple ordering.

The implementation uses STL set algorithms for union, intersection and difference.

Natural join uses an indexed map to avoid repeatedly comparing every possible tuple pair.

### 12.4 Java 17

The Java implementation uses immutable records for `Tuple` and `Relation`.

Its service architecture separates:
- Relation storage.
- Schema validation.
- Relational operators.
- Query composition.
- Execution.

The `RelationalService` class contains the actual operators.

The `QueryPipeline` class allows multiple operations to be assembled and executed in sequence.

Custom exceptions distinguish schema failures from general relational errors.

### 12.5 PostgreSQL

The PostgreSQL implementation demonstrates relational algebra using an actual relational database.

The database model contains:

- `department`
- `employee`
- `project`
- `employee_project`

Primary keys uniquely identify entities. Foreign keys enforce relationships. Check constraints restrict invalid salary, budget and allocation values.

The SQL implementation includes:
- Selection queries.
- Projection queries.
- Cartesian products.
- Equi joins.
- Natural joins.
- Union.
- Intersection.
- Difference.
- Common table expressions.
- Relational division.
- Aggregation.
- Validation functions.
- Audit triggers.
- Stored procedures.
- Transaction handling.
- Execution plan analysis.

The employee salary trigger records changes in an audit table.

The stored procedure validates salary updates and rejects nonexistent employee identifiers.

The transaction example demonstrates a savepoint and rollback.

## 13. Query Optimization

Relational algebra provides a mathematical foundation for database query optimization.

### 13.1 Selection Pushdown

A selection should generally be performed as early as possible when doing so reduces intermediate data without changing the result.

Instead of joining all employees with departments and filtering afterward, filter eligible employees first.

### 13.2 Projection Pushdown

Retrieve only the attributes required by subsequent operations.

This reduces:
- Memory consumption.
- Intermediate tuple width.
- Data transfer.
- Processing overhead.

### 13.3 Join Strategy

Common join strategies include:

| Strategy | Characteristics |
|---|---|
| Nested-loop join | Compares tuple pairs |
| Hash join | Uses a hash index for matching |
| Sort-merge join | Sorts relations on join attributes |
| Index nested-loop join | Uses an existing index for lookups |

Hash joins are suitable for many equality joins. Sort-merge joins can be useful when relations are already ordered.

### 13.4 Set Operation Costs

For hash-based implementations, union, intersection and difference generally require linear expected processing time relative to the input sizes.

Ordered-set implementations can use sorting or ordered structures, with additional logarithmic or linear traversal costs depending on the representation.

Duplicate elimination has a cost and should not be performed unnecessarily when bag semantics are intentionally required.

## 14. Validation and Failure Handling

The implementations explicitly handle common errors.

| Failure condition | Handling |
|---|---|
| Empty schema | Reject relation construction |
| Duplicate attribute names | Reject schema |
| Incorrect tuple length | Reject tuple |
| Unknown projection attribute | Raise validation exception |
| Duplicate projection attributes | Reject request |
| Incompatible union schemas | Reject operation |
| Incompatible intersection schemas | Reject operation |
| Incompatible difference schemas | Reject operation |
| Cartesian product name collision | Reject ambiguous schema |
| Invalid selection predicate | Report execution failure |
| Missing database reference | Foreign-key violation |
| Negative salary | Check-constraint violation |
| Duplicate email | Unique-constraint violation |

The examples use non-NULL values for simplicity. The PostgreSQL implementation uses database constraints and explicit SQL conditions to enforce its domain rules.

## 15. Security and Production Considerations

Relational algebra defines data operations, not a complete security model.

Production database systems must also enforce:

- Authentication.
- Authorization.
- Role-based permissions.
- Least-privilege access.
- Parameterized SQL.
- Transaction isolation.
- Sensitive attribute restrictions.
- Audit logging.
- Controlled access to stored procedures.
- Resource and query limits.

The PostgreSQL demonstration uses a dedicated schema, primary keys, foreign keys, constraints and an audit trigger.

The in-memory implementations are educational engines. They do not provide database persistence, concurrent transaction isolation, SQL parsing or production-grade resource management.

The JavaScript implementation uses JSON-based tuple keys and therefore targets primitive educational datasets. A production engine would require canonical typed key encoding.

The C++ implementation uses an ordered set, which provides deterministic ordering and safe value comparison for the supported types. Its ordering is an implementation detail, not a mathematical property of relations.

## 16. Complexity Reference

Let:

- M represent the number of tuples in relation R.
- N represent the number of tuples in relation S.
- K represent the number of resulting tuples.

| Operation | Typical implementation | Expected complexity |
|---|---|---|
| Selection | Sequential scan | O(M) |
| Projection | Hash-based duplicate removal | O(M) expected |
| Union | Hash-based set construction | O(M + N) expected |
| Intersection | Hash membership lookup | O(M + N) expected |
| Difference | Hash membership lookup | O(M + N) expected |
| Cartesian product | Nested loops | O(M × N) |
| Hash join | Build and probe | O(M + N + K) expected |

These estimates exclude the cost of copying large tuple values and assume suitable hashing behavior.

The SQL database may select different execution strategies based on statistics, indexes, memory availability and estimated cardinalities.

## 17. Practical Query Workflow

The implementations demonstrate the following relational processing sequence:

Employee and Department Relations

    Employee
        |
        v
    Selection
        |
        v
    Natural Join
        |
        v
    Projection
        |
        v
    Final Relation

Set comparison follows a separate workflow:

    Relation R       Relation S
         |                |
         +-------+--------+
                 |
          Schema Validation
                 |
          +------+------+------+
          |      |      |      |
          v      v      v      v
        Union  Intersect Difference
                 |
                 v
          Result Relation

Each operator has a defined mathematical purpose. Their composition provides a systematic foundation for database query formulation, execution planning and optimization.

## 18. Execution Requirements

| File | Runtime |
|---|---|
| Python | Python 3.10 or later |
| JavaScript | Node.js 18 or later |
| C++17 | C++ compiler supporting C++17 |
| Java | Java 17 |
| PostgreSQL | PostgreSQL 14 or later |

The Python and JavaScript programs use only standard-library functionality.

The C++ implementation requires no external library.

The Java implementation uses only the Java standard library.

The SQL script creates its own schema, tables, indexes, views, functions, procedure, trigger and sample data.

The five implementations provide independent demonstrations of relational algebra using the same fundamental employee and department domain.

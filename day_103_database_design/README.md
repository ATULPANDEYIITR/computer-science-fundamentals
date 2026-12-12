# Database Design: University Course Registration System

## 1. Project Overview

This project demonstrates relational database design through a University Course Registration System.

The system manages:
- Academic departments.
- Students.
- Instructors.
- Courses.
- Course sections.
- Student enrollments.

The objective is to demonstrate how real-world requirements are translated into entities, attributes, relationships, ER diagrams, and relational database schemas.

Four programming languages and PostgreSQL are used to demonstrate the same database design concepts independently.

## 2. Problem Statement

A university needs a centralized database to manage students, instructors, academic departments, courses, course sections, and student registrations.

The database must ensure:

1. Every student belongs to a department.
2. Every instructor belongs to a department.
3. Every course belongs to a department.
4. A course can have multiple sections.
5. An instructor can teach multiple sections.
6. Students can enroll in multiple course sections.
7. A student cannot enroll twice in the same section.
8. Enrollment records must reference valid students and sections.
9. Grades must remain within the permitted range.
10. Section capacity must be positive and bounded.

The solution uses a relational database model with primary keys, foreign keys, unique constraints, and check constraints.

## 3. Database Entities

The database contains six entities.

| Entity | Purpose | Primary Key |
|---|---|---|
| Department | Stores academic departments | department_id |
| Student | Stores student information | student_id |
| Instructor | Stores instructor information | instructor_id |
| Course | Stores course information | course_id |
| CourseSection | Stores individual course offerings | section_id |
| Enrollment | Stores student registration records | enrollment_id |

### 3.1 Department

Attributes:
- department_id
- department_name
- location

The department entity maintains information about academic departments.

### 3.2 Student

Attributes:
- student_id
- first_name
- last_name
- email
- department_id

The department_id attribute references Department.

### 3.3 Instructor

Attributes:
- instructor_id
- instructor_name
- email
- department_id

The department_id attribute references Department.

### 3.4 Course

Attributes:
- course_id
- course_name
- credits
- department_id

Each course belongs to one academic department.

### 3.5 CourseSection

Attributes:
- section_id
- course_id
- instructor_id
- semester
- academic_year
- capacity

A course section represents an actual offering of a course during an academic semester.

### 3.6 Enrollment

Attributes:
- enrollment_id
- student_id
- section_id
- enrollment_date
- grade

Enrollment connects students with course sections.

It resolves the many-to-many relationship between Student and CourseSection.

## 4. Entity Relationship Diagram

The logical ER diagram is represented using Mermaid ER notation.

    erDiagram
        Department ||--o{ Student : contains
        Department ||--o{ Instructor : employs
        Department ||--o{ Course : offers
        Course ||--o{ CourseSection : contains
        Instructor ||--o{ CourseSection : teaches
        Student ||--o{ Enrollment : registers
        CourseSection ||--o{ Enrollment : receives

        Department {
            bigint department_id PK
            varchar department_name
            varchar location
        }

        Student {
            bigint student_id PK
            varchar first_name
            varchar last_name
            varchar email
            bigint department_id FK
        }

        Instructor {
            bigint instructor_id PK
            varchar instructor_name
            varchar email
            bigint department_id FK
        }

        Course {
            bigint course_id PK
            varchar course_name
            smallint credits
            bigint department_id FK
        }

        CourseSection {
            bigint section_id PK
            bigint course_id FK
            bigint instructor_id FK
            varchar semester
            smallint academic_year
            integer capacity
        }

        Enrollment {
            bigint enrollment_id PK
            bigint student_id FK
            bigint section_id FK
            date enrollment_date
            numeric grade
        }

The diagram describes the logical structure. The executable PostgreSQL schema provides the actual database constraints and data types.

## 5. Relationships and Cardinality

| Relationship | Cardinality | Explanation |
|---|---|---|
| Department to Student | 1:N | One department has multiple students |
| Department to Instructor | 1:N | One department employs multiple instructors |
| Department to Course | 1:N | One department offers multiple courses |
| Course to CourseSection | 1:N | One course can have multiple sections |
| Instructor to CourseSection | 1:N | One instructor can teach multiple sections |
| Student to Enrollment | 1:N | One student can have multiple enrollment records |
| CourseSection to Enrollment | 1:N | One section can receive multiple enrollment records |

### Understanding Cardinality

**One-to-One (1:1)**

One record in an entity is associated with at most one record in another entity.

**One-to-Many (1:N)**

One record in the parent entity can be associated with multiple records in the child entity.

**Many-to-Many (N:M)**

Multiple records in one entity can be associated with multiple records in another entity.

The Student-to-CourseSection relationship is logically many-to-many.

The Enrollment entity converts this relationship into two one-to-many relationships.

## 6. Relational Schema

The relational schema is:

- Department(department_id PK, department_name, location)
- Student(student_id PK, first_name, last_name, email, department_id FK)
- Instructor(instructor_id PK, instructor_name, email, department_id FK)
- Course(course_id PK, course_name, credits, department_id FK)
- CourseSection(section_id PK, course_id FK, instructor_id FK, semester, academic_year, capacity)
- Enrollment(enrollment_id PK, student_id FK, section_id FK, enrollment_date, grade)

### Primary Keys

Primary keys uniquely identify individual records.

All six entities have independent primary keys.

### Foreign Keys

Foreign keys enforce referential integrity.

The foreign key relationships are:

- Student.department_id → Department.department_id
- Instructor.department_id → Department.department_id
- Course.department_id → Department.department_id
- CourseSection.course_id → Course.course_id
- CourseSection.instructor_id → Instructor.instructor_id
- Enrollment.student_id → Student.student_id
- Enrollment.section_id → CourseSection.section_id

### Unique Constraints

The design enforces:
- Unique department names.
- Unique student email addresses.
- Unique instructor email addresses.
- Unique student and section combinations in Enrollment.
- Unique course names within each department.
- Unique course, semester, and academic-year combinations for course sections.

## 7. Normalization

The design follows relational normalization principles.

### First Normal Form (1NF)

- Each column contains an atomic value.
- No repeating groups are stored in individual records.
- Each entity has a primary key.

### Second Normal Form (2NF)

- The schema uses single-column primary keys.
- Non-key attributes depend on the complete primary key.
- Enrollment information is separated from Student and CourseSection.

### Third Normal Form (3NF)

- Department information is stored independently.
- Student records reference departments instead of repeating department details.
- Instructor records reference departments.
- Course details are separated from course-section details.
- Enrollment records store registration-specific information.

This separation reduces duplication and update anomalies.

## 8. Implementation Details

### Python 3

Implementation uses:
- Classes and dataclasses.
- Immutable entity and relationship definitions.
- Lists and tuples.
- Dictionary-based entity lookup.
- Set-based duplicate detection.
- Exception handling.
- Mermaid ER diagram generation.

Execution:

    python database_designer.py

### JavaScript

Implementation uses:
- ES6 classes.
- Arrays and objects.
- Map for entity lookup.
- Set for uniqueness validation.
- Regular expressions.
- Error handling.

Execution:

    node database_designer.js

### C++17

Implementation uses:
- Structures.
- Classes and encapsulation.
- STL vectors.
- unordered_map.
- unordered_set.
- Set-based cardinality validation.
- Exception handling.

Compilation:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic database_designer.cpp -o database_designer

Execution:

    ./database_designer

On Windows:

    database_designer.exe

### Java 17

Implementation uses:
- Object-oriented programming.
- Classes and constructors.
- ArrayList.
- List.of().
- HashMap.
- HashSet.
- StringBuilder.
- Exception handling.

Compilation:

    javac DatabaseDesigner.java

Execution:

    java DatabaseDesigner

### PostgreSQL

The SQL implementation creates:
- A dedicated university schema.
- Six relational tables.
- Primary and foreign keys.
- Unique constraints.
- Check constraints.
- Performance indexes.
- Reporting views.
- Sample records.
- Verification queries.

Execution:

    psql -U postgres -d your_database -f database_design.sql

The PostgreSQL user must have permission to create schemas and tables.

## 9. Validation and Security

The implementations validate:
- Entity names.
- Attribute names.
- Duplicate entity definitions.
- Duplicate attributes.
- Primary-key existence.
- Relationship references.
- Relationship cardinality.
- Valid schema structure.

The PostgreSQL implementation provides additional database-level protection.

### Database Integrity

- NOT NULL prevents missing mandatory values.
- PRIMARY KEY prevents duplicate identifiers.
- FOREIGN KEY prevents invalid references.
- UNIQUE prevents duplicate business identifiers.
- CHECK prevents invalid values.
- ON DELETE RESTRICT prevents accidental deletion of referenced records.
- ON UPDATE CASCADE preserves references when identifiers change.

### Security Considerations

For production deployment:

1. Use separate application and database accounts.
2. Apply least-privilege database permissions.
3. Use parameterized SQL queries.
4. Avoid exposing database credentials in source code.
5. Use encrypted database connections.
6. Restrict network access to the database.
7. Maintain regular backups.
8. Audit sensitive database operations.
9. Apply schema migrations through controlled deployment processes.
10. Validate data at both application and database levels.

The SQL script establishes structural protections. Authentication, authorization, and connection security must be configured separately.

## 10. Performance Considerations

Indexes are created on frequently referenced foreign-key columns.

Important indexes include:

- student.department_id
- instructor.department_id
- course.department_id
- course_section.course_id
- course_section.instructor_id
- enrollment.student_id
- enrollment.section_id
- enrollment.enrollment_date

These indexes improve common filtering and joining operations.

The reporting views provide reusable query definitions for enrollment details and course-section capacity.

The enrollment uniqueness constraint prevents duplicate registration records.

## 11. Complexity Analysis

Let:

- E = number of entities.
- A = total number of attributes.
- R = number of relationships.

### Schema Validation

| Operation | Time Complexity |
|---|---|
| Entity uniqueness validation | O(E) average |
| Attribute uniqueness validation | O(A) average |
| Primary-key validation | O(E) average |
| Relationship validation | O(R) average |
| Complete validation | O(E + A + R) average |

The average complexities assume hash-based lookup.

### ER Diagram Generation

Time complexity:

    O(E + A + R)

Space complexity:

    O(E + A + R)

The output size grows linearly with the number of entities, attributes, and relationships.

### PostgreSQL Operations

- Primary-key lookups: approximately O(log N) with B-tree indexes.
- Indexed foreign-key lookups: approximately O(log N).
- Unique constraint checks: approximately O(log N).
- Full-table scans: O(N).
- Join complexity depends on table sizes, available indexes, and the selected query execution plan.

## 12. Edge Cases

The design addresses:

1. Duplicate entity definitions.
2. Duplicate attribute names within an entity.
3. Missing primary keys.
4. Invalid entity references.
5. Invalid cardinality definitions.
6. Duplicate student email addresses.
7. Duplicate instructor email addresses.
8. Duplicate course registrations.
9. Invalid academic semesters.
10. Invalid credit values.
11. Invalid enrollment grades.
12. Invalid section capacities.
13. Deletion of referenced records.

An additional production requirement is enforcing section capacity during concurrent enrollment operations. A database transaction with appropriate row locking or another concurrency-safe reservation mechanism is required. A reporting view alone does not prevent over-enrollment.

## 13. Expected Project Structure

    database-design/
    |
    |-- database_designer.py
    |-- database_designer.js
    |-- database_designer.cpp
    |-- DatabaseDesigner.java
    |-- database_design.sql
    |
    |-- README.md

## 14. Technical Learning Outcomes

After completing this project, the learner should understand:

1. Database design fundamentals.
2. Entity identification.
3. Entity attributes.
4. Primary keys.
5. Foreign keys.
6. One-to-one relationships.
7. One-to-many relationships.
8. Many-to-many relationships.
9. ER diagram construction.
10. Relational schema design.
11. Database normalization.
12. Referential integrity.
13. SQL constraints.
14. Database indexing.
15. Schema validation.
16. Database performance considerations.
17. Cross-language implementation of database models.

## 15. Future Extensions

Potential extensions include:

- Examination management.
- Attendance management.
- Assignment management.
- Student fee management.
- Course prerequisites.
- Multiple instructors per section.
- Waitlists.
- Role-based access control.
- Audit logging.
- Database migration management.
- REST API integration.
- Automated database testing.
- Database backup and recovery.

## 16. Conclusion

This project demonstrates the complete database design process, from identifying real-world entities to defining relationships, cardinalities, ER diagrams, relational schemas, and database constraints.

The six implementations provide independent representations of the same university database design using Python, JavaScript, C++17, Java 17, and PostgreSQL.

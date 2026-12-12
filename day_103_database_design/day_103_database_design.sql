/*
===============================================================
DATABASE DESIGN: UNIVERSITY COURSE REGISTRATION SYSTEM
PostgreSQL 14+ compatible
===============================================================

Entities:
    1. Department
    2. Student
    3. Instructor
    4. Course
    5. CourseSection
    6. Enrollment

Features:
    - Primary keys
    - Foreign keys
    - One-to-many relationships
    - Unique constraints
    - Check constraints
    - Referential integrity
    - Indexes
    - Transaction-safe sample data
    - Reporting views
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS university;

SET LOCAL search_path TO university, public;

-- =============================================================
-- 1. DEPARTMENT ENTITY
-- =============================================================

CREATE TABLE department (
    department_id BIGINT GENERATED ALWAYS AS IDENTITY,
    department_name VARCHAR(120) NOT NULL,
    location VARCHAR(150),

    CONSTRAINT pk_department
        PRIMARY KEY (department_id),

    CONSTRAINT uq_department_name
        UNIQUE (department_name),

    CONSTRAINT ck_department_name
        CHECK (LENGTH(TRIM(department_name)) > 0)
);

-- =============================================================
-- 2. STUDENT ENTITY
-- =============================================================

CREATE TABLE student (
    student_id BIGINT GENERATED ALWAYS AS IDENTITY,
    first_name VARCHAR(80) NOT NULL,
    last_name VARCHAR(80) NOT NULL,
    email VARCHAR(255) NOT NULL,
    department_id BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_student
        PRIMARY KEY (student_id),

    CONSTRAINT uq_student_email
        UNIQUE (email),

    CONSTRAINT fk_student_department
        FOREIGN KEY (department_id)
        REFERENCES department(department_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT ck_student_first_name
        CHECK (LENGTH(TRIM(first_name)) > 0),

    CONSTRAINT ck_student_last_name
        CHECK (LENGTH(TRIM(last_name)) > 0),

    CONSTRAINT ck_student_email
        CHECK (
            email = TRIM(email)
            AND email ~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'
        )
);

-- =============================================================
-- 3. INSTRUCTOR ENTITY
-- =============================================================

CREATE TABLE instructor (
    instructor_id BIGINT GENERATED ALWAYS AS IDENTITY,
    instructor_name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL,
    department_id BIGINT NOT NULL,

    CONSTRAINT pk_instructor
        PRIMARY KEY (instructor_id),

    CONSTRAINT uq_instructor_email
        UNIQUE (email),

    CONSTRAINT fk_instructor_department
        FOREIGN KEY (department_id)
        REFERENCES department(department_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT ck_instructor_name
        CHECK (LENGTH(TRIM(instructor_name)) > 0),

    CONSTRAINT ck_instructor_email
        CHECK (
            email = TRIM(email)
            AND email ~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'
        )
);

-- =============================================================
-- 4. COURSE ENTITY
-- =============================================================

CREATE TABLE course (
    course_id BIGINT GENERATED ALWAYS AS IDENTITY,
    course_name VARCHAR(150) NOT NULL,
    credits SMALLINT NOT NULL,
    department_id BIGINT NOT NULL,

    CONSTRAINT pk_course
        PRIMARY KEY (course_id),

    CONSTRAINT uq_course_name_department
        UNIQUE (course_name, department_id),

    CONSTRAINT fk_course_department
        FOREIGN KEY (department_id)
        REFERENCES department(department_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT ck_course_name
        CHECK (LENGTH(TRIM(course_name)) > 0),

    CONSTRAINT ck_course_credits
        CHECK (credits BETWEEN 1 AND 10)
);

-- =============================================================
-- 5. COURSE SECTION ENTITY
-- =============================================================

CREATE TABLE course_section (
    section_id BIGINT GENERATED ALWAYS AS IDENTITY,
    course_id BIGINT NOT NULL,
    instructor_id BIGINT NOT NULL,
    semester VARCHAR(20) NOT NULL,
    academic_year SMALLINT NOT NULL,
    capacity INTEGER NOT NULL,

    CONSTRAINT pk_course_section
        PRIMARY KEY (section_id),

    CONSTRAINT uq_course_section
        UNIQUE (
            course_id,
            semester,
            academic_year
        ),

    CONSTRAINT fk_section_course
        FOREIGN KEY (course_id)
        REFERENCES course(course_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT fk_section_instructor
        FOREIGN KEY (instructor_id)
        REFERENCES instructor(instructor_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT ck_section_semester
        CHECK (
            semester IN (
                'SPRING',
                'SUMMER',
                'AUTUMN',
                'WINTER'
            )
        ),

    CONSTRAINT ck_section_year
        CHECK (academic_year BETWEEN 2000 AND 2200),

    CONSTRAINT ck_section_capacity
        CHECK (capacity BETWEEN 1 AND 1000)
);

-- =============================================================
-- 6. ENROLLMENT ENTITY
-- =============================================================

CREATE TABLE enrollment (
    enrollment_id BIGINT GENERATED ALWAYS AS IDENTITY,
    student_id BIGINT NOT NULL,
    section_id BIGINT NOT NULL,
    enrollment_date DATE NOT NULL DEFAULT CURRENT_DATE,
    grade NUMERIC(5, 2),

    CONSTRAINT pk_enrollment
        PRIMARY KEY (enrollment_id),

    CONSTRAINT uq_student_section
        UNIQUE (student_id, section_id),

    CONSTRAINT fk_enrollment_student
        FOREIGN KEY (student_id)
        REFERENCES student(student_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT fk_enrollment_section
        FOREIGN KEY (section_id)
        REFERENCES course_section(section_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT ck_enrollment_grade
        CHECK (grade IS NULL OR grade BETWEEN 0 AND 100)
);

-- =============================================================
-- 7. PERFORMANCE INDEXES
-- =============================================================

CREATE INDEX idx_student_department
    ON student(department_id);

CREATE INDEX idx_instructor_department
    ON instructor(department_id);

CREATE INDEX idx_course_department
    ON course(department_id);

CREATE INDEX idx_section_course
    ON course_section(course_id);

CREATE INDEX idx_section_instructor
    ON course_section(instructor_id);

CREATE INDEX idx_enrollment_student
    ON enrollment(student_id);

CREATE INDEX idx_enrollment_section
    ON enrollment(section_id);

CREATE INDEX idx_enrollment_date
    ON enrollment(enrollment_date);

-- =============================================================
-- 8. REPORTING VIEW
-- =============================================================

CREATE VIEW enrollment_details AS
SELECT
    e.enrollment_id,
    s.student_id,
    s.first_name,
    s.last_name,
    s.email AS student_email,
    c.course_id,
    c.course_name,
    cs.section_id,
    cs.semester,
    cs.academic_year,
    i.instructor_name,
    e.enrollment_date,
    e.grade
FROM enrollment e
JOIN student s
    ON s.student_id = e.student_id
JOIN course_section cs
    ON cs.section_id = e.section_id
JOIN course c
    ON c.course_id = cs.course_id
JOIN instructor i
    ON i.instructor_id = cs.instructor_id;

-- =============================================================
-- 9. ENROLLMENT CAPACITY REPORTING VIEW
-- =============================================================

CREATE VIEW section_enrollment_summary AS
SELECT
    cs.section_id,
    c.course_name,
    cs.semester,
    cs.academic_year,
    cs.capacity,
    COUNT(e.enrollment_id)::INTEGER AS enrolled_students,
    (
        cs.capacity - COUNT(e.enrollment_id)
    )::INTEGER AS available_seats
FROM course_section cs
JOIN course c
    ON c.course_id = cs.course_id
LEFT JOIN enrollment e
    ON e.section_id = cs.section_id
GROUP BY
    cs.section_id,
    c.course_name,
    cs.semester,
    cs.academic_year,
    cs.capacity;

-- =============================================================
-- 10. SAMPLE DATA
-- =============================================================

INSERT INTO department (
    department_name,
    location
)
VALUES
    ('Computer Science', 'Block A'),
    ('Information Technology', 'Block B');

INSERT INTO student (
    first_name,
    last_name,
    email,
    department_id
)
SELECT
    'Atul',
    'Pandey',
    'atul@example.edu',
    department_id
FROM department
WHERE department_name = 'Computer Science';

INSERT INTO instructor (
    instructor_name,
    email,
    department_id
)
SELECT
    'Dr. Sharma',
    'sharma@example.edu',
    department_id
FROM department
WHERE department_name = 'Computer Science';

INSERT INTO course (
    course_name,
    credits,
    department_id
)
SELECT
    'Database Management Systems',
    4,
    department_id
FROM department
WHERE department_name = 'Computer Science';

INSERT INTO course_section (
    course_id,
    instructor_id,
    semester,
    academic_year,
    capacity
)
SELECT
    c.course_id,
    i.instructor_id,
    'AUTUMN',
    2026,
    60
FROM course c
CROSS JOIN instructor i
WHERE c.course_name = 'Database Management Systems'
  AND i.email = 'sharma@example.edu';

INSERT INTO enrollment (
    student_id,
    section_id
)
SELECT
    s.student_id,
    cs.section_id
FROM student s
CROSS JOIN course_section cs
WHERE s.email = 'atul@example.edu'
  AND cs.semester = 'AUTUMN'
  AND cs.academic_year = 2026;

COMMIT;

-- =============================================================
-- 11. VERIFICATION QUERIES
-- =============================================================

-- Display all entities and their attributes.
SELECT
    table_name,
    column_name,
    data_type,
    is_nullable
FROM information_schema.columns
WHERE table_schema = 'university'
ORDER BY table_name, ordinal_position;

-- Display registered relationships through foreign keys.
SELECT
    tc.table_name AS source_entity,
    kcu.column_name AS source_attribute,
    ccu.table_name AS target_entity,
    ccu.column_name AS target_attribute,
    tc.constraint_name
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
    ON tc.constraint_name = kcu.constraint_name
   AND tc.constraint_schema = kcu.constraint_schema
JOIN information_schema.constraint_column_usage ccu
    ON ccu.constraint_name = tc.constraint_name
   AND ccu.constraint_schema = tc.constraint_schema
WHERE tc.constraint_type = 'FOREIGN KEY'
  AND tc.table_schema = 'university'
ORDER BY tc.table_name;

-- Display enrollment information.
SELECT *
FROM university.enrollment_details;

-- Display section capacity.
SELECT *
FROM university.section_enrollment_summary;

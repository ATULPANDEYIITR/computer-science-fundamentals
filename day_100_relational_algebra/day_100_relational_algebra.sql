-- ============================================================
-- RELATIONAL ALGEBRA DATABASE IMPLEMENTATION
-- PostgreSQL 14+
--
-- Operations:
-- 1. Selection
-- 2. Projection
-- 3. Cartesian product
-- 4. Natural and equi joins
-- 5. Union
-- 6. Intersection
-- 7. Set difference
--
-- Additional mechanisms:
-- - Schema and tuple integrity
-- - Referential integrity
-- - Views
-- - SQL functions
-- - Stored procedures
-- - Triggers
-- - Transaction processing
-- - Query optimization indexes
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS relational_lab;

SET search_path TO relational_lab, public;

-- ------------------------------------------------------------
-- 1. DOMAIN MODEL
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS department (
    department_id INTEGER PRIMARY KEY,
    department_name VARCHAR(100) NOT NULL UNIQUE,
    location VARCHAR(100) NOT NULL,
    annual_budget NUMERIC(15, 2) NOT NULL
        CHECK (annual_budget >= 0)
);

CREATE TABLE IF NOT EXISTS employee (
    employee_id INTEGER PRIMARY KEY,
    employee_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    department_id INTEGER NOT NULL,
    salary NUMERIC(12, 2) NOT NULL
        CHECK (salary >= 0),
    employment_status VARCHAR(20) NOT NULL
        CHECK (
            employment_status IN (
                'ACTIVE',
                'INACTIVE',
                'SUSPENDED'
            )
        ),
    joining_date DATE NOT NULL,
    FOREIGN KEY (department_id)
        REFERENCES department(department_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS project (
    project_id INTEGER PRIMARY KEY,
    project_name VARCHAR(150) NOT NULL UNIQUE,
    department_id INTEGER NOT NULL,
    project_budget NUMERIC(15, 2) NOT NULL
        CHECK (project_budget >= 0),
    project_status VARCHAR(20) NOT NULL
        CHECK (
            project_status IN (
                'PLANNED',
                'ACTIVE',
                'COMPLETED',
                'CANCELLED'
            )
        ),
    FOREIGN KEY (department_id)
        REFERENCES department(department_id)
        ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS employee_project (
    employee_id INTEGER NOT NULL,
    project_id INTEGER NOT NULL,
    assigned_on DATE NOT NULL DEFAULT CURRENT_DATE,
    allocation_percent NUMERIC(5, 2) NOT NULL
        CHECK (
            allocation_percent > 0
            AND allocation_percent <= 100
        ),
    PRIMARY KEY (employee_id, project_id),
    FOREIGN KEY (employee_id)
        REFERENCES employee(employee_id)
        ON DELETE CASCADE,
    FOREIGN KEY (project_id)
        REFERENCES project(project_id)
        ON DELETE CASCADE
);

-- ------------------------------------------------------------
-- 2. INDEXES
-- ------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_employee_department
    ON employee(department_id);

CREATE INDEX IF NOT EXISTS idx_employee_salary
    ON employee(salary);

CREATE INDEX IF NOT EXISTS idx_employee_status_department
    ON employee(employment_status, department_id);

CREATE INDEX IF NOT EXISTS idx_project_department
    ON project(department_id);

CREATE INDEX IF NOT EXISTS idx_employee_project_project
    ON employee_project(project_id);

CREATE INDEX IF NOT EXISTS idx_employee_joining_date
    ON employee(joining_date);

-- ------------------------------------------------------------
-- 3. SAMPLE DATA
-- ------------------------------------------------------------

INSERT INTO department (
    department_id,
    department_name,
    location,
    annual_budget
)
VALUES
    (10, 'Engineering', 'Lucknow', 5000000),
    (20, 'Research', 'Delhi', 6500000),
    (30, 'Cybersecurity', 'Noida', 4000000),
    (40, 'Operations', 'Mumbai', 3000000)
ON CONFLICT (department_id) DO NOTHING;

INSERT INTO employee (
    employee_id,
    employee_name,
    email,
    department_id,
    salary,
    employment_status,
    joining_date
)
VALUES
    (101, 'Amit', 'amit@example.org', 10, 85000, 'ACTIVE', '2022-01-10'),
    (102, 'Neha', 'neha@example.org', 20, 95000, 'ACTIVE', '2021-05-15'),
    (103, 'Rahul', 'rahul@example.org', 10, 72000, 'ACTIVE', '2023-03-20'),
    (104, 'Priya', 'priya@example.org', 30, 110000, 'ACTIVE', '2020-07-12'),
    (105, 'Sara', 'sara@example.org', 20, 88000, 'INACTIVE', '2022-09-01'),
    (106, 'Vikram', 'vikram@example.org', 40, 65000, 'ACTIVE', '2024-02-11'),
    (107, 'Kiran', 'kiran@example.org', 30, 78000, 'SUSPENDED', '2023-06-01')
ON CONFLICT (employee_id) DO NOTHING;

INSERT INTO project (
    project_id,
    project_name,
    department_id,
    project_budget,
    project_status
)
VALUES
    (501, 'Secure Infrastructure', 30, 1500000, 'ACTIVE'),
    (502, 'Data Platform', 20, 2000000, 'ACTIVE'),
    (503, 'Cloud Modernization', 10, 2500000, 'PLANNED'),
    (504, 'Operations Automation', 40, 900000, 'COMPLETED')
ON CONFLICT (project_id) DO NOTHING;

INSERT INTO employee_project (
    employee_id,
    project_id,
    allocation_percent
)
VALUES
    (101, 503, 60),
    (102, 502, 80),
    (103, 503, 40),
    (104, 501, 75),
    (105, 502, 50),
    (106, 504, 100)
ON CONFLICT (employee_id, project_id) DO NOTHING;

-- ------------------------------------------------------------
-- 4. RELATIONAL ALGEBRA OPERATOR FUNCTIONS
-- ------------------------------------------------------------

-- Selection:
-- sigma predicate (R)
--
-- SQL equivalent: WHERE.

CREATE OR REPLACE FUNCTION select_high_salary(
    minimum_salary NUMERIC
)
RETURNS TABLE (
    employee_id INTEGER,
    employee_name VARCHAR,
    department_id INTEGER,
    salary NUMERIC
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        e.employee_id,
        e.employee_name,
        e.department_id,
        e.salary
    FROM relational_lab.employee AS e
    WHERE e.salary >= minimum_salary
      AND e.employment_status = 'ACTIVE';
$$;

-- Projection:
-- pi attributes (R)
--
-- SQL SELECT DISTINCT implements set projection.

CREATE OR REPLACE FUNCTION project_employee_names()
RETURNS TABLE (
    employee_name VARCHAR
)
LANGUAGE SQL
STABLE
AS $$
    SELECT DISTINCT e.employee_name
    FROM relational_lab.employee AS e;
$$;

-- Union:
-- R UNION S.
--
-- EXCEPT and INTERSECT are also available as native SQL
-- set operators.

CREATE OR REPLACE FUNCTION union_active_and_inactive()
RETURNS TABLE (
    employee_id INTEGER,
    employee_name VARCHAR
)
LANGUAGE SQL
STABLE
AS $$
    SELECT e.employee_id, e.employee_name
    FROM relational_lab.employee AS e
    WHERE e.employment_status = 'ACTIVE'

    UNION

    SELECT e.employee_id, e.employee_name
    FROM relational_lab.employee AS e
    WHERE e.employment_status = 'INACTIVE';
$$;

-- ------------------------------------------------------------
-- 5. RELATIONAL VIEWS
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW active_employees AS
SELECT
    employee_id,
    employee_name,
    department_id,
    salary
FROM employee
WHERE employment_status = 'ACTIVE';

CREATE OR REPLACE VIEW employee_department_view AS
SELECT
    e.employee_id,
    e.employee_name,
    e.salary,
    d.department_id,
    d.department_name,
    d.location
FROM employee AS e
INNER JOIN department AS d
    ON e.department_id = d.department_id;

CREATE OR REPLACE VIEW employee_project_view AS
SELECT
    e.employee_id,
    e.employee_name,
    p.project_id,
    p.project_name,
    ep.allocation_percent
FROM employee AS e
INNER JOIN employee_project AS ep
    ON ep.employee_id = e.employee_id
INNER JOIN project AS p
    ON p.project_id = ep.project_id;

-- ------------------------------------------------------------
-- 6. SELECTION
-- ------------------------------------------------------------

-- Sigma salary >= 85000 (Employee).

SELECT *
FROM employee
WHERE salary >= 85000;

-- Multiple selection predicates.

SELECT
    employee_id,
    employee_name,
    salary
FROM employee
WHERE salary >= 80000
  AND employment_status = 'ACTIVE';

-- Selection pushdown:
-- Filter employees before joining departments.

SELECT
    e.employee_id,
    e.employee_name,
    d.department_name
FROM (
    SELECT *
    FROM employee
    WHERE salary >= 85000
      AND employment_status = 'ACTIVE'
) AS e
INNER JOIN department AS d
    ON e.department_id = d.department_id;

-- ------------------------------------------------------------
-- 7. PROJECTION
-- ------------------------------------------------------------

-- Pi employee_name, salary (Employee).

SELECT DISTINCT
    employee_name,
    salary
FROM employee;

-- Projection removes duplicate tuples.

SELECT DISTINCT department_id
FROM employee;

-- ------------------------------------------------------------
-- 8. CARTESIAN PRODUCT
-- ------------------------------------------------------------

-- Every employee paired with every project.
-- This operation can generate |R| * |S| tuples.

SELECT
    e.employee_name,
    p.project_name
FROM employee AS e
CROSS JOIN project AS p
ORDER BY e.employee_id, p.project_id;

-- ------------------------------------------------------------
-- 9. EQUI JOIN
-- ------------------------------------------------------------

SELECT
    e.employee_id,
    e.employee_name,
    d.department_name
FROM employee AS e
INNER JOIN department AS d
    ON e.department_id = d.department_id;

-- ------------------------------------------------------------
-- 10. NATURAL JOIN
-- ------------------------------------------------------------

-- PostgreSQL matches every identically named column.
-- Explicit joins are safer for production schemas because
-- unrelated same-name columns can otherwise become join keys.

SELECT
    employee_id,
    employee_name,
    department_name
FROM employee
NATURAL JOIN department;

-- ------------------------------------------------------------
-- 11. UNION
-- ------------------------------------------------------------

-- Both queries must return compatible column counts
-- and compatible data types.

SELECT employee_id, employee_name
FROM employee
WHERE department_id = 10

UNION

SELECT employee_id, employee_name
FROM employee
WHERE department_id = 20;

-- UNION ALL retains duplicates.
SELECT employee_id, employee_name
FROM employee
WHERE department_id = 10

UNION ALL

SELECT employee_id, employee_name
FROM employee
WHERE department_id = 20;

-- ------------------------------------------------------------
-- 12. INTERSECTION
-- ------------------------------------------------------------

-- Employees who belong to the selected salary group
-- and the active employee group.

SELECT employee_id, employee_name
FROM employee
WHERE salary >= 85000

INTERSECT

SELECT employee_id, employee_name
FROM employee
WHERE employment_status = 'ACTIVE';

-- ------------------------------------------------------------
-- 13. SET DIFFERENCE
-- ------------------------------------------------------------

-- Active employees excluding employees with salary >= 85000.

SELECT employee_id, employee_name
FROM employee
WHERE employment_status = 'ACTIVE'

EXCEPT

SELECT employee_id, employee_name
FROM employee
WHERE salary >= 85000;

-- ------------------------------------------------------------
-- 14. COMMON RELATIONAL EXPRESSIONS
-- ------------------------------------------------------------

-- CTE composition:
-- Selection -> Join -> Projection.

WITH selected_employees AS (
    SELECT
        employee_id,
        employee_name,
        department_id
    FROM employee
    WHERE salary >= 80000
      AND employment_status = 'ACTIVE'
),
joined_employees AS (
    SELECT
        s.employee_id,
        s.employee_name,
        d.department_name
    FROM selected_employees AS s
    INNER JOIN department AS d
        ON s.department_id = d.department_id
)
SELECT DISTINCT
    employee_name,
    department_name
FROM joined_employees
ORDER BY employee_name;

-- ------------------------------------------------------------
-- 15. DIVISION: EMPLOYEES ASSIGNED TO ALL ACTIVE PROJECTS
-- ------------------------------------------------------------

-- Relational division is not one of the basic required
-- operators, but can be derived using NOT EXISTS.

SELECT
    e.employee_id,
    e.employee_name
FROM employee AS e
WHERE NOT EXISTS (
    SELECT 1
    FROM project AS p
    WHERE p.project_status = 'ACTIVE'
      AND NOT EXISTS (
          SELECT 1
          FROM employee_project AS ep
          WHERE ep.employee_id = e.employee_id
            AND ep.project_id = p.project_id
      )
);

-- ------------------------------------------------------------
-- 16. AGGREGATION AND REPORTING
-- ------------------------------------------------------------

SELECT
    d.department_name,
    COUNT(e.employee_id) AS employee_count,
    COALESCE(AVG(e.salary), 0) AS average_salary,
    COALESCE(MAX(e.salary), 0) AS maximum_salary
FROM department AS d
LEFT JOIN employee AS e
    ON e.department_id = d.department_id
GROUP BY d.department_id, d.department_name
ORDER BY average_salary DESC;

-- Project allocation reporting.

SELECT
    p.project_name,
    COUNT(ep.employee_id) AS assigned_employees,
    COALESCE(SUM(ep.allocation_percent), 0) AS total_allocation
FROM project AS p
LEFT JOIN employee_project AS ep
    ON ep.project_id = p.project_id
GROUP BY p.project_id, p.project_name
ORDER BY p.project_name;

-- ------------------------------------------------------------
-- 17. QUERY VALIDATION FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_employee(
    p_employee_id INTEGER
)
RETURNS TABLE (
    employee_exists BOOLEAN,
    department_exists BOOLEAN,
    salary_valid BOOLEAN,
    record_eligible BOOLEAN
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        (e.employee_id IS NOT NULL),
        (d.department_id IS NOT NULL),
        (COALESCE(e.salary >= 0, FALSE)),
        (
            e.employee_id IS NOT NULL
            AND d.department_id IS NOT NULL
            AND e.salary >= 0
            AND e.employment_status = 'ACTIVE'
        )
    FROM (SELECT p_employee_id AS id) AS requested
    LEFT JOIN relational_lab.employee AS e
        ON e.employee_id = requested.id
    LEFT JOIN relational_lab.department AS d
        ON d.department_id = e.department_id;
$$;

SELECT *
FROM validate_employee(101);

SELECT *
FROM validate_employee(999);

-- ------------------------------------------------------------
-- 18. AUDIT TABLE AND TRIGGER
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS employee_change_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_id INTEGER NOT NULL,
    operation VARCHAR(10) NOT NULL,
    old_salary NUMERIC(12, 2),
    new_salary NUMERIC(12, 2),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE OR REPLACE FUNCTION audit_employee_salary()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'UPDATE'
       AND OLD.salary IS DISTINCT FROM NEW.salary THEN

        INSERT INTO relational_lab.employee_change_audit (
            employee_id,
            operation,
            old_salary,
            new_salary
        )
        VALUES (
            NEW.employee_id,
            'UPDATE',
            OLD.salary,
            NEW.salary
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_employee_salary_audit
ON employee;

CREATE TRIGGER trg_employee_salary_audit
AFTER UPDATE OF salary
ON employee
FOR EACH ROW
EXECUTE FUNCTION audit_employee_salary();

-- ------------------------------------------------------------
-- 19. STORED PROCEDURE
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE update_employee_salary(
    p_employee_id INTEGER,
    p_new_salary NUMERIC
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_new_salary IS NULL OR p_new_salary < 0 THEN
        RAISE EXCEPTION
            'Salary must be a nonnegative number.';
    END IF;

    UPDATE relational_lab.employee
    SET salary = p_new_salary
    WHERE employee_id = p_employee_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Employee % does not exist.',
            p_employee_id;
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- 20. MERGE AND TRANSACTION HANDLING
-- ------------------------------------------------------------

-- A transaction guarantees that related operations either
-- commit together or roll back together.

SAVEPOINT before_salary_update;

CALL update_employee_salary(101, 90000);

SELECT *
FROM employee_change_audit
WHERE employee_id = 101
ORDER BY changed_at DESC;

-- Demonstrate rollback of the sample modification.
ROLLBACK TO SAVEPOINT before_salary_update;

-- ------------------------------------------------------------
-- 21. SET ALGEBRA VALIDATION
-- ------------------------------------------------------------

DO $$
DECLARE
    union_count BIGINT;
    intersection_count BIGINT;
    difference_count BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO union_count
    FROM (
        SELECT employee_id
        FROM employee
        WHERE department_id = 10

        UNION

        SELECT employee_id
        FROM employee
        WHERE department_id = 20
    ) AS result;

    SELECT COUNT(*)
    INTO intersection_count
    FROM (
        SELECT employee_id
        FROM employee
        WHERE salary >= 85000

        INTERSECT

        SELECT employee_id
        FROM employee
        WHERE employment_status = 'ACTIVE'
    ) AS result;

    SELECT COUNT(*)
    INTO difference_count
    FROM (
        SELECT employee_id
        FROM employee
        WHERE employment_status = 'ACTIVE'

        EXCEPT

        SELECT employee_id
        FROM employee
        WHERE salary >= 85000
    ) AS result;

    IF union_count <> 3 THEN
        RAISE EXCEPTION
            'Union validation failed: expected 3, received %',
            union_count;
    END IF;

    IF intersection_count <> 3 THEN
        RAISE EXCEPTION
            'Intersection validation failed: expected 3, received %',
            intersection_count;
    END IF;

    IF difference_count <> 3 THEN
        RAISE EXCEPTION
            'Difference validation failed: expected 3, received %',
            difference_count;
    END IF;

    RAISE NOTICE
        'Relational algebra validation completed successfully.';
END;
$$;

-- ------------------------------------------------------------
-- 22. QUERY PLAN ANALYSIS
-- ------------------------------------------------------------

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    employee_id,
    employee_name,
    salary
FROM employee
WHERE department_id = 10
  AND salary >= 80000;

-- ------------------------------------------------------------
-- 23. FINAL DATABASE REPORT
-- ------------------------------------------------------------

SELECT
    'Total Departments' AS metric,
    COUNT(*)::TEXT AS metric_value
FROM department

UNION ALL

SELECT
    'Total Employees',
    COUNT(*)::TEXT
FROM employee

UNION ALL

SELECT
    'Active Employees',
    COUNT(*)::TEXT
FROM employee
WHERE employment_status = 'ACTIVE'

UNION ALL

SELECT
    'Total Projects',
    COUNT(*)::TEXT
FROM project;

COMMIT;

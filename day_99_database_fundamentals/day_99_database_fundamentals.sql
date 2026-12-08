
-- ============================================================
-- DATABASE FUNDAMENTALS
-- PostgreSQL relational database implementation
-- Domain: Library management
-- ============================================================

BEGIN;

DROP SCHEMA IF EXISTS database_fundamentals CASCADE;

CREATE SCHEMA database_fundamentals;

SET search_path TO database_fundamentals, public;

-- ============================================================
-- 1. DATABASE STRUCTURE: SCHEMAS AND TABLES
-- ============================================================

CREATE TABLE authors (
    author_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT authors_name_not_empty CHECK (length(trim(name)) > 0)
);

CREATE TABLE books (
    book_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title VARCHAR(250) NOT NULL,
    author_id BIGINT NOT NULL,
    publication_year INTEGER,
    price NUMERIC(12, 2) NOT NULL,
    available BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT books_title_not_empty
        CHECK (length(trim(title)) > 0),

    CONSTRAINT books_price_nonnegative
        CHECK (price >= 0),

    CONSTRAINT books_year_valid
        CHECK (
            publication_year IS NULL
            OR publication_year BETWEEN 1000 AND 2100
        ),

    CONSTRAINT books_author_fk
        FOREIGN KEY (author_id)
        REFERENCES authors(author_id)
        ON DELETE RESTRICT
);

CREATE TABLE members (
    member_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    registration_date DATE NOT NULL DEFAULT CURRENT_DATE,
    active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT members_name_not_empty
        CHECK (length(trim(name)) > 0)
);

CREATE TABLE loans (
    loan_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    book_id BIGINT NOT NULL,
    member_id BIGINT NOT NULL,
    loan_date DATE NOT NULL DEFAULT CURRENT_DATE,
    return_date DATE,

    CONSTRAINT loans_book_fk
        FOREIGN KEY (book_id)
        REFERENCES books(book_id)
        ON DELETE RESTRICT,

    CONSTRAINT loans_member_fk
        FOREIGN KEY (member_id)
        REFERENCES members(member_id)
        ON DELETE RESTRICT,

    CONSTRAINT loans_date_valid
        CHECK (
            return_date IS NULL
            OR return_date >= loan_date
        )
);

-- A book may have only one active loan.
CREATE UNIQUE INDEX uq_active_loan_per_book
    ON loans(book_id)
    WHERE return_date IS NULL;

-- ============================================================
-- 2. INDEXES
-- ============================================================

CREATE INDEX idx_books_author
    ON books(author_id);

CREATE INDEX idx_books_title
    ON books(title);

CREATE INDEX idx_books_publication_year
    ON books(publication_year);

CREATE INDEX idx_loans_member
    ON loans(member_id);

CREATE INDEX idx_loans_date
    ON loans(loan_date DESC);

CREATE INDEX idx_members_active
    ON members(member_id)
    WHERE active = TRUE;

-- ============================================================
-- 3. TRIGGERS AND BUSINESS INTEGRITY
-- ============================================================

CREATE FUNCTION validate_loan()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    book_available BOOLEAN;
    member_active BOOLEAN;
BEGIN
    SELECT available
    INTO book_available
    FROM books
    WHERE book_id = NEW.book_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Book % does not exist', NEW.book_id;
    END IF;

    IF TG_OP = 'INSERT' OR
       (OLD.book_id IS DISTINCT FROM NEW.book_id) THEN

        IF NOT book_available THEN
            RAISE EXCEPTION 'Book % is unavailable', NEW.book_id;
        END IF;
    END IF;

    SELECT active
    INTO member_active
    FROM members
    WHERE member_id = NEW.member_id;

    IF NOT FOUND OR NOT member_active THEN
        RAISE EXCEPTION 'Member does not exist or is inactive';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_loan
BEFORE INSERT OR UPDATE ON loans
FOR EACH ROW
EXECUTE FUNCTION validate_loan();


CREATE FUNCTION synchronize_book_availability()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE books
        SET available = FALSE
        WHERE book_id = NEW.book_id;

        RETURN NEW;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF OLD.return_date IS NULL
           AND NEW.return_date IS NOT NULL THEN

            UPDATE books
            SET available = TRUE
            WHERE book_id = NEW.book_id;

        ELSIF OLD.book_id IS DISTINCT FROM NEW.book_id THEN

            UPDATE books
            SET available = TRUE
            WHERE book_id = OLD.book_id;

            UPDATE books
            SET available = FALSE
            WHERE book_id = NEW.book_id;

        END IF;

        RETURN NEW;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_synchronize_book_availability
AFTER INSERT OR UPDATE ON loans
FOR EACH ROW
EXECUTE FUNCTION synchronize_book_availability();

-- ============================================================
-- 4. SAMPLE DATA
-- ============================================================

INSERT INTO authors(name, email)
VALUES
    ('Martin Fowler', 'martin@example.com'),
    ('Robert C. Martin', 'robert@example.com'),
    ('Andrew Tanenbaum', 'andrew@example.com');

INSERT INTO books(
    title,
    author_id,
    publication_year,
    price
)
VALUES
    ('Refactoring', 1, 2018, 800.00),
    ('Clean Architecture', 2, 2017, 650.00),
    ('Database Systems', 3, 2020, 750.00),
    ('Distributed Systems', 3, 2022, 900.00);

INSERT INTO members(name, email)
VALUES
    ('Aarav Sharma', 'aarav@example.com'),
    ('Priya Verma', 'priya@example.com'),
    ('Rahul Singh', 'rahul@example.com');

-- ============================================================
-- 5. BASIC CRUD OPERATIONS
-- ============================================================

-- CREATE
INSERT INTO books(
    title,
    author_id,
    publication_year,
    price
)
VALUES ('SQL Fundamentals', 1, 2024, 550.00);

-- READ
SELECT *
FROM books
ORDER BY title;

-- UPDATE
UPDATE books
SET price = 575.00
WHERE title = 'SQL Fundamentals';

-- DELETE
DELETE FROM books
WHERE title = 'SQL Fundamentals';

-- ============================================================
-- 6. RELATIONAL JOIN
-- ============================================================

SELECT
    b.book_id,
    b.title,
    a.name AS author_name,
    b.publication_year,
    b.price
FROM books AS b
INNER JOIN authors AS a
    ON b.author_id = a.author_id
ORDER BY b.title;

-- LEFT JOIN preserves authors with no books.
SELECT
    a.author_id,
    a.name,
    COUNT(b.book_id) AS total_books
FROM authors AS a
LEFT JOIN books AS b
    ON a.author_id = b.author_id
GROUP BY a.author_id, a.name
ORDER BY total_books DESC;

-- ============================================================
-- 7. VIEWS
-- ============================================================

CREATE VIEW book_catalog AS
SELECT
    b.book_id,
    b.title,
    a.name AS author_name,
    b.publication_year,
    b.price,
    b.available
FROM books AS b
JOIN authors AS a
    ON b.author_id = a.author_id;

CREATE VIEW active_loans AS
SELECT
    l.loan_id,
    b.title,
    m.name AS member_name,
    l.loan_date
FROM loans AS l
JOIN books AS b
    ON l.book_id = b.book_id
JOIN members AS m
    ON l.member_id = m.member_id
WHERE l.return_date IS NULL;

SELECT * FROM book_catalog;

-- ============================================================
-- 8. COMMON TABLE EXPRESSIONS
-- ============================================================

WITH author_statistics AS (
    SELECT
        author_id,
        COUNT(*) AS total_books,
        AVG(price) AS average_price
    FROM books
    GROUP BY author_id
)
SELECT
    a.name,
    s.total_books,
    ROUND(s.average_price, 2) AS average_price
FROM author_statistics AS s
JOIN authors AS a
    ON a.author_id = s.author_id
WHERE s.total_books >= 2
ORDER BY s.total_books DESC;

-- ============================================================
-- 9. AGGREGATION AND GROUPING
-- ============================================================

SELECT
    COUNT(*) AS total_books,
    SUM(price) AS total_catalog_value,
    ROUND(AVG(price), 2) AS average_price,
    MIN(price) AS lowest_price,
    MAX(price) AS highest_price
FROM books;

SELECT
    publication_year,
    COUNT(*) AS book_count
FROM books
GROUP BY publication_year
ORDER BY publication_year;

-- ============================================================
-- 10. DATABASE FUNCTION
-- ============================================================

CREATE FUNCTION get_author_book_count(
    p_author_id BIGINT
)
RETURNS BIGINT
LANGUAGE SQL
STABLE
AS $$
    SELECT COUNT(*)
    FROM books
    WHERE author_id = p_author_id;
$$;

SELECT
    name,
    get_author_book_count(author_id) AS book_count
FROM authors;

-- ============================================================
-- 11. STORED PROCEDURE
-- ============================================================

CREATE PROCEDURE issue_book(
    p_book_id BIGINT,
    p_member_id BIGINT,
    p_loan_date DATE DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_loan_date IS NULL THEN
        RAISE EXCEPTION 'Loan date cannot be NULL';
    END IF;

    INSERT INTO loans(
        book_id,
        member_id,
        loan_date
    )
    VALUES (
        p_book_id,
        p_member_id,
        p_loan_date
    );
END;
$$;

CREATE PROCEDURE return_book(
    p_loan_id BIGINT,
    p_return_date DATE DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql
AS $$
DECLARE
    current_return_date DATE;
BEGIN
    SELECT return_date
    INTO current_return_date
    FROM loans
    WHERE loan_id = p_loan_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Loan % does not exist', p_loan_id;
    END IF;

    IF current_return_date IS NOT NULL THEN
        RAISE EXCEPTION 'Loan has already been returned';
    END IF;

    UPDATE loans
    SET return_date = p_return_date
    WHERE loan_id = p_loan_id;
END;
$$;

-- ============================================================
-- 12. WORKFLOW PROCESSING
-- ============================================================

CALL issue_book(1, 1, CURRENT_DATE);

SELECT * FROM active_loans;

CALL return_book(
    (SELECT loan_id FROM loans
     WHERE book_id = 1 AND return_date IS NULL),
    CURRENT_DATE
);

-- ============================================================
-- 13. CONSTRAINT VALIDATION
-- ============================================================

-- The following operations are intentionally invalid.
-- Each exception block isolates its failure.

DO $$
BEGIN
    BEGIN
        INSERT INTO books(
            title, author_id, publication_year, price
        )
        VALUES ('Invalid Price Book', 1, 2020, -100);

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'Negative price rejected.';
    END;

    BEGIN
        INSERT INTO books(
            title, author_id, publication_year, price
        )
        VALUES ('Unknown Author Book', 999, 2020, 100);

    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'Invalid foreign key rejected.';
    END;

    BEGIN
        INSERT INTO authors(name, email)
        VALUES ('Duplicate Email', 'martin@example.com');

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'Duplicate email rejected.';
    END;
END;
$$;

-- ============================================================
-- 14. DATABASE TRANSACTION AND ROLLBACK
-- ============================================================

SAVEPOINT before_test;

INSERT INTO members(name, email)
VALUES ('Temporary Member', 'temporary@example.com');

DO $$
BEGIN
    BEGIN
        INSERT INTO members(name, email)
        VALUES ('Duplicate Temporary Member',
                'temporary@example.com');

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'Duplicate rejected inside transaction.';
    END;
END;
$$;

-- Remove the temporary test record.
ROLLBACK TO SAVEPOINT before_test;

RELEASE SAVEPOINT before_test;

-- ============================================================
-- 15. MERGE ELIGIBILITY AND AVAILABILITY REPORT
-- ============================================================

SELECT
    b.book_id,
    b.title,
    b.available,
    CASE
        WHEN b.available THEN 'ELIGIBLE FOR LOAN'
        ELSE 'UNAVAILABLE'
    END AS loan_eligibility
FROM books AS b
ORDER BY b.book_id;

-- ============================================================
-- 16. DATABASE REPORTING
-- ============================================================

SELECT
    COUNT(*) AS total_books,
    COUNT(DISTINCT author_id) AS distinct_authors,
    ROUND(AVG(price), 2) AS average_price,
    SUM(price) AS total_value
FROM books;

SELECT
    m.name,
    COUNT(l.loan_id) AS total_loans,
    COUNT(l.loan_id) FILTER (
        WHERE l.return_date IS NULL
    ) AS active_loans,
    COUNT(l.loan_id) FILTER (
        WHERE l.return_date IS NOT NULL
    ) AS returned_loans
FROM members AS m
LEFT JOIN loans AS l
    ON m.member_id = l.member_id
GROUP BY m.member_id, m.name
ORDER BY total_loans DESC;

-- ============================================================
-- 17. INFORMATION SCHEMA AND DATABASE METADATA
-- ============================================================

SELECT
    table_schema,
    table_name,
    table_type
FROM information_schema.tables
WHERE table_schema = 'database_fundamentals'
ORDER BY table_name;

SELECT
    table_name,
    column_name,
    data_type,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_schema = 'database_fundamentals'
ORDER BY table_name, ordinal_position;

SELECT
    tablename,
    indexname,
    indexdef
FROM pg_indexes
WHERE schemaname = 'database_fundamentals'
ORDER BY tablename, indexname;

-- ============================================================
-- 18. QUERY PERFORMANCE INSPECTION
-- ============================================================

EXPLAIN
SELECT *
FROM books
WHERE author_id = 3;

EXPLAIN
SELECT *
FROM loans
WHERE return_date IS NULL
  AND book_id = 1;

-- ============================================================
-- 19. FINAL DATABASE STATE
-- ============================================================

SELECT
    'authors' AS table_name,
    COUNT(*) AS record_count
FROM authors

UNION ALL

SELECT 'books', COUNT(*) FROM books

UNION ALL

SELECT 'members', COUNT(*) FROM members

UNION ALL

SELECT 'loans', COUNT(*) FROM loans;

COMMIT;

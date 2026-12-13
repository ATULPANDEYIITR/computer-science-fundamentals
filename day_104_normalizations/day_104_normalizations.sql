-- ================================================================
-- RELATIONAL DATABASE NORMALIZATION ANALYZER
-- PostgreSQL 15+
-- Functional Dependencies, Candidate Keys, 1NF, 2NF, 3NF, BCNF
--
-- Demonstration relation:
-- ENROLLMENT(StudentID, CourseID, StudentName, Instructor)
--
-- Functional dependencies:
-- StudentID -> StudentName
-- CourseID  -> Instructor
--
-- Candidate key: (StudentID, CourseID)
-- Expected highest normal form: 1NF
-- ================================================================

CREATE SCHEMA IF NOT EXISTS normalization_lab;

SET search_path TO normalization_lab, public;

DROP TABLE IF EXISTS analysis_result CASCADE;
DROP TABLE IF EXISTS functional_dependency CASCADE;
DROP TABLE IF EXISTS relation_attribute CASCADE;

-- ------------------------------------------------
-- 1. Relation attributes
-- ------------------------------------------------

CREATE TABLE relation_attribute (
    attribute_name TEXT PRIMARY KEY,
    ordinal_position INTEGER NOT NULL UNIQUE,
    is_atomic BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT valid_attribute_name CHECK (
        attribute_name ~ '^[A-Za-z_][A-Za-z0-9_]*$'
    ),

    CONSTRAINT valid_ordinal CHECK (ordinal_position > 0)
);

-- ------------------------------------------------
-- 2. Functional dependencies
-- Each dependency has a determinant and dependent.
-- Multiple RHS attributes are supported.
-- ------------------------------------------------

CREATE TABLE functional_dependency (
    dependency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    determinant TEXT[] NOT NULL,
    dependent TEXT[] NOT NULL,

    CONSTRAINT nonempty_determinant
        CHECK (cardinality(determinant) > 0),

    CONSTRAINT nonempty_dependent
        CHECK (cardinality(dependent) > 0)
);

-- ------------------------------------------------
-- 3. Analysis output
-- ------------------------------------------------

CREATE TABLE analysis_result (
    result_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    normal_form TEXT NOT NULL,
    is_satisfied BOOLEAN NOT NULL,
    violation_count INTEGER NOT NULL,
    analyzed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ------------------------------------------------
-- 4. Attribute closure
-- ------------------------------------------------

CREATE OR REPLACE FUNCTION attribute_closure(
    input_attributes TEXT[]
)
RETURNS TEXT[]
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    result_attributes TEXT[];
    previous_attributes TEXT[];
    fd RECORD;
    all_attributes TEXT[];
BEGIN
    SELECT COALESCE(
        array_agg(attribute_name ORDER BY ordinal_position),
        ARRAY[]::TEXT[]
    )
    INTO all_attributes
    FROM relation_attribute;

    IF cardinality(all_attributes) = 0 THEN
        RAISE EXCEPTION 'Relation has no attributes.';
    END IF;

    IF input_attributes IS NULL THEN
        RAISE EXCEPTION 'Input attributes cannot be NULL.';
    END IF;

    IF NOT input_attributes <@ all_attributes THEN
        RAISE EXCEPTION 'Unknown attribute in closure input.';
    END IF;

    SELECT COALESCE(
        array_agg(DISTINCT item ORDER BY item),
        ARRAY[]::TEXT[]
    )
    INTO result_attributes
    FROM unnest(input_attributes) AS item;

    LOOP
        previous_attributes := result_attributes;

        FOR fd IN
            SELECT determinant, dependent
            FROM functional_dependency
            ORDER BY dependency_id
        LOOP
            IF fd.determinant <@ result_attributes THEN
                SELECT COALESCE(
                    array_agg(DISTINCT item ORDER BY item),
                    ARRAY[]::TEXT[]
                )
                INTO result_attributes
                FROM unnest(
                    result_attributes || fd.dependent
                ) AS item;
            END IF;
        END LOOP;

        EXIT WHEN result_attributes = previous_attributes;
    END LOOP;

    RETURN result_attributes;
END;
$$;

-- ------------------------------------------------
-- 5. Candidate-key identification
--
-- Enumerates subsets in increasing cardinality.
-- A superset of an existing candidate key is skipped.
-- ------------------------------------------------

CREATE OR REPLACE FUNCTION find_candidate_keys()
RETURNS TABLE(candidate_key TEXT[])
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    all_attributes TEXT[];
    total_attributes INTEGER;
    subset_size INTEGER;
    subset_value TEXT[];
    existing_key TEXT[];
    candidate_closure TEXT[];
    key_found BOOLEAN;
BEGIN
    SELECT COALESCE(
        array_agg(attribute_name ORDER BY ordinal_position),
        ARRAY[]::TEXT[]
    )
    INTO all_attributes
    FROM relation_attribute;

    total_attributes := cardinality(all_attributes);

    IF total_attributes = 0 THEN
        RAISE EXCEPTION 'Relation has no attributes.';
    END IF;

    IF total_attributes > 20 THEN
        RAISE EXCEPTION
            'Maximum supported attributes for exhaustive key search: 20.';
    END IF;

    FOR subset_size IN 1..total_attributes LOOP

        FOR subset_value IN
            SELECT ARRAY(
                SELECT all_attributes[index]
                FROM generate_series(1, total_attributes) AS index
                WHERE (mask & (1::BIGINT << (index - 1))) <> 0
                ORDER BY index
            )
            FROM generate_series(
                1::BIGINT,
                (1::BIGINT << total_attributes) - 1
            ) AS mask
            WHERE bit_count(mask) = subset_size
        LOOP
            key_found := FALSE;

            -- A candidate key must be minimal.
            FOR existing_key IN
                SELECT result.candidate_key
                FROM find_candidate_keys_existing()
                    AS result(candidate_key)
            LOOP
                IF existing_key <@ subset_value THEN
                    key_found := TRUE;
                    EXIT;
                END IF;
            END LOOP;

            -- Existing keys are maintained in a temporary table
            -- during the key enumeration.
            IF key_found THEN
                CONTINUE;
            END IF;

            candidate_closure := attribute_closure(subset_value);

            IF candidate_closure @> all_attributes THEN
                candidate_key := subset_value;
                RETURN NEXT;
            END IF;
        END LOOP;
    END LOOP;
END;
$$;

-- Internal temporary-key storage is isolated per session.
CREATE OR REPLACE FUNCTION find_candidate_keys_existing()
RETURNS TABLE(candidate_key TEXT[])
LANGUAGE plpgsql
VOLATILE
AS $$
BEGIN
    IF to_regclass('pg_temp.normalization_keys') IS NULL THEN
        RETURN;
    END IF;

    RETURN QUERY
        SELECT stored_key
        FROM pg_temp.normalization_keys;
END;
$$;

-- A complete implementation that stores discovered keys
-- and returns them in deterministic order.

CREATE OR REPLACE FUNCTION calculate_candidate_keys()
RETURNS TABLE(candidate_key TEXT[])
LANGUAGE plpgsql
VOLATILE
AS $$
DECLARE
    all_attributes TEXT[];
    total_attributes INTEGER;
    subset_size INTEGER;
    subset_value TEXT[];
    existing_key TEXT[];
    candidate_closure TEXT[];
    has_smaller_key BOOLEAN;
BEGIN
    SELECT COALESCE(
        array_agg(attribute_name ORDER BY ordinal_position),
        ARRAY[]::TEXT[]
    )
    INTO all_attributes
    FROM relation_attribute;

    total_attributes := cardinality(all_attributes);

    IF total_attributes = 0 OR total_attributes > 20 THEN
        RAISE EXCEPTION
            'Relation must contain between 1 and 20 attributes.';
    END IF;

    CREATE TEMP TABLE IF NOT EXISTS normalization_keys (
        stored_key TEXT[] PRIMARY KEY
    ) ON COMMIT DROP;

    TRUNCATE TABLE normalization_keys;

    FOR subset_size IN 1..total_attributes LOOP
        FOR subset_value IN
            SELECT ARRAY(
                SELECT all_attributes[index]
                FROM generate_series(1, total_attributes) AS index
                WHERE (mask & (1::BIGINT << (index - 1))) <> 0
                ORDER BY index
            )
            FROM generate_series(
                1::BIGINT,
                (1::BIGINT << total_attributes) - 1
            ) AS mask
            WHERE bit_count(mask) = subset_size
        LOOP
            SELECT EXISTS (
                SELECT 1
                FROM normalization_keys
                WHERE stored_key <@ subset_value
            )
            INTO has_smaller_key;

            IF has_smaller_key THEN
                CONTINUE;
            END IF;

            candidate_closure := attribute_closure(subset_value);

            IF candidate_closure @> all_attributes THEN
                INSERT INTO normalization_keys(stored_key)
                VALUES (subset_value);
            END IF;
        END LOOP;
    END LOOP;

    RETURN QUERY
        SELECT stored_key
        FROM normalization_keys
        ORDER BY cardinality(stored_key), stored_key;
END;
$$;

-- ------------------------------------------------
-- 6. Normal form analysis
--
-- 2NF: No non-prime attribute is partially dependent
--      on a candidate key.
--
-- 3NF: For every nontrivial FD X -> A, X is a
--      superkey or A is prime.
--
-- BCNF: Every nontrivial FD determinant is a superkey.
-- ------------------------------------------------

CREATE OR REPLACE FUNCTION analyze_normalization()
RETURNS TABLE(
    normal_form TEXT,
    satisfied BOOLEAN,
    violation_count BIGINT
)
LANGUAGE plpgsql
VOLATILE
AS $$
DECLARE
    all_attributes TEXT[];
    prime_attributes TEXT[];
    candidate_key TEXT[];
    fd RECORD;
    attribute_name TEXT;
    is_superkey BOOLEAN;
    is_prime BOOLEAN;
    is_partial BOOLEAN;
    violations_2nf BIGINT := 0;
    violations_3nf BIGINT := 0;
    violations_bcnf BIGINT := 0;
    atomic_values BOOLEAN;
    key_count INTEGER;
BEGIN
    SELECT array_agg(
        attribute_name ORDER BY ordinal_position
    )
    INTO all_attributes
    FROM relation_attribute;

    IF all_attributes IS NULL OR cardinality(all_attributes) = 0 THEN
        RAISE EXCEPTION 'Relation has no attributes.';
    END IF;

    SELECT bool_and(is_atomic)
    INTO atomic_values
    FROM relation_attribute;

    SELECT count(*)
    INTO key_count
    FROM calculate_candidate_keys();

    IF key_count = 0 THEN
        RAISE EXCEPTION 'No candidate keys identified.';
    END IF;

    SELECT array_agg(DISTINCT item ORDER BY item)
    INTO prime_attributes
    FROM calculate_candidate_keys() AS keys
    CROSS JOIN LATERAL unnest(keys.candidate_key) AS item;

    FOR fd IN
        SELECT determinant, dependent
        FROM functional_dependency
        ORDER BY dependency_id
    LOOP
        is_superkey :=
            attribute_closure(fd.determinant) @> all_attributes;

        FOR attribute_name IN
            SELECT unnest(fd.dependent)
        LOOP
            is_prime := attribute_name = ANY(prime_attributes);

            is_partial := FALSE;

            IF NOT is_superkey AND NOT is_prime THEN
                SELECT EXISTS (
                    SELECT 1
                    FROM calculate_candidate_keys() AS keys
                    WHERE cardinality(keys.candidate_key)
                        < cardinality(fd.determinant)
                      AND keys.candidate_key <@ fd.determinant
                )
                INTO is_partial;
            END IF;

            IF is_partial THEN
                violations_2nf := violations_2nf + 1;
            END IF;

            IF NOT is_superkey AND NOT is_prime THEN
                violations_3nf := violations_3nf + 1;
            END IF;

            IF NOT is_superkey THEN
                violations_bcnf := violations_bcnf + 1;
            END IF;
        END LOOP;
    END LOOP;

    RETURN QUERY
    SELECT '1NF'::TEXT, atomic_values, CASE
        WHEN atomic_values THEN 0::BIGINT ELSE 1::BIGINT END;

    RETURN QUERY
    SELECT '2NF'::TEXT,
           atomic_values AND violations_2nf = 0,
           violations_2nf;

    RETURN QUERY
    SELECT '3NF'::TEXT,
           atomic_values AND violations_2nf = 0
               AND violations_3nf = 0,
           violations_3nf;

    RETURN QUERY
    SELECT 'BCNF'::TEXT,
           atomic_values AND violations_2nf = 0
               AND violations_3nf = 0
               AND violations_bcnf = 0,
           violations_bcnf;
END;
$$;

-- ------------------------------------------------
-- 7. Demonstration data
-- ------------------------------------------------

INSERT INTO relation_attribute
    (attribute_name, ordinal_position, is_atomic)
VALUES
    ('StudentID', 1, TRUE),
    ('CourseID', 2, TRUE),
    ('StudentName', 3, TRUE),
    ('Instructor', 4, TRUE);

INSERT INTO functional_dependency (determinant, dependent)
VALUES
    (ARRAY['StudentID'], ARRAY['StudentName']),
    (ARRAY['CourseID'], ARRAY['Instructor']);

-- ------------------------------------------------
-- 8. Execute analysis
-- ------------------------------------------------

SELECT
    attribute_name,
    ordinal_position,
    is_atomic
FROM relation_attribute
ORDER BY ordinal_position;

SELECT
    determinant,
    dependent
FROM functional_dependency
ORDER BY dependency_id;

SELECT
    attribute_closure(ARRAY['StudentID']) AS student_id_closure,
    attribute_closure(ARRAY['CourseID']) AS course_id_closure,
    attribute_closure(
        ARRAY['StudentID', 'CourseID']
    ) AS composite_closure;

SELECT
    candidate_key
FROM calculate_candidate_keys();

SELECT
    normal_form,
    satisfied,
    violation_count
FROM analyze_normalization()
ORDER BY CASE normal_form
    WHEN '1NF' THEN 1
    WHEN '2NF' THEN 2
    WHEN '3NF' THEN 3
    WHEN 'BCNF' THEN 4
END;

-- Persist the analysis output.

INSERT INTO analysis_result (
    normal_form,
    is_satisfied,
    violation_count
)
SELECT
    normal_form,
    satisfied,
    violation_count
FROM analyze_normalization();

SELECT *
FROM analysis_result
ORDER BY result_id;

-- ================================================================
-- END OF NORMALIZATION ANALYZER
-- ================================================================

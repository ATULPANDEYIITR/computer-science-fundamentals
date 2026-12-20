/*
Day 119 - Advanced Computer Science Concepts.
DFA transition table for binary strings ending in 01.
P versus NP remains an open mathematical question.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day119;
CREATE TABLE IF NOT EXISTS cs_day119.dfa_states (
    state_id TEXT PRIMARY KEY,
    is_start BOOLEAN NOT NULL DEFAULT FALSE,
    is_accepting BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE TABLE IF NOT EXISTS cs_day119.dfa_transitions (
    state_id TEXT NOT NULL REFERENCES cs_day119.dfa_states(state_id),
    input_symbol CHAR(1) NOT NULL CHECK (input_symbol IN ('0','1')),
    next_state TEXT NOT NULL REFERENCES cs_day119.dfa_states(state_id),
    PRIMARY KEY(state_id,input_symbol)
);
CREATE TABLE IF NOT EXISTS cs_day119.test_strings (
    input_text TEXT PRIMARY KEY,
    expected_acceptance BOOLEAN NOT NULL
);
INSERT INTO cs_day119.dfa_states VALUES
('q0',TRUE,FALSE),('q1',FALSE,FALSE),('q2',FALSE,TRUE)
ON CONFLICT (state_id) DO NOTHING;
INSERT INTO cs_day119.dfa_transitions VALUES
('q0','0','q1'),('q0','1','q0'),
('q1','0','q1'),('q1','1','q2'),
('q2','0','q1'),('q2','1','q0')
ON CONFLICT (state_id,input_symbol) DO UPDATE SET next_state=EXCLUDED.next_state;
INSERT INTO cs_day119.test_strings VALUES
('01',TRUE),('101',TRUE),('1101',TRUE),('0',FALSE),('1',FALSE),('010',FALSE)
ON CONFLICT (input_text) DO NOTHING;

-- Recursive CTE evaluates each input character through the DFA.
WITH RECURSIVE run(input_text, position, state_id) AS (
    SELECT input_text, 0, 'q0'::TEXT FROM cs_day119.test_strings
    UNION ALL
    SELECT r.input_text, r.position + 1, t.next_state
    FROM run r
    JOIN cs_day119.dfa_transitions t
      ON t.state_id=r.state_id
     AND t.input_symbol=SUBSTRING(r.input_text FROM r.position + 1 FOR 1)
    WHERE r.position < LENGTH(r.input_text)
)
SELECT r.input_text, r.state_id AS final_state, s.is_accepting
FROM run r
JOIN cs_day119.dfa_states s ON s.state_id=r.state_id
WHERE r.position=LENGTH(r.input_text)
ORDER BY r.input_text;

-- The exhaustive subset-sum experiment grows as 2^n candidate subsets.
SELECT n AS item_count, POWER(2::NUMERIC,n) AS subsets_to_check
FROM GENERATE_SERIES(1,20) AS values_n(n)
ORDER BY n;
COMMIT;

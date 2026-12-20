/*
Day 114 - Software Testing.
Stores test definitions and execution outcomes in an isolated schema.
The result rows are sample data, not a claim that a deployed app was tested.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day114;
CREATE TABLE IF NOT EXISTS cs_day114.test_cases (
    test_id TEXT PRIMARY KEY,
    test_name TEXT NOT NULL,
    test_level TEXT NOT NULL CHECK (test_level IN
        ('UNIT','INTEGRATION','SYSTEM','ACCEPTANCE','REGRESSION')),
    requirement_id TEXT,
    enabled BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE IF NOT EXISTS cs_day114.test_runs (
    run_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    suite_name TEXT NOT NULL,
    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    environment_name TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS cs_day114.test_results (
    run_id BIGINT NOT NULL REFERENCES cs_day114.test_runs(run_id),
    test_id TEXT NOT NULL REFERENCES cs_day114.test_cases(test_id),
    outcome TEXT NOT NULL CHECK (outcome IN ('PASSED','FAILED','SKIPPED','ERROR')),
    duration_ms NUMERIC(12,3) NOT NULL CHECK (duration_ms >= 0),
    failure_detail TEXT,
    PRIMARY KEY(run_id, test_id)
);
INSERT INTO cs_day114.test_cases VALUES
('T-01','One item total','UNIT','REQ-CALC',TRUE),
('T-02','Discount and tax','UNIT','REQ-CALC',TRUE),
('T-03','Reject invalid discount','UNIT','REQ-VALIDATION',TRUE),
('T-04','Combine line items','INTEGRATION','REQ-ORDER',TRUE),
('T-05','Zero discount regression','REGRESSION','REQ-CALC',TRUE),
('T-06','Complete checkout journey','SYSTEM','REQ-CHECKOUT',TRUE)
ON CONFLICT (test_id) DO NOTHING;
INSERT INTO cs_day114.test_runs(suite_name,environment_name)
SELECT 'day-114-sample-suite','local-demo'
WHERE NOT EXISTS (SELECT 1 FROM cs_day114.test_runs WHERE suite_name='day-114-sample-suite');
INSERT INTO cs_day114.test_results(run_id,test_id,outcome,duration_ms)
SELECT r.run_id, x.test_id, x.outcome, x.duration_ms
FROM cs_day114.test_runs r
CROSS JOIN (VALUES
    ('T-01','PASSED',0.15),('T-02','PASSED',0.19),('T-03','PASSED',0.11),
    ('T-04','PASSED',1.40),('T-05','PASSED',0.16),('T-06','SKIPPED',0.00)
) AS x(test_id,outcome,duration_ms)
WHERE r.suite_name='day-114-sample-suite'
ON CONFLICT (run_id,test_id) DO NOTHING;

SELECT c.test_level, COUNT(*) AS total,
       COUNT(*) FILTER (WHERE result.outcome='PASSED') AS passed,
       COUNT(*) FILTER (WHERE result.outcome='FAILED') AS failed,
       COUNT(*) FILTER (WHERE result.outcome='SKIPPED') AS skipped,
       ROUND(100.0 * COUNT(*) FILTER (WHERE result.outcome='PASSED') /
             NULLIF(COUNT(*),0), 1) AS pass_percentage
FROM cs_day114.test_results result
JOIN cs_day114.test_cases c USING(test_id)
GROUP BY c.test_level
ORDER BY c.test_level;
COMMIT;

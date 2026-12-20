/*
Day 112 - Software Engineering Fundamentals.
An isolated requirements, design, test and lifecycle traceability schema.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day112;
CREATE TABLE IF NOT EXISTS cs_day112.requirements (
    requirement_id TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    requirement_type TEXT NOT NULL CHECK (requirement_type IN ('FUNCTIONAL','NON_FUNCTIONAL')),
    priority SMALLINT NOT NULL CHECK (priority BETWEEN 1 AND 5),
    status TEXT NOT NULL CHECK (status IN ('PROPOSED','APPROVED','IMPLEMENTED','ACCEPTED'))
);
CREATE TABLE IF NOT EXISTS cs_day112.design_artifacts (
    artifact_id TEXT PRIMARY KEY,
    requirement_id TEXT NOT NULL REFERENCES cs_day112.requirements(requirement_id),
    design_description TEXT NOT NULL,
    review_status TEXT NOT NULL CHECK (review_status IN ('DRAFT','REVIEWED','APPROVED'))
);
CREATE TABLE IF NOT EXISTS cs_day112.acceptance_tests (
    test_id TEXT PRIMARY KEY,
    requirement_id TEXT NOT NULL REFERENCES cs_day112.requirements(requirement_id),
    test_description TEXT NOT NULL,
    result TEXT NOT NULL CHECK (result IN ('NOT_RUN','PASSED','FAILED','BLOCKED'))
);
CREATE TABLE IF NOT EXISTS cs_day112.lifecycle_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    work_item TEXT NOT NULL,
    from_state TEXT NOT NULL,
    to_state TEXT NOT NULL,
    gate_evidence TEXT NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (from_state <> to_state)
);

INSERT INTO cs_day112.requirements VALUES
('REQ-01','User can sign in securely','FUNCTIONAL',5,'IMPLEMENTED'),
('REQ-02','Analyst can export a report','FUNCTIONAL',3,'IMPLEMENTED'),
('REQ-03','API responds within agreed service objective','NON_FUNCTIONAL',4,'APPROVED')
ON CONFLICT (requirement_id) DO NOTHING;
INSERT INTO cs_day112.design_artifacts VALUES
('DES-01','REQ-01','Identity provider integration and secure session lifecycle','APPROVED'),
('DES-02','REQ-02','Report export service with access check','REVIEWED')
ON CONFLICT (artifact_id) DO NOTHING;
INSERT INTO cs_day112.acceptance_tests VALUES
('TEST-AUTH-01','REQ-01','Verify valid and invalid sign-in behavior','PASSED'),
('TEST-REPORT-02','REQ-02','Verify analyst export authorization','PASSED'),
('TEST-PERF-03','REQ-03','Measure API latency under representative load','NOT_RUN')
ON CONFLICT (test_id) DO NOTHING;
INSERT INTO cs_day112.lifecycle_events(work_item,from_state,to_state,gate_evidence)
VALUES ('Reporting service','PROPOSED','APPROVED','Product owner accepted the requirement set'),
       ('Reporting service','APPROVED','DESIGNED','Architecture and security review recorded'),
       ('Reporting service','DESIGNED','IMPLEMENTED','Reviewed implementation linked to requirements')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE VIEW cs_day112.requirement_traceability AS
SELECT r.requirement_id, r.description, r.priority,
       COUNT(DISTINCT d.artifact_id) AS design_artifact_count,
       COUNT(DISTINCT t.test_id) AS acceptance_test_count,
       COUNT(DISTINCT t.test_id) FILTER (WHERE t.result='PASSED') AS passed_test_count,
       BOOL_AND(t.result='PASSED') FILTER (WHERE t.test_id IS NOT NULL) AS all_linked_tests_passed
FROM cs_day112.requirements r
LEFT JOIN cs_day112.design_artifacts d ON d.requirement_id=r.requirement_id
LEFT JOIN cs_day112.acceptance_tests t ON t.requirement_id=r.requirement_id
GROUP BY r.requirement_id, r.description, r.priority;

SELECT * FROM cs_day112.requirement_traceability ORDER BY requirement_id;
COMMIT;

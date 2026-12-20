/*
Day 115 - Software Architecture: service topology and resilience events.
The sample records are illustrative architecture documentation, not live telemetry.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day115;
CREATE TABLE IF NOT EXISTS cs_day115.services (
    service_id TEXT PRIMARY KEY,
    service_name TEXT NOT NULL,
    architecture_role TEXT NOT NULL CHECK (architecture_role IN
        ('API_GATEWAY','APPLICATION','DOMAIN','DATA','EXTERNAL')),
    deployable BOOLEAN NOT NULL DEFAULT FALSE,
    owner_team TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS cs_day115.service_dependencies (
    source_service TEXT NOT NULL REFERENCES cs_day115.services(service_id),
    target_service TEXT NOT NULL REFERENCES cs_day115.services(service_id),
    protocol TEXT NOT NULL,
    timeout_ms INTEGER NOT NULL CHECK (timeout_ms > 0),
    dependency_type TEXT NOT NULL CHECK (dependency_type IN ('SYNC','ASYNC')),
    PRIMARY KEY(source_service,target_service)
);
CREATE TABLE IF NOT EXISTS cs_day115.request_traces (
    trace_id TEXT PRIMARY KEY,
    entry_service TEXT NOT NULL REFERENCES cs_day115.services(service_id),
    final_status TEXT NOT NULL CHECK (final_status IN ('SUCCESS','DEGRADED','FAILED')),
    duration_ms NUMERIC(12,3) NOT NULL CHECK (duration_ms >= 0),
    failure_reason TEXT
);
CREATE TABLE IF NOT EXISTS cs_day115.breaker_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    dependency_service TEXT NOT NULL REFERENCES cs_day115.services(service_id),
    previous_state TEXT NOT NULL CHECK (previous_state IN ('CLOSED','OPEN','HALF_OPEN')),
    new_state TEXT NOT NULL CHECK (new_state IN ('CLOSED','OPEN','HALF_OPEN')),
    reason TEXT NOT NULL,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO cs_day115.services VALUES
('gateway','API Gateway','API_GATEWAY',TRUE,'Platform'),
('orders','Order Service','APPLICATION',TRUE,'Commerce'),
('inventory','Inventory Service','DOMAIN',TRUE,'Supply'),
('payments','Payment Provider','EXTERNAL',FALSE,'External')
ON CONFLICT (service_id) DO NOTHING;
INSERT INTO cs_day115.service_dependencies VALUES
('gateway','orders','HTTPS',500,'SYNC'),
('orders','inventory','HTTPS',300,'SYNC'),
('orders','payments','HTTPS',800,'SYNC')
ON CONFLICT DO NOTHING;
INSERT INTO cs_day115.request_traces VALUES
('trace-001','gateway','SUCCESS',82.4,NULL),
('trace-002','gateway','DEGRADED',910.1,'Payment provider timed out')
ON CONFLICT (trace_id) DO NOTHING;
INSERT INTO cs_day115.breaker_events(dependency_service,previous_state,new_state,reason)
VALUES ('payments','CLOSED','OPEN','Failure threshold reached'),
       ('payments','OPEN','HALF_OPEN','Cooldown elapsed'),
       ('payments','HALF_OPEN','CLOSED','Health probe succeeded')
ON CONFLICT DO NOTHING;

SELECT source.service_name AS caller, target.service_name AS dependency,
       d.protocol, d.timeout_ms, d.dependency_type
FROM cs_day115.service_dependencies d
JOIN cs_day115.services source ON source.service_id=d.source_service
JOIN cs_day115.services target ON target.service_id=d.target_service
ORDER BY caller, dependency;
SELECT * FROM cs_day115.request_traces ORDER BY trace_id;
SELECT * FROM cs_day115.breaker_events ORDER BY event_id;
COMMIT;

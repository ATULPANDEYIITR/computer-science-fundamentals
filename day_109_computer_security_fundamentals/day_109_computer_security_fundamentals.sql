/*
Day 109 - Computer Security Fundamentals (PostgreSQL)
Threat and control register illustrating the CIA triad and residual risk.
Scores are ordinal teaching values, not calibrated probabilities.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day109;

CREATE TABLE IF NOT EXISTS cs_day109.assets (
    asset_id TEXT PRIMARY KEY,
    asset_name TEXT NOT NULL,
    criticality SMALLINT NOT NULL CHECK (criticality BETWEEN 1 AND 5),
    cia_focus TEXT NOT NULL CHECK (cia_focus IN ('CONFIDENTIALITY','INTEGRITY','AVAILABILITY','MULTIPLE'))
);
CREATE TABLE IF NOT EXISTS cs_day109.threats (
    threat_id TEXT PRIMARY KEY,
    asset_id TEXT NOT NULL REFERENCES cs_day109.assets(asset_id),
    scenario TEXT NOT NULL,
    attack_surface TEXT NOT NULL,
    likelihood SMALLINT NOT NULL CHECK (likelihood BETWEEN 1 AND 5),
    impact SMALLINT NOT NULL CHECK (impact BETWEEN 1 AND 5)
);
CREATE TABLE IF NOT EXISTS cs_day109.controls (
    control_id TEXT PRIMARY KEY,
    control_name TEXT NOT NULL,
    effectiveness NUMERIC(4,3) NOT NULL CHECK (effectiveness BETWEEN 0 AND 1),
    control_type TEXT NOT NULL CHECK (control_type IN ('PREVENTIVE','DETECTIVE','CORRECTIVE'))
);
CREATE TABLE IF NOT EXISTS cs_day109.threat_controls (
    threat_id TEXT NOT NULL REFERENCES cs_day109.threats(threat_id),
    control_id TEXT NOT NULL REFERENCES cs_day109.controls(control_id),
    PRIMARY KEY (threat_id, control_id)
);

INSERT INTO cs_day109.assets VALUES
('A1','Customer account store',5,'CONFIDENTIALITY'),
('A2','Public application API',4,'AVAILABILITY'),
('A3','Build and source repository',4,'INTEGRITY')
ON CONFLICT (asset_id) DO NOTHING;

INSERT INTO cs_day109.threats VALUES
('T1','A1','Unauthorized disclosure','Login and database roles',4,5),
('T2','A2','Service interruption','Public API and dependencies',3,4),
('T3','A3','Unreviewed code modification','Developer credentials',3,5)
ON CONFLICT (threat_id) DO NOTHING;

INSERT INTO cs_day109.controls VALUES
('C1','MFA, encryption and least privilege',0.650,'PREVENTIVE'),
('C2','Rate limits, redundancy and recovery drills',0.550,'CORRECTIVE'),
('C3','Protected branches and review workflow',0.700,'PREVENTIVE')
ON CONFLICT (control_id) DO NOTHING;

INSERT INTO cs_day109.threat_controls VALUES
('T1','C1'),('T2','C2'),('T3','C3')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE VIEW cs_day109.residual_risk_register AS
SELECT t.threat_id, a.asset_name, a.cia_focus, t.scenario, t.attack_surface,
       t.likelihood, t.impact,
       (t.likelihood * t.impact) AS inherent_score,
       COALESCE(MAX(c.effectiveness),0) AS strongest_control_effectiveness,
       ROUND((t.likelihood * t.impact) *
             (1 - COALESCE(MAX(c.effectiveness),0)), 2) AS residual_score,
       CASE
         WHEN (t.likelihood * t.impact) *
              (1 - COALESCE(MAX(c.effectiveness),0)) >= 15 THEN 'HIGH'
         WHEN (t.likelihood * t.impact) *
              (1 - COALESCE(MAX(c.effectiveness),0)) >= 6 THEN 'MEDIUM'
         ELSE 'LOW'
       END AS residual_level,
       STRING_AGG(c.control_name, '; ' ORDER BY c.control_name) AS mapped_controls
FROM cs_day109.threats t
JOIN cs_day109.assets a ON a.asset_id = t.asset_id
LEFT JOIN cs_day109.threat_controls tc ON tc.threat_id = t.threat_id
LEFT JOIN cs_day109.controls c ON c.control_id = tc.control_id
GROUP BY t.threat_id, a.asset_name, a.cia_focus, t.scenario,
         t.attack_surface, t.likelihood, t.impact;

SELECT * FROM cs_day109.residual_risk_register
ORDER BY residual_score DESC, threat_id;
COMMIT;

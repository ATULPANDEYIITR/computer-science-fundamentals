/*
Day 118 - Cloud and Modern Computing Fundamentals.
Sample resource inventory and cost model. Rates are fictitious teaching values.
The monthly estimate excludes storage, network, support, tax and discounts.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day118;
CREATE TABLE IF NOT EXISTS cs_day118.cloud_services (
    service_id TEXT PRIMARY KEY,
    service_name TEXT NOT NULL,
    service_model TEXT NOT NULL CHECK (service_model IN ('IAAS','PAAS','SAAS')),
    owner_team TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS cs_day118.resource_plans (
    plan_id TEXT PRIMARY KEY,
    service_id TEXT NOT NULL REFERENCES cs_day118.cloud_services(service_id),
    hourly_unit_rate NUMERIC(12,4) NOT NULL CHECK (hourly_unit_rate >= 0),
    demand_units_per_minute INTEGER NOT NULL CHECK (demand_units_per_minute >= 0),
    capacity_per_instance INTEGER NOT NULL CHECK (capacity_per_instance > 0),
    min_instances INTEGER NOT NULL CHECK (min_instances >= 1),
    max_instances INTEGER NOT NULL CHECK (max_instances >= min_instances)
);
CREATE TABLE IF NOT EXISTS cs_day118.deployments (
    deployment_id TEXT PRIMARY KEY,
    plan_id TEXT NOT NULL REFERENCES cs_day118.resource_plans(plan_id),
    region TEXT NOT NULL,
    availability_zone TEXT NOT NULL,
    deployed_instances INTEGER NOT NULL CHECK (deployed_instances >= 0),
    deployment_state TEXT NOT NULL CHECK (deployment_state IN ('PLANNED','ACTIVE','DEGRADED','RETIRED'))
);
CREATE TABLE IF NOT EXISTS cs_day118.scaling_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    plan_id TEXT NOT NULL REFERENCES cs_day118.resource_plans(plan_id),
    previous_instances INTEGER NOT NULL,
    new_instances INTEGER NOT NULL,
    trigger_metric TEXT NOT NULL,
    observed_value NUMERIC(12,3) NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO cs_day118.cloud_services VALUES
('api','Public API','PAAS','Platform'),
('worker','Worker Pool','IAAS','Data Operations'),
('mail','Managed Mail','SAAS','Business Applications')
ON CONFLICT (service_id) DO NOTHING;
INSERT INTO cs_day118.resource_plans VALUES
('plan-api','api',0.08,235,100,2,8),
('plan-worker','worker',0.12,410,150,1,10),
('plan-mail','mail',0.02,50,100,1,2)
ON CONFLICT (plan_id) DO NOTHING;
INSERT INTO cs_day118.deployments VALUES
('dep-api','plan-api','ap-south-1','zone-a',3,'ACTIVE'),
('dep-worker','plan-worker','ap-south-1','zone-b',3,'ACTIVE'),
('dep-mail','plan-mail','global','managed',1,'ACTIVE')
ON CONFLICT (deployment_id) DO NOTHING;
INSERT INTO cs_day118.scaling_events(plan_id,previous_instances,new_instances,trigger_metric,observed_value)
VALUES ('plan-api',2,3,'requests_per_minute',235),
       ('plan-worker',2,3,'queue_depth',410)
ON CONFLICT DO NOTHING;

WITH sizing AS (
    SELECT p.*, CEIL(p.demand_units_per_minute::NUMERIC /
                     p.capacity_per_instance) AS desired_instances
    FROM cs_day118.resource_plans p
)
SELECT s.plan_id, c.service_model,
       s.desired_instances,
       LEAST(s.max_instances,GREATEST(s.min_instances,s.desired_instances)) AS planned_instances,
       ROUND(LEAST(s.max_instances,GREATEST(s.min_instances,s.desired_instances)) *
             s.hourly_unit_rate * 730, 2) AS illustrative_monthly_compute
FROM sizing s JOIN cs_day118.cloud_services c USING(service_id)
ORDER BY s.plan_id;

SELECT * FROM cs_day118.scaling_events ORDER BY event_id;
COMMIT;

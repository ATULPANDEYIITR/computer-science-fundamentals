/*
Day 117 - Systems Programming Fundamentals.
Relational teaching model for process metadata, descriptors and memory regions.
Rows describe sample state; they are not the operating system's process table.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day117;
CREATE TABLE IF NOT EXISTS cs_day117.processes (
    pid BIGINT PRIMARY KEY CHECK (pid > 0),
    process_name TEXT NOT NULL,
    owner_name TEXT NOT NULL,
    process_state TEXT NOT NULL CHECK (process_state IN ('RUNNING','SLEEPING','TERMINATING','EXITED')),
    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day117.open_descriptors (
    pid BIGINT NOT NULL REFERENCES cs_day117.processes(pid),
    fd INTEGER NOT NULL CHECK (fd >= 0),
    resource_path TEXT NOT NULL,
    access_mode TEXT NOT NULL CHECK (access_mode IN ('READ','WRITE','READ_WRITE')),
    PRIMARY KEY(pid, fd)
);
CREATE TABLE IF NOT EXISTS cs_day117.memory_regions (
    region_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    pid BIGINT NOT NULL REFERENCES cs_day117.processes(pid),
    start_address BIGINT NOT NULL CHECK (start_address >= 0),
    region_size BIGINT NOT NULL CHECK (region_size > 0),
    region_type TEXT NOT NULL CHECK (region_type IN ('CODE','HEAP','STACK','MAPPED')),
    CHECK (start_address + region_size > start_address)
);
CREATE TABLE IF NOT EXISTS cs_day117.syscall_audit (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    pid BIGINT NOT NULL REFERENCES cs_day117.processes(pid),
    syscall_name TEXT NOT NULL,
    result_code INTEGER NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO cs_day117.processes VALUES
(1201,'report-worker','learner','RUNNING',CURRENT_TIMESTAMP),
(1202,'file-indexer','learner','SLEEPING',CURRENT_TIMESTAMP)
ON CONFLICT (pid) DO NOTHING;
INSERT INTO cs_day117.open_descriptors VALUES
(1201,3,'/data/report.txt','READ'),
(1201,4,'/var/log/report.log','WRITE')
ON CONFLICT (pid,fd) DO NOTHING;
INSERT INTO cs_day117.memory_regions(pid,start_address,region_size,region_type) VALUES
(1201,0,4096,'CODE'),(1201,4096,8192,'HEAP'),(1201,12288,4096,'STACK')
ON CONFLICT DO NOTHING;
INSERT INTO cs_day117.syscall_audit(pid,syscall_name,result_code) VALUES
(1201,'openat',0),(1201,'read',128),(1201,'close',0),(1201,'openat',-13)
ON CONFLICT DO NOTHING;

SELECT p.pid, p.process_name, p.process_state, d.fd, d.resource_path, d.access_mode
FROM cs_day117.processes p
LEFT JOIN cs_day117.open_descriptors d USING(pid)
ORDER BY p.pid, d.fd;
SELECT pid, SUM(region_size) AS total_virtual_region_bytes
FROM cs_day117.memory_regions GROUP BY pid ORDER BY pid;
SELECT syscall_name, result_code, COUNT(*) AS event_count
FROM cs_day117.syscall_audit
GROUP BY syscall_name, result_code ORDER BY syscall_name, result_code;
COMMIT;

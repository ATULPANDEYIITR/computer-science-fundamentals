/*
Day 113 - Version Control: relational representation of a Git-like DAG.
A commit row is immutable conceptually; branches are mutable references.
This schema is a teaching model, not Git's content-addressed object database.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day113;
CREATE TABLE IF NOT EXISTS cs_day113.commits (
    commit_id TEXT PRIMARY KEY,
    message TEXT NOT NULL,
    author_id TEXT NOT NULL,
    committed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day113.commit_parents (
    commit_id TEXT NOT NULL REFERENCES cs_day113.commits(commit_id),
    parent_id TEXT NOT NULL REFERENCES cs_day113.commits(commit_id),
    parent_order SMALLINT NOT NULL CHECK (parent_order >= 1),
    PRIMARY KEY(commit_id, parent_order),
    CHECK(commit_id <> parent_id)
);
CREATE TABLE IF NOT EXISTS cs_day113.branches (
    branch_name TEXT PRIMARY KEY,
    tip_commit TEXT NOT NULL REFERENCES cs_day113.commits(commit_id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS cs_day113.file_changes (
    commit_id TEXT NOT NULL REFERENCES cs_day113.commits(commit_id),
    file_path TEXT NOT NULL,
    change_type TEXT NOT NULL CHECK (change_type IN ('ADD','MODIFY','DELETE','RENAME')),
    content_digest TEXT,
    PRIMARY KEY(commit_id, file_path)
);
INSERT INTO cs_day113.commits(commit_id,message,author_id) VALUES
('c1','Initial project','learner'),('c2','Add API contract','learner'),
('c3','Implement report export','learner'),('c4','Update documentation','learner'),
('c5','Merge feature/report into main','learner')
ON CONFLICT (commit_id) DO NOTHING;
INSERT INTO cs_day113.commit_parents VALUES
('c2','c1',1),('c3','c2',1),('c4','c2',1),('c5','c4',1),('c5','c3',2)
ON CONFLICT DO NOTHING;
INSERT INTO cs_day113.branches VALUES
('main','c5',CURRENT_TIMESTAMP),('feature/report','c3',CURRENT_TIMESTAMP)
ON CONFLICT (branch_name) DO UPDATE SET tip_commit=EXCLUDED.tip_commit;
INSERT INTO cs_day113.file_changes VALUES
('c2','api/openapi.yaml','ADD','example-digest-api'),
('c3','src/report_export.py','ADD','example-digest-report'),
('c4','README.md','MODIFY','example-digest-readme')
ON CONFLICT DO NOTHING;

SELECT b.branch_name, b.tip_commit, c.message
FROM cs_day113.branches b JOIN cs_day113.commits c
  ON c.commit_id=b.tip_commit
ORDER BY b.branch_name;

-- Recursive ancestry query for a selected descendant commit.
WITH RECURSIVE ancestry(commit_id, depth) AS (
    SELECT 'c5'::TEXT, 0
    UNION ALL
    SELECT p.parent_id, a.depth + 1
    FROM ancestry a
    JOIN cs_day113.commit_parents p ON p.commit_id=a.commit_id
)
SELECT DISTINCT a.commit_id, a.depth, c.message
FROM ancestry a JOIN cs_day113.commits c USING(commit_id)
ORDER BY a.depth, a.commit_id;
COMMIT;

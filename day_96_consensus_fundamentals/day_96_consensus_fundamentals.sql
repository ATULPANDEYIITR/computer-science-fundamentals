/*
 * CONSENSUS FUNDAMENTALS
 * PostgreSQL distributed coordination database.
 *
 * Domain:
 *   Clusters
 *   Nodes
 *   Terms
 *   Elections
 *   Votes
 *   Leaders
 *   Replicated log entries
 *   Replication acknowledgements
 *   Commit decisions
 *   State-machine operations
 *   Network availability
 *   Audit records
 *
 * Target: PostgreSQL 15+
 *
 * The database models consensus metadata and validates quorum
 * and state transitions. It does not implement a network protocol.
 */

BEGIN;

DROP SCHEMA IF EXISTS consensus CASCADE;

CREATE SCHEMA consensus;

SET search_path TO consensus, public;

-- ------------------------------------------------------------
-- 1. DOMAIN TYPES
-- ------------------------------------------------------------

CREATE TYPE node_role AS ENUM (
    'FOLLOWER',
    'CANDIDATE',
    'LEADER'
);

CREATE TYPE node_status AS ENUM (
    'AVAILABLE',
    'UNAVAILABLE'
);

CREATE TYPE election_status AS ENUM (
    'STARTED',
    'WON',
    'FAILED'
);

CREATE TYPE log_status AS ENUM (
    'PROPOSED',
    'COMMITTED'
);

CREATE TYPE operation_status AS ENUM (
    'PENDING',
    'COMMITTED',
    'REJECTED'
);

-- ------------------------------------------------------------
-- 2. CLUSTER MEMBERSHIP
-- ------------------------------------------------------------

CREATE TABLE clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_name VARCHAR(100) NOT NULL UNIQUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (length(trim(cluster_name)) > 0)
);

CREATE TABLE nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    node_name VARCHAR(100) NOT NULL,

    role node_role NOT NULL DEFAULT 'FOLLOWER',

    status node_status NOT NULL DEFAULT 'AVAILABLE',

    current_term BIGINT NOT NULL DEFAULT 0,

    voted_for BIGINT,

    commit_index BIGINT NOT NULL DEFAULT 0,

    last_applied BIGINT NOT NULL DEFAULT 0,

    last_heartbeat TIMESTAMPTZ,

    registered_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (cluster_id, node_name),

    UNIQUE (cluster_id, node_id),

    CHECK (current_term >= 0),

    CHECK (commit_index >= 0),

    CHECK (last_applied >= 0),

    CHECK (last_applied <= commit_index)
);

ALTER TABLE nodes
ADD CONSTRAINT fk_node_voted_for
FOREIGN KEY (cluster_id, voted_for)
REFERENCES nodes(cluster_id, node_id)
DEFERRABLE INITIALLY DEFERRED;

-- ------------------------------------------------------------
-- 3. ELECTIONS AND VOTES
-- ------------------------------------------------------------

CREATE TABLE elections (
    election_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    term BIGINT NOT NULL,

    candidate_id BIGINT NOT NULL,

    status election_status NOT NULL DEFAULT 'STARTED',

    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    completed_at TIMESTAMPTZ,

    UNIQUE (cluster_id, term),

    FOREIGN KEY (cluster_id, candidate_id)
        REFERENCES nodes(cluster_id, node_id),

    CHECK (term > 0),

    CHECK (
        (status = 'STARTED' AND completed_at IS NULL)
        OR
        (status <> 'STARTED' AND completed_at IS NOT NULL)
    )
);

CREATE TABLE votes (
    vote_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    election_id BIGINT NOT NULL
        REFERENCES elections(election_id)
        ON DELETE CASCADE,

    voter_id BIGINT NOT NULL,

    granted BOOLEAN NOT NULL,

    reason VARCHAR(300),

    voted_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (election_id, voter_id),

    FOREIGN KEY (voter_id)
        REFERENCES nodes(node_id),

    CHECK (reason IS NULL OR length(reason) <= 300)
);

-- ------------------------------------------------------------
-- 4. LEADER HISTORY
-- ------------------------------------------------------------

CREATE TABLE leader_history (
    leader_history_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    node_id BIGINT NOT NULL,

    term BIGINT NOT NULL,

    elected_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    stepped_down_at TIMESTAMPTZ,

    UNIQUE (cluster_id, term),

    FOREIGN KEY (cluster_id, node_id)
        REFERENCES nodes(cluster_id, node_id),

    CHECK (
        stepped_down_at IS NULL
        OR stepped_down_at >= elected_at
    )
);

CREATE UNIQUE INDEX idx_one_active_leader_per_cluster
ON leader_history(cluster_id)
WHERE stepped_down_at IS NULL;

-- ------------------------------------------------------------
-- 5. REPLICATED LOG
-- ------------------------------------------------------------

CREATE TABLE log_entries (
    log_entry_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    log_index BIGINT NOT NULL,

    term BIGINT NOT NULL,

    leader_id BIGINT NOT NULL,

    command VARCHAR(256) NOT NULL,

    checksum TEXT NOT NULL,

    status log_status NOT NULL DEFAULT 'PROPOSED',

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    committed_at TIMESTAMPTZ,

    UNIQUE (cluster_id, log_index),

    UNIQUE (cluster_id, log_entry_id),

    FOREIGN KEY (cluster_id, leader_id)
        REFERENCES nodes(cluster_id, node_id),

    CHECK (log_index > 0),

    CHECK (term > 0),

    CHECK (length(trim(command)) > 0),

    CHECK (length(checksum) = 64),

    CHECK (
        (status = 'PROPOSED' AND committed_at IS NULL)
        OR
        (status = 'COMMITTED' AND committed_at IS NOT NULL)
    )
);

CREATE TABLE replication_acknowledgements (
    acknowledgement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL,

    log_entry_id BIGINT NOT NULL,

    node_id BIGINT NOT NULL,

    acknowledged_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (cluster_id, log_entry_id)
        REFERENCES log_entries(cluster_id, log_entry_id)
        ON DELETE CASCADE,

    FOREIGN KEY (cluster_id, node_id)
        REFERENCES nodes(cluster_id, node_id),

    UNIQUE (log_entry_id, node_id)
);

-- ------------------------------------------------------------
-- 6. STATE-MACHINE OPERATIONS
-- ------------------------------------------------------------

CREATE TABLE state_machine (
    cluster_id BIGINT NOT NULL
        REFERENCES clusters(cluster_id)
        ON DELETE CASCADE,

    state_key VARCHAR(100) NOT NULL,

    state_value TEXT NOT NULL,

    last_log_index BIGINT NOT NULL,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (cluster_id, state_key),

    CHECK (length(trim(state_key)) > 0),

    CHECK (last_log_index > 0)
);

CREATE TABLE coordination_operations (
    operation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT NOT NULL,

    log_entry_id BIGINT NOT NULL,

    operation_type VARCHAR(50) NOT NULL,

    status operation_status NOT NULL DEFAULT 'PENDING',

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    completed_at TIMESTAMPTZ,

    FOREIGN KEY (cluster_id, log_entry_id)
        REFERENCES log_entries(cluster_id, log_entry_id),

    CHECK (length(trim(operation_type)) > 0),

    CHECK (
        (status = 'PENDING' AND completed_at IS NULL)
        OR
        (status <> 'PENDING' AND completed_at IS NOT NULL)
    )
);

-- ------------------------------------------------------------
-- 7. AUDIT RECORDS
-- ------------------------------------------------------------

CREATE TABLE consensus_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    cluster_id BIGINT
        REFERENCES clusters(cluster_id)
        ON DELETE SET NULL,

    actor VARCHAR(100) NOT NULL,

    event_type VARCHAR(100) NOT NULL,

    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ------------------------------------------------------------
-- 8. PERFORMANCE INDEXES
-- ------------------------------------------------------------

CREATE INDEX idx_nodes_cluster_status
ON nodes(cluster_id, status);

CREATE INDEX idx_nodes_term
ON nodes(cluster_id, current_term DESC);

CREATE INDEX idx_elections_cluster_term
ON elections(cluster_id, term DESC);

CREATE INDEX idx_votes_election_granted
ON votes(election_id, granted);

CREATE INDEX idx_log_cluster_status
ON log_entries(cluster_id, status, log_index);

CREATE INDEX idx_log_leader_term
ON log_entries(cluster_id, leader_id, term);

CREATE INDEX idx_replication_entry
ON replication_acknowledgements(log_entry_id);

CREATE INDEX idx_replication_node
ON replication_acknowledgements(node_id);

CREATE INDEX idx_audit_cluster_time
ON consensus_audit(cluster_id, created_at DESC);

-- ------------------------------------------------------------
-- 9. QUORUM FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION required_quorum(
    p_cluster_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_members BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO v_members
    FROM nodes
    WHERE cluster_id = p_cluster_id;

    IF v_members < 3 THEN
        RAISE EXCEPTION
            'Cluster % requires at least three members',
            p_cluster_id;
    END IF;

    RETURN (v_members / 2) + 1;
END;
$$;

-- ------------------------------------------------------------
-- 10. ELECTION VOTE VALIDATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION record_vote(
    p_election_id BIGINT,
    p_voter_id BIGINT,
    p_granted BOOLEAN,
    p_reason VARCHAR DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_cluster_id BIGINT;
    v_candidate_id BIGINT;
    v_term BIGINT;
    v_voter_term BIGINT;
    v_voter_status node_status;
    v_voter_vote BIGINT;
    v_election_status election_status;
    v_vote_id BIGINT;
BEGIN
    SELECT
        e.cluster_id,
        e.candidate_id,
        e.term,
        e.status
    INTO
        v_cluster_id,
        v_candidate_id,
        v_term,
        v_election_status
    FROM elections e
    WHERE e.election_id = p_election_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Election does not exist';
    END IF;

    IF v_election_status <> 'STARTED' THEN
        RAISE EXCEPTION 'Election is already closed';
    END IF;

    SELECT current_term, status, voted_for
    INTO v_voter_term, v_voter_status, v_voter_vote
    FROM nodes
    WHERE node_id = p_voter_id
      AND cluster_id = v_cluster_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Voter is not a cluster member';
    END IF;

    IF v_voter_status <> 'AVAILABLE' THEN
        RAISE EXCEPTION 'Unavailable node cannot vote';
    END IF;

    IF v_voter_term > v_term THEN
        RAISE EXCEPTION 'Stale election term';
    END IF;

    IF v_voter_vote IS NOT NULL
       AND v_voter_vote <> v_candidate_id
       AND v_voter_term = v_term THEN
        RAISE EXCEPTION
            'Node % has already voted in term %',
            p_voter_id,
            v_term;
    END IF;

    IF p_granted THEN
        UPDATE nodes
        SET current_term = v_term,
            voted_for = v_candidate_id,
            role = 'FOLLOWER'
        WHERE node_id = p_voter_id;
    END IF;

    INSERT INTO votes (
        election_id,
        voter_id,
        granted,
        reason
    )
    VALUES (
        p_election_id,
        p_voter_id,
        p_granted,
        p_reason
    )
    RETURNING vote_id INTO v_vote_id;

    INSERT INTO consensus_audit (
        cluster_id,
        actor,
        event_type,
        event_details
    )
    VALUES (
        v_cluster_id,
        'ELECTION_SERVICE',
        'VOTE_RECORDED',
        jsonb_build_object(
            'election_id', p_election_id,
            'voter_id', p_voter_id,
            'granted', p_granted
        )
    );

    RETURN v_vote_id;
END;
$$;

-- ------------------------------------------------------------
-- 11. ELECTION RESULT EVALUATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_election(
    p_election_id BIGINT
)
RETURNS election_status
LANGUAGE plpgsql
AS $$
DECLARE
    v_cluster_id BIGINT;
    v_candidate_id BIGINT;
    v_term BIGINT;
    v_status election_status;
    v_votes BIGINT;
    v_required BIGINT;
    v_available BIGINT;
BEGIN
    SELECT cluster_id, candidate_id, term, status
    INTO v_cluster_id, v_candidate_id, v_term, v_status
    FROM elections
    WHERE election_id = p_election_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Election does not exist';
    END IF;

    IF v_status <> 'STARTED' THEN
        RETURN v_status;
    END IF;

    v_required := required_quorum(v_cluster_id);

    SELECT COUNT(*)
    INTO v_votes
    FROM votes
    WHERE election_id = p_election_id
      AND granted = TRUE;

    SELECT COUNT(*)
    INTO v_available
    FROM nodes
    WHERE cluster_id = v_cluster_id
      AND status = 'AVAILABLE';

    IF v_votes >= v_required THEN
        UPDATE elections
        SET status = 'WON',
            completed_at = CURRENT_TIMESTAMP
        WHERE election_id = p_election_id;

        UPDATE leader_history
        SET stepped_down_at = CURRENT_TIMESTAMP
        WHERE cluster_id = v_cluster_id
          AND stepped_down_at IS NULL;

        UPDATE nodes
        SET role = 'FOLLOWER'
        WHERE cluster_id = v_cluster_id;

        UPDATE nodes
        SET role = 'LEADER',
            current_term = v_term
        WHERE node_id = v_candidate_id;

        INSERT INTO leader_history (
            cluster_id,
            node_id,
            term
        )
        VALUES (
            v_cluster_id,
            v_candidate_id,
            v_term
        );

        RETURN 'WON';
    END IF;

    IF v_available < v_required THEN
        UPDATE elections
        SET status = 'FAILED',
            completed_at = CURRENT_TIMESTAMP
        WHERE election_id = p_election_id;

        RETURN 'FAILED';
    END IF;

    RETURN 'STARTED';
END;
$$;

-- ------------------------------------------------------------
-- 12. REPLICATION ACKNOWLEDGEMENT VALIDATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_replication_ack()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_cluster_id BIGINT;
    v_entry_term BIGINT;
    v_entry_leader BIGINT;
    v_entry_status log_status;
    v_node_term BIGINT;
    v_node_status node_status;
BEGIN
    SELECT cluster_id, term, leader_id, status
    INTO
        v_cluster_id,
        v_entry_term,
        v_entry_leader,
        v_entry_status
    FROM log_entries
    WHERE log_entry_id = NEW.log_entry_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Log entry does not exist';
    END IF;

    IF v_entry_status = 'COMMITTED' THEN
        RAISE EXCEPTION
            'Cannot modify replication acknowledgements after commitment';
    END IF;

    IF NEW.cluster_id <> v_cluster_id THEN
        RAISE EXCEPTION 'Cluster mismatch';
    END IF;

    SELECT current_term, status
    INTO v_node_term, v_node_status
    FROM nodes
    WHERE node_id = NEW.node_id
      AND cluster_id = NEW.cluster_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Acknowledging node is not a cluster member';
    END IF;

    IF v_node_status <> 'AVAILABLE' THEN
        RAISE EXCEPTION 'Unavailable node cannot acknowledge replication';
    END IF;

    IF v_node_term > v_entry_term THEN
        RAISE EXCEPTION 'Acknowledgement has stale term';
    END IF;

    IF NEW.node_id = v_entry_leader THEN
        RAISE EXCEPTION
            'Leader self-acknowledgement is recorded separately';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_replication_ack
BEFORE INSERT ON replication_acknowledgements
FOR EACH ROW
EXECUTE FUNCTION validate_replication_ack();

-- ------------------------------------------------------------
-- 13. COMMIT ELIGIBILITY
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION can_commit_entry(
    p_log_entry_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_cluster_id BIGINT;
    v_leader_id BIGINT;
    v_status log_status;
    v_acknowledgements BIGINT;
    v_required BIGINT;
    v_leader_available BOOLEAN;
BEGIN
    SELECT cluster_id, leader_id, status
    INTO v_cluster_id, v_leader_id, v_status
    FROM log_entries
    WHERE log_entry_id = p_log_entry_id;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF v_status = 'COMMITTED' THEN
        RETURN TRUE;
    END IF;

    SELECT status = 'AVAILABLE'
    INTO v_leader_available
    FROM nodes
    WHERE node_id = v_leader_id
      AND role = 'LEADER';

    IF COALESCE(v_leader_available, FALSE) = FALSE THEN
        RETURN FALSE;
    END IF;

    SELECT COUNT(DISTINCT node_id)
    INTO v_acknowledgements
    FROM replication_acknowledgements
    WHERE log_entry_id = p_log_entry_id;

    -- The leader is included as one replication participant.
    v_acknowledgements := v_acknowledgements + 1;

    v_required := required_quorum(v_cluster_id);

    RETURN v_acknowledgements >= v_required;
END;
$$;

-- ------------------------------------------------------------
-- 14. COMMIT PROCEDURE
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE commit_log_entry(
    p_log_entry_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_cluster_id BIGINT;
    v_log_index BIGINT;
    v_leader_id BIGINT;
    v_term BIGINT;
    v_command TEXT;
    v_key TEXT;
    v_value TEXT;
BEGIN
    SELECT
        cluster_id,
        log_index,
        leader_id,
        term,
        command
    INTO
        v_cluster_id,
        v_log_index,
        v_leader_id,
        v_term,
        v_command
    FROM log_entries
    WHERE log_entry_id = p_log_entry_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Log entry not found';
    END IF;

    IF NOT can_commit_entry(p_log_entry_id) THEN
        RAISE EXCEPTION
            'Entry % does not have sufficient quorum',
            p_log_entry_id;
    END IF;

    UPDATE log_entries
    SET status = 'COMMITTED',
        committed_at = CURRENT_TIMESTAMP
    WHERE log_entry_id = p_log_entry_id
      AND status = 'PROPOSED';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Entry is already committed';
    END IF;

    -- Example deterministic state-machine command: key=value.
    IF position('=' IN v_command) > 1 THEN
        v_key := split_part(v_command, '=', 1);
        v_value := substring(
            v_command FROM position('=' IN v_command) + 1
        );

        INSERT INTO state_machine (
            cluster_id,
            state_key,
            state_value,
            last_log_index
        )
        VALUES (
            v_cluster_id,
            v_key,
            v_value,
            v_log_index
        )
        ON CONFLICT (cluster_id, state_key)
        DO UPDATE SET
            state_value = EXCLUDED.state_value,
            last_log_index = EXCLUDED.last_log_index,
            updated_at = CURRENT_TIMESTAMP;
    END IF;

    UPDATE nodes
    SET commit_index = GREATEST(commit_index, v_log_index),
        last_applied = GREATEST(last_applied, v_log_index)
    WHERE node_id = v_leader_id;

    INSERT INTO coordination_operations (
        cluster_id,
        log_entry_id,
        operation_type,
        status,
        completed_at
    )
    VALUES (
        v_cluster_id,
        p_log_entry_id,
        'STATE_MACHINE_UPDATE',
        'COMMITTED',
        CURRENT_TIMESTAMP
    );

    INSERT INTO consensus_audit (
        cluster_id,
        actor,
        event_type,
        event_details
    )
    VALUES (
        v_cluster_id,
        'COMMIT_SERVICE',
        'LOG_COMMITTED',
        jsonb_build_object(
            'log_entry_id', p_log_entry_id,
            'log_index', v_log_index,
            'term', v_term
        )
    );
END;
$$;

-- ------------------------------------------------------------
-- 15. REPORTING VIEWS
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW cluster_membership_report AS
SELECT
    c.cluster_id,
    c.cluster_name,
    COUNT(n.node_id) AS total_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.status = 'AVAILABLE'
    ) AS available_nodes,
    COUNT(n.node_id) FILTER (
        WHERE n.role = 'LEADER'
    ) AS leaders,
    CASE
        WHEN COUNT(n.node_id) >= 3
        THEN FLOOR(COUNT(n.node_id) / 2.0)::BIGINT + 1
        ELSE NULL
    END AS required_quorum
FROM clusters c
LEFT JOIN nodes n
    ON n.cluster_id = c.cluster_id
GROUP BY c.cluster_id, c.cluster_name;

CREATE OR REPLACE VIEW election_report AS
SELECT
    e.election_id,
    c.cluster_name,
    e.term,
    candidate.node_name AS candidate,
    COUNT(v.vote_id) FILTER (
        WHERE v.granted
    ) AS granted_votes,
    COUNT(v.vote_id) AS total_votes,
    e.status,
    e.started_at,
    e.completed_at
FROM elections e
JOIN clusters c
    ON c.cluster_id = e.cluster_id
JOIN nodes candidate
    ON candidate.node_id = e.candidate_id
LEFT JOIN votes v
    ON v.election_id = e.election_id
GROUP BY
    e.election_id,
    c.cluster_name,
    candidate.node_name;

CREATE OR REPLACE VIEW replication_report AS
SELECT
    l.log_entry_id,
    c.cluster_name,
    l.log_index,
    l.term,
    n.node_name AS leader,
    l.command,
    l.status,
    COUNT(DISTINCT a.node_id) + 1 AS replication_count,
    required_quorum(l.cluster_id) AS required_quorum,
    can_commit_entry(l.log_entry_id) AS eligible_to_commit
FROM log_entries l
JOIN clusters c
    ON c.cluster_id = l.cluster_id
JOIN nodes n
    ON n.node_id = l.leader_id
LEFT JOIN replication_acknowledgements a
    ON a.log_entry_id = l.log_entry_id
GROUP BY
    l.log_entry_id,
    c.cluster_name,
    n.node_name;

-- ------------------------------------------------------------
-- 16. SAMPLE CLUSTER
-- ------------------------------------------------------------

INSERT INTO clusters(cluster_name)
VALUES ('FINANCIAL-TRANSACTION-CLUSTER');

INSERT INTO nodes (
    cluster_id,
    node_name,
    current_term
)
SELECT
    c.cluster_id,
    n.node_name,
    0
FROM clusters c
CROSS JOIN (
    VALUES
        ('NODE-A'),
        ('NODE-B'),
        ('NODE-C'),
        ('NODE-D'),
        ('NODE-E')
) AS n(node_name)
WHERE c.cluster_name = 'FINANCIAL-TRANSACTION-CLUSTER';

-- ------------------------------------------------------------
-- 17. SAMPLE ELECTION
-- ------------------------------------------------------------

INSERT INTO elections (
    cluster_id,
    term,
    candidate_id
)
SELECT
    c.cluster_id,
    1,
    n.node_id
FROM clusters c
JOIN nodes n
    ON n.cluster_id = c.cluster_id
WHERE c.cluster_name = 'FINANCIAL-TRANSACTION-CLUSTER'
  AND n.node_name = 'NODE-A';

-- Candidate self-vote.
INSERT INTO votes (
    election_id,
    voter_id,
    granted,
    reason
)
SELECT
    e.election_id,
    candidate.node_id,
    TRUE,
    'Candidate self-vote'
FROM elections e
JOIN nodes candidate
    ON candidate.node_id = e.candidate_id;

-- Other nodes grant votes.
INSERT INTO votes (
    election_id,
    voter_id,
    granted,
    reason
)
SELECT
    e.election_id,
    n.node_id,
    TRUE,
    'Eligible voter with up-to-date log'
FROM elections e
JOIN nodes n
    ON n.cluster_id = e.cluster_id
WHERE n.node_name IN ('NODE-B', 'NODE-C')
  AND n.node_id <> e.candidate_id;

SELECT evaluate_election(election_id)
FROM elections
WHERE term = 1;

-- ------------------------------------------------------------
-- 18. SAMPLE LOG ENTRY
-- ------------------------------------------------------------

INSERT INTO log_entries (
    cluster_id,
    log_index,
    term,
    leader_id,
    command,
    checksum
)
SELECT
    c.cluster_id,
    1,
    1,
    n.node_id,
    'account_balance=50000',
    encode(
        sha256(
            convert_to('account_balance=50000', 'UTF8')
        ),
        'hex'
    )
FROM clusters c
JOIN nodes n
    ON n.cluster_id = c.cluster_id
WHERE c.cluster_name = 'FINANCIAL-TRANSACTION-CLUSTER'
  AND n.node_name = 'NODE-A';

-- NODE-A is the leader and its acknowledgement is implicit.
-- NODE-B and NODE-C acknowledge replicated entry 1.

INSERT INTO replication_acknowledgements (
    cluster_id,
    log_entry_id,
    node_id
)
SELECT
    l.cluster_id,
    l.log_entry_id,
    n.node_id
FROM log_entries l
JOIN nodes n
    ON n.cluster_id = l.cluster_id
WHERE l.log_index = 1
  AND n.node_name IN ('NODE-B', 'NODE-C');

-- ------------------------------------------------------------
-- 19. TRANSACTIONAL COMMIT
-- ------------------------------------------------------------

DO $$
DECLARE
    v_entry_id BIGINT;
BEGIN
    SELECT log_entry_id
    INTO v_entry_id
    FROM log_entries
    WHERE log_index = 1;

    IF NOT can_commit_entry(v_entry_id) THEN
        RAISE EXCEPTION 'Sample entry failed quorum validation';
    END IF;

    CALL commit_log_entry(v_entry_id);
END;
$$;

-- ------------------------------------------------------------
-- 20. SAMPLE FAILURE: INSUFFICIENT QUORUM
-- ------------------------------------------------------------

INSERT INTO log_entries (
    cluster_id,
    log_index,
    term,
    leader_id,
    command,
    checksum
)
SELECT
    c.cluster_id,
    2,
    1,
    n.node_id,
    'payment_status=approved',
    encode(
        sha256(
            convert_to('payment_status=approved', 'UTF8')
        ),
        'hex'
    )
FROM clusters c
JOIN nodes n
    ON n.cluster_id = c.cluster_id
WHERE c.cluster_name = 'FINANCIAL-TRANSACTION-CLUSTER'
  AND n.node_name = 'NODE-A';

-- Only NODE-B acknowledges. The leader plus NODE-B
-- provides two replicas, below the required majority of three.

INSERT INTO replication_acknowledgements (
    cluster_id,
    log_entry_id,
    node_id
)
SELECT
    l.cluster_id,
    l.log_entry_id,
    n.node_id
FROM log_entries l
JOIN nodes n
    ON n.cluster_id = l.cluster_id
WHERE l.log_index = 2
  AND n.node_name = 'NODE-B';

-- ------------------------------------------------------------
-- 21. RETRIEVAL AND EVALUATION QUERIES
-- ------------------------------------------------------------

-- Cluster membership and quorum.
SELECT *
FROM cluster_membership_report;

-- Current leaders.
SELECT
    c.cluster_name,
    n.node_name,
    n.current_term,
    n.status
FROM nodes n
JOIN clusters c
    ON c.cluster_id = n.cluster_id
WHERE n.role = 'LEADER';

-- Election results.
SELECT *
FROM election_report
ORDER BY term DESC;

-- Vote decisions.
SELECT
    e.term,
    voter.node_name AS voter,
    candidate.node_name AS candidate,
    v.granted,
    v.reason
FROM votes v
JOIN elections e
    ON e.election_id = v.election_id
JOIN nodes voter
    ON voter.node_id = v.voter_id
JOIN nodes candidate
    ON candidate.node_id = e.candidate_id
ORDER BY e.term, voter.node_name;

-- Replication and commit eligibility.
SELECT *
FROM replication_report
ORDER BY log_index;

-- State-machine snapshot.
SELECT
    c.cluster_name,
    s.state_key,
    s.state_value,
    s.last_log_index,
    s.updated_at
FROM state_machine s
JOIN clusters c
    ON c.cluster_id = s.cluster_id;

-- Aggregation: committed and proposed entries.
SELECT
    cluster_id,
    status,
    COUNT(*) AS entry_count,
    MAX(log_index) AS highest_index
FROM log_entries
GROUP BY cluster_id, status;

-- CTE: determine currently eligible proposals.
WITH evaluated_entries AS (
    SELECT
        log_entry_id,
        log_index,
        command,
        can_commit_entry(log_entry_id) AS eligible
    FROM log_entries
)
SELECT *
FROM evaluated_entries
ORDER BY log_index;

-- Failed or incomplete elections.
SELECT *
FROM election_report
WHERE status <> 'WON';

-- Operations that have not completed.
SELECT *
FROM coordination_operations
WHERE status = 'PENDING';

-- Audit history.
SELECT
    event_type,
    actor,
    event_details,
    created_at
FROM consensus_audit
ORDER BY created_at DESC;

-- ------------------------------------------------------------
-- 22. SECURITY AND TRANSACTION NOTES
-- ------------------------------------------------------------

-- Production deployments should restrict direct table writes.
-- Grant execution of controlled procedures to application roles.
-- The database should not be exposed to untrusted clients.
-- Use TLS, authenticated database connections, and least privilege.
-- Election and commit procedures should be called in transactions.
-- Concurrent consensus operations require row locking and
-- application-level protocol coordination.

COMMIT;

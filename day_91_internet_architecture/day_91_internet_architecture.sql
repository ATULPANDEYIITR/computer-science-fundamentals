-- ============================================================
-- INTERNET ARCHITECTURE MANAGEMENT DATABASE
-- PostgreSQL 15+
--
-- Domains:
-- 1. Internet Service Providers
-- 2. Autonomous Systems
-- 3. ISP interconnection relationships
-- 4. BGP route advertisements and withdrawals
-- 5. DNS hierarchy and resource records
-- 6. DNS caching and query logging
-- 7. CDN infrastructure and health monitoring
-- 8. Internet request processing
-- 9. Routing and delivery analytics
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS internet_architecture;

SET search_path TO internet_architecture, public;

-- ============================================================
-- ENUMERATED DOMAIN TYPES
-- ============================================================

CREATE TYPE isp_tier AS ENUM (
    'TIER_1',
    'TIER_2',
    'TIER_3'
);

CREATE TYPE relationship_type AS ENUM (
    'CUSTOMER',
    'PROVIDER',
    'PEER'
);

CREATE TYPE route_status AS ENUM (
    'ACTIVE',
    'WITHDRAWN',
    'INVALID'
);

CREATE TYPE dns_record_type AS ENUM (
    'A',
    'AAAA',
    'CNAME',
    'NS',
    'MX',
    'TXT'
);

CREATE TYPE cdn_status AS ENUM (
    'OPERATIONAL',
    'DEGRADED',
    'UNAVAILABLE'
);

CREATE TYPE request_status AS ENUM (
    'PENDING',
    'COMPLETED',
    'FAILED'
);

-- ============================================================
-- 1. INTERNET SERVICE PROVIDERS AND AUTONOMOUS SYSTEMS
-- ============================================================

CREATE TABLE autonomous_systems (
    asn BIGINT PRIMARY KEY,
    as_name VARCHAR(150) NOT NULL,
    tier isp_tier NOT NULL,
    country_code CHAR(2) NOT NULL,
    organization VARCHAR(200),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_asn CHECK (
        asn BETWEEN 1 AND 4294967295
    ),

    CONSTRAINT valid_country_code CHECK (
        country_code ~ '^[A-Z]{2}$'
    ),

    CONSTRAINT nonempty_as_name CHECK (
        LENGTH(TRIM(as_name)) > 0
    )
);

CREATE INDEX idx_as_country
ON autonomous_systems(country_code);

CREATE INDEX idx_as_tier
ON autonomous_systems(tier);

-- ============================================================
-- 2. ISP INTERCONNECTION RELATIONSHIPS
-- ============================================================

CREATE TABLE isp_relationships (
    relationship_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    asn_a BIGINT NOT NULL
        REFERENCES autonomous_systems(asn),

    asn_b BIGINT NOT NULL
        REFERENCES autonomous_systems(asn),

    relationship relationship_type NOT NULL,

    agreement_date DATE NOT NULL DEFAULT CURRENT_DATE,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT different_autonomous_systems CHECK (
        asn_a <> asn_b
    ),

    CONSTRAINT unique_isp_relationship UNIQUE (
        asn_a,
        asn_b
    )
);

CREATE INDEX idx_relationship_asn_a
ON isp_relationships(asn_a, active);

CREATE INDEX idx_relationship_asn_b
ON isp_relationships(asn_b, active);

-- ============================================================
-- 3. IP ADDRESS PREFIXES
-- ============================================================

CREATE TABLE network_prefixes (
    prefix_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    origin_asn BIGINT NOT NULL
        REFERENCES autonomous_systems(asn),

    prefix CIDR NOT NULL,

    address_family SMALLINT GENERATED ALWAYS AS (
        family(prefix)
    ) STORED,

    registered BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_prefix_family CHECK (
        family(prefix) IN (4, 6)
    ),

    CONSTRAINT unique_origin_prefix UNIQUE (
        origin_asn,
        prefix
    )
);

CREATE INDEX idx_network_prefix_gist
ON network_prefixes USING GIST(prefix inet_ops);

CREATE INDEX idx_prefix_origin
ON network_prefixes(origin_asn);

-- ============================================================
-- 4. BGP ROUTE ADVERTISEMENTS
-- ============================================================

CREATE TABLE bgp_routes (
    route_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    router_asn BIGINT NOT NULL
        REFERENCES autonomous_systems(asn),

    prefix_id BIGINT NOT NULL
        REFERENCES network_prefixes(prefix_id),

    next_hop_asn BIGINT NOT NULL
        REFERENCES autonomous_systems(asn),

    as_path BIGINT[] NOT NULL,

    local_preference INTEGER NOT NULL DEFAULT 100,

    med INTEGER NOT NULL DEFAULT 0,

    origin_type VARCHAR(10) NOT NULL DEFAULT 'IGP',

    status route_status NOT NULL DEFAULT 'ACTIVE',

    advertised_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    withdrawn_at TIMESTAMPTZ,

    CONSTRAINT valid_local_preference CHECK (
        local_preference >= 0
    ),

    CONSTRAINT valid_med CHECK (
        med >= 0
    ),

    CONSTRAINT valid_origin CHECK (
        origin_type IN ('IGP', 'EGP', 'INCOMPLETE')
    ),

    CONSTRAINT nonempty_as_path CHECK (
        cardinality(as_path) > 0
    ),

    CONSTRAINT positive_as_path CHECK (
        0 < ALL(as_path)
    )
);

CREATE INDEX idx_bgp_active_routes
ON bgp_routes(router_asn, prefix_id)
WHERE status = 'ACTIVE';

CREATE INDEX idx_bgp_path
ON bgp_routes USING GIN(as_path);

CREATE INDEX idx_bgp_next_hop
ON bgp_routes(next_hop_asn);

-- ============================================================
-- 5. BGP ROUTE VALIDATION TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION validate_bgp_route()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    route_origin BIGINT;
BEGIN
    SELECT origin_asn
    INTO route_origin
    FROM network_prefixes
    WHERE prefix_id = NEW.prefix_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown network prefix';
    END IF;

    -- Reject local-AS loops.
    IF NEW.router_asn = ANY(NEW.as_path) THEN
        RAISE EXCEPTION
            'AS path loop: router ASN % appears in path',
            NEW.router_asn;
    END IF;

    -- The advertised route must include its origin AS.
    IF NOT route_origin = ANY(NEW.as_path) THEN
        RAISE EXCEPTION
            'Origin ASN % missing from AS path',
            route_origin;
    END IF;

    IF NEW.status = 'WITHDRAWN'
       AND NEW.withdrawn_at IS NULL THEN
        NEW.withdrawn_at := NOW();
    END IF;

    IF NEW.status = 'ACTIVE' THEN
        NEW.withdrawn_at := NULL;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_bgp_route
BEFORE INSERT OR UPDATE
ON bgp_routes
FOR EACH ROW
EXECUTE FUNCTION validate_bgp_route();

-- ============================================================
-- 6. BGP ROUTE WITHDRAWAL FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION withdraw_bgp_route(
    p_route_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    affected INTEGER;
BEGIN
    UPDATE bgp_routes
    SET status = 'WITHDRAWN',
        withdrawn_at = NOW()
    WHERE route_id = p_route_id
      AND status = 'ACTIVE';

    GET DIAGNOSTICS affected = ROW_COUNT;

    RETURN affected = 1;
END;
$$;

-- ============================================================
-- 7. BGP BEST ROUTE VIEW
-- ============================================================

CREATE OR REPLACE VIEW best_bgp_routes AS
SELECT
    route_id,
    router_asn,
    prefix_id,
    next_hop_asn,
    as_path,
    local_preference,
    med,
    cardinality(as_path) AS path_length,
    status
FROM (
    SELECT
        route.*,
        ROW_NUMBER() OVER (
            PARTITION BY router_asn, prefix_id
            ORDER BY
                local_preference DESC,
                cardinality(as_path) ASC,
                med ASC,
                next_hop_asn ASC
        ) AS route_rank
    FROM bgp_routes route
    WHERE status = 'ACTIVE'
) ranked
WHERE route_rank = 1;

-- ============================================================
-- 8. DNS ZONES
-- ============================================================

CREATE TABLE dns_zones (
    zone_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    zone_name VARCHAR(253) NOT NULL UNIQUE,

    parent_zone_id BIGINT
        REFERENCES dns_zones(zone_id),

    primary_nameserver VARCHAR(253) NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT nonempty_zone CHECK (
        LENGTH(TRIM(zone_name)) > 0
    )
);

CREATE INDEX idx_dns_parent_zone
ON dns_zones(parent_zone_id);

-- ============================================================
-- 9. DNS RESOURCE RECORDS
-- ============================================================

CREATE TABLE dns_records (
    record_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    zone_id BIGINT NOT NULL
        REFERENCES dns_zones(zone_id),

    record_name VARCHAR(253) NOT NULL,

    record_type dns_record_type NOT NULL,

    record_value TEXT NOT NULL,

    ttl_seconds INTEGER NOT NULL DEFAULT 300,

    priority INTEGER,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_ttl CHECK (
        ttl_seconds >= 0
    ),

    CONSTRAINT valid_priority CHECK (
        priority IS NULL OR priority >= 0
    ),

    CONSTRAINT nonempty_dns_value CHECK (
        LENGTH(TRIM(record_value)) > 0
    )
);

CREATE INDEX idx_dns_lookup
ON dns_records(record_name, record_type)
WHERE active = TRUE;

CREATE INDEX idx_dns_zone
ON dns_records(zone_id, active);

-- ============================================================
-- 10. DNS RECORD VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_dns_record()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    zone_domain TEXT;
BEGIN
    NEW.record_name := LOWER(
        RTRIM(TRIM(NEW.record_name), '.')
    );

    NEW.record_value := TRIM(NEW.record_value);

    SELECT LOWER(zone_name)
    INTO zone_domain
    FROM dns_zones
    WHERE zone_id = NEW.zone_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'DNS zone not found';
    END IF;

    IF NEW.record_name <> zone_domain
       AND RIGHT(
           NEW.record_name,
           LENGTH(zone_domain) + 1
       ) <> '.' || zone_domain THEN

        RAISE EXCEPTION
            'DNS record name is outside its zone';
    END IF;

    IF NEW.record_type = 'A'
       AND NEW.record_value !~
       '^(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.'
       '(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.'
       '(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.'
       '(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$' THEN

        RAISE EXCEPTION 'Invalid IPv4 DNS record';
    END IF;

    IF NEW.record_type = 'CNAME' AND EXISTS (
        SELECT 1
        FROM dns_records existing
        WHERE existing.record_name = NEW.record_name
          AND existing.active
          AND existing.record_type <> 'CNAME'
          AND existing.record_id IS DISTINCT FROM NEW.record_id
    ) THEN

        RAISE EXCEPTION
            'CNAME cannot coexist with other records';
    END IF;

    IF NEW.record_type <> 'CNAME' AND EXISTS (
        SELECT 1
        FROM dns_records existing
        WHERE existing.record_name = NEW.record_name
          AND existing.active
          AND existing.record_type = 'CNAME'
          AND existing.record_id IS DISTINCT FROM NEW.record_id
    ) THEN

        RAISE EXCEPTION
            'Other records cannot coexist with CNAME';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_dns_record
BEFORE INSERT OR UPDATE
ON dns_records
FOR EACH ROW
EXECUTE FUNCTION validate_dns_record();

-- ============================================================
-- 11. DNS QUERY AUDIT
-- ============================================================

CREATE TABLE dns_query_log (
    query_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    query_name VARCHAR(253) NOT NULL,

    record_type dns_record_type NOT NULL,

    client_ip INET,

    resolved_value TEXT,

    successful BOOLEAN NOT NULL,

    queried_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_dns_query_time
ON dns_query_log(queried_at DESC);

CREATE INDEX idx_dns_query_name
ON dns_query_log(query_name, record_type);

-- ============================================================
-- 12. CDN INFRASTRUCTURE
-- ============================================================

CREATE TABLE cdn_nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    node_name VARCHAR(120) NOT NULL UNIQUE,

    region VARCHAR(100) NOT NULL,

    country_code CHAR(2) NOT NULL,

    node_ip INET NOT NULL,

    latency_ms NUMERIC(12,3) NOT NULL,

    capacity_mbps NUMERIC(15,2) NOT NULL,

    current_load_mbps NUMERIC(15,2) NOT NULL DEFAULT 0,

    status cdn_status NOT NULL DEFAULT 'OPERATIONAL',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT positive_latency CHECK (
        latency_ms >= 0
    ),

    CONSTRAINT positive_capacity CHECK (
        capacity_mbps > 0
    ),

    CONSTRAINT valid_load CHECK (
        current_load_mbps >= 0
        AND current_load_mbps <= capacity_mbps
    )
);

CREATE INDEX idx_cdn_region_status
ON cdn_nodes(region, status);

CREATE INDEX idx_cdn_latency
ON cdn_nodes(latency_ms);

-- ============================================================
-- 13. CDN HEALTH HISTORY
-- ============================================================

CREATE TABLE cdn_health_history (
    health_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    node_id BIGINT NOT NULL
        REFERENCES cdn_nodes(node_id),

    status cdn_status NOT NULL,

    latency_ms NUMERIC(12,3) NOT NULL,

    measured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT nonnegative_health_latency CHECK (
        latency_ms >= 0
    )
);

CREATE INDEX idx_cdn_health_history
ON cdn_health_history(node_id, measured_at DESC);

-- ============================================================
-- 14. INTERNET REQUESTS
-- ============================================================

CREATE TABLE internet_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    domain VARCHAR(253) NOT NULL,

    client_ip INET NOT NULL,

    client_asn BIGINT
        REFERENCES autonomous_systems(asn),

    destination_ip INET,

    selected_route_id BIGINT
        REFERENCES bgp_routes(route_id),

    selected_cdn_node BIGINT
        REFERENCES cdn_nodes(node_id),

    content_size_mb NUMERIC(15,3) NOT NULL,

    transfer_seconds NUMERIC(15,6),

    status request_status NOT NULL DEFAULT 'PENDING',

    failure_reason TEXT,

    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CONSTRAINT positive_content_size CHECK (
        content_size_mb > 0
    ),

    CONSTRAINT positive_transfer_time CHECK (
        transfer_seconds IS NULL OR transfer_seconds >= 0
    )
);

CREATE INDEX idx_request_time
ON internet_requests(requested_at DESC);

CREATE INDEX idx_request_status
ON internet_requests(status, requested_at DESC);

CREATE INDEX idx_request_asn
ON internet_requests(client_asn);

-- ============================================================
-- 15. REQUEST STATE VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_request_state()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'COMPLETED' THEN

        IF NEW.destination_ip IS NULL
           OR NEW.selected_route_id IS NULL
           OR NEW.selected_cdn_node IS NULL
           OR NEW.transfer_seconds IS NULL THEN

            RAISE EXCEPTION
                'Completed request requires DNS, BGP and CDN results';
        END IF;

        NEW.completed_at := COALESCE(
            NEW.completed_at,
            NOW()
        );
    END IF;

    IF NEW.status = 'FAILED'
       AND NEW.failure_reason IS NULL THEN

        RAISE EXCEPTION
            'Failed request requires a failure reason';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_request_state
BEFORE INSERT OR UPDATE
ON internet_requests
FOR EACH ROW
EXECUTE FUNCTION validate_request_state();

-- ============================================================
-- 16. DNS RESOLUTION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION resolve_dns(
    p_domain TEXT,
    p_type dns_record_type DEFAULT 'A'
)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    current_domain TEXT;
    cname_target TEXT;
    result_value TEXT;
    iteration INTEGER := 0;
BEGIN
    current_domain := LOWER(
        RTRIM(TRIM(p_domain), '.')
    );

    IF current_domain = '' THEN
        RAISE EXCEPTION 'Domain cannot be empty';
    END IF;

    LOOP
        iteration := iteration + 1;

        IF iteration > 10 THEN
            RAISE EXCEPTION
                'DNS CNAME chain exceeds maximum depth';
        END IF;

        SELECT record_value
        INTO result_value
        FROM dns_records
        WHERE record_name = current_domain
          AND record_type = p_type
          AND active = TRUE
        ORDER BY record_id
        LIMIT 1;

        IF FOUND THEN
            RETURN result_value;
        END IF;

        SELECT record_value
        INTO cname_target
        FROM dns_records
        WHERE record_name = current_domain
          AND record_type = 'CNAME'
          AND active = TRUE
        LIMIT 1;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'DNS record not found for %',
                current_domain;
        END IF;

        IF cname_target = current_domain THEN
            RAISE EXCEPTION 'DNS CNAME self-reference';
        END IF;

        current_domain := LOWER(
            RTRIM(cname_target, '.')
        );
    END LOOP;
END;
$$;

-- ============================================================
-- 17. CDN EDGE SELECTION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION select_cdn_node(
    p_region TEXT,
    p_required_bandwidth NUMERIC DEFAULT 1
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    selected_id BIGINT;
BEGIN
    IF p_required_bandwidth <= 0 THEN
        RAISE EXCEPTION 'Bandwidth must be positive';
    END IF;

    SELECT node_id
    INTO selected_id
    FROM cdn_nodes
    WHERE status = 'OPERATIONAL'
      AND capacity_mbps - current_load_mbps >=
          p_required_bandwidth
    ORDER BY
        CASE
            WHEN LOWER(region) = LOWER(p_region) THEN 0
            ELSE 1
        END,
        latency_ms ASC,
        (capacity_mbps - current_load_mbps) DESC
    LIMIT 1;

    IF selected_id IS NULL THEN
        RAISE EXCEPTION 'No suitable CDN node available';
    END IF;

    RETURN selected_id;
END;
$$;

-- ============================================================
-- 18. ROUTE ELIGIBILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION is_route_active(
    p_route_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM bgp_routes
        WHERE route_id = p_route_id
          AND status = 'ACTIVE'
    );
$$;

-- ============================================================
-- 19. INTERNET REQUEST PROCESSING PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE process_internet_request(
    p_request_id BIGINT,
    p_region TEXT,
    p_required_bandwidth NUMERIC DEFAULT 10
)
LANGUAGE plpgsql
AS $$
DECLARE
    request_row internet_requests%ROWTYPE;
    resolved_address TEXT;
    selected_route BIGINT;
    selected_node BIGINT;
    selected_capacity NUMERIC;
    selected_latency NUMERIC;
    transfer_time NUMERIC;
BEGIN
    SELECT *
    INTO request_row
    FROM internet_requests
    WHERE request_id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request does not exist';
    END IF;

    IF request_row.status <> 'PENDING' THEN
        RAISE EXCEPTION
            'Only pending requests can be processed';
    END IF;

    -- DNS stage.
    resolved_address := resolve_dns(
        request_row.domain,
        'A'
    );

    -- Find the longest matching advertised prefix.
    SELECT br.route_id
    INTO selected_route
    FROM bgp_routes br
    JOIN network_prefixes np
      ON np.prefix_id = br.prefix_id
    WHERE br.router_asn = request_row.client_asn
      AND br.status = 'ACTIVE'
      AND np.prefix >>= resolved_address::inet
    ORDER BY
        masklen(np.prefix) DESC,
        br.local_preference DESC,
        cardinality(br.as_path) ASC,
        br.med ASC,
        br.next_hop_asn ASC
    LIMIT 1;

    IF selected_route IS NULL THEN
        RAISE EXCEPTION 'No active BGP route';
    END IF;

    -- CDN stage.
    selected_node := select_cdn_node(
        p_region,
        p_required_bandwidth
    );

    SELECT capacity_mbps, latency_ms
    INTO selected_capacity, selected_latency
    FROM cdn_nodes
    WHERE node_id = selected_node;

    -- Estimate transfer time using Mbps and MB.
    transfer_time :=
        (request_row.content_size_mb * 8 /
         selected_capacity)
        + (selected_latency / 1000);

    -- Commit request outcome atomically.
    UPDATE internet_requests
    SET destination_ip = resolved_address::inet,
        selected_route_id = selected_route,
        selected_cdn_node = selected_node,
        transfer_seconds = transfer_time,
        status = 'COMPLETED',
        completed_at = NOW()
    WHERE request_id = p_request_id;
END;
$$;

-- ============================================================
-- 20. SAMPLE AUTONOMOUS SYSTEMS
-- ============================================================

INSERT INTO autonomous_systems (
    asn,
    as_name,
    tier,
    country_code,
    organization
)
VALUES
    (100, 'Global Transit Network', 'TIER_1', 'US',
     'Global Transit Corporation'),

    (200, 'Regional Internet Provider', 'TIER_2', 'IN',
     'Regional Telecom Limited'),

    (300, 'Local Broadband Provider', 'TIER_3', 'IN',
     'Local Broadband Services'),

    (400, 'Global Content Network', 'TIER_2', 'US',
     'Content Distribution Corporation'),

    (500, 'Independent Peering Network', 'TIER_2', 'SG',
     'Peering Services Asia');

-- ============================================================
-- 21. SAMPLE ISP RELATIONSHIPS
-- ============================================================

INSERT INTO isp_relationships (
    asn_a,
    asn_b,
    relationship
)
VALUES
    (100, 200, 'CUSTOMER'),
    (200, 300, 'CUSTOMER'),
    (100, 400, 'CUSTOMER'),
    (200, 500, 'PEER');

-- ============================================================
-- 22. SAMPLE NETWORK PREFIXES
-- ============================================================

INSERT INTO network_prefixes (
    origin_asn,
    prefix
)
VALUES
    (400, '203.0.113.0/24'),
    (400, '198.51.100.0/24'),
    (500, '192.0.2.0/24');

-- ============================================================
-- 23. SAMPLE BGP ROUTES
-- ============================================================

INSERT INTO bgp_routes (
    router_asn,
    prefix_id,
    next_hop_asn,
    as_path,
    local_preference,
    med,
    origin_type
)
SELECT
    300,
    prefix_id,
    200,
    ARRAY[300, 200, 100, 400]::BIGINT[],
    150,
    20,
    'IGP'
FROM network_prefixes
WHERE prefix = '203.0.113.0/24'
  AND origin_asn = 400;

INSERT INTO bgp_routes (
    router_asn,
    prefix_id,
    next_hop_asn,
    as_path,
    local_preference,
    med,
    origin_type
)
SELECT
    300,
    prefix_id,
    500,
    ARRAY[300, 500]::BIGINT[],
    120,
    10,
    'IGP'
FROM network_prefixes
WHERE prefix = '192.0.2.0/24'
  AND origin_asn = 500;

-- ============================================================
-- 24. SAMPLE DNS ZONES
-- ============================================================

INSERT INTO dns_zones (
    zone_name,
    parent_zone_id,
    primary_nameserver
)
VALUES
    ('com', NULL, 'a.gtld-servers.net');

INSERT INTO dns_zones (
    zone_name,
    parent_zone_id,
    primary_nameserver
)
SELECT
    'example.com',
    zone_id,
    'ns1.example.com'
FROM dns_zones
WHERE zone_name = 'com';

-- ============================================================
-- 25. SAMPLE DNS RECORDS
-- ============================================================

INSERT INTO dns_records (
    zone_id,
    record_name,
    record_type,
    record_value,
    ttl_seconds
)
SELECT
    zone_id,
    'example.com',
    'NS',
    'ns1.example.com',
    3600
FROM dns_zones
WHERE zone_name = 'example.com';

INSERT INTO dns_records (
    zone_id,
    record_name,
    record_type,
    record_value,
    ttl_seconds
)
SELECT
    zone_id,
    'www.example.com',
    'A',
    '203.0.113.10',
    300
FROM dns_zones
WHERE zone_name = 'example.com';

INSERT INTO dns_records (
    zone_id,
    record_name,
    record_type,
    record_value,
    ttl_seconds
)
SELECT
    zone_id,
    'cdn.example.com',
    'CNAME',
    'www.example.com',
    120
FROM dns_zones
WHERE zone_name = 'example.com';

INSERT INTO dns_records (
    zone_id,
    record_name,
    record_type,
    record_value,
    ttl_seconds
)
SELECT
    zone_id,
    'ns1.example.com',
    'A',
    '192.0.2.53',
    3600
FROM dns_zones
WHERE zone_name = 'example.com';

-- ============================================================
-- 26. SAMPLE CDN NODES
-- ============================================================

INSERT INTO cdn_nodes (
    node_name,
    region,
    country_code,
    node_ip,
    latency_ms,
    capacity_mbps,
    current_load_mbps,
    status
)
VALUES
    (
        'Mumbai-Edge',
        'India',
        'IN',
        '203.0.113.20',
        12,
        1000,
        100,
        'OPERATIONAL'
    ),
    (
        'Singapore-Edge',
        'Singapore',
        'SG',
        '203.0.113.30',
        35,
        1500,
        200,
        'OPERATIONAL'
    ),
    (
        'London-Edge',
        'United Kingdom',
        'GB',
        '203.0.113.40',
        120,
        2000,
        300,
        'OPERATIONAL'
    ),
    (
        'Backup-Edge',
        'India',
        'IN',
        '203.0.113.50',
        25,
        500,
        0,
        'DEGRADED'
    );

-- ============================================================
-- 27. CDN HEALTH HISTORY
-- ============================================================

INSERT INTO cdn_health_history (
    node_id,
    status,
    latency_ms
)
SELECT
    node_id,
    status,
    latency_ms
FROM cdn_nodes;

-- ============================================================
-- 28. SAMPLE INTERNET REQUESTS
-- ============================================================

INSERT INTO internet_requests (
    domain,
    client_ip,
    client_asn,
    content_size_mb,
    status
)
VALUES
    (
        'www.example.com',
        '192.0.2.25',
        300,
        25,
        'PENDING'
    ),
    (
        'cdn.example.com',
        '192.0.2.26',
        300,
        50,
        'PENDING'
    ),
    (
        'www.example.com',
        '192.0.2.27',
        300,
        10,
        'PENDING'
    );

-- ============================================================
-- 29. PROCESS INTERNET REQUESTS TRANSACTIONALLY
-- ============================================================

DO $$
DECLARE
    current_request BIGINT;
BEGIN
    FOR current_request IN
        SELECT request_id
        FROM internet_requests
        WHERE status = 'PENDING'
        ORDER BY request_id
    LOOP
        BEGIN
            CALL process_internet_request(
                current_request,
                'India',
                10
            );

        EXCEPTION WHEN OTHERS THEN
            UPDATE internet_requests
            SET status = 'FAILED',
                failure_reason = SQLERRM
            WHERE request_id = current_request
              AND status = 'PENDING';
        END;
    END LOOP;
END;
$$;

-- ============================================================
-- 30. DNS QUERY AUDIT EXAMPLE
-- ============================================================

INSERT INTO dns_query_log (
    query_name,
    record_type,
    client_ip,
    resolved_value,
    successful
)
VALUES
    (
        'www.example.com',
        'A',
        '192.0.2.25',
        '203.0.113.10',
        TRUE
    ),
    (
        'missing.example.com',
        'A',
        '192.0.2.25',
        NULL,
        FALSE
    );

-- ============================================================
-- 31. REPORT: AUTONOMOUS SYSTEM DIRECTORY
-- ============================================================

SELECT
    asn,
    as_name,
    tier,
    country_code,
    active
FROM autonomous_systems
ORDER BY tier, asn;

-- ============================================================
-- 32. REPORT: ISP RELATIONSHIPS
-- ============================================================

SELECT
    a.asn AS first_asn,
    a.as_name AS first_isp,
    r.relationship,
    b.asn AS second_asn,
    b.as_name AS second_isp
FROM isp_relationships r
JOIN autonomous_systems a
    ON a.asn = r.asn_a
JOIN autonomous_systems b
    ON b.asn = r.asn_b
WHERE r.active = TRUE
ORDER BY a.asn, b.asn;

-- ============================================================
-- 33. REPORT: ACTIVE BGP ROUTES
-- ============================================================

SELECT
    router_asn,
    prefix_id,
    next_hop_asn,
    as_path,
    local_preference,
    med,
    cardinality(as_path) AS path_length
FROM bgp_routes
WHERE status = 'ACTIVE'
ORDER BY router_asn, local_preference DESC;

-- ============================================================
-- 34. EVALUATION: BEST ROUTE PER PREFIX
-- ============================================================

SELECT
    b.router_asn,
    p.prefix,
    b.next_hop_asn,
    b.as_path,
    b.local_preference,
    b.med
FROM best_bgp_routes b
JOIN network_prefixes p
    ON p.prefix_id = b.prefix_id
ORDER BY b.router_asn, p.prefix;

-- ============================================================
-- 35. EVALUATION: LONGEST PREFIX MATCH
-- ============================================================

SELECT
    br.route_id,
    np.prefix,
    br.next_hop_asn,
    br.as_path,
    masklen(np.prefix) AS prefix_length
FROM bgp_routes br
JOIN network_prefixes np
    ON np.prefix_id = br.prefix_id
WHERE br.router_asn = 300
  AND br.status = 'ACTIVE'
  AND np.prefix >>= '203.0.113.10'::inet
ORDER BY
    masklen(np.prefix) DESC,
    br.local_preference DESC,
    cardinality(br.as_path),
    br.med
LIMIT 1;

-- ============================================================
-- 36. RETRIEVAL: DNS RECORDS
-- ============================================================

SELECT
    z.zone_name,
    d.record_name,
    d.record_type,
    d.record_value,
    d.ttl_seconds
FROM dns_records d
JOIN dns_zones z
    ON z.zone_id = d.zone_id
WHERE d.active = TRUE
ORDER BY d.record_name, d.record_type;

-- ============================================================
-- 37. DNS RESOLUTION
-- ============================================================

SELECT resolve_dns(
    'www.example.com',
    'A'
);

SELECT resolve_dns(
    'cdn.example.com',
    'A'
);

-- ============================================================
-- 38. DNS HIERARCHY
-- ============================================================

WITH RECURSIVE domain_hierarchy AS (
    SELECT
        zone_id,
        zone_name,
        parent_zone_id,
        0 AS depth
    FROM dns_zones
    WHERE parent_zone_id IS NULL

    UNION ALL

    SELECT
        child.zone_id,
        child.zone_name,
        child.parent_zone_id,
        parent.depth + 1
    FROM dns_zones child
    JOIN domain_hierarchy parent
        ON child.parent_zone_id = parent.zone_id
)
SELECT
    zone_name,
    depth
FROM domain_hierarchy
ORDER BY depth, zone_name;

-- ============================================================
-- 39. CDN EDGE ELIGIBILITY
-- ============================================================

SELECT
    node_id,
    node_name,
    region,
    latency_ms,
    capacity_mbps,
    current_load_mbps,
    capacity_mbps - current_load_mbps AS available_capacity
FROM cdn_nodes
WHERE status = 'OPERATIONAL'
  AND capacity_mbps - current_load_mbps >= 10
ORDER BY
    CASE
        WHEN region = 'India' THEN 0
        ELSE 1
    END,
    latency_ms;

-- ============================================================
-- 40. CDN SELECTION FUNCTION TEST
-- ============================================================

SELECT select_cdn_node('India', 10);

-- ============================================================
-- 41. REQUEST PERFORMANCE REPORT
-- ============================================================

SELECT
    status,
    COUNT(*) AS request_count,
    ROUND(
        AVG(transfer_seconds),
        4
    ) AS average_transfer_seconds,
    ROUND(
        SUM(content_size_mb),
        2
    ) AS total_content_mb
FROM internet_requests
GROUP BY status
ORDER BY status;

-- ============================================================
-- 42. CDN UTILIZATION REPORT
-- ============================================================

SELECT
    node_name,
    region,
    capacity_mbps,
    current_load_mbps,
    ROUND(
        100 * current_load_mbps / capacity_mbps,
        2
    ) AS utilization_percentage,
    status
FROM cdn_nodes
ORDER BY utilization_percentage DESC;

-- ============================================================
-- 43. DNS FAILURE REPORT
-- ============================================================

SELECT
    query_name,
    COUNT(*) AS total_queries,
    COUNT(*) FILTER (
        WHERE successful = FALSE
    ) AS failures
FROM dns_query_log
GROUP BY query_name
ORDER BY failures DESC, total_queries DESC;

-- ============================================================
-- 44. VALIDATION: ACTIVE ROUTES WITH INVALID AS PATH
-- ============================================================

SELECT
    route_id,
    router_asn,
    as_path
FROM bgp_routes
WHERE status = 'ACTIVE'
  AND router_asn = ANY(as_path);

-- This query should return zero rows because the trigger
-- rejects AS-path loops.

-- ============================================================
-- 45. VALIDATION: REQUEST COMPLETION INTEGRITY
-- ============================================================

SELECT
    request_id,
    domain,
    status
FROM internet_requests
WHERE status = 'COMPLETED'
  AND (
      destination_ip IS NULL
      OR selected_route_id IS NULL
      OR selected_cdn_node IS NULL
      OR transfer_seconds IS NULL
  );

-- This query should return zero rows.

-- ============================================================
-- 46. AGGREGATION: ROUTES PER AUTONOMOUS SYSTEM
-- ============================================================

SELECT
    a.asn,
    a.as_name,
    COUNT(br.route_id) FILTER (
        WHERE br.status = 'ACTIVE'
    ) AS active_routes,
    COUNT(br.route_id) FILTER (
        WHERE br.status = 'WITHDRAWN'
    ) AS withdrawn_routes
FROM autonomous_systems a
LEFT JOIN bgp_routes br
    ON br.router_asn = a.asn
GROUP BY a.asn, a.as_name
ORDER BY active_routes DESC, a.asn;

-- ============================================================
-- 47. AGGREGATION: INTERNET DELIVERY SUCCESS RATE
-- ============================================================

SELECT
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (
        WHERE status = 'COMPLETED'
    ) AS successful_requests,
    COUNT(*) FILTER (
        WHERE status = 'FAILED'
    ) AS failed_requests,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE status = 'COMPLETED'
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS success_percentage
FROM internet_requests;

-- ============================================================
-- 48. FAILURE SCENARIO: ROUTE WITHDRAWAL
-- ============================================================

-- Withdraw an existing route using its route identifier.
-- The operation is reversible by inserting a new advertisement.

-- Example:
-- SELECT withdraw_bgp_route(1);

-- ============================================================
-- 49. FAILURE SCENARIO: CDN NODE OUTAGE
-- ============================================================

UPDATE cdn_nodes
SET status = 'UNAVAILABLE'
WHERE node_name = 'Mumbai-Edge';

-- The selection function must now choose another suitable node.

SELECT select_cdn_node('India', 10);

-- Restore the edge after the simulation.
UPDATE cdn_nodes
SET status = 'OPERATIONAL'
WHERE node_name = 'Mumbai-Edge';

-- ============================================================
-- 50. DATABASE SECURITY AND OPERATIONAL GUIDANCE
-- ============================================================

-- Application roles should receive only the privileges required
-- for their workflows. Do not grant unrestricted ownership.

-- Example role-specific privileges:
--
-- CREATE ROLE internet_readonly NOLOGIN;
-- GRANT USAGE ON SCHEMA internet_architecture
-- TO internet_readonly;
--
-- GRANT SELECT ON ALL TABLES IN SCHEMA internet_architecture
-- TO internet_readonly;
--
-- CREATE ROLE internet_operator NOLOGIN;
-- GRANT USAGE ON SCHEMA internet_architecture
-- TO internet_operator;
--
-- GRANT SELECT ON ALL TABLES IN SCHEMA internet_architecture
-- TO internet_operator;
--
-- GRANT EXECUTE ON FUNCTION
-- internet_architecture.resolve_dns(TEXT, internet_architecture.dns_record_type)
-- TO internet_operator;
--
-- Production deployments should also use:
-- - Restricted application credentials.
-- - TLS connections.
-- - Parameterized SQL statements.
-- - Audited BGP configuration changes.
-- - Controlled DNS zone updates.
-- - Network segmentation.
-- - Backup and point-in-time recovery.
-- - Monitoring of routing and CDN health.

COMMIT;

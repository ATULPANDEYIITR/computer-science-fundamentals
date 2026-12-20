/*
Day 110 - Cryptography Fundamentals.
Stores algorithm metadata and audit results only. Never store raw private keys,
HMAC secrets, passwords, or plaintext credentials in these tables.
*/
BEGIN;
CREATE SCHEMA IF NOT EXISTS cs_day110;

CREATE TABLE IF NOT EXISTS cs_day110.crypto_algorithms (
    algorithm_id TEXT PRIMARY KEY,
    algorithm_name TEXT NOT NULL,
    purpose TEXT NOT NULL CHECK (purpose IN
        ('HASH','HMAC','SYMMETRIC_ENCRYPTION','ASYMMETRIC','KEY_DERIVATION','SIGNATURE')),
    approved_for_new_design BOOLEAN NOT NULL,
    notes TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS cs_day110.message_digests (
    digest_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    object_reference TEXT NOT NULL,
    algorithm_id TEXT NOT NULL REFERENCES cs_day110.crypto_algorithms(algorithm_id),
    digest_hex TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (object_reference, algorithm_id, digest_hex)
);
CREATE TABLE IF NOT EXISTS cs_day110.verification_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    object_reference TEXT NOT NULL,
    verification_method TEXT NOT NULL CHECK (verification_method IN ('HASH_COMPARISON','HMAC','SIGNATURE')),
    verified BOOLEAN NOT NULL,
    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO cs_day110.crypto_algorithms VALUES
('SHA256','SHA-256','HASH',TRUE,'Cryptographic digest; not encryption and not a password hashing scheme.'),
('HMAC-SHA256','HMAC-SHA-256','HMAC',TRUE,'Keyed message authentication; protect the secret key.'),
('AES-GCM','AES-256-GCM','SYMMETRIC_ENCRYPTION',TRUE,'Authenticated encryption when nonce and key requirements are followed.'),
('ARGON2ID','Argon2id','KEY_DERIVATION',TRUE,'Password hashing/KDF choice; configure parameters and unique salts.'),
('RSA-LEGACY','RSA','ASYMMETRIC',FALSE,'Algorithm family; use secure modern parameters and approved protocol profiles.')
ON CONFLICT (algorithm_id) DO NOTHING;

INSERT INTO cs_day110.message_digests(object_reference, algorithm_id, digest_hex)
VALUES ('backup-manifest-v3','SHA256',
        'example-only-not-a-real-digest-00000000000000000000000000000000')
ON CONFLICT DO NOTHING;

INSERT INTO cs_day110.verification_events(object_reference, verification_method, verified)
VALUES ('backup-manifest-v3','HASH_COMPARISON',TRUE),
       ('backup-manifest-v4','HMAC',FALSE)
ON CONFLICT DO NOTHING;

SELECT algorithm_id, algorithm_name, purpose, approved_for_new_design, notes
FROM cs_day110.crypto_algorithms ORDER BY algorithm_id;
SELECT object_reference, verification_method, verified, event_time
FROM cs_day110.verification_events ORDER BY event_id;
COMMIT;

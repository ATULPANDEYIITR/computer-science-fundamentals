# Cryptography Fundamentals: Encryption, Hashing, Symmetric and Asymmetric Cryptography

## 1. Learning objectives
Cryptography provides mathematical tools for confidentiality, integrity, authentication and key establishment. This lab demonstrates one-way hashing, keyed message authentication, and the idea of public-key key agreement. It distinguishes a digest from encryption and explains why key management is as important as the algorithm.

## 2. Core concepts
- **Plaintext and ciphertext:** encryption transforms readable data into ciphertext using a key; decryption reverses the transformation for an authorized key holder.
- **Symmetric cryptography:** the same secret key, or a closely related key, is used to encrypt and decrypt. It is efficient for bulk data, but the parties need a secure way to establish and protect the key.
- **Asymmetric cryptography:** a public/private key pair supports operations such as digital signatures and key establishment. Private keys must remain confidential; public keys need an authenticated binding to an identity.
- **Hash function:** maps arbitrary input to a fixed-length digest. A secure cryptographic hash is designed to resist preimage and collision attacks. Hashing is not reversible encryption.
- **HMAC:** combines a secret key and hash function to authenticate message integrity. It is not a password-storage scheme.
- **Key derivation:** derives purpose-specific keys from input key material using a suitable KDF.
- **Digital signature:** a private key signs data and the corresponding public key verifies it. Signatures provide authenticity and integrity, not secrecy.

## 3. Practical security distinctions
A plain SHA-256 digest can detect accidental or unkeyed changes only when the expected digest is trusted. An attacker who can replace both content and digest can defeat that check. HMAC adds a secret authentication key. For password storage, use a password-hashing function such as Argon2id, scrypt or appropriately configured PBKDF2 with unique salts; do not store passwords as plain SHA-256 hashes.

## 4. What the program demonstrates
The Python, JavaScript and Java examples use standard cryptographic libraries for SHA-256 and HMAC-SHA-256. They verify a message and reject a modified message using constant-time comparison where the platform exposes it. A small Diffie-Hellman arithmetic demonstration shows how two parties can arrive at the same shared value without transmitting it directly.

The C++ example uses the standard library for modular arithmetic only. Its tiny Diffie-Hellman parameters are intentionally insecure and educational; std::hash or a homemade checksum must never be treated as cryptography. For real C++ applications, use a reviewed library such as OpenSSL or libsodium and a well-defined protocol.

## 5. Diffie-Hellman demonstration
With public parameters p and g, each side selects a private exponent and publishes a modular power. Each side raises the other party's public value to its private exponent, deriving the same shared result. The toy small-prime parameters used in this lab are trivial to break. Real protocols use standardized groups or elliptic-curve constructions, authenticated key exchange, transcript binding, secure random generation and key derivation.

## 6. Run instructions
- Python 3: python day_110_cryptography_fundamentals.py
- JavaScript: node day_110_cryptography_fundamentals.js (uses Node.js crypto module)
- C++17: g++ -std=c++17 -O2 -Wall -Wextra day_110_cryptography_fundamentals.cpp -o crypto_lab; run ./crypto_lab
- Java 17: javac day_110_cryptography_fundamentals.java; run java Day110CryptographyFundamentals
- PostgreSQL: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_110_cryptography_fundamentals.sql

The SQL script creates an isolated cs_day110 schema for algorithm inventory, non-secret message digests, and verification audit events. It intentionally stores no keys or plaintext credentials.

## 7. Threats and correct use
Common mistakes include using ECB mode, reusing nonces where uniqueness is required, embedding keys in source code, accepting unauthenticated public keys, rolling your own algorithms, using fast general-purpose hashes for password storage, and failing to rotate or revoke compromised keys. Prefer authenticated encryption such as AES-GCM or ChaCha20-Poly1305 through a vetted library. Use TLS for network transport rather than designing a custom protocol.

## 8. Complexity
For a message of N bytes, a hash or HMAC processes O(N) data. Modular exponentiation uses O(log e) modular multiplications for exponent e with square-and-multiply. The toy code is not benchmarked against production cryptographic implementations.

## 9. Testing exercises
1. Change one byte of a message and confirm digest and HMAC verification fail.
2. Change the HMAC key and confirm verification fails.
3. Check that the two toy key-agreement sides derive the same shared value.
4. Explain why unauthenticated Diffie-Hellman is vulnerable to a man-in-the-middle attack.
5. Explain why a hash does not encrypt a message and why HMAC is not a digital signature.

## 10. Learning outcomes
You can differentiate encryption, hashing, HMAC, key derivation, signatures and key agreement; run safe library-based examples; recognize toy cryptography; and identify practical key-management risks.
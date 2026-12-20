#!/usr/bin/env python3
"""Day 110: SHA-256, HMAC authentication and toy Diffie-Hellman arithmetic.

Use vetted protocols and libraries in production. The tiny DH parameters below
are deliberately insecure and exist only to demonstrate shared-secret algebra.
"""
import hashlib
import hmac


def sha256_hex(message: bytes) -> str:
    if not isinstance(message, bytes):
        raise TypeError("Message must be bytes")
    return hashlib.sha256(message).hexdigest()


def authenticate(key: bytes, message: bytes) -> str:
    if len(key) < 16:
        raise ValueError("Demonstration HMAC key must contain at least 16 bytes")
    return hmac.new(key, message, hashlib.sha256).hexdigest()


def verify_hmac(key: bytes, message: bytes, supplied: str) -> bool:
    expected = authenticate(key, message)
    return hmac.compare_digest(expected, supplied)


def modular_power(base: int, exponent: int, modulus: int) -> int:
    """Square-and-multiply modular exponentiation."""
    if exponent < 0 or modulus <= 1:
        raise ValueError("Exponent must be non-negative and modulus greater than one")
    result = 1
    base %= modulus
    while exponent:
        if exponent & 1:
            result = (result * base) % modulus
        base = (base * base) % modulus
        exponent >>= 1
    return result


def main() -> None:
    message = b"database backup manifest: version 3"
    key = b"demo-only-key-material-32-bytes!!"
    digest = sha256_hex(message)
    tag = authenticate(key, message)
    print("SHA-256:", digest)
    print("HMAC-SHA-256:", tag)
    print("Original message verifies:", verify_hmac(key, message, tag))
    changed = message + b" modified"
    print("Modified message verifies:", verify_hmac(key, changed, tag))

    # Toy Diffie-Hellman. These parameters are NOT secure.
    prime, generator = 23, 5
    alice_private, bob_private = 6, 15
    alice_public = modular_power(generator, alice_private, prime)
    bob_public = modular_power(generator, bob_private, prime)
    alice_shared = modular_power(bob_public, alice_private, prime)
    bob_shared = modular_power(alice_public, bob_private, prime)
    assert alice_shared == bob_shared
    print("Toy public values:", alice_public, bob_public)
    print("Toy shared value matches:", alice_shared == bob_shared)


if __name__ == "__main__":
    main()

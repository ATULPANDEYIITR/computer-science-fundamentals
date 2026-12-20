"use strict";

/*
 * Day 110: cryptographic hashing, HMAC and toy Diffie-Hellman.
 * Uses Node's built-in crypto module for SHA-256 and HMAC.
 * The small DH numbers are intentionally insecure.
 */
const crypto = require("node:crypto");

function sha256(message) {
    if (!Buffer.isBuffer(message)) throw new TypeError("Message must be a Buffer");
    return crypto.createHash("sha256").update(message).digest("hex");
}

function createHmac(key, message) {
    if (!Buffer.isBuffer(key) || key.length < 16) {
        throw new RangeError("Use at least 16 bytes of demo key material");
    }
    return crypto.createHmac("sha256", key).update(message).digest();
}

function verifyHmac(key, message, supplied) {
    const expected = createHmac(key, message);
    return Buffer.isBuffer(supplied) &&
        supplied.length === expected.length &&
        crypto.timingSafeEqual(expected, supplied);
}

function modPow(base, exponent, modulus) {
    if (!Number.isSafeInteger(exponent) || exponent < 0 ||
        !Number.isSafeInteger(modulus) || modulus <= 1) {
        throw new RangeError("Invalid modular exponentiation arguments");
    }
    let result = 1n;
    let b = BigInt(base) % BigInt(modulus);
    let e = BigInt(exponent);
    const m = BigInt(modulus);
    while (e > 0n) {
        if ((e & 1n) === 1n) result = (result * b) % m;
        b = (b * b) % m;
        e >>= 1n;
    }
    return Number(result);
}

const message = Buffer.from("database backup manifest: version 3");
const key = Buffer.from("demo-only-key-material-32-bytes!!");
const digest = sha256(message);
const tag = createHmac(key, message);
console.log("SHA-256:", digest);
console.log("HMAC-SHA-256:", tag.toString("hex"));
console.log("Original message verifies:", verifyHmac(key, message, tag));
console.log("Modified message verifies:",
    verifyHmac(key, Buffer.concat([message, Buffer.from(" changed")]), tag));

// Toy Diffie-Hellman. Never use these small parameters in a real system.
const p = 23, g = 5, alicePrivate = 6, bobPrivate = 15;
const alicePublic = modPow(g, alicePrivate, p);
const bobPublic = modPow(g, bobPrivate, p);
const aliceShared = modPow(bobPublic, alicePrivate, p);
const bobShared = modPow(alicePublic, bobPrivate, p);
if (aliceShared !== bobShared) throw new Error("Key agreement mismatch");
console.log("Toy public values:", alicePublic, bobPublic);
console.log("Toy shared value matches:", aliceShared === bobShared);

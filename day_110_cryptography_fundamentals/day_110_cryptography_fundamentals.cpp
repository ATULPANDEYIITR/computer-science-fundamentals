#include <iostream>
#include <stdexcept>
using namespace std;

/*
 * Day 110: cryptography fundamentals.
 * This dependency-free C++ example demonstrates modular exponentiation and
 * the algebra of Diffie-Hellman only. It does NOT implement secure cryptography.
 * Do not use small primes, custom hashes, or this sample in real applications.
 */
long long modPow(long long base, long long exponent, long long modulus) {
    if (exponent < 0 || modulus <= 1)
        throw invalid_argument("Invalid modular exponentiation arguments");
    long long result = 1;
    base %= modulus;
    while (exponent > 0) {
        if (exponent & 1LL) result = (result * base) % modulus;
        base = (base * base) % modulus;
        exponent >>= 1LL;
    }
    return result;
}

int main() {
    try {
        // Tiny educational parameters; trivially breakable.
        const long long prime = 23;
        const long long generator = 5;
        const long long alicePrivate = 6;
        const long long bobPrivate = 15;

        long long alicePublic = modPow(generator, alicePrivate, prime);
        long long bobPublic = modPow(generator, bobPrivate, prime);
        long long aliceShared = modPow(bobPublic, alicePrivate, prime);
        long long bobShared = modPow(alicePublic, bobPrivate, prime);

        cout << "Toy public values: " << alicePublic << ", " << bobPublic << '\\n';
        cout << "Toy shared value matches: "
             << boolalpha << (aliceShared == bobShared) << '\\n';
        cout << "Shared value: " << aliceShared << '\\n';
        cout << "For real applications use a reviewed cryptographic library "
                "and an authenticated protocol.\\n";
    } catch (const exception& error) {
        cerr << "Crypto demonstration error: " << error.what() << '\\n';
        return 1;
    }
}

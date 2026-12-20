import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.GeneralSecurityException;
import java.util.HexFormat;

/*
 * Day 110: SHA-256, HMAC-SHA-256 and toy Diffie-Hellman arithmetic.
 * The small DH parameters are deliberately insecure and for learning only.
 */
class Day110CryptographyFundamentals {
    static String sha256(byte[] message) throws GeneralSecurityException {
        return HexFormat.of().formatHex(
                MessageDigest.getInstance("SHA-256").digest(message));
    }

    static byte[] hmacSha256(byte[] key, byte[] message)
            throws GeneralSecurityException {
        if (key.length < 16) throw new IllegalArgumentException("Demo key is too short");
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(key, "HmacSHA256"));
        return mac.doFinal(message);
    }

    static boolean constantTimeEquals(byte[] first, byte[] second) {
        return MessageDigest.isEqual(first, second);
    }

    static long modPow(long base, long exponent, long modulus) {
        if (exponent < 0 || modulus <= 1)
            throw new IllegalArgumentException("Invalid modular exponentiation arguments");
        long result = 1;
        base %= modulus;
        while (exponent > 0) {
            if ((exponent & 1L) != 0) result = (result * base) % modulus;
            base = (base * base) % modulus;
            exponent >>= 1;
        }
        return result;
    }

    public static void main(String[] args) throws GeneralSecurityException {
        byte[] message = "database backup manifest: version 3".getBytes(StandardCharsets.UTF_8);
        byte[] key = "demo-only-key-material-32-bytes!!".getBytes(StandardCharsets.UTF_8);
        byte[] tag = hmacSha256(key, message);
        System.out.println("SHA-256: " + sha256(message));
        System.out.println("HMAC-SHA-256: " + HexFormat.of().formatHex(tag));
        System.out.println("Original verifies: " +
                constantTimeEquals(tag, hmacSha256(key, message)));
        byte[] changed = "database backup manifest: version 4".getBytes(StandardCharsets.UTF_8);
        System.out.println("Modified verifies: " +
                constantTimeEquals(tag, hmacSha256(key, changed)));

        // Toy Diffie-Hellman parameters. Not secure for deployment.
        long p = 23, g = 5, alicePrivate = 6, bobPrivate = 15;
        long alicePublic = modPow(g, alicePrivate, p);
        long bobPublic = modPow(g, bobPrivate, p);
        long aliceShared = modPow(bobPublic, alicePrivate, p);
        long bobShared = modPow(alicePublic, bobPrivate, p);
        if (aliceShared != bobShared) throw new IllegalStateException("Key agreement mismatch");
        System.out.println("Toy public values: " + alicePublic + ", " + bobPublic);
        System.out.println("Toy shared value matches: " + (aliceShared == bobShared));
    }
}

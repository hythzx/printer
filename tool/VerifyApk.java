import com.android.apksig.ApkVerifier;
import java.io.File;
import java.security.MessageDigest;
import java.util.HexFormat;

class VerifyApk {
    public static void main(String[] args) throws Exception {
        var result = new ApkVerifier.Builder(new File(args[0])).build().verify();
        var certificates = result.getSignerCertificates();
        if (!result.isVerified() || certificates.size() != 1) {
            throw new SecurityException("Expected a verified APK with exactly one signer");
        }
        var digest = MessageDigest.getInstance("SHA-256").digest(certificates.get(0).getEncoded());
        String actual = HexFormat.of().formatHex(digest);
        if (!actual.equals(args[1])) {
            throw new SecurityException("APK signer differs from configured certificate");
        }
        System.out.println("APK signing certificate SHA-256: " + actual);
    }
}

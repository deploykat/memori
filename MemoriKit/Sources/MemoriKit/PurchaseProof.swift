import CryptoKit
import Foundation
import Security

/// Checks the App Store signed transaction (StoreKit 2 `jwsRepresentation`) that a galaxy star carries, so a star only
/// shows when it comes with a real Supporter Pack purchase. Anyone with the app can write to the CloudKit public
/// database; nobody can forge Apple's signature.
///
/// The JWS is ES256 with an `x5c` chain: leaf → Apple intermediate → Apple Root CA - G3. We check the chain against the
/// pinned root (at the transaction's signed date), the Apple marker extensions on the leaf and the intermediate, the
/// signature, and then the claims (bundle id, product id, environment, not revoked).
public enum PurchaseProof {
    public struct Claims: Equatable, Sendable {
        public let originalTransactionID: String
        public let productID: String
        public let bundleID: String
        public let environment: String
        public let signedDate: Date
        public let revoked: Bool
    }

    /// Apple Root CA - G3 (DER, base64), from apple.com/certificateauthority.
    /// SHA-256 fingerprint 63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79.
    public static let appleRootG3: SecCertificate = {
        let b64 = """
        MIICQzCCAcmgAwIBAgIILcX8iNLFS5UwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwSQXBwbGUgUm9vdCBDQSAtIEczMSYwJAYDVQQL\
        DB1BcHBsZSBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eTETMBEGA1UECgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcNMTQwNDMw\
        MTgxOTA2WhcNMzkwNDMwMTgxOTA2WjBnMRswGQYDVQQDDBJBcHBsZSBSb290IENBIC0gRzMxJjAkBgNVBAsMHUFwcGxlIENlcnRp\
        ZmljYXRpb24gQXV0aG9yaXR5MRMwEQYDVQQKDApBcHBsZSBJbmMuMQswCQYDVQQGEwJVUzB2MBAGByqGSM49AgEGBSuBBAAiA2IA\
        BJjpLz1AcqTtkyJygRMc3RCV8cWjTnHcFBbZDuWmBSp3ZHtfTjjTuxxEtX/1H7YyYl3J6YRbTzBPEVoA/VhYDKX1DyxNB0cTddqX\
        l5dvMVztK517IDvYuVTZXpmkOlEKMaNCMEAwHQYDVR0OBBYEFLuw3qFYM4iapIqZ3r6966/ayySrMA8GA1UdEwEB/wQFMAMBAf8w\
        DgYDVR0PAQH/BAQDAgEGMAoGCCqGSM49BAMDA2gAMGUCMQCD6cHEFl4aXTQY2e3v9GwOAEZLuN+yRhHFD/3meoyhpmvOwgPUnPWT\
        xnS4at+qIxUCMG1mihDK1A3UT82NQz60imOlM27jbdoXt2QfyFMm+YhidDkLF1vLUagM6BgD56KyKA==
        """
        return SecCertificateCreateWithData(nil, Data(base64Encoded: b64)! as CFData)!
    }()

    /// DER of the marker OIDs Apple puts on App Store receipt signing certs (Apple's own verifier checks these too).
    /// Leaf: 1.2.840.113635.100.6.11.1, intermediate: 1.2.840.113635.100.6.2.1.
    static let leafMarker = Data([0x06, 0x0A, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x06, 0x0B, 0x01])
    static let intermediateMarker = Data([0x06, 0x0A, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x06, 0x02, 0x01])

    /// The verified claims, or nil when anything about the proof is off.
    public static func verify(_ jws: String, anchor: SecCertificate = appleRootG3) -> Claims? {
        let parts = jws.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let headerData = base64URL(parts[0]), let payloadData = base64URL(parts[1]), let sig = base64URL(parts[2]),
              let header = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              header["alg"] as? String == "ES256",
              let x5c = header["x5c"] as? [String], x5c.count == 3,
              let claims = parseClaims(payloadData)
        else { return nil }

        // Chain to the pinned root, evaluated at the time Apple signed it.
        let ders = x5c.compactMap { Data(base64Encoded: $0) }
        guard ders.count == 3,
              ders[0].range(of: leafMarker) != nil, ders[1].range(of: intermediateMarker) != nil
        else { return nil }
        let certs = ders.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        guard certs.count == 3 else { return nil }
        var trust: SecTrust?
        guard SecTrustCreateWithCertificates(certs as CFArray, SecPolicyCreateBasicX509(), &trust) == errSecSuccess,
              let trust,
              SecTrustSetAnchorCertificates(trust, [anchor] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustSetVerifyDate(trust, claims.signedDate as CFDate) == errSecSuccess
        else { return nil }
        SecTrustSetNetworkFetchAllowed(trust, false)
        guard SecTrustEvaluateWithError(trust, nil) else { return nil }

        // Signature over "header.payload" with the leaf's P-256 key.
        guard let leafKey = SecCertificateCopyKey(certs[0]),
              let x963 = SecKeyCopyExternalRepresentation(leafKey, nil) as Data?,
              let key = try? P256.Signing.PublicKey(x963Representation: x963),
              let signature = try? P256.Signing.ECDSASignature(rawRepresentation: sig),
              key.isValidSignature(signature, for: Data((parts[0] + "." + parts[1]).utf8))
        else { return nil }
        return claims
    }

    /// True when the proof is a real, unrevoked purchase of `productID` in `bundleID`, from one of `environments`.
    public static func accepts(_ claims: Claims, bundleID: String, productID: String, environments: Set<String>) -> Bool {
        claims.bundleID == bundleID && claims.productID == productID && environments.contains(claims.environment) && !claims.revoked
    }

    static func parseClaims(_ data: Data) -> Claims? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let original = json["originalTransactionId"] as? String,
              let product = json["productId"] as? String,
              let bundle = json["bundleId"] as? String,
              let environment = json["environment"] as? String,
              let signed = json["signedDate"] as? Double
        else { return nil }
        return Claims(originalTransactionID: original, productID: product, bundleID: bundle, environment: environment,
                      signedDate: Date(timeIntervalSince1970: signed / 1000), revoked: json["revocationDate"] != nil)
    }

    static func base64URL<S: StringProtocol>(_ s: S) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b += String(repeating: "=", count: (4 - b.count % 4) % 4)
        return Data(base64Encoded: b)
    }
}

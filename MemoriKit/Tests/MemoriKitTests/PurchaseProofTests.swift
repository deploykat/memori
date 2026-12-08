import CryptoKit
import Foundation
import Security
import Testing
@testable import MemoriKit

/// Fixtures: a throwaway P-256 chain made with openssl that mimics Apple's (marker OIDs on leaf and intermediate).
/// Real App Store JWS can't be minted in tests; the fixture root is passed as the anchor instead of Apple Root CA - G3.
struct PurchaseProofTests {
    static let rootB64 = "MIIBbDCCARKgAwIBAgIUGBse3eUIj1fkZmvV/sEW20okkx0wCgYIKoZIzj0EAwIwFDESMBAGA1UEAwwJVGVzdCBSb290MB4XDTI2MTEwOTAzNDUzNFoXDTQ2MTEwNDAzNDUzNFowFDESMBAGA1UEAwwJVGVzdCBSb290MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEu0dCtQZUt505nvz43KThJ62wroOJfxsZ8JhQpJJkzYJIaJkBgTThIgyLN29/WZRlw7vNw3RyuJBqUUA7ZA5lXaNCMEAwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMCAQYwHQYDVR0OBBYEFEYmt6qS0voFHBukHimsd2BCc4t6MAoGCCqGSM49BAMCA0gAMEUCIQDO0zMmaDny0RXJ52tExzJRlpqj/e4m9kiNXNcXGq/i6gIgPAeG2wup8SOzx8nfm1x0RjwfQ9yKoAxN7cgk904BKX4="
    static let root = SecCertificateCreateWithData(nil, Data(base64Encoded: rootB64)! as CFData)!
    static let inter = "MIIBozCCAUmgAwIBAgIUZPVpG9CzXDNkpZs6wxhBnz/cdEYwCgYIKoZIzj0EAwIwFDESMBAGA1UEAwwJVGVzdCBSb290MB4XDTI2MTEwOTAzNDUzNFoXDTQ2MDEwODAzNDUzNFowFTETMBEGA1UEAwwKVGVzdCBJbnRlcjBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABM1Wf4o1chs5JYMEegd1pFUfPDGquuzzRpiVm0er9MpRdWrANYk7RZ0fcujwwrPYsfy9l1Tuu6aXKkipMMbVET6jeDB2MBIGA1UdEwEB/wQIMAYBAf8CAQAwDgYDVR0PAQH/BAQDAgEGMBAGCiqGSIb3Y2QGAgEEAgUAMB0GA1UdDgQWBBSyaSjNXnaKaOcu+tGuyA+FQZjUSzAfBgNVHSMEGDAWgBRGJreqktL6BRwbpB4prHdgQnOLejAKBggqhkjOPQQDAgNIADBFAiEA51BmYF67+v9Ldg40JBVq95wzlVoJ+0QI8trIoqRzPc8CIEsjklEh83Uq37aNVmcih1yTEXqhd9Q7WchSizITw5Ps"
    static let leaf = "MIIBnTCCAUOgAwIBAgIUE2CkExBSv97HDTNwse+heqpSIuIwCgYIKoZIzj0EAwIwFTETMBEGA1UEAwwKVGVzdCBJbnRlcjAeFw0yNjExMDkwMzQ1MzRaFw00NjAxMDgwMzQ1MzRaMBQxEjAQBgNVBAMMCVRlc3QgTGVhZjBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABOjTNM9/t9wI/PLBml+E3YmBcOO3nL6X/vfGXW5hptEV761qYEemubrjGbnEIbRqyC+bGAWuvNiDt0XW+eiiz4+jcjBwMAwGA1UdEwEB/wQCMAAwDgYDVR0PAQH/BAQDAgeAMBAGCiqGSIb3Y2QGCwEEAgUAMB0GA1UdDgQWBBR7jQOdKVRgUl7EA57W5t9uxDl3IDAfBgNVHSMEGDAWgBSyaSjNXnaKaOcu+tGuyA+FQZjUSzAKBggqhkjOPQQDAgNIADBFAiEAvNAMzeMO0TyHvT6Y4c2b/vwdp3exURLuGdMb/N8yg1QCIDzDHdg/94d25dDs3TvH1eOyix31aVNiECc2Y+GKxL/V"
    static let plainLeaf = "MIIBizCCATGgAwIBAgIUE2CkExBSv97HDTNwse+heqpSIuMwCgYIKoZIzj0EAwIwFTETMBEGA1UEAwwKVGVzdCBJbnRlcjAeFw0yNjExMDkwMzQ1MzRaFw00NjAxMDgwMzQ1MzRaMBQxEjAQBgNVBAMMCVRlc3QgTGVhZjBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABOjTNM9/t9wI/PLBml+E3YmBcOO3nL6X/vfGXW5hptEV761qYEemubrjGbnEIbRqyC+bGAWuvNiDt0XW+eiiz4+jYDBeMAwGA1UdEwEB/wQCMAAwDgYDVR0PAQH/BAQDAgeAMB0GA1UdDgQWBBR7jQOdKVRgUl7EA57W5t9uxDl3IDAfBgNVHSMEGDAWgBSyaSjNXnaKaOcu+tGuyA+FQZjUSzAKBggqhkjOPQQDAgNIADBFAiBu+znvsiaECNSJ68iJlLb1IbeQv9APdhN6E5qBRC6IdwIhALfcosf9TqxA6lK3Tgnfn5S2jNmOUYp9lgArIH8HAWIV"
    static let leafKey = try! P256.Signing.PrivateKey(pemRepresentation: """
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgomnj7lyySLETaeBB
D3rq9ur+IObyTCzCSERq4ZCHS1+hRANCAATo0zTPf7fcCPzywZpfhN2JgXDjt5y+
l/73xl1uYabRFe+tamBHprm64xm5xCG0asgvmxgFrrzYg7dF1vnoos+P
-----END PRIVATE KEY-----
""")

    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func payload(product: String = "com.deploykat.memori.supporter", bundle: String = "com.deploykat.memori",
                        env: String = "Production", revoked: Bool = false, id: String = "2000000123") -> [String: Any] {
        var p: [String: Any] = ["originalTransactionId": id, "transactionId": id, "productId": product, "bundleId": bundle,
                                "environment": env, "signedDate": Date().timeIntervalSince1970 * 1000]
        if revoked { p["revocationDate"] = Date().timeIntervalSince1970 * 1000 }
        return p
    }

    static func jws(_ payload: [String: Any], leaf: String = leaf, alg: String = "ES256") -> String {
        let header = try! JSONSerialization.data(withJSONObject: ["alg": alg, "x5c": [leaf, inter, rootB64]] as [String: Any])
        let body = try! JSONSerialization.data(withJSONObject: payload)
        let input = b64url(header) + "." + b64url(body)
        let sig = try! leafKey.signature(for: Data(input.utf8)).rawRepresentation
        return input + "." + b64url(sig)
    }

    func accepts(_ c: PurchaseProof.Claims) -> Bool {
        PurchaseProof.accepts(c, bundleID: "com.deploykat.memori", productID: "com.deploykat.memori.supporter",
                              environments: ["Production"])
    }

    @Test func validProofVerifies() throws {
        let claims = try #require(PurchaseProof.verify(Self.jws(Self.payload()), anchor: Self.root))
        #expect(claims.originalTransactionID == "2000000123")
        #expect(accepts(claims))
    }

    @Test func tamperedPayloadFails() {
        let parts = Self.jws(Self.payload()).split(separator: ".").map(String.init)
        let forged = Self.b64url(try! JSONSerialization.data(withJSONObject: Self.payload(id: "999")))
        #expect(PurchaseProof.verify(parts[0] + "." + forged + "." + parts[2], anchor: Self.root) == nil)
    }

    @Test func otherRootFails() {
        #expect(PurchaseProof.verify(Self.jws(Self.payload())) == nil, "the real Apple root doesn't sign the fixtures")
    }

    @Test func leafWithoutAppleMarkerFails() {
        #expect(PurchaseProof.verify(Self.jws(Self.payload(), leaf: Self.plainLeaf), anchor: Self.root) == nil)
    }

    @Test func wrongAlgAndGarbageFail() {
        #expect(PurchaseProof.verify(Self.jws(Self.payload(), alg: "none"), anchor: Self.root) == nil)
        #expect(PurchaseProof.verify("a.b.c", anchor: Self.root) == nil)
        #expect(PurchaseProof.verify("", anchor: Self.root) == nil)
    }

    @Test func claimsAreChecked() throws {
        let other = try #require(PurchaseProof.verify(Self.jws(Self.payload(product: "x.y")), anchor: Self.root))
        #expect(!accepts(other))
        let app = try #require(PurchaseProof.verify(Self.jws(Self.payload(bundle: "io.other")), anchor: Self.root))
        #expect(!accepts(app))
        let sandbox = try #require(PurchaseProof.verify(Self.jws(Self.payload(env: "Sandbox")), anchor: Self.root))
        #expect(!accepts(sandbox))
        let refunded = try #require(PurchaseProof.verify(Self.jws(Self.payload(revoked: true)), anchor: Self.root))
        #expect(!accepts(refunded))
    }
}

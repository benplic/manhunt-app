import AuthenticationServices
import CryptoKit
import Foundation

/// Presents Sign in with Apple and extracts the identity token.
enum AppleSignIn {
    struct NoncePair {
        /// Sent to `/v1/auth/apple` for server verification.
        let raw: String
        /// Set on `ASAuthorizationAppleIDRequest.nonce` (SHA-256 hex).
        let hashedForRequest: String
    }

    /// Apple expects the request nonce to be the SHA-256 hash of the raw secret.
    static func makeNonce() -> NoncePair {
        let raw = UUID().uuidString + UUID().uuidString
        let digest = SHA256.hash(data: Data(raw.utf8))
        let hashed = digest.map { String(format: "%02x", $0) }.joined()
        return NoncePair(raw: raw, hashedForRequest: hashed)
    }

    static func identityToken(from credential: ASAuthorizationAppleIDCredential) -> String? {
        guard let data = credential.identityToken else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum AppleSignInError: LocalizedError {
    case missingIdentityToken
    case missingNonce

    var errorDescription: String? {
        switch self {
        case .missingIdentityToken:
            "Sign in with Apple did not return an identity token."
        case .missingNonce:
            "Sign in with Apple did not retain a nonce for this attempt."
        }
    }
}
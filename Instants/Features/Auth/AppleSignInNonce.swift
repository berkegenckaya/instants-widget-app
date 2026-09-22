import Foundation
import CryptoKit

/// Generates the raw/hashed nonce pair Sign in with Apple's replay
/// protection expects: the raw nonce is kept locally and later sent to
/// Supabase alongside the identity token; the SHA256 hash of it is what's
/// sent to Apple as part of the authorization request. See
/// `AuthViewModel.startSignInWithAppleRequest`.
enum AppleSignInNonce {
    static func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        var randomBytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        precondition(status == errSecSuccess, "Unable to generate secure nonce.")

        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        return String(randomBytes.map { charset[Int($0) % charset.count] })
    }

    static func sha256(_ input: String) -> String {
        let hashed = SHA256.hash(data: Data(input.utf8))
        return hashed.map { String(format: "%02x", $0) }.joined()
    }
}

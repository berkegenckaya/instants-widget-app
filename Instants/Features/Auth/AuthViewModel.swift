import AuthenticationServices
import InstantsKit
import Observation

/// Drives the sign-in screen. Two paths — see `AuthService` for why:
/// `signInWithApple` is the real production flow; `signInAsDebugTestUser`
/// only exists in DEBUG builds, for testing before a paid Apple Developer
/// account allows exercising Sign in with Apple end-to-end.
@MainActor
@Observable
final class AuthViewModel {
    var errorMessage: String?
    var isSigningIn = false

    /// Kept between the request being built and the callback resolving,
    /// per Apple's documented Sign in with Apple + nonce pattern.
    private var currentNonce: String?

    func startSignInWithAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = AppleSignInNonce.randomNonceString()
        currentNonce = nonce
        request.requestedScopes = [.fullName]
        request.nonce = AppleSignInNonce.sha256(nonce)
    }

    func handleSignInWithAppleCompletion(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            // User cancelling the sheet isn't a real error worth surfacing.
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = error.localizedDescription
            }
        case .success(let authorization):
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let tokenData = credential.identityToken,
                let idToken = String(data: tokenData, encoding: .utf8)
            else {
                errorMessage = "Apple didn't return an identity token."
                return
            }
            let nonce = currentNonce
            await performSignIn {
                try await AuthService.shared.signInWithApple(idToken: idToken, nonce: nonce)
            }
        }
    }

    #if DEBUG
    func signInAsDebugTestUser() async {
        await performSignIn {
            try await AuthService.shared.signInAsDebugTestUser()
        }
    }
    #endif

    private func performSignIn(_ action: @escaping () async throws -> Void) async {
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            try await action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

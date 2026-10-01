import SwiftUI
import AuthenticationServices
import InstantsKit

struct AuthView: View {
    @State private var viewModel = AuthViewModel()
    /// App Review Guideline 1.2: apps with user-generated content must have
    /// users agree to terms that forbid objectionable content *before*
    /// they can post. Sign-in stays disabled until this is checked.
    @State private var agreedToTerms = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.bone)
                Text("Instants")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.bone)
                Text("See your friends, instantly.")
                    .foregroundStyle(Theme.fog)
            }

            Spacer()

            VStack(spacing: 12) {
                termsAgreement

                SignInWithAppleButton(.signIn) { request in
                    viewModel.startSignInWithAppleRequest(request)
                } onCompletion: { result in
                    Task { await viewModel.handleSignInWithAppleCompletion(result) }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .disabled(viewModel.isSigningIn || !agreedToTerms)
                .opacity(agreedToTerms ? 1 : 0.45)

                #if DEBUG
                Rectangle()
                    .fill(Theme.line)
                    .frame(height: 1)
                    .padding(.vertical, 4)

                Button {
                    Task { await viewModel.signInAsDebugTestUser() }
                } label: {
                    Group {
                        if viewModel.isSigningIn {
                            ProgressView()
                        } else {
                            Text("Continue as Test User (Debug)")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .foregroundStyle(Theme.bone)
                .background(Theme.slate)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlRadius)
                        .stroke(Theme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .disabled(viewModel.isSigningIn || !agreedToTerms)

                Text("Debug-only Supabase anonymous sign-in — never included in a Release build.")
                    .font(.caption2)
                    .foregroundStyle(Theme.fog.opacity(0.7))
                    .multilineTextAlignment(.center)
                #endif
            }
            .padding(.horizontal, 32)

            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.carbon)
    }

    /// The checkbox is its own button; the text is separate so its Terms /
    /// Privacy links stay tappable (inside a Button label they'd only toggle
    /// the checkbox).
    private var termsAgreement: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                agreedToTerms.toggle()
            } label: {
                Image(systemName: agreedToTerms ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22))
                    .foregroundStyle(agreedToTerms ? Theme.bone : Theme.fog)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Agree to the Terms of Use and Privacy Policy")
            .accessibilityAddTraits(agreedToTerms ? .isSelected : [])

            Text(Self.termsText)
                .font(.footnote)
                .foregroundStyle(Theme.fog)
                .tint(Theme.bone)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static var termsText: AttributedString {
        let markdown = "I agree to the [Terms of Use](\(AppConfig.termsURL.absoluteString)) and [Privacy Policy](\(AppConfig.privacyPolicyURL.absoluteString)). Instants has zero tolerance for objectionable content or abusive users."
        return (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
    }
}

#Preview {
    AuthView()
}

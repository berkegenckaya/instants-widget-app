import SwiftUI
import AuthenticationServices
import InstantsKit

struct AuthView: View {
    @State private var viewModel = AuthViewModel()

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
                SignInWithAppleButton(.signIn) { request in
                    viewModel.startSignInWithAppleRequest(request)
                } onCompletion: { result in
                    Task { await viewModel.handleSignInWithAppleCompletion(result) }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .disabled(viewModel.isSigningIn)

                // Requires a paid Apple Developer account to actually
                // complete on a real device (see CLAUDE.md "Apple
                // Developer Account Timing") — works once that's set up.
                Text("Requires an Apple Developer account (coming soon)")
                    .font(.caption)
                    .foregroundStyle(Theme.fog)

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
                .disabled(viewModel.isSigningIn)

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
}

#Preview {
    AuthView()
}

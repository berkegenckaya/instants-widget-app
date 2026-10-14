import SwiftUI
import InstantsKit

/// Shown right after first sign-in, before a `profiles` row exists.
/// Separate step from sign-in itself because both auth paths (Apple,
/// debug anonymous) land here the same way — claiming a username is the
/// one piece of profile setup every account needs.
struct UsernameSetupView: View {
    var onProfileCreated: (Profile) -> Void

    @State private var username = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Text("Choose a username")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.bone)
            Text("Friends will find you by this.")
                .foregroundStyle(Theme.fog)

            TextField("", text: $username, prompt: Text("username").foregroundStyle(Theme.fog))
                .foregroundStyle(Theme.bone)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(Theme.slate)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlRadius)
                        .stroke(Theme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .padding(.horizontal, 32)
                .padding(.top, 8)
                .onChange(of: username) { _, newValue in
                    let normalized = UsernameRules.normalized(newValue)
                    if normalized != newValue { username = normalized }
                }

            Text(UsernameRules.hint)
                .font(.footnote)
                .foregroundStyle(Theme.fog)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 32)
            }

            Button {
                Task { await save() }
            } label: {
                Group {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text("Continue")
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
            }
            .foregroundStyle(isValidUsername ? Theme.carbon : Theme.fog)
            .background(isValidUsername ? Theme.bone : Theme.slate)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .disabled(!isValidUsername || isSaving)
            .padding(.horizontal, 32)
            .padding(.top, 8)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.carbon)
    }

    private var isValidUsername: Bool {
        UsernameRules.isValid(username)
    }

    private func save() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            let profile = try await ProfileRepository.shared.claimUsername(username)
            onProfileCreated(profile)
        } catch ProfileRepositoryError.usernameTaken {
            errorMessage = "That username is taken — try another."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    UsernameSetupView(onProfileCreated: { _ in })
}

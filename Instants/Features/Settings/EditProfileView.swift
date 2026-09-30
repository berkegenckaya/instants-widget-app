import SwiftUI
import PhotosUI
import InstantsKit

struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var original: Profile?
    @State private var username = ""
    @State private var displayName = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var pickerItem: PhotosPickerItem?
    @State private var isUploadingPhoto = false
    @State private var showingMoodPicker = false

    private static let maxDisplayNameLength = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                avatarSection

                Button {
                    showingMoodPicker = true
                } label: {
                    HStack {
                        Text("Mood")
                            .foregroundStyle(Theme.bone)
                        Spacer()
                        Text(original?.moodEmoji ?? "Not set")
                            .foregroundStyle(Theme.fog)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(Theme.fog)
                    }
                    .padding(12)
                    .background(Theme.slate)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.controlRadius)
                            .stroke(Theme.line, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                }
                .buttonStyle(.plain)

                field(title: "Display name", text: $displayName, prompt: "Your name", capitalize: true)
                field(title: "Username", text: $username, prompt: "username", capitalize: false)

                Text("Friends find you by username (\(UsernameRules.hint)).")
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                }
                .disabled(!canSave || isSaving)
            }
        }
        .sheet(isPresented: $showingMoodPicker) {
            MoodPicker(current: original?.moodEmoji) { emoji in
                showingMoodPicker = false
                Task {
                    if let updated = try? await ProfileRepository.shared.updateMood(emoji) {
                        original = updated
                    } else {
                        errorMessage = "Couldn't update your mood. Try again."
                    }
                }
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await uploadPhoto(item) }
        }
        .task {
            guard original == nil, let profile = try? await ProfileRepository.shared.fetchOwnProfile() else { return }
            original = profile
            username = profile.username
            displayName = profile.displayName ?? ""
        }
    }

    private var avatarSection: some View {
        VStack(spacing: 10) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                ZStack {
                    if let original {
                        AvatarView(profile: original, size: 96)
                    } else {
                        InitialsAvatar(username: "?", size: 96)
                    }
                    if isUploadingPhoto {
                        Circle().fill(.black.opacity(0.5)).frame(width: 96, height: 96)
                        ProgressView().tint(Theme.bone)
                    }
                }
            }
            .disabled(isUploadingPhoto)

            HStack(spacing: 16) {
                Text("Change photo")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.bone)
                if original?.avatarURL != nil {
                    Button("Remove") {
                        Task { await removePhoto() }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        errorMessage = nil
        isUploadingPhoto = true
        defer {
            isUploadingPhoto = false
            pickerItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.resized(maxDimension: 512).jpegData(compressionQuality: 0.85) else {
                errorMessage = "Couldn't read that photo."
                return
            }
            original = try await ProfileRepository.shared.uploadAvatar(jpeg)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removePhoto() async {
        do {
            original = try await ProfileRepository.shared.removeAvatar()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var trimmedUsername: String { username.trimmingCharacters(in: .whitespaces) }
    private var trimmedDisplayName: String { displayName.trimmingCharacters(in: .whitespaces) }

    private var canSave: Bool {
        guard let original else { return false }
        // An unchanged legacy username (from before `UsernameRules`) stays
        // saveable, so editing only the display name still works.
        let validUsername = trimmedUsername == original.username || UsernameRules.isValid(trimmedUsername)
        let changed = trimmedUsername != original.username
            || trimmedDisplayName != (original.displayName ?? "")
        return validUsername && changed
    }

    private func field(title: String, text: Binding<String>, prompt: String, capitalize: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.fog))
                .foregroundStyle(Theme.bone)
                .textInputAutocapitalization(capitalize ? .words : .never)
                .autocorrectionDisabled(!capitalize)
                .onChange(of: text.wrappedValue) {
                    if capitalize, text.wrappedValue.count > Self.maxDisplayNameLength {
                        text.wrappedValue = String(text.wrappedValue.prefix(Self.maxDisplayNameLength))
                    }
                }
                .padding(12)
                .background(Theme.slate)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlRadius)
                        .stroke(Theme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        }
    }

    private func save() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            try await ProfileRepository.shared.updateProfile(
                username: trimmedUsername,
                displayName: trimmedDisplayName.isEmpty ? nil : trimmedDisplayName
            )
            dismiss()
        } catch ProfileRepositoryError.usernameTaken {
            errorMessage = "That username is taken — try another."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

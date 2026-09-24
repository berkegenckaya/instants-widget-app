import SwiftUI
import InstantsKit

struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var camera = CameraController()
    @State private var recents = RecentPhotosProvider()
    @State private var capturedImage: UIImage?
    @State private var caption = ""
    @State private var isSending = false
    @State private var errorMessage: String?

    // Audience control (see CLAUDE.md's Friend Groups changelog entry):
    // which group(s) this instant is shared to. Defaults to the "All
    // Friends" default group once groups load, so the common case (share
    // with everyone, today's old behavior) is zero extra taps.
    @State private var groups: [GroupWithMembers] = []
    @State private var selectedGroupIDs: Set<UUID> = []

    var body: some View {
        ZStack {
            Theme.carbon.ignoresSafeArea()

            if let capturedImage {
                reviewOverlay(capturedImage)
            } else {
                captureLayout
            }
        }
        .navigationBarBackButtonHidden(capturedImage != nil)
        .toolbarVisibility(capturedImage != nil ? .hidden : .visible, for: .navigationBar)
        // CaptureView is a tab root inside MainTabView's TabView — the
        // tab bar isn't part of the navigation bar toolbar above, so it
        // needs to be hidden separately or it floats over the full-
        // screen photo review, which is what broke this screen's layout
        // once Capture became a tab instead of a pushed screen.
        .toolbarVisibility(capturedImage != nil ? .hidden : .visible, for: .tabBar)
        .task {
            await camera.configureIfNeeded()
            camera.start()
            await recents.requestAccessAndLoad()
            await loadGroups()
        }
        .onDisappear { camera.stop() }
    }

    private func loadGroups() async {
        guard let fetched = try? await GroupRepository.shared.fetchMyGroupsWithMembers() else { return }
        groups = fetched
        if let defaultGroup = fetched.first(where: { $0.group.isDefault }) {
            selectedGroupIDs = [defaultGroup.id]
        }
    }

    private var captureLayout: some View {
        VStack(spacing: 20) {
            Group {
                if camera.isAvailable {
                    CameraPreviewView(session: camera.session)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.fill")
                            .font(.largeTitle)
                        Text("No camera here — the Simulator has none.\nPick a recent photo below instead.")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Theme.fog)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.slate)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Spacer()

            if !recents.thumbnails.isEmpty {
                RecentPhotosStack(photos: recents.thumbnails) { photo in
                    Task {
                        if let image = await recents.fullImage(for: photo.asset) {
                            capturedImage = image
                        }
                    }
                }
            }

            if camera.isAvailable {
                Button {
                    Task {
                        if let image = await camera.capturePhoto() {
                            capturedImage = image
                        }
                    }
                } label: {
                    Circle()
                        .strokeBorder(Theme.flash, lineWidth: 4)
                        .frame(width: 76, height: 76)
                }
                .padding(.bottom, 24)
            } else {
                Spacer().frame(height: 24)
            }
        }
    }

    private func reviewOverlay(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .ignoresSafeArea()
            // Deliberately a safeAreaInset, not a bottom-aligned ZStack
            // sibling: when one ZStack child ignoresSafeArea(), any
            // sibling aligned .bottom is positioned against that same
            // full-bleed frame too — not the safe area — so it ends up
            // partially behind the home indicator until something else
            // (like the keyboard appearing) forces a relayout. This
            // modifier is what correctly reserves real safe-area space
            // for a bottom bar over a full-bleed background.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                reviewCaptionBar(image)
            }
    }

    private func reviewCaptionBar(_ image: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !groups.isEmpty {
                groupPicker
            }

            TextField(
                "",
                text: $caption,
                prompt: Text("Add a caption or emoji").foregroundStyle(Theme.fog)
            )
            .foregroundStyle(Theme.bone)
            .padding(12)
            .background(Theme.slate.opacity(0.9))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .onChange(of: caption) { _, newValue in
                if newValue.count > Instant.maxCaptionLength {
                    caption = String(newValue.prefix(Instant.maxCaptionLength))
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Retake") {
                    capturedImage = nil
                    caption = ""
                    errorMessage = nil
                }
                .foregroundStyle(Theme.bone)

                Spacer()

                Button {
                    Task { await send(image) }
                } label: {
                    Group {
                        if isSending {
                            ProgressView().tint(Theme.carbon)
                        } else {
                            Text("Send")
                        }
                    }
                    .frame(minWidth: 72)
                }
                .foregroundStyle(Theme.carbon)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Theme.bone)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .disabled(isSending || selectedGroupIDs.isEmpty)
            }
        }
        .padding(20)
        .padding(.bottom, 12)
        .background(
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        )
    }

    /// Which group(s) receive this instant — this is the audience-
    /// control step (see CLAUDE.md's Friend Groups changelog entry).
    /// Defaults to the "All Friends" default group pre-selected in
    /// `loadGroups()`, so sharing with everyone (the old behavior) is
    /// zero extra taps; deselecting it and picking specific groups
    /// instead is what enables the new per-send audience control.
    private var groupPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(groups) { group in
                    let isSelected = selectedGroupIDs.contains(group.id)
                    Button {
                        if isSelected {
                            selectedGroupIDs.remove(group.id)
                        } else {
                            selectedGroupIDs.insert(group.id)
                        }
                    } label: {
                        Text(group.group.name)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .foregroundStyle(isSelected ? Theme.carbon : Theme.bone)
                    .background(isSelected ? Theme.bone : Theme.slate.opacity(0.9))
                    .overlay(
                        Capsule().stroke(Theme.line, lineWidth: isSelected ? 0 : 1)
                    )
                    .clipShape(Capsule())
                }
            }
        }
    }

    private func send(_ image: UIImage) async {
        errorMessage = nil
        isSending = true
        defer { isSending = false }
        guard let data = image.jpegData(compressionQuality: 0.85) else {
            errorMessage = "Couldn't prepare that photo — try again."
            return
        }
        guard !selectedGroupIDs.isEmpty else {
            errorMessage = "Pick at least one group to share with."
            return
        }
        do {
            try await InstantRepository.shared.postInstant(
                imageData: data,
                caption: caption,
                groupIDs: Array(selectedGroupIDs)
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    NavigationStack {
        CaptureView()
    }
}

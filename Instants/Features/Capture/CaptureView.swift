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
        }
        .onDisappear { camera.stop() }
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
                .disabled(isSending)
            }
        }
        .padding(20)
        .padding(.bottom, 12)
        .background(
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        )
    }

    private func send(_ image: UIImage) async {
        errorMessage = nil
        isSending = true
        defer { isSending = false }
        guard let data = image.jpegData(compressionQuality: 0.85) else {
            errorMessage = "Couldn't prepare that photo — try again."
            return
        }
        do {
            try await InstantRepository.shared.postInstant(imageData: data, caption: caption)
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

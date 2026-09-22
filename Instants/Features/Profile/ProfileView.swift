import SwiftUI
import InstantsKit

struct ProfileView: View {
    @State private var viewModel = ProfileViewModel()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                if let current = viewModel.current {
                    currentCard(current)
                }

                if !viewModel.history.isEmpty {
                    section(title: "History") {
                        ForEach(viewModel.history) { instant in
                            historyRow(instant)
                        }
                    }
                } else if viewModel.current != nil {
                    Text("No earlier instants yet — this is your first.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                } else if !viewModel.isLoading {
                    Text("You haven't sent an instant yet.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                }

                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle(viewModel.profile?.username ?? "Profile")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sign Out") {
                    Task { try? await AuthService.shared.signOut() }
                }
                .foregroundStyle(Theme.fog)
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let username = viewModel.profile?.username {
                Text(username)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.bone)
            }
            Text("Your instants, newest first.")
                .font(.subheadline)
                .foregroundStyle(Theme.fog)
        }
    }

    private func currentCard(_ instant: Instant) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SignedPhoto(instant: instant, viewModel: viewModel)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

            HStack {
                if let caption = instant.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.subheadline)
                        .foregroundStyle(Theme.bone)
                }
                Spacer()
                Text(Self.dateFormatter.string(from: instant.createdAt))
                    .font(.caption)
                    .foregroundStyle(Theme.fog)
            }
        }
    }

    private func historyRow(_ instant: Instant) -> some View {
        HStack(spacing: 12) {
            SignedPhoto(instant: instant, viewModel: viewModel)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(Self.dateFormatter.string(from: instant.createdAt))
                    .font(.subheadline)
                    .foregroundStyle(Theme.bone)
                if let caption = instant.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(Theme.fog)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            VStack(spacing: 8) {
                content()
            }
        }
    }
}

/// Loads and displays one instant's photo from a signed URL fetched
/// on-demand as this view appears — see `ProfileViewModel.signedURL`.
private struct SignedPhoto: View {
    let instant: Instant
    let viewModel: ProfileViewModel

    @State private var url: URL?

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Theme.slate
                    }
                }
            } else {
                Theme.slate
            }
        }
        .task {
            url = await viewModel.signedURL(for: instant)
        }
    }
}

#Preview {
    NavigationStack {
        ProfileView()
    }
}

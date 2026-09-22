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
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let current = viewModel.current {
                        currentCard(current)

                        if !viewModel.history.isEmpty {
                            section(title: "History") {
                                ForEach(viewModel.history) { instant in
                                    historyRow(instant)
                                }
                            }
                        }
                    } else if !viewModel.isLoading {
                        emptyState
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: proxy.size.height - 40)
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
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

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bolt.circle")
                .font(.system(size: 40))
            Text("No instants yet")
                .font(.headline)
                .foregroundStyle(Theme.bone)
            Text("Take your first photo in the Capture tab —\nit'll show up here, and on your friends' widgets.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.fog)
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

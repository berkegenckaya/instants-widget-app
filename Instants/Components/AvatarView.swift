import SwiftUI
import InstantsKit

/// A person's profile photo, falling back to the monochrome initials
/// circle when they haven't set one (or while it loads).
struct AvatarView: View {
    let profile: Profile
    var size: CGFloat = 36

    @State private var url: URL?

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: size, height: size)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                    } else {
                        InitialsAvatar(username: profile.username, size: size)
                    }
                }
            } else {
                InitialsAvatar(username: profile.username, size: size)
            }
        }
        .frame(width: size, height: size)
        .task(id: profile.avatarURL) {
            if let path = profile.avatarURL {
                url = await AvatarURLCache.shared.url(for: path)
            } else {
                url = nil
            }
        }
    }
}

/// "username" followed by the person's mood emoji, when they have one.
struct UsernameWithMood: View {
    let profile: Profile

    var body: some View {
        Text(profile.username + (profile.moodEmoji.map { " \($0)" } ?? ""))
    }
}

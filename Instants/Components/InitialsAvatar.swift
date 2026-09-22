import SwiftUI
import InstantsKit

/// A username's first letter in a circle — used everywhere a friend's
/// photo would go if we had one on hand (search results, requests,
/// friend rows). Deliberately monochrome (Theme.slate/line/bone only),
/// consistent with Theme's "one accent, reserved for the capture moment"
/// rule — this is chrome, not content.
struct InitialsAvatar: View {
    let username: String
    var size: CGFloat = 36

    var body: some View {
        Circle()
            .fill(Theme.slate)
            .overlay(Circle().stroke(Theme.line, lineWidth: 1))
            .overlay(
                Text(initial)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Theme.bone)
            )
            .frame(width: size, height: size)
    }

    private var initial: String {
        username.first.map { String($0).uppercased() } ?? "?"
    }
}

#Preview {
    InitialsAvatar(username: "alice")
        .padding()
        .background(Theme.carbon)
}

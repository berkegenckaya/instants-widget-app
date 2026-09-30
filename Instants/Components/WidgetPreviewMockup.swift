import SwiftUI
import InstantsKit

/// A small, code-drawn "here's what it looks like on your home screen"
/// mockup — no external image asset, same reasoning as `InitialsAvatar`/
/// `RecentPhotosStack`. Used in `WidgetSetupView` (the real payoff after
/// following the add-widget instructions) and reused as onboarding's
/// first page hero (see `OnboardingView`) so one view does both jobs
/// rather than building two similar mockups.
///
/// Deliberately a generic gradient standing in for "a friend's photo,"
/// not a real photo asset — this is chrome explaining the *shape* of the
/// product, not a specific person's moment.
struct WidgetPreviewMockup: View {
    var body: some View {
        VStack(spacing: 10) {
            phoneFrame
        }
    }

    private var phoneFrame: some View {
        RoundedRectangle(cornerRadius: 34, style: .continuous)
            .fill(Theme.slate)
            .overlay(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .overlay {
                VStack(spacing: 14) {
                    iconGrid
                    widgetTile
                    iconGrid
                }
                .padding(16)
            }
            .frame(width: 168, height: 236)
    }

    private var iconGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.line)
                    .frame(height: 14)
            }
        }
    }

    private var widgetTile: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: [Theme.fog.opacity(0.55), Theme.carbon],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Text("at the lake 🌊")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Theme.bone)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0), .black.opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .frame(height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

#Preview {
    WidgetPreviewMockup()
        .padding()
        .background(Theme.carbon)
}

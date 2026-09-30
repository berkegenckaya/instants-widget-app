import SwiftUI
import InstantsKit

/// Shown once, before `AuthView` — there was previously zero explanation
/// of what the app actually does (a widget, not a feed) before a new
/// user was dropped straight into sign-in. See `RootView` for how the
/// "shown once" `UserDefaults` flag gates this.
struct OnboardingView: View {
    let onFinish: () -> Void

    @State private var page = 0

    var body: some View {
        ZStack(alignment: .top) {
            Theme.carbon.ignoresSafeArea()

            TabView(selection: $page) {
                pitchPage.tag(0)
                howItWorksPage.tag(1)
                getStartedPage.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            if page < 2 {
                HStack {
                    Spacer()
                    Button("Skip") { onFinish() }
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                        .padding(.trailing, 20)
                        .padding(.top, 12)
                }
            }
        }
    }

    private var pitchPage: some View {
        pageLayout {
            WidgetPreviewMockup()
        } text: {
            VStack(spacing: 10) {
                Text("A friend's photo,\nalways on your home screen")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.bone)
                Text("No feed to scroll. It's just there.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.fog)
            }
        }
    }

    private var howItWorksPage: some View {
        pageLayout {
            VStack(spacing: 14) {
                stepRow(symbol: "person.badge.plus", text: "Add a friend")
                stepRow(symbol: "camera.fill", text: "Share a photo")
                stepRow(symbol: "square.grid.2x2.fill", text: "It shows up live")
            }
        } text: {
            Text("How it works")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.bone)
        }
    }

    private var getStartedPage: some View {
        pageLayout {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(Theme.flash)
        } text: {
            VStack(spacing: 16) {
                Text("Ready when you are")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.bone)
                Button("Get Started") { onFinish() }
                    .font(.headline)
                    .foregroundStyle(Theme.carbon)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Theme.bone)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .padding(.horizontal, 40)
            }
        }
    }

    private func stepRow(symbol: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.bone)
                .frame(width: 32)
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.bone)
            Spacer()
        }
        .padding(14)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        .frame(maxWidth: 260)
    }

    private func pageLayout<Hero: View, TextContent: View>(
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder text: () -> TextContent
    ) -> some View {
        VStack(spacing: 32) {
            Spacer()
            hero()
            text()
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }
}

#Preview {
    OnboardingView(onFinish: {})
}

import Foundation

/// Central place for identifiers shared across the app target, the widget
/// extension, and this package. Nothing secret lives here — actual Supabase
/// credentials are injected at build time via Config/Secrets.xcconfig (see
/// CLAUDE.md "Local Setup"), never hardcoded or committed.
public enum AppConfig {
    /// Must match the App Group capability enabled on both the app and
    /// widget extension targets in project.yml, and in App Store Connect
    /// once a paid Apple Developer account exists (see plan's "Apple
    /// Developer Account Timing").
    public static let appGroupIdentifier = "group.com.berkegenckaya.instants"

    /// Supabase project URL, read from Info.plist (injected from
    /// Config/Secrets.xcconfig via $(SUPABASE_URL) at build time).
    public static var supabaseURL: URL {
        guard
            let value = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
            let url = URL(string: value)
        else {
            fatalError("SUPABASE_URL missing from Info.plist — copy Config/Secrets.xcconfig.example to Config/Secrets.xcconfig and fill it in. See CLAUDE.md Local Setup.")
        }
        return url
    }

    /// Supabase anon (public) key — safe to ship in the client because RLS
    /// enforces access control server-side; still kept out of source control
    /// via xcconfig so it's easy to rotate per-environment (dev vs prod).
    public static var supabaseAnonKey: String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String, !value.isEmpty else {
            fatalError("SUPABASE_ANON_KEY missing from Info.plist — see CLAUDE.md Local Setup.")
        }
        return value
    }

    /// TODO: replace with the real App Store URL once Phase 8 (Deployment)
    /// ships — there's no listing yet, so the "Invite friends" share sheet
    /// (see `InviteFriendsButton`) links to the placeholder marketing site
    /// for now rather than a URL that would 404. Not a deep link either:
    /// associated-domains/universal-links infra to auto-friend a sender on
    /// first launch is future work, deliberately out of scope until the
    /// app is actually listed (see CLAUDE.md's Friends-screen changelog
    /// entry for the reasoning).
    /// Real, publicly-reachable pages as of 2026-09-28 (public GitHub
    /// Gists — no custom domain needed, see that day's changelog entry)
    /// — good enough for TestFlight's Beta App Review. Revisit before a
    /// real App Store submission: App Store Connect's "App Privacy"
    /// nutrition-label form may call for a more detailed policy than
    /// these gists currently have.
    public static let privacyPolicyURL = URL(string: "https://gist.github.com/berkegenckaya/f15cd16c1637707a2a29e0dbc8be1544")!
    public static let termsURL = URL(string: "https://gist.github.com/berkegenckaya/865d389709a88be8792628992cfb65a0")!
    public static let supportURL = URL(string: "https://gist.github.com/berkegenckaya/fe4d6ac3b529a2489428b9ac41d3ae2a")!

    public static let appStoreURLPlaceholder = URL(string: "https://apps.apple.com/app/instants")!
}

import Foundation

/// The one URL the widget's tap-to-open-app fallback constructs (see
/// `InstantWidgetView`'s single-tile/lock-screen tap targets — when
/// there's no OTHER member with a photo to advance to, tapping opens the
/// app via this `Link` instead of running `AdvanceGroupStackIntent`) and
/// the app's `onOpenURL` handler (`InstantsApp.swift`) parses. Lives here
/// rather than in a widget-only file so both targets share one literal
/// instead of duplicating the scheme/host string.
public enum WidgetDeepLink {
    public static let capture = URL(string: "instants://capture")!
}

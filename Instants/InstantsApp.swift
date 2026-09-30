import SwiftUI
import InstantsKit

@main
struct InstantsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                // Instants always renders dark, regardless of system
                // appearance — see Theme.swift "Fixed dark palette by
                // design" for why.
                .preferredColorScheme(.dark)
                // The one deep link that exists today: the widget's
                // single-tile/lock-screen tap target opens straight to
                // this URL (instead of running its advance intent) when
                // there's no other member with a photo to advance to —
                // see WidgetDeepLink and InstantWidgetView. Only one
                // destination is defined, so any URL that reaches this
                // handler lands on Capture.
                .onOpenURL { _ in
                    AppTabRouter.shared.selection = .capture
                }
        }
    }
}

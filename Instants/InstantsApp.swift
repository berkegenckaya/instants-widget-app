import SwiftUI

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
        }
    }
}

// swift-tools-version: 6.0
import PackageDescription

/// InstantsKit is the code shared between the main app target and the widget
/// extension: models, the Supabase client wrapper, and the App Group–backed
/// cache the widget uses to render without making its own network call on
/// every timeline reload. See CLAUDE.md "Architecture" for why this lives in
/// a separate local package instead of directly in one of the targets.
let package = Package(
    name: "InstantsKit",
    platforms: [
        .iOS(.v18),
        // Not shipped on macOS — only present so `swift build`/`swift test`
        // work locally from the CLI (they default to the host platform).
        .macOS(.v14)
    ],
    products: [
        .library(name: "InstantsKit", targets: ["InstantsKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.24.0")
    ],
    targets: [
        .target(
            name: "InstantsKit",
            dependencies: [
                .product(name: "Supabase", package: "supabase-swift")
            ]
        ),
        .testTarget(
            name: "InstantsKitTests",
            dependencies: ["InstantsKit"]
        )
    ]
)

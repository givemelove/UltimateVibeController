// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "N1Deck",
    platforms: [.macOS(.v15)],
    targets: [
        // Everything that can be tested without the pad or a window.
        .target(name: "DeckKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        // The menu bar app itself.
        .executableTarget(name: "N1Deck", dependencies: ["DeckKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "DeckKitTests",
            dependencies: ["DeckKit"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)

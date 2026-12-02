// swift-tools-version: 6.2
import PackageDescription

/// ShinnyKit: the app's pure logic (feed models, fetching and caching, now/next, freshness,
/// favourites). No UI and no dependencies, so `swift test` runs it on the Mac.
let package = Package(
    name: "ShinnyKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "ShinnyKit", targets: ["ShinnyKit"]),
    ],
    targets: [
        .target(name: "ShinnyKit"),
        .testTarget(
            name: "ShinnyKitTests",
            dependencies: ["ShinnyKit"],
            resources: [.copy("Resources")]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MusicDownloaderMac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MusicCore", targets: ["MusicCore"]),
        .executable(name: "MusicDownloader", targets: ["MusicDownloaderApp"]),
        .executable(name: "mdl-smoke", targets: ["MDLSmoke"]),
    ],
    targets: [
        .target(
            name: "MusicCore",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "MusicDownloaderApp",
            dependencies: ["MusicCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "MDLSmoke",
            dependencies: ["MusicCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MusicCoreTests",
            dependencies: ["MusicCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MotionWall",
    platforms: [.macOS("15.4")],
    targets: [
        .executableTarget(
            name: "MotionWall",
            path: "Sources/MotionWall",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)

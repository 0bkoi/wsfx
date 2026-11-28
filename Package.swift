// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "wsfx",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "wsfx-switch", dependencies: ["WSCore"]),
        .executableTarget(name: "wsfx-panel", dependencies: ["WSCore", "FloatKit"], path: "Sources/wsfx-panel"),
        // The floating window shell; knows nothing about wsfx.
        .target(name: "FloatKit", path: "Sources/FloatKit"),
        .target(name: "WSCore", path: "Sources/WSCore"),
        .testTarget(name: "WSCoreTests", dependencies: ["WSCore"]),
        .executableTarget(name: "wsfx-wallpaper", dependencies: ["WSCore"], path: "Sources/wsfx-wallpaper"),
        .executableTarget(name: "wsfx-peek", dependencies: ["WSCore"], path: "Sources/wsfx-peek"),
    ]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "claude-bar",
    platforms: [.macOS(.v12)],
    targets: [
        .target(name: "CTouchBar", path: "Sources/CTouchBar"),
        .executableTarget(name: "claude-bar", dependencies: ["CTouchBar"], path: "Sources/ClaudeBar"),
    ]
)

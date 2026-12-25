// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Notchito",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NotchCore"),
        .executableTarget(name: "Notchito", dependencies: ["NotchCore"]),
        // Checks for the logic. A plain executable, because XCTest needs Xcode.
        .executableTarget(name: "NotchChecks", dependencies: ["NotchCore"]),
    ]
)

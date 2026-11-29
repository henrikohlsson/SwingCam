// swift-tools-version:5.9
// SwingCore: platform-independent logic (models, math, physics, detection).
// Must build and test on Windows and Linux: no Apple-only frameworks here.
import PackageDescription

let package = Package(
    name: "SwingCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SwingCore", targets: ["SwingCore"]),
    ],
    targets: [
        .target(name: "SwingCore"),
        .testTarget(name: "SwingCoreTests", dependencies: ["SwingCore"]),
    ]
)

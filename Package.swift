// swift-tools-version:6.0
import PackageDescription

var targets: [Target] = [
    .target(name: "ClipDrawerCore"),
    .testTarget(name: "ClipDrawerCoreTests", dependencies: ["ClipDrawerCore"]),
]

// The interface needs AppKit; the core also builds and tests on Linux.
#if os(macOS)
targets += [
    .target(name: "ClipDrawerUI", dependencies: ["ClipDrawerCore"]),
    .executableTarget(name: "ClipDrawer", dependencies: ["ClipDrawerUI"]),
    .executableTarget(name: "Snapshots", dependencies: ["ClipDrawerUI"]),
    .executableTarget(name: "CaptureMemory", dependencies: ["ClipDrawerUI"]),
    .testTarget(name: "ClipDrawerUITests", dependencies: ["ClipDrawerUI"]),
]
#endif

let package = Package(
    name: "ClipDrawer",
    platforms: [.macOS(.v15)],
    targets: targets,
    swiftLanguageModes: [.v5]
)

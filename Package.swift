// swift-tools-version:6.0
import PackageDescription

var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "ClipDrawerCore"),
    .testTarget(name: "ClipDrawerCoreTests", dependencies: ["ClipDrawerCore"]),
]

// The interface needs AppKit; the core also builds and tests on Linux.
#if os(macOS)
dependencies += [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")]
targets += [
    .target(name: "ClipDrawerUI", dependencies: ["ClipDrawerCore"]),
    .executableTarget(
        name: "ClipDrawer",
        dependencies: ["ClipDrawerCore", "ClipDrawerUI", .product(name: "Sparkle", package: "Sparkle")],
        // Where scripts/package.sh puts Sparkle.framework.
        linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                                       // Nothing links against the app.
                                       "-Xlinker", "-no_exported_symbols"])]),
    .executableTarget(name: "Snapshots", dependencies: ["ClipDrawerUI"]),
    .executableTarget(name: "CaptureMemory", dependencies: ["ClipDrawerUI"]),
    .testTarget(name: "ClipDrawerUITests", dependencies: ["ClipDrawerUI"]),
]
#endif

let package = Package(
    name: "ClipDrawer",
    platforms: [.macOS(.v15)],
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v5]
)

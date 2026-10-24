// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "TonavoApp",
    platforms: [.macOS(.v26)], // Liquid Glass (glassEffect/GlassEffectContainer) requires macOS 26+
    products: [
        // A library, not an executable: the real launchable product is the
        // thin "Tonavo" Xcode App target that depends on this package —
        // that's what gives Xcode's icon compiler a real target for
        // Tonavo.icon, which a bare SwiftPM executable never had.
        .library(name: "TonavoApp", targets: ["TonavoApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.55.4")
    ],
    targets: [
        .target(
            name: "TonavoApp",
            dependencies: [
                .product(name: "Auth", package: "supabase-swift")
            ],
            path: "Sources/TonavoApp",
            resources: [.process("Resources")]
        ),
        .testTarget(name: "TonavoAppTests", dependencies: ["TonavoApp"])
    ]
)

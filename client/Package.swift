// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "TonavoApp",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.55.4")
    ],
    targets: [
        .executableTarget(
            name: "TonavoApp",
            dependencies: [
                .product(name: "Auth", package: "supabase-swift")
            ],
            path: "Sources/TonavoApp"
        )
    ]
)

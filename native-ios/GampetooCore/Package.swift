// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "GampetooCore",
    defaultLocalization: "fa",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .watchOS(.v10),
    ],
    products: [
        .library(
            name: "GampetooCore",
            targets: ["GampetooCore"]
        ),
    ],
    targets: [
        .target(
            name: "GampetooCore",
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "GampetooCoreTests",
            dependencies: ["GampetooCore"]
        ),
    ]
)

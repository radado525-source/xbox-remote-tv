// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "XboxRemoteCore",
    platforms: [
        .tvOS(.v17),
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "XboxRemoteCore",
            targets: ["XboxRemoteCore"]
        )
    ],
    targets: [
        .target(
            name: "XboxRemoteCore",
            path: "Sources/XboxRemoteCore"
        ),
        .testTarget(
            name: "XboxRemoteCoreTests",
            dependencies: ["XboxRemoteCore"],
            path: "Tests/XboxRemoteCoreTests"
        )
    ]
)

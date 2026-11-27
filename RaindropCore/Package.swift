// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RaindropCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "RaindropCore", targets: ["RaindropCore"]),
    ],
    targets: [
        .target(name: "RaindropCore"),
        .testTarget(
            name: "RaindropCoreTests",
            dependencies: ["RaindropCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)

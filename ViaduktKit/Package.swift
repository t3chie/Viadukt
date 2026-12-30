// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ViaduktKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ViaduktKit", targets: ["ViaduktKit"])
    ],
    targets: [
        .target(name: "ViaduktKit"),
        .testTarget(name: "ViaduktKitTests", dependencies: ["ViaduktKit"])
    ]
)

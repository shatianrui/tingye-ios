// swift-tools-version: 5.9
// Vendored DTCoreText (Cocoanetics, BSD-2-Clause), depending on the local minizip-free
// DTFoundation (../DTFoundation). Only the Core target is kept.
import PackageDescription

let package = Package(
    name: "DTCoreText",
    platforms: [.iOS(.v12), .macOS(.v10_14), .tvOS(.v12)],
    products: [
        .library(name: "DTCoreText", targets: ["DTCoreText"]),
    ],
    dependencies: [
        .package(path: "../DTFoundation"),
    ],
    targets: [
        .target(
            name: "DTCoreText",
            dependencies: [.product(name: "DTFoundation", package: "DTFoundation")],
            path: "Core",
            exclude: ["DTCoreText-Info.plist", "DTCoreText-Prefix.pch"],
            resources: [.copy("Source/default.css")]
        ),
    ]
)

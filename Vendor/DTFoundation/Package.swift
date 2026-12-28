// swift-tools-version: 5.9
// Vendored DTFoundation (Cocoanetics, BSD-2-Clause) with the bundled minizip and
// DTZipArchive removed, so its unprefixed minizip symbols do not collide with the
// marmelroy/Zip Minizip that Readium links. See Vendor/README.md.
import PackageDescription

let package = Package(
    name: "DTFoundation",
    platforms: [.iOS(.v12), .macOS(.v10_14), .tvOS(.v12)],
    products: [
        .library(name: "DTFoundation", targets: ["DTFoundation"]),
    ],
    targets: [
        .target(
            name: "DTFoundation",
            path: "Core",
            exclude: ["DTFoundation-Info.plist", "DTFoundation-Prefix.pch"],
            cSettings: [
                .headerSearchPath("include/DTFoundation"),
                .define("BITCODE_GENERATION_MODE", to: "bitcode"),
            ]
        ),
    ]
)

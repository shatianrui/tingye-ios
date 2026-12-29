// swift-tools-version: 5.9
// Vendored libarchive 3.7.7 (BSD-2-Clause, see LICENSE) for reading
// RAR/RAR5/7z/tar/bzip2 comic archives and tar.bz2 voice packs.
import PackageDescription

let package = Package(
    name: "Libarchive",
    products: [
        .library(name: "CLibarchive", targets: ["CLibarchive"]),
    ],
    targets: [
        .target(
            name: "CLibarchive",
            path: "Sources/CLibarchive",
            exclude: [],
            sources: nil,
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .headerSearchPath("lzma-headers"),
                .define("HAVE_CONFIG_H"),
                .define("_FILE_OFFSET_BITS", to: "64"),
                .unsafeFlags(["-Wno-deprecated-declarations", "-Wno-shorten-64-to-32"]),
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("bz2"),
                .linkedLibrary("lzma"),
                .linkedLibrary("iconv"),
            ]
        ),
    ]
)

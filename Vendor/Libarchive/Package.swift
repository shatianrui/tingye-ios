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
            exclude: [
                "xz/check/crc32_tablegen.c",
                "xz/check/crc64_tablegen.c",
                "xz/check/sha256_tablegen.c",
                "xz/check/crc32_small.c",
                "xz/check/crc64_small.c",
                "xz/rangecoder/price_tablegen.c",
                "xz/lzma/fastpos_tablegen.c",
            ],
            sources: nil,
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .headerSearchPath("lzma-headers"),
                .headerSearchPath("common"),
                .headerSearchPath("xz/common"),
                .headerSearchPath("xz/check"),
                .headerSearchPath("xz/lzma"),
                .headerSearchPath("xz/rangecoder"),
                .headerSearchPath("xz/delta"),
                .headerSearchPath("xz/simple"),
                .headerSearchPath("xz/lz"),
                .define("HAVE_CONFIG_H"),
                .define("_FILE_OFFSET_BITS", to: "64"),
                .unsafeFlags(["-Wno-deprecated-declarations", "-Wno-shorten-64-to-32"]),
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("bz2"),
                .linkedLibrary("iconv"),
            ]
        ),
    ]
)

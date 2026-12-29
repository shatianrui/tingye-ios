// swift-tools-version: 5.9
// Vendored binary distribution of sherpa-onnx (Apache-2.0) + onnxruntime (MIT),
// repackaged for SPM binaryTarget consumption by vincentwi/sherpa-onnx-ios-binaries (v1.10.46).
// Headers are vendored under Sources/CSherpaOnnx/include (see LICENSE note below).
import PackageDescription

let package = Package(
    name: "SherpaOnnx",
    products: [
        .library(name: "SherpaOnnx", targets: ["SherpaOnnx"]),
        .library(name: "COnnxRuntime", targets: ["COnnxRuntime"]),
    ],
    targets: [
        .binaryTarget(
            name: "sherpa_onnx",
            url: "https://github.com/vincentwi/sherpa-onnx-ios-binaries/releases/download/v1.10.46/sherpa-onnx.xcframework.zip",
            checksum: "3c44b046f9b804031b0374c928debc3c2d0c7d3b5f4c459f9c4941aed3639d18"
        ),
        .binaryTarget(
            name: "onnxruntime",
            url: "https://github.com/vincentwi/sherpa-onnx-ios-binaries/releases/download/v1.10.46/onnxruntime.xcframework.zip",
            checksum: "353f79f4530d4e94656fe4e6ceca1e7070f6204cbef972ed5203a6dfb5cc8044"
        ),
        .target(
            name: "CSherpaOnnx",
            dependencies: ["sherpa_onnx", "onnxruntime"],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("include")]
        ),
        .target(
            name: "SherpaOnnx",
            dependencies: ["CSherpaOnnx"]
        ),
        // ORT 官方头文件（MIT）+ 既有 onnxruntime 静态库：供 PaddleOCR 直接推理。
        .target(
            name: "COnnxRuntime",
            dependencies: ["onnxruntime"],
            publicHeadersPath: "include"
        ),
    ]
)

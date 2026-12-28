# SherpaOnnx (vendored binary package)

Offline neural TTS for Tingye, via [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) v1.10.46
(Apache-2.0) + onnxruntime (MIT), using the prebuilt iOS xcframeworks published by
[vincentwi/sherpa-onnx-ios-binaries](https://github.com/vincentwi/sherpa-onnx-ios-binaries) v1.10.46
(resolved at build time as SPM binary targets — the 57 MB of binaries are NOT committed).

- `Sources/CSherpaOnnx/include/` — vendored C API headers from sherpa-onnx v1.10.46 (Apache-2.0),
  see `include/sherpa-onnx/c-api/c-api.h`.
- `Sources/SherpaOnnx/SherpaTTS.swift` — minimal Swift wrapper (create engine / generate / destroy).

Licenses: sherpa-onnx Apache-2.0, onnxruntime MIT. Vendored headers retain their upstream license.

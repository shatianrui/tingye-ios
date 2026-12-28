# Vendored packages

- `DTFoundation/` — Cocoanetics/DTFoundation (BSD-2-Clause), with the bundled
  `Core/Source/Externals/minizip` and `Core/Source/DTZipArchive` removed so its
  unprefixed `unz*`/`zip*` symbols don't collide with the marmelroy/Zip Minizip
  that Readium links. DTCoreText does not use DTZipArchive.
- `DTCoreText/` — Cocoanetics/DTCoreText (BSD-2-Clause), Core target only, depending
  on the local `../DTFoundation`.
- `SherpaOnnx/` — local package wrapping prebuilt sherpa-onnx/onnxruntime iOS
  xcframeworks (Apache-2.0 / MIT) as SPM binary targets; C API headers vendored
  under `Sources/CSherpaOnnx/include`.

Licenses are kept in each directory (LICENSE files).

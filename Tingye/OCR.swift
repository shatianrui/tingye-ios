import Foundation
import UIKit
import SwiftUI
import COnnxRuntime

/// 扫描页 OCR：PaddleOCR PP-OCRv4（Apache-2.0）mobile det+rec ONNX，
/// 复用 sherpa-onnx 自带的 onnxruntime 静态库（COnnxRuntime 头目标）。
/// 模型按需下载（约 15MB），不涨安装包。供漫画/扫描 PDF 取文字 → 搜索/朗读。
enum OCR {
    struct Line: Sendable {
        let text: String
        let rect: CGRect   // 原图像素坐标
    }

    // MARK: - 模型包

    /// 测试可指向本机解包目录。
    static var overrideDir: URL?
    static var modelDir: URL {
        if let overrideDir { return overrideDir }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tingye/ocr", isDirectory: true)
    }
    static var isInstalled: Bool {
        let fm = FileManager.default
        // 精确大小能立即识别旧版留下的 HTML 错误页和截断文件；下载时还会校验 SHA-256。
        return files.allSatisfy { file in
            let path = modelDir.appendingPathComponent(file.name).path
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? Int64 else { return false }
            return size == file.bytes
        }
    }
    static let files: [(name: String, url: URL, bytes: Int64, sha256: String)] = [
        ("det.onnx", URL(string: "https://huggingface.co/webnn/PP-OCRv4-ONNX/resolve/main/ch_PP-OCRv4_det.onnx")!, 4_745_517,
         "30a86f5731181461d08021402766601e4302a9b9b9666be8aff402696339cdff"),
        ("rec.onnx", URL(string: "https://huggingface.co/webnn/PP-OCRv4-ONNX/resolve/main/ch_PP-OCRv4_rec.onnx")!, 10_822_323,
         "06b3e6af6c59a1ba5d53790ed8c2e4b2de389870b6cf5a97f349f3412cb269c0"),
        ("keys.txt", URL(string: "https://huggingface.co/webnn/PP-OCRv4-ONNX/resolve/main/ch_PP-OCR_keys_v1.txt")!, 26_249,
         "28b2362ad4ab2dc38769aa72feb535e3a9ddb3fd2a7585a05920e6393b1dc7f7"),
    ]
    static var approxBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    static func download(progress: @escaping @Sendable (Double) -> Void, session: URLSession = .shared) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: modelDir.deletingLastPathComponent(), withIntermediateDirectories: true)
        let staging = modelDir.deletingLastPathComponent()
            .appendingPathComponent(".ocr-install-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        var done: Int64 = 0
        for file in files {
            let (tmp, response) = try await session.download(from: file.url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw ReaderError.message("OCR 模型下载失败（HTTP \(http.statusCode)）。")
            }
            let dest = staging.appendingPathComponent(file.name)
            try fm.moveItem(at: tmp, to: dest)
            let attributes = try fm.attributesOfItem(atPath: dest.path)
            guard (attributes[.size] as? Int64) == file.bytes,
                  try PublicationDigest.file(dest) == file.sha256 else {
                throw ReaderError.message("OCR 模型包校验失败，请重试。")
            }
            done += file.bytes
            await MainActor.run { progress(Double(done) / Double(approxBytes)) }
        }
        // 三个文件都验证通过才替换；失败时已有可用模型保持原样。
        if fm.fileExists(atPath: modelDir.path) {
            _ = try fm.replaceItemAt(modelDir, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: modelDir)
        }
        guard isInstalled else { throw ReaderError.message("OCR 模型包安装失败，请重试。") }
    }

    static func remove() throws {
        // 等整次识别结束后再删模型并销毁 session，不能仅保护 Run 的短暂调用区间。
        lock.lock(); defer { lock.unlock() }
        try FileManager.default.removeItem(at: modelDir)
        for session in sessions.values { api?.pointee.ReleaseSession?(session) }
        sessions.removeAll()
    }

    // MARK: - ORT 会话

    // 推理与销毁串行；session() 会在 run() 持锁期间再次进入，因此使用递归锁。
    private static let lock = NSRecursiveLock()
    private static var sessions: [String: OpaquePointer] = [:]
    // env 必须比 session 活得久（ORT 日志器挂在 env 上），全局持有不释放。
    private static var env: OpaquePointer?
    private static var api: UnsafePointer<OrtApi>? = {
        guard let base = OrtGetApiBase() else { return nil }
        return base.pointee.GetApi?(UInt32(ORT_API_VERSION))
    }()

    private static func session(_ name: String) throws -> OpaquePointer {
        lock.lock(); defer { lock.unlock() }
        if let s = sessions[name] { return s }
        guard let api else { throw ReaderError.message("onnxruntime 不可用。") }
        if env == nil {
            guard api.pointee.CreateEnv?(ORT_LOGGING_LEVEL_WARNING, "tingye-ocr", &env) == nil, env != nil else {
                throw ReaderError.message("OCR 环境创建失败。")
            }
        }
        var opts: OpaquePointer?
        api.pointee.CreateSessionOptions?(&opts)
        api.pointee.SetIntraOpNumThreads?(opts, 2)
        api.pointee.SetSessionGraphOptimizationLevel?(opts, ORT_ENABLE_ALL)
        var sess: OpaquePointer?
        let path = modelDir.appendingPathComponent(name + ".onnx").path
        let status = api.pointee.CreateSession?(env, path, opts, &sess)
        api.pointee.ReleaseSessionOptions?(opts)
        guard status == nil, let sess else { throw ReaderError.message("OCR 模型加载失败：\(name)") }
        sessions[name] = sess
        return sess
    }

    /// 单输入单输出 float 推理。
    private static func run(_ sess: OpaquePointer, input: [Float], shape: [Int64]) throws -> (out: [Float], shape: [Int]) {
        lock.lock(); defer { lock.unlock() }
        guard let api else { throw ReaderError.message("onnxruntime 不可用。") }
        guard !input.isEmpty, shape.allSatisfy({ $0 >= 0 }), shape.reduce(1, *) == input.count else {
            throw ReaderError.message("OCR 输入形状无效。")
        }
        var memInfo: OpaquePointer?
        guard api.pointee.CreateCpuMemoryInfo?(OrtArenaAllocator, OrtMemTypeDefault, &memInfo) == nil else {
            throw ReaderError.message("OCR 内存信息创建失败。")
        }
        defer { api.pointee.ReleaseMemoryInfo?(memInfo) }
        var inputData = input
        let byteCount = inputData.count * MemoryLayout<Float>.size
        // CreateTensorWithDataAsOrtValue 不复制输入。数组指针必须一直有效到 Run 返回，
        // 不能在 tensor 创建后就离开 withUnsafeMutableBytes。
        return try inputData.withUnsafeMutableBytes { buf in
            var tensor: OpaquePointer?
            let created = api.pointee.CreateTensorWithDataAsOrtValue?(
                memInfo, buf.baseAddress, byteCount, shape, shape.count,
                ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &tensor)
            guard created == nil, let tensor else { throw ReaderError.message("OCR 张量创建失败。") }
            defer { api.pointee.ReleaseValue?(tensor) }
            // 输入/输出名取模型实际声明。
            var allocator: UnsafeMutablePointer<OrtAllocator>?
            api.pointee.GetAllocatorWithDefaultOptions?(&allocator)
            var realOutName: UnsafeMutablePointer<CChar>?
            api.pointee.SessionGetOutputName?(sess, 0, allocator, &realOutName)
            var realInName: UnsafeMutablePointer<CChar>?
            api.pointee.SessionGetInputName?(sess, 0, allocator, &realInName)
            defer {
                if let realOutName { api.pointee.AllocatorFree?(allocator, realOutName) }
                if let realInName { api.pointee.AllocatorFree?(allocator, realInName) }
            }
            let fallbackInRaw = strdup("x")
            let fallbackOutRaw = strdup("output")
            defer { free(fallbackInRaw); free(fallbackOutRaw) }
            let fallbackIn: UnsafePointer<CChar>? = UnsafePointer(fallbackInRaw)
            let fallbackOut: UnsafePointer<CChar>? = UnsafePointer(fallbackOutRaw)
            var inNames: [UnsafePointer<CChar>?] = [realInName.map { UnsafePointer($0) } ?? fallbackIn]
            var outNames: [UnsafePointer<CChar>?] = [realOutName.map { UnsafePointer($0) } ?? fallbackOut]
            var inputs: [OpaquePointer?] = [tensor]
            var output: OpaquePointer?
            let status = api.pointee.Run?(sess, nil, &inNames, &inputs, 1, &outNames, 1, &output)
            guard status == nil, let output else { throw ReaderError.message("OCR 推理失败。") }
            defer { api.pointee.ReleaseValue?(output) }
            var info: OpaquePointer?
            api.pointee.GetTensorTypeAndShape?(output, &info)
            defer { api.pointee.ReleaseTensorTypeAndShapeInfo?(info) }
            var ndims = 0
            api.pointee.GetDimensionsCount?(info, &ndims)
            var dims = [Int64](repeating: 0, count: ndims)
            api.pointee.GetDimensions?(info, &dims, ndims)
            var raw: UnsafeMutableRawPointer?
            api.pointee.GetTensorMutableData?(output, &raw)
            guard dims.allSatisfy({ $0 >= 0 }) else { throw ReaderError.message("OCR 输出形状无效。") }
            let count = dims.reduce(1, *)
            guard count >= 0, count <= Int64(Int.max), count == 0 || raw != nil else {
                throw ReaderError.message("OCR 输出数据无效。")
            }
            let out = Array(UnsafeBufferPointer(start: raw?.assumingMemoryBound(to: Float.self), count: Int(count)))
            return (out, dims.map { Int($0) })
        }
    }

    // MARK: - 位图工具

    private static func bitmap(_ cg: CGImage) -> (w: Int, h: Int, px: [UInt8])? {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? (w, h, px) : nil
    }

    private static func resized(_ cg: CGImage, _ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    private static func chw(_ px: [UInt8], _ w: Int, _ h: Int,
                            mean: [Float] = [0.485, 0.456, 0.406],
                            std: [Float] = [0.229, 0.224, 0.225]) -> [Float] {
        var out = [Float](repeating: 0, count: 3 * w * h)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                for c in 0..<3 {
                    out[c * w * h + y * w + x] = (Float(px[i + c]) / 255 - mean[c]) / std[c]
                }
            }
        }
        return out
    }

    // MARK: - 识别

    /// 调试钩子：每个文本框裁切原图。
    static var debugDump: ((CGImage, CGRect) -> Void)?

    static func recognize(_ image: UIImage) async throws -> [Line] {
        guard isInstalled else { throw ReaderError.message("OCR 模型包未下载。") }
        guard let cg = image.cgImage, let (w, h, px) = bitmap(cg) else {
            throw ReaderError.message("无法读取页面图像。")
        }
        return try await Task.detached(priority: .userInitiated) {
            lock.lock(); defer { lock.unlock() }
            // 等待锁期间模型可能被 remove() 清理；不能在取得 session 后才发现已被销毁。
            guard isInstalled else { throw ReaderError.message("OCR 模型包未下载。") }
            // det：长边 ≤960，32 对齐
            let scale = min(1, 960 / CGFloat(max(w, h)))
            let dw = max(32, Int((CGFloat(w) * scale / 32).rounded()) * 32)
            let dh = max(32, Int((CGFloat(h) * scale / 32).rounded()) * 32)
            guard let small = resized(cg, dw, dh), let (_, _, spx) = bitmap(small) else {
                throw ReaderError.message("页面缩放失败。")
            }
            let det = try session("det")
            let (prob, pshape) = try run(det, input: chw(spx, dw, dh), shape: [1, 3, Int64(dh), Int64(dw)])
            // 损坏/被截断的模型输出 shape 维度不足时会越界崩溃，先校验再取。
            guard pshape.count >= 2 else { throw ReaderError.message("OCR 模型输出异常。") }
            let pw = pshape.last ?? dw, ph = pshape[pshape.count - 2]
            let boxes = detBoxes(prob, pw, ph, scaleX: CGFloat(w) / CGFloat(pw), scaleY: CGFloat(h) / CGFloat(ph))
            let rec = try session("rec")
            let keys = try loadKeys()
            var lines: [Line] = []
            for box in boxes {
                debugDump?(cg, box)
                guard let crop = cg.cropping(to: box), let rimg = resized(crop, recWidth(crop), 48),
                      let (rw, rh, rpx) = bitmap(rimg) else { continue }
                let (logits, lshape) = try run(rec, input: chw(rpx, rw, rh, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5]), shape: [1, 3, 48, Int64(rw)])
                let text = ctcDecode(logits, shape: lshape, keys: keys)
                if !text.isEmpty { lines.append(Line(text: text, rect: box)) }
            }
            _ = px
            return lines
        }.value
    }

    private static func recWidth(_ crop: CGImage) -> Int {
        let ratio = CGFloat(crop.width) / CGFloat(crop.height)
        return min(960, max(32, Int((48 * ratio / 32).rounded()) * 32))
    }

    private static func loadKeys() throws -> [String] {
        let url = modelDir.appendingPathComponent("keys.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// DB 阈值化 + 连通域 → 文本框（外扩 1.4 倍近似 unclip）。
    private static func detBoxes(_ prob: [Float], _ w: Int, _ h: Int, scaleX: CGFloat, scaleY: CGFloat) -> [CGRect] {
        var mask = [Bool](repeating: false, count: w * h)
        for i in 0..<min(prob.count, w * h) where prob[i] > 0.3 { mask[i] = true }
        var seen = [Bool](repeating: false, count: w * h)
        var boxes: [CGRect] = []
        for start in 0..<(w * h) where mask[start] && !seen[start] {
            var queue = [start]
            seen[start] = true
            var minX = w, minY = h, maxX = 0, maxY = 0, area = 0
            while let i = queue.popLast() {
                let x = i % w, y = i / w
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                area += 1
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, ny >= 0, nx < w, ny < h else { continue }
                    let j = ny * w + nx
                    if mask[j] && !seen[j] { seen[j] = true; queue.append(j) }
                }
            }
            guard area >= 12 else { continue }
            let bw = CGFloat(maxX - minX + 1), bh = CGFloat(maxY - minY + 1)
            guard bw >= 4, bh >= 4 else { continue }
            let ex = bw * 0.08, ey = bh * 0.5
            let rect = CGRect(x: (CGFloat(minX) - ex) * scaleX, y: (CGFloat(minY) - ey) * scaleY,
                              width: (bw + ex * 2) * scaleX, height: (bh + ey * 2) * scaleY)
            boxes.append(rect.intersection(CGRect(x: 0, y: 0, width: CGFloat(w) * scaleX, height: CGFloat(h) * scaleY)))
        }
        return boxes.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    /// CTC 贪心解码：0 为 blank，去重。
    static func ctcDecode(_ logits: [Float], shape: [Int], keys: [String]) -> String {
        guard shape.count == 3 else { return "" }
        let t = shape[1], c = shape[2]
        var dict = keys
        if c == keys.count + 2 { dict.append(" ") }
        var result = ""
        var last = -1
        for step in 0..<t {
            var best = 0
            var bestV = -Float.greatestFiniteMagnitude
            for k in 0..<c {
                let v = logits[step * c + k]
                if v > bestV { bestV = v; best = k }
            }
            if best != 0 && best != last, best - 1 < dict.count {
                result += dict[best - 1]
            }
            last = best
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}

/// 扫描页 OCR 结果页：未装模型包时先下载（约 15MB），装好后自动识别。
struct OCRScanItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct OCRScanView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [OCR.Line] = []
    @State private var busy = false
    @State private var progress: Double = 0
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if !OCR.isInstalled {
                    VStack(spacing: 12) {
                        Text("OCR 模型包（PaddleOCR PP-OCRv4，Apache-2.0）")
                            .font(.subheadline.weight(.medium))
                        Text("约 15 MB，按需下载；识别在本机完成，不联网上传。")
                            .font(.caption).foregroundStyle(Theme.ink3)
                        if busy {
                            ProgressView(value: progress).frame(maxWidth: 240)
                            Text("\(Int(progress * 100))%").font(.caption).monospacedDigit()
                        } else {
                            Button("下载并识别") { startDownload() }
                                .buttonStyle(PrimaryButtonStyle(height: 48))
                                .frame(maxWidth: 280)
                                .accessibilityIdentifier("ocr.download")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if busy {
                    ProgressView("正在识别文字…").tint(Theme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if lines.isEmpty {
                    VStack(spacing: 8) {
                        Text(error ?? "未识别到文字。")
                            .font(.subheadline).foregroundStyle(Theme.ink3)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section {
                            Button("复制全部文字") {
                                UIPasteboard.general.string = lines.map(\.text).joined(separator: "\n")
                            }
                            .accessibilityIdentifier("ocr.copy")
                        }
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line.text).font(.subheadline).textSelection(.enabled)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(Theme.bg)
            .navigationTitle("识别文字")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .task { if OCR.isInstalled { await run() } }
        }
    }

    private func startDownload() {
        busy = true
        Task {
            do {
                try await OCR.download { fraction in progress = fraction }
                await run()
            } catch {
                busy = false
                self.error = "下载失败：\(error.localizedDescription)"
            }
        }
    }

    private func run() async {
        busy = true
        do {
            lines = try await OCR.recognize(image)
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

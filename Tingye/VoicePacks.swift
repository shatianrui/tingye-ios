import Foundation
import SwiftUI

/// 可选离线语音包（按需下载，不涨安装包）。
/// Kokoro-82M（Apache-2.0）经 sherpa-onnx 运行，音质显著优于内置 piper；
/// 发布物为 GitHub k2-fsa/sherpa-onnx tts-models 的 tar.bz2，用 vendored libarchive 解包。
enum VoicePacks {
    struct Pack: Identifiable, Sendable {
        let id: String
        let name: String
        let detail: String
        let archiveURL: URL
        let approxBytes: Int64
        let rootDirectory: String
        let defaultSpeaker: Int

        var installDir: URL {
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("tingye/voice-packs/\(id)", isDirectory: true)
        }
        var modelDir: URL { installDir.appendingPathComponent(rootDirectory, isDirectory: true) }
        var isInstalled: Bool { isComplete(at: installDir) }

        func isComplete(at directory: URL) -> Bool {
            let model = directory.appendingPathComponent(rootDirectory, isDirectory: true)
            func nonemptyFile(_ name: String) -> Bool {
                let url = model.appendingPathComponent(name)
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                return values?.isRegularFile == true && (values?.fileSize ?? 0) > 0
            }
            // 与 SherpaTTS 选择模型文件的优先级一致，不能让空的 int8 文件遮住备用模型。
            let int8 = FileManager.default.fileExists(atPath: model.appendingPathComponent("model.int8.onnx").path)
            return nonemptyFile("voices.bin") && nonemptyFile("tokens.txt")
                && nonemptyFile(int8 ? "model.int8.onnx" : "model.onnx")
        }
    }

    /// Kokoro multi-lang v1.1（int8，约 147MB）：中英日等 103 音色。
    static let kokoro = Pack(
        id: "kokoro-multi-lang-v1_1",
        name: "Kokoro · 多语高音质（可选下载）",
        detail: "约 147 MB · Apache-2.0 · 中英日等 103 音色，音质显著优于内置小雅；下载后在「说话人」里选中文音色。",
        archiveURL: URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_1.tar.bz2")!,
        approxBytes: 147_082_503,
        rootDirectory: "kokoro-int8-multi-lang-v1_1",
        defaultSpeaker: 3)

    static let catalog: [Pack] = [kokoro]

    /// 模型元数据 speaker_names 的准确顺序（id = 数组下标）。
    static let kokoroSpeakerNames: [String] = [
        "af_maple", "af_sol", "bf_vale", "zf_001", "zf_002", "zf_003", "zf_004", "zf_005", "zf_006", "zf_007",
        "zf_008", "zf_017", "zf_018", "zf_019", "zf_021", "zf_022", "zf_023", "zf_024", "zf_026", "zf_027",
        "zf_028", "zf_032", "zf_036", "zf_038", "zf_039", "zf_040", "zf_042", "zf_043", "zf_044", "zf_046",
        "zf_047", "zf_048", "zf_049", "zf_051", "zf_059", "zf_060", "zf_067", "zf_070", "zf_071", "zf_072",
        "zf_073", "zf_074", "zf_075", "zf_076", "zf_077", "zf_078", "zf_079", "zf_083", "zf_084", "zf_085",
        "zf_086", "zf_087", "zf_088", "zf_090", "zf_092", "zf_093", "zf_094", "zf_099", "zm_009", "zm_010",
        "zm_011", "zm_012", "zm_013", "zm_014", "zm_015", "zm_016", "zm_020", "zm_025", "zm_029", "zm_030",
        "zm_031", "zm_033", "zm_034", "zm_035", "zm_037", "zm_041", "zm_045", "zm_050", "zm_052", "zm_053",
        "zm_054", "zm_055", "zm_056", "zm_057", "zm_058", "zm_061", "zm_062", "zm_063", "zm_064", "zm_065",
        "zm_066", "zm_068", "zm_069", "zm_080", "zm_081", "zm_082", "zm_089", "zm_091", "zm_095", "zm_096",
        "zm_097", "zm_098", "zm_100",
    ]

    /// 中文音色（zf 女 / zm 男）供说话人选择。
    static var kokoroChineseVoices: [(id: Int, name: String)] {
        kokoroSpeakerNames.enumerated().compactMap { i, n in
            n.hasPrefix("zf_") || n.hasPrefix("zm_") ? (i, n) : nil
        }
    }

    static var installedSpecs: [OfflineSpeech.ModelSpec] {
        catalog.filter(\.isInstalled).map { pack in
            OfflineSpeech.ModelSpec(id: pack.id, name: pack.name, bundleDirectory: "",
                                    speakerID: pack.defaultSpeaker, kind: .kokoro,
                                    installedDirectory: pack.modelDir)
        }
    }

    static func remove(_ pack: Pack) throws {
        try FileManager.default.removeItem(at: pack.installDir)
        OfflineSpeech.invalidateEngine(pack.id)
    }

    /// 下载并解包；progress 为 0...1（下载阶段），解包阶段保持 1。
    static func download(_ pack: Pack, progress: @escaping @Sendable (Double) -> Void) async throws {
        let tmp = try await DownloadProgress().start(url: pack.archiveURL, progress: progress)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try install(pack, archive: tmp, to: pack.installDir)
        await MainActor.run { progress(1) }
    }

    /// 只验证本次解出的文件。临时目录与安装目录同卷，失败时旧版本仍可用。
    static func install(_ pack: Pack, archive: URL, to destination: URL) throws {
        try Task.checkCancellation()
        let fm = FileManager.default
        let stage = destination.deletingLastPathComponent()
            .appendingPathComponent(".install-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stage) }
        try LibarchiveReader.extract(url: archive, to: stage)
        guard pack.isComplete(at: stage) else {
            throw ReaderError.message("语音包解包后校验失败，请重试。")
        }
        try Task.checkCancellation()
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: stage)
        } else {
            try fm.moveItem(at: stage, to: destination)
        }
        // 同一 ID 的替换安装也必须重建原生引擎，不能继续播放旧模型。
        OfflineSpeech.invalidateEngine(pack.id)
    }
}

/// URLSession 下载进度桥。
private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<URL, Error>?
    private var onProgress: (@Sendable (Double) -> Void)?
    private var download: Result<URL, Error>?
    private let lock = NSLock()
    private weak var activeTask: URLSessionDownloadTask?

    func start(url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        onProgress = progress
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                continuation = c
                let task = session.downloadTask(with: url)
                lock.withLock { activeTask = task }
                task.resume()
                // 取消可能早于 activeTask 登记，此时取消处理器尚拿不到任务。
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: {
            let task = self.lock.withLock { self.activeTask }
            task?.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("tingye-pack-\(UUID().uuidString).tar.bz2")
        download = Result {
            if let response = downloadTask.response as? HTTPURLResponse, response.statusCode != 200 {
                throw ReaderError.message("语音包下载失败（HTTP \(response.statusCode)）。")
            }
            try FileManager.default.moveItem(at: location, to: dest)
            return dest
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // 下载文件回调之后任务仍可能失败；只在最终回调恢复一次。
        defer { continuation = nil; onProgress = nil; download = nil }
        if let error {
            if case .success(let file) = download { try? FileManager.default.removeItem(at: file) }
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume(with: download ?? .failure(URLError(.badServerResponse)))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { [onProgress] in onProgress?(fraction) }
    }
}

/// 语音包管理（听书设置 · 离线 provider 内）：下载/删除，进度可见。
struct VoicePackManager: View {
    @State private var progress: [String: Double] = [:]
    @State private var busy: Set<String> = []
    @State private var error: String?
    @State private var installedTick = 0

    var body: some View {
        DisclosureGroup("离线语音包（按需下载）") {
            ForEach(VoicePacks.catalog) { pack in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(pack.name).font(.subheadline)
                        Spacer()
                        if pack.isInstalled {
                            Button("删除", role: .destructive) {
                                try? VoicePacks.remove(pack)
                                installedTick += 1
                            }
                            .font(.caption)
                            .disabled(busy.contains(pack.id))
                        } else if busy.contains(pack.id) {
                            Text("\(Int((progress[pack.id] ?? 0) * 100))%")
                                .font(.caption).monospacedDigit().foregroundStyle(Theme.ink3)
                        } else {
                            Button("下载") { start(pack) }
                                .font(.caption)
                                .accessibilityIdentifier("voicepack.download.\(pack.id)")
                        }
                    }
                    if busy.contains(pack.id) {
                        ProgressView(value: progress[pack.id] ?? 0)
                    }
                    Text(pack.detail).font(.caption2).foregroundStyle(Theme.ink3)
                }
                .padding(.vertical, 4)
            }
            if let error {
                Text(error).font(.caption2).foregroundStyle(Theme.danger)
            }
        }
        .id(installedTick)
    }

    private func start(_ pack: VoicePacks.Pack) {
        busy.insert(pack.id)
        progress[pack.id] = 0
        error = nil
        Task {
            do {
                try await VoicePacks.download(pack) { fraction in
                    progress[pack.id] = fraction
                }
            } catch {
                self.error = "下载失败：\(error.localizedDescription)"
            }
            busy.remove(pack.id)
            installedTick += 1
        }
    }
}

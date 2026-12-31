import Foundation
import SherpaOnnx
import ReadiumZIPFoundation

/// 离线神经语音（sherpa-onnx，Apache-2.0）。
///
/// 模型来源：k2-fsa/sherpa-onnx 的 tts-models 发布物（vits-piper 中文 int8 模型，MIT/Apache 系许可，
/// 模型卡见资源目录）。内置一款中文女声模型（约 19 MB），espeak-ng-data 以 zip 形式内置，
/// 仅需 espeak 的语音包首次使用时解压到 App Support。运行时不联网。
enum OfflineSpeech {
    static let providerID = "offline"

    struct ModelSpec: Identifiable, Sendable, Equatable {
        let id: String
        let name: String
        let bundleDirectory: String   // Bundle 内目录，含 model.onnx 等
        let speakerID: Int
        var kind: SherpaTTS.ModelKind = .vits
        var installedDirectory: URL? = nil   // 按需下载的语音包目录（优先于 Bundle）

        // SherpaTTS 最终会转成 Int32；自定义序号越界不能让试听或朗读崩溃。
        // kokoro 说话人表有明确上界；vits 自定义序号按既有契约保留（单元测试固化）。
        func resolvedSpeakerID(_ voice: String) -> Int {
            guard let id = Int32(voice), id >= 0 else { return speakerID }
            if kind == .kokoro, !VoicePacks.kokoroSpeakerNames.indices.contains(Int(id)) { return speakerID }
            return Int(id)
        }
    }

    /// 内置模型：sherpa-onnx-vits-piper-zh_CN-xiao_ya-medium-int8（13MB→18.6MB onnx）
    static let bundled = ModelSpec(id: "zh-xiaoya-int8", name: "小雅 · 中文女声（内置离线模型）",
                                   bundleDirectory: "piper-zh-xiaoya", speakerID: 0)
    /// 内置 + 已安装的可选语音包（Kokoro 等）。
    static var catalog: [ModelSpec] { [bundled] + VoicePacks.installedSpecs }

    static func model(id: String) -> ModelSpec {
        catalog.first { $0.id == id } ?? bundled
    }

    // MARK: - 目录

    private static var appSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tingye", isDirectory: true)
    }

    /// espeak-ng-data 是否已解压到 App Support。
    static var espeakDataDir: URL? {
        let dest = appSupport.appendingPathComponent("espeak-ng-data", isDirectory: true)
        return FileManager.default.fileExists(atPath: dest.appendingPathComponent("phontab").path) ? dest : nil
    }

    /// 首次使用时从 Bundle 内 zip 解出 espeak-ng-data（异步，可重复调用）。
    /// 用进行中的 Task 去重：并发合成同时首次使用时不能向同一目录重复解压写坏文件；
    /// 解压到临时目录成功后再原子 rename，失败不留半截目录。
    private static let prepareLock = NSLock()
    private static var prepareTask: Task<Void, Never>?

    static func prepareEspeakData() async {
        if espeakDataDir != nil { return }
        prepareLock.lock()
        if let task = prepareTask { prepareLock.unlock(); await task.value; return }
        let task = Task {
            defer { prepareLock.lock(); prepareTask = nil; prepareLock.unlock() }
            guard let zipURL = Bundle.main.url(forResource: "espeak-ng-data", withExtension: "zip") else { return }
            let fm = FileManager.default
            try? fm.createDirectory(at: appSupport, withIntermediateDirectories: true)
            let dest = appSupport.appendingPathComponent("espeak-ng-data", isDirectory: true)
            if fm.fileExists(atPath: dest.appendingPathComponent("phontab").path) { return }
            let staging = appSupport.appendingPathComponent("espeak-ng-data.tmp-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: staging) }
            do {
                try await fm.unzipItem(at: zipURL, to: staging, skipCRC32: false,
                                       allowUncontainedSymlinks: false, progress: nil, pathEncoding: .utf8)
                let inner = staging.appendingPathComponent("espeak-ng-data")
                let source: URL
                if fm.fileExists(atPath: inner.appendingPathComponent("phontab").path) { source = inner }
                else if fm.fileExists(atPath: staging.appendingPathComponent("phontab").path) { source = staging }
                else { return }
                _ = try? fm.removeItem(at: dest)
                try fm.moveItem(at: source, to: dest)
            } catch { /* 解压失败时保留旧目录，下次调用重试 */ }
        }
        prepareTask = task
        prepareLock.unlock()
        await task.value
    }

    private static func modelDir(for spec: ModelSpec) -> URL? {
        if let installed = spec.installedDirectory { return installed }
        return Bundle.main.url(forResource: spec.bundleDirectory, withExtension: nil)
    }

    // MARK: - 引擎缓存

    private static let lock = NSLock()
    private static var engines: [String: OpaquePointer] = [:]

    private static func engine(for spec: ModelSpec) throws -> OpaquePointer {
        if let cached = engines[spec.id] { return cached }
        guard let dir = modelDir(for: spec) else {
            throw SherpaTTSError.modelMissing(spec.bundleDirectory)
        }
        // 小雅用中文词典（has_espeak=0）。传 data_dir 会切到字符级前端，
        // sherpa 遇到 zh/ch 等多字符音素会直接 exit，Swift 无法捕获。
        if spec.kind == .vits {
            for file in ["lexicon.txt", "tokens.txt"] {
                let path = dir.appendingPathComponent(file).path
                guard FileManager.default.isReadableFile(atPath: path) else { throw SherpaTTSError.modelMissing(path) }
            }
        }
        let engine = try SherpaTTS.makeEngine(.init(modelDir: dir, dataDir: spec.kind == .kokoro ? espeakDataDir : nil))
        engines[spec.id] = engine
        return engine
    }

    /// 测试观察原生引擎缓存，不暴露指针。
    static var cachedEngineCountForTesting: Int { lock.lock(); defer { lock.unlock() }; return engines.count }

    /// 删除或替换语音包后使原生引擎失效。与 generate 共用锁，绝不在推理期间销毁引擎。
    static func invalidateEngine(_ id: String) {
        lock.lock(); defer { lock.unlock() }
        guard let engine = engines.removeValue(forKey: id) else { return }
        SherpaTTS.destroy(engine: engine)
    }

    // 同一引擎可能同时收到预取、播放与试听请求，创建和推理一起串行化。
    private static func generate(_ text: String, spec: ModelSpec, sid: Int, speed: Float) throws -> GeneratedSpeech {
        lock.lock(); defer { lock.unlock() }
        return try SherpaTTS.generate(engine: engine(for: spec), text: text, speakerID: sid, speed: speed)
    }

    // MARK: - 合成

    /// 合成为 16-bit PCM mono WAV。在线程池外调用；内部会切到后台队列。
    static func synthesizeWAV(_ text: String, model: String, voice: String, speed: Float) async throws -> Data {
        let spec = Self.model(id: model.isEmpty ? bundled.id : model)
        let sid = spec.resolvedSpeakerID(voice)
        if spec.kind == .kokoro { await prepareEspeakData() }
        return try await Task.detached(priority: .userInitiated) {
            let speech = try generate(text, spec: spec, sid: sid, speed: speed)
            return wavData(samples: speech.samples, sampleRate: speech.sampleRate)
        }.value
    }

    /// float PCM → 16-bit little-endian mono WAV。
    static func wavData(samples: [Float], sampleRate: Int) -> Data {
        let count = samples.count
        let dataBytes = count * 2
        var data = Data(capacity: 44 + dataBytes)
        func u32(_ v: UInt32) { var v = v; data.append(Data(bytes: &v, count: 4)) }
        func u16(_ v: UInt16) { var v = v; data.append(Data(bytes: &v, count: 2)) }
        data.append(Data("RIFF".utf8)); u32(UInt32(36 + dataBytes)); data.append(Data("WAVE".utf8))
        data.append(Data("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        data.append(Data("data".utf8)); u32(UInt32(dataBytes))
        var block = [Int16](repeating: 0, count: 4096)
        var i = 0
        while i < count {
            let n = min(4096, count - i)
            for j in 0..<n {
                let s = max(-1.0, min(1.0, samples[i + j]))
                block[j] = Int16(s * 32767)
            }
            block.withUnsafeBufferPointer { buf in
                data.append(Data(bytes: buf.baseAddress!, count: n * 2))
            }
            i += n
        }
        return data
    }
}

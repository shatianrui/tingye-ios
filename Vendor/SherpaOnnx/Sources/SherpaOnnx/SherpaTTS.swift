//  SherpaOnnx — thin Swift wrapper over the sherpa-onnx C API (Apache-2.0).
//  Used by Tingye for fully offline neural TTS.
import Foundation
import CSherpaOnnx

public struct GeneratedSpeech: Sendable {
    public let samples: [Float]
    public let sampleRate: Int
}

public enum SherpaTTSError: Error, CustomStringConvertible, Sendable {
    case modelMissing(String)
    case engineCreateFailed
    case generateFailed
    public var description: String {
        switch self {
        case .modelMissing(let p): return "TTS 模型缺失: \(p)"
        case .engineCreateFailed: return "TTS 引擎创建失败"
        case .generateFailed: return "TTS 生成失败"
        }
    }
}

/// vits 模型目录布局: model.onnx, tokens.txt, lexicon.txt?, dict/?, rule fsts?;
/// 另共享一个 espeak-ng-data 目录（dataDir）。
public struct SherpaModelConfig: Sendable {
    public var modelDir: URL
    public var dataDir: URL?
    public var numThreads: Int32 = 2
    public init(modelDir: URL, dataDir: URL? = nil, numThreads: Int32 = 2) {
        self.modelDir = modelDir; self.dataDir = dataDir; self.numThreads = numThreads
    }
}

/// Offline neural TTS backed by sherpa-onnx vits / kokoro models.
public enum SherpaTTS {
    private static func cstr(_ path: String) -> UnsafePointer<CChar>? { UnsafePointer(strdup(path)) }

    public enum ModelKind: Sendable, Equatable { case vits, kokoro }

    /// 目录含 voices.bin 即为 kokoro 多音色模型，否则 vits（piper）。
    public static func modelKind(in dir: URL) -> ModelKind {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent("voices.bin").path) ? .kokoro : .vits
    }

    /// Create an engine for a vits/kokoro model directory. Caller must release with `destroy(engine:)`.
    public static func makeEngine(_ config: SherpaModelConfig) throws -> OpaquePointer {
        let dir = config.modelDir
        let fm = FileManager.default
        let modelFile = ["model.int8.onnx", "model.onnx"]
            .map { dir.appendingPathComponent($0) }
            .first { fm.fileExists(atPath: $0.path) }
        guard let modelFile else {
            throw SherpaTTSError.modelMissing(dir.appendingPathComponent("model.onnx").path)
        }
        var model = SherpaOnnxOfflineTtsModelConfig()
        model.num_threads = config.numThreads
        model.debug = 0
        if modelKind(in: dir) == .kokoro {
            var kokoro = SherpaOnnxOfflineTtsKokoroModelConfig()
            kokoro.model = cstr(modelFile.path)
            kokoro.voices = cstr(dir.appendingPathComponent("voices.bin").path)
            let tokens = dir.appendingPathComponent("tokens.txt")
            if fm.fileExists(atPath: tokens.path) { kokoro.tokens = cstr(tokens.path) }
            // 语音包自带 espeak-ng-data 优先，其次共享解压目录。
            let ownEspeak = dir.appendingPathComponent("espeak-ng-data")
            if fm.fileExists(atPath: ownEspeak.path) {
                kokoro.data_dir = cstr(ownEspeak.path)
            } else if let dataDir = config.dataDir, fm.fileExists(atPath: dataDir.path) {
                kokoro.data_dir = cstr(dataDir.path)
            }
            let dict = dir.appendingPathComponent("dict")
            if fm.fileExists(atPath: dict.path) { kokoro.dict_dir = cstr(dict.path) }
            let lexicons = ["lexicon-zh.txt", "lexicon-us-en.txt", "lexicon-gb-en.txt"]
                .map { dir.appendingPathComponent($0) }
                .filter { fm.fileExists(atPath: $0.path) }
            if !lexicons.isEmpty { kokoro.lexicon = cstr(lexicons.map(\.path).joined(separator: ",")) }
            kokoro.length_scale = 1.0
            model.kokoro = kokoro
        } else {
        var vits = SherpaOnnxOfflineTtsVitsModelConfig()
        vits.model = cstr(modelFile.path)
        let tokens = dir.appendingPathComponent("tokens.txt")
        if FileManager.default.fileExists(atPath: tokens.path) {
            vits.tokens = cstr(tokens.path)
        }
        let lexicon = dir.appendingPathComponent("lexicon.txt")
        if FileManager.default.fileExists(atPath: lexicon.path) {
            vits.lexicon = cstr(lexicon.path)
        }
        let dictDir = dir.appendingPathComponent("dict")
        if FileManager.default.fileExists(atPath: dictDir.path) {
            vits.dict_dir = cstr(dictDir.path)
        }
        if let dataDir = config.dataDir, FileManager.default.fileExists(atPath: dataDir.path) {
            vits.data_dir = cstr(dataDir.path)
        }
        vits.noise_scale = 0.667
        vits.noise_scale_w = 0.8
        vits.length_scale = 1.0
        model.vits = vits
        }

        var ttsConfig = SherpaOnnxOfflineTtsConfig()
        ttsConfig.model = model
        // 小雅词典会在末尾句号后追加空句；分批时空句单独推理会触发 ORT 的零长度输入异常。
        // 上层已按短句分段，VITS 一次合成当前段，Kokoro 保留分批。
        ttsConfig.max_num_sentences = modelKind(in: dir) == .vits ? Int32.max : 2
        let fsts = ["phone.fst", "number.fst", "date.fst", "rule.fst", "phone-zh.fst", "number-zh.fst", "date-zh.fst"]
            .map { dir.appendingPathComponent($0).path }
            .filter { FileManager.default.fileExists(atPath: $0) }
        if !fsts.isEmpty {
            ttsConfig.rule_fsts = cstr(fsts.joined(separator: ","))
        }
        guard let engine = TingyeCreateTts(&ttsConfig) else {
            throw SherpaTTSError.engineCreateFailed
        }
        return engine
    }

    /// Synthesize `text` to float PCM samples + sample rate.
    public static func generate(engine: OpaquePointer, text: String, speakerID: Int = 0, speed: Float = 1.0) throws -> GeneratedSpeech {
        let audio = text.withCString { cText in
            TingyeGenerateTts(engine, cText, Int32(speakerID), speed)
        }
        guard let audio else { throw SherpaTTSError.generateFailed }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        let n = Int(audio.pointee.n)
        let rate = Int(audio.pointee.sample_rate)
        guard n > 0, rate > 0, let data = audio.pointee.samples else { throw SherpaTTSError.generateFailed }
        let samples = Array(UnsafeBufferPointer(start: data, count: n))
        return GeneratedSpeech(samples: samples, sampleRate: rate)
    }

    public static func destroy(engine: OpaquePointer) {
        SherpaOnnxDestroyOfflineTts(engine)
    }
}

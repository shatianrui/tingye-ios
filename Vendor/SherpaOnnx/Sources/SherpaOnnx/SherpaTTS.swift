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

/// Offline neural TTS backed by sherpa-onnx vits models.
public enum SherpaTTS {
    private static func cstr(_ path: String) -> UnsafePointer<CChar>? { UnsafePointer(strdup(path)) }

    /// Create an engine for a vits model directory. Caller must release with `destroy(engine:)`.
    public static func makeEngine(_ config: SherpaModelConfig) throws -> OpaquePointer {
        let dir = config.modelDir
        let modelFile = dir.appendingPathComponent("model.onnx")
        guard FileManager.default.fileExists(atPath: modelFile.path) else {
            throw SherpaTTSError.modelMissing(modelFile.path)
        }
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

        var model = SherpaOnnxOfflineTtsModelConfig()
        model.vits = vits
        model.num_threads = config.numThreads
        model.debug = 0

        var ttsConfig = SherpaOnnxOfflineTtsConfig()
        ttsConfig.model = model
        ttsConfig.max_num_sentences = 2
        let fsts = ["phone.fst", "number.fst", "date.fst", "rule.fst"]
            .map { dir.appendingPathComponent($0).path }
            .filter { FileManager.default.fileExists(atPath: $0) }
        if !fsts.isEmpty {
            ttsConfig.rule_fsts = cstr(fsts.joined(separator: ","))
        }
        guard let engine = SherpaOnnxCreateOfflineTts(&ttsConfig) else {
            throw SherpaTTSError.engineCreateFailed
        }
        return engine
    }

    /// Synthesize `text` to float PCM samples + sample rate.
    public static func generate(engine: OpaquePointer, text: String, speakerID: Int = 0, speed: Float = 1.0) throws -> GeneratedSpeech {
        let audio = text.withCString { cText in
            SherpaOnnxOfflineTtsGenerate(engine, cText, Int32(speakerID), speed)
        }
        guard let audio else { throw SherpaTTSError.generateFailed }
        let n = Int(audio.pointee.n)
        let rate = Int(audio.pointee.sample_rate)
        let samples = Array(UnsafeBufferPointer(start: audio.pointee.samples, count: n))
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio)
        return GeneratedSpeech(samples: samples, sampleRate: rate)
    }

    public static func destroy(engine: OpaquePointer) {
        SherpaOnnxDestroyOfflineTts(engine)
    }
}

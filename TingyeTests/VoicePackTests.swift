import XCTest
import SherpaOnnx
@testable import Tingye

/// Kokoro 语音包：目录判定、音色表、安装态；本机有解包模型时真引擎冒烟。
final class VoicePackTests: XCTestCase {
    func testModelKindDetection() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tingye-kind-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(SherpaTTS.modelKind(in: dir), .vits)
        try Data().write(to: dir.appendingPathComponent("voices.bin"))
        XCTAssertEqual(SherpaTTS.modelKind(in: dir), .kokoro)
    }

    func testKokoroSpeakerTable() {
        XCTAssertEqual(VoicePacks.kokoroSpeakerNames.count, 103)
        XCTAssertEqual(VoicePacks.kokoroSpeakerNames[3], "zf_001")
        XCTAssertEqual(VoicePacks.kokoro.defaultSpeaker, 3)
        let zh = VoicePacks.kokoroChineseVoices
        XCTAssertEqual(zh.count, 100)
        XCTAssertEqual(zh.first?.id, 3)
        XCTAssertTrue(zh.allSatisfy { $0.name.hasPrefix("zf_") || $0.name.hasPrefix("zm_") })
    }

    func testNotInstalledByDefault() {
        XCTAssertFalse(VoicePacks.kokoro.isInstalled)
        XCTAssertTrue(VoicePacks.installedSpecs.isEmpty)
        XCTAssertEqual(OfflineSpeech.catalog.count, 1)
    }

    /// 本机 /tmp/kokoro-pack 有解包模型时验证 kokoro 引擎真合成（CI 无模型自动跳过）。
    func testKokoroEngineSmokeIfPackPresent() async throws {
        let dir = URL(fileURLWithPath: "/tmp/kokoro-pack/kokoro-int8-multi-lang-v1_1")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: dir.appendingPathComponent("voices.bin").path),
                          "本机无 Kokoro 解包模型，跳过真引擎冒烟")
        let engine = try SherpaTTS.makeEngine(.init(modelDir: dir, dataDir: nil))
        defer { SherpaTTS.destroy(engine: engine) }
        let speech = try SherpaTTS.generate(engine: engine, text: "你好，听叶。今天天气不错。", speakerID: 3, speed: 1.0)
        XCTAssertGreaterThan(speech.samples.count, 1000)
        XCTAssertEqual(speech.sampleRate, 24000)
    }

    func testBundledPiperSynthesizeWAV() async throws {
        // 已解压共享 espeak 目录的老用户也必须使用中文词典。
        await OfflineSpeech.prepareEspeakData()
        XCTAssertNotNil(OfflineSpeech.espeakDataDir)
        let wav = try await OfflineSpeech.synthesizeWAV("你好，这是听页的试听。选一种声音，让阅读慢慢继续。",
                                                    model: OfflineSpeech.bundled.id, voice: "0", speed: 1.0)
        XCTAssertEqual(wav.prefix(4), Data("RIFF".utf8))
        XCTAssertGreaterThan(wav.count, 44100)
        XCTAssertTrue(wav.dropFirst(44).contains { $0 != 0 })
    }

    func testPiperEmptyPhonemesDoNotTerminatePlayback() async throws {
        do {
            _ = try await OfflineSpeech.synthesizeWAV("。。", model: OfflineSpeech.bundled.id, voice: "0", speed: 1)
        } catch SherpaTTSError.generateFailed { /* 无可朗读文字，允许引擎拒绝 */ }
        let next = try await OfflineSpeech.synthesizeWAV("可以继续听书。", model: OfflineSpeech.bundled.id, voice: "0", speed: 1)
        XCTAssertGreaterThan(next.count, 1000)
    }
}

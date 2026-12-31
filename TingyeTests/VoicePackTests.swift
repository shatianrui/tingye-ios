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

    func testOfflineSpeakerIDsAreSafeForSherpaInt32() {
        for value in ["-1", "2147483648", String(Int.max)] {
            let chosen = VoiceOptions.sanitized(provider: "offline", model: OfflineSpeech.bundled.id, voice: value)
            XCTAssertEqual(chosen.voice, "0")
        }
        let kokoro = OfflineSpeech.ModelSpec(id: "test", name: "Kokoro", bundleDirectory: "", speakerID: 3, kind: .kokoro)
        XCTAssertEqual(kokoro.resolvedSpeakerID("0"), 0)
        XCTAssertEqual(kokoro.resolvedSpeakerID("102"), 102)
        XCTAssertEqual(kokoro.resolvedSpeakerID("103"), 3)
        XCTAssertEqual(kokoro.resolvedSpeakerID("4294967296"), 3)
    }

    #if DEBUG
    @MainActor func testSleepPresetAndDeadlineSurvivePreparingAndSwitchingBooks() throws {
        let player = SpeechPlayer()
        defer { player.stop() }
        player.setSleep(minutes: 15)
        let deadline = try XCTUnwrap(player.sleepUntil)
        for title in ["第一本", "第二本"] {
            let book = Book(title: title, format: "TXT", chapters: [Chapter(title: "正文", text: "睡前故事。")])
            player.preparePausedForUIReview(book: book, chapter: 0, position: 0)
            XCTAssertEqual(player.sleepMinutes, 15)
            XCTAssertEqual(player.sleepUntil, deadline, "换书不能延长倒计时")
            XCTAssertFalse(player.sleepAtChapterEnd)
        }
        player.setSleepAtChapterEnd(true)
        XCTAssertNil(player.sleepMinutes)
        XCTAssertNil(player.sleepUntil)
        player.setSleep(minutes: 30)
        player.stop()
        XCTAssertNil(player.sleepMinutes)
        XCTAssertNil(player.sleepUntil)
        XCTAssertFalse(player.hasActiveSleep)
    }

    @MainActor func testPausedNavigationSkipsEmptyChaptersInRequestedDirection() {
        let book = Book(title: "空章跳转", format: "TXT", chapters: [
            Chapter(title: "上", text: "第一句。第二句。"),
            Chapter(title: "插图", text: ""), Chapter(title: "空行", text: "  \n"),
            Chapter(title: "下", text: "第三句。"), Chapter(title: "封底", text: "")
        ])
        let player = SpeechPlayer()
        defer { player.stop() }
        player.preparePausedForUIReview(book: book, chapter: 3, position: 0)
        var chapters: [Int] = []
        player.onProgress = { _, chapter, _ in chapters.append(chapter) }
        player.skip(-1)
        XCTAssertEqual(player.currentText, "第二句。")
        player.skip(1)
        XCTAssertEqual(player.currentText, "第三句。")
        player.skip(1)
        XCTAssertEqual(player.chapter, 3, "书末的空章不能覆盖最后的有效进度")
        player.setSleepAtChapterEnd(true)
        player.skipChapter(-1)
        XCTAssertEqual(player.currentText, "第一句。")
        player.skipChapter(1)
        XCTAssertEqual(player.currentText, "第三句。")
        XCTAssertTrue(player.sleepAtChapterEnd)
        XCTAssertEqual(chapters, [0, 3, 3, 0, 3])
        XCTAssertFalse(player.playing)
    }

    @MainActor func testRateChangedDuringOfflineSynthesisAppliesToFirstClip() async throws {
        let defaults = UserDefaults.standard
        let keys = ["voice.provider", "voice.rate", VoiceOptions.modelKey("offline"), VoiceOptions.voiceKey("offline")]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        defaults.set("offline", forKey: "voice.provider")
        defaults.set(1.0, forKey: "voice.rate")
        defaults.set(OfflineSpeech.bundled.id, forKey: VoiceOptions.modelKey("offline"))
        defaults.set("0", forKey: VoiceOptions.voiceKey("offline"))
        let player = SpeechPlayer()
        defer { player.stop() }
        player.isBookHidden = { _ in true } // 不读取或写入磁盘音频缓存。
        let book = Book(title: "调速", format: "TXT", chapters: [Chapter(title: "正文", text: "合成期间调整语速，第一句就应该生效。")])
        player.start(book: book, chapter: 0, position: 0)
        XCTAssertTrue(player.buffering)
        player.changeRate(1.5) // 在主线程让出执行权之前，合成任务尚未回调。
        let deadline = Date().addingTimeInterval(10)
        while player.buffering, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(player.error)
        XCTAssertEqual(try XCTUnwrap(player.currentAudioRate), 1.5, accuracy: 0.001)
    }
    #endif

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
        XCTAssertEqual(OfflineSpeech.cachedEngineCountForTesting, 1)
        OfflineSpeech.invalidateEngine(OfflineSpeech.bundled.id)
        XCTAssertEqual(OfflineSpeech.cachedEngineCountForTesting, 0)
        let regenerated = try await OfflineSpeech.synthesizeWAV("重装后继续使用。",
                                                               model: OfflineSpeech.bundled.id, voice: "0", speed: 1.0)
        XCTAssertEqual(regenerated.prefix(4), Data("RIFF".utf8))
        XCTAssertEqual(OfflineSpeech.cachedEngineCountForTesting, 1)
    }

    func testPiperEmptyPhonemesDoNotTerminatePlayback() async throws {
        do {
            _ = try await OfflineSpeech.synthesizeWAV("。。", model: OfflineSpeech.bundled.id, voice: "0", speed: 1)
        } catch SherpaTTSError.generateFailed { /* 无可朗读文字，允许引擎拒绝 */ }
        let next = try await OfflineSpeech.synthesizeWAV("可以继续听书。", model: OfflineSpeech.bundled.id, voice: "0", speed: 1)
        XCTAssertGreaterThan(next.count, 1000)
    }
}

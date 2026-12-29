import XCTest
@testable import Tingye

/// 百炼 DashScope TTS：请求构造、响应解析、默认值 sanitization。不发起网络请求。
final class BailianSpeechTests: XCTestCase {
    func testMakeRequestAuthAndBody() throws {
        let req = try BailianSpeech.makeRequest(text: "你好", model: "qwen3-tts-flash", voice: "Cherry", key: "sk-test")
        XCTAssertEqual(req.url, BailianSpeech.endpoint)
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "qwen3-tts-flash")
        let input = try XCTUnwrap(body["input"] as? [String: Any])
        XCTAssertEqual(input["text"] as? String, "你好")
        XCTAssertEqual(input["voice"] as? String, "Cherry")
        XCTAssertEqual(input["language_type"] as? String, "Chinese")
    }

    func testAudioURLParsing() throws {
        let ok = Data(#"{"output":{"audio":{"url":"https://dashscope-result.oss-cn-beijing.aliyuncs.com/x.wav","expires_at":1}}}"#.utf8)
        XCTAssertEqual(try BailianSpeech.audioURL(from: ok).scheme, "https")
        let bad = Data(#"{"code":"InvalidApiKey","message":"API Key 无效"}"#.utf8)
        XCTAssertThrowsError(try BailianSpeech.audioURL(from: bad)) { error in
            XCTAssertTrue("\(error)".contains("API Key 无效"))
        }
    }

    func testSanitizedDefaultsAndForeignValues() {
        let d = VoiceOptions.sanitized(provider: "bailian", model: nil, voice: nil)
        XCTAssertEqual(d.model, "qwen3-tts-flash")
        XCTAssertEqual(d.voice, "Cherry")
        let foreign = VoiceOptions.sanitized(provider: "bailian", model: "glm-tts", voice: "tongtong")
        XCTAssertEqual(foreign.model, "qwen3-tts-flash")
        XCTAssertEqual(foreign.voice, "Cherry")
        let kept = VoiceOptions.sanitized(provider: "bailian", model: "qwen-tts", voice: "Ethan")
        XCTAssertEqual(kept.model, "qwen-tts")
        XCTAssertEqual(kept.voice, "Ethan")
    }

    /// 本机 /tmp/bailian-key.txt 有密钥时真合成冒烟（密钥不入库；CI 无文件自动跳过）。
    func testRealSynthesisIfKeyPresent() async throws {
        let keyURL = URL(fileURLWithPath: "/tmp/bailian-key.txt")
        let key = ((try? String(contentsOf: keyURL, encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        try XCTSkipUnless(key.hasPrefix("sk-"), "本机无百炼密钥，跳过真合成冒烟")
        let result = try await BailianSpeech.synthesize("你好，这是百炼语音测试。", model: "qwen3-tts-flash", voice: "Cherry", key: key)
        XCTAssertGreaterThan(result.audio.count, 1000)
        XCTAssertEqual(result.audio.prefix(4), Data("RIFF".utf8))
    }

    @MainActor func testProviderNaming() {
        XCTAssertEqual(VoiceOptions.providerName("bailian"), "阿里百炼 · DashScope")
        XCTAssertTrue(SpeechPlayer.providerLabel(for: "bailian").contains("百炼"))
    }
}

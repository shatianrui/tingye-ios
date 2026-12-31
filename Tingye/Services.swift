import Foundation
import AVFoundation
import Network
import Security
import CryptoKit
import os

enum Keychain {
    static let service = "com.shatianrui.wereader.native"
    static func data(_ key: String, service: String = service, account: Any? = nil) throws -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account ?? key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw failure(status) }
        return value as? Data
    }
    static func save(_ data: Data, key: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw failure(added) }
        } else if status != errSecSuccess { throw failure(status) }
    }
    static func remove(_ key: String) throws {
        let status = SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }
    static func failure(_ status: OSStatus) -> ReaderError { .message("系统钥匙串暂不可用（\(status)）。请解锁设备后重试。") }
}

final class RedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

/// 本机直连云语音服务商（智谱 GLM / MiniMax / Azure / ElevenLabs / Google Gemini），使用用户自己的 API Key，不经过任何听页服务端。
enum CloudSpeech {
    struct Word: Codable, Sendable { let text: String; let start: Double; let end: Double }
    struct Result: Codable, Sendable {
        let audio: Data
        let words: [Word]
        var spanStart: Double? = nil
        var spanEnd: Double? = nil
        var speechSpan: (start: Double, end: Double)? {
            guard let spanStart, let spanEnd else { return nil }
            return (spanStart, spanEnd)
        }
    }
    struct Voice: Codable, Equatable, Sendable { let value: String; let label: String }
    struct GeminiModel: Codable, Equatable, Hashable, Sendable {
        let id: String
        let displayName: String
        let isTTS: Bool
    }
    static let glmEndpoint = URL(string: "https://open.bigmodel.cn/api/paas/v4/audio/speech")!
    static let geminiAPIBase = "https://generativelanguage.googleapis.com/v1beta"
    static let geminiPresetModels: [GeminiModel] = [
        GeminiModel(id: "gemini-3.8-flash-tts", displayName: "Gemini 3.8 Flash TTS", isTTS: true),
        GeminiModel(id: "gemini-3.8-flash-lite-tts", displayName: "Gemini 3.8 Flash-Lite TTS", isTTS: true),
        GeminiModel(id: "gemini-3.1-flash-tts-preview", displayName: "Gemini 3.1 Flash TTS Preview", isTTS: true),
        GeminiModel(id: "gemini-2.5-flash-preview-tts", displayName: "Gemini 2.5 Flash TTS Preview", isTTS: true),
        GeminiModel(id: "gemini-2.5-pro-preview-tts", displayName: "Gemini 2.5 Pro TTS Preview", isTTS: true),
    ]
    private static let maxAudio = 16 * 1024 * 1024
    static let maxDiskCacheBytes = 96 * 1024 * 1024
    private static let cachePruneLock = NSLock()
    private static var cacheWritesSincePrune = 0
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45; config.timeoutIntervalForResource = 120
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: RedirectBlocker(), delegateQueue: nil)
    }()

    private static var diskCacheFolder: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = caches.appendingPathComponent("TTSAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private struct CachedMetadata: Codable, Sendable {
        let words: [Word]
        let spanStart: Double?
        let spanEnd: Double?
    }

    // 播放中写入、坏条目淘汰、重试读取按序执行；异步写不能在淘汰后把坏音频放回来。
    private static let cacheIO = DispatchQueue(label: "tingye.speech.cache", qos: .utility)
    static func enqueueCacheWrite(_ result: Result, forKey key: String) {
        cacheIO.async { storeCachedResult(result, forKey: key) }
    }
    static func removeCachedResult(forKey key: String) {
        cacheIO.async {
            guard let folder = diskCacheFolder else { return }
            for suffix in [".audio", ".meta.json", ".json"] {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(key + suffix))
            }
        }
    }
    static func cachedResult(forKey key: String) -> Result? {
        cacheIO.sync { readCachedResult(forKey: key) }
    }
    private static func readCachedResult(forKey key: String) -> Result? {
        guard let folder = diskCacheFolder else { return nil }
        let audioURL = folder.appendingPathComponent(key + ".audio")
        let metaURL = folder.appendingPathComponent(key + ".meta.json")
        if let audio = try? Data(contentsOf: audioURL), !audio.isEmpty,
           let metaData = try? Data(contentsOf: metaURL),
           let meta = try? JSONDecoder().decode(CachedMetadata.self, from: metaData) {
            let now = Date()
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: audioURL.path)
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: metaURL.path)
            return Result(audio: audio, words: meta.words, spanStart: meta.spanStart, spanEnd: meta.spanEnd)
        }
        // 向下兼容旧版单 JSON（base64 音频）缓存文件
        let legacyURL = folder.appendingPathComponent(key + ".json")
        guard let data = try? Data(contentsOf: legacyURL),
              let result = try? JSONDecoder().decode(Result.self, from: data),
              !result.audio.isEmpty else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: legacyURL.path)
        return result
    }

    static func storeCachedResult(_ result: Result, forKey key: String) {
        guard !result.audio.isEmpty, let folder = diskCacheFolder else { return }
        let audioURL = folder.appendingPathComponent(key + ".audio")
        let metaURL = folder.appendingPathComponent(key + ".meta.json")
        let meta = CachedMetadata(words: result.words, spanStart: result.spanStart, spanEnd: result.spanEnd)
        guard let metaData = try? JSONEncoder().encode(meta) else { return }
        do {
            try result.audio.write(to: audioURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try metaData.write(to: metaURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            try? FileManager.default.removeItem(at: audioURL)
            try? FileManager.default.removeItem(at: metaURL)
            return
        }
        let shouldPrune: Bool = {
            cachePruneLock.lock(); defer { cachePruneLock.unlock() }
            cacheWritesSincePrune += 1
            if cacheWritesSincePrune >= 16 {
                cacheWritesSincePrune = 0
                return true
            }
            return false
        }()
        if shouldPrune { pruneDiskCache(in: folder) }
    }

    static func clearDiskCache() {
        guard let folder = diskCacheFolder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func cacheGroupKey(for filename: String) -> String {
        if filename.hasSuffix(".meta.json") { return String(filename.dropLast(".meta.json".count)) }
        if filename.hasSuffix(".audio") { return String(filename.dropLast(".audio".count)) }
        if filename.hasSuffix(".json") { return String(filename.dropLast(".json".count)) }
        return filename
    }

    static func pruneDiskCache(in folder: URL, maxBytes: Int = maxDiskCacheBytes) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { return }
        struct CacheGroup {
            var urls: [URL]
            var size: Int
            var date: Date
        }
        var grouped: [String: CacheGroup] = [:]
        var total = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { continue }
            let size = values.fileSize ?? 0
            let date = values.contentModificationDate ?? .distantPast
            total += size
            let key = cacheGroupKey(for: url.lastPathComponent)
            if var existing = grouped[key] {
                existing.urls.append(url)
                existing.size += size
                if date > existing.date { existing.date = date }
                grouped[key] = existing
            } else {
                grouped[key] = CacheGroup(urls: [url], size: size, date: date)
            }
        }
        guard total > maxBytes else { return }
        let ordered = grouped.values.sorted { $0.date < $1.date }
        let target = maxBytes * 3 / 4
        for group in ordered {
            for url in group.urls {
                try? fm.removeItem(at: url)
            }
            total -= group.size
            if total <= target { break }
        }
    }

    static func synthesize(_ text: String, provider: String, model: String, voice: String, key: String, groupID: String) async throws -> Result {
        if provider == OfflineSpeech.providerID {
            let audio = try await OfflineSpeech.synthesizeWAV(text, model: model, voice: voice, speed: 1.0)
            return Result(audio: audio, words: [])
        }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty || provider == "custom" else { throw ReaderError.message("请先在「听书与声音」中填写自己的 \(VoiceOptions.providerName(provider)) API Key，或改用系统声音。") }
        let voice = voice.trimmingCharacters(in: .whitespacesAndNewlines), model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider == "openrouter" {
            return try await OpenRouterSpeech.synthesize(text, model: model, voice: voice, key: key)
        }
        guard !voice.isEmpty, voice.count <= 200 else { throw ReaderError.message("请选择有效音色。") }
        switch provider {
        case "glm": return try await glm(text, model: model.isEmpty ? "glm-tts" : model, voice: voice, key: key)
        case "minimax": return try await minimax(text, model: model.isEmpty ? "speech-2.8-hd" : model, voice: voice, key: key, groupID: groupID)
        case "azure": return try await azure(text, voice: voice, key: key, region: groupID)
        case "elevenlabs": return try await elevenLabs(text, model: model.isEmpty ? "eleven_multilingual_v2" : model, voice: voice, key: key)
        case "gemini": return try await gemini(text, model: model.isEmpty ? VoiceOptions.defaultModel("gemini") : model, voice: voice, key: key)
        case "bailian": return try await BailianSpeech.synthesize(text, model: model.isEmpty ? "qwen3-tts-flash" : model, voice: voice, key: key)
        case "custom": return try await openAICompatible(text, model: model.isEmpty ? "tts-1" : model, voice: voice, key: key, base: groupID)
        default: throw ReaderError.message("不支持的云语音服务商：\(provider)")
        }
    }

    // MARK: Google Gemini API（v1beta generateContent / interactions + 模型与音色发现）

    /// 规范化 Gemini 模型 ID：去掉可选的 `models/` 前缀，并校验仅含安全路径字符。
    static func geminiNormalizedModelID(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("models/") {
            value = String(value.dropFirst("models/".count))
        }
        guard value.range(of: "^[a-zA-Z0-9][a-zA-Z0-9._-]{0,119}$", options: .regularExpression) != nil else { return nil }
        return value
    }

    static func isGeminiTTSModel(id: String, displayName: String = "", description: String = "") -> Bool {
        let lowerID = id.lowercased()
        let lowerName = displayName.lowercased()
        let lowerDesc = description.lowercased()
        if lowerID.contains("transcribe") || lowerID.contains("embedding") { return false }
        return lowerID.contains("tts")
            || lowerName.contains("tts")
            || lowerName.contains("text-to-speech")
            || lowerDesc.contains("text-to-speech")
    }

    /// 30 种预置音色与 2.5 / 3.1 / 通用模型统一走 generateContent；
    /// Gemini 3.8+ TTS 使用扩展音色库或自定义音色（voice_... / voicekey_...）时走官方 v1beta/interactions。
    static func geminiUsesInteractionsAPI(model: String, voice: String) -> Bool {
        let lower = model.lowercased()
        let supportsInteractionsVoice = lower.contains("tts") && !lower.contains("2.5") && !lower.contains("3.1")
        guard supportsInteractionsVoice else { return false }
        return voice.hasPrefix("voice_") || voice.hasPrefix("voicekey_") || !GeminiVoices.prebuiltIDs.contains(voice)
    }

    static func geminiRequestBody(text: String, model: String, voice: String, useInteractions: Bool) -> [String: JSONValue] {
        if useInteractions {
            return [
                "model": .string(model),
                "input": .array([
                    .object([
                        "type": .string("user_input"),
                        "content": .array([
                            .object(["type": .string("text"), "text": .string(text)])
                        ])
                    ])
                ]),
                "response_format": .object(["type": .string("audio")]),
                "generation_config": .object([
                    "speech_config": .array([
                        .object(["voice": .string(voice)])
                    ])
                ])
            ]
        }
        return [
            "contents": .array([
                .object([
                    "role": .string("user"),
                    "parts": .array([.object(["text": .string(text)])])
                ])
            ]),
            "generationConfig": .object([
                "responseModalities": .array([.string("AUDIO")]),
                "speechConfig": .object([
                    "voiceConfig": .object([
                        "prebuiltVoiceConfig": .object([
                            "voiceName": .string(voice)
                        ])
                    ])
                ])
            ])
        ]
    }

    static func geminiAudioParameters(from mimeType: String?) -> (isPCM: Bool, sampleRate: Int, channels: Int) {
        guard let mimeType, !mimeType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (true, 24000, 1)
        }
        let lower = mimeType.lowercased()
        let parts = lower.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let base = parts.first ?? ""
        var sampleRate = 24000
        var channels = 1
        for param in parts.dropFirst() {
            let kv = param.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            if kv[0] == "rate", let parsed = Int(kv[1]), (8000...192000).contains(parsed) {
                sampleRate = parsed
            } else if kv[0] == "channels", let parsed = Int(kv[1]), (1...2).contains(parsed) {
                channels = parsed
            }
        }
        if base == "audio/wav" || base == "audio/x-wav" {
            return (false, sampleRate, channels)
        }
        let isPCM = base == "audio/l16" || base == "audio/pcm"
            || base.hasPrefix("audio/l16") || base.hasPrefix("audio/pcm")
            || lower.contains("codec=pcm")
        return (isPCM, sampleRate, channels)
    }

    /// 为 Gemini 2.5 / 3.1 等返回的无头 16-bit 小端 PCM 音频封装标准 44 字节 RIFF/WAVE 头。
    static func wrapPCMAsWav(_ pcm: Data, sampleRate: Int = 24000, channels: Int = 1, bitsPerSample: Int = 16) throws -> Data {
        guard !pcm.isEmpty, pcm.count <= maxAudio - 44,
              sampleRate > 0, sampleRate <= Int(UInt32.max), (1...2).contains(channels),
              bitsPerSample > 0, bitsPerSample <= 64, bitsPerSample % 8 == 0 else {
            throw ReaderError.message("Gemini 音频数据无效或超出大小限制。")
        }
        let blockAlign = channels * (bitsPerSample / 8)
        guard sampleRate <= Int(UInt32.max) / blockAlign else {
            throw ReaderError.message("Gemini 音频采样率无效。")
        }
        let byteRate = sampleRate * blockAlign
        let dataSize = UInt32(pcm.count)
        let riffSize = UInt32(36 + pcm.count)
        var wav = Data(capacity: 44 + pcm.count)
        func appendU16(_ value: UInt16) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }
        func appendU32(_ value: UInt32) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        appendU32(riffSize)
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        appendU32(16)
        appendU16(1)
        appendU16(UInt16(channels))
        appendU32(UInt32(sampleRate))
        appendU32(UInt32(byteRate))
        appendU16(UInt16(blockAlign))
        appendU16(UInt16(bitsPerSample))
        wav.append(contentsOf: "data".utf8)
        appendU32(dataSize)
        wav.append(pcm)
        return wav
    }

    private static func isWavContainer(_ data: Data) -> Bool {
        data.count >= 44
            && data.prefix(4) == Data("RIFF".utf8)
            && data[data.startIndex + 8..<data.startIndex + 12] == Data("WAVE".utf8)
    }

    /// 同时兼容 generateContent（candidates[].content.parts[].inlineData）与 interactions（steps[]/outputs[] audio）响应格式；
    /// 自动识别完整 WAV（Gemini 3.8 默认）与裸 PCM（Gemini 2.5 / 3.1 默认），避免重复封装 WAV 头。
    static func geminiAudioData(from body: [String: JSONValue]) throws -> Data {
        var chunks: [(data: Data, mimeType: String?)] = []
        if let candidates = body["candidates"]?.array {
            for candidate in candidates {
                guard let parts = candidate.object?["content"]?.object?["parts"]?.array else { continue }
                for part in parts {
                    guard let inline = part.object?["inlineData"]?.object ?? part.object?["inline_data"]?.object,
                          let base64 = inline["data"]?.string,
                          let decoded = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
                          !decoded.isEmpty else { continue }
                    let mime = inline["mimeType"]?.string ?? inline["mime_type"]?.string
                    chunks.append((decoded, mime))
                }
                if !chunks.isEmpty { break }
            }
        }
        if chunks.isEmpty, let steps = body["steps"]?.array {
            for step in steps where step.object?["type"]?.string == "model_output" {
                for item in step.object?["content"]?.array ?? [] where item.object?["type"]?.string == "audio" {
                    guard let base64 = item.object?["data"]?.string,
                          let decoded = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
                          !decoded.isEmpty else { continue }
                    let mime = item.object?["mime_type"]?.string ?? item.object?["mimeType"]?.string
                    chunks.append((decoded, mime))
                }
            }
        }
        if chunks.isEmpty, let outputs = body["outputs"]?.array {
            for item in outputs where item.object?["type"]?.string == "audio" {
                guard let base64 = item.object?["data"]?.string,
                      let decoded = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
                      !decoded.isEmpty else { continue }
                let mime = item.object?["mime_type"]?.string ?? item.object?["mimeType"]?.string
                chunks.append((decoded, mime))
            }
        }
        guard let first = chunks.first else {
            throw ReaderError.message("Gemini 未返回音频数据，请确认所选模型支持语音输出（如 gemini-3.8-flash-tts）。")
        }
        if isWavContainer(first.data) {
            return try normalizedWav(first.data, providerLabel: "Gemini")
        }
        let params = geminiAudioParameters(from: first.mimeType)
        var combined = Data()
        for chunk in chunks {
            guard combined.count + chunk.data.count <= maxAudio else {
                throw ReaderError.message("Gemini 语音数据过大，请缩短朗读段落。")
            }
            combined.append(chunk.data)
        }
        if params.isPCM {
            return try wrapPCMAsWav(combined, sampleRate: params.sampleRate, channels: params.channels)
        }
        return combined
    }

    static func geminiFailure(_ status: Int, data: Data, retryAfter: Double = 0) -> Error {
        let body = try? JSONDecoder().decode([String: JSONValue].self, from: data.prefix(4000))
        let errorObj = body?["error"]?.object
        let errStatus = (errorObj?["status"]?.string ?? "").uppercased()
        let message = (errorObj?["message"]?.string ?? "").lowercased()
        if status == 401 || errStatus == "UNAUTHENTICATED"
            || (status == 400 && (message.contains("api key") || message.contains("api_key_invalid"))) {
            return ReaderError.message("Gemini API Key 无效或已过期。")
        }
        if status == 403 || errStatus == "PERMISSION_DENIED" {
            return ReaderError.message("当前 Gemini API Key 没有此模型的使用权限，或所在地区暂不支持。")
        }
        if status == 404 || errStatus == "NOT_FOUND" {
            return ReaderError.message("所选 Gemini 模型不可用或已下线，请切换其他模型（如 gemini-3.8-flash-tts）。")
        }
        if status == 429 || errStatus == "RESOURCE_EXHAUSTED" {
            return APIError(status: 429, code: "TTS_RATE_LIMIT", retryAfter: max(2, retryAfter), message: "Gemini API 额度不足或请求过快，请稍后重试。")
        }
        if status == 400 && (message.contains("modalit") || message.contains("audio") || message.contains("speech") || message.contains("tts")) {
            return ReaderError.message("所选模型不支持语音输出（AUDIO），请改选支持语音合成的 Gemini 模型（如 gemini-3.8-flash-tts）。")
        }
        return failure(status, retryAfter: retryAfter)
    }

    private static func gemini(_ text: String, model: String, voice: String, key: String) async throws -> Result {
        guard let modelID = geminiNormalizedModelID(model) else {
            throw ReaderError.message("Gemini 模型 ID 无效。")
        }
        let useInteractions = geminiUsesInteractionsAPI(model: modelID, voice: voice)
        let endpointString = useInteractions
            ? "\(geminiAPIBase)/interactions"
            : "\(geminiAPIBase)/models/\(modelID):generateContent"
        guard let url = URL(string: endpointString) else {
            throw ReaderError.message("Gemini 接口地址无效。")
        }
        let payload = geminiRequestBody(text: text, model: modelID, voice: voice, useInteractions: useInteractions)
        var request = URLRequest(url: url); request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Integrity.encoder().encode(payload)
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else {
            throw geminiFailure(http.statusCode, data: data, retryAfter: retryAfter(http))
        }
        guard let body = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
            throw ReaderError.message("Gemini 返回数据异常。")
        }
        let audio = try geminiAudioData(from: body)
        return Result(audio: audio, words: [])
    }

    static func parseGeminiModels(from data: Data) -> (models: [GeminiModel], nextPageToken: String?) {
        guard let body = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { return ([], nil) }
        let items = body["models"]?.array ?? []
        var models: [GeminiModel] = []
        for item in items {
            guard let obj = item.object,
                  let rawName = obj["name"]?.string,
                  let id = geminiNormalizedModelID(rawName) else { continue }
            let methods = obj["supportedGenerationMethods"]?.array?.compactMap(\.string) ?? []
            guard methods.contains("generateContent") else { continue }
            let lower = id.lowercased()
            if lower.contains("embedding") || lower.hasPrefix("aqa") { continue }
            let rawDisplay = obj["displayName"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let displayName = rawDisplay.isEmpty ? id : rawDisplay
            let description = obj["description"]?.string ?? ""
            let isTTS = isGeminiTTSModel(id: id, displayName: displayName, description: description)
            models.append(GeminiModel(id: id, displayName: displayName, isTTS: isTTS))
        }
        let nextToken = body["nextPageToken"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (models, nextToken?.isEmpty == true ? nil : nextToken)
    }

    /// 拉取当前 API Key 在 Gemini API（v1beta/models）下支持的全部可用模型；
    /// 语音合成（TTS）模型排在前面，其余支持 generateContent 的 Gemini API 模型紧随其后。
    static func geminiModels(key: String) async throws -> [GeminiModel] {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ReaderError.message("请先填写 Google Gemini API Key。") }
        var collected: [GeminiModel] = []
        var seen = Set<String>()
        var pageToken: String? = nil
        for _ in 0..<5 {
            var components = URLComponents(string: "\(geminiAPIBase)/models")!
            var query = [URLQueryItem(name: "pageSize", value: "1000")]
            if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            components.queryItems = query
            var request = URLRequest(url: components.url!)
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            let (data, http) = try await send(request)
            guard (200..<300).contains(http.statusCode) else {
                throw geminiFailure(http.statusCode, data: data, retryAfter: retryAfter(http))
            }
            let page = parseGeminiModels(from: data)
            for model in page.models where seen.insert(model.id).inserted {
                collected.append(model)
            }
            guard let next = page.nextPageToken else { break }
            pageToken = next
        }
        let presetRank = Dictionary(uniqueKeysWithValues: geminiPresetModels.enumerated().map { ($1.id, $0) })
        let tts = collected.filter(\.isTTS).sorted { lhs, rhs in
            let lRank = presetRank[lhs.id], rRank = presetRank[rhs.id]
            switch (lRank, rRank) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.id > rhs.id
            }
        }
        let others = collected.filter { !$0.isTTS }.sorted { $0.id > $1.id }
        return tts + others
    }

    static func parseGeminiVoices(from data: Data) -> [Voice] {
        guard let body = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { return [] }
        let presetLabels = Dictionary(uniqueKeysWithValues: GeminiVoices.all.map { ($0.value, $0.label) })
        var seen = Set<String>()
        var custom: [Voice] = []
        var catalog: [Voice] = []
        for item in body["voices"]?.array ?? [] {
            guard let obj = item.object,
                  let id = obj["id"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty,
                  seen.insert(id).inserted else { continue }
            let rawName = (obj["display_name"]?.string ?? obj["displayName"]?.string ?? id).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = rawName.isEmpty ? id : rawName
            let type = (obj["type"]?.string ?? "").lowercased()
            let lang = (obj["language_code"]?.string ?? obj["languageCode"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let preset = presetLabels[id] {
                catalog.append(Voice(value: id, label: preset))
            } else if type == "prompted" || type == "replicated" {
                custom.append(Voice(value: id, label: "\(name) · 自定义"))
            } else {
                let label = lang.isEmpty ? name : "\(name) · \(lang)"
                catalog.append(Voice(value: id, label: label))
            }
        }
        var merged = custom
        var mergedIDs = Set(merged.map(\.value))
        for prebuilt in GeminiVoices.all where mergedIDs.insert(prebuilt.value).inserted {
            merged.append(prebuilt)
        }
        for voice in catalog where mergedIDs.insert(voice.value).inserted {
            merged.append(voice)
        }
        return merged
    }

    /// 拉取 Gemini Voices API（v1beta/voices）中的账号自定义音色与扩展音色库。
    static func geminiVoices(key: String) async throws -> [Voice] {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ReaderError.message("请先填写 Google Gemini API Key。") }
        var components = URLComponents(string: "\(geminiAPIBase)/voices")!
        components.queryItems = [URLQueryItem(name: "page_size", value: "200")]
        var request = URLRequest(url: components.url!)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else {
            throw geminiFailure(http.statusCode, data: data, retryAfter: retryAfter(http))
        }
        return parseGeminiVoices(from: data)
    }

    // MARK: 自定义 TTS（OpenAI 兼容 /audio/speech）

    /// 规范化服务地址：接受 `…/v1`、`…/v1/` 或完整的 `…/audio/speech`；只允许 https，或局域网 / 本机的 http，且不允许 URL 内嵌账号密码。
    static func customSpeechEndpoint(_ base: String) -> URL? {
        var text = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty else { return nil }
        if !text.hasSuffix("/audio/speech") { text += "/audio/speech" }
        guard let url = URL(string: text),
              url.user == nil, url.password == nil,
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else { return nil }
        if scheme == "https" { return url }
        guard scheme == "http" else { return nil }
        let local = host == "localhost" || host.hasSuffix(".local") || host == "::1" || isPrivateIPv4(host)
        return local ? url : nil
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        guard let addr = IPv4Address(host) else { return false }
        let b = [UInt8](addr.rawValue)
        guard b.count == 4 else { return false }
        if b[0] == 127 || b[0] == 10 { return true }
        if b[0] == 192 && b[1] == 168 { return true }
        if b[0] == 172 && (16...31).contains(b[1]) { return true }
        return false
    }

    private static func openAICompatible(_ text: String, model: String, voice: String, key: String, base: String) async throws -> Result {
        guard let endpoint = customSpeechEndpoint(base) else {
            throw ReaderError.message("自定义 TTS 地址无效：请填写 https 地址，或局域网 / 本机的 http 地址。")
        }
        let body: [String: JSONValue] = ["model": .string(model), "input": .string(text), "voice": .string(voice), "response_format": .string("mp3")]
        var request = URLRequest(url: endpoint); request.httpMethod = "POST"
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Integrity.encoder().encode(body)
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw failure(http) }
        let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        guard !data.isEmpty, !type.contains("json"), !type.hasPrefix("text/") else {
            throw ReaderError.message("自定义 TTS 没有返回音频，请检查模型与音色名。")
        }
        return Result(audio: type.contains("wav") ? try normalizedWav(data) : data, words: [])
    }

    // MARK: Microsoft Azure Speech（REST + SSML，MP3）

    private static func xmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func azure(_ text: String, voice: String, key: String, region: String) async throws -> Result {
        let region = region.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !region.isEmpty, region.range(of: "^[a-z0-9]{2,30}$", options: .regularExpression) != nil else {
            throw ReaderError.message("请填写 Azure 语音资源的区域，例如 eastasia、southeastasia、eastus。")
        }
        guard let url = URL(string: "https://\(region).tts.speech.microsoft.com/cognitiveservices/v1") else { throw ReaderError.message("Azure 区域格式不正确。") }
        let escaped = xmlEscape(text)
        let safeVoice = xmlEscape(voice)
        let language = xmlEscape(voice.split(separator: "-").prefix(2).joined(separator: "-"))
        let ssml = "<speak version='1.0' xml:lang='\(language)'><voice name='\(safeVoice)'>\(escaped)</voice></speak>"
        var request = URLRequest(url: url); request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        request.setValue("application/ssml+xml", forHTTPHeaderField: "Content-Type")
        request.setValue("audio-24khz-48kbitrate-mono-mp3", forHTTPHeaderField: "X-Microsoft-OutputFormat")
        request.setValue("Tingye", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(ssml.utf8)
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw failure(http) }
        guard !data.isEmpty else { throw ReaderError.message("Azure 语音没有返回音频。") }
        return Result(audio: data, words: [])
    }

    // MARK: ElevenLabs（带逐字时间戳）

    private static func elevenLabs(_ text: String, model: String, voice: String, key: String) async throws -> Result {
        guard let id = voice.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(id)/with-timestamps?output_format=mp3_44100_128") else { throw ReaderError.message("ElevenLabs 音色 ID 无效。") }
        var request = URLRequest(url: url); request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Integrity.encoder().encode(["text": JSONValue.string(text), "model_id": .string(model)])
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw failure(http) }
        let body = try JSONDecoder().decode([String: JSONValue].self, from: data)
        guard let base64 = body["audio_base64"]?.string, let audio = Data(base64Encoded: base64), !audio.isEmpty else { throw ReaderError.message("ElevenLabs 没有返回音频。") }
        var words: [Word] = []
        if let alignment = body["alignment"]?.object, let chars = alignment["characters"]?.array,
           let starts = alignment["character_start_times_seconds"]?.array, let ends = alignment["character_end_times_seconds"]?.array {
            for (i, item) in chars.enumerated() where i < starts.count && i < ends.count {
                guard let c = item.string, !c.trimmingCharacters(in: .whitespaces).isEmpty,
                      case .number(let start) = starts[i], case .number(let end) = ends[i] else { continue }
                words.append(Word(text: c, start: start, end: end))
            }
        }
        return Result(audio: audio, words: words)
    }

    static func elevenLabsVoices(key: String) async throws -> [Voice] {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ReaderError.message("请先填写 ElevenLabs API Key。") }
        var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/voices")!)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw failure(http) }
        let body = try JSONDecoder().decode([String: JSONValue].self, from: data)
        return (body["voices"]?.array ?? []).compactMap { item in
            guard let object = item.object, let id = object["voice_id"]?.string else { return nil }
            return Voice(value: id, label: object["name"]?.string ?? id)
        }
    }

    static func minimaxVoices(key: String, groupID: String) async throws -> [Voice] {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ReaderError.message("请先填写 MiniMax API Key。") }
        let result = try await minimaxRequest("/v1/get_voice", body: ["voice_type": .string("all")], key: key, groupID: groupID)
        var seen = Set<String>(), voices: [Voice] = []
        for group in ["system_voice", "voice_cloning", "voice_generation"] {
            for item in result[group]?.array ?? [] {
                guard let object = item.object, let id = object["voice_id"]?.string, !id.isEmpty, seen.insert(id).inserted else { continue }
                let label = object["voice_name"]?.string ?? object["description"]?.array?.first?.string ?? id
                voices.append(Voice(value: id, label: label.isEmpty ? id : label))
            }
        }
        return voices
    }

    private static func glm(_ text: String, model: String, voice: String, key: String) async throws -> Result {
        // watermark_enabled=false 仅在账户允许时生效，否则 GLM 会在每句加入水印音。
        let body: [String: JSONValue] = ["model": .string(model), "voice": .string(voice), "input": .string(text), "response_format": .string("wav"), "speed": .number(1), "volume": .number(1), "watermark_enabled": .bool(false)]
        var request = URLRequest(url: glmEndpoint); request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Integrity.encoder().encode(body)
        let (data, http) = try await send(request)
        let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        guard (200..<300).contains(http.statusCode) else { throw glmFailure(http.statusCode, data: data, retryAfter: retryAfter(http)) }
        guard !type.contains("json"), !type.hasPrefix("text/") else {
            throw ReaderError.message("语音服务未返回音频，请检查账户额度和音色。")
        }
        return Result(audio: try normalizedWav(data), words: [])
    }

    private static func minimax(_ text: String, model: String, voice: String, key: String, groupID: String) async throws -> Result {
        let body: [String: JSONValue] = [
            "model": .string(model), "text": .string(text), "stream": .bool(false), "output_format": .string("hex"),
            "subtitle_enable": .bool(true), "subtitle_type": .string("word"), "language_boost": .string("auto"),
            "voice_setting": .object(["voice_id": .string(voice), "speed": .number(1), "vol": .number(1), "pitch": .number(0)]),
            "audio_setting": .object(["format": .string("mp3"), "sample_rate": .number(32000), "bitrate": .number(128000), "channel": .number(1)]),
        ]
        let result = try await minimaxRequest("/v1/t2a_v2", body: body, key: key, groupID: groupID)
        let payload = result["data"]?.object
        guard let hex = payload?["audio"]?.string, !hex.isEmpty, hex.utf8.count <= maxAudio * 2, hex.utf8.count % 2 == 0,
              let bytes = decodeHex(hex) else { throw ReaderError.message("MiniMax 未返回有效音频。") }
        var words: [Word] = []
        if let subtitles = payload?["subtitles"]?.array { words = minimaxWords(subtitles) }
        else if let file = payload?["subtitle_file"]?.string { words = (try? await subtitleWords(file)) ?? [] }
        return Result(audio: bytes, words: words)
    }

    /// 十六进制音频解码：按字节查表，避免每个字节创建一个 String（长句音频有数十万个字符，原实现解码就要数百毫秒）。
    static func decodeHex(_ hex: String) -> Data? {
        guard hex.utf8.count % 2 == 0 else { return nil }
        func nibble(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 97...102: return c - 87
            case 65...70: return c - 55
            default: return nil
            }
        }
        var output = Data(count: hex.utf8.count / 2)
        let ok: Bool = output.withUnsafeMutableBytes { raw in
            guard let out = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            var i = 0, high: UInt8 = 0, first = true
            for c in hex.utf8 {
                guard let v = nibble(c) else { return false }
                if first { high = v } else { out[i] = high << 4 | v; i += 1 }
                first.toggle()
            }
            return true
        }
        return ok ? output : nil
    }

    /// MiniMax 国内站：开放平台与 Token Plan（`sk-cp-` 开头的密钥）的官方域名为 api.minimax.cn；
    /// 旧域名 api.minimaxi.com 仍保留为备用。成功过的域名会被记住，之后直接使用。
    static let minimaxOrigins = [URL(string: "https://api.minimax.cn")!, URL(string: "https://api.minimaxi.com")!]
    private static let preferredOrigin = OSAllocatedUnfairLock<URL?>(initialState: nil)
    private struct MiniMaxAuthFailure: Error {}

    private static func minimaxRequest(_ path: String, body: [String: JSONValue], key: String, groupID: String) async throws -> [String: JSONValue] {
        let group = groupID.trimmingCharacters(in: .whitespacesAndNewlines)
        var origins = minimaxOrigins
        if let preferred = preferredOrigin.withLock({ $0 }), let index = origins.firstIndex(of: preferred) { origins.insert(origins.remove(at: index), at: 0) }
        // Token Plan 密钥不属于任何 Group：填了 Group ID 反而可能鉴权失败，失败时去掉 Group ID 再试一次。
        let groups = group.isEmpty || key.hasPrefix("sk-cp-") ? [""] : [group, ""]
        var lastError: Error?
        for origin in origins {
            for candidate in groups {
                do {
                    let result = try await minimaxRequest(origin: origin, path: path, body: body, key: key, groupID: candidate)
                    preferredOrigin.withLock { $0 = origin }
                    return result
                } catch let failure as MiniMaxAuthFailure {
                    lastError = failure; continue
                } catch let network as URLError where [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .cannotLoadFromNetwork].contains(network.code) {
                    lastError = network; break
                }
            }
        }
        if lastError is MiniMaxAuthFailure {
            let hint = key.hasPrefix("sk-cp-") ? "请确认 Token Plan 套餐仍在有效期内且包含语音额度。" : "国内版 Token Plan 请直接填写 sk-cp- 开头的密钥，无需 Group ID。"
            throw ReaderError.message("MiniMax 密钥无效。\(hint)")
        }
        throw lastError ?? ReaderError.message("无法连接 MiniMax 语音服务，请检查网络。")
    }

    private static func minimaxRequest(origin: URL, path: String, body: [String: JSONValue], key: String, groupID: String) async throws -> [String: JSONValue] {
        var components = URLComponents(url: origin.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !groupID.isEmpty { components.queryItems = [URLQueryItem(name: "GroupId", value: groupID)] }
        var request = URLRequest(url: components.url!); request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Integrity.encoder().encode(body)
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw failure(http) }
        guard let result = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { throw ReaderError.message("MiniMax 返回数据异常。") }
        if let base = result["base_resp"]?.object, let code = base["status_code"]?.int, code != 0 {
            switch code {
            case 1002, 1039: throw APIError(status: 429, code: "TTS_RATE_LIMIT", retryAfter: 2, message: "MiniMax 请求过快，请稍后重试")
            case 1008: throw ReaderError.message("MiniMax 语音额度不足，请检查账户余额或 Token Plan 用量")
            case 1004, 2049: throw MiniMaxAuthFailure()
            case 2013: throw ReaderError.message("MiniMax 参数异常，请检查模型与音色。")
            default: throw ReaderError.message("MiniMax 语音服务返回错误（\(code)），请检查密钥、语音权限与额度。")
            }
        }
        return result
    }

    static func minimaxWords(_ segments: [JSONValue]) -> [Word] {
        var words: [Word] = []
        for segment in segments {
            var previous: (Int, Int, String)?
            for raw in segment.object?["timestamped_words"]?.array ?? [] {
                guard let item = raw.object, let text = item["word"]?.string, text.count < 300,
                      case .number(let begin) = item["time_begin"], case .number(let end) = item["time_end"],
                      begin.isFinite, end.isFinite, begin >= 0, end > begin else { continue }
                let span = (item["word_begin"]?.int ?? -1, item["word_end"]?.int ?? -1, text)
                if let previous, span.0 >= 0, previous == span, let last = words.popLast() {
                    words.append(Word(text: last.text, start: last.start, end: max(last.end, end / 1000)))
                } else { words.append(Word(text: text, start: begin / 1000, end: end / 1000)) }
                previous = span
                if words.count > 4000 { return [] }
            }
        }
        return words
    }

    private static func subtitleWords(_ address: String) async throws -> [Word] {
        // 只访问 MiniMax 自有的字幕存储，且不携带密钥。
        guard let url = URL(string: address), url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host, host.range(of: #"^[a-z0-9-]+\.oss-(cn|accelerate)[a-z0-9-]*\.aliyuncs\.com$"#, options: .regularExpression) != nil else { return [] }
        var request = URLRequest(url: url); request.timeoutInterval = 4
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode), data.count <= 512_000 else { return [] }
        return minimaxWords((try? JSONDecoder().decode([JSONValue].self, from: data)) ?? [])
    }

    static func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ReaderError.message("语音服务响应无效。") }
        if (300..<400).contains(http.statusCode) { throw ReaderError.message("语音服务地址发生跳转，已拦截以保护密钥。") }
        guard data.count <= maxAudio * 2 + 1024 * 1024 else { throw ReaderError.message("语音数据过大，请缩短朗读段落。") }
        return (data, http)
    }

    /// 智谱把业务错误放在 error.code（字符串）里，HTTP 一律 429/400 等：1113 是余额/资源包问题，重试无用，需单独说明。
    static func glmFailure(_ status: Int, data: Data, retryAfter: Double = 0) -> Error {
        if status == 401 { return failure(status) }
        let body = try? JSONDecoder().decode([String: JSONValue].self, from: data.prefix(4000))
        let raw = body?["error"]?.object?["code"] ?? body?["code"]
        let code: String? = switch raw { case .string(let v): v; case .number(let v): Int(exactly: v).map { String($0) }; default: nil }
        switch code {
        case "1113":
            return ReaderError.message("智谱账户没有可用于 glm-tts 的余额或资源包。GLM Coding Plan、文本模型资源包和部分赠送额度不能用于语音合成，请在智谱控制台确认该密钥所属账户有现金余额或语音资源包。")
        case "1112", "1121":
            return ReaderError.message("智谱账户状态异常（已被锁定或停用），请登录智谱控制台查看。")
        case "1302", "1303", "1305":
            return APIError(status: 429, code: "TTS_RATE_LIMIT", retryAfter: max(2, retryAfter), message: "智谱语音请求过快，请稍后重试。")
        default:
            return failure(status, retryAfter: retryAfter)
        }
    }

    private static func retryAfter(_ response: HTTPURLResponse) -> Double {
        guard let value = response.value(forHTTPHeaderField: "Retry-After") else { return 0 }
        if let seconds = Double(value), seconds.isFinite { return max(0, seconds) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return max(0, format.date(from: value)?.timeIntervalSinceNow ?? 0)
    }
    static func failure(_ response: HTTPURLResponse) -> APIError {
        failure(response.statusCode, retryAfter: retryAfter(response))
    }
    // 不直接展示响应正文：部分服务会在错误信息中回显凭证。
    static func failure(_ status: Int, retryAfter: Double = 0) -> APIError {
        let message: String
        switch status {
        case 401: message = "语音密钥无效或已过期。"
        case 402: message = "语音服务余额不足，请充值后重试。"
        case 403: message = "当前密钥没有此语音模型的使用权限。"
        case 429: message = "语音服务额度不足或请求过快，请稍后重试。"
        case 500...599: message = "语音服务暂不可用（\(status)），请稍后重试。"
        default: message = "语音服务返回 \(status)，请检查模型权限和音色。"
        }
        return APIError(status: status, code: status == 429 ? "TTS_RATE_LIMIT" : nil,
                        retryAfter: status == 429 ? max(2, retryAfter) : retryAfter, message: message)
    }

    /// 合成 POST 可能计费：只重试明确限流、服务不可用，或服务端要求稍后重试的临时错误。
    /// 超时、断线和无明确指示的网关错误无法判断是否已扣费，留给用户决定。
    static func withSynthesisRetry(_ operation: () async throws -> Result) async throws -> Result {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do { return try await operation() }
            catch let error as APIError {
                let transient = error.status == 503 || ([500, 502, 504].contains(error.status) && error.retryAfter > 0)
                let limited = error.status == 429 && error.retryAfter > 0
                guard error.retryAfter <= 120, (limited && attempt < 2) || (transient && attempt == 0) else { throw error }
                attempt += 1
                try await Task.sleep(for: .seconds(max(0.5, error.retryAfter) * Double(attempt)))
            }
        }
    }

    /// 句子是否含有实际可发声的文字（汉字、字母、数字等）：纯分割线、省略号、闭合引号等不应发往云端合成。
    static func hasSpeakableText(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            !CharacterSet.whitespacesAndNewlines.contains($0)
                && !CharacterSet.punctuationCharacters.contains($0)
                && !CharacterSet.symbols.contains($0)
                && !CharacterSet.controlCharacters.contains($0)
        }
    }

    /// GLM 不返回逐字时间戳：把字数按权重均分到实际发声区间，用于朗读时逐字跟随翻页。
    static func estimatedWords(_ text: String, from start: Double, to end: Double) -> [Word] {
        guard end > start, start >= 0 else { return [] }
        let pauses = CharacterSet(charactersIn: "，,、；;：:。！？.!?…—")
        var units: [(String, Double)] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byComposedCharacterSequences) { value, _, _, _ in
            guard let value, let scalar = value.unicodeScalars.first, !CharacterSet.whitespacesAndNewlines.contains(scalar) else { return }
            if pauses.contains(scalar) { units.append((value, 0.6)) }
            else if CharacterSet.punctuationCharacters.contains(scalar) || CharacterSet.symbols.contains(scalar) { units.append((value, 0)) }
            else { units.append((value, scalar.isASCII ? 0.5 : 1)) }
        }
        let total = units.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return [] }
        var words: [Word] = [], cursor = start
        for (value, weight) in units {
            let next = min(end, cursor + (end - start) * weight / total)
            if weight > 0 { words.append(Word(text: value, start: cursor, end: next)) }
            cursor = next
        }
        return words
    }

    /// 任意格式音频的实际发声区间：WAV 直接解析，MP3 等先解码为 PCM 再按电平判断。
    /// MiniMax 每句 MP3 首尾都带有静音（加上编码器延迟），逐句拼接时会形成明显的句间空白。
    static func speechSpan(audio source: Data) -> (start: Double, end: Double)? {
        if let span = speechSpan(wav: source) { return span }
        // AudioFile 按扩展名选择解析器：MiniMax 返回 MP3，ElevenLabs 等可能是 MP4 容器。
        let isMP4 = source.count > 8 && source[source.startIndex + 4..<source.startIndex + 8] == Data("ftyp".utf8)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tts-span-\(UUID().uuidString).\(isMP4 ? "m4a" : "mp3")")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? source.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat, rate = format.sampleRate
        guard rate > 0, file.length > 0, file.length < Int64(rate * 600),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let channels = buffer.floatChannelData else { return nil }
        let frames = Int(buffer.frameLength), window = max(1, Int(rate) / 100)
        guard frames > window else { return nil }
        var levels: [Float] = []
        levels.reserveCapacity(frames / window + 1)
        var frame = 0
        while frame < frames {
            var peak: Float = 0
            for channel in 0..<Int(format.channelCount) {
                let samples = channels[channel]
                for f in frame..<min(frames, frame + window) { peak = max(peak, abs(samples[f])) }
            }
            levels.append(peak); frame += window
        }
        let loudest = levels.max() ?? 0
        guard loudest > 0 else { return nil }
        // 与 WAV 分支同样的阈值：约 -26 dB 相对峰值，且不低于 16 位 PCM 的 300。
        let threshold = max(300 / 32768, loudest / 20)
        guard let first = levels.firstIndex(where: { $0 >= threshold }), let last = levels.lastIndex(where: { $0 >= threshold }) else { return nil }
        let seconds = Double(window) / rate, duration = Double(frames) / rate
        return (Double(first) * seconds, min(duration, Double(last + 1) * seconds))
    }

    /// 句末保留的停顿（秒，按音频原速）：去掉合成音频自带的静音后，按标点补回自然的句间节奏。
    static func trailingPause(after text: String) -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "”’」』\"'）)")))
        guard let last = trimmed.unicodeScalars.last else { return 0.3 }
        if "。！？.!?…".unicodeScalars.contains(last) { return 0.28 }
        if "，,、；;：:—".unicodeScalars.contains(last) { return 0.14 }
        // 无标点的行（标题、诗句、列表项）通常是独立一行，停顿稍长。
        return 0.36
    }

    /// 16 位 PCM WAV 中实际发声的起止秒数（去掉首尾静音）；无法解析时返回 nil。
    static func speechSpan(wav source: Data) -> (start: Double, end: Double)? {
        let bytes = [UInt8](source)
        guard bytes.count >= 44, bytes[0..<4] == Array("RIFF".utf8)[...], bytes[8..<12] == Array("WAVE".utf8)[...] else { return nil }
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        var p = 12, channels = 0, rate = 0, bits = 0, format = 0, data: Range<Int>?
        while p + 8 <= bytes.count {
            let rawSize = u32(p + 4), body = p + 8
            let id = String(decoding: bytes[p..<p + 4], as: UTF8.self)
            let size = (id == "data" && rawSize == 0xFFFF_FFFF) ? (bytes.count - body) : rawSize
            guard size >= 0, body + size <= bytes.count else { break }
            if id == "fmt ", size >= 16 { format = u16(body); channels = u16(body + 2); rate = u32(body + 4); bits = u16(body + 14) }
            else if id == "data" { data = body..<body + size }
            let next = body + size
            p = next == bytes.count ? next : next + size % 2
        }
        guard let data, format == 1 || format == 0xFFFE, bits == 16, channels > 0, rate > 0 else { return nil }
        let frameBytes = 2 * channels, frames = data.count / frameBytes
        let window = max(1, rate / 100)
        guard frames > window else { return nil }
        var levels: [Int] = []
        levels.reserveCapacity(frames / window + 1)
        var frame = 0
        while frame < frames {
            var peak = 0
            for f in frame..<min(frames, frame + window) {
                let i = data.lowerBound + f * frameBytes
                peak = max(peak, abs(Int(Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8))))
            }
            levels.append(peak); frame += window
        }
        let loudest = levels.max() ?? 0
        guard loudest > 0 else { return nil }
        let threshold = max(300, loudest / 20)
        guard let first = levels.firstIndex(where: { $0 >= threshold }), let last = levels.lastIndex(where: { $0 >= threshold }) else { return nil }
        let seconds = Double(window) / Double(rate), duration = Double(frames) / Double(rate)
        return (Double(first) * seconds, min(duration, Double(last + 1) * seconds))
    }

    /// 部分 GLM 返回的 WAV 中 RIFF 长度少报 4 字节，或流式网关写 0xFFFFFFFF 占位长度；在各 chunk 完整时修正头部长度字段。
    static func normalizedWav(_ source: Data, providerLabel: String = "GLM") throws -> Data {
        let invalid = ReaderError.message("\(providerLabel) 音频文件不完整或格式异常，请重试。")
        let bytes = [UInt8](source)
        guard bytes.count >= 44, bytes.count <= maxAudio, bytes[0..<4] == Array("RIFF".utf8)[...], bytes[8..<12] == Array("WAVE".utf8)[...] else { throw invalid }
        func u32(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]) << 16 | Int(bytes[i + 3]) << 24 }
        var p = 12, hasData = false, dataLengthFix: (offset: Int, length: UInt32)?
        while p + 8 <= bytes.count {
            let rawSize = u32(p + 4), body = p + 8
            let isData = bytes[p..<p + 4] == Array("data".utf8)[...]
            let size: Int
            if isData && rawSize == 0xFFFF_FFFF {
                size = bytes.count - body
                dataLengthFix = (p + 4, UInt32(size).littleEndian)
            } else {
                size = rawSize
            }
            guard size >= 0, body + size <= bytes.count else { throw invalid }
            if isData { hasData = size > 0 }
            let next = body + size
            let padded = next == bytes.count ? next : next + size % 2
            guard padded <= bytes.count else { throw invalid }
            p = padded
        }
        guard p == bytes.count, hasData else { throw invalid }
        let riffMatches = u32(4) == bytes.count - 8
        if riffMatches && dataLengthFix == nil { return source }
        var repaired = source
        if !riffMatches {
            var length = UInt32(bytes.count - 8).littleEndian
            withUnsafeBytes(of: &length) { repaired.replaceSubrange(4..<8, with: $0) }
        }
        if var fix = dataLengthFix {
            withUnsafeBytes(of: &fix.length) { repaired.replaceSubrange(fix.offset..<fix.offset + 4, with: $0) }
        }
        return repaired
    }
}

private struct PublicationWriteJournal: Codable {
    let id: String
    let previous: [String: Bool]
}

final class PreparedPublicationWrite: @unchecked Sendable {
    let book: Book
    let directory: URL
    var journalOwnsDirectory = false
    init(book: Book, directory: URL) { self.book = book; self.directory = directory }
    deinit { if !journalOwnsDirectory { try? FileManager.default.removeItem(at: directory) } }
}

struct PreparedCatalogWrite: Sendable {
    fileprivate let data: Data
    fileprivate let isEmpty: Bool
}

struct LibraryDisk: Sendable {
    static var defaultBaseDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    static var defaultLibraryContainer: URL {
        defaultBaseDirectory.appendingPathComponent("TingyeNative", isDirectory: true)
    }
    static var legacyDocumentsLibraryContainer: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TingyeNative", isDirectory: true)
    }

    /// Only ENOENT means absent. A locked directory or a file in place of a directory
    /// must not be interpreted as an empty library. Do not follow owner symlinks.
    static func exists(_ url: URL, directory: Bool = false) throws -> Bool {
        let attributes: [FileAttributeKey: Any]
        do { attributes = try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return false }
        let type = attributes[.type] as? FileAttributeType
        guard type == (directory ? .typeDirectory : .typeRegular) else { throw ReaderError.message("书库文件类型异常，已停止操作。") }
        return true
    }

    /// Names are not proof of ownership: even restore-* may be a real account.
    /// Resume a partial migration by moving only items with no destination.
    @discardableResult
    static func migrateLegacyContainerIfNeeded(from legacyParent: URL, to targetParent: URL) throws -> Bool {
        let fm = FileManager.default
        guard try exists(legacyParent, directory: true) else { return false }
        try fm.createDirectory(at: targetParent.deletingLastPathComponent(), withIntermediateDirectories: true)
        if try !exists(targetParent, directory: true) {
            try fm.moveItem(at: legacyParent, to: targetParent)
            return true
        }
        var moved = false
        for child in try fm.contentsOfDirectory(at: legacyParent, includingPropertiesForKeys: nil) {
            let destination = targetParent.appendingPathComponent(child.lastPathComponent)
            guard !fm.fileExists(atPath: destination.path) else { continue }
            try fm.moveItem(at: child, to: destination)
            moved = true
        }
        return moved
    }

    let root: URL
    let migrationWarning: String?

    /// PDF / 漫画原件使用书库内相对路径；阅读器直接读取文件，兼容读取和备份才重建 Base64。
    struct OriginalFile: Codable, Equatable, Sendable { var relativePath: String; var sha256: String; var mime: String }
    struct OriginalManifest: Codable, Equatable, Sendable { var version: Int; var pdf: OriginalFile?; var resources: [String: OriginalFile] }
    private static let originalManifestField = "originalFiles"
    private static let originalMarker = "tingye-file:"
    private static func originalManifest(in book: Book) throws -> OriginalManifest? {
        guard let raw = book.fields[originalManifestField] else { return nil }
        return try JSONDecoder().decode(OriginalManifest.self, from: Integrity.encoder().encode(raw))
    }
    private static func setOriginalManifest(_ manifest: OriginalManifest, on book: inout Book) throws {
        book.fields[originalManifestField] = try JSONDecoder().decode(JSONValue.self, from: Integrity.encoder().encode(manifest))
    }
    private static func pdfPath(_ id: String) -> String { "Publications/\(id)/original.pdf" }
    private static func resourcePath(_ id: String, _ key: String, _ mime: String) throws -> String {
        let extensions = ["image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp", "image/heic": "heic"]
        guard Book.validID(key), let ext = extensions[mime] else { throw ReaderError.message("漫画页面资源标识无效。") }
        return "Publications/\(id)/pages/\(key).\(ext)"
    }
    private static func decodeOriginal(_ raw: String) throws -> (data: Data, mime: String) {
        guard raw.hasPrefix("data:"), let comma = raw.firstIndex(of: ","),
              let mime = raw.dropFirst(5).split(separator: ";").first,
              let data = Data(base64Encoded: String(raw[raw.index(after: comma)...]), options: .ignoreUnknownCharacters) else {
            throw ReaderError.message("原书资源无法解码。")
        }
        return (data, String(mime))
    }
    init(owner: String, base: URL? = nil) throws {
        guard Book.validID(owner) else { throw ReaderError.message("账号标识无效。") }
        let fm = FileManager.default
        let container = (base ?? Self.defaultBaseDirectory).appendingPathComponent("TingyeNative", isDirectory: true)
        root = container.appendingPathComponent(owner, isDirectory: true)
        var warning: String?
        if base == nil {
            let legacy = Self.legacyDocumentsLibraryContainer
            do {
                try Self.migrateLegacyContainerIfNeeded(from: legacy, to: container)
                if try Self.exists(legacy.appendingPathComponent(owner), directory: true) {
                    warning = "新旧书库同名，已保留两份。当前使用内部书库，请核对「文件」中的旧书库，旧文件仍可公开访问。"
                    guard try Self.exists(root.appendingPathComponent("catalog.json")) else {
                        throw ReaderError.message("内部目录也存在但缺少书架目录，请先核对两份书库。")
                    }
                }
            } catch {
                throw ReaderError.message("书库未能安全迁移，旧文件可能仍在「文件」中。请核对空间和新旧书库，在「空间整理」重试。" + error.localizedDescription)
            }
        }
        migrationWarning = warning
        let rollback = root.appendingPathExtension("restore-backup")
        if try !Self.exists(root, directory: true), try Self.exists(rollback, directory: true) {
            try fm.moveItem(at: rollback, to: root)
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let books = root.appendingPathComponent("Books")
        if try !Self.exists(books, directory: true) { try fm.createDirectory(at: books, withIntermediateDirectories: false) }
        try Self.recoverPublications(root: root)
    }
    func file(_ id: String) throws -> URL {
        guard Book.validID(id) else { throw ReaderError.message("书籍标识无效。") }
        return root.appendingPathComponent("Books").appendingPathComponent(id + ".json")
    }
    private var catalogURL: URL { root.appendingPathComponent("catalog.json") }
    private var snapshotURL: URL { root.appendingPathComponent("catalog.last-good.json") }
    private static func validateCatalog(_ rows: [ShelfEntry]) throws {
        guard rows.allSatisfy({ Book.validID($0.id) }), Set(rows.map(\.id)).count == rows.count else {
            throw ReaderError.message("书架目录标识异常。")
        }
    }
    private func decodedCatalog(_ url: URL) throws -> [ShelfEntry] {
        let rows = try JSONDecoder().decode([ShelfEntry].self, from: Data(contentsOf: url))
        try Self.validateCatalog(rows)
        return rows
    }
    private func bookFiles() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Books"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "json" }
    }
    func catalog() throws -> [ShelfEntry] {
        let exists = try Self.exists(catalogURL)
        let rows = exists ? try decodedCatalog(catalogURL) : []
        if rows.isEmpty {
            let hasSnapshot = try Self.exists(snapshotURL)
            if try !bookFiles().isEmpty || (!exists && hasSnapshot) {
                throw ReaderError.message("书架目录缺失，已保留原书。")
            }
        }
        return rows
    }
    static func prepareCatalog(_ entries: [ShelfEntry]) throws -> PreparedCatalogWrite {
        try Self.validateCatalog(entries)
        return PreparedCatalogWrite(data: try Integrity.encoder().encode(entries), isEmpty: entries.isEmpty)
    }

    func publishCatalog(_ prepared: PreparedCatalogWrite) throws {
        if prepared.isEmpty { _ = try catalog() }
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        try prepared.data.write(to: catalogURL, options: options)
        // A failed secondary copy must not roll back an already committed live catalog.
        // Only update it after the primary write; recovery treats even this mirror as stale.
        try? prepared.data.write(to: snapshotURL, options: options)
    }

    func saveCatalog(_ entries: [ShelfEntry]) throws {
        try publishCatalog(Self.prepareCatalog(entries))
    }

    /// Explicit recovery, never run on normal startup. Retain valid rows in a partial
    /// catalog, use snapshots only for metadata, and never infer visibility from them.
    func recoverCatalog(existing: [ShelfEntry] = [], report: ((Int) -> Void)? = nil) throws -> [ShelfEntry] {
        let fm = FileManager.default
        var rows = existing
        var known = Set(existing.map(\.id)), failed = 0
        let snapshot = (try? decodedCatalog(snapshotURL)) ?? (try? decodedCatalog(root.appendingPathComponent("LocatorMigration/catalog-before-v1.json"))) ?? []
        let metadata = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.id, $0) })
        for url in try bookFiles() {
            let id = url.deletingPathExtension().lastPathComponent
            guard !known.contains(id) else { continue }
            do {
                guard try Self.exists(url), Book.validID(id), url.lastPathComponent == id + ".json" else { failed += 1; continue }
                let book = try read(id)
                guard book.id == id else { failed += 1; continue }
                var row = metadata[id] ?? ShelfEntry(book: book)
                row.local = true; row.hidden = true
                rows.append(row); known.insert(id)
            } catch { failed += 1 }
        }
        report?(failed)
        guard rows.count > existing.count else { return rows }
        if try Self.exists(catalogURL) {
            try fm.copyItem(at: catalogURL, to: root.appendingPathComponent("catalog.before-recovery-" + UUID().uuidString + ".json"))
        }
        if try Self.exists(snapshotURL) {
            try fm.copyItem(at: snapshotURL, to: root.appendingPathComponent("snapshot.before-recovery-" + UUID().uuidString + ".json"))
        }
        try saveCatalog(rows)
        return rows
    }

    func write(_ book: Book) throws {
        // 状态写回也必须重新外置，不能把 read 为兼容读取器重建的 Base64 再写进 JSON。
        if book.format.uppercased() == "PDF" || book.fields["comic"]?.bool == true {
            try commitImport(prepareImport(book, source: nil)); return
        }
        // Ordinary text-state writes retain a verified, matching source. Replacements without
        // that descriptor must isolate the previous original, including legacy restore callers.
        let target = try file(book.id)
        let old: Book? = FileManager.default.fileExists(atPath: target.path) ? try read(book.id) : nil
        let retainedSource = book.epubSource == nil ? true : (try sourceURL(for: book)) != nil
        if old?.epubSource == book.epubSource, retainedSource {
            try Integrity.encoder().encode(book.validated()).write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            try commitImport(prepareImport(book, source: nil))
        }
    }
    private func storedBook(_ id: String) throws -> Book {
        let book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: file(id))).validated()
        // 旧版 PDF / 漫画迁移会按 JSON 内的 id 写回，必须先排除错放的书籍文件。
        guard book.id == id else { throw ReaderError.message("书籍标识与文件名不一致，已保留原文件。") }
        return book
    }

    private func resolvedBook(_ stored: Book, migratingLegacy: Bool) throws -> Book {
        var stored = stored
        let legacyPDF = stored.format.uppercased() == "PDF" && stored.hasDecodablePDF
        let legacyComic = stored.fields["comic"]?.bool == true
            && stored.resourceMap.values.contains { $0.string?.hasPrefix("data:image/") == true }
        if migratingLegacy, stored.fields[Self.originalManifestField] == nil, legacyPDF || legacyComic {
            // 老书/老备份先保持可读；空间不足等迁移失败不能使原 Base64 书失效。
            do {
                let prepared = try prepareImport(stored, source: nil)
                try commitImport(prepared)
            } catch { return stored }
            stored = try storedBook(stored.id)
        }
        let manifest = try Self.originalManifest(in: stored)
        func asset(_ file: OriginalFile) -> Book.ReaderAsset {
            .init(url: root.appendingPathComponent(file.relativePath), sha256: file.sha256, mime: file.mime)
        }
        let rawPDF = stored.fields["pdf"]?.string
        var pdf: Book.ReaderAsset?
        if manifest?.pdf != nil || rawPDF?.hasPrefix(Self.originalMarker) == true {
            guard let manifest, let file = manifest.pdf, manifest.version == 1, stored.format.uppercased() == "PDF",
                  rawPDF == Self.originalMarker + "original.pdf", file.relativePath == Self.pdfPath(stored.id),
                  file.mime == "application/pdf" else { throw ReaderError.message("PDF 原件索引无效。") }
            pdf = asset(file)
        }
        let resources = stored.resourceMap
        let descriptors = manifest?.resources ?? [:]
        var pages: [String: Book.ReaderAsset] = [:]
        for (key, file) in descriptors {
            guard manifest?.version == 1, stored.fields["comic"]?.bool == true,
                  resources[key]?.string == Self.originalMarker + key,
                  try file.relativePath == Self.resourcePath(stored.id, key, file.mime) else {
                throw ReaderError.message("漫画页面索引无效。")
            }
            pages[key] = asset(file)
        }
        guard !resources.contains(where: { $0.value.string?.hasPrefix(Self.originalMarker) == true && pages[$0.key] == nil }) else {
            throw ReaderError.message("漫画页面索引无效。")
        }
        if pdf != nil || !pages.isEmpty { stored.readerAssets = .init(pdf: pdf, resources: pages) }
        return stored
    }

    func readForMetadata(_ id: String) throws -> Book {
        try resolvedBook(storedBook(id), migratingLegacy: false)
    }

    func readForReader(_ id: String) throws -> Book {
        let book = try resolvedBook(storedBook(id), migratingLegacy: true)
        // Verify the PDF in chunks before passing its URL to PDFKit. Comic pages are verified on demand.
        try book.readerAssets?.pdf?.verify()
        return book
    }

    func read(_ id: String) throws -> Book {
        try resolvedBook(storedBook(id), migratingLegacy: true).hydratedForBackup()
    }
    func remove(_ id: String, catalog: [ShelfEntry]? = nil) throws {
        let fm = FileManager.default, book = try file(id), publication = try publicationDirectory(id), epoch = try publicationCacheEpochURL(id)
        let stage = root.appendingPathComponent(".PublicationTransactions").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        var journalOwnsStage = false
        defer { if !journalOwnsStage { try? fm.removeItem(at: stage) } }
        var previous: [String: Bool] = [:]
        let targets: [(String, URL)] = [("book", book), ("publication", publication), ("epoch", epoch)]
            + (catalog == nil ? [] : [("catalog", root.appendingPathComponent("catalog.json"))])
        for (name, url) in targets {
            previous[name] = fm.fileExists(atPath: url.path)
            if previous[name] == true { try Self.backupPublicationItem(url, to: stage.appendingPathComponent("old-" + name)) }
        }
        let journal = PublicationWriteJournal(id: id, previous: previous)
        try JSONEncoder().encode(journal).write(to: stage.appendingPathComponent("journal.json"), options: .atomic)
        journalOwnsStage = true
        do {
            for url in [publication, book, epoch] where fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            if let catalog { try saveCatalog(catalog) }
            try Data().write(to: stage.appendingPathComponent("committed"), options: .atomic)
        } catch {
            try Self.rollbackPublication(journal, stage: stage, root: root)
            try? fm.removeItem(at: stage)
            throw error
        }
        try? fm.removeItem(at: stage)
        removeIndex(id)
    }

    var publicationsDirectory: URL { root.appendingPathComponent("Publications", isDirectory: true) }
    func publicationDirectory(_ id: String) throws -> URL {
        guard Book.validID(id) else { throw ReaderError.message("书籍标识无效。") }
        return publicationsDirectory.appendingPathComponent(id, isDirectory: true)
    }
    private func publicationCacheEpochURL(_ id: String) throws -> URL {
        guard Book.validID(id) else { throw ReaderError.message("书籍标识无效。") }
        return root.appendingPathComponent(".PublicationCacheEpochs").appendingPathComponent(id)
    }
    func publicationCacheEpoch(_ id: String) throws -> String {
        let url = try publicationCacheEpochURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return "legacy" }
        let value = try String(contentsOf: url, encoding: .utf8)
        guard UUID(uuidString: value) != nil else { throw ReaderError.message("Publication 缓存版本无效。") }
        return value
    }
    /// 保留原件的格式：EPUB 默认；MOBI/AZW3/FB2 供 foliate-js 网页渲染。
    static let retainedSourceFormats: Set<String> = ["EPUB", "MOBI", "AZW", "AZW3", "PRC", "FB2"]

    func sourceURL(for book: Book) throws -> URL? {
        guard Self.retainedSourceFormats.contains(book.format.uppercased()), let source = book.epubSource, source.isValid(for: book.id) else { return nil }
        let url = root.appendingPathComponent(source.relativePath)
        let sidecar = try publicationDirectory(book.id).appendingPathComponent("source.json")
        guard let saved = try? JSONDecoder().decode(EPUBSource.self, from: Data(contentsOf: sidecar)), saved == source,
              (try? PublicationDigest.file(url)) == source.sha256 else { return nil }
        return url
    }

    /// Staging contains complete replacement files; no live library file is touched here.
    /// JSON imports discard path-only descriptors; validated backup attachments arrive as source staging.
    func prepareImport(_ input: Book, source: EPUBSourceStaging?, origin: EPUBSource.Origin = .imported) throws -> PreparedPublicationWrite {
        var book = try input.validated(), readable = book
        let hadOriginalManifest = book.fields[Self.originalManifestField] != nil
        // 路径描述符只由本事务生成；JSON 导入不能借此继承本机其它书库文件。
        book.fields.removeValue(forKey: Self.originalManifestField); readable.fields.removeValue(forKey: Self.originalManifestField)
        book.epubSource = nil; readable.epubSource = nil
        if source == nil { book.fields.removeValue(forKey: "epubTextMap"); readable.fields.removeValue(forKey: "epubTextMap") }
        if Self.retainedSourceFormats.contains(book.format.uppercased()), let source {
            book.epubSource = EPUBSource(relativePath: EPUBSource.path(book.id), sha256: source.sha256,
                                         origin: origin, mappingVersion: EPUBSource.currentMappingVersion)
            readable.epubSource = book.epubSource
        }
        let directory = root.appendingPathComponent(".PublicationTransactions").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var stagingOwned = false
        defer { if !stagingOwned { try? FileManager.default.removeItem(at: directory) } }
        let publication = directory.appendingPathComponent("new-publication")
        var manifest = OriginalManifest(version: 1, pdf: nil, resources: [:])
        if book.format.uppercased() == "PDF" {
            try FileManager.default.createDirectory(at: publication, withIntermediateDirectories: true)
            let target = publication.appendingPathComponent("original.pdf")
            let digest: String
            if let source {
                try FileManager.default.copyItem(at: source.url, to: target); digest = try PublicationDigest.file(target)
            } else {
                guard let data = book.pdf else {
                    throw ReaderError.message("PDF 原件缺失，请重新导入或从完整备份恢复。")
                }
                try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); digest = PublicationDigest.data(data)
            }
            manifest.pdf = OriginalFile(relativePath: Self.pdfPath(book.id), sha256: digest, mime: "application/pdf")
            book.fields["pdf"] = .string(Self.originalMarker + "original.pdf")
        } else if book.fields["comic"]?.bool == true {
            var resources = book.resourceMap
            for key in resources.keys.sorted() {
                guard let raw = resources[key]?.string, raw.hasPrefix("data:image/") else { continue }
                let decoded = try Self.decodeOriginal(raw), mime = decoded.mime
                let relative = try Self.resourcePath(book.id, key, mime)
                let target = publication.appendingPathComponent("pages").appendingPathComponent((relative as NSString).lastPathComponent)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try decoded.data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                manifest.resources[key] = OriginalFile(relativePath: relative, sha256: PublicationDigest.data(decoded.data), mime: mime)
                resources[key] = .string(Self.originalMarker + key)
            }
            if hadOriginalManifest && manifest.resources.isEmpty { throw ReaderError.message("漫画页面缺失，请重新导入或从完整备份恢复。") }
            if !manifest.resources.isEmpty { book.fields["resources"] = .object(resources) }
        }
        if manifest.pdf != nil || !manifest.resources.isEmpty {
            try Self.setOriginalManifest(manifest, on: &book); try Self.setOriginalManifest(manifest, on: &readable)
        }
        let prepared = PreparedPublicationWrite(book: readable, directory: directory)
        stagingOwned = true
        try Integrity.encoder().encode(book).write(to: directory.appendingPathComponent("new-book.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try Data(UUID().uuidString.utf8).write(to: directory.appendingPathComponent("new-epoch"), options: .atomic)
        if let metadata = book.epubSource, let source {
            try FileManager.default.createDirectory(at: publication, withIntermediateDirectories: true)
            let copied = publication.appendingPathComponent("source.epub")
            try FileManager.default.copyItem(at: source.url, to: copied)
            guard try PublicationDigest.file(copied) == metadata.sha256 else { throw ReaderError.message("EPUB 原文件校验失败。") }
            try Integrity.encoder().encode(metadata).write(to: publication.appendingPathComponent("source.json"), options: .atomic)
        }
        return prepared
    }

    /// Called without suspension after AppModel's owner/generation checks. Backup + recovery journal
    /// covers Book, source/sidecar and catalog together, including process interruption between renames.
    func commitImport(_ prepared: PreparedPublicationWrite, catalog: [ShelfEntry]? = nil) throws {
        let fm = FileManager.default, stage = prepared.directory, id = prepared.book.id
        let bookURL = try file(id), publication = try publicationDirectory(id), catalogURL = root.appendingPathComponent("catalog.json"), epochURL = try publicationCacheEpochURL(id)
        let targets: [(String, URL)] = [("book", bookURL), ("publication", publication), ("epoch", epochURL)] + (catalog == nil ? [] : [("catalog", catalogURL)])
        var previous: [String: Bool] = [:]
        for (name, url) in targets {
            previous[name] = fm.fileExists(atPath: url.path)
            if previous[name] == true { try Self.backupPublicationItem(url, to: stage.appendingPathComponent("old-" + name)) }
        }
        let journal = PublicationWriteJournal(id: id, previous: previous)
        try JSONEncoder().encode(journal).write(to: stage.appendingPathComponent("journal.json"), options: .atomic)
        // From this point the on-disk journal owns cleanup until commit/rollback finishes.
        prepared.journalOwnsDirectory = true
        do {
            if fm.fileExists(atPath: publication.path) { try fm.removeItem(at: publication) }
            let replacement = stage.appendingPathComponent("new-publication")
            if fm.fileExists(atPath: replacement.path) {
                try fm.createDirectory(at: publicationsDirectory, withIntermediateDirectories: true)
                try fm.moveItem(at: replacement, to: publication)
            }
            try fm.createDirectory(at: epochURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: stage.appendingPathComponent("new-epoch")).write(to: epochURL, options: .atomic)
            let newBook = stage.appendingPathComponent("new-book.json")
            if fm.fileExists(atPath: bookURL.path) { _ = try fm.replaceItemAt(bookURL, withItemAt: newBook) }
            else { try fm.moveItem(at: newBook, to: bookURL) }
            if let catalog { try saveCatalog(catalog) }
            try Data().write(to: stage.appendingPathComponent("committed"), options: .atomic)
        } catch {
            // Keep the journal if rollback itself fails; next LibraryDisk initialization retries it.
            try Self.rollbackPublication(journal, stage: stage, root: root)
            try? fm.removeItem(at: stage)
            throw error
        }
        try? fm.removeItem(at: stage)
        // Derived files are content-addressed; the new descriptor/snapshot selects a new revision.
        // Old files can be reclaimed by PublicationStore when no session pins them.
        removeIndex(id)
    }

    /// Live files are immutable and always replaced atomically. Hard links avoid copying an
    /// entire image-heavy JSON/source on the main actor during the short commit window.
    private static func backupPublicationItem(_ source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        if values.isDirectory == true, values.isSymbolicLink != true {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            for child in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
                try backupPublicationItem(child, to: destination.appendingPathComponent(child.lastPathComponent))
            }
        } else {
            do { try fm.linkItem(at: source, to: destination) }
            catch { try fm.copyItem(at: source, to: destination) }
        }
    }

    private static func rollbackPublication(_ journal: PublicationWriteJournal, stage: URL, root: URL) throws {
        guard Book.validID(journal.id) else { throw ReaderError.message("Publication 事务标识无效。") }
        let fm = FileManager.default
        for name in ["publication", "book", "catalog", "epoch"] where journal.previous[name] != nil {
            let target: URL
            switch name {
            case "book": target = root.appendingPathComponent("Books/" + journal.id + ".json")
            case "publication": target = root.appendingPathComponent("Publications/" + journal.id)
            case "epoch": target = root.appendingPathComponent(".PublicationCacheEpochs/" + journal.id)
            default: target = root.appendingPathComponent("catalog.json")
            }
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            if journal.previous[name] == true {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: stage.appendingPathComponent("old-" + name), to: target)
            }
        }
    }
    private static func recoverPublications(root: URL) throws {
        let fm = FileManager.default, directory = root.appendingPathComponent(".PublicationTransactions")
        guard fm.fileExists(atPath: directory.path) else { return }
        for stage in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            if !fm.fileExists(atPath: stage.appendingPathComponent("committed").path),
               fm.fileExists(atPath: stage.appendingPathComponent("journal.json").path) {
                let journal = try JSONDecoder().decode(PublicationWriteJournal.self, from: Data(contentsOf: stage.appendingPathComponent("journal.json")))
                try rollbackPublication(journal, stage: stage, root: root)
            }
            try fm.removeItem(at: stage)
        }
    }

    /// 书架索引缓存（分类与封面缩略图）：重启后直接读取，免得每次启动都解码整本书（多图 EPUB 可达上百 MB）。
    struct IndexCache: Codable, Sendable { var category: String?; var hasCover: Bool }
    private var indexDirectory: URL { root.appendingPathComponent("Index", isDirectory: true) }
    func cachedIndex(_ id: String) -> (IndexCache, Data?)? {
        guard Book.validID(id), let data = try? Data(contentsOf: indexDirectory.appendingPathComponent(id + ".json")),
              let meta = try? JSONDecoder().decode(IndexCache.self, from: data) else { return nil }
        guard meta.hasCover else { return (meta, nil) }
        guard let cover = try? Data(contentsOf: indexDirectory.appendingPathComponent(id + ".jpg")) else { return nil }
        return (meta, cover)
    }
    @discardableResult
    func saveIndex(_ id: String, category: String?, cover: Data?) -> Bool {
        guard Book.validID(id) else { return false }
        do {
            try FileManager.default.createDirectory(at: indexDirectory, withIntermediateDirectories: true)
            if let cover { try cover.write(to: indexDirectory.appendingPathComponent(id + ".jpg"), options: .atomic) }
            let data = try JSONEncoder().encode(IndexCache(category: category, hasCover: cover != nil))
            try data.write(to: indexDirectory.appendingPathComponent(id + ".json"), options: .atomic)
            return true
        } catch { return false }
    }
    func clearIndex() throws {
        if try Self.exists(indexDirectory, directory: true) { try FileManager.default.removeItem(at: indexDirectory) }
    }
    /// 传入书籍标识只删这本的缓存；不传则清空全部。
    func removeIndex(_ id: String? = nil) {
        guard let id else { try? FileManager.default.removeItem(at: indexDirectory); return }
        guard Book.validID(id) else { return }
        for ext in ["json", "jpg"] { try? FileManager.default.removeItem(at: indexDirectory.appendingPathComponent(id + "." + ext)) }
    }
}

enum LegacyCatalog {
    static func entries(owner: String, directories: [URL]? = nil) throws -> [String: [String: JSONValue]] {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let candidates = directories ?? [support.appendingPathComponent("com.shatianrui.wereader/RCTAsyncLocalStorage_V1"), documents.appendingPathComponent("RCTAsyncLocalStorage_V1"), documents.appendingPathComponent("RCTAsyncLocalStorage")]
        let key = "tingye.vercel.catalog." + owner
        for directory in candidates {
            let path = directory.appendingPathComponent("manifest.json")
            guard fm.fileExists(atPath: path.path) else { continue }
            let manifest = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: path))
            guard let value = manifest[key] else { continue }
            let data: Data
            if let inline = value.string { data = Data(inline.utf8) }
            else {
                let filename = Insecure.MD5.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
                data = try Data(contentsOf: directory.appendingPathComponent(filename))
            }
            let rows = try JSONDecoder().decode([[String: JSONValue]].self, from: data)
            var result: [String: [String: JSONValue]] = [:]
            for row in rows { if let id = row["id"]?.string, Book.validID(id) { result[id] = row } }
            return result
        }
        return [:]
    }
    static func row(book: Book, metadata: [String: JSONValue]?) -> ShelfEntry {
        guard let metadata else { return ShelfEntry(book: book) }
        let chapter = min(max(0, metadata["chapter"]?.int ?? 0), max(0, book.chapters.count - 1))
        let updatedAt = Double(max(0, metadata["updatedAt"]?.int ?? 0))
        var row = ShelfEntry(book: book, progress: .init(chapter: chapter, position: max(0, metadata["position"]?.int ?? 0), updatedAt: updatedAt))
        row.snapshotRevision = metadata["snapshotRevision"]?.string
        row.cloudRevision = metadata["cloudRevision"]?.string
        row.backupAt = metadata["backupAt"]?.int.map(Double.init)
        return row
    }
}

struct APIError: LocalizedError {
    let status: Int
    let code: String?
    let retryAfter: Double
    let message: String
    var errorDescription: String? { message }
}

import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit
import SwiftUI

enum SpeechEstimate {
    /// 与锁屏一致的保守字速估算；不是已合成音频的准确时长。
    static func remainingLabel(characters: Int, rate: Double) -> String {
        guard characters > 0 else { return "本章暂无剩余文字" }
        let speed = rate.isFinite ? min(2, max(0.5, rate)) : 1
        let seconds = Double(characters) / (4.5 * speed)
        return seconds < 60 ? "本章约剩不到 1 分钟" : "本章约剩 \(Int(ceil(seconds / 60))) 分钟"
    }
}

enum SpeechAudioSession {
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        // Playback already supports AirPlay and A2DP. Explicit routing options
        // are for recording categories and can fail with paramErr (-50).
        try session.setCategory(.playback, mode: .spokenAudio, options: [])
        try session.setActive(true)
    }
}

/// A shared request survives one consumer finishing, but never outlives the playback scope
/// that still needs its key. Cancelled operations hold their slot until they actually exit.
@MainActor
final class SpeechRequestPool<Value: Sendable> {
    private struct Request { let id: UUID; let task: Task<Value, Error> }
    private struct Waiter { let id: UUID; let continuation: CheckedContinuation<Void, Error> }
    private let limit: Int
    private var active = 0
    private var requests: [String: Request] = [:]
    private var waiters: [Waiter] = []

    init(limit: Int = 2) { self.limit = max(1, limit) }

    func value(for key: String, operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        if let request = requests[key] { return try await request.task.value }
        let id = UUID()
        let task = Task { [self] in
            defer { if requests[key]?.id == id { requests[key] = nil } }
            try await acquire()
            defer { release() }
            try Task.checkCancellation()
            let result = try await operation()
            try Task.checkCancellation()
            return result
        }
        requests[key] = Request(id: id, task: task)
        return try await task.value
    }

    func isPending(_ key: String) -> Bool { requests[key] != nil }

    func retainOnly(_ keys: Set<String> = []) {
        for key in Array(requests.keys) where !keys.contains(key) {
            requests.removeValue(forKey: key)?.task.cancel()
        }
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if active < limit { active += 1; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters.append(Waiter(id: id, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func release() {
        if waiters.isEmpty { active -= 1 }
        else { waiters.removeFirst().continuation.resume() }
    }
}

struct VoiceOptions {
    var provider: String
    var model: String
    var voice: String
    var rate: Float
    var key: String
    var groupID: String
    static func load() -> VoiceOptions {
        #if DEBUG
        if UIReview.isolated { return VoiceOptions(provider: "system", model: "", voice: "", rate: 1, key: "", groupID: "") }
        #endif
        migrateLegacy()
        let d = UserDefaults.standard
        let provider = d.string(forKey: "voice.provider") ?? "system"
        let rate = d.float(forKey: "voice.rate")
        let chosen = sanitized(provider: provider, model: d.string(forKey: modelKey(provider)), voice: d.string(forKey: voiceKey(provider)))
        let group = provider == "azure" ? (d.string(forKey: "voice.azureRegion") ?? "")
            : provider == "custom" ? (d.string(forKey: customURLKey) ?? "")
            : (d.string(forKey: "voice.groupID") ?? "")
        return VoiceOptions(provider: provider, model: chosen.model, voice: chosen.voice, rate: min(2, max(0.5, rate == 0 ? 1 : rate)), key: apiKey(provider), groupID: group)
    }
    /// 自定义 TTS 的服务地址（OpenAI 兼容，如 https://example.com/v1 或局域网 http://192.168.1.2:8000/v1）。
    static let customURLKey = "voice.customURL"
    static func providerName(_ provider: String) -> String {
        ["system": "系统声音", "glm": "智谱 GLM", "minimax": "MiniMax", "azure": "Microsoft Azure", "elevenlabs": "ElevenLabs", "gemini": "Google Gemini", "openrouter": "OpenRouter", "custom": "自定义 TTS"][provider] ?? provider
    }

    // MARK: 按服务商分开保存（设置页与播放器共用同一套键）

    static func modelKey(_ provider: String) -> String { "voice.model." + provider }
    static func voiceKey(_ provider: String) -> String { "voice.name." + provider }
    static func secretKey(_ provider: String) -> String { "voice.key." + provider }
    static let openRouterVoicesKey = "voice.openrouter.voicesByModel"
    static let geminiModelsCacheKey = "voice.models.gemini"
    static func cachedGeminiModels(defaults d: UserDefaults = .standard) -> [CloudSpeech.GeminiModel] {
        guard let data = d.data(forKey: geminiModelsCacheKey),
              let decoded = try? JSONDecoder().decode([CloudSpeech.GeminiModel].self, from: data) else { return [] }
        return decoded
    }
    static func saveCachedGeminiModels(_ models: [CloudSpeech.GeminiModel], defaults d: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(models) else { return }
        d.set(data, forKey: geminiModelsCacheKey)
    }
    static func apiKey(_ provider: String) -> String {
        guard provider != "system", let data = (try? Keychain.data(secretKey(provider))) ?? nil else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static let glmVoices = ["tongtong", "chuichui", "xiaochen", "jam", "kazi", "douji", "luodo"]
    private static let minimaxPresetPrefixes = ["male-qn-", "female-", "presenter_", "audiobook_"]
    private static let elevenPresetVoices: Set<String> = ["21m00Tcm4TlvDq8ikWAM", "pNInz6obpgDQGcFmaJgB", "EXAVITQu4vr4xnSDxMaL", "onwK4e9ZLuTAKqWW03F9"]
    static func defaultModel(_ provider: String) -> String {
        ["minimax": "speech-2.8-hd", "glm": "glm-tts", "elevenlabs": "eleven_multilingual_v2", "gemini": "gemini-3.8-flash-tts", "openrouter": OpenRouterSpeech.recommendedModel, "custom": "tts-1"][provider] ?? ""
    }
    static func defaultVoice(_ provider: String) -> String {
        ["minimax": "male-qn-qingse", "glm": "tongtong", "azure": "zh-CN-XiaoxiaoNeural", "elevenlabs": "21m00Tcm4TlvDq8ikWAM", "gemini": "Kore", "custom": "alloy"][provider] ?? ""
    }
    /// 各服务商的模型与音色不通用：切换或迁移时将串用的旧值回到各自默认值，避免发错参数导致合成失败。
    static func sanitized(provider: String, model: String?, voice: String?) -> (model: String, voice: String) {
        var model = (model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var voice = (voice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case "glm":
            if !model.lowercased().hasPrefix("glm") { model = defaultModel("glm") }
            if voice.isEmpty || voice.hasPrefix("com.apple.") || voice.hasSuffix("Neural")
                || minimaxPresetPrefixes.contains(where: { voice.hasPrefix($0) })
                || elevenPresetVoices.contains(voice)
                || GeminiVoices.prebuiltIDs.contains(voice) {
                voice = defaultVoice("glm")
            }
        case "minimax":
            if model.isEmpty || model.lowercased().hasPrefix("glm") || model.lowercased().hasPrefix("gemini") { model = defaultModel("minimax") }
            if voice.isEmpty || glmVoices.contains(voice) || voice.hasPrefix("com.apple.") || GeminiVoices.prebuiltIDs.contains(voice) { voice = defaultVoice("minimax") }
        case "azure":
            model = ""
            if !voice.hasSuffix("Neural") { voice = defaultVoice("azure") }
        case "openrouter":
            if model.isEmpty { model = defaultModel("openrouter") }
            if let selected = OpenRouterSpeech.cachedModels.first(where: { $0.id == model }) {
                voice = selected.selectedVoice(voice)
            }
        case "custom":
            // 自建服务的模型与音色名由服务决定，只补空值。
            if model.isEmpty { model = defaultModel("custom") }
            if voice.isEmpty || voice.hasPrefix("com.apple.") { voice = defaultVoice("custom") }
        case "elevenlabs":
            if !model.hasPrefix("eleven_") { model = defaultModel("elevenlabs") }
            if voice.isEmpty || voice.hasPrefix("com.apple.") || voice.hasSuffix("Neural") || glmVoices.contains(voice) || GeminiVoices.prebuiltIDs.contains(voice) { voice = defaultVoice("elevenlabs") }
        case "gemini":
            let lowerModel = model.lowercased()
            let otherProviderModel = lowerModel.hasPrefix("glm")
                || lowerModel.hasPrefix("speech-")
                || lowerModel.hasPrefix("t2a-")
                || lowerModel.hasPrefix("eleven_")
                || lowerModel == "tts-1"
                || lowerModel == "tts-1-hd"
                || lowerModel == "gpt-4o-mini-tts"
            if let normalized = CloudSpeech.geminiNormalizedModelID(model), !otherProviderModel {
                model = normalized
            } else {
                model = defaultModel("gemini")
            }
            if voice.isEmpty || voice.hasPrefix("com.apple.") || voice.hasSuffix("Neural")
                || glmVoices.contains(voice)
                || minimaxPresetPrefixes.contains(where: { voice.hasPrefix($0) })
                || elevenPresetVoices.contains(voice) {
                voice = defaultVoice("gemini")
            }
        default:
            model = ""
            if !voice.isEmpty && !voice.hasPrefix("com.apple.") { voice = "" }
        }
        return (model, voice)
    }
    /// 旧版设置页把模型、音色、密钥存在不分服务商的键里（voice.model / voice.id / voice.key），
    /// 切换服务商时两家互相覆盖，播放器也读不到。按内容判断归属后迁到各自的键，只做一次。
    static func migrateLegacy(defaults d: UserDefaults = .standard, moveSecret: Bool = true) {
        let legacyModel = d.string(forKey: "voice.model")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacyVoice = d.string(forKey: "voice.id")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacySecret = moveSecret ? ((try? Keychain.data("voice.key")) ?? nil) : nil
        guard legacyModel != nil || legacyVoice != nil || legacySecret != nil else { return }
        func owner(model: String?) -> String? {
            guard let model, !model.isEmpty else { return nil }
            return model.lowercased().hasPrefix("glm") ? "glm" : "minimax"
        }
        func owner(voice: String?) -> String? {
            guard let voice, !voice.isEmpty else { return nil }
            if voice.hasPrefix("com.apple.") { return "system" }
            return glmVoices.contains(voice) ? "glm" : "minimax"
        }
        if let provider = owner(model: legacyModel), d.string(forKey: modelKey(provider)) == nil { d.set(legacyModel, forKey: modelKey(provider)) }
        if let provider = owner(voice: legacyVoice), d.string(forKey: voiceKey(provider)) == nil { d.set(legacyVoice, forKey: voiceKey(provider)) }
        if let secret = legacySecret {
            let current = d.string(forKey: "voice.provider")
            let provider = owner(model: legacyModel) ?? owner(voice: legacyVoice).flatMap { $0 == "system" ? nil : $0 } ?? (current == "glm" || current == "minimax" ? current : nil)
            if let provider, apiKey(provider).isEmpty { try? Keychain.save(secret, key: secretKey(provider)) }
            try? Keychain.remove("voice.key")
        }
        d.removeObject(forKey: "voice.model"); d.removeObject(forKey: "voice.id")
    }
}

/// 朗读翻页用的字光标。字还在发声时停在这个字上；这个字的时间片一结束就落到下一个字，
/// 不等下一个词的回调。这样本页最后一个字读完，阅读页会立刻翻到下一页。
/// 句子本身还没结束时，光标不会跨出这句，避免尾部静音期间提前跟到下一句。
enum SpeechFollowCursor {
    struct Slice: Equatable {
        let range: NSRange
        let start: Double
        let end: Double
    }
    static func offset(text: String, words: [Slice], time: Double) -> Int {
        let ns = text as NSString
        let limit = ns.length
        guard limit > 0 else { return 0 }
        let lastIndex = limit - 1
        let slices = words.filter { $0.end > $0.start && $0.range.length > 0 && $0.range.location < limit }
            .sorted { $0.start == $1.start ? $0.range.location < $1.range.location : $0.start < $1.start }
        guard let first = slices.first else { return 0 }
        if time < first.start { return min(max(0, first.range.location), lastIndex) }
        var finished = 0
        for slice in slices {
            let start = max(0, min(slice.range.location, limit))
            let end = max(start, min(NSMaxRange(slice.range), limit))
            guard end > start else { continue }
            if time < slice.start { return min(start, lastIndex) }
            if time < slice.end {
                return min(characterOffset(ns, range: NSRange(location: start, length: end - start), from: slice.start, to: slice.end, time: time), lastIndex)
            }
            finished = end
        }
        // 本句里还有字：词已经读完，立刻落到下一个字（页界就在这里）。已经是句末则留在最后一个字。
        if finished < limit { return finished }
        return lastIndex
    }
    private static func characterOffset(_ ns: NSString, range: NSRange, from start: Double, to end: Double, time: Double) -> Int {
        let slice = ns.substring(with: range)
        var units: [(length: Int, weight: Double)] = []
        slice.enumerateSubstrings(in: slice.startIndex..<slice.endIndex, options: .byComposedCharacterSequences) { value, _, _, _ in
            guard let value else { return }
            let weight = characterWeight(value)
            units.append(((value as NSString).length, weight))
        }
        let total = units.reduce(0) { $0 + $1.weight }
        guard total > 0, end > start else { return range.location }
        var cursor = start
        var utf16 = range.location
        let span = end - start
        for unit in units {
            let next = min(end, cursor + span * unit.weight / total)
            if unit.weight > 0, time < next { return utf16 }
            utf16 += unit.length
            cursor = next
        }
        return min(NSMaxRange(range), ns.length)
    }
    private static let pauseSet = CharacterSet(charactersIn: "，,、；;：:。！？.!?…—")

    /// 与云端无时间戳时的分字权重一致：汉字 1，英文 0.5，停顿标点 0.6，其余符号不占时间。
    private static func characterWeight(_ value: String) -> Double {
        guard let scalar = value.unicodeScalars.first, !CharacterSet.whitespacesAndNewlines.contains(scalar) else { return 0 }
        if pauseSet.contains(scalar) { return 0.6 }
        if CharacterSet.punctuationCharacters.contains(scalar) || CharacterSet.symbols.contains(scalar) { return 0 }
        return scalar.isASCII ? 0.5 : 1
    }
    /// 系统语音没有逐字时间戳：按权重估算这一段读完要多久，供光标在回调到来前前进。
    static func estimatedDuration(_ text: String, charactersPerSecond: Double) -> Double {
        var total = 0.0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byComposedCharacterSequences) { value, _, _, _ in
            guard let value else { return }
            total += characterWeight(value)
        }
        guard total > 0, charactersPerSecond > 0 else { return 0.05 }
        return max(0.04, total / charactersPerSecond)
    }
}

@MainActor
final class SpeechPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published private(set) var book: Book?
    @Published private(set) var chapter = 0
    @Published private(set) var position = 0 { didSet { publishFollow() } }
    @Published private(set) var playing = false
    @Published private(set) var buffering = false
    @Published var error: String?
    /// 逐字进度不走 @Published：每读一个字都发 objectWillChange，会让整个阅读页（正文与底部悬浮面板）
    /// 一秒重算十几次。改由 `followPublisher` 单独推送，只有跟读翻页的地方订阅。
    private(set) var wordRange: NSRange? { didSet { publishFollow() } }
    @Published private(set) var timingLabel = "句子同步"
    /// 当前应跟随的位置（即 `followOffset`），变化时推送。
    let followPublisher = CurrentValueSubject<Int?, Never>(nil)
    private var followPublishingSuspensionCount = 0
    private func publishFollow() {
        guard followPublishingSuspensionCount == 0 else { return }
        let value = followOffset
        if followPublisher.value != value { followPublisher.send(value) }
    }
    /// 句子、章节和字光标必须作为一个跟读快照发布，避免订阅者看到新旧状态拼成的位置。
    private func performFollowMutation(_ mutation: () -> Void) {
        followPublishingSuspensionCount += 1
        defer {
            followPublishingSuspensionCount -= 1
            if followPublishingSuspensionCount == 0 { publishFollow() }
        }
        mutation()
    }
    private var spokenOffset = 0
    /// 系统语音预排队：当前句之后再排两句，合成器连续播放。短段落句子切换频繁，
    /// 若每句读完才回主线程停止、保存进度、重建下一句，句间会出现明显停顿。
    private var queued: [ObjectIdentifier: (line: AVSpeechUtterance, index: Int)] = [:]
    private var lastQueued = -1
    private static let lookahead = 2
    nonisolated(unsafe) private var clockTask: Task<Void, Never>?
    nonisolated(unsafe) private var prefetchTask: Task<Void, Never>?
    private var cloudWords: [TimedWord] = []
    private var cloudClockContext: (text: String, offset: Int, slices: [SpeechFollowCursor.Slice])?
    private var audioCache: [String: CloudClip] = [:]
    /// 正在合成的句子（按缓存键）：当前句与预取共用同一个请求。
    private let cloudRequests = SpeechRequestPool<CloudClip>()
    private static let cloudLookahead = 4
    private var cacheOrder: [String] = []
    /// 下一句的播放器提前创建并完成 prepareToPlay：当前句一结束就同步接上，不再等解码与缓冲。
    private var preparedAudio: (key: String, player: AVAudioPlayer)?
    /// 当前句在去掉尾部静音、补回标点停顿后应结束的时间点（音频时间轴）。
    private var stopAt: TimeInterval?
    /// 系统语音当前正在读的一段：没有逐字回调，用估算时长在段内推进翻页光标。
    private var systemSlice: (utterance: AVSpeechUtterance, range: NSRange, started: Date)?
    private var systemPausedAt: Date?
    /// 下一章的分句结果：预取跨章节，读到章末时下一章开头已合成好。
    private var nextChapterSplit: (chapter: Int, sentences: [Sentence])?
    private var audioSessionReady = false
    struct TimedWord: Sendable { let range: NSRange; let start: Double; let end: Double }
    struct CloudClip: Sendable {
        let data: Data; let words: [TimedWord]
        /// 实际发声区间（去掉 MiniMax 等合成音频自带的首尾静音），无法解析时为 nil。
        var span: (start: Double, end: Double)?
    }
    var sentenceRange: NSRange? { sentences.indices.contains(position) ? sentences[position].range : nil }
    /// 阅读页跟随朗读时应显示的位置；整句结束由播放器回调推进，字幕只用于逐字高亮。
    var followOffset: Int? {
        guard let sentence = sentenceRange else { return nil }
        // 句尾允许落在 NSMaxRange：页末翻页依赖这个结束光标，不能回退到句首。
        if let range = wordRange, range.location != NSNotFound,
           range.location >= sentence.location, range.location <= NSMaxRange(sentence) {
            return range.location
        }
        return sentence.location
    }
    var allSentences: [Sentence] { sentences }
    @Published private(set) var rate: Double = 1

    @Published private(set) var sleepUntil: Date?
    @Published private(set) var sleepMinutes: Int?
    @Published private(set) var sleepAtChapterEnd = false
    var hasActiveSleep: Bool {
        sleepAtChapterEnd || (sleepUntil.map { $0 > Date() } ?? false)
    }
    var onProgress: ((String, Int, Int) -> Void)?
    var isBookHidden: (@MainActor (String) -> Bool)?
    private var synth: AVSpeechSynthesizer?
    private var audio: AVAudioPlayer?
    private var utterance: AVSpeechUtterance?
    nonisolated(unsafe) private var task: Task<Void, Never>?
    nonisolated(unsafe) private var sleepTask: Task<Void, Never>?
    private var generation = UUID()
    private var options = VoiceOptions.load() {
        didSet { rate = Double(options.rate) }
    }
    private var sentences: [Sentence] = []
    private var chapterList: [Chapter] = []
    enum PauseReason { case user, interruption, routeLoss, sleep, end, reset, failure }
    private var interruptedGeneration: UUID?
    var followClockActive: Bool { clockTask != nil }
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    var currentText: String { sentences.indices.contains(position) ? sentences[position].text : "" }
    var currentSentence: Sentence? { sentences.indices.contains(position) ? sentences[position] : nil }
    /// 指定位置之前最近的一句（用于在听书页展示"上一句"）
    func surroundingSentence(before index: Int) -> Sentence? {
        let i = max(0, index - 1); return sentences.indices.contains(i) ? sentences[i] : nil
    }
    /// 指定位置之后最近的一句（用于在听书页展示"下一句"）
    func surroundingSentence(after index: Int) -> Sentence? {
        let i = index + 1; return sentences.indices.contains(i) ? sentences[i] : nil
    }
    var count: Int { sentences.count }
    func sentenceLength(at index: Int) -> Int {
        sentences.indices.contains(index) ? sentences[index].range.length : 0
    }
    var progress: Double { sentences.isEmpty ? 0 : Double(position) / Double(max(1, sentences.count - 1)) }
    var chapterTitle: String { chapterList.indices.contains(chapter) ? chapterList[chapter].title : "" }
    var chapterCount: Int { chapterList.count }
    /// 按句首估算，当前句播放期间不伪造秒级倒计时；拖动时预览目标位置的剩余时长。
    func estimatedRemainingLabel(from position: Int) -> String {
        let prefix = prefixLengths
        let start = min(max(0, position), max(0, prefix.count - 1))
        return SpeechEstimate.remainingLabel(characters: max(0, (prefix.last ?? 0) - prefix[start]), rate: rate)
    }

    /// 当前朗读方式的展示标签
    static func providerLabel(for provider: String) -> String {
        [
            "system": "系统 · 离线",
            "glm": "智谱 GLM · 云端",
            "minimax": "MiniMax · 云端",
            "azure": "Azure · 云端",
            "elevenlabs": "ElevenLabs · 云端",
            "gemini": "Gemini · 云端",
            "openrouter": "OpenRouter · 云端",
            "custom": "自定义 TTS · 云端"
        ][provider] ?? "离线"
    }
    var providerLabel: String { Self.providerLabel(for: options.provider) }
    /// 当前声音的展示标签
    var voiceLabel: String {
        switch options.provider {
        case "system":
            let id = options.voice
            if id.isEmpty { return "默认中文声音" }
            return SpeechVoiceCache.name(for: id) ?? "系统声音"
        case "glm":
            let map = ["tongtong": "彤彤", "chuichui": "锤锤", "xiaochen": "小陈", "jam": "动动", "kazi": "卡子", "douji": "豆吉", "luodo": "洛多"]
            return map[options.voice] ?? options.voice
        case "minimax":
            let labels: [String: String] = [
                "male-qn-qingse": "青涩青年", "female-shaonv": "少女", "female-yujie": "御姐",
                "female-chengshu": "成熟女性", "female-tianmei": "甜美女性",
                "presenter_male": "男性主持人", "presenter_female": "女性主持人",
                "audiobook_male_1": "有声书男声 1", "audiobook_male_2": "有声书男声 2",
                "audiobook_female_1": "有声书女声 1", "audiobook_female_2": "有声书女声 2",
                "male-qn-jingying": "精英青年", "male-qn-badao": "霸道青年", "male-qn-daxuesheng": "大学生",
                "female-qn-qingse": "青涩女声", "female-qn-yujie": "御姐女声",
                "female-qn-chengshu": "成熟女声", "female-qn-tianmei": "甜美女声"
            ]
            return labels[options.voice] ?? options.voice
        case "azure":
            return AzureVoices.all.first { $0.value == options.voice }?.label ?? options.voice
        case "elevenlabs":
            return UserDefaults.standard.string(forKey: "voice.label.elevenlabs." + options.voice) ?? "ElevenLabs 音色"
        case "openrouter":
            return options.voice.isEmpty ? "模型默认音色" : options.voice
        case "gemini":
            return GeminiVoices.all.first { $0.value == options.voice }?.label
                ?? UserDefaults.standard.string(forKey: "voice.label.gemini." + options.voice)
                ?? options.voice
        default:
            return options.voice
        }
    }

    override init() {
        super.init()
        rate = Double(options.rate)
        let commands = MPRemoteCommandCenter.shared()
        remoteCommandTargets.append((commands.playCommand, commands.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }))
        remoteCommandTargets.append((commands.pauseCommand, commands.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }))
        remoteCommandTargets.append((commands.togglePlayPauseCommand, commands.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }))
        remoteCommandTargets.append((commands.nextTrackCommand, commands.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(1) }; return .success }))
        remoteCommandTargets.append((commands.previousTrackCommand, commands.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-1) }; return .success }))
        // 锁屏 / 控制中心拖动进度条：按估算的朗读时长换算成句子位置。
        commands.changePlaybackPositionCommand.isEnabled = true
        remoteCommandTargets.append((commands.changePlaybackPositionCommand, commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in self?.seek(toEstimatedTime: time) }
            return .success
        }))
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            Task { @MainActor in
                guard let self else { return }
                if type == .began { self.interruptionBegan() }
                else if type == .ended { self.interruptionEnded(shouldResume: shouldResume) }
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.audioSessionReady = false; self.selectedVoice = nil
                self.pause(reason: .reset)
                self.audio?.delegate = nil; self.audio?.stop(); self.audio = nil
                self.preparedAudio = nil; self.cloudClockContext = nil; self.stopAt = nil
                self.synth?.delegate = nil; self.synth?.stopSpeaking(at: .immediate); self.synth = nil
                self.utterance = nil; self.queued = [:]; self.systemSlice = nil; self.systemPausedAt = nil
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.audioCache.removeAll()
                self.cacheOrder.removeAll()
                self.preparedAudio = nil
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { Task { @MainActor in self?.pause(reason: .routeLoss) } }
        })
    }

    deinit {
        task?.cancel(); clockTask?.cancel(); prefetchTask?.cancel(); sleepTask?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        for (command, target) in remoteCommandTargets { command.removeTarget(target) }
    }
    func start(book: Book, chapter: Int, position: Int) {
        guard prepare(book: book, chapter: chapter, position: position) else { return }
        playing = true; playSentence()
    }
    #if DEBUG
    func preparePausedForUIReview(book: Book, chapter: Int, position: Int) {
        guard prepare(book: book, chapter: chapter, position: position) else { return }
        onProgress?(book.id, self.chapter, self.position)
        updateNowPlaying()
    }
    #endif
    private func prepare(book: Book, chapter: Int, position: Int) -> Bool {
        // 先在阅读页设了定时再开始听，换书重建朗读时保留剩余时间。
        let pendingSleep = sleepUntil
        let pendingChapterSleep = sleepAtChapterEnd
        stop()
        if let pendingSleep { setSleep(until: pendingSleep) }
        else if pendingChapterSleep { sleepAtChapterEnd = true }
        self.book = book; options = .load(); chapterList = book.chapters
        guard !chapterList.isEmpty else { self.book = nil; return false }
        self.chapter = min(max(chapter, 0), chapterList.count - 1)
        sentences = Sentence.split(chapterList[self.chapter].text)
        self.position = min(max(position, 0), max(0, sentences.count - 1))
        return true
    }
    func toggle() { playing ? pause() : resume() }
    func interruptionBegan() {
        audioSessionReady = false
        if playing { pause(reason: .interruption) }
    }
    func interruptionEnded(shouldResume: Bool) {
        let interrupted = interruptedGeneration
        interruptedGeneration = nil
        guard shouldResume, interrupted == generation, !playing else { return }
        // 进程挂起时定时任务可能尚未被调度，不得先出声再暂停。
        if let sleepUntil, sleepUntil <= Date() { setSleep(minutes: 0); return }
        resume()
    }
    private func cancelPlaybackTasks() {
        interruptedGeneration = nil
        generation = UUID()
        task?.cancel(); task = nil
        clockTask?.cancel(); clockTask = nil
        prefetchTask?.cancel(); prefetchTask = nil
    }
    func pause() { pause(reason: .user) }
    func pause(reason: PauseReason) {
        let canResume = reason == .interruption && playing
        if systemSlice != nil, systemPausedAt == nil { systemPausedAt = Date() }
        playing = false; buffering = false
        cancelPlaybackTasks()
        if canResume { interruptedGeneration = generation }
        cloudRequests.retainOnly()
        if let synth, synth.isSpeaking { synth.pauseSpeaking(at: .immediate) }
        audio?.pause(); updateNowPlaying()
    }
    func resume() {
        guard book != nil, !playing else { return }
        interruptedGeneration = nil
        audioSessionReady = false
        guard prepareAudioSession() else { return }
        error = nil; playing = true
        if let synth, synth.isPaused {
            if let paused = systemPausedAt, let slice = systemSlice {
                systemSlice = (slice.utterance, slice.range, slice.started.addingTimeInterval(Date().timeIntervalSince(paused)))
            }
            systemPausedAt = nil
            if !synth.continueSpeaking() { pause(reason: .failure); error = "朗读未能恢复，请重新选择当前句重试。" }
            else { startSystemClock() }
            updateNowPlaying()
        }
        else if let audio, audio.currentTime < audio.duration {
            audio.volume = 1.0
            if !audio.play() { pause(reason: .failure); error = "音频未能恢复，请重新选择当前句重试。" }
            else {
                if let ctx = cloudClockContext { startCloudClock(player: audio, text: ctx.text, offset: ctx.offset, slices: ctx.slices) }
                prefetch(after: position, options: options); prepareNext()
            }
            updateNowPlaying()
        }
        else if options.provider == "system", let synth, synth.isSpeaking, systemSlice != nil {
            if let paused = systemPausedAt {
                let held = Date().timeIntervalSince(paused)
                if let slice = systemSlice { systemSlice = (slice.utterance, slice.range, slice.started.addingTimeInterval(held)) }
            }
            systemPausedAt = nil
            startSystemClock()
            updateNowPlaying()
        }
        else {
            systemSlice = nil; systemPausedAt = nil; cloudClockContext = nil
            playSentence()
        }
    }
    func stop() {
        cancelPlaybackTasks(); selectedVoice = nil; utterance = nil; audio?.delegate = nil
        synth?.stopSpeaking(at: .immediate); queued = [:]; audio?.stop(); audio = nil
        playing = false; buffering = false; error = nil; book = nil; sentences = []; chapterList = []; wordRange = nil; spokenOffset = 0
        cloudWords = []; cloudClockContext = nil; systemSlice = nil; systemPausedAt = nil; audioCache = [:]; cacheOrder = []
        cloudRequests.retainOnly(); lengths = nil; preparedAudio = nil; stopAt = nil; nextChapterSplit = nil; audioSessionReady = false
        setSleep(minutes: 0); MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func skip(_ delta: Int) { seek(position + delta, emptyChapterDirection: delta < 0 ? -1 : 1) }
    func seek(_ index: Int) { seek(index, emptyChapterDirection: 1) }
    private func seek(_ index: Int, emptyChapterDirection: Int) {
        guard let book else { return }
        performFollowMutation {
            let chapters = chapterList
            cancelPlaybackTasks()
            utterance = nil; synth?.stopSpeaking(at: .immediate); queued = [:]; audio?.delegate = nil; audio?.stop(); audio = nil
            cloudClockContext = nil; spokenOffset = 0; wordRange = nil; cloudWords = []
            systemSlice = nil; systemPausedAt = nil; stopAt = nil
            if index >= sentences.count {
                if sleepAtChapterEnd || chapter + 1 >= chapters.count {
                    let reason: PauseReason = sleepAtChapterEnd ? .sleep : .end
                    sleepAtChapterEnd = false; preparedAudio = nil
                    position = max(0, sentences.count - 1)
                    pause(reason: reason)
                    onProgress?(book.id, chapter, position)
                    return
                }
                chapter += 1; sentences = split(chapter); position = 0
            } else if index < 0, chapter > 0 { chapter -= 1; sentences = Sentence.split(chapters[chapter].text); position = max(0, sentences.count - 1) }
            else { position = min(max(0, index), max(0, sentences.count - 1)) }
            onProgress?(book.id, chapter, position)
            if playing { playSentence(emptyChapterDirection: emptyChapterDirection) } else { buffering = false; cloudRequests.retainOnly(); updateNowPlaying() }
        }
    }
    func changeRate(_ value: Double) {
        let clamped = min(2.0, max(0.5, value))
        UserDefaults.standard.set(clamped, forKey: "voice.rate"); options.rate = Float(clamped)
        if options.provider != "system" { audio?.rate = options.rate; updateNowPlaying(); return }
        restartAtCurrentWord()
    }
    func applyOptions() {
        let previous = options; options = .load()
        if previous.provider == options.provider && previous.model == options.model && previous.voice == options.voice && previous.key == options.key && previous.groupID == options.groupID {
            changeRate(Double(options.rate)); return
        }
        restartAtCurrentWord()
    }
    private func restartAtCurrentWord() {
        let wasPlaying = playing
        if let range = wordRange, let sentenceRange { spokenOffset = max(0, range.location - sentenceRange.location) }
        cancelPlaybackTasks()
        utterance = nil; systemSlice = nil; systemPausedAt = nil; cloudClockContext = nil; synth?.stopSpeaking(at: .immediate); queued = [:]; audio?.delegate = nil; audio?.stop(); audio = nil
        preparedAudio = nil; stopAt = nil; buffering = false; playing = wasPlaying
        if wasPlaying { playSentence() } else { cloudRequests.retainOnly() }
    }
    func skipChapter(_ delta: Int) {
        guard book != nil, chapterList.indices.contains(chapter + delta) else { return }
        chapter += delta; sentences = split(chapter); seek(0)
    }
    func seek(chapter target: Int, position: Int) {
        guard book != nil, chapterList.indices.contains(target) else { return }
        chapter = target; sentences = split(target); seek(position)
    }
    func setSleep(minutes: Int) {
        if sleepAtChapterEnd { setSleepAtChapterEnd(false) }
        sleepMinutes = minutes > 0 ? minutes : nil
        setSleep(until: minutes > 0 ? Date().addingTimeInterval(Double(minutes * 60)) : nil)
    }
    func setSleepAtChapterEnd(_ enabled: Bool) {
        sleepTask?.cancel()
        sleepUntil = nil
        sleepMinutes = nil
        guard sleepAtChapterEnd != enabled else { return }
        sleepAtChapterEnd = enabled
        preparedAudio = nil
        guard playing, options.provider != "system", let currentSentence else { return }
        // 收窄窗口时也保留正在合成的本句（可能从句中开始），不重发计费请求。
        let text = currentSentence.text as NSString
        let current = text.substring(from: min(spokenOffset, max(0, text.length - 1)))
        let needed = [(current, options)] + upcomingClips(after: position, options: options)
        cloudRequests.retainOnly(Set(needed.compactMap { try? clipKey($0.0, options: $0.1) }))
        prefetch(after: position, options: options)
        prepareNext()
    }
    private func setSleep(until date: Date?) {
        sleepTask?.cancel(); sleepUntil = date.flatMap { $0 > Date() ? $0 : nil }
        guard let until = sleepUntil else { sleepMinutes = nil; return }
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(until.timeIntervalSinceNow)) } catch { return }
            await self?.fadeOutAndPause()
        }
    }
    private func fadeOutAndPause() async {
        let fadingAudio = audio
        if playing {
            if let activeAudio = fadingAudio, activeAudio.isPlaying {
                let steps = 12
                for step in 1...steps {
                    if Task.isCancelled || !playing || audio !== activeAudio { break }
                    activeAudio.volume = Float(max(0.06, 1.0 - Double(step) / Double(steps) * 0.94))
                    try? await Task.sleep(for: .milliseconds(200))
                }
            } else if let synth, synth.isSpeaking {
                synth.pauseSpeaking(at: .word)
                try? await Task.sleep(for: .milliseconds(350))
            }
        }
        fadingAudio?.volume = 1.0
        audio?.volume = 1.0
        guard !Task.isCancelled else { return }
        pause(reason: .sleep)
        sleepUntil = nil
        sleepMinutes = nil
    }
    /// 会话激活一次即可：逐句调用 setCategory / setActive 是同步跨进程调用，会拖慢切句。
    /// 中断、媒体服务重置、停止与手动恢复时重新激活。
    private func prepareAudioSession() -> Bool {
        if audioSessionReady { return true }
        do {
            try SpeechAudioSession.activate()
            audioSessionReady = true
            return true
        } catch {
            pause(reason: .failure)
            let failure = error as NSError
            self.error = "无法启动朗读音频（\(failure.domain)：\(failure.code)），请重试。"
            return false
        }
    }
    private func playSentence(emptyChapterDirection: Int = 1) {
        guard playing, let book else { return }
        if let sleepUntil, sleepUntil <= Date() { pause(reason: .sleep); setSleep(minutes: 0); return }
        guard sentences.indices.contains(position) else {
            // Skip empty / illustration-only chapters without recursive calls.
            prefetchTask?.cancel(); cloudRequests.retainOnly()
            task = Task { [weak self] in
                guard !Task.isCancelled, let self else { return }
                if emptyChapterDirection < 0, self.chapter > 0 {
                    self.seek(-1, emptyChapterDirection: -1)
                } else {
                    self.seek(self.sentences.count, emptyChapterDirection: 1)
                }
            }; return
        }
        guard prepareAudioSession() else { return }
        onProgress?(book.id, chapter, position); updateNowPlaying()
        if options.provider == "system" {
            cloudRequests.retainOnly()
            let offset = min(spokenOffset, max(0, (currentText as NSString).length - 1))
            spokenOffset = offset; timingLabel = "句子同步"
            let line = makeUtterance((currentText as NSString).substring(from: offset), sentence: position)
            if !options.voice.isEmpty, let voice = line.voice, voice.identifier == options.voice {
                SpeechVoiceCache.rememberName(voice.name, for: options.voice)
            }
            queued = [ObjectIdentifier(line): (line, position)]; lastQueued = position
            utterance = line; systemSynthesizer().speak(line); buffering = false
            enqueueAhead()
        } else {
            let offset = min(spokenOffset, max(0, (currentText as NSString).length - 1))
            let content = (currentText as NSString).substring(from: offset)
            let config = options, base = options
            let key = try? clipKey(content, options: config)
            // 正常顺读时当前句早已缓存或在合成中：保留整个预取窗口，不打断已发出的请求。
            // 跳转到未缓存的位置时只保留最近的一条预取，给当前句留出合成名额。
            let window = upcomingClips(after: position, options: base).filter { cachedClip($0.0, options: $0.1) == nil }
            let currentReady = key.map { audioCache[$0] != nil || cloudRequests.isPending($0) } ?? false
            let needed = [(content, config)] + (currentReady ? window : Array(window.prefix(1)))
            cloudRequests.retainOnly(Set(needed.compactMap { try? clipKey($0.0, options: $0.1) }))
            // 纯符号或分割线（如 ***、———、……）无可发声文字，直接跳下一句，避免云端报错中断或浪费额度。
            guard CloudSpeech.hasSpeakableText(content) else {
                buffering = false
                task = Task { [weak self] in
                    guard !Task.isCancelled else { return }
                    self?.skip(1)
                }
                return
            }
            let marker = UUID(); generation = marker
            // 已缓存（通常是预取好的下一句）：同步接上播放，不经过异步任务调度。
            if let key, let clip = audioCache[key] {
                do {
                    try startClip(clip, key: key, text: content, offset: offset, options: config)
                    prefetch(after: position, options: base)
                    return
                } catch {
                    // 坏缓存自愈：只淘汰这一条（内存+磁盘），再走一次重新合成，不清整库缓存。
                    evictClip(forKey: key)
                }
            }
            buffering = true; timingLabel = "正在合成"
            task = Task { [weak self] in
                guard let self else { return }
                do {
                    let clip = try await self.cloudClip(content, options: config)
                    try Task.checkCancellation()
                    guard self.generation == marker, self.playing else { return }
                    do {
                        try self.startClip(clip, key: key, text: content, offset: offset, options: config)
                    } catch {
                        // 解码/播放失败：淘汰该条内存与磁盘缓存，明确重新合成一次；再失败才报错停下。
                        guard let key, self.generation == marker, self.playing else { throw error }
                        self.evictClip(forKey: key)
                        let retried = try await self.cloudClip(content, options: config)
                        try Task.checkCancellation()
                        guard self.generation == marker, self.playing else { return }
                        do { try self.startClip(retried, key: key, text: content, offset: offset, options: config) }
                        catch { self.evictClip(forKey: key); throw error }
                    }
                } catch is CancellationError {} catch {
                    guard self.generation == marker else { return }
                    self.pause(reason: .failure); self.error = error.localizedDescription
                }
            }
            // 当前句先占合成名额，再预取后面几句（已缓存的跳过），切句时下一句通常已就绪。
            prefetch(after: position, options: base)
        }
    }
    /// 合成音频首尾的静音裁掉：开头留一点余量保住轻声起音，结尾按标点补回自然停顿。
    private static func playWindow(_ clip: CloudClip, text: String, duration: TimeInterval) -> (start: TimeInterval, stop: TimeInterval?) {
        guard let span = clip.span, span.end > span.start else { return (0, nil) }
        var start = min(1, max(0, span.start - 0.08))
        if let first = clip.words.first { start = min(start, max(0, first.start - 0.02)) }
        let stop = span.end + CloudSpeech.trailingPause(after: text)
        return (start, stop < duration - 0.02 && stop > start + 0.1 ? stop : nil)
    }
    private func makePlayer(_ clip: CloudClip, text: String) throws -> AVAudioPlayer {
        let player = try AVAudioPlayer(data: clip.data); player.enableRate = true
        player.currentTime = Self.playWindow(clip, text: text, duration: player.duration).start
        player.prepareToPlay()
        return player
    }
    private func startClip(_ clip: CloudClip, key: String?, text: String, offset: Int, options config: VoiceOptions) throws {
        let player: AVAudioPlayer
        if let key, let prepared = preparedAudio, prepared.key == key { player = prepared.player }
        else { player = try makePlayer(clip, text: text) }
        preparedAudio = nil
        player.rate = config.rate; player.delegate = self
        audio = player; cloudWords = clip.words; buffering = false; timingLabel = "句子同步"
        stopAt = Self.playWindow(clip, text: text, duration: player.duration).stop
        guard player.play() else { throw ReaderError.message("音频无法播放，请重试或切换系统声音。") }
        clockTask?.cancel()
        let slices = clip.words.map { SpeechFollowCursor.Slice(range: $0.range, start: $0.start, end: $0.end) }
        cloudClockContext = (text, offset, slices)
        startCloudClock(player: player, text: text, offset: offset, slices: slices)
        prepareNext()
    }
    private func startCloudClock(player: AVAudioPlayer, text: String, offset: Int, slices: [SpeechFollowCursor.Slice]) {
        clockTask?.cancel()
        clockTask = Task { [weak self, weak player] in
            while !Task.isCancelled {
                guard let self, let player, self.audio === player else { return }
                if self.playing {
                    // 尾部只按实际音频电平裁剪，不按字幕：字幕可能提前结束或有词未匹配原文。
                    if let stop = self.stopAt, player.currentTime >= stop { self.finishClip(player); return }
                    if let sentence = self.sentenceRange {
                        let local = SpeechFollowCursor.offset(text: text, words: slices, time: player.currentTime)
                        let next = NSRange(location: sentence.location + offset + local, length: 1)
                        if self.wordRange != next { self.wordRange = next }
                    }
                }
                // 临近结束时缩短轮询间隔，句间衔接误差控制在 10ms 内。
                let remaining = ((self.stopAt ?? player.duration) - player.currentTime) / Double(max(0.5, player.rate))
                do { try await Task.sleep(for: .milliseconds(remaining < 0.06 ? 10 : 30)) } catch { return }
            }
        }
    }
    private func finishClip(_ player: AVAudioPlayer) {
        guard player === audio, playing else { return }
        player.delegate = nil; player.stop()
        seek(position + 1, emptyChapterDirection: 1)
    }
    /// 下一句已合成时提前建好播放器；跨章节同样适用。
    private func prepareNext() {
        guard playing, options.provider != "system", let next = upcomingClips(after: position, options: options).first,
              let key = try? clipKey(next.0, options: next.1), preparedAudio?.key != key, let clip = audioCache[key],
              let player = try? makePlayer(clip, text: next.0) else { return }
        preparedAudio = (key, player)
    }
    private func clipKey(_ text: String, options config: VoiceOptions) throws -> String {
        let body: [String: JSONValue] = ["provider": .string(config.provider), "model": .string(config.model), "voice": .string(config.voice), "groupId": .string(config.groupID), "input": .string(text)]
        return Integrity.sha256(try Integrity.encoder().encode(body))
    }
    private func cachedClip(_ text: String, options config: VoiceOptions) -> CloudClip? {
        (try? clipKey(text, options: config)).flatMap { audioCache[$0] }
    }
    /// 坏缓存自愈：只淘汰这一条的内存与磁盘缓存；磁盘淘汰与写入在同一串行队列按序执行。
    private func evictClip(forKey key: String) {
        audioCache[key] = nil
        cacheOrder.removeAll { $0 == key }
        if preparedAudio?.key == key { preparedAudio = nil }
        CloudSpeech.removeCachedResult(forKey: key)
    }
    private func cloudClip(_ text: String, options config: VoiceOptions) async throws -> CloudClip {
        try Task.checkCancellation()
        let key = try clipKey(text, options: config)
        if let cached = audioCache[key] { return cached }
        // 同一句已在合成（多为预取）：直接等它完成，不再重复请求。旧实现会再发一次请求，
        // 句间要多等一整个网络往返，这是朗读卡顿的主要原因。
        return try await cloudRequests.value(for: key) { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.synthesizeClip(text, key: key, options: config)
        }
    }
    private func synthesizeClip(_ text: String, key: String, options config: VoiceOptions) async throws -> CloudClip {
        let hiddenBook = book.map { isBookHidden?($0.id) == true } ?? false
        var result: CloudSpeech.Result? = hiddenBook ? nil : await Task.detached(priority: .userInitiated) {
            CloudSpeech.cachedResult(forKey: key)
        }.value
        try Task.checkCancellation()
        let fetchedFresh = result == nil
        if result == nil {
            // 重试策略集中在 CloudSpeech：只重试明确限流与临时故障；计费不确定的错误不盲目重试。
            result = try await CloudSpeech.withSynthesisRetry {
                try await CloudSpeech.synthesize(text, provider: config.provider, model: config.model, voice: config.voice, key: config.key, groupID: config.groupID)
            }
        }
        guard var result else { throw ReaderError.message("语音请求失败。") }
        let audioData = result.audio, source = text as NSString
        let span: (start: Double, end: Double)?
        if let persisted = result.speechSpan {
            span = persisted
        } else {
            let computed = await Task.detached(priority: .userInitiated) { CloudSpeech.speechSpan(audio: audioData) }.value
            span = computed
            if let computed {
                result.spanStart = computed.start
                result.spanEnd = computed.end
            }
        }
        if fetchedFresh, !hiddenBook {
            // 与淘汰同队列入队：坏条目被淘汰后，异步写不会把它再放回磁盘。
            CloudSpeech.enqueueCacheWrite(result, forKey: key)
        }
        try Task.checkCancellation()
        var timed = result.words
        if timed.isEmpty, let bounds = span ?? (try? AVAudioPlayer(data: audioData)).map({ (start: 0.0, end: $0.duration) }) {
            timed = CloudSpeech.estimatedWords(text, from: bounds.start, to: bounds.end)
        }
        var words: [TimedWord] = [], cursor = 0
        for word in timed {
            let range = source.range(of: word.text, range: NSRange(location: cursor, length: source.length - cursor))
            guard range.location != NSNotFound, range.length > 0 else { continue }
            words.append(TimedWord(range: range, start: word.start, end: word.end)); cursor = NSMaxRange(range)
        }
        let clip = CloudClip(data: audioData, words: words, span: span)
        audioCache[key] = clip; cacheOrder.removeAll { $0 == key }; cacheOrder.append(key)
        while audioCache.values.reduce(0, { $0 + $1.data.count }) > 32 * 1024 * 1024, let first = cacheOrder.first { audioCache[first] = nil; cacheOrder.removeFirst() }
        return clip
    }
    /// 当前句之后的若干句（跳过无可发声文字的句子）；本章读完时接着取下一章开头。
    func upcomingClips(after index: Int, options config: VoiceOptions) -> [(String, VoiceOptions)] {
        var result: [(String, VoiceOptions)] = [], list = sentences, i = index + 1, remaining = Self.cloudLookahead, scanned = 0, crossed = false
        let scanLimit = Self.cloudLookahead * 8
        while remaining > 0, scanned < scanLimit {
            guard list.indices.contains(i) else {
                guard !sleepAtChapterEnd, !crossed, chapterList.indices.contains(chapter + 1) else { break }
                list = split(chapter + 1); i = 0; crossed = true; continue
            }
            scanned += 1
            if CloudSpeech.hasSpeakableText(list[i].text) {
                result.append((list[i].text, config))
                remaining -= 1
            }
            i += 1
        }
        return result
    }
    /// 分句结果按章缓存一份下一章，预取与真正换章共用。
    private func split(_ index: Int) -> [Sentence] {
        if let cached = nextChapterSplit, cached.chapter == index { return cached.sentences }
        let result = Sentence.split(chapterList[index].text)
        nextChapterSplit = (index, result)
        return result
    }
    /// 预取当前句之后的几句，当前句与预取共享最多两个合成名额。
    private func prefetch(after index: Int, options config: VoiceOptions) {
        prefetchTask?.cancel()
        let upcoming = upcomingClips(after: index, options: config)
        guard !upcoming.isEmpty else { prefetchTask = nil; return }
        prefetchTask = Task { [weak self] in
            for (next, options) in upcoming {
                guard !Task.isCancelled, let self, self.playing else { return }
                _ = try? await self.cloudClip(next, options: options)
                self.prepareNext()
            }
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.playing, self.utterance === utterance, let sentence = self.sentenceRange else { return }
            self.systemPausedAt = nil
            self.systemSlice = (utterance, characterRange, Date())
            self.publishSystemCursor()
            self.startSystemClock()
            if self.wordRange == nil {
                self.wordRange = NSRange(location: sentence.location + self.spokenOffset + characterRange.location, length: max(1, characterRange.length))
            }
        }
    }
    private func startSystemClock() {
        guard clockTask == nil, playing, systemSlice != nil else { return }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.systemSlice != nil else { return }
                if self.playing { self.publishSystemCursor() }
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
            }
        }
    }
    /// 系统语音一段开始时只有起点。按字重估算这段里每个字的结束时刻，读完本页最后一个字就推进光标。
    private func publishSystemCursor() {
        guard let slice = systemSlice, utterance === slice.utterance, let sentence = sentenceRange else { return }
        let text = (currentText as NSString).substring(from: min(spokenOffset, max(0, (currentText as NSString).length)))
        let ns = text as NSString
        guard slice.range.location >= 0, NSMaxRange(slice.range) <= ns.length, slice.range.length > 0 else { return }
        let piece = ns.substring(with: slice.range)
        let duration = SpeechFollowCursor.estimatedDuration(piece, charactersPerSecond: charactersPerSecond)
        let elapsed = Date().timeIntervalSince(slice.started)
        let local = SpeechFollowCursor.offset(text: text, words: [.init(range: slice.range, start: 0, end: duration)], time: max(0, elapsed))
        let next = NSRange(location: sentence.location + spokenOffset + local, length: 1)
        // 只在光标实际变化时赋值：避免时钟每 30ms 重复发布同一值。
        if wordRange != next { wordRange = next }
    }
    private func systemSynthesizer() -> AVSpeechSynthesizer {
        if let synth { return synth }
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        synth = synthesizer
        return synthesizer
    }

    // 音色查询可能触发系统语音服务的同步通信。一次队列只解析一次，默认音色不查空 ID。
    private var selectedVoice: (id: String, voice: AVSpeechSynthesisVoice)?
    private func resolvedVoice() -> AVSpeechSynthesisVoice? {
        if let selectedVoice, selectedVoice.id == options.voice { return selectedVoice.voice }
        let requested = options.voice.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: options.voice)
        guard let voice = requested ?? AVSpeechSynthesisVoice(language: "zh-CN") else { return nil }
        selectedVoice = (options.voice, voice)
        return voice
    }
    private func makeUtterance(_ text: String, sentence index: Int) -> AVSpeechUtterance {
        let line = AVSpeechUtterance(string: text)
        line.voice = resolvedVoice()
        line.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * options.rate))
        return line
    }
    /// 在当前句之后补足预排的句子（只排本章内的；跨章仍走 skip 重建）。
    private func enqueueAhead() {
        guard playing, options.provider == "system", let synth else { return }
        while lastQueued < position + Self.lookahead, sentences.indices.contains(lastQueued + 1) {
            lastQueued += 1
            let line = makeUtterance(sentences[lastQueued].text, sentence: lastQueued)
            queued[ObjectIdentifier(line)] = (line, lastQueued)
            synth.speak(line)
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            // 预排的下一句开始播放：只推进位置与进度，不打断合成器。
            guard let self, let book = self.book, self.playing, utterance !== self.utterance,
                  let index = self.queued[ObjectIdentifier(utterance)]?.index else { return }
            if let sleepUntil = self.sleepUntil, sleepUntil <= Date() { self.pause(reason: .sleep); self.setSleep(minutes: 0); return }
            self.performFollowMutation {
                self.clockTask?.cancel(); self.clockTask = nil
                self.utterance = utterance; self.position = index
                self.spokenOffset = 0; self.wordRange = nil; self.systemSlice = nil; self.systemPausedAt = nil
                self.onProgress?(book.id, self.chapter, index); self.updateNowPlaying()
                self.enqueueAhead()
            }
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.queued[ObjectIdentifier(utterance)] = nil
            guard self.utterance === utterance, self.playing else { return }
            // 后面还有预排的句子，合成器会接着读，由 didStart 推进位置。
            if self.queued.values.contains(where: { $0.index > self.position }) { return }
            self.utterance = nil
            self.seek(self.position + 1, emptyChapterDirection: 1)
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, player === self.audio, self.playing else { return }
            if flag { self.finishClip(player) } else { self.pause(reason: .failure); self.error = "音频播放中断，请重试。" }
        }
    }
    // MARK: - 锁屏 / 控制中心「正在播放」

    private var artwork: (id: String, value: MPMediaItemArtwork)?
    private var artworkTheme = AppThemeDirection.current

    func updateArtworkTheme(_ theme: AppThemeDirection) {
        guard artworkTheme != theme else { return }
        artworkTheme = theme
        artwork = nil
        if MPNowPlayingInfoCenter.default().nowPlayingInfo != nil { updateNowPlaying() }
    }

    private var lengths: (chapter: Int, count: Int, prefix: [Int])?
    /// 朗读没有真实时长：按每秒约 4.5 字（随语速缩放）估算，供锁屏进度条显示与拖动。
    private var charactersPerSecond: Double { 4.5 * Double(max(0.5, options.rate)) }
    /// 本章各句起点的累计字数（末项为全章字数），换章时重算。
    private var prefixLengths: [Int] {
        if let lengths, lengths.chapter == chapter, lengths.count == sentences.count { return lengths.prefix }
        var prefix = [0]; prefix.reserveCapacity(sentences.count + 1)
        for sentence in sentences { prefix.append(prefix[prefix.count - 1] + sentence.range.length) }
        lengths = (chapter, sentences.count, prefix); return prefix
    }
    private func seek(toEstimatedTime time: TimeInterval) {
        let prefix = prefixLengths
        guard prefix.count > 1 else { return }
        let target = Int(time * charactersPerSecond)
        let index = (prefix.lastIndex(where: { $0 <= target }) ?? 0)
        seek(min(index, sentences.count - 1))
    }
    private func artwork(for book: Book) -> MPMediaItemArtwork {
        if let artwork, artwork.id == book.id { return artwork.value }
        let original = book.coverData.flatMap(UIImage.init(data:))?.preparingThumbnail(of: CGSize(width: 600, height: 600))
        let image = original ?? (artworkTheme.collectionIndex == nil ? nil : UIImage(named: artworkTheme.artworkName)) ?? typographicCover(book)
        let value = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        artwork = (book.id, value); return value
    }
    /// 没有封面的书：书封色块 + 书名首字，与书架上的文字封面一致。
    private func typographicCover(_ book: Book) -> UIImage {
        let size = CGSize(width: 600, height: 600)
        return UIGraphicsImageRenderer(size: size).image { context in
            // Media artwork is cached independently from the current window appearance.
            let appearance = UserDefaults.standard.string(forKey: "app.appearance") ?? "system"
            let style: UIUserInterfaceStyle = appearance == "light" ? .light : appearance == "dark" ? .dark : .unspecified
            let traits = UITraitCollection(userInterfaceStyle: style)
            Theme.coverUIColor(book.color).resolvedColor(with: traits).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let glyph = String(book.title.prefix(1)) as NSString
            let font = UIFont(name: Theme.serifName, size: 260) ?? .systemFont(ofSize: 260)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(Theme.coverForeground(book.color))]
            let bounds = glyph.size(withAttributes: attributes)
            glyph.draw(at: CGPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2), withAttributes: attributes)
        }
    }
    private func updateNowPlaying() {
        guard let book else { return }
        let prefix = prefixLengths
        let total = Double(prefix.last ?? 0), spoken = Double(prefix[min(position, prefix.count - 1)])
        let hidden = isBookHidden?(book.id) == true
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: hidden ? "听页" : book.title,
            MPMediaItemPropertyArtist: hidden ? "" : book.author,
            MPMediaItemPropertyAlbumTitle: hidden ? "" : chapterTitle,
            MPMediaItemPropertyPlaybackDuration: total / charactersPerSecond,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: spoken / charactersPerSecond,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyChapterNumber: chapter,
            MPNowPlayingInfoPropertyChapterCount: chapterList.count
        ]
        if !hidden { info[MPMediaItemPropertyArtwork] = artwork(for: book) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

/// 只将可显示的音色资料传回主线程，所有请求共享同一次后台枚举。
@MainActor
enum SpeechVoiceCache {
    struct Voice: Sendable {
        let identifier: String
        let name: String
        let language: String
    }

    private(set) static var cached: [Voice]?
    private static var inFlight: Task<[Voice], Never>?

    static func name(for identifier: String) -> String? {
        cached?.first(where: { $0.identifier == identifier })?.name
            ?? UserDefaults.standard.string(forKey: "voice.label.system." + identifier)
    }

    static func rememberName(_ name: String, for identifier: String) {
        let key = "voice.label.system." + identifier
        let defaults = UserDefaults.standard
        if defaults.string(forKey: key) != name { defaults.set(name, forKey: key) }
    }

    static func load() async -> [Voice] {
        if let cached { return cached }
        if let inFlight { return await inFlight.value }
        let task = Task {
            let list = await Task.detached(priority: .userInitiated) {
                AVSpeechSynthesisVoice.speechVoices()
                    .filter { $0.language.hasPrefix("zh") || $0.language.hasPrefix("en") }
                    .map { Voice(identifier: $0.identifier, name: $0.name, language: $0.language) }
                    .sorted { $0.language + $0.name < $1.language + $1.name }
            }.value
            // 服务暂时返回空列表时保留现有缓存，稍后进入选择页可重试。
            if !list.isEmpty { cached = list }
            inFlight = nil
            return cached ?? []
        }
        inFlight = task
        return await task.value
    }
}

// MARK: - Azure 常用中文神经网络音色

enum AzureVoices {
    static let all: [CloudSpeech.Voice] = [
        .init(value: "zh-CN-XiaoxiaoNeural", label: "晓晓 · 女"),
        .init(value: "zh-CN-XiaoyiNeural", label: "晓伊 · 女"),
        .init(value: "zh-CN-XiaochenNeural", label: "晓辰 · 女"),
        .init(value: "zh-CN-XiaohanNeural", label: "晓涵 · 女"),
        .init(value: "zh-CN-XiaomoNeural", label: "晓墨 · 女"),
        .init(value: "zh-CN-XiaoqiuNeural", label: "晓秋 · 女"),
        .init(value: "zh-CN-XiaoruiNeural", label: "晓睿 · 女"),
        .init(value: "zh-CN-XiaoshuangNeural", label: "晓双 · 童声"),
        .init(value: "zh-CN-XiaoyanNeural", label: "晓颜 · 女"),
        .init(value: "zh-CN-XiaoyouNeural", label: "晓悠 · 童声"),
        .init(value: "zh-CN-XiaozhenNeural", label: "晓甄 · 女"),
        .init(value: "zh-CN-YunxiNeural", label: "云希 · 男"),
        .init(value: "zh-CN-YunjianNeural", label: "云健 · 男"),
        .init(value: "zh-CN-YunyangNeural", label: "云扬 · 男（播音）"),
        .init(value: "zh-CN-YunfengNeural", label: "云枫 · 男"),
        .init(value: "zh-CN-YunhaoNeural", label: "云皓 · 男"),
        .init(value: "zh-CN-YunyeNeural", label: "云野 · 男"),
        .init(value: "zh-CN-YunzeNeural", label: "云泽 · 男（老年）"),
        .init(value: "zh-TW-HsiaoChenNeural", label: "曉臻 · 女（台湾）"),
        .init(value: "zh-TW-YunJheNeural", label: "雲哲 · 男（台湾）"),
        .init(value: "zh-HK-HiuMaanNeural", label: "曉曼 · 女（粤语）"),
        .init(value: "zh-HK-WanLungNeural", label: "雲龍 · 男（粤语）"),
        .init(value: "en-US-AvaMultilingualNeural", label: "Ava · 女（多语言）"),
        .init(value: "en-US-AndrewMultilingualNeural", label: "Andrew · 男（多语言）"),
    ]
}

// MARK: - Google Gemini 预置音色（全部 30 种官方 Studio 音色）

enum GeminiVoices {
    static let all: [CloudSpeech.Voice] = [
        .init(value: "Kore", label: "Kore · 坚定"),
        .init(value: "Puck", label: "Puck · 轻快"),
        .init(value: "Zephyr", label: "Zephyr · 明亮"),
        .init(value: "Charon", label: "Charon · 沉稳"),
        .init(value: "Aoede", label: "Aoede · 舒缓"),
        .init(value: "Fenrir", label: "Fenrir · 激昂"),
        .init(value: "Leda", label: "Leda · 青春"),
        .init(value: "Orus", label: "Orus · 稳重"),
        .init(value: "Callirrhoe", label: "Callirrhoe · 随和"),
        .init(value: "Autonoe", label: "Autonoe · 清亮"),
        .init(value: "Enceladus", label: "Enceladus · 轻柔气声"),
        .init(value: "Iapetus", label: "Iapetus · 清晰"),
        .init(value: "Umbriel", label: "Umbriel · 从容"),
        .init(value: "Algieba", label: "Algieba · 顺滑"),
        .init(value: "Despina", label: "Despina · 柔滑"),
        .init(value: "Erinome", label: "Erinome · 清澈"),
        .init(value: "Algenib", label: "Algenib · 低沉沙哑"),
        .init(value: "Rasalgethi", label: "Rasalgethi · 播音"),
        .init(value: "Laomedeia", label: "Laomedeia · 明快"),
        .init(value: "Achernar", label: "Achernar · 柔和"),
        .init(value: "Alnilam", label: "Alnilam · 笃定"),
        .init(value: "Schedar", label: "Schedar · 平稳"),
        .init(value: "Gacrux", label: "Gacrux · 成熟"),
        .init(value: "Pulcherrima", label: "Pulcherrima · 直率"),
        .init(value: "Achird", label: "Achird · 亲切"),
        .init(value: "Zubenelgenubi", label: "Zubenelgenubi · 随性"),
        .init(value: "Vindemiatrix", label: "Vindemiatrix · 温润"),
        .init(value: "Sadachbia", label: "Sadachbia · 活泼"),
        .init(value: "Sadaltager", label: "Sadaltager · 博学"),
        .init(value: "Sulafat", label: "Sulafat · 温暖"),
    ]
    static let prebuiltIDs: Set<String> = Set(all.map(\.value))
}


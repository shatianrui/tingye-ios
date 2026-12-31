import Foundation
import CryptoKit

enum ReaderError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}

/// Preserve fields produced by other clients when a native client re-uploads a book.
enum JSONValue: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else { self = .array(try c.decode([JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
    var string: String? { if case .string(let v) = self { return v }; return nil }
    var int: Int? { if case .number(let v) = self, v.isFinite, v >= Double(Int.min), v < Double(Int.max) { return Int(v) }; return nil }
    var object: [String: JSONValue]? { if case .object(let v) = self { return v }; return nil }
    var array: [JSONValue]? { if case .array(let v) = self { return v }; return nil }
    var bool: Bool? { if case .bool(let v) = self { return v }; return nil }
}

struct Chapter: Codable, Equatable, Sendable {
    var fields: [String: JSONValue]
    var title: String { fields["title"]?.string ?? "正文" }
    var text: String { fields["text"]?.string ?? "" }
    /// 原书清洗文档的 HTML（构建 142 起的类型化访问器，替代各处直读 fields["document"]；
    /// 141 的块解析与目录插图取用都走这里，落盘结构不变）。
    var documentHTML: String? { fields["document"]?.object?["html"]?.string }
    /// 本章的原生图片引用（document 顺序）；nil = 未记录（与「记录了但为空」区分，调用方据此回退到 HTML 提取）。
    var nativeImageRefs: [String]? { fields["nativeImages"]?.array?.compactMap(\.string) }
    init(title: String, text: String, extras: [String: JSONValue] = [:]) {
        fields = extras; fields["title"] = .string(title); fields["text"] = .string(text)
    }
    init(from decoder: Decoder) throws { fields = try [String: JSONValue](from: decoder) }
    func encode(to encoder: Encoder) throws { try fields.encode(to: encoder) }
}

/// Only relative library paths are persisted. Missing/invalid metadata falls back to rebuilding JSON.
struct EPUBSource: Codable, Equatable, Sendable {
    enum Origin: String, Codable, Sendable { case imported, repaired }
    var relativePath: String
    var sha256: String
    var origin: Origin
    var mappingVersion: Int
    static let currentMappingVersion = 1
    static func path(_ id: String) -> String { "Publications/\(id)/source.epub" }
    func isValid(for id: String) -> Bool {
        Book.validID(id) && relativePath == Self.path(id)
            && sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil
            && mappingVersion > 0
    }
}

/// Owns a private copy made while the importer still has security-scoped access.
/// The last reference removes it on success, cancellation, or failure (including standalone importer tests).
final class EPUBSourceStaging: @unchecked Sendable {
    let directory: URL
    let url: URL
    let sha256: String
    init(copying source: URL) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-epub-" + UUID().uuidString)
        let url = directory.appendingPathComponent("source.epub")
        self.directory = directory; self.url = url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try FileManager.default.copyItem(at: source.resolvingSymlinksInPath(), to: url)
            sha256 = try PublicationDigest.file(url)
        } catch { try? FileManager.default.removeItem(at: directory); throw error }
    }
    deinit { try? FileManager.default.removeItem(at: directory) }
}

enum PublicationDigest {
    static func data(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func file(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

struct Book: Codable, Identifiable, Equatable, Sendable {
    struct ReaderAsset: Equatable, Sendable {
        let url: URL
        let sha256: String
        let mime: String

        private func check(_ actual: String) throws {
            guard actual == sha256 else {
                throw ReaderError.message(mime == "application/pdf"
                    ? "PDF 原件校验失败，请从备份恢复或重新导入。"
                    : "漫画页面校验失败，请从备份恢复或重新导入。")
            }
        }
        func verify() throws { try check(PublicationDigest.file(url)) }
        func verifiedData() throws -> Data {
            let data = try Data(contentsOf: url)
            try check(PublicationDigest.data(data))
            return data
        }
    }

    struct ReaderAssets: Equatable, Sendable {
        let pdf: ReaderAsset?
        let resources: [String: ReaderAsset]
    }

    /// Library-local URLs are only attached to reader/metadata snapshots, never encoded.
    var readerAssets: ReaderAssets? = nil
    var fields: [String: JSONValue] {
        didSet {
            if oldValue["chapters"] != fields["chapters"] { chapters = Self.chapters(in: fields) }
            if oldValue["pdf"] != fields["pdf"] { hasDecodablePDF = Self.hasDecodablePDF(in: fields) }
        }
    }
    /// 章节数组随 `fields` 更新一次性生成：界面每次刷新都会读它，现算会为几千章的书反复分配整个数组。
    private(set) var chapters: [Chapter]
    /// 缓存 PDF Base64 可解码性：路由每次 SwiftUI 渲染都会调用，避免反复解码整本多 MB PDF。
    private(set) var hasDecodablePDF: Bool
    private static func chapters(in fields: [String: JSONValue]) -> [Chapter] {
        (fields["chapters"]?.array ?? []).compactMap { $0.object.map { Chapter(fields: $0) } }
    }
    private static func pdfData(in fields: [String: JSONValue]) -> Data? {
        guard let raw = fields["pdf"]?.string, !raw.hasPrefix("tingye-file:") else { return nil }
        return Data(base64Encoded: raw, options: .ignoreUnknownCharacters)
    }
    private static func hasDecodablePDF(in fields: [String: JSONValue]) -> Bool { pdfData(in: fields) != nil }
    var id: String { fields["id"]?.string ?? "" }
    var title: String { fields["title"]?.string ?? "未命名" }
    var author: String { fields["author"]?.string ?? "佚名" }
    var format: String { fields["format"]?.string ?? "TXT" }
    var epubSource: EPUBSource? {
        get {
            guard let raw = fields["epubSource"], let data = try? JSONEncoder().encode(raw),
                  let source = try? JSONDecoder().decode(EPUBSource.self, from: data), source.isValid(for: id) else { return nil }
            return source
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue),
               let raw = try? JSONDecoder().decode(JSONValue.self, from: data) { fields["epubSource"] = raw }
            else { fields.removeValue(forKey: "epubSource") }
        }
    }
    var color: String { fields["color"]?.string ?? "green" }
    var sample: Bool { fields["sample"]?.bool ?? id.hasPrefix("sample-") }
    var pdf: Data? { Self.pdfData(in: fields) }
    var isPDF: Bool { fields["pdf"] != nil }
    /// 全书资源表（key → data: URL 字符串），与 resourceData(_:) 同源；供仍需整表取用的调用方。
    var resourceMap: [String: JSONValue] { fields["resources"]?.object ?? [:] }
    var coverData: Data? {
        guard let ref = fields["cover"]?.string else { return nil }
        if let asset = readerAsset(for: ref) { return try? asset.verifiedData() }
        return resourceData(ref)
    }
    func readerAsset(for ref: String) -> ReaderAsset? {
        readerAssets?.resources[ref.replacingOccurrences(of: "tingye-resource:", with: "")]
    }
    func hydratedForBackup() throws -> Book {
        guard let readerAssets else { return self }
        var book = self
        if let asset = readerAssets.pdf {
            book.fields["pdf"] = .string(try asset.verifiedData().base64EncodedString())
        }
        if !readerAssets.resources.isEmpty {
            var resources = resourceMap
            for (key, asset) in readerAssets.resources {
                resources[key] = .string("data:\(asset.mime);base64," + (try asset.verifiedData().base64EncodedString()))
            }
            book.fields["resources"] = .object(resources)
        }
        book.readerAssets = nil
        return book
    }
    func resourceData(_ ref: String) -> Data? {
        let key = ref.replacingOccurrences(of: "tingye-resource:", with: "")
        let raw = fields["resources"]?.object?[key]?.string ?? ref
        guard raw.hasPrefix("data:image/"), let comma = raw.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(raw[raw.index(after: comma)...]), options: .ignoreUnknownCharacters)
    }
    init(id: String = UUID().uuidString.lowercased(), title: String, author: String = "佚名", format: String, chapters: [Chapter], extras: [String: JSONValue] = [:]) {
        var values = extras
        values["id"] = .string(id); values["title"] = .string(title); values["author"] = .string(author)
        values["format"] = .string(format); values["chapters"] = .array(chapters.map { .object($0.fields) })
        fields = values; self.chapters = chapters; self.hasDecodablePDF = Self.hasDecodablePDF(in: values)
    }
    init(from decoder: Decoder) throws {
        let values = try [String: JSONValue](from: decoder)
        fields = values; chapters = Self.chapters(in: values); hasDecodablePDF = Self.hasDecodablePDF(in: values)
    }
    func encode(to encoder: Encoder) throws { try fields.encode(to: encoder) }
    func validated() throws -> Book {
        guard Self.validID(id), fields["title"]?.string != nil,
              let raw = fields["chapters"]?.array, !raw.isEmpty,
              raw.allSatisfy({ $0.object?["title"]?.string != nil && $0.object?["text"]?.string != nil }) else {
            throw ReaderError.message("书籍格式无效。")
        }
        return self
    }
    static func validID(_ value: String) -> Bool { value.range(of: "^[a-zA-Z0-9_-]{1,100}$", options: .regularExpression) != nil }
}

private extension Chapter { init(fields: [String: JSONValue]) { self.fields = fields } }

/// Readium 式文本锚点（构建 142，借 Locator 模型）：与「章 + 句序号」坐标并存的可选校验信息。
/// quote 是所在句全文（上限 120 字，超出截断）；before / after 各取相邻至多两句拼接后
/// 截取的上下文（上限 40 字：before 取尾段、after 取首段），多处同文时用于消歧。
/// 坐标仍是主定位；锚点只在坐标处的句子与 quote 不一致时介入重定位，全部失败回落坐标。
/// 旧数据没有此字段：一律 Optional 解码 + nil 容忍，nil = 按旧行为只用坐标。
struct TextAnchor: Codable, Equatable, Sendable {
    var quote: String
    var before: String?
    var after: String?
    static let quoteLimit = 120
    static let contextLimit = 40
}

extension ShelfEntry {
    /// 显示/恢复用的阅读位置：听书与阅读取时间戳更新者。
    /// 闭卷听书（播放器/后台）只写 listeningProgress；下次翻开书时以它为准，
    /// 保证「下次显示的阅读进度 = 上次朗读记忆到的位置」。回调本身仍保持独立轻量。
    var displayProgress: ReadingProgress {
        if let listening = listeningProgress, listening.updatedAt > progress.updatedAt { return listening }
        return progress
    }
}

struct ReadingProgress: Codable, Equatable, Sendable {
    var chapter = 0
    /// Cross-platform protocol uses sentence index, not UTF-16 character offset.
    var position = 0
    var updatedAt: Double = 0
    /// 文本锚点（构建 142）：旧目录 / 旧备份无此字段，解码为 nil。
    var anchor: TextAnchor? = nil
    @StoredLocator var locator: JSONValue? = nil
    var locatorVersion: Int? = nil
    var publicationRevision: String? = nil
    static var now: Double { Date().timeIntervalSince1970 * 1000 }
}
struct Bookmark: Codable, Identifiable, Sendable {
    var id = UUID()
    var chapter: Int
    var position: Int
    var excerpt: String
    /// 文本锚点（构建 142）：旧数据为 nil。
    var anchor: TextAnchor? = nil
    @StoredLocator var locator: JSONValue? = nil
    var locatorVersion: Int? = nil
    var publicationRevision: String? = nil
    var date = Date()
}
/// 每版章节句数的累计表。只在句数索引构建/变化时计算，书架每行读取为 O(1)。
struct SentenceCountIndex: Codable, Equatable, Sendable {
    /// 长度始终为章数 + 1；cumulative[i] 是前 i 章的加权句数（空章占一格）。
    let cumulative: [Int]
    init(counts: [Int]) {
        var values = [0]
        values.reserveCapacity(counts.count + 1)
        for count in counts {
            // 磁盘读出的 count 未校验，饱和加法避免 Int 溢出 trap。
            let next = values[values.count - 1]
            let weight = count > 0 ? count : 1
            values.append(next > Int.max - weight ? Int.max : next + weight)
        }
        cumulative = values
    }
}

struct ShelfEntry: Codable, Identifiable, Sendable {
    var id: String
    var title: String
    var author: String
    var format: String
    var color: String
    var sample: Bool
    var local: Bool
    var chapterCount: Int
    /// Local derived index; never added to the cross-platform BackupPacket.
    var sentenceCounts: [Int]? {
        didSet { sentenceCountIndex = sentenceCounts.map(SentenceCountIndex.init(counts:)) }
    }
    /// sentenceCounts 的派生缓存；旧目录缺省时由 AppModel 一次性补齐，不走每行重算。
    var sentenceCountIndex: SentenceCountIndex? = nil
    // 派生累计表不写入目录/备份，避免每章句数被重复保存；启动时从 sentenceCounts 线性重建一次。
    private enum CodingKeys: String, CodingKey {
        case id, title, author, format, color, sample, local, chapterCount, sentenceCounts, contentIdentity
        case progress, finishedAt, listeningProgress, lastReadAt, snapshotRevision, cloudRevision, backupAt
        case bookmarks, group, hidden, highlights, addedAt, lastActivity, hasListened, intro
    }
    /// 内容版本另存于本机目录，区分书名、作者、格式恰好相同的不同版本。旧目录按需补齐。
    var contentIdentity: String?
    static func identity(for book: Book) -> String? {
        if let source = book.epubSource { return source.sha256.lowercased() }
        // 不把 PDF、图片或封面再编码成大块 Data。没有可靠版本时沿用旧记录。
        guard ["TXT", "TEXT", "MD", "MARKDOWN"].contains(book.format.uppercased()) else { return nil }
        var hash = SHA256()
        for chapter in book.chapters {
            for part in [chapter.title, chapter.text] {
                hash.update(data: Data("\(part.utf8.count):".utf8))
                hash.update(data: Data(part.utf8))
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    var progress: ReadingProgress
    /// 仅由用户显式完成/撤销维护；百分比到 99.5% 不自动写成读完。
    /// 可选解码兼容旧目录与旧备份，旧数据一律保持 nil。
    var finishedAt: Date?
    var isFinished: Bool { finishedAt != nil }
    /// 听书只更新这份本机位置；progress 始终是阅读与跨设备续读的位置。
    /// 旧目录没有此字段，首次听书沿用旧进度，不丢失历史位置。
    var listeningProgress: ReadingProgress?
    /// 最近主动翻开阅读的时间，不会被后台朗读刷新。
    var lastReadAt: Double?
    var snapshotRevision: String?
    var cloudRevision: String?
    var backupAt: Double?
    var bookmarks: [Bookmark]
    // 以下为本机书库整理字段，全部可选：旧书库与旧备份照常解码，跨端 BackupPacket 协议不变。
    /// 分组路径，多级用「/」分隔，如「科幻/阿西莫夫」；nil 表示未分组
    var group: String?
    /// 隐藏书籍：只在解锁隐藏模式后显示
    var hidden: Bool?
    /// 划线与笔记（句级坐标，与阅读进度同一套「章 + 句序号」）
    var highlights: [Highlight]?
    /// 加入书库的时间（毫秒），用于排序；旧书为 nil
    var addedAt: Double?
    /// 上次主动使用的方式，只存本机目录，不改变跨端进度协议。
    var lastActivity: ReadingActivity?
    var hasListened: Bool?
    /// 缓存书籍简介，避免打开详情页时为了读简介反序列化上百 MB 的整书 JSON
    var intro: String?
    init(book: Book, progress: ReadingProgress = .init()) {
        id = book.id; title = book.title; author = book.author; format = book.format; color = book.color
        sample = book.sample; local = true; chapterCount = book.chapters.count; self.progress = progress; bookmarks = []
        contentIdentity = Self.identity(for: book)
        let counts = book.chapters.map { Sentence.split($0.text).count }
        sentenceCounts = counts
        sentenceCountIndex = SentenceCountIndex(counts: counts)
        addedAt = ReadingProgress.now
        intro = [book.fields["description"]?.string, book.fields["intro"]?.string]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
    var isHidden: Bool { hidden == true }
    var notes: [Highlight] { highlights ?? [] }
    /// 漫画：CBZ / CBT 等图片压缩包导入的书，在书库「漫画」页显示，以图片翻页阅读
    /// （CBR / CB7 已登记识别，解码接入后导入的书同样按此归类）
    var isComic: Bool { ["CBZ", "CBT", "CBR", "CB7"].contains(format.uppercased()) }
    /// 旧目录首次进入内存时调用；不在冷启动阶段逐本读原书。
    mutating func rebuildSentenceCountIndexIfNeeded() {
        if sentenceCountIndex?.cumulative.count != (sentenceCounts.map { $0.count + 1 }) {
            sentenceCountIndex = sentenceCounts.map(SentenceCountIndex.init(counts:))
        }
    }
}

enum ReadingActivity: String, Codable, Sendable { case reading, listening }

/// 阅读始终是主要动作，听书状态仅用于辅助入口的文案。
struct ResumeActions: Equatable {
    let started: Bool
    let lastActivity: ReadingActivity
    let hasListened: Bool
    let playing: Bool
    var prefersListening: Bool { false }
    var readingTitle: String { started ? "继续阅读" : "开始阅读" }
    var listeningTitle: String { playing ? "暂停朗读" : hasListened ? "继续听" : started ? "听这本书" : "开始听书" }
}

struct AppNotice: Identifiable {
    let id = UUID()
    let text: String
    var importResults = false
}

/// 导入只报告实际完成的文件；不持有临时 URL 或超出授权期限的文件访问权限。
struct ImportItem: Identifiable {
    enum State: Equatable {
        case waiting, importing, imported(String), failed(String)
        var finished: Bool {
            switch self { case .imported, .failed: true; default: false }
        }
    }
    let id = UUID()
    let name: String
    var state: State = .waiting
    /// 仍沿用 imported 状态兼容既有结果 UI；报告会明确说明没有重复写书。
    var skippedExistingID: String?
}
struct ImportReport: Identifiable {
    let id = UUID()
    var items: [ImportItem]
    var completed: Int { items.filter { $0.state.finished }.count }
    var successes: Int { items.filter { if case .imported = $0.state { true } else { false } }.count }
    var failures: Int { items.filter { if case .failed = $0.state { true } else { false } }.count }
    var skipped: Int { items.filter { $0.skippedExistingID != nil }.count }
    var finished: Bool { !items.isEmpty && completed == items.count }
    var summary: String {
        if !finished { return "正在导入 \(completed) / \(items.count) 个文件" }
        if skipped == 0 { return failures == 0 ? "已导入 \(successes) 个文件" : "已导入 \(successes) 个，\(failures) 个失败" }
        let added = successes - skipped
        var parts = ["已导入 \(added) 个"]
        if skipped > 0 { parts.append("跳过 \(skipped) 个相同文件（已在书架）") }
        if failures > 0 { parts.append("\(failures) 个失败") }
        return parts.joined(separator: "，")
    }
}

/// 一段划线：从 `start` 句到 `end` 句（含），可附笔记。
struct Highlight: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var chapter: Int
    var start: Int
    var end: Int
    var text: String
    /// 起始句的文本锚点（构建 142）：旧数据为 nil。
    var anchor: TextAnchor? = nil
    @StoredLocator var locator: JSONValue? = nil
    var locatorVersion: Int? = nil
    var publicationRevision: String? = nil
    /// yellow / clay / blue / pink / purple；旧 green 保留兼容。
    var color: String = "yellow"
    /// background（浅底）/ underline（直线）/ wavy（波浪线）
    var style: String = "background"
    var note: String?
    var date = Date()
    /// 不构造 Range：损坏数据 start > end 时 `start...end` 会直接 trap。
    func contains(chapter other: Int, sentence: Int) -> Bool {
        chapter == other && sentence >= start && sentence <= end
    }
    /// 范围是否自洽（start <= end 且非负），损坏数据在入库/渲染前先用它过滤。
    var hasValidRange: Bool { start >= 0 && end >= start }
}

/// 一次阅读或听书：同一本书连续活动合并为一条，间隔超过 3 分钟另起一条。
struct ReadingSession: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var bookID: String
    var title: String
    var start: Date
    var end: Date
    var seconds: Double
    var listening: Bool
}

struct BackupPacket: Codable, Sendable {
    var format = "tingye-backup"
    var version = 2
    var book: Book
    var progress: ReadingProgress
    var epubAttachment: EPUBBackupAttachment? = nil
    func validated(id: String) throws -> BackupPacket {
        _ = try book.validated()
        guard format == "tingye-backup", version == 2, book.id == id,
              progress.chapter >= 0, progress.chapter < book.chapters.count, progress.position >= 0,
              progress.updatedAt.isFinite, progress.updatedAt >= 0 else { throw ReaderError.message("备份内容或阅读位置无效。") }
        return self
    }
}
struct Sentence: Identifiable, Equatable, Sendable {
    var id: Int
    var text: String
    var range: NSRange
    private static let sentenceRegex = try! NSRegularExpression(pattern: #"[^。！？.!?\n\r]+[。！？.!?]+[”’」』"]?|[^。！？.!?\n\r]+(?:\n|$)"#)
    private static let chunkRegex = try! NSRegularExpression(pattern: #".{1,180}(?:[，,；;：:]|$)|.{1,180}"#)
    static func split(_ text: String) -> [Sentence] {
        let source = text as NSString
        var output: [Sentence] = []
        for match in sentenceRegex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let raw = source.substring(with: match.range)
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let local = (raw as NSString).range(of: trimmed)
            let base = match.range.location + local.location
            if trimmed.utf16.count > 260 {
                for part in chunkRegex.matches(in: trimmed, range: NSRange(location: 0, length: trimmed.utf16.count)) {
                    output.append(Sentence(id: output.count, text: (trimmed as NSString).substring(with: part.range), range: NSRange(location: base + part.range.location, length: part.range.length)))
                }
            } else { output.append(Sentence(id: output.count, text: trimmed, range: NSRange(location: base, length: trimmed.utf16.count))) }
        }
        return output
    }
    static func index(at offset: Int, in sentences: [Sentence]) -> Int {
        sentences.lastIndex(where: { $0.range.location <= offset }) ?? 0
    }
}

/// 锚点的生成与解析（构建 142）：坐标优先、锚点校验、文本重定位、回落钳制坐标。
/// 全部是纯函数：解析失败的最坏结果与构建 141 的旧行为完全一致（钳制后的原坐标），
/// 因此任何一本书都不会因为锚点而打不开或跳错到比旧行为更差的位置。
enum Locator {
    /// 从一章的句子列表为第 index 句生成锚点；越界或空句返回 nil（调用方存 nil 即旧行为）。
    static func anchor(in sentences: [Sentence], at index: Int) -> TextAnchor? {
        guard sentences.indices.contains(index) else { return nil }
        let quote = String(sentences[index].text.prefix(TextAnchor.quoteLimit))
        guard !quote.isEmpty else { return nil }
        var before: String?
        if index > 0 {
            let joined = sentences[max(0, index - 2)..<index].map(\.text).joined()
            if !joined.isEmpty { before = String(joined.suffix(TextAnchor.contextLimit)) }
        }
        var after: String?
        if index + 1 < sentences.count {
            let joined = sentences[(index + 1)..<min(sentences.count, index + 3)].map(\.text).joined()
            if !joined.isEmpty { after = String(joined.prefix(TextAnchor.contextLimit)) }
        }
        return TextAnchor(quote: quote, before: before, after: after)
    }

    /// quote 可能被截断到 120 字、句子也可能被分块切分，故前缀互含即视为同一句。
    private static func matches(_ text: String, quote: String) -> Bool {
        guard !text.isEmpty, !quote.isEmpty else { return false }
        return text == quote || text.hasPrefix(quote) || quote.hasPrefix(text)
    }

    /// 前后文吻合度：某一侧完整吻合记 2 分（before 取尾段比对、after 取首段比对）。
    private static func contextScore(at index: Int, anchor: TextAnchor, in sentences: [Sentence]) -> Int {
        var score = 0
        if let before = anchor.before, !before.isEmpty, index > 0 {
            let prev = sentences[max(0, index - 2)..<index].map(\.text).joined()
            if !prev.isEmpty, prev.hasSuffix(before) || before.hasSuffix(prev) { score += 2 }
        }
        if let after = anchor.after, !after.isEmpty, index + 1 < sentences.count {
            let next = sentences[(index + 1)..<min(sentences.count, index + 3)].map(\.text).joined()
            if !next.isEmpty, next.hasPrefix(after) || after.hasPrefix(next) { score += 2 }
        }
        return score
    }

    /// 解析一句在本章中的下标：
    /// 1) 坐标处句子与 quote 一致 → 用坐标；2) quote 在本章唯一出现 → 用该处；
    /// 3) 多处同文 → 前后文打分消歧（同分取离原坐标最近）；4) quote 已不存在 →
    /// 只靠上下文找吻合处（至少一侧完整吻合才认）；5) 全部失败 → 回落钳制后的原坐标。
    static func resolve(position: Int, anchor: TextAnchor?, in sentences: [Sentence]) -> Int {
        guard !sentences.isEmpty else { return 0 }
        let clamped = min(max(0, position), sentences.count - 1)
        guard let anchor, !anchor.quote.isEmpty else { return clamped }
        if matches(sentences[clamped].text, quote: anchor.quote) { return clamped }
        let hits = sentences.indices.filter { matches(sentences[$0].text, quote: anchor.quote) }
        if !hits.isEmpty {
            var best = hits[0], bestScore = contextScore(at: hits[0], anchor: anchor, in: sentences)
            for hit in hits.dropFirst() {
                let score = contextScore(at: hit, anchor: anchor, in: sentences)
                if score > bestScore || (score == bestScore && abs(hit - clamped) < abs(best - clamped)) { best = hit; bestScore = score }
            }
            return best
        }
        var best: Int?
        var bestScore = 0
        for index in sentences.indices {
            let score = contextScore(at: index, anchor: anchor, in: sentences)
            guard score >= 2 else { continue }
            if score > bestScore || (score == bestScore && best.map { abs(index - clamped) < abs($0 - clamped) } == true) {
                best = index; bestScore = score
            }
        }
        return best ?? clamped
    }

    /// 按章缓存分句结果的批量解析上下文（修书 / 同 ID 替换时整本重定位用，避免同章反复分句）。
    private static func splitter(for book: Book) -> (Int) -> [Sentence] {
        var cache: [Int: [Sentence]] = [:]
        return { index in
            if let cached = cache[index] { return cached }
            let value = book.chapters.indices.contains(index) ? Sentence.split(book.chapters[index].text) : []
            cache[index] = value
            return value
        }
    }

    /// 进度重定位：章号先钳制，再在本章内按锚点解析句号；位置实际移动过时按新位置重建锚点，
    /// 使下一次校验仍有据可依。无锚点时只钳制，与旧行为一致。
    static func resolve(_ progress: ReadingProgress, in book: Book) -> ReadingProgress {
        guard !book.chapters.isEmpty else { return progress }
        var next = progress
        next.chapter = min(max(0, progress.chapter), book.chapters.count - 1)
        let sentences = Sentence.split(book.chapters[next.chapter].text)
        next.position = resolve(position: progress.position, anchor: progress.anchor, in: sentences)
        if next.chapter != progress.chapter || next.position != progress.position {
            next.anchor = anchor(in: sentences, at: next.position) ?? progress.anchor
        }
        return next
    }

    static func resolve(_ bookmark: Bookmark, in book: Book) -> Bookmark {
        guard !book.chapters.isEmpty else { return bookmark }
        var next = bookmark
        next.chapter = min(max(0, bookmark.chapter), book.chapters.count - 1)
        let sentences = Sentence.split(book.chapters[next.chapter].text)
        next.position = resolve(position: bookmark.position, anchor: bookmark.anchor, in: sentences)
        if next.chapter != bookmark.chapter || next.position != bookmark.position {
            next.anchor = anchor(in: sentences, at: next.position) ?? bookmark.anchor
        }
        return next
    }

    /// 划线在给定句子列表上的重定位（渲染时内存修正与整本回写共用）：先解起始句，
    /// 结束句按原跨度平移并钳制；存有全文（text）时再校验拼接文本，不一致则逐个
    /// quote 候选试跨度，找到全文吻合的一组才采纳。章不存在 / 本章无句时原样返回，
    /// 由渲染侧既有的越界丢弃逻辑兜底（与旧行为一致）。
    static func resolve(_ highlight: Highlight, sentences: [Sentence]) -> Highlight {
        guard !sentences.isEmpty else { return highlight }
        var next = highlight
        // 损坏数据（end=Int.max / start 为负）直接相减会溢出 trap；先用 wrapping 减再钳制到章长。
        let span = min(max(0, highlight.end &- highlight.start), sentences.count)
        var start = resolve(position: highlight.start, anchor: highlight.anchor, in: sentences)
        var end = min(start + span, sentences.count - 1)
        if !highlight.text.isEmpty, let anchor = highlight.anchor, !anchor.quote.isEmpty,
           sentences[start...end].map(\.text).joined() != highlight.text {
            for hit in sentences.indices where matches(sentences[hit].text, quote: anchor.quote) {
                let candidateEnd = min(hit + span, sentences.count - 1)
                if sentences[hit...candidateEnd].map(\.text).joined() == highlight.text { start = hit; end = candidateEnd; break }
            }
        }
        next.start = start; next.end = end
        if start != highlight.start || end != highlight.end {
            next.anchor = anchor(in: sentences, at: start) ?? highlight.anchor
        }
        return next
    }

    static func resolve(_ highlight: Highlight, in book: Book) -> Highlight {
        guard book.chapters.indices.contains(highlight.chapter) else { return highlight }
        return resolve(highlight, sentences: Sentence.split(book.chapters[highlight.chapter].text))
    }

    /// 整本批量重定位（修书成功 / 同 ID 书被替换后回写）：按章缓存分句，逐条解析。
    /// 无锚点的旧条目原样保留（与构建 141 修书时「不动书签/划线」的行为一致），
    /// 只有带锚点的条目才写入重定位结果，避免把旧数据钳制到错误位置后永久落盘。
    static func relocated(_ bookmarks: [Bookmark], in book: Book) -> [Bookmark] {
        guard !book.chapters.isEmpty else { return bookmarks }
        let split = splitter(for: book)
        return bookmarks.map { mark in
            guard mark.anchor != nil else { return mark }
            var next = mark
            next.chapter = min(max(0, mark.chapter), book.chapters.count - 1)
            let sentences = split(next.chapter)
            next.position = resolve(position: mark.position, anchor: mark.anchor, in: sentences)
            if next.chapter != mark.chapter || next.position != mark.position {
                next.anchor = anchor(in: sentences, at: next.position) ?? mark.anchor
            }
            return next
        }
    }

    static func relocated(_ highlights: [Highlight], in book: Book) -> [Highlight] {
        let split = splitter(for: book)
        return highlights.map { item in
            guard item.anchor != nil, book.chapters.indices.contains(item.chapter) else { return item }
            return resolve(item, sentences: split(item.chapter))
        }
    }
}

enum Integrity {
    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func encoder() -> JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return e }
}

// MARK: - TXT 重新分章（TY-12）：先预览、后一次性事务提交

/// 重新分章计划：previewResplit 只读计算生成，丢弃即取消，磁盘不落任何痕迹。
/// unmapped > 0 时 commitResplit 必须抛错，绝不有损提交；提交用 prepareImport/commitImport
/// 把新书与目录放进同一个事务，中途失败整体回滚。
struct TXTResplitPlan: Identifiable, Sendable {
    let id = UUID()
    let bookID: String
    /// 人话预览：规则 + 每章最大字数 + 旧章数 → 新章数 + 迁移统计。
    let summary: String
    let oldChapterCount: Int
    let newChapterCount: Int
    /// 精确迁移的书签 / 划线数量（含坐标恰好不变的）。
    let movedBookmarks: Int
    let movedHighlights: Int
    /// 无法精确匹配的读听位置与标注总数（含跨章划线）；> 0 禁止提交。
    let unmapped: Int
    /// 新章节的书（chapters 与 nativeReadChapters 已更新），提交时整体 staged。
    let replacement: Book
    /// 迁移后的目录条目：书签 / 划线 / 读听位置 / 句数 / 内容版本全部落到新坐标。
    let migrated: ShelfEntry
    /// 预览时的条目快照：提交时做代际校验，预览后书被改动则拒绝。
    let baseEntry: ShelfEntry
    /// 旧章 → 新章（该章首句落点）；空章沿用相邻章，供预览与兜底。
    let chapterMap: [Int: Int]
    /// 无法匹配项的人话描述（限量，供报错展示）。
    let unmappedDetails: [String]
}

/// 纯函数重建与对齐引擎：不碰磁盘、不碰主线程状态，可在后台任务与测试里直接调用。
/// 思路：按旧版口径把章节拼回原文（记录被重新插入的标题），用当前规则切出新章，
/// 再把「旧章句流」与「新章标题标记 + 句流」按原文顺序双指针对齐：
/// 句子全文相等 → 精确映射；旧句成为新章标题 → 映射到该章开头；
/// 重插标题（无论成为新标题还是落入正文）→ 跳过，不参与内容对齐，多次分章不累积标题；
/// 任何对不上的句子（如超长段落被截断）之后的旧句全部视为未匹配，宁可报错不有损。
enum TXTResplitter {
    /// 与旧版 resplit 相同的拼回口径；insertedTitles 记录被重新插入的标题行。
    static func reconstruct(_ book: Book) -> (source: String, insertedTitles: Set<String>) {
        var inserted: Set<String> = []
        var parts: [String] = []
        for chapter in book.chapters {
            if chapter.title == book.title || chapter.title == "卷首" {
                parts.append(chapter.text)
            } else {
                parts.append(chapter.title + "\n" + chapter.text)
                inserted.insert(key(chapter.title))
            }
        }
        return (parts.joined(separator: "\n"), inserted)
    }

    /// 标题比较键：去首尾空白、去 Markdown # 前缀（与 splitByHeadings 的标题口径一致）。
    private static func key(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
    }

    static func makePlan(book: Book, entry: ShelfEntry, rule: NSRegularExpression?, maxLength: Int, customRule: Bool) throws -> TXTResplitPlan {
        guard book.format.uppercased() == "TXT" else { throw ReaderError.message("只有 TXT 书籍可以重新分章。") }
        let (source, insertedTitles) = reconstruct(book)
        let chapters = BookImporter.splitText(source, title: book.title, rule: rule, maxLength: maxLength)
        guard !chapters.isEmpty else { throw ReaderError.message("重新分章没有得到任何章节。") }

        struct OldRef { let chapter: Int; let position: Int; let text: String }
        struct NewRef { let chapter: Int; let position: Int; let text: String; let isTitle: Bool }
        var oldStream: [OldRef] = []
        var oldSentences: [[Sentence]] = []
        for (c, chapter) in book.chapters.enumerated() {
            let sentences = Sentence.split(chapter.text)
            oldSentences.append(sentences)
            for (i, sentence) in sentences.enumerated() { oldStream.append(OldRef(chapter: c, position: i, text: sentence.text)) }
        }
        var newStream: [NewRef] = []
        var newSentences: [[Sentence]] = []
        for (d, chapter) in chapters.enumerated() {
            newStream.append(NewRef(chapter: d, position: 0, text: chapter.title, isTitle: true))
            let sentences = Sentence.split(chapter.text)
            newSentences.append(sentences)
            for (j, sentence) in sentences.enumerated() { newStream.append(NewRef(chapter: d, position: j, text: sentence.text, isTitle: false)) }
        }

        var map: [Int: [Int: (chapter: Int, position: Int)]] = [:]
        var sources: [Int: Set<Int>] = [:]
        var i = 0, j = 0
        while i < oldStream.count && j < newStream.count {
            let old = oldStream[i], new = newStream[j]
            if !new.isTitle && old.text == new.text {
                map[old.chapter, default: [:]][old.position] = (new.chapter, new.position)
                sources[new.chapter, default: []].insert(old.chapter)
                i += 1; j += 1
            } else if new.isTitle && key(old.text) == key(new.text) {
                // 旧正文里的标题行成为新章标题：引用落到该章开头。
                map[old.chapter, default: [:]][old.position] = (new.chapter, 0)
                sources[new.chapter, default: []].insert(old.chapter)
                i += 1; j += 1
            } else if new.isTitle && (insertedTitles.contains(key(new.text)) || new.text == book.title || new.text == "卷首"
                || new.text.range(of: #"^.*（\d+）$"#, options: .regularExpression) != nil) {
                // 标题来自重插的旧标题或合成标题（卷首 / 书名 / 超长分块编号），不是旧正文内容。
                j += 1
            } else if !new.isTitle && insertedTitles.contains(key(new.text)) {
                // 重插的标题行未匹配新规则而落入正文：跳过，避免污染内容对齐。
                j += 1
            } else {
                // 无法精确对齐（例如超长段落被截断）：其后旧句全部按未匹配处理。
                break
            }
        }

        // 旧章 → 新章兜底映射：取该章首个有映射句子的落点；空章沿用前一章的落点。
        var chapterMap: [Int: Int] = [:]
        var last = 0
        for c in book.chapters.indices {
            if let first = map[c]?.min(by: { $0.key < $1.key })?.value.chapter {
                last = first; chapterMap[c] = first
            } else {
                chapterMap[c] = min(last, chapters.count - 1)
            }
        }

        var unmapped = 0
        var unmappedDetails: [String] = []
        func fail(_ text: String) {
            unmapped += 1
            if unmappedDetails.count < 8 { unmappedDetails.append(text) }
        }
        func locate(_ chapter: Int, _ position: Int, label: String) -> (chapter: Int, position: Int)? {
            if let hit = map[chapter]?[position] { return hit }
            if oldSentences.indices.contains(chapter), oldSentences[chapter].isEmpty { return (chapterMap[chapter] ?? 0, 0) }
            fail("\(label)（第\(chapter + 1)章第\(position + 1)句）无法在新章节中精确匹配")
            return nil
        }
        func move(_ value: ReadingProgress, label: String) -> ReadingProgress {
            var next = value
            guard let hit = locate(value.chapter, value.position, label: label) else {
                next.chapter = min(max(0, value.chapter), chapters.count - 1)
                next.position = max(0, value.position)
                return next
            }
            next.chapter = hit.chapter; next.position = hit.position
            next.anchor = Locator.anchor(in: newSentences[hit.chapter], at: hit.position) ?? value.anchor
            return next
        }

        var migrated = entry
        migrated.progress = move(entry.progress, label: "阅读位置")
        if let listening = entry.listeningProgress { migrated.listeningProgress = move(listening, label: "听书位置") }
        var movedBookmarks = 0
        migrated.bookmarks = entry.bookmarks.map { mark in
            var next = mark
            guard let hit = locate(mark.chapter, mark.position, label: "书签「\(mark.excerpt.prefix(12))」") else {
                next.chapter = min(max(0, mark.chapter), chapters.count - 1)
                return next
            }
            next.chapter = hit.chapter; next.position = hit.position
            next.anchor = Locator.anchor(in: newSentences[hit.chapter], at: hit.position) ?? mark.anchor
            movedBookmarks += 1
            return next
        }
        var movedHighlights = 0
        if let highlights = entry.highlights {
            migrated.highlights = highlights.map { item in
                var next = item
                guard item.end >= item.start, let head = map[item.chapter]?[item.start] else {
                    fail("划线（第\(item.chapter + 1)章第\(item.start + 1)–\(item.end + 1)句）无法精确匹配")
                    return next
                }
                // 整段每一句都必须连续落在同一新章，否则是跨章划线，拒绝有损提交。
                var contiguous = true
                for k in item.start...item.end {
                    guard let hit = map[item.chapter]?[k], hit.chapter == head.chapter, hit.position == head.position + (k - item.start) else {
                        contiguous = false; break
                    }
                }
                guard contiguous else {
                    fail("划线（第\(item.chapter + 1)章第\(item.start + 1)–\(item.end + 1)句）跨越新章节，无法整段保留")
                    return next
                }
                next.chapter = head.chapter; next.start = head.position; next.end = head.position + (item.end - item.start)
                next.anchor = Locator.anchor(in: newSentences[head.chapter], at: head.position) ?? item.anchor
                movedHighlights += 1
                return next
            }
        }

        // 已读章标记不再整段清除：新章的全部句子都来自已读旧章时才标记已读，宁缺毋滥。
        let marked = Set(book.fields["nativeReadChapters"]?.array?.compactMap(\.int) ?? [])
        var replacement = book
        replacement.fields["chapters"] = .array(chapters.map { .object($0.fields) })
        if marked.isEmpty {
            replacement.fields["nativeReadChapters"] = nil
        } else {
            let kept = chapters.indices.filter { d in
                !newSentences[d].isEmpty && sources[d]?.allSatisfy { marked.contains($0) } == true
            }
            replacement.fields["nativeReadChapters"] = kept.isEmpty ? nil : .array(kept.map { .number(Double($0)) })
        }

        migrated.chapterCount = chapters.count
        migrated.sentenceCounts = newSentences.map(\.count)
        migrated.contentIdentity = ShelfEntry.identity(for: replacement)
        // 与修书一致：保留锚点与旧定位器供后台迁移重定位，但撤销同版本权威。
        migrated = LocatorMigration.invalidated(migrated)

        let ruleText = customRule ? "自定义规则" : "内置规则"
        var summary = "按\(ruleText)重新分章（每章最多 \(maxLength) 字）：\(book.chapters.count) 章 → \(chapters.count) 章；精确迁移书签 \(movedBookmarks) 个、划线 \(movedHighlights) 条"
        if unmapped > 0 { summary += "；\(unmapped) 处位置或标注无法精确匹配，不可提交" }
        return TXTResplitPlan(bookID: book.id, summary: summary, oldChapterCount: book.chapters.count,
                              newChapterCount: chapters.count, movedBookmarks: movedBookmarks, movedHighlights: movedHighlights,
                              unmapped: unmapped, replacement: replacement, migrated: migrated, baseEntry: entry,
                              chapterMap: chapterMap, unmappedDetails: unmappedDetails)
    }
}

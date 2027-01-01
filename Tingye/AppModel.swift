import SwiftUI
import Combine
import os

/// 读取眼前的章、句坐标。章节按句数加权，纯插图占一格，缺少索引时按章估算。
struct ReaderProgress {
    let whole: Double
    let within: Double?
    let unit: String
    private let number: Int
    private let count: Int
    private let current: Int
    private let length: Int

    var ordinal: String { "\(number) / \(count)" }
    var sentence: String? { length > 0 ? "\(current) / \(length) \(L("句"))" : nil }

    init(chapter: Int, count: Int, position: Int, counts: [Int]?, currentCount: Int = 0, precomputed: SentenceCountIndex? = nil) {
        self.count = max(0, count)
        let index = min(max(0, chapter), max(1, count) - 1)
        number = count > 0 ? index + 1 : 0
        unit = "章"
        let indexed = counts?.count == count && count > 0 ? counts : nil
        length = indexed?[index] ?? currentCount
        current = min(max(0, position), max(1, length) - 1) + 1
        within = length > 0 ? Double(current) / Double(length) : nil
        if let indexed {
            if let precomputed, precomputed.cumulative.count == count + 1 {
                let before = precomputed.cumulative[index]
                let total = precomputed.cumulative[count]
                whole = total > 0 ? ((Double(before) + Double(current)) / Double(total)) : 0
            } else {
                var before = 0.0, total = 0.0
                for (i, n) in indexed.enumerated() {
                    if i == index { before = total }
                    total += Double(max(1, n))
                }
                whole = (before + Double(current)) / total
            }
        } else {
            whole = count > 0 ? (Double(index) + (within ?? 0)) / Double(count) : 0
        }
    }

    init(page: Int, count: Int) {
        self.count = max(0, count)
        number = count > 0 ? min(max(0, page), count - 1) + 1 : 0
        current = 0
        length = 0
        unit = "页"
        whole = Double(number) / Double(max(1, count))
        within = nil
    }

    static func percent(_ fraction: Double) -> String {
        if fraction > 0 && fraction < 0.01 { return "<1%" }
        if fraction > 0.99 && fraction < 1 { return ">99%" }
        return "\(Int((fraction * 100).rounded()))%"
    }
}

extension ShelfEntry {
    var started: Bool { progress.updatedAt > 0 }
    var readFraction: Double {
        guard started else { return 0 }
        let p = displayProgress
        // 旧版网页渲染器只存了全书比例；这类书首次打开转换后改为章句进度。
        if case .number(let fraction)? = p.locator?.object?["foliate"], fraction.isFinite {
            return min(1, max(0, fraction))
        }
        if isComic || format.uppercased() == "PDF" {
            return ReaderProgress(page: p.chapter, count: chapterCount).whole
        }
        return ReaderProgress(chapter: p.chapter, count: chapterCount, position: p.position,
                              counts: sentenceCounts, precomputed: sentenceCountIndex).whole
    }
    var percentText: String { started ? ReaderProgress.percent(readFraction) : "未开卷" }
}

enum ReaderPosition {
    /// 全书比例（0…1）→ 章与句，按各章句数加权。
    static func at(fraction: Double, counts: [Int]) -> (chapter: Int, position: Int) {
        let total = counts.reduce(0, +)
        guard total > 0 else { return (0, 0) }
        var remaining = min(total - 1, max(0, Int((min(1, max(0, fraction)) * Double(total)).rounded(.down))))
        for (chapter, count) in counts.enumerated() {
            if remaining < count { return (chapter, remaining) }
            remaining -= count
        }
        return (max(0, counts.count - 1), max(0, (counts.last ?? 1) - 1))
    }
}

/// 验证与磁盘发布必须同一临界区；同 ID 换源/清库会先撤销旧令牌再清理磁盘。
private final class LibraryIndexGate: @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: UUID] = [:]
    func token(_ id: String) -> UUID? { lock.withLock { tokens[id] } }
    func begin(_ ids: [String], token: UUID) { lock.withLock { for id in ids { tokens[id] = token } } }
    func remove(_ id: String) { lock.withLock { tokens[id] = nil } }
    func reset() { lock.withLock { tokens = [:] } }
    func save(_ id: String, token: UUID, write: () -> Bool) -> Bool {
        lock.withLock { tokens[id] == token && write() }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var entries: [ShelfEntry] = []
    /// 需要处理的错误；普通成功使用 notice，不再要求点确认。
    @Published var message: String?
    @Published var notice: AppNotice?
    @Published private(set) var importReport: ImportReport?
    @Published private(set) var importStage: String?
    private var activeImportToken: UUID?
    private var importParseTask: Task<BookImporter.Imported, Error>?
    func cancelImport() {
        guard activeImportToken != nil, importReport?.finished == false else { return }
        activeImportToken = nil
        importParseTask?.cancel()
        importStage = "正在取消，已保存的书籍会保留…"
    }
    private var noticeTask: Task<Void, Never>?
    private var listeningObserver: AnyCancellable?
    @Published var busy = false
    @Published var activity = ""
    @Published var tab = 1
    /// 首页搜索交给书架处理，沿用同一套跨分组搜索，不建立第二份查询状态。
    @Published var shelfSearchRequested = false
    /// 书架排序方式:recent 最近阅读 / title 书名 / author 作者 / added 添加时间
    @Published var sortOrder = UserDefaults.standard.string(forKey: "shelf.sort.books") ?? "recent" {
        didSet { UserDefaults.standard.set(sortOrder, forKey: "shelf.sort.books") }
    }
    @Published var comicSortOrder = UserDefaults.standard.string(forKey: "shelf.sort.comics") ?? "recent" {
        didSet { UserDefaults.standard.set(comicSortOrder, forKey: "shelf.sort.comics") }
    }
    @Published var selectedBook: Book? {
        didSet {
            // 阅读页被关闭是低频关键事件：留一条诊断日志，便于定位「打开后又被弹回书架」。
            if let old = oldValue, selectedBook == nil {
                var detail = old.id
                #if DEBUG
                // 调试构建带调用方符号，直接看出是谁关的：用户返回、文件导入、隐藏上锁还是书库重载。
                let callers = Thread.callStackSymbols.prefix(12).compactMap { frame -> String? in
                    guard frame.contains("Tingye") else { return nil }
                    return frame.replacingOccurrences(of: #"^\s*\d+\s+\w+\s+0x[0-9a-f]+\s+"#, with: "", options: .regularExpression)
                }
                if !callers.isEmpty { detail += " ← " + callers.joined(separator: " ← ") }
                #endif
                os_log("selectedBook 关闭: %{public}@", log: AppModel.launchLog, type: .default, detail)
            }
        }
    }
    @Published var showingPlayer = false
    /// 当前真正显示正文的书；展开全屏听书页时暂时清空。
    @Published private(set) var visibleReadingBookID: String?
    /// 一次性跳转目标：阅读页打开时消费（今日一句「从这句读」），不改动书架上的进度，直到读者在那里翻页或关闭。
    struct ReaderJump: Equatable {
        let id: String
        let target: LocatorTarget
        var followsSpeech = false
        var chapter: Int { target.chapter }
        var position: Int { target.position }
    }
    @Published var readerJump: ReaderJump?

    /// 普通打开跟随同书正在播放的声音；明确的书签/搜索跳转优先。「看原文」在暂停时也能归位。
    func shouldFollowSpeech(onOpening id: String) -> Bool {
        guard player.book?.id == id else { return false }
        if let jump = readerJump, jump.id == id { return jump.followsSpeech }
        return player.playing
    }
    @Published var readingSeconds: [String: Double] = [:]
    /// 逐次阅读 / 听书记录（统计页的时段与排行），按书库保存在本机
    @Published var sessions: [ReadingSession] = []
    var archivedReadingDays: [ArchivedReadingDay] = []
    /// 隐藏模式：用面容 ID / 密码验证后，本次运行期间显示隐藏的书
    @Published var hiddenUnlocked = false
    var hiddenAccessRequest: UUID?
    /// 书架用的轻量索引：封面缩略图与分类在后台读取，不把整本书留在内存里。
    @Published private(set) var covers: [String: UIImage] = [:]
    @Published private(set) var categories: [String: String] = [:]
    private let indexGate = LibraryIndexGate()
    private var coverLoads: [String: Task<Void, Never>] = [:]
    private var requestedCovers: [String] = []
    private var cacheOrder: [String] = []
    private var coverOrder: [String] = []
    static let maxCachedCovers = 160
    nonisolated(unsafe) private var memoryWarningObserver: NSObjectProtocol?
    private static let dayFormatter: DateFormatter = { let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .autoupdatingCurrent; f.dateFormat = "yyyy-MM-dd"; return f }()
    static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }
    /// 连续阅读天数：每天至少 `minimum` 秒（读或听）算一天。今天还没读时从昨天往回数，不让连续记录在当天清零。
    static func readingStreak(_ seconds: [String: Double], today: Date = Date(), minimum: Double = 60, calendar: Calendar = .current) -> (current: Int, longest: Int) {
        let days = Set(seconds.filter { $0.value >= minimum }.keys)
        var current = 0
        var cursor = calendar.startOfDay(for: today)
        if !days.contains(dayKey(cursor)), let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) { cursor = yesterday }
        while days.contains(dayKey(cursor)), let previous = calendar.date(byAdding: .day, value: -1, to: cursor) {
            current += 1; cursor = previous
        }
        var longest = 0, run = 0
        var last: Date?
        for date in days.compactMap({ dayFormatter.date(from: $0) }).sorted() {
            if let last, calendar.dateComponents([.day], from: last, to: date).day == 1 { run += 1 } else { run = 1 }
            longest = max(longest, run); last = date
        }
        return (current, max(longest, current))
    }
    let player = SpeechPlayer()
    let sync: ProgressSync
    /// 手动 iCloud 备份 / 还原的当前阶段；存于模型中，离开再进入页面仍可看到。
    @Published var icloud: ICloudTransfer?
    @Published var pendingRestore: PendingRestore?
    @Published var backupUpload: ICloudUploadStatus?
    var icloudTask: Task<Void, Never>?
    var uploadTask: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var openActivityToken: UUID?
    private lazy var catalogWrites = CatalogWriteCoordinator(snapshot: { [weak self] in
        self?.entries ?? []
    }, disk: { [weak self] in
        self?.disk
    }, onFailure: { [weak self] error in
        self?.message = "阅读位置保存失败：" + error.localizedDescription
    })
    var sessionsSaveTask: Task<Void, Never>?
    var sessionsDirty = false
    /// 还原替换书库期间暂停目录和书籍写入。
    @Published var restoringLibrary = false
    /// 目录缺失/损坏时进入只读恢复态：原书保留，禁止普通写入，允许从备份还原或扫描找回。
    @Published var libraryNeedsRecovery = false
    var activeBookWrites = 0
    private var publicationWrites: Set<String> = []
    private var libraryGeneration = UUID()
    private var indexTasks: [UUID: Task<Void, Never>] = [:]
    private var playbackObserver: AnyCancellable?
    private(set) var disk: LibraryDisk?
    @Published private(set) var publicationGeneration: [String: UUID] = [:]
    let locatorMigration = LocatorMigration()
    private var locatorTasks: [String: Task<Void, Never>] = [:]
    private var idleLocatorTask: Task<Void, Never>?
    private var locatorTaskTokens: [String: UUID] = [:]
    private var readiumPublicationStore: PublicationStore?
    /// 一个书库共享一个 Store；阅读会话持有自己的 pin，不受清缓存/换库影响。
    func publicationStore() throws -> PublicationStore {
        if let readiumPublicationStore { return readiumPublicationStore }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        let store = PublicationStore(disk: disk)
        readiumPublicationStore = store
        return store
    }
    private var cache: [String: Book] = [:]
    /// 锚点生成用的单章分句缓存（构建 142）：进度保存频率高（听书逐句），只留最近一章。
    private var anchorSentenceCache: (key: String, sentences: [Sentence])?
    /// 书库目录名。旧版登录过的用户沿用原账号目录，避免书籍、进度与 iCloud 存档"消失"。
    let owner: String
    var lastBook: ShelfEntry? { entries.filter(\.local).max { $0.progress.updatedAt < $1.progress.updatedAt } }
    var lastListenableBook: ShelfEntry? {
        let candidates = visibleEntries.filter {
            $0.local && !$0.isComic && ($0.sentenceCounts?.contains(where: { $0 > 0 }) ?? true)
        }
        if let active = player.book?.id, let row = candidates.first(where: { $0.id == active }) { return row }
        if let heard = candidates.filter({ $0.listeningProgress != nil || $0.hasListened == true })
            .max(by: { ($0.listeningProgress?.updatedAt ?? 0) < ($1.listeningProgress?.updatedAt ?? 0) }) { return heard }
        return candidates.max { readingRecency(for: $0) < readingRecency(for: $1) }
    }
    var lastReadingBook: ShelfEntry? {
        visibleEntries.filter { $0.local && ($0.started || $0.lastReadAt != nil) }
            .max { readingRecency(for: $0) < readingRecency(for: $1) }
    }
    func readingRecency(for entry: ShelfEntry) -> Double {
        max(entry.lastReadAt ?? 0, entry.progress.updatedAt)
    }

    private let readImportBook: @Sendable (URL) async throws -> BookImporter.Imported
    private let prepareImportPublication: @Sendable (LibraryDisk, Book, EPUBSourceStaging?) throws -> PreparedPublicationWrite

    init(disk suppliedDisk: LibraryDisk? = nil, progressSync: ProgressSync? = nil,
         readImportBook: @escaping @Sendable (URL) async throws -> BookImporter.Imported = { try await BookImporter.readCoordinated($0) },
         prepareImportPublication: @escaping @Sendable (LibraryDisk, Book, EPUBSourceStaging?) throws -> PreparedPublicationWrite = {
             try $0.prepareImport($1, source: $2)
         }) {
        owner = suppliedDisk?.root.lastPathComponent ?? LocalOwner.resolve()
        sync = progressSync ?? ProgressSync()
        self.readImportBook = readImportBook
        self.prepareImportPublication = prepareImportPublication
        do {
            if let suppliedDisk {
                disk = suppliedDisk
                var rows = try suppliedDisk.catalog()
                for index in rows.indices { rows[index].rebuildSentenceCountIndexIfNeeded() }
                entries = rows
                indexLibrary(); scheduleIdleLocatorMigration()
            } else { try loadLibrary() }
        } catch { message = error.localizedDescription }
        player.onProgress = { [weak self] id, chapter, position in self?.saveListeningProgress(id, chapter: chapter, position: position) }
        player.isBookHidden = { [weak self] id in self?.entries.first(where: { $0.id == id })?.isHidden == true }
        sync.start { [weak self] in self?.pullProgress() }
        // 朗读暂停或结束后，合并期间被搁置的远端进度（延后一拍，等播放器状态落定），并补齐一次听书定位器。
        playbackObserver = player.$playing.removeDuplicates().filter { !$0 }.dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                self?.flushPendingSaves()
                if let id = self?.player.book?.id { self?.scheduleLocatorMigration(id) }
                self?.pullProgress()
            }
        listeningObserver = player.$playing.removeDuplicates().filter { $0 }
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.player.playing, let id = self.player.book?.id else { return }
                self.recordActivity(.listening, for: id)
            }
        memoryWarningObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.trimMemoryCaches() }
        }
        pullProgress()
    }

    deinit {
        if let memoryWarningObserver { NotificationCenter.default.removeObserver(memoryWarningObserver) }
    }

    /// 内存告警时释放非活跃书籍的正文缓存与封面缩略图，避免大书库触发 Jetsam。
    func trimMemoryCaches() {
        let protected = Set([selectedBook?.id, player.book?.id].compactMap { $0 })
        anchorSentenceCache = nil
        for key in Array(cache.keys) where !protected.contains(key) {
            cache[key] = nil
        }
        cacheOrder.removeAll { !protected.contains($0) }
        var nextCovers = covers
        var removedCovers = false
        for key in Array(nextCovers.keys) where !protected.contains(key) {
            nextCovers[key] = nil
            removedCovers = true
        }
        if removedCovers {
            covers = nextCovers
            coverOrder.removeAll { !protected.contains($0) }
        }
    }
    func loadLibrary() throws {
        libraryNeedsRecovery = false
        try requireWritableLibrary()
        flushPendingSaves()
        player.stop(); selectedBook = nil
        invalidateLibraryCache()
        let next = try LibraryDisk(owner: owner)
        if let warning = next.migrationWarning { message = warning }
        var rows: [ShelfEntry]
        do { rows = try next.catalog() }
        catch {
            catalogWrites.discardPending()
            disk = next
            libraryNeedsRecovery = true
            message = "书架目录无法读取，原书已保留。请到「备份与同步」从备份还原，或在「空间整理」尝试找回书籍。" + error.localizedDescription
            return
        }
        let migrationMarker = next.root.appendingPathComponent("legacy-migration-v1.complete")
        var shouldMigrate = !FileManager.default.fileExists(atPath: migrationMarker.path)
        var legacyRows: [String: [String: JSONValue]] = [:]
        if shouldMigrate {
            do { legacyRows = try LegacyCatalog.entries(owner: owner) }
            catch { shouldMigrate = false; message = "旧版书架目录暂时无法读取，原文件已保留：" + error.localizedDescription }
        }
        let originalCatalogData = try Integrity.encoder().encode(rows)
        // 纯本地版不再有云端目录；移除旧版残留的"仅云端"条目。
        rows.removeAll { !$0.local }
        // The old client's book JSON is protocol-compatible; leave originals intact.
        let legacyCandidates = [
            next.root.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tingye-vercel").appendingPathComponent(owner),
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tingye-vercel").appendingPathComponent(owner)
        ]
        if shouldMigrate, let legacy = legacyCandidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            for url in try FileManager.default.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil) where url.pathExtension == "json" {
                guard let book = try? JSONDecoder().decode(Book.self, from: Data(contentsOf: url)).validated(), !rows.contains(where: { $0.id == book.id }) else { continue }
                if legacyRows[book.id]?["deleted"]?.bool == true { continue }
                try next.write(book); rows.append(LegacyCatalog.row(book: book, metadata: legacyRows[book.id]))
            }
        }
        for book in Samples.books where !rows.contains(where: { $0.id == book.id }) { try next.write(book); rows.append(LegacyCatalog.row(book: book, metadata: legacyRows[book.id])) }
        for index in rows.indices { rows[index].rebuildSentenceCountIndexIfNeeded() }
        // 已迁移且目录没有变化时，冷启动不再编码并覆盖全库目录及其镜像。
        let catalogChanged = try Integrity.encoder().encode(rows) != originalCatalogData
        if shouldMigrate || catalogChanged { try next.saveCatalog(rows) }
        if shouldMigrate { try Data("complete".utf8).write(to: migrationMarker, options: .atomic) }
        readiumPublicationStore = nil
        catalogWrites.discardPending()
        disk = next; entries = rows
        readingSeconds = UserDefaults.standard.dictionary(forKey: "reading.seconds." + owner) as? [String: Double] ?? [:]
        loadSessions()
        indexLibrary()
        scheduleIdleLocatorMigration()
    }
    /// 目录损坏/缺失时的显式找回：扫描原书重建目录。找回的书默认隐藏，避免把未知隐私状态的书直接公开。
    func recoverLibraryFromDisk() async {
        guard let disk, libraryNeedsRecovery, !busy else { return }
        // Recovery owns the catalog until it returns; no scheduled snapshot may recreate it.
        catalogWrites.discardPending()
        busy = true; activity = "正在扫描原书并重建书架目录…"; activeBookWrites += 1
        defer { busy = false; activity = ""; activeBookWrites -= 1 }
        let current = entries
        do {
            var rows = try await Task.detached(priority: .userInitiated) { try disk.recoverCatalog(existing: current) }.value
            for index in rows.indices { rows[index].rebuildSentenceCountIndexIfNeeded() }
            entries = rows
            libraryNeedsRecovery = false
            readingSeconds = UserDefaults.standard.dictionary(forKey: "reading.seconds." + owner) as? [String: Double] ?? [:]
            loadSessions()
            invalidateLibraryCache()
            indexLibrary()
            notify("已找回 \(rows.count) 本书。为保护隐私，找回的书默认隐藏，可在「隐私与保护」验证后查看；无法读取的原书已保留。")
        } catch { message = "找回失败，原书未改动：" + error.localizedDescription }
    }
    func notify(_ text: String, importResults: Bool = false) {
        noticeTask?.cancel()
        let next = AppNotice(text: text, importResults: importResults)
        notice = next
        if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .announcement, argument: text) }
        // VoiceOver 用户自行关闭，避免来不及读完或操作。
        // 带「查看逐项结果」的通知也不能自动消失，否则结果入口会在用户点开前被收起。
        guard !UIAccessibility.isVoiceOverRunning, !importResults else { return }
        noticeTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            if self?.notice?.id == next.id { self?.notice = nil }
        }
    }
    /// 读完是显式用户状态，不从进度百分比推断；设置 nil 即撤销，旧目录保持兼容。
    func setFinished(_ ids: Set<String>, _ finished: Bool, at: Date = Date()) {
        guard !restoringLibrary, !ids.isEmpty else { return }
        var next = entries, changed = false
        for index in next.indices where ids.contains(next[index].id) {
            let value = finished ? at : nil
            if next[index].finishedAt != value { next[index].finishedAt = value; changed = true }
        }
        guard changed else { return }
        do {
            try saveCatalogTransaction(next)
            entries = next
        } catch { message = "读完状态保存失败：" + error.localizedDescription }
    }

    func recordActivity(_ activity: ReadingActivity, for id: String) {
        guard !restoringLibrary, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        if activity == .reading {
            entries[index].lastReadAt = ReadingProgress.now
            entries[index].lastActivity = .reading
            scheduleCatalogSave()
            return
        }
        guard entries[index].lastActivity != activity || (activity == .listening && entries[index].hasListened != true) else { return }
        entries[index].lastActivity = activity
        if activity == .listening { entries[index].hasListened = true }
        scheduleCatalogSave()
    }
    func resumeActions(for entry: ShelfEntry) -> ResumeActions {
        let history = sessions.filter { $0.bookID == entry.id }
        let latest = history.max { $0.end < $1.end }
        let current = player.book?.id == entry.id
        return ResumeActions(started: entry.started || entry.lastReadAt != nil,
                             lastActivity: entry.lastActivity ?? (latest?.listening == true ? .listening : .reading),
                             hasListened: current || entry.hasListened == true || history.contains(where: \.listening),
                             playing: current && player.playing)
    }
    func run(_ title: String, operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { notify("请等待当前操作完成后重试。"); return }
        busy = true; activity = title
        Task {
            defer {
                busy = false; activity = ""
                drainPendingExternalImports()
            }
            do { try await operation() } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }
    /// 外部「用听页打开」的文件在 busy 时排队，当前操作结束后自动继续导入，不丢弃。
    private var pendingExternalImports: [URL] = []
    private func drainPendingExternalImports() {
        guard !pendingExternalImports.isEmpty else { return }
        let urls = pendingExternalImports
        pendingExternalImports.removeAll()
        beginImport(urls)
    }
    /// 请求可能来自旧列表或在后台读盘期间重新上锁，呈现时以当前目录为准。
    private func presentableEntry(_ id: String) -> ShelfEntry? {
        guard !restoringLibrary, let row = entries.first(where: { $0.id == id }),
              row.local, !row.isHidden || hiddenUnlocked else { return nil }
        return row
    }
    // MARK: - 启动导航：自动续读每次运行最多一次；Siri / Spotlight 待办在运行中也可到达

    static let launchLog = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "com.shatianrui.wereader", category: "LaunchResume")
    /// 自动续读是否已尝试过；显式待办不受此闸门影响，否则 App 启动后的 Siri / Spotlight 会失效。
    private(set) var launchNavigationAttempted = false
    /// 外部「用听页打开」等明确意图：取消本次运行的启动续读。
    func cancelLaunchNavigation() { launchNavigationAttempted = true }

    /// 优先消费 Siri / Spotlight 待办（每次收到都可执行）；否则在开启「启动续读」时打开最近阅读的书。
    /// 只有自动续读限每次运行一次，避免多个就绪回调重复打开互相取消。
    @discardableResult
    func attemptLaunchNavigation() -> Bool {
        if let action = TingyeIntentRouter.takePending() {
            launchNavigationAttempted = true
            os_log("启动导航: 待办意图 %{public}@", log: AppModel.launchLog, type: .default, String(describing: action))
            return applyLaunchIntent(action)
        }
        guard !launchNavigationAttempted else { return false }
        launchNavigationAttempted = true
        #if DEBUG
        if UIReview.screen != nil { return false }
        #endif
        guard UserDefaults.standard.bool(forKey: GeneralSettings.resumeOnLaunchKey) else { return false }
        guard !fileImportRequested, fileImportPicker == nil, selectedBook == nil, !showingPlayer,
              !restoringLibrary, let entry = lastReadingBook else { return false }
        os_log("启动导航: 续读 %{public}@", log: AppModel.launchLog, type: .default, entry.id)
        open(entry)
        return true
    }

    private func applyLaunchIntent(_ action: TingyeIntentAction) -> Bool {
        switch action {
        case .continueReading:
            let fallback = visibleEntries.filter(\.local).max { readingRecency(for: $0) < readingRecency(for: $1) }
            guard let entry = lastReadingBook ?? fallback else { return false }
            open(entry)
            return true
        case .continueListening:
            guard let entry = lastListenableBook else { return false }
            listen(entry.id, showPlayer: true)
            return true
        case .openBook(let id):
            guard let entry = entries.first(where: { $0.id == id && $0.local && !$0.isHidden }) else { return false }
            open(entry)
            return true
        }
    }

    func open(_ entry: ShelfEntry) {
        openBook(entry)
    }
    /// 打开到指定的章与句。
    func open(_ entry: ShelfEntry, chapter: Int, position: Int) {
        open(entry, target: .init(chapter: chapter, position: position))
    }
    func open(_ entry: ShelfEntry, target: LocatorTarget, followsSpeech: Bool = false) {
        openBook(entry, jump: ReaderJump(id: entry.id, target: target, followsSpeech: followsSpeech))
    }
    /// 同一本书正在打开（异步读盘中）时记录其 id，避免重复打开互相取消导致阅读页闪回。
    private var openInFlightID: String?
    private func openBook(_ requested: ShelfEntry, jump: ReaderJump? = nil) {
        guard let entry = presentableEntry(requested.id) else { return }
        // 幂等：已呈现同一本书、或同一本书的打开任务仍在途中，直接返回，不取消重开。
        if selectedBook?.id == entry.id || openInFlightID == entry.id { return }
        scheduleLocatorMigration(entry.id)
        if let cached = cache[entry.id], !cached.isPDF, cached.fields["comic"]?.bool != true {
            openTask?.cancel(); openTask = nil
            openInFlightID = nil
            readerJump = jump
            if openActivityToken != nil { openActivityToken = nil; busy = false; activity = "" }
            recordActivity(.reading, for: entry.id)
            selectedBook = cached
            return
        }
        if let inFlight = openInFlightID, inFlight != entry.id {
            os_log("openBook 取消在途打开: %{public}@ -> %{public}@", log: AppModel.launchLog, type: .default, inFlight, entry.id)
        }
        openTask?.cancel()
        openInFlightID = entry.id
        let token: UUID?
        if !busy || openActivityToken != nil {
            let next = UUID()
            openActivityToken = next
            busy = true; activity = entry.isHidden ? "正在打开" : "正在翻开《\(entry.title)》"
            token = next
        } else {
            token = nil
        }
        let publication = publicationGeneration[entry.id]
        openTask = Task { [weak self] in
            defer {
                if let self, let token, self.openActivityToken == token {
                    self.openActivityToken = nil; self.busy = false; self.activity = ""
                }
                if let self, self.openInFlightID == entry.id { self.openInFlightID = nil }
            }
            guard let self, !Task.isCancelled, self.publicationGeneration[entry.id] == publication else { return }
            do {
                let loaded = try await self.loadBook(entry.id, purpose: .reader)
                try Task.checkCancellation()
                guard self.presentableEntry(entry.id) != nil else { return }
                self.readerJump = jump
                self.recordActivity(.reading, for: entry.id)
                self.selectedBook = loaded
            } catch is CancellationError {} catch {
                self.message = error.localizedDescription
            }
        }
    }
    private enum BookLoadPurpose: Equatable, Sendable { case compatible, reader, metadata }

    func loadBook(_ id: String) async throws -> Book {
        try await loadBook(id, purpose: .compatible)
    }

    func loadBookMetadata(_ id: String) async throws -> Book {
        try await loadBook(id, purpose: .metadata)
    }

    /// 在后台读取并解码：多图 EPUB 的书籍文件可达上百 MB，放在主线程会让翻开时整屏卡住。
    private func loadBook(_ id: String, purpose: BookLoadPurpose) async throws -> Book {
        try requireWritableLibrary()
        if let value = cache[id], purpose != .reader || (!value.isPDF && value.fields["comic"]?.bool != true) {
            return value
        }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        let generation = libraryGeneration, publication = publicationGeneration[id]
        let result = await Task.detached(priority: .userInitiated) {
            switch purpose {
            case .compatible: return try disk.read(id)
            case .reader: return try disk.readForReader(id)
            case .metadata: return try disk.readForMetadata(id)
            }
        }.result
        // 单本删除或同 ID 换源不改变整库代际，旧读取结果也不能回填正文缓存。
        guard !restoringLibrary, generation == libraryGeneration, publication == publicationGeneration[id] else { throw CancellationError() }
        let value = try result.get()
        if purpose == .compatible || (purpose == .reader && !value.isPDF && value.fields["comic"]?.bool != true) {
            remember(value)
        }
        return value
    }
    func book(_ id: String) throws -> Book {
        try requireWritableLibrary()
        if let value = cache[id] { return value }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        let value = try disk.read(id); remember(value); return value
    }
    private func remember(_ value: Book) {
        cache[value.id] = value
        cacheOrder.removeAll { $0 == value.id }; cacheOrder.append(value.id)
        while cacheOrder.count > 4, let index = cacheOrder.firstIndex(where: { $0 != player.book?.id && $0 != selectedBook?.id }) {
            cache[cacheOrder.remove(at: index)] = nil
        }
    }
    func rebuildIndex() async throws -> (success: Int, failed: Int) {
        try requireWritableLibrary()
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        invalidateLibraryCache()
        try disk.clearIndex()
        let generation = libraryGeneration, result = IndexResult()
        let count = entries.filter(\.local).count
        if let task = startIndexing(result) { await task.value }
        guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
        return (result.saved, max(0, count - result.saved))
    }
    /// 只丢弃封面缩略图与分类索引并在后台重建；不重载书架，正在听的书不受影响。
    func clearIndexCache() {
        guard !restoringLibrary else { return }
        invalidateLibraryCache(); disk?.removeIndex(); indexLibrary()
    }
    private func invalidateLibraryCache() {
        libraryGeneration = UUID()
        idleLocatorTask?.cancel(); idleLocatorTask = nil
        for task in locatorTasks.values { task.cancel() }; locatorTasks = [:]; locatorTaskTokens = [:]
        locatorMigration.reset()
        for task in indexTasks.values { task.cancel() }
        indexGate.reset()
        for task in coverLoads.values { task.cancel() }
        coverLoads = [:]; requestedCovers = []
        cache = [:]; cacheOrder = []; covers = [:]; coverOrder = []; categories = [:]
    }
    func requireWritableLibrary() throws {
        guard !libraryNeedsRecovery else { throw ReaderError.message("书库目录需要恢复，请先前往备份与同步还原。") }
        guard !restoringLibrary else { throw ReaderError.message("正在还原书库，请完成后重试。") }
    }
    /// 提交旧目录后，取消并等候全部后台索引任务，避免它们写入替换后的书库。
    func beginLibraryRestore() async throws -> [ShelfEntry] {
        guard !restoringLibrary else { throw ReaderError.message("已在还原书库。") }
        guard activeBookWrites == 0 else { throw ReaderError.message("书籍正在保存，请完成后重试还原。") }
        player.stop()
        try commitCatalogSave()
        flushSessionsSave()
        restoringLibrary = true
        for entry in entries { publicationGeneration[entry.id] = UUID() }
        openTask?.cancel(); openTask = nil; selectedBook = nil
        if openActivityToken != nil { openActivityToken = nil; busy = false; activity = "" }
        let tasks = Array(indexTasks.values) + Array(locatorTasks.values) + (idleLocatorTask.map { [$0] } ?? [])
        invalidateLibraryCache()
        for task in tasks { await task.value }
        return entries
    }
    /// 成功时接纳事务返回的目录；失败时继续使用原来的内存和磁盘书库。
    func endLibraryRestore(_ restored: [ShelfEntry]?) {
        if let restored {
            var rows = restored
            for index in rows.indices { rows[index].rebuildSentenceCountIndexIfNeeded() }
            entries = rows
            if libraryNeedsRecovery {
                readingSeconds = UserDefaults.standard.dictionary(forKey: "reading.seconds." + owner) as? [String: Double] ?? [:]
                loadSessions()
                libraryNeedsRecovery = false
            }
            readiumPublicationStore = nil
        }
        restoringLibrary = false
        indexLibrary()
        if restored != nil { refreshProgressSync() }
        scheduleIdleLocatorMigration()
    }
    private func forget(_ id: String) {
        anchorSentenceCache = nil; cache[id] = nil; cacheOrder.removeAll { $0 == id }
        covers[id] = nil; coverOrder.removeAll { $0 == id }; categories[id] = nil
        indexGate.remove(id); disk?.removeIndex(id)
        coverLoads.removeValue(forKey: id)?.cancel(); requestedCovers.removeAll { $0 == id }
        locatorTasks[id]?.cancel(); locatorTaskTokens[id] = nil; locatorTasks[id] = nil
        // 内容已替换/删除：内存与磁盘的旧迁移回执一并作废，避免进度路径误判「已迁移」（TY-31）。
        locatorMigration.forget(id); disk?.removeLocatorReceipt(id)
        if let store = readiumPublicationStore { Task { try? await store.invalidate(id) } }
        SpotlightIndex.remove(bookIDs: [id])
        BookImages.unregister(bookID: id)
    }

    /// 只读缩略图；同一本书的并发请求共享读取，不触发正文解码或 Spotlight 更新。
    func loadCoverIfNeeded(_ id: String) async {
        guard !restoringLibrary, !Task.isCancelled, let disk, let token = indexGate.token(id) else { return }
        requestedCovers.removeAll { $0 == id }; requestedCovers.append(id)
        if requestedCovers.count > 32 { requestedCovers.removeFirst() }
        if covers[id] != nil {
            coverOrder.removeAll { $0 == id }; coverOrder.append(id)
            return
        }
        if let task = coverLoads[id] { await task.value; return }
        let task = Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) {
                disk.cachedIndex(id)?.1.flatMap(UIImage.init(data:))
            }.value
            guard let self, !Task.isCancelled, self.indexGate.token(id) == token else { return }
            self.coverLoads[id] = nil
            guard let image, self.covers[id] == nil else { return }
            var next = self.covers
            next[id] = image; self.coverOrder.append(id)
            self.trimCovers(&next)
            self.covers = next
        }
        coverLoads[id] = task
        await task.value
    }

    private func trimCovers(_ images: inout [String: UIImage]) {
        let protected = Set([selectedBook?.id, player.book?.id].compactMap { $0 })
        let recent = Set(requestedCovers)
        func cost(_ image: UIImage?) -> Int {
            guard let cg = image?.cgImage else { return 240 * 343 * 4 }
            return cg.bytesPerRow * cg.height
        }
        var bytes = images.values.reduce(0) { $0 + cost($1) }
        while coverOrder.count > Self.maxCachedCovers || bytes > 48 * 1024 * 1024 {
            guard let index = coverOrder.firstIndex(where: { !protected.contains($0) && !recent.contains($0) })
                ?? coverOrder.firstIndex(where: { !protected.contains($0) }) else { break }
            let key = coverOrder.remove(at: index)
            // 只按实际移除的图片扣减；key 不在表里时不存在可扣减额，避免把估算值当成已扣掉。
            if let removed = images.removeValue(forKey: key) { bytes -= cost(removed) }
        }
    }
    private final class IndexResult { var saved = 0 }
    private struct IndexBatchItem: @unchecked Sendable {
        let id: String
        let category: String?
        let cover: UIImage?
        let counts: [Int]?
        let intro: String?
        var saved = true
    }

    private func applyIndexBatch(_ batch: [IndexBatchItem], generation: UUID, captured: String, token: UUID, result: IndexResult?) {
        guard !batch.isEmpty, !restoringLibrary, libraryGeneration == generation, owner == captured else { return }
        var nextEntries = entries
        var entriesChanged = false
        var nextCategories = categories
        var categoriesChanged = false
        var nextCovers = covers
        var coversChanged = false
        var batchIDs = Set<String>()
        for item in batch where indexGate.token(item.id) == token {
            if item.saved { result?.saved += 1 }
            batchIDs.insert(item.id)
            if let counts = item.counts,
               let i = nextEntries.firstIndex(where: { $0.id == item.id }),
               nextEntries[i].sentenceCounts != counts || (nextEntries[i].intro == nil && item.intro != nil) {
                nextEntries[i].sentenceCounts = counts
                nextEntries[i].chapterCount = counts.count
                if nextEntries[i].intro == nil { nextEntries[i].intro = item.intro }
                entriesChanged = true
            }
            if let category = item.category, nextCategories[item.id] != category {
                nextCategories[item.id] = category
                categoriesChanged = true
            }
            if let cover = item.cover {
                nextCovers[item.id] = cover
                coverOrder.removeAll { $0 == item.id }
                coverOrder.append(item.id)
                coversChanged = true
            }
        }
        if coversChanged { trimCovers(&nextCovers) }
        if entriesChanged {
            entries = nextEntries
            scheduleCatalogSave()
        }
        if categoriesChanged { categories = nextCategories }
        if coversChanged { covers = nextCovers }
        let spotlightEntries = entries.filter { batchIDs.contains($0.id) }
        if !spotlightEntries.isEmpty {
            SpotlightIndex.sync(entries: spotlightEntries)
        }
    }

    /// 在后台为尚未索引的本机书籍读取分类与封面缩略图，按批次合并提交主线程状态以减少大书库重绘。
    func indexLibrary() { _ = startIndexing(nil) }
    private func startIndexing(_ result: IndexResult?) -> Task<Void, Never>? {
        guard !restoringLibrary, let disk else { return nil }
        let gate = indexGate
        // 按最近阅读时间从旧到新处理，使最近常读的书籍最后写入 LRU 封面缓存并优先保留。
        let ids = entries
            .filter { $0.local && gate.token($0.id) == nil }
            .sorted { readingRecency(for: $0) < readingRecency(for: $1) }
            .map(\.id)
        guard !ids.isEmpty else { return nil }
        let captured = owner, generation = libraryGeneration, taskID = UUID()
        gate.begin(ids, token: taskID)
        // 导入和修复已经读取正文、建立句数索引，缩略图不必再解码一次整书。
        let available = cache.filter { gate.token($0.key) == taskID }
        // 句数索引已在书架目录里、且有缩略图缓存的书，直接读缓存，不必解码整本书。
        let counted = Set(entries.filter { $0.sentenceCounts?.count == $0.chapterCount }.map(\.id))
        let batchSize = 24
        indexTasks[taskID] = Task.detached(priority: .utility) { [weak self] in
            var pending: [IndexBatchItem] = []
            pending.reserveCapacity(batchSize)
            for id in ids {
                guard !Task.isCancelled else { break }
                if counted.contains(id), let (meta, data) = disk.cachedIndex(id) {
                    let cover = data.flatMap(UIImage.init(data:))
                    pending.append(IndexBatchItem(id: id, category: meta.category, cover: cover, counts: nil, intro: nil))
                } else {
                    guard let book = available[id] ?? (try? disk.readForMetadata(id)) else { continue }
                    guard !Task.isCancelled else { break }
                    let counts = counted.contains(id) ? nil : book.chapters.map { Sentence.split($0.text).count }
                    let category = book.fields["category"]?.string
                    let intro = [book.fields["description"]?.string, book.fields["intro"]?.string]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty }
                    let cover = book.coverData.flatMap(UIImage.init(data:))?.preparingThumbnail(of: CGSize(width: 240, height: 343))
                    let coverData = cover?.jpegData(compressionQuality: 0.85)
                    guard !Task.isCancelled else { break }
                    let saved = gate.save(id, token: taskID) {
                        disk.saveIndex(id, category: category, cover: coverData)
                    }
                    guard !Task.isCancelled else { break }
                    pending.append(IndexBatchItem(id: id, category: category, cover: cover, counts: counts, intro: intro, saved: saved))
                }
                if pending.count >= batchSize {
                    let chunk = pending
                    pending.removeAll(keepingCapacity: true)
                    await MainActor.run { [weak self] in
                        self?.applyIndexBatch(chunk, generation: generation, captured: captured, token: taskID, result: result)
                    }
                }
            }
            if !pending.isEmpty && !Task.isCancelled {
                let chunk = pending
                await MainActor.run { [weak self] in
                    self?.applyIndexBatch(chunk, generation: generation, captured: captured, token: taskID, result: result)
                }
            }
            await MainActor.run { [weak self] in self?.indexTasks[taskID] = nil }
        }
        return indexTasks[taskID]
    }
    /// 写入新导入的书籍。编码、校验与逐章分句在后台进行，大书导入不阻塞界面。
    func add(_ input: Book, progress: ReadingProgress = .init(), source: EPUBSourceStaging? = nil,
             importToken: UUID? = nil) async throws {
        try requireWritableLibrary()
        try checkImportCancellation(importToken)
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        guard publicationWrites.insert(input.id).inserted else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        defer { publicationWrites.remove(input.id) }
        let generation = libraryGeneration, captured = owner, prepare = prepareImportPublication
        let prepared = try await Task.detached(priority: .userInitiated) {
            try prepare(disk, input, source)
        }.value
        try checkImportCancellation(importToken); try checkOwner(captured)
        guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
        let book = prepared.book
        var entry = await Task.detached(priority: .userInitiated) { ShelfEntry(book: book, progress: progress) }.value
        try checkImportCancellation(importToken); try checkOwner(captured)
        guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
        // 同 ID 书被替换（构建 142）：此前新条目会把旧书的书签、划线与听书位置一并清掉。
        // 现在带锚点的标注按新书内容重定位后保留；导入自带进度（备份 JSON，updatedAt > 0）
        // 优先，否则沿用旧阅读进度（同样重定位）；无锚点旧标注原样保留，不钳制写入。
        if let replaced = entries.first(where: { $0.id == book.id }) {
            entry.group = replaced.group
            entry.hidden = replaced.hidden
            entry.addedAt = replaced.addedAt
            entry.lastReadAt = replaced.lastReadAt
            entry.lastActivity = replaced.lastActivity
            entry.hasListened = replaced.hasListened
            entry.finishedAt = replaced.finishedAt
            if book.format.uppercased() == "EPUB" {
                entry.bookmarks = replaced.bookmarks; entry.highlights = replaced.highlights
                entry.listeningProgress = replaced.listeningProgress
                if progress.updatedAt <= 0 { entry.progress = replaced.progress }
            } else {
                entry.bookmarks = Locator.relocated(replaced.bookmarks, in: book)
                if let highlights = replaced.highlights { entry.highlights = Locator.relocated(highlights, in: book) }
                if let listening = replaced.listeningProgress { entry.listeningProgress = Locator.resolve(listening, in: book) }
                entry.progress = Locator.resolve(progress.updatedAt > 0 ? progress : replaced.progress, in: book)
            }
        }
        entry = LocatorMigration.invalidated(entry)
        var updated = entries.filter { $0.id != book.id }
        updated.insert(entry, at: 0)
        try catalogWrites.transaction {
            try checkImportCancellation(importToken)
            try disk.commitImport(prepared, catalog: updated)
        }
        entries = updated; forget(book.id); remember(book)
        if player.book?.id == book.id { player.stop() }
        publicationGeneration[book.id] = UUID()
        if selectedBook?.id == book.id { selectedBook = book }
        indexLibrary(); scheduleLocatorMigration(book.id)
    }
    func scheduleCatalogSave() {
        guard !restoringLibrary, !libraryNeedsRecovery else { return }
        catalogWrites.schedule()
    }
    func saveCatalogTransaction(_ entries: [ShelfEntry]) throws {
        try requireWritableLibrary()
        try catalogWrites.transaction {
            if let disk { try disk.saveCatalog(entries) }
        }
    }
    private func commitCatalogSave() throws {
        guard !restoringLibrary else { return }
        try catalogWrites.commit()
    }
    private func flushCatalogSave() {
        do { try commitCatalogSave() }
        catch { message = "阅读位置保存失败：" + error.localizedDescription }
    }
    func flushPendingSaves() {
        flushCatalogSave()
        flushSessionsSave()
    }
    /// 为「章 + 句」生成文本锚点（构建 142）：只用内存里已缓存的书，未缓存时不为锚点读盘，
    /// 返回 nil 表示这次只存坐标（旧行为），后续保存自然补上。阅读与听书的落点共用。
    func locatorAnchor(bookID: String, chapter: Int, position: Int) -> TextAnchor? {
        guard let book = cache[bookID], book.chapters.indices.contains(chapter) else { return nil }
        let key = bookID + "#" + String(chapter)
        let sentences: [Sentence]
        if anchorSentenceCache?.key == key, let cached = anchorSentenceCache?.sentences { sentences = cached }
        else {
            sentences = Sentence.split(book.chapters[chapter].text)
            anchorSentenceCache = (key, sentences)
        }
        return Locator.anchor(in: sentences, at: position)
    }
    func saveProgress(_ id: String, chapter: Int, position: Int, locator: JSONValue? = nil, revision: String? = nil, generation: UUID? = nil) {
        // 代际保护对所有阅读器生效：带 locator 的调用一律要求代际一致（旧语义），
        // 不带 locator 但传了 generation 的调用（原生/漫画阅读器）同样受保护。
        if locator != nil || generation != nil, publicationGeneration[id] != generation { return }
        guard !restoringLibrary else { return }
        guard let i = entries.firstIndex(where: { $0.id == id }), entries[i].local else { return }
        // 坐标钳制到当前书籍范围：旧会话的越界坐标落到末章/末句，不写坏数据也不推送同步。
        let chapter = min(max(0, chapter), max(0, entries[i].chapterCount - 1))
        let counts = entries[i].sentenceCounts
        let position = (counts != nil && counts!.indices.contains(chapter))
            ? min(max(0, position), max(0, counts![chapter] - 1)) : max(0, position)
        guard var progress = sync.update(entries[i], chapter: chapter, position: position, locator: locator, revision: revision) else { return }
        progress.anchor = locatorAnchor(bookID: id, chapter: chapter, position: position)
        if let locator { progress.locator = locator; progress.locatorVersion = LocatorBridge.version; progress.publicationRevision = revision }
        entries[i].progress = progress
        if sync.push(entries[i]) { sync.recordCommit(1) }
        scheduleCatalogSave()
        if locator == nil { scheduleLocatorMigration(id, progressOnly: true) }
    }
    /// 听书进度独立存盘，不推送到 iCloud 的阅读位置，也不改变最近阅读排序。
    /// 显示与恢复时经 ShelfEntry.displayProgress 与阅读位置取新者合并。
    func saveListeningProgress(_ id: String, chapter: Int, position: Int) {
        guard !restoringLibrary, let index = entries.firstIndex(where: { $0.id == id }), entries[index].local else { return }
        let chapter = min(max(0, chapter), max(0, entries[index].chapterCount - 1))
        let count = entries[index].sentenceCounts.flatMap { $0.indices.contains(chapter) ? $0[chapter] : nil }
        let position = count.map { min(max(0, position), max(0, $0 - 1)) } ?? max(0, position)
        let previous = entries[index].listeningProgress
        guard previous?.chapter != chapter || previous?.position != position else { return }
        entries[index].listeningProgress = .init(chapter: chapter, position: position, updatedAt: ReadingProgress.now,
                                                  anchor: locatorAnchor(bookID: id, chapter: chapter, position: position))
        entries[index].hasListened = true
        scheduleCatalogSave()
        // 朗读进行中每换一句都会触发此回调；避免每句都重读整本 JSON 与重新打开 EPUB 计算 SHA-256，
        // 统一推迟到暂停/停止时由 playbackObserver 补齐听书定位器。
        if !(player.playing && player.book?.id == id) {
            scheduleLocatorMigration(id, progressOnly: true)
        }
    }
    func bookmark(_ id: String, chapter: Int, position: Int, excerpt: String, locator: JSONValue? = nil, revision: String? = nil, generation: UUID? = nil) {
        // 同上：带 locator 或带 generation 的调用都要求代际一致，原生/漫画阅读器同样防护。
        if locator != nil || generation != nil, publicationGeneration[id] != generation { return }
        guard !restoringLibrary else { return }
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        // 旧会话坐标钳制到当前书籍范围。
        let chapter = min(max(0, chapter), max(0, entries[i].chapterCount - 1))
        let counts = entries[i].sentenceCounts
        let position = (counts != nil && counts!.indices.contains(chapter))
            ? min(max(0, position), max(0, counts![chapter] - 1)) : max(0, position)
        var next = entries
        if let index = next[i].bookmarks.firstIndex(where: { $0.chapter == chapter && $0.position == position }) { next[i].bookmarks.remove(at: index) }
        else { next[i].bookmarks.append(Bookmark(chapter: chapter, position: position, excerpt: String(excerpt.prefix(80)),
                                                  anchor: locatorAnchor(bookID: id, chapter: chapter, position: position),
                                                  locator: locator, locatorVersion: locator == nil ? nil : LocatorBridge.version, publicationRevision: revision)) }
        do {
            try saveCatalogTransaction(next)
            entries = next; scheduleLocatorMigration(id)
        } catch { message = error.localizedDescription }
    }
    func removeLocal(_ id: String) throws {
        try requireWritableLibrary()
        guard !publicationWrites.contains(id) else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        var next = entries
        next.removeAll { $0.id == id }
        // Roll back catalog, Book and source together if any part of deletion fails.
        try catalogWrites.transaction { try disk?.remove(id, catalog: next) }
        if entries.first(where: { $0.id == id })?.isHidden == true { eraseSessions(for: id) }
        entries = next; forget(id)
        publicationGeneration[id] = UUID()
        if readerJump?.id == id { readerJump = nil }
        if selectedBook?.id == id { selectedBook = nil }
        setReadingSurface(id, visible: false)
        if player.book?.id == id { player.stop(); showingPlayer = false }
    }
    /// 删除本机副本，并从全部 iCloud 备份快照与进度同步中移除该书。iCloud 失败时本机副本保留，可重试。
    func removeLocalAndICloud(_ id: String) {
        let publication = publicationGeneration[id]
        run("正在删除本机与 iCloud 副本") { [self] in
            guard publicationGeneration[id] == publication, let entry = entries.first(where: { $0.id == id }) else { return }
            let store = try await Task.detached(priority: .utility) { try ICloudBackupStore.connected() }.value
            let result = try await Task.detached(priority: .utility) { try await store.removeBook(id) }.value
            // 云端快照改写期间，旧删除请求不能再删除同 ID 新导入或还原的本机书。
            guard publicationGeneration[id] == publication else { throw ReaderError.message("书籍已变化，未继续删除本机副本。") }
            try removeLocal(id)
            sync.removeProgress(entry)
            var text = "已删除《\(entry.title)》的本机副本与 iCloud 备份"
            if result.rewritten + result.deleted > 0 { text += "（改写 \(result.rewritten) 份快照、删除 \(result.deleted) 份空快照）" }
            notify(text + "。")
        }
    }
    private func checkOwner(_ captured: String) throws {
        guard owner == captured else { throw ReaderError.message("书库已变化，请重新操作。") }
    }
    /// PR10 的 request/consume 契约保留；所有入口最终交给 StudyRootView。
    /// modal token 只在 onDismiss 释放，避免结果 sheet 与根选择器争抢呈现时机。
    @Published private(set) var fileImportRequested = false
    private(set) var fileImportMultiple = false
    @Published var fileImportPicker: FileImportRequest?
    private var fileImportPresentations: Set<UUID> = []
    func requestFileImport(multiple: Bool = false) {
        fileImportMultiple = multiple
        fileImportRequested = true
    }
    func holdFileImportPresentation(_ id: UUID) { fileImportPresentations.insert(id) }
    func releaseFileImportPresentation(_ id: UUID) {
        fileImportPresentations.remove(id)
        presentRequestedFileImport()
    }
    func consumeFileImportRequest() -> Bool {
        guard fileImportPresentations.isEmpty else { return false }
        defer { fileImportRequested = false }
        return fileImportRequested
    }
    func presentRequestedFileImport() {
        guard fileImportPicker == nil else { return }
        let multiple = fileImportMultiple
        guard consumeFileImportRequest() else { return }
        fileImportPicker = FileImportRequest(multiple: multiple)
    }
    /// nil is a real cancellation; a successful empty selection is an explicit error.
    func completeFileImportSelection(_ urls: [URL]?) {
        fileImportPicker = nil
        guard let urls else { return }
        guard !urls.isEmpty else {
            message = "没有选中可导入的文件，请重新选择。"
            return
        }
        beginImport(urls)
    }
    func beginImport(_ urls: [URL]) {
        guard !urls.isEmpty else { message = "没有选中可导入的文件，请重新选择。"; return }
        if busy {
            // 外部打开的文件不能被静默丢弃：排队等当前操作结束后自动导入。
            pendingExternalImports.append(contentsOf: urls)
            notify("已加入导入队列，当前操作完成后自动开始。")
            return
        }
        notice = nil; message = nil
        run("正在导入书籍") { [self] in try await importWithFeedback(urls) }
    }
    /// 可恢复的单项失败留在结果列表，其他文件继续，不弹出一串警告。
    func importWithFeedback(_ urls: [URL]) async throws {
        let previous = importReport?.id
        do { try await importFiles(urls) }
        catch {
            guard let report = importReport, report.id != previous, report.finished else { throw error }
        }
        if let report = importReport { notify(report.summary, importResults: true) }
    }
    /// 原始文件重复导入才短路；听页备份必须继续走同 ID 替换、进度与标注保留语义。
    /// 旧目录只检查同名同作者同格式且缺身份的候选，不为一次导入扫描整座书库。
    private func existingVersion(of book: Book, source: EPUBSourceStaging?, importToken: UUID) async throws -> ShelfEntry? {
        guard let identity = source?.sha256.lowercased() ?? ShelfEntry.identity(for: book) else { return nil }
        if let match = entries.first(where: {
            $0.local && $0.contentIdentity == identity && $0.format.caseInsensitiveCompare(book.format) == .orderedSame
        }) { return match }
        guard let disk else { return nil }
        let candidates = entries.filter {
            $0.local && $0.contentIdentity == nil && $0.title == book.title && $0.author == book.author
                && $0.format.caseInsensitiveCompare(book.format) == .orderedSame
        }
        for candidate in candidates {
            let id = candidate.id
            let stored = try? await Task.detached(priority: .utility) { try disk.read(id) }.value
            try checkImportCancellation(importToken)
            guard let stored, ShelfEntry.identity(for: stored) == identity else { continue }
            guard let index = entries.firstIndex(where: { $0.id == id }) else { continue }
            entries[index].contentIdentity = identity
            scheduleCatalogSave()
            return entries[index]
        }
        return nil
    }

    private func checkImportCancellation(_ token: UUID?) throws {
        try Task.checkCancellation()
        if let token, activeImportToken != token { throw CancellationError() }
    }

    private func parseImport(_ url: URL) async throws -> BookImporter.Imported {
        let read = readImportBook
        let worker = Task.detached(priority: .userInitiated) { try await read(url) }
        importParseTask = worker
        defer { importParseTask = nil }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }

    func importFiles(_ urls: [URL]) async throws {
        try requireWritableLibrary()
        guard !urls.isEmpty else { return }
        guard importReport?.finished != false else { throw ReaderError.message("已有导入任务，请等待完成后重试。") }
        let token = UUID()
        activeImportToken = token
        defer { importStage = nil; activeImportToken = nil }
        importReport = ImportReport(items: urls.map { ImportItem(name: $0.lastPathComponent) })
        // 解析中的导入也属于写入事务，防止旧文件在还原完成后才继续提交。
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        let captured = owner, generation = libraryGeneration
        var failures: [String] = []
        for (index, url) in urls.enumerated() {
            do {
                try checkImportCancellation(token)
                importReport?.items[index].state = .importing
                importStage = "正在解析第 \(index + 1) / \(urls.count) 本"
                let secured = url.startAccessingSecurityScopedResource(); defer { if secured { url.stopAccessingSecurityScopedResource() } }
                let imported = try await parseImport(url)
                try checkOwner(captured)
                guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
                try checkImportCancellation(token)
                let existing: ShelfEntry?
                if url.pathExtension.lowercased() == "json" { existing = nil }
                else { existing = try await existingVersion(of: imported.book, source: imported.source, importToken: token) }
                try checkImportCancellation(token)
                if let existing {
                    importReport?.items[index].state = .imported(existing.id)
                    importReport?.items[index].skippedExistingID = existing.id
                    importStage = "《\(existing.title)》已在书架，跳过相同文件"
                    continue
                }
                importStage = "正在保存第 \(index + 1) / \(urls.count) 本"
                try await add(imported.book, progress: imported.progress, source: imported.source, importToken: token)
                importReport?.items[index].state = .imported(imported.book.id)
            } catch {
                if error is CancellationError || Task.isCancelled || activeImportToken != token {
                    for remaining in index..<urls.count { importReport?.items[remaining].state = .failed("导入已取消") }
                    throw CancellationError()
                }
                let reason = error is DecodingError ? "文件内容无法解析，可能已损坏或不是有效的听页备份。请重新下载原文件后再导入。" : error.localizedDescription
                importReport?.items[index].state = .failed(reason)
                failures.append(url.lastPathComponent + "：" + reason)
            }
        }
        if !failures.isEmpty { throw ReaderError.message(failures.joined(separator: "\n")) }
    }
    func startListening(_ book: Book, showPlayer: Bool = true, from position: ReadingProgress? = nil) {
        guard let entry = presentableEntry(book.id) else { return }
        guard book.fields["comic"]?.bool != true else { message = "漫画没有可以朗读的文字。"; return }
        let stored = position ?? entry.listeningProgress ?? entry.progress
        // 构建 142：从存储位置开播前先按锚点校验/重定位（无锚点时只钳制，与旧行为一致），
        // 显式指定位置（position 参数）是用户当下意图，同样只做范围钳制。
        let target = LocatorBridge.textTarget(.init(stored), in: book).0
        let progress = ReadingProgress(chapter: target.chapter, position: target.position, anchor: target.anchor)
        recordActivity(.listening, for: book.id)
        player.start(book: book, chapter: progress.chapter, position: progress.position)
        showingPlayer = showPlayer
    }
    /// 明确从某章或某句开始听，只定位声音，不改变阅读位置。
    func listen(_ id: String, chapter: Int, position: Int = 0, showPlayer: Bool = true) {
        guard presentableEntry(id) != nil else { return }
        if player.book?.id == id {
            recordActivity(.listening, for: id)
            player.seek(chapter: chapter, position: position)
            if !player.playing { player.resume() }
            showingPlayer = showPlayer
        } else {
            run("正在准备朗读") { [self] in
                startListening(try await loadBook(id), showPlayer: showPlayer, from: .init(chapter: chapter, position: position))
            }
        }
    }
    /// 所有「听书」入口共用：正在听这本书时只继续并打开听读页，不从头重建朗读。
    func listen(_ id: String, showPlayer: Bool = true) {
        guard presentableEntry(id) != nil else { return }
        if player.book?.id == id {
            if !player.playing { player.resume() }
            showingPlayer = showPlayer
            return
        }
        run("正在打开") { [self] in
            startListening(try await loadBook(id), showPlayer: showPlayer)
        }
    }
    func category(_ row: ShelfEntry) -> String { categories[row.id] ?? "其他" }
    func markChapters(_ id: String, chapters: Set<Int>, read: Bool) async throws {
        try requireWritableLibrary()
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        guard publicationWrites.insert(id).inserted else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        defer { publicationWrites.remove(id) }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        var value = try await loadBook(id)
        var marked = Set(value.fields["nativeReadChapters"]?.array?.compactMap(\.int) ?? [])
        if read { marked.formUnion(chapters) } else { marked.subtract(chapters) }
        value.fields["nativeReadChapters"] = .array(marked.sorted().map { .number(Double($0)) })
        // 大书的整本编码放后台，避免阻塞界面。
        try await Task.detached(priority: .userInitiated) { try disk.write(value) }.value
        remember(value); objectWillChange.send()
    }
    func repair(_ id: String, from url: URL) async throws {
        try await replaceContent(id, notice: "书籍内容与封面已修复，书籍标识、书签和阅读进度已保留。") {
            let secured = url.startAccessingSecurityScopedResource(); defer { if secured { url.stopAccessingSecurityScopedResource() } }
            return try await Task.detached { try await BookImporter.readCoordinated(url) }.value
        }
    }
    /// 旧版导入的 MOBI/AZW3/FB2：用保留的原件转成 Readium 排版，并迁移进度与标注。
    func convertLegacyPublication(_ id: String) async throws {
        let book = try await loadBook(id)
        guard book.needsLegacyConversion else { return }
        guard let disk, let source = try disk.sourceURL(for: book) else { throw ReaderError.message("原文件缺失或已损坏，无法整理排版。") }
        try await replaceContent(id, notice: nil) {
            let staged = try EPUBSourceStaging(copying: source)
            let converted: Book
            if book.needsMobiConversion {
                converted = try await MobiConverter.book(staged.url, fallbackTitle: book.title, format: book.format.uppercased())
            } else {
                converted = try await Task.detached { try BookImporter.fb2(staged.url, title: book.title) }.value
            }
            return BookImporter.Imported(book: try converted.validated(), source: staged)
        }
    }
    private func replaceContent(_ id: String, notice: String?, read: () async throws -> BookImporter.Imported) async throws {
        try requireWritableLibrary()
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        let captured = owner, generation = libraryGeneration
        guard publicationWrites.insert(id).inserted else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        defer { publicationWrites.remove(id) }
        guard let row = entries.first(where: { $0.id == id }) else { return }
        let imported = try await read()
        var value = imported.book
        try checkOwner(captured)
        guard value.format.caseInsensitiveCompare(row.format) == .orderedSame else { throw ReaderError.message("请选择与原书相同格式的文件。") }
        value.fields["id"] = .string(id)
        let old = try await loadBook(id)
        for key in ["nativeReadChapters", "category"] { if let field = old.fields[key] { value.fields[key] = field } }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        let replacement = value
        let (prepared, counts) = try await Task.detached(priority: .userInitiated) {
            let prepared = try disk.prepareImport(replacement, source: imported.source, origin: .repaired)
            return (prepared, replacement.chapters.map { Sentence.split($0.text).count })
        }.value
        value = prepared.book
        try Task.checkCancellation(); try checkOwner(captured)
        guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
        if let index = entries.firstIndex(where: { $0.id == id }) {
            var next = entries; next[index].title = value.title; next[index].author = value.author; next[index].chapterCount = value.chapters.count
            next[index].sentenceCounts = counts
            next[index].intro = [value.fields["description"]?.string, value.fields["intro"]?.string]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            if value.format.uppercased() != "EPUB" {
                next[index].progress.chapter = max(0, min(row.progress.chapter, value.chapters.count - 1))
                if var listening = row.listeningProgress {
                    listening.chapter = min(max(0, listening.chapter), max(0, counts.count - 1))
                    listening.position = min(max(0, listening.position), max(0, counts[listening.chapter] - 1))
                    next[index].listeningProgress = listening
                }
                // 构建 142：修书是锚点的主战场——旧坐标在新内容上逐条校验/重定位后回写。
                // 进度与听书位置走 resolve（章钳制是旧行为，句号无锚点时同样只钳制）；
                // 书签与划线只重定位带锚点的条目，无锚点旧条目原样保留（同旧行为）。
                // 分句只发生在进度所在章与带锚点标注所在章，量级与标注数成正比。
                if case .number(let fraction)? = row.progress.locator?.object?["foliate"], fraction.isFinite {
                    // 网页渲染器只存了全书比例：按新内容的句数换算成章与句。
                    let target = ReaderPosition.at(fraction: fraction, counts: counts)
                    next[index].progress.chapter = target.chapter; next[index].progress.position = target.position
                    next[index].progress.anchor = nil; next[index].progress.locator = nil
                }
                next[index].progress = Locator.resolve(next[index].progress, in: value)
                if let listening = next[index].listeningProgress {
                    next[index].listeningProgress = Locator.resolve(listening, in: value)
                }
                next[index].bookmarks = Locator.relocated(next[index].bookmarks, in: value)
                if let highlights = next[index].highlights {
                    next[index].highlights = Locator.relocated(highlights, in: value)
                }
            }
            next[index] = LocatorMigration.invalidated(next[index])
            try catalogWrites.transaction { try disk.commitImport(prepared, catalog: next) }
            entries = next
            forget(id); remember(value)
            publicationGeneration[id] = UUID()
            if selectedBook?.id == id { selectedBook = value }
            indexLibrary(); scheduleLocatorMigration(id)
        }
        if player.book?.id == id { player.stop() }
        if let notice { notify(notice) }
    }
    /// TY-12 重新分章·预览：只读计算，不写盘；丢弃返回的计划即取消。
    /// 无法精确匹配的读听位置 / 书签 / 划线计入 plan.unmapped（> 0 时 commitResplit 拒绝提交）；
    /// 非 TXT、书不在架或正在保存时直接抛错。
    func previewResplit(_ id: String) async throws -> TXTResplitPlan {
        try requireWritableLibrary()
        guard let row = entries.first(where: { $0.id == id }), row.local, row.format.uppercased() == "TXT" else {
            throw ReaderError.message("只有 TXT 书籍可以重新分章。")
        }
        guard !publicationWrites.contains(id) else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        let old = try await loadBook(id)
        let captured = owner, generation = libraryGeneration
        let rule = TxtChapterRules.activeRegex(), maxLength = TxtChapterRules.maxLength
        let customRule = UserDefaults.standard.string(forKey: TxtChapterRules.activeKey) != nil
        let plan = try await Task.detached(priority: .userInitiated) {
            try TXTResplitter.makePlan(book: old, entry: row, rule: rule, maxLength: maxLength, customRule: customRule)
        }.value
        try Task.checkCancellation(); try checkOwner(captured)
        guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
        return plan
    }
    /// TY-12 重新分章·提交：新书与目录走同一个 prepareImport/commitImport 事务，中途失败整体回滚。
    /// unmapped > 0、或预览后书被改动（代际校验）时抛错，绝不有损提交。
    func commitResplit(_ plan: TXTResplitPlan) throws {
        guard plan.unmapped == 0 else {
            let detail = plan.unmappedDetails.prefix(3).joined(separator: "；")
            throw ReaderError.message("有 \(plan.unmapped) 处位置或标注无法精确匹配，未提交重新分章。" + (detail.isEmpty ? "" : "：" + detail))
        }
        try requireWritableLibrary()
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        guard !publicationWrites.contains(plan.bookID) else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        guard let index = entries.firstIndex(where: { $0.id == plan.bookID }) else {
            throw ReaderError.message("书籍已不在书架，请重新预览。")
        }
        let current = entries[index]
        guard current.local, current.chapterCount == plan.oldChapterCount,
              current.contentIdentity == plan.baseEntry.contentIdentity,
              try LocatorMigration.token(current) == LocatorMigration.token(plan.baseEntry) else {
            throw ReaderError.message("预览后书签或进度已变化，请重新预览后再提交。")
        }
        var next = entries
        next[index] = plan.migrated
        let prepared = try disk.prepareImport(plan.replacement, source: nil)
        try catalogWrites.transaction { try disk.commitImport(prepared, catalog: next) }
        entries = next
        forget(plan.bookID); remember(plan.replacement)
        publicationGeneration[plan.bookID] = UUID()
        if player.book?.id == plan.bookID { player.stop() }
        if selectedBook?.id == plan.bookID { selectedBook = plan.replacement }
        indexLibrary(); scheduleLocatorMigration(plan.bookID)
        notify("已重新分为 \(plan.newChapterCount) 章，书签、划线与读听位置已随内容迁移。")
    }
    /// 旧入口兼容：预览 + 立即提交；无法精确匹配时抛错，不再按章首粗略映射、不再清除已读章标记。
    func resplit(_ id: String) async throws {
        try commitResplit(await previewResplit(id))
    }
    /// 阅读页关闭（已保存最终位置）后，合并阅读期间被搁置的远端进度。
    func readerClosed(_ id: String) {
        flushPendingSaves()
        scheduleLocatorMigration(id)
        guard selectedBook?.id != id else { return }
        pullProgress()
    }
    func setReadingSurface(_ id: String, visible: Bool) {
        if visible { visibleReadingBookID = id }
        else if visibleReadingBookID == id { visibleReadingBookID = nil }
    }
    /// 全应用只用一个时钟。前台正文优先归为阅读，后台播放归为听书，避免同一时间重复计入。
    func recordUsageTick(seconds: Double, appActive: Bool) {
        guard !restoringLibrary else { return }
        if appActive, let id = visibleReadingBookID, let entry = entries.first(where: { $0.id == id }) {
            recordReading(seconds: seconds, bookID: id, title: entry.title)
        } else if player.playing && !player.buffering, let book = player.book {
            recordReading(seconds: seconds, bookID: book.id, title: book.title, listening: true)
        }
    }
    /// 记一段阅读或听书时间：按日累计（统计图表），并合并进这本书的当前阅读记录。
    func recordReading(seconds: Double, bookID: String? = nil, title: String = "", listening: Bool = false) {
        guard seconds > 0, seconds <= 30 else { return }
        recordActivity(seconds: seconds, bookID: bookID, title: title, listening: listening)
    }

}

import Security
/// 纯本地版：书库归属固定在本机。旧版登录用户的书存放在其账号目录下，首次启动时记住该目录并清除已无用的登录凭据。
enum LocalOwner {
    static let key = "library.owner"
    static func resolve() -> String {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: key), Book.validID(saved) { return saved }
        var owner = "guest"
        let legacyAccount = Data("tingye.vercel.session.v1".utf8)
        let candidates = [(try? Keychain.data("session")) ?? nil] + ["app:no-auth", "app"].map { (try? Keychain.data("", service: $0, account: legacyAccount)) ?? nil }
        for case let data? in candidates {
            if let value = try? JSONDecoder().decode([String: JSONValue].self, from: data), let id = value["user"]?.object?["userId"]?.string, Book.validID(id) { owner = id; break }
        }
        defaults.set(owner, forKey: key)
        try? Keychain.remove("session")
        for service in ["app:no-auth", "app"] { SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: legacyAccount] as CFDictionary) }
        return owner
    }
}

extension AppModel {
    /// Cancelling never writes a partial book; invoking again retries every unresolved reference.
    func locatorMigrationReceipt(_ id: String) -> LocatorMigrationReceipt? {
        if let receipt = locatorMigration.receipts[id] { return receipt }
        guard let disk, let receipt = try? disk.locatorReceipt(id) else { return nil }
        // 读盘一次即缓存：普通翻页的 progressOnly 短路不再逐页读盘（TY-31）。
        locatorMigration.committed(receipt)
        return receipt
    }
    func migrateLocators(_ id: String) async {
        scheduleLocatorMigration(id)
        // A foreground edit can supersede the task while we await it. Join its
        // replacement too, so returning never exposes a still-pending transaction.
        while let task = locatorTasks[id] { await task.value }
    }
    func cancelAllLocatorMigrations() {
        idleLocatorTask?.cancel(); idleLocatorTask = nil
        for id in locatorTasks.keys { cancelLocatorMigration(id) }
    }
    func cancelLocatorMigration(_ id: String) {
        locatorTasks[id]?.cancel()
        locatorMigration.set(.cancelled, for: id)
    }
    func scheduleIdleLocatorMigration(after delay: Duration = .seconds(2)) {
        idleLocatorTask?.cancel()
        idleLocatorTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self else { return }
            let ids = self.entries.filter(\.local).map(\.id)
            for id in ids {
                if Task.isCancelled { return }
                // Foreground opening has its own priority path; idle scanning yields to reading/audio.
                while self.selectedBook != nil || self.player.playing || self.restoringLibrary {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                }
                if let entry = self.entries.first(where: { $0.id == id && $0.local }),
                   let receipt = self.locatorMigrationReceipt(id),
                   LocatorMigration.isUpToDate(entry, receipt: receipt) {
                    if self.locatorMigration.receipts[id] == nil {
                        self.locatorMigration.committed(receipt)
                    }
                    continue
                }
                // An idle scan joins foreground work; it must not debounce/cancel
                // the transaction that a caller of migrateLocators is awaiting.
                if self.locatorTasks[id] == nil { self.scheduleLocatorMigration(id) }
                await self.locatorTasks[id]?.value
                await Task.yield()
            }
        }
    }
    func scheduleLocatorMigration(_ id: String, progressOnly: Bool = false) {
        guard !restoringLibrary, let disk, entries.contains(where: { $0.id == id && $0.local }) else { return }
        // 普通翻页/逐句进度只更新坐标；已完成迁移的书不必再整本重读、重写目录。
        if progressOnly, locatorMigrationReceipt(id) != nil { return }
        locatorTasks[id]?.cancel()
        let generation = libraryGeneration, captured = owner, token = UUID()
        locatorTaskTokens[id] = token
        locatorMigration.set(.waiting, for: id)
        locatorTasks[id] = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.locatorTaskTokens[id] == token { self.locatorTasks[id] = nil; self.locatorTaskTokens[id] = nil }
            }
            do {
                try await Task.sleep(for: .milliseconds(200))
                guard !self.publicationWrites.contains(id), !self.restoringLibrary,
                      let snapshot = self.entries.first(where: { $0.id == id }) else { throw CancellationError() }
                self.locatorMigration.set(.running, for: id)
                let book = try await Task.detached(priority: .utility) { try disk.readForMetadata(id) }.value
                try Task.checkCancellation()
                // 原件转换需要旧的全书比例，不能先把它改写为文字快照的定位器。
                guard !book.needsLegacyConversion else { self.locatorMigration.forget(id); return }
                try await Task.detached(priority: .utility) { try disk.snapshotForLocatorMigration(snapshot) }.value
                let bridge: LocatorBridge
                var sessionFile: PublicationStore.SessionFile?
                var store: PublicationStore?
                defer { if let sessionFile, let store { Task { await store.release(sessionFile) } } }
                if book.readsAsPublication {
                    let publications = try self.publicationStore(); store = publications
                    let prepared = try await publications.prepare(book)
                    let pin = try await publications.pin(prepared); sessionFile = pin
                    let publication = try await ReadiumService().open(pin.url)
                    let toc = (try? await publication.tableOfContents().get()) ?? []
                    var titles: [String: String] = [:]
                    for link in publication.readingOrder { titles[link.href] = link.title }
                    for row in ReadiumReaderSession.flatten(toc) {
                        if let href = PublicationMap.normalized(row.link.href), titles[href] == nil { titles[href] = row.link.title }
                    }
                    let map = prepared.map ?? PublicationMap(book: book, readingOrder: publication.readingOrder.map(\.href), titles: titles, revision: prepared.revision)
                    bridge = try LocatorBridge(book: book, map: map, publication: publication)
                } else {
                    let revision = try await Task.detached(priority: .utility) { try LocatorBridge.logicalRevision(for: book) }.value
                    bridge = try LocatorBridge(book: book, publicationRevision: revision)
                }
                let (migrated, receipt) = try await self.locatorMigration.convert(snapshot, using: bridge)
                try Task.checkCancellation()
                guard self.libraryGeneration == generation, self.owner == captured, !self.restoringLibrary,
                      !self.publicationWrites.contains(id), self.locatorTaskTokens[id] == token,
                      let index = self.entries.firstIndex(where: { $0.id == id }),
                      try LocatorMigration.token(self.entries[index]) == LocatorMigration.token(snapshot) else { throw CancellationError() }
                var next = self.entries
                next[index].progress = migrated.progress; next[index].listeningProgress = migrated.listeningProgress
                next[index].bookmarks = migrated.bookmarks; next[index].highlights = migrated.highlights
                // Both calls are synchronous here: no lifecycle or edit can interleave the validation and atomic catalog write.
                let changedReading = migrated.progress.locator != snapshot.progress.locator && migrated.progress.updatedAt > 0
                if changedReading {
                    // 补定位器不是一次阅读。改成当前时间会让后扫描的书变成「最近在读」，书房大卡和退出重开都会跟错书。
                    // 只在不越过更近的书时把时钟推进 1 毫秒，同步才能把新定位器发出去，阅读顺序保持不变。
                    let own = max(snapshot.lastReadAt ?? 0, snapshot.progress.updatedAt)
                    let bumped = snapshot.progress.updatedAt + 0.001
                    let passesNewerBook = next.enumerated().contains { offset, entry in
                        offset != index && self.readingRecency(for: entry) > own && bumped >= self.readingRecency(for: entry)
                    }
                    if !passesNewerBook { next[index].progress.updatedAt = bumped }
                }
                try self.saveCatalogTransaction(next)
                self.entries = next
                try? disk.saveLocatorReceipt(receipt)
                self.locatorMigration.committed(receipt)
                if changedReading, self.sync.push(self.entries[index]) { self.sync.recordCommit(1) }
            } catch is CancellationError {
                if self.locatorTaskTokens[id] == token {
                    self.locatorMigration.set(.cancelled, for: id)
                    if !Task.isCancelled, self.libraryGeneration == generation, !self.restoringLibrary {
                        Task { @MainActor [weak self] in
                            await Task.yield()
                            guard let self, self.libraryGeneration == generation, self.locatorTasks[id] == nil else { return }
                            self.scheduleLocatorMigration(id)
                        }
                    }
                }
            } catch {
                if self.locatorTaskTokens[id] == token { self.locatorMigration.set(.failed(error.localizedDescription), for: id) }
            }
        }
    }
}

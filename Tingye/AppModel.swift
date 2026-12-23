import SwiftUI
import Combine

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
    var sentence: String? { length > 0 ? "\(current) / \(length) 句" : nil }

    init(chapter: Int, count: Int, position: Int, counts: [Int]?, currentCount: Int = 0) {
        self.count = max(0, count)
        let index = min(max(0, chapter), max(1, count) - 1)
        number = count > 0 ? index + 1 : 0
        unit = "章"
        let indexed = counts?.count == count && count > 0 ? counts : nil
        length = indexed?[index] ?? currentCount
        current = min(max(0, position), max(1, length) - 1) + 1
        within = length > 0 ? Double(current) / Double(length) : nil
        if let indexed {
            var before = 0.0, total = 0.0
            for (i, n) in indexed.enumerated() {
                if i == index { before = total }
                total += Double(max(1, n))
            }
            whole = (before + Double(current)) / total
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
        if isComic || format.uppercased() == "PDF" {
            return ReaderProgress(page: progress.chapter, count: chapterCount).whole
        }
        return ReaderProgress(chapter: progress.chapter, count: chapterCount, position: progress.position,
                              counts: sentenceCounts).whole
    }
    var percentText: String { started ? ReaderProgress.percent(readFraction) : "未开卷" }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var entries: [ShelfEntry] = []
    /// 需要处理的错误；普通成功使用 notice，不再要求点确认。
    @Published var message: String?
    @Published var notice: AppNotice?
    @Published private(set) var importReport: ImportReport?
    private var noticeTask: Task<Void, Never>?
    private var listeningObserver: AnyCancellable?
    @Published var busy = false
    @Published var activity = ""
    @Published var tab = 1
    /// 首页搜索交给书架处理，沿用同一套跨分组搜索，不建立第二份查询状态。
    @Published var shelfSearchRequested = false
    /// 书架排序方式:recent 最近阅读 / title 书名 / author 作者 / added 添加时间
    @Published var sortOrder = "recent"
    @Published var selectedBook: Book?
    @Published var showingPlayer = false
    /// 当前真正显示正文的书；展开全屏听书页时暂时清空。
    @Published private(set) var visibleReadingBookID: String?
    /// 一次性跳转目标：阅读页打开时消费（今日一句「从这句读」），不改动书架上的进度，直到读者在那里翻页或关闭。
    struct ReaderJump: Equatable {
        let id: String
        let target: LocatorTarget
        var chapter: Int { target.chapter }
        var position: Int { target.position }
    }
    @Published var readerJump: ReaderJump?
    @Published var readingSeconds: [String: Double] = [:]
    /// 逐次阅读 / 听书记录（统计页的时段与排行），按书库保存在本机
    @Published var sessions: [ReadingSession] = []
    /// 隐藏模式：用面容 ID / 密码验证后，本次运行期间显示隐藏的书
    @Published var hiddenUnlocked = false
    /// 书架用的轻量索引：封面缩略图与分类在后台读取，不把整本书留在内存里。
    @Published private(set) var covers: [String: UIImage] = [:]
    @Published private(set) var categories: [String: String] = [:]
    private var indexed: Set<String> = []
    private var cacheOrder: [String] = []
    private var coverOrder: [String] = []
    static let maxCachedCovers = 160
    nonisolated(unsafe) private var memoryWarningObserver: NSObjectProtocol?
    private static let dayFormatter: DateFormatter = { let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()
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
    @Published var pendingRestore: ICloudArchive?
    @Published var backupUpload: ICloudUploadStatus?
    var icloudTask: Task<Void, Never>?
    var uploadTask: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var openActivityToken: UUID?
    private var catalogSaveTask: Task<Void, Never>?
    private var catalogDirty = false
    var sessionsSaveTask: Task<Void, Never>?
    var sessionsDirty = false
    /// 还原替换书库期间暂停目录和书籍写入。
    @Published var restoringLibrary = false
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
        visibleEntries.lazy.filter { $0.local && !$0.isComic }
            .max { readingRecency(for: $0) < readingRecency(for: $1) }
    }
    var lastReadingBook: ShelfEntry? {
        visibleEntries.filter { $0.local && ($0.started || $0.lastReadAt != nil) }
            .max { readingRecency(for: $0) < readingRecency(for: $1) }
    }
    func readingRecency(for entry: ShelfEntry) -> Double {
        max(entry.lastReadAt ?? 0, entry.progress.updatedAt)
    }

    init(disk suppliedDisk: LibraryDisk? = nil, progressSync: ProgressSync? = nil) {
        owner = suppliedDisk?.root.lastPathComponent ?? LocalOwner.resolve()
        sync = progressSync ?? ProgressSync()
        do {
            if let suppliedDisk {
                disk = suppliedDisk; entries = try suppliedDisk.catalog(); indexLibrary(); scheduleIdleLocatorMigration()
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
            indexed.remove(key)
            removedCovers = true
        }
        if removedCovers {
            covers = nextCovers
            coverOrder.removeAll { !protected.contains($0) }
        }
    }
    func loadLibrary() throws {
        try requireWritableLibrary()
        flushPendingSaves()
        player.stop(); selectedBook = nil
        invalidateLibraryCache()
        let next = try LibraryDisk(owner: owner)
        var rows = try next.catalog()
        let migrationMarker = next.root.appendingPathComponent("legacy-migration-v1.complete")
        var shouldMigrate = !FileManager.default.fileExists(atPath: migrationMarker.path)
        var legacyRows: [String: [String: JSONValue]] = [:]
        if shouldMigrate {
            do { legacyRows = try LegacyCatalog.entries(owner: owner) }
            catch { shouldMigrate = false; message = "旧版书架目录暂时无法读取，原文件已保留：" + error.localizedDescription }
        }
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
        try next.saveCatalog(rows)
        if shouldMigrate { try Data("complete".utf8).write(to: migrationMarker, options: .atomic) }
        readiumPublicationStore = nil
        disk = next; entries = rows
        readingSeconds = UserDefaults.standard.dictionary(forKey: "reading.seconds." + owner) as? [String: Double] ?? [:]
        loadSessions()
        indexLibrary()
        scheduleIdleLocatorMigration()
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
        Task { defer { busy = false; activity = "" }; do { try await operation() } catch is CancellationError {} catch { message = error.localizedDescription } }
    }
    func open(_ entry: ShelfEntry) {
        readerJump = nil
        openBook(entry)
    }
    /// 打开到指定的章与句。
    func open(_ entry: ShelfEntry, chapter: Int, position: Int) {
        open(entry, target: .init(chapter: chapter, position: position))
    }
    func open(_ entry: ShelfEntry, target: LocatorTarget) {
        readerJump = ReaderJump(id: entry.id, target: target)
        openBook(entry)
    }
    private func openBook(_ entry: ShelfEntry) {
        scheduleLocatorMigration(entry.id)
        guard !restoringLibrary else { return }
        openTask?.cancel()
        if let cached = cache[entry.id] {
            if openActivityToken != nil { openActivityToken = nil; busy = false; activity = "" }
            recordActivity(.reading, for: entry.id)
            selectedBook = cached
            return
        }
        let token: UUID?
        if !busy || openActivityToken != nil {
            let next = UUID()
            openActivityToken = next
            busy = true; activity = "正在翻开《\(entry.title)》"
            token = next
        } else {
            token = nil
        }
        openTask = Task { [weak self] in
            defer {
                if let self, let token, self.openActivityToken == token {
                    self.openActivityToken = nil; self.busy = false; self.activity = ""
                }
            }
            guard let self else { return }
            do {
                let loaded = try await self.loadBook(entry.id)
                try Task.checkCancellation()
                self.recordActivity(.reading, for: entry.id)
                self.selectedBook = loaded
            } catch is CancellationError {} catch {
                self.message = error.localizedDescription
            }
        }
    }
    /// 在后台读取并解码：多图 EPUB 的书籍文件可达上百 MB，放在主线程会让翻开时整屏卡住。
    func loadBook(_ id: String) async throws -> Book {
        try requireWritableLibrary()
        if let value = cache[id] { return value }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        let generation = libraryGeneration
        let value = try await Task.detached(priority: .userInitiated) { try disk.read(id) }.value
        guard !restoringLibrary, generation == libraryGeneration else { throw CancellationError() }
        remember(value); return value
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
        cache = [:]; cacheOrder = []; covers = [:]; coverOrder = []; categories = [:]; indexed = []
    }
    func requireWritableLibrary() throws {
        guard !restoringLibrary else { throw ReaderError.message("正在还原书库，请完成后重试。") }
    }
    /// 提交旧目录后，取消并等候全部后台索引任务，避免它们写入替换后的书库。
    func beginLibraryRestore() async throws -> [ShelfEntry] {
        try requireWritableLibrary()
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
            entries = restored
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
        indexed.remove(id); disk?.removeIndex(id)
        if let store = readiumPublicationStore { Task { try? await store.invalidate(id) } }
        SpotlightIndex.remove(bookIDs: [id])
    }

    private struct IndexBatchItem: @unchecked Sendable {
        let id: String
        let category: String?
        let cover: UIImage?
        let counts: [Int]?
        let intro: String?
    }

    private func applyIndexBatch(_ batch: [IndexBatchItem], generation: UUID, captured: String) {
        guard !batch.isEmpty, !restoringLibrary, libraryGeneration == generation, owner == captured else { return }
        var nextEntries = entries
        var entriesChanged = false
        var nextCategories = categories
        var categoriesChanged = false
        var nextCovers = covers
        var coversChanged = false
        let protected = Set([selectedBook?.id, player.book?.id].compactMap { $0 })

        for item in batch where indexed.contains(item.id) {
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
        // 只裁剪内存封面缩略图，不移出 indexed，避免超过 maxCachedCovers 的书库反复重索引与反复刷新 Spotlight。
        while coverOrder.count > Self.maxCachedCovers,
              let evictIndex = coverOrder.firstIndex(where: { !protected.contains($0) }) {
            let evicted = coverOrder.remove(at: evictIndex)
            nextCovers[evicted] = nil
            coversChanged = true
        }
        if entriesChanged {
            entries = nextEntries
            scheduleCatalogSave()
        }
        if categoriesChanged { categories = nextCategories }
        if coversChanged { covers = nextCovers }
        let batchIDs = Set(batch.map(\.id))
        let spotlightEntries = entries.filter { batchIDs.contains($0.id) }
        if !spotlightEntries.isEmpty {
            SpotlightIndex.sync(entries: spotlightEntries)
        }
    }

    /// 在后台为尚未索引的本机书籍读取分类与封面缩略图，按批次合并提交主线程状态以减少大书库重绘。
    func indexLibrary() {
        guard !restoringLibrary, let disk else { return }
        // 按最近阅读时间从旧到新处理，使最近常读的书籍最后写入 LRU 封面缓存并优先保留。
        let ids = entries
            .filter { $0.local && !indexed.contains($0.id) }
            .sorted { readingRecency(for: $0) < readingRecency(for: $1) }
            .map(\.id)
        guard !ids.isEmpty else { return }
        indexed.formUnion(ids)
        let captured = owner, generation = libraryGeneration, taskID = UUID()
        // 句数索引已在书架目录里、且有缩略图缓存的书，直接读缓存，不必解码整本书。
        let counted = Set(entries.filter { $0.sentenceCounts != nil }.map(\.id))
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
                    guard let book = try? disk.read(id) else { continue }
                    guard !Task.isCancelled else { break }
                    let counts = book.chapters.map { Sentence.split($0.text).count }
                    let category = book.fields["category"]?.string
                    let intro = [book.fields["description"]?.string, book.fields["intro"]?.string]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty }
                    let cover = book.coverData.flatMap(UIImage.init(data:))?.preparingThumbnail(of: CGSize(width: 240, height: 343))
                    let coverData = cover?.jpegData(compressionQuality: 0.85)
                    guard !Task.isCancelled else { break }
                    disk.saveIndex(id, category: category, cover: coverData)
                    guard !Task.isCancelled else { break }
                    pending.append(IndexBatchItem(id: id, category: category, cover: cover, counts: counts, intro: intro))
                }
                if pending.count >= batchSize {
                    let chunk = pending
                    pending.removeAll(keepingCapacity: true)
                    await MainActor.run { [weak self] in
                        self?.applyIndexBatch(chunk, generation: generation, captured: captured)
                    }
                }
            }
            if !pending.isEmpty && !Task.isCancelled {
                let chunk = pending
                await MainActor.run { [weak self] in
                    self?.applyIndexBatch(chunk, generation: generation, captured: captured)
                }
            }
            await MainActor.run { [weak self] in self?.indexTasks[taskID] = nil }
        }
    }
    /// 写入新导入的书籍。编码、校验与逐章分句在后台进行，大书导入不阻塞界面。
    func add(_ input: Book, progress: ReadingProgress = .init(), source: EPUBSourceStaging? = nil) async throws {
        try requireWritableLibrary()
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        guard publicationWrites.insert(input.id).inserted else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        defer { publicationWrites.remove(input.id) }
        let generation = libraryGeneration, captured = owner
        let prepared = try await Task.detached(priority: .userInitiated) {
            try disk.prepareImport(input, source: source)
        }.value
        try Task.checkCancellation(); try checkOwner(captured)
        guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
        let book = prepared.book
        var entry = await Task.detached(priority: .userInitiated) { ShelfEntry(book: book, progress: progress) }.value
        try Task.checkCancellation(); try checkOwner(captured)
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
        try disk.commitImport(prepared, catalog: updated)
        catalogSaveTask?.cancel(); catalogDirty = false
        entries = updated; forget(book.id); remember(book)
        if player.book?.id == book.id { player.stop() }
        publicationGeneration[book.id] = UUID()
        if selectedBook?.id == book.id { selectedBook = book }
        indexLibrary(); scheduleLocatorMigration(book.id)
    }
    func scheduleCatalogSave() {
        guard !restoringLibrary else { return }
        catalogDirty = true
        catalogSaveTask?.cancel()
        catalogSaveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
            self?.flushCatalogSave()
        }
    }
    private func commitCatalogSave() throws {
        guard !restoringLibrary else { return }
        catalogSaveTask?.cancel()
        catalogSaveTask = nil
        guard catalogDirty, let disk else { return }
        try disk.saveCatalog(entries)
        catalogDirty = false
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
        if locator != nil, publicationGeneration[id] != generation { return }
        guard !restoringLibrary else { return }
        guard let i = entries.firstIndex(where: { $0.id == id }), entries[i].local,
              var progress = sync.update(entries[i], chapter: chapter, position: position, locator: locator, revision: revision) else { return }
        progress.anchor = locatorAnchor(bookID: id, chapter: chapter, position: position)
        if let locator { progress.locator = locator; progress.locatorVersion = LocatorBridge.version; progress.publicationRevision = revision }
        entries[i].progress = progress
        if sync.push(entries[i]) { sync.recordCommit(1) }
        scheduleCatalogSave()
        if locator == nil { scheduleLocatorMigration(id) }
    }
    /// 听书进度独立存盘，不推送到 iCloud 的阅读位置，也不改变最近阅读排序。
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
            scheduleLocatorMigration(id)
        }
    }
    func bookmark(_ id: String, chapter: Int, position: Int, excerpt: String, locator: JSONValue? = nil, revision: String? = nil, generation: UUID? = nil) {
        if locator != nil, publicationGeneration[id] != generation { return }
        guard !restoringLibrary else { return }
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        var next = entries
        if let index = next[i].bookmarks.firstIndex(where: { $0.chapter == chapter && $0.position == position }) { next[i].bookmarks.remove(at: index) }
        else { next[i].bookmarks.append(Bookmark(chapter: chapter, position: position, excerpt: String(excerpt.prefix(80)),
                                                  anchor: locatorAnchor(bookID: id, chapter: chapter, position: position),
                                                  locator: locator, locatorVersion: locator == nil ? nil : LocatorBridge.version, publicationRevision: revision)) }
        do {
            try disk?.saveCatalog(next)
            catalogSaveTask?.cancel(); catalogDirty = false
            entries = next; scheduleLocatorMigration(id)
        } catch { message = error.localizedDescription }
    }
    func removeLocal(_ id: String) throws {
        try requireWritableLibrary()
        guard !publicationWrites.contains(id) else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        var next = entries
        next.removeAll { $0.id == id }
        // Roll back catalog, Book and source together if any part of deletion fails.
        try disk?.remove(id, catalog: next)
        catalogSaveTask?.cancel(); catalogDirty = false
        entries = next; forget(id)
        if player.book?.id == id { player.stop() }
    }
    /// 删除本机副本，并从全部 iCloud 备份快照与进度同步中移除该书。iCloud 失败时本机副本保留，可重试。
    func removeLocalAndICloud(_ id: String) {
        run("正在删除本机与 iCloud 副本") { [self] in
            guard let entry = entries.first(where: { $0.id == id }) else { return }
            let store = try await Task.detached(priority: .utility) { try ICloudBackupStore.connected() }.value
            let result = try await Task.detached(priority: .utility) { try await store.removeBook(id) }.value
            sync.removeProgress(entry)
            try removeLocal(id)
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
        if !busy { notice = nil; message = nil }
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
    func importFiles(_ urls: [URL]) async throws {
        try requireWritableLibrary()
        guard !urls.isEmpty else { return }
        guard importReport?.finished != false else { throw ReaderError.message("已有导入任务，请等待完成后重试。") }
        importReport = ImportReport(items: urls.map { ImportItem(name: $0.lastPathComponent) })
        // 解析中的导入也属于写入事务，防止旧文件在还原完成后才继续提交。
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        let captured = owner, generation = libraryGeneration
        var failures: [String] = []
        for (index, url) in urls.enumerated() {
            importReport?.items[index].state = .importing
            do {
                let secured = url.startAccessingSecurityScopedResource(); defer { if secured { url.stopAccessingSecurityScopedResource() } }
                let imported = try await Task.detached(priority: .userInitiated) { try await BookImporter.readCoordinated(url) }.value
                try checkOwner(captured)
                guard generation == libraryGeneration, !restoringLibrary else { throw CancellationError() }
                try Task.checkCancellation()
                try await add(imported.book, progress: imported.progress, source: imported.source)
                importReport?.items[index].state = .imported(imported.book.id)
            } catch {
                let reason = error is DecodingError ? "文件内容无法解析，可能已损坏或不是有效的听页备份。请重新下载原文件后再导入。" : error.localizedDescription
                importReport?.items[index].state = .failed(reason)
                failures.append(url.lastPathComponent + "：" + reason)
            }
        }
        if !failures.isEmpty { throw ReaderError.message(failures.joined(separator: "\n")) }
    }
    func startListening(_ book: Book, showPlayer: Bool = true, from position: ReadingProgress? = nil) {
        guard !restoringLibrary else { return }
        guard book.fields["comic"]?.bool != true else { message = "漫画没有可以朗读的文字。"; return }
        let entry = entries.first(where: { $0.id == book.id })
        let stored = position ?? entry?.listeningProgress ?? entry?.progress ?? .init()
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
        guard !restoringLibrary else { return }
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
        guard !restoringLibrary else { return }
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
        try requireWritableLibrary()
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        let captured = owner, generation = libraryGeneration
        guard publicationWrites.insert(id).inserted else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        defer { publicationWrites.remove(id) }
        guard let row = entries.first(where: { $0.id == id }) else { return }
        let secured = url.startAccessingSecurityScopedResource(); defer { if secured { url.stopAccessingSecurityScopedResource() } }
        let imported = try await Task.detached { try await BookImporter.readCoordinated(url) }.value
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
            try disk.commitImport(prepared, catalog: next)
            catalogSaveTask?.cancel(); catalogDirty = false
            entries = next
            forget(id); remember(value)
            publicationGeneration[id] = UUID()
            if selectedBook?.id == id { selectedBook = value }
            indexLibrary(); scheduleLocatorMigration(id)
        }
        if player.book?.id == id { player.stop() }
        notify("书籍内容与封面已修复，书籍标识、书签和阅读进度已保留。")
    }
    /// 用当前「TXT 分章规则」重新分章：把现有章节拼回原文再切分，阅读进度按字数映射到新章节开头。
    func resplit(_ id: String) async throws {
        try requireWritableLibrary()
        activeBookWrites += 1; defer { activeBookWrites -= 1 }
        guard publicationWrites.insert(id).inserted else { throw ReaderError.message("这本书正在保存，请稍后重试。") }
        defer { publicationWrites.remove(id) }
        guard let row = entries.first(where: { $0.id == id }), row.format.uppercased() == "TXT" else {
            throw ReaderError.message("只有 TXT 书籍可以重新分章。")
        }
        let old = try await loadBook(id)
        let rule = TxtChapterRules.activeRegex(), maxLength = TxtChapterRules.maxLength
        let (value, counts, newChapter, newListeningChapter) = try await Task.detached(priority: .userInitiated) { [disk] () -> (Book, [Int], Int, Int?) in
            let source = old.chapters.map { $0.title == old.title || $0.title == "卷首" ? $0.text : $0.title + "\n" + $0.text }.joined(separator: "\n")
            var next = old
            next.fields["chapters"] = .array(BookImporter.splitText(source, title: old.title, rule: rule, maxLength: maxLength).map { .object($0.fields) })
            next.fields["nativeReadChapters"] = nil
            func mappedChapter(_ progress: ReadingProgress) -> Int {
                let offset = old.chapters.prefix(max(0, progress.chapter)).reduce(0) { $0 + $1.text.count }
                var total = 0, target = 0
                for (index, chapter) in next.chapters.enumerated() {
                    if total + chapter.text.count > offset { target = index; break }
                    total += chapter.text.count; target = index
                }
                return target
            }
            try disk?.write(next)
            return (next, next.chapters.map { Sentence.split($0.text).count }, mappedChapter(row.progress), row.listeningProgress.map(mappedChapter))
        }.value
        forget(id); remember(value); indexLibrary()
        if let index = entries.firstIndex(where: { $0.id == id }) {
            var next = entries
            next[index].chapterCount = value.chapters.count
            next[index].sentenceCounts = counts
            if let newListeningChapter, var listening = row.listeningProgress {
                listening.chapter = newListeningChapter; listening.position = 0
                next[index].listeningProgress = listening
            }
            try disk?.saveCatalog(next)
            catalogSaveTask?.cancel(); catalogDirty = false
            entries = next
        }
        if player.book?.id == id { player.stop() }
        saveProgress(id, chapter: newChapter, position: 0)
        notify("已重新分为 \(value.chapters.count) 章，阅读位置移到相近章节开头。")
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
        let before = readingSeconds[Self.dayKey(Date())] ?? 0
        readingSeconds[Self.dayKey(Date()), default: 0] += seconds
        GeneralSettings.celebrateIfGoalReached(before: before, after: before + seconds, model: self)
        if let bookID { appendSession(seconds: seconds, bookID: bookID, title: title, listening: listening) }
        else { scheduleSessionsSave() }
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
        guard let disk else { return nil }
        return try? disk.locatorReceipt(id)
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
    func scheduleLocatorMigration(_ id: String) {
        guard !restoringLibrary, let disk, entries.contains(where: { $0.id == id && $0.local }) else { return }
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
                try await Task.detached(priority: .utility) { try disk.snapshotForLocatorMigration(snapshot) }.value
                let book = try await Task.detached(priority: .utility) { try disk.read(id) }.value
                let bridge: LocatorBridge
                var sessionFile: PublicationStore.SessionFile?
                var store: PublicationStore?
                defer { if let sessionFile, let store { Task { await store.release(sessionFile) } } }
                if book.format.uppercased() == "EPUB" {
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
                try disk.saveCatalog(next)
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

import SwiftUI
import LocalAuthentication

// MARK: - 书库整理：分组、隐藏、划线、阅读记录（参照 PureLibro 的书库管理）

extension AppModel {

    // MARK: 书库目录编辑

    /// 修改若干书的书库条目并写回目录；写盘失败时界面不变并提示。
    func updateEntries(_ ids: Set<String>, _ change: (inout ShelfEntry) -> Void) {
        guard !restoringLibrary else { message = "正在还原书库，请完成后再修改。"; return }
        var next = entries
        for i in next.indices where ids.contains(next[i].id) { change(&next[i]) }
        do { try saveCatalogTransaction(next); entries = next; for id in ids { scheduleLocatorMigration(id) } }
        catch { message = "书库保存失败：" + error.localizedDescription }
    }

    /// 当前可见的书：隐藏的书只在解锁隐藏模式后出现。
    var visibleEntries: [ShelfEntry] { hiddenUnlocked ? entries : entries.filter { !$0.isHidden } }

    /// 隐藏模式未解锁时，阅读记录也不能透露书名、封面或阅读时间。
    var visibleSessions: [ReadingSession] {
        Self.visibleSessions(sessions, entries: entries, hiddenUnlocked: hiddenUnlocked)
    }
    static func visibleSessions(_ sessions: [ReadingSession], entries: [ShelfEntry], hiddenUnlocked: Bool) -> [ReadingSession] {
        guard !hiddenUnlocked else { return sessions }
        let ids = Set(entries.lazy.filter { !$0.isHidden }.map(\.id))
        return sessions.filter { ids.contains($0.bookID) }
    }

    var visibleArchivedDays: [ArchivedReadingDay] {
        guard !hiddenUnlocked, !archivedReadingDays.isEmpty else { return archivedReadingDays }
        let ids = Set(visibleEntries.map(\.id))
        return archivedReadingDays.filter { ids.contains($0.bookID) }
    }

    /// 日汇总和明细共用可见范围。没有书籍归属的历史差额无法判断隐私，仅解锁后计为未分类。
    var visibleReadingSeconds: [String: Double] {
        var totals: [String: Double] = [:]
        for row in visibleArchivedDays { totals[row.day, default: 0] += row.seconds }
        // 同一天的连续记录共用一个日键，避免对每条记录都调用 DateFormatter。
        let calendar = Calendar.current
        var day: DateInterval?
        var key = ""
        for row in visibleSessions {
            if day?.includesReading(row.start) != true {
                day = calendar.dateInterval(of: .day, for: row.start)
                key = Self.dayKey(row.start)
            }
            totals[key, default: 0] += row.seconds
        }
        if hiddenUnlocked { totals.merge(readingSeconds, uniquingKeysWith: max) }
        return totals
    }

    // MARK: 分组（多级，路径以「/」分隔）

    /// 全部分组路径（含各级父路径），按名称排序
    var groupPaths: [String] {
        var paths = Set<String>()
        for entry in visibleEntries {
            guard let group = entry.group, !group.isEmpty else { continue }
            let parts = group.split(separator: "/").map(String.init)
            for index in parts.indices { paths.insert(parts.prefix(index + 1).joined(separator: "/")) }
        }
        return paths.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// 某一层的直接子分组名（parent 为 nil 表示顶层）
    func subgroups(of parent: String?) -> [String] {
        let prefix = parent.map { $0 + "/" } ?? ""
        let depth = parent.map { $0.split(separator: "/").count + 1 } ?? 1
        return groupPaths.filter { $0.hasPrefix(prefix) && $0.split(separator: "/").count == depth }
    }

    /// 分组内（含子分组）的全部书
    func books(inGroup path: String) -> [ShelfEntry] {
        visibleEntries.filter { guard let group = $0.group else { return false }; return group == path || group.hasPrefix(path + "/") }
    }

    func move(_ ids: Set<String>, toGroup path: String?) {
        let clean = path.map(Self.normalizedGroup).flatMap { $0.isEmpty ? nil : $0 }
        updateEntries(ids) { $0.group = clean }
    }

    /// 重命名分组：子分组一并改名
    func renameGroup(_ old: String, to new: String) {
        let target = Self.normalizedGroup(new)
        guard !target.isEmpty, target != old else { return }
        let ids = Set(entries.filter { $0.group == old || ($0.group ?? "").hasPrefix(old + "/") }.map(\.id))
        updateEntries(ids) { entry in
            guard let group = entry.group else { return }
            entry.group = target + group.dropFirst(old.count)
        }
    }

    /// 预览与执行使用同一批条目，不依赖当前书架类型。隐藏书即使已解锁也不移动。
    struct GroupRemoval: Equatable {
        let path: String
        let originals: [String: String]
        let comics: Int
        let subgroups: Int

        func destination(for original: String, keepingChildren: Bool) -> String? {
            let parent = path.split(separator: "/").dropLast().joined(separator: "/")
            let suffix = keepingChildren ? String(original.dropFirst(path.count + 1)) : ""
            let joined = [parent, suffix].filter { !$0.isEmpty }.joined(separator: "/")
            return joined.isEmpty ? nil : joined
        }
    }

    func groupRemoval(_ path: String) -> GroupRemoval {
        var originals = [String: String](), children = Set<String>()
        var comics = 0
        for entry in books(inGroup: path) where !entry.isHidden {
            guard let group = entry.group else { continue }
            originals[entry.id] = group
            if entry.isComic { comics += 1 }
            var child = path
            for name in group.dropFirst(path.count).split(separator: "/") {
                child += "/" + name
                children.insert(child)
            }
        }
        return GroupRemoval(path: path, originals: originals, comics: comics, subgroups: children.count)
    }

    func applyRemoval(_ plan: GroupRemoval, keepingChildren: Bool, undo: Bool = false) -> Bool {
        let ids = Set(plan.originals.keys)
        guard !ids.isEmpty, !restoringLibrary else { return false }
        let destinations = plan.originals.mapValues { plan.destination(for: $0, keepingChildren: keepingChildren) }
        func matches(_ entry: ShelfEntry, moved: Bool) -> Bool {
            !entry.isHidden && entry.group == (moved ? (destinations[entry.id] ?? nil) : plan.originals[entry.id])
        }
        let current = entries.filter { ids.contains($0.id) }
        guard current.count == ids.count, current.allSatisfy({ matches($0, moved: undo) }),
              undo || groupRemoval(plan.path) == plan else {
            message = L("分组已更改，请重新确认。")
            return false
        }
        updateEntries(ids) { entry in
            entry.group = undo ? plan.originals[entry.id] : (destinations[entry.id] ?? nil)
        }
        return entries.filter { ids.contains($0.id) }.allSatisfy { matches($0, moved: !undo) }
    }

    nonisolated static func normalizedGroup(_ raw: String) -> String {
        raw.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "/")
    }

    // MARK: 隐藏

    func setHidden(_ ids: Set<String>, _ hidden: Bool) {
        updateEntries(ids) { $0.hidden = hidden ? true : nil }
        let affected = entries.filter { ids.contains($0.id) }
        if !affected.isEmpty { SpotlightIndex.sync(entries: affected) }
    }

    /// 打开隐藏模式：面容 ID / 触控 ID / 设备密码验证通过后，本次运行期间显示隐藏的书
    func unlockHidden() async {
        let token = UUID()
        hiddenAccessRequest = token
        guard PrivacyLock.available else { message = PrivacyLock.unavailableMessage; return }
        if await PrivacyLock.authenticate(reason: "显示隐藏的书籍"), hiddenAccessRequest == token,
           !Task.isCancelled { hiddenUnlocked = true }
    }

    /// 在后台重新上锁时，已打开的私密正文与完整听书页不能绕过书架过滤。
    func relockHiddenBooks() {
        hiddenAccessRequest = nil
        hiddenUnlocked = false
        func hidden(_ id: String) -> Bool { entries.first { $0.id == id }?.isHidden == true }
        if let id = selectedBook?.id, hidden(id) { selectedBook = nil }
        if let id = readerJump?.id, hidden(id) { readerJump = nil }
        // 既有契约（testRelockClosesOnlyPrivateSurfacesWithoutErasingPlayback）：
        // 重新上锁只关闭私密界面，不擦除播放状态。
        if let id = player.book?.id, hidden(id) { showingPlayer = false }
    }

    func removeBookmark(_ bookID: String, id: UUID) {
        updateEntries([bookID]) { $0.bookmarks.removeAll { $0.id == id } }
    }

    // MARK: 划线与笔记

    func addHighlight(_ bookID: String, _ highlight: Highlight) {
        var highlight = highlight
        // 构建 142：创建处（阅读页选区）已带锚点时直接用；没带（如读完页摘句）时按当前缓存的书补写。
        if highlight.anchor == nil {
            highlight.anchor = locatorAnchor(bookID: bookID, chapter: highlight.chapter, position: highlight.start)
        }
        // TY-14：同句两处不相交的划线必须共存。同一内容版本优先按精确字符范围判重叠；
        // 无法确定精确范围时保留旧标注，不按整句区间自动删（带笔记的项永不自动删）。
        func preciseRange(_ item: Highlight) -> NSRange? {
            guard let raw = item.locator?.object?["locations"]?.object?["tingyeRange"] else { return nil }
            return LocatorBridge.parseRange(raw, length: Int.max)
        }
        let newRange = preciseRange(highlight)
        updateEntries([bookID]) { entry in
            var list = entry.highlights ?? []
            list.removeAll { old in
                guard old.chapter == highlight.chapter, old.note == nil else { return false }
                if let a = preciseRange(old), let b = newRange,
                   old.publicationRevision == highlight.publicationRevision {
                    return a.location < NSMaxRange(b) && b.location < NSMaxRange(a)
                }
                // 无精确定位（旧数据 / TXT）：无法确定就保留，不自动删；改色/删除走更新与移除入口。
                return false
            }
            list.append(highlight)
            entry.highlights = list.sorted { ($0.chapter, $0.start) < ($1.chapter, $1.start) }
        }
    }

    func updateHighlight(_ bookID: String, _ highlight: Highlight) {
        updateEntries([bookID]) { entry in
            guard let i = entry.highlights?.firstIndex(where: { $0.id == highlight.id }) else { return }
            entry.highlights?[i] = highlight
        }
    }

    func removeHighlight(_ bookID: String, id: UUID) {
        updateEntries([bookID]) { entry in
            entry.highlights?.removeAll { $0.id == id }
            if entry.highlights?.isEmpty == true { entry.highlights = nil }
        }
    }

    /// 全书库的笔记数（统计页）
    var noteCount: Int { entries.reduce(0) { $0 + $1.notes.count } }

    // MARK: 阅读记录

    private var sessionsKey: String { "reading.sessions." + owner }

    private var archiveKey: String { "reading.days." + owner }

    func loadSessions() {
        let defaults = UserDefaults.standard
        archivedReadingDays = defaults.data(forKey: archiveKey).flatMap {
            try? JSONDecoder().decode([ArchivedReadingDay].self, from: $0)
        } ?? []
        sessions = defaults.data(forKey: sessionsKey).flatMap {
            try? JSONDecoder().decode([ReadingSession].self, from: $0)
        } ?? []
    }

    /// 一次采样只取一个结束时间；按本地零点切片（一天不一定有 86400 秒）。
    func recordActivity(seconds: Double, bookID: String?, title: String, listening: Bool, now: Date = Date()) {
        guard seconds > 0, seconds <= 30 else { return }
        let midnight = Calendar.current.startOfDay(for: now)
        let today = min(seconds, now.timeIntervalSince(midnight))
        if seconds > today {
            appendSession(seconds: seconds - today, bookID: bookID, title: title, listening: listening, end: midnight)
        }
        guard today > 0 else { return }
        appendSession(seconds: today, bookID: bookID, title: title, listening: listening, end: now)
        guard let bookID, visibleEntries.contains(where: { $0.id == bookID }) else { return }
        let after = visibleReadingSeconds[Self.dayKey(now)] ?? 0
        GeneralSettings.celebrateIfGoalReached(before: after - today, after: after, model: self)
    }

    /// 当天 3 分钟内的同书、同方式活动合并；明细淘汰前保留不含书名的日汇总。
    private func appendSession(seconds: Double, bookID: String?, title: String, listening: Bool, end: Date) {
        let start = end.addingTimeInterval(-seconds)
        readingSeconds[Self.dayKey(start), default: 0] += seconds
        defer { scheduleSessionsSave() }
        guard let bookID else { return }
        var list = sessions
        if let last = list.last, last.bookID == bookID, last.listening == listening,
           end >= last.end, end.timeIntervalSince(last.end) < 180,
           Calendar.current.isDate(last.start, inSameDayAs: start) {
            list[list.count - 1].end = end
            list[list.count - 1].seconds += seconds
        } else {
            let name = title.isEmpty ? (entries.first { $0.id == bookID }?.title ?? "") : title
            list.append(ReadingSession(bookID: bookID, title: name, start: start, end: end, seconds: seconds, listening: listening))
        }
        if list.count > 3000 {
            // 批量淘汰：removeFirst() 是 O(n)，逐条弹会退化成 O(n²)。
            let excess = list.count - 3000
            for old in list.prefix(excess) {
                let day = Self.dayKey(old.start)
                if let i = archivedReadingDays.lastIndex(where: { $0.day == day && $0.bookID == old.bookID && $0.listening == old.listening }) {
                    archivedReadingDays[i].seconds += old.seconds
                    archivedReadingDays[i].count += 1
                } else {
                    archivedReadingDays.append(.init(day: day, bookID: old.bookID, listening: old.listening, seconds: old.seconds))
                }
            }
            list.removeFirst(excess)
        }
        sessions = list
    }

    func eraseSessions(for id: String) {
        var removed: [String: Double] = [:]
        for row in sessions where row.bookID == id { removed[Self.dayKey(row.start), default: 0] += row.seconds }
        for row in archivedReadingDays where row.bookID == id { removed[row.day, default: 0] += row.seconds }
        for (day, seconds) in removed {
            let left = (readingSeconds[day] ?? 0) - seconds
            readingSeconds[day] = left > 0 ? left : nil
        }
        archivedReadingDays.removeAll { $0.bookID == id }
        sessions.removeAll { $0.bookID == id }
        sessionsDirty = true
        flushSessionsSave()
    }

    func scheduleSessionsSave() {
        sessionsDirty = true
        // 首次变脏后不重置截止时间；加上最长 5 秒采样延迟，正常运行最多约 30 秒。
        guard sessionsSaveTask == nil else { return }
        sessionsSaveTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(25)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.flushSessionsSave()
        }
    }

    func flushSessionsSave() {
        sessionsSaveTask?.cancel()
        sessionsSaveTask = nil
        guard sessionsDirty else { return }
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(sessions), let days = try? encoder.encode(archivedReadingDays) else { return }
        UserDefaults.standard.set(readingSeconds, forKey: "reading.seconds." + owner)
        UserDefaults.standard.set(days, forKey: archiveKey)
        UserDefaults.standard.set(data, forKey: sessionsKey)
        sessionsDirty = false
    }
}

struct ArchivedReadingDay: Codable, Sendable {
    let day: String
    let bookID: String
    let listening: Bool
    var seconds: Double
    var count = 1
}

extension DateInterval {
    func includesReading(_ date: Date) -> Bool { start <= date && date < end }
}

// MARK: - 隐私锁

enum PrivacyLock {
    static let unavailableMessage = "设备暂时无法验证身份。请在系统设置中设置设备密码后重试。"
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    /// 系统验证支持面容 ID、触控 ID 或设备密码。没有验证能力不等于身份验证成功。
    @MainActor
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "面容 ID"
        case .touchID: return "触控 ID"
        case .opticID: return "Optic ID"
        default: return "设备密码"
        }
    }
}

/// 应用锁必须覆盖同一场景中已经呈现的阅读器、播放器、设置和导入面板。
/// 全屏呈现后 SwiftUI 可能暂停根视图的更新，因此直接监听所属场景的生命周期。
struct AppLockGate: ViewModifier {
    @AppStorage("privacy.appLock") private var enabled = false
    @StateObject private var gate = Gate()
    @Binding var appUnlocked: Bool
    let onBackground: () -> Void

    func body(content: Content) -> some View {
        content.background(Anchor(gate: gate))
            .onChange(of: enabled, initial: true) { _, new in
                let binding = $appUnlocked
                gate.configure(enabled: new, onBackground: onBackground) {
                    binding.wrappedValue = $0
                }
            }
    }

    private struct Anchor: UIViewRepresentable {
        let gate: Gate
        func makeUIView(context: Context) -> Probe { Probe() }
        func updateUIView(_ view: Probe, context: Context) { view.gate = gate }
        final class Probe: UIView {
            weak var gate: Gate? { didSet { if let window { gate?.attach(window) } } }
            override func didMoveToWindow() {
                super.didMoveToWindow()
                if let window { gate?.attach(window) }
            }
        }
    }

    @MainActor private final class Gate: NSObject, ObservableObject {
        private weak var source: UIWindow?
        private var shield: UIWindow?
        private var enabled = false
        private var locked = false
        private var active = false
        private var attempt: UUID?
        private var needsAutomaticUnlock = false
        private var onBackground: (() -> Void)?
        private var access: ((Bool) -> Void)?

        func configure(enabled: Bool, onBackground: @escaping () -> Void,
                       access: @escaping (Bool) -> Void) {
            let firstConfiguration = self.access == nil
            self.onBackground = onBackground
            self.access = access
            guard firstConfiguration || self.enabled != enabled else { return }
            self.enabled = enabled
            // 在设置里刚开启时不立即锁住当前页面。
            locked = enabled && firstConfiguration
            attempt = nil
            needsAutomaticUnlock = locked
            access(!locked)
            refresh()
        }

        func attach(_ window: UIWindow) {
            guard window !== source, let scene = window.windowScene else { return }
            detach()
            source = window
            active = scene.activationState == .foregroundActive
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(deactivate), name: UIScene.willDeactivateNotification, object: scene)
            center.addObserver(self, selector: #selector(background), name: UIScene.didEnterBackgroundNotification, object: scene)
            center.addObserver(self, selector: #selector(activate), name: UIScene.didActivateNotification, object: scene)
            center.addObserver(self, selector: #selector(detach), name: UIScene.didDisconnectNotification, object: scene)
            refresh()
        }

        @objc private func detach() {
            NotificationCenter.default.removeObserver(self)
            removeShield()
            source = nil
            active = false
            attempt = nil
        }
        @objc private func deactivate() { active = false; refresh() }
        @objc private func activate() { active = true; refresh() }
        @objc private func background() {
            active = false
            locked = enabled
            attempt = nil
            needsAutomaticUnlock = locked
            if locked { access?(false) }
            onBackground?()
            refresh()
        }

        private func refresh() {
            guard let source, let scene = source.windowScene, enabled && (locked || !active) else {
                removeShield(); return
            }
            let screen = LockScreen(locked: locked, checking: attempt != nil) { [weak self] in self?.unlock() }
            if let host = shield?.rootViewController as? UIHostingController<LockScreen> {
                host.rootView = screen
            } else {
                let overlay = UIWindow(windowScene: scene)
                overlay.windowLevel = .normal + 1
                overlay.rootViewController = UIHostingController(rootView: screen)
                overlay.accessibilityViewIsModal = true
                source.accessibilityElementsHidden = true
                shield = overlay
                overlay.makeKeyAndVisible()
            }
            #if DEBUG
            if UIReview.isolated, ProcessInfo.processInfo.arguments.contains("-ui-lock-manual") { return }
            #endif
            if needsAutomaticUnlock && active { unlock() }
        }

        private func removeShield() {
            guard let shield else { return }
            source?.accessibilityElementsHidden = false
            let restoreKey = shield.isKeyWindow
            shield.isHidden = true
            self.shield = nil
            if restoreKey { source?.makeKey() }
        }

        private func unlock() {
            guard enabled, active, locked, attempt == nil else { return }
            needsAutomaticUnlock = false
            let id = UUID()
            attempt = id
            refresh()
            Task { [weak self] in
                let success: Bool
                #if DEBUG
                if UIReview.isolated, ProcessInfo.processInfo.arguments.contains("-ui-lock-manual") { success = true }
                else { success = await PrivacyLock.authenticate(reason: "解锁听页") }
                #else
                success = await PrivacyLock.authenticate(reason: "解锁听页")
                #endif
                guard let self, self.attempt == id else { return }
                self.attempt = nil
                if success { self.locked = false; self.access?(true) }
                self.refresh()
            }
        }
    }

    struct LockScreen: View {
        let locked: Bool
        let checking: Bool
        let unlock: () -> Void
        var body: some View {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: Theme.space4) {
                    ThemeIcon(symbol: Icon.lock(true), size: 40).foregroundStyle(Theme.ink2)
                    EmptyState(title: "听页已上锁", detail: PrivacyLock.available ? "验证身份，回到你的私人书房。" : PrivacyLock.unavailableMessage,
                               state: checking ? .loading : .empty)
                    if locked {
                        PrimaryButton("用\(PrivacyLock.biometryName)解锁", action: unlock)
                            .frame(maxWidth: 300).disabled(checking)
                            .accessibilityIdentifier("privacy.unlock")
                        if checking { Text("正在验证…").font(Theme.sans(13)).foregroundStyle(Theme.ink3) }
                    }
                }.padding(Theme.inset)
            }
        }
    }
}

// MARK: - 目录写入职责（TY-48）
private final class CatalogPublicationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation = 0

    func invalidate() -> Int {
        lock.withLock {
            generation += 1
            return generation
        }
    }

    func publish(_ expected: Int, _ write: () throws -> Void) throws {
        try lock.withLock {
            guard generation == expected else { return }
            try write()
        }
    }
}

/// 只同步目录发布；旧快照可以完成后台编码，但不能越过新的事务或同步保存写盘。
@MainActor
final class CatalogWriteCoordinator {
    private(set) var isDirty = false
    private var pending: Task<Void, Never>?
    private let gate = CatalogPublicationGate()
    private let snapshot: () -> [ShelfEntry]
    private let disk: () -> LibraryDisk?
    private let prepare: @Sendable ([ShelfEntry]) throws -> PreparedCatalogWrite
    private let publish: @Sendable (LibraryDisk, PreparedCatalogWrite) throws -> Void
    private let onFailure: (Error) -> Void

    init(snapshot: @escaping () -> [ShelfEntry], disk: @escaping () -> LibraryDisk?,
         prepare: @escaping @Sendable ([ShelfEntry]) throws -> PreparedCatalogWrite = { try LibraryDisk.prepareCatalog($0) },
         publish: @escaping @Sendable (LibraryDisk, PreparedCatalogWrite) throws -> Void = { try $0.publishCatalog($1) },
         onFailure: @escaping (Error) -> Void) {
        self.snapshot = snapshot; self.disk = disk; self.prepare = prepare; self.publish = publish; self.onFailure = onFailure
    }

    @discardableResult
    func schedule(after delay: Duration = .milliseconds(1200)) -> Task<Void, Never> {
        let generation = invalidatePending()
        isDirty = true
        let task = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            let entries = self.snapshot(), disk = self.disk(), prepare = self.prepare, publish = self.publish, gate = self.gate
            do {
                if let disk {
                    try await Task.detached(priority: .utility) {
                        let prepared = try prepare(entries)
                        try gate.publish(generation) { try publish(disk, prepared) }
                    }.value
                }
                guard !Task.isCancelled else { return }
                self.isDirty = false
                self.pending = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.pending = nil
                self.onFailure(error)
            }
        }
        pending = task
        return task
    }

    @discardableResult
    private func invalidatePending() -> Int {
        pending?.cancel()
        pending = nil
        return gate.invalidate()
    }

    /// 生命周期同步兜底。失败时保留 dirty，以便下次 flush 重试。
    func commit() throws {
        invalidatePending()
        guard isDirty, let disk = disk() else { return }
        try publish(disk, prepare(snapshot()))
        isDirty = false
    }

    /// 在事务读取旧目录（回滚备份）之前撤销后台发布，而不是等事务提交后修正。
    func transaction(_ write: () throws -> Void) rethrows {
        invalidatePending()
        do {
            try write()
            isDirty = false
        } catch {
            if isDirty { schedule() }
            throw error
        }
    }

    func discardPending() {
        invalidatePending()
        isDirty = false
    }
}

import XCTest
@testable import Tingye

/// 阅读/听书进度连续性：显示与恢复取新者；听书回调仍保持独立轻量。
final class ProgressContinuityTests: XCTestCase {
    private func entry(_ progress: ReadingProgress, listening: ReadingProgress?) -> ShelfEntry {
        var e = ShelfEntry(book: Book(title: "t", format: "TXT", chapters: [
            Chapter(title: "一", text: "甲。乙。丙。"), Chapter(title: "二", text: "丁。戊。己。"),
        ]), progress: progress)
        e.listeningProgress = listening
        return e
    }

    func testDisplayProgressPrefersNewerListening() {
        let visual = ReadingProgress(chapter: 0, position: 1, updatedAt: 100)
        let heard = ReadingProgress(chapter: 1, position: 2, updatedAt: 200)
        let e = entry(visual, listening: heard)
        XCTAssertEqual(e.displayProgress, heard)
    }

    func testDisplayProgressKeepsNewerVisual() {
        let visual = ReadingProgress(chapter: 1, position: 0, updatedAt: 300)
        let heard = ReadingProgress(chapter: 0, position: 1, updatedAt: 200)
        XCTAssertEqual(entry(visual, listening: heard).displayProgress, visual)
        XCTAssertEqual(entry(visual, listening: nil).displayProgress, visual)
    }

    func testPercentFollowsListeningForStartedBook() {
        let visual = ReadingProgress(chapter: 0, position: 0, updatedAt: 100)
        let heard = ReadingProgress(chapter: 1, position: 2, updatedAt: 200)
        let e = entry(visual, listening: heard)
        XCTAssertTrue(e.started)
        XCTAssertEqual(e.readFraction, ReaderProgress(chapter: 1, count: 2, position: 2, counts: [3, 3]).whole)
    }


    func testFoliateLocatorDrivesShelfPercentageAndListeningStillWins() {
        let book = Book(id: "foliate-progress", title: "网页书", format: "MOBI", chapters: [
            Chapter(title: "一", text: "甲。乙。"), Chapter(title: "二", text: "丙。丁。"),
        ])
        var row = ShelfEntry(book: book)
        row.progress = ReadingProgress(chapter: 0, position: 0, updatedAt: 100,
                                       locator: .object(["foliate": .number(0.65)]))
        XCTAssertEqual(row.readFraction, 0.65, accuracy: 0.0001)
        row.listeningProgress = ReadingProgress(chapter: 1, position: 1, updatedAt: 200)
        XCTAssertEqual(row.readFraction, ReaderProgress(chapter: 1, count: 2, position: 1, counts: [2, 2]).whole,
                       "听书位置更新时不能用网页阅读 locator 覆盖听书进度")
        row.listeningProgress = nil
        row.progress.locator = .object(["foliate": .number(.nan)])
        XCTAssertTrue(row.readFraction.isFinite, "损坏 locator 不能把 NaN 传到书架")
    }

    @MainActor
    func testSameTitleAndChapterCountDoNotShareProgressOrDeletion() throws {
        let suite = "tests.continuity." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: ProgressSync.enabledKey)
        let store = MemoryKeyValueStore()
        let sync = ProgressSync(store: store, defaults: defaults, account: { true })
        func edition(_ id: String) -> ShelfEntry {
            ShelfEntry(book: Book(id: id, title: "同名", format: "TXT", chapters: [
                Chapter(title: "一", text: "版本\(id)。第二句。第三句。")
            ]))
        }
        var a = edition("a"), b = edition("b")
        XCTAssertEqual(ProgressSync.legacyKey(a), ProgressSync.legacyKey(b))
        store.values[ProgressSync.legacyKey(a)] = ["c": 0, "p": 1, "t": 100.0]
        XCTAssertTrue(sync.merge([a, b], protected: []).applied.isEmpty)
        XCTAssertEqual(sync.merge([a], protected: []).applied, [a.id], "旧客户端的唯一匹配仍兼容")
        a.progress = .init(position: 1, updatedAt: 300)
        XCTAssertTrue(sync.push(a))
        XCTAssertNil(sync.newer(than: b), "只安装另一版本的设备也不能串书")
        b.progress = .init(position: 2, updatedAt: 200)
        XCTAssertTrue(sync.push(b), "另一版本更新的时间戳不能阻止本版本同步")
        sync.removeProgress(a, now: 400)
        XCTAssertEqual(sync.newer(than: edition("b"))?.position, 2, "删除同名版本不应屏蔽本书位置")
    }


    @MainActor
    func testExplicitIntentStillRunsAfterAutomaticLaunchAttempt() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.continuity." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let resumeKey = GeneralSettings.resumeOnLaunchKey
        let oldResume = UserDefaults.standard.object(forKey: resumeKey)
        defer {
            try? FileManager.default.removeItem(at: base)
            defaults.removePersistentDomain(forName: suite)
            UserDefaults.standard.set(oldResume, forKey: resumeKey)
            _ = TingyeIntentRouter.takePending()
        }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        UserDefaults.standard.set(false, forKey: resumeKey)
        let disk = try LibraryDisk(owner: "intent-test", base: base)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        let first = Book(id: "intent-first", title: "第一", format: "TXT", chapters: [Chapter(title: "正文", text: "一。")])
        let second = Book(id: "intent-second", title: "第二", format: "TXT", chapters: [Chapter(title: "正文", text: "二。")])
        try await model.add(first); try await model.add(second)
        XCTAssertFalse(model.attemptLaunchNavigation(), "未开启续读且没有待办时不打开书")
        XCTAssertTrue(model.launchNavigationAttempted)

        TingyeIntentRouter.dispatch(.openBook(first.id), center: NotificationCenter())
        XCTAssertTrue(model.attemptLaunchNavigation(), "一次性自动续读闸门不能吞掉运行中的 Spotlight 待办")
        XCTAssertEqual(model.selectedBook?.id, first.id)
        model.selectedBook = nil
        TingyeIntentRouter.dispatch(.openBook(second.id), center: NotificationCenter())
        XCTAssertTrue(model.attemptLaunchNavigation(), "后续 Siri / Spotlight 待办也必须可执行")
        XCTAssertEqual(model.selectedBook?.id, second.id)
        _ = try await model.beginLibraryRestore()
    }

    @MainActor
    func testRelockingWhileOpeningRejectsStaleReaderAndListeningRequests() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.continuity." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let disk = try LibraryDisk(owner: "continuity-test", base: base)
        let book = Book(id: "private-book", title: "隐藏", format: "TXT", chapters: [Chapter(title: "一", text: "甲。乙。")])
        let row = ShelfEntry(book: book)
        var hidden = row; hidden.hidden = true
        try disk.write(book); try disk.saveCatalog([hidden])
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        let target = LocatorTarget(chapter: 0, position: 1)
        model.hiddenUnlocked = true
        model.open(row, target: target)
        XCTAssertTrue(model.busy)
        model.hiddenUnlocked = false
        let deadline = Date().addingTimeInterval(5)
        while model.busy && Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.busy)
        XCTAssertNil(model.selectedBook)
        XCTAssertNil(model.readerJump)
        XCTAssertNil(model.entries.first?.lastReadAt)
        // 再走缓存路径，传入的是隐藏前的旧快照。
        _ = try await model.loadBook(book.id)
        model.open(row)
        model.startListening(book)
        XCTAssertNil(model.selectedBook)
        XCTAssertNil(model.player.book)
        XCTAssertFalse(model.showingPlayer)
        model.hiddenUnlocked = true
        model.open(row, target: target, followsSpeech: true)
        XCTAssertEqual(model.selectedBook?.id, book.id)
        XCTAssertEqual(model.readerJump?.followsSpeech, true)
        model.setHidden([book.id], false)
        let generation = model.publicationGeneration[book.id]
        model.setReadingSurface(book.id, visible: true)
        try model.removeLocal(book.id)
        XCTAssertNotEqual(generation, model.publicationGeneration[book.id])
        XCTAssertNil(model.selectedBook)
        XCTAssertNil(model.visibleReadingBookID)
        XCTAssertNil(model.readerJump)
        _ = try await model.beginLibraryRestore()
    }

    @MainActor
    func testListeningAheadSurvivesReloadAndBecomesVisualOnOpen() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.continuity." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        let disk = try LibraryDisk(owner: "continuity-test", base: base)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        do {
            let book = Book(id: "continuity", title: "continuity", format: "TXT", chapters: [
                Chapter(title: "第一章", text: "甲。乙。丙。"), Chapter(title: "第二章", text: "丁。戊。己。"),
            ])
            try await model.add(book)
            model.saveProgress(book.id, chapter: 0, position: 0)
            model.saveListeningProgress(book.id, chapter: 1, position: 2)
            let row = try XCTUnwrap(model.entries.first)
            XCTAssertEqual(row.displayProgress.chapter, 1)
            XCTAssertEqual(row.displayProgress.position, 2)
            // 回调不写跨设备阅读位置（独立性保留）
            XCTAssertEqual(row.progress.chapter, 0)
            model.flushPendingSaves()
            let saved = try XCTUnwrap(disk.catalog().first)
            XCTAssertEqual(saved.displayProgress.chapter, 1)
        } catch { _ = try? await model.beginLibraryRestore(); throw error }
        _ = try await model.beginLibraryRestore()
    }
}

extension ProgressContinuityTests {
    /// 跟读光标落在被跳过的块间空白或零长图片上时，留在前一页，不闪回章首。
    func testPageLookupStaysOnPreviousPageInsideSkippedGap() {
        let blocks = [
            ChapterBlock(kind: .text, range: NSRange(location: 0, length: 100)),
            ChapterBlock(kind: .text, range: NSRange(location: 100, length: 2)),
            ChapterBlock(kind: .image(ref: "i"), range: NSRange(location: 150, length: 0)),
            ChapterBlock(kind: .text, range: NSRange(location: 102, length: 48)),
        ]
        let pages: [ReaderPage] = [
            .text(NSRange(location: 0, length: 50)), .text(NSRange(location: 50, length: 50)),
            .text(NSRange(location: 102, length: 48)), .media(2),
        ]
        XCTAssertEqual(BlockPaginator.pageIndex(for: 60, pages: pages, blocks: blocks), 1)
        XCTAssertEqual(BlockPaginator.pageIndex(for: 101, pages: pages, blocks: blocks), 1, "块间空白留在前一页")
        XCTAssertEqual(BlockPaginator.pageIndex(for: 150, pages: pages, blocks: blocks), 3, "零长图片取其所在页")
        XCTAssertEqual(BlockPaginator.pageIndex(for: 400, pages: pages, blocks: blocks), 3, "越过章末落到最后一页")
    }
}

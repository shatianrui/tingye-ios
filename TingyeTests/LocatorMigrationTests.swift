import XCTest
import Combine
import ReadiumShared
@testable import Tingye

final class LocatorKeyValueStore: ProgressKeyValueStore {
    var values: [String: Any] = [:]
    func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
    var dictionaryRepresentation: [String: Any] { values }
    func synchronize() -> Bool { true }
}

@MainActor
final class LocatorMigrationTests: XCTestCase {
    private func isolatedModel(disk: LibraryDisk) throws -> AppModel {
        let suite = "locator." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: LocatorKeyValueStore(), defaults: defaults, account: { false }))
        addTeardownBlock { @MainActor in
            defer { defaults.removePersistentDomain(forName: suite) }
            // Join indexing and migrations before temporary files are removed.
            _ = try await model.beginLibraryRestore()
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("TingyeReadium").appendingPathComponent(disk.root.lastPathComponent)
            if FileManager.default.fileExists(atPath: cache.path) { try FileManager.default.removeItem(at: cache) }
        }
        return model
    }
    func testBothCatalogGenerationsMigrateAllFourKindsAndAreIdempotent() async throws {
        let book = try JSONDecoder().decode(Book.self, from: LocatorTestSupport.fixture("locator-book.json"))
        let bridge = try await LocatorTestSupport.bridge(book, self)
        let migration = LocatorMigration()
        for version in [141, 142] {
            let entry = try XCTUnwrap(JSONDecoder().decode([ShelfEntry].self, from: LocatorTestSupport.fixture("catalog-\(version).json")).first)
            let (next, receipt) = try await migration.convert(entry, using: bridge)
            XCTAssertEqual(receipt.references.count, 4)
            XCTAssertTrue(receipt.references.values.allSatisfy { $0 == .exact })
            XCTAssertNotNil(next.progress.locator); XCTAssertNotNil(next.listeningProgress?.locator)
            XCTAssertNotNil(next.bookmarks[0].locator); XCTAssertNotNil(next.notes[0].locator)
            XCTAssertEqual(next.progress.chapter, entry.progress.chapter); XCTAssertEqual(next.progress.position, entry.progress.position)
            XCTAssertEqual(next.progress.updatedAt, entry.progress.updatedAt); XCTAssertEqual(next.progress.anchor?.quote, "山中有一页。")
            XCTAssertEqual(next.listeningProgress?.position, entry.listeningProgress?.position)
            XCTAssertEqual(next.notes[0].id, entry.notes[0].id); XCTAssertEqual(next.notes[0].date, entry.notes[0].date)
            XCTAssertEqual(next.notes[0].note, entry.notes[0].note); XCTAssertEqual(next.notes[0].text, entry.notes[0].text)
            XCTAssertEqual(next.notes[0].anchor?.quote, "山中有一页。"); XCTAssertEqual(next.notes[0].color, "green")
            let (again, _) = try await migration.convert(next, using: bridge)
            XCTAssertEqual(try LocatorMigration.token(again), try LocatorMigration.token(next))
            migration.committed(receipt)
            XCTAssertEqual(migration.states[entry.id], .completed(exact: 4, relocated: 0, approximate: 0, unresolved: 0))
        }
    }
    func testUnresolvedHighlightKeepsEveryOriginalByteOfBusinessData() async throws {
        let book = LocatorTestSupport.book(["实际原文。"])
        let bridge = try await LocatorTestSupport.bridge(book, self)
        var entry = ShelfEntry(book: book)
        entry.highlights = [.init(chapter: 9, start: 90, end: 91, text: "已经删除的原文。第二句。", anchor: .init(quote: "已经删除的原文。"), color: "green", style: "wavy", note: "不能丢")]
        let before = try Integrity.encoder().encode(entry.notes)
        let (next, receipt) = try await LocatorMigration().convert(entry, using: bridge)
        XCTAssertEqual(try Integrity.encoder().encode(next.notes), before)
        XCTAssertEqual(receipt.references["highlight:\(entry.notes[0].id)"], .unresolved)
        let batch = try await ReadiumAnnotations.decorations(next.notes, bridge: bridge, mode: "none")
        XCTAssertTrue(batch.decorations.isEmpty); XCTAssertEqual(batch.unresolved.count, 1)
    }
    func testCancelledConversionCanRunAgainAndDoesNotTouchCatalog() async throws {
        let book = LocatorTestSupport.book(format: "TXT")
        var entry = ShelfEntry(book: book, progress: .init(chapter: 0, position: 1))
        entry.highlights = (0..<50).map { _ in Highlight(chapter: 0, start: 1, end: 1, text: "重复。") }
        let bridge = try LocatorBridge(book: book), migration = LocatorMigration()
        let original = try LocatorMigration.token(entry)
        let task = Task { try await migration.convert(entry, using: bridge) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancellation must abort the book transaction") } catch is CancellationError { }
        XCTAssertEqual(try LocatorMigration.token(entry), original)
        let (next, receipt) = try await migration.convert(entry, using: bridge)
        XCTAssertNotNil(next.progress.locator); XCTAssertEqual(receipt.references.count, 51)
    }
    func testRevisionInvalidationPreservesReferencesAndMigratesAgain() async throws {
        let old = LocatorTestSupport.book(["第一句。目标句。"], format: "TXT")
        let bridge = try LocatorBridge(book: old), migration = LocatorMigration()
        var entry = ShelfEntry(book: old, progress: .init(chapter: 0, position: 1, anchor: .init(quote: "目标句。")))
        entry.bookmarks = [.init(chapter: 0, position: 1, excerpt: "目标句。", anchor: .init(quote: "目标句。"))]
        let (migrated, _) = try await migration.convert(entry, using: bridge)
        XCTAssertEqual(migrated.progress.anchor, TextAnchor(quote: "目标句。", before: "第一句。", after: nil))
        let invalid = LocatorMigration.invalidated(migrated)
        XCTAssertNil(invalid.progress.publicationRevision); XCTAssertNotNil(invalid.progress.locator)
        XCTAssertEqual(invalid.progress.anchor, migrated.progress.anchor)
        let changed = LocatorTestSupport.book(["新增句。第一句。目标句。"], format: "TXT")
        let nextBridge = try LocatorBridge(book: changed)
        let (next, _) = try await migration.convert(invalid, using: nextBridge)
        XCTAssertEqual(next.progress.publicationRevision, nextBridge.revision)
        XCTAssertNotEqual(next.progress.publicationRevision, migrated.progress.publicationRevision)
        XCTAssertEqual(next.progress.position, 2, "Precise conversions update the retained compatibility fields")
        XCTAssertEqual(next.progress.anchor, TextAnchor(quote: "目标句。", before: "新增句。第一句。", after: nil))
        let location = try XCTUnwrap(StoredLocator.readium(next.progress.locator))
        let restored = try await nextBridge.reverse(location)
        XCTAssertEqual(restored.target.position, 2)
    }
    func testConcurrentFirstMigrationOfTwoBooksKeepsPremigrationCatalogSnapshot() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: UUID().uuidString, base: base)
        var first = LocatorTestSupport.book(["甲一。甲二。"], format: "TXT")
        var second = LocatorTestSupport.book(["乙一。乙二。"], format: "TXT")
        first.fields["id"] = .string(UUID().uuidString); second.fields["id"] = .string(UUID().uuidString)
        let rows = [ShelfEntry(book: first, progress: .init(chapter: 0, position: 1)),
                    ShelfEntry(book: second, progress: .init(chapter: 0, position: 1))]
        try disk.write(first); try disk.write(second); try disk.saveCatalog(rows)
        let before = try Data(contentsOf: disk.root.appendingPathComponent("catalog.json"))
        let model = try isolatedModel(disk: disk)
        let firstID = first.id, secondID = second.id
        async let a: Void = model.migrateLocators(firstID)
        async let b: Void = model.migrateLocators(secondID)
        _ = await (a, b)
        XCTAssertTrue(try disk.catalog().allSatisfy { $0.progress.locator != nil })
        let snapshot = disk.root.appendingPathComponent("LocatorMigration/catalog-before-v1.json")
        XCTAssertEqual(try Data(contentsOf: snapshot), before)
        let saved = try JSONDecoder().decode([ShelfEntry].self, from: Data(contentsOf: snapshot))
        XCTAssertEqual(saved.map(\.id), rows.map(\.id))
        XCTAssertTrue(saved.allSatisfy { $0.progress.locator == nil })
        // A late/repeated snapshot must not replace the first one with an already migrated catalog.
        let migrated = try disk.catalog()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for row in migrated { group.addTask { try disk.snapshotForLocatorMigration(row) } }
            try await group.waitForAll()
        }
        XCTAssertEqual(try Data(contentsOf: snapshot), before)
    }

    func testAtomicAppMigrationCreatesSnapshotAndCanBeRetriedAfterFailure() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "locator-" + UUID().uuidString, base: base)
        var book = LocatorTestSupport.book(format: "TXT")
        book.fields["id"] = .string(UUID().uuidString)
        let entry = ShelfEntry(book: book, progress: .init(chapter: 0, position: 1))
        try disk.write(book); try disk.saveCatalog([entry])
        let model = try isolatedModel(disk: disk)
        var transitions: [LocatorMigration.State] = []
        let observation = model.locatorMigration.$states.sink { states in
            if let state = states[book.id] { transitions.append(state) }
        }
        defer { observation.cancel() }
        // Force the idle scan into the foreground task's debounce window, without a sleep.
        model.scheduleIdleLocatorMigration(after: .zero)
        await model.migrateLocators(book.id)
        XCTAssertEqual(transitions, [.waiting, .running, .completed(exact: 1, relocated: 0, approximate: 0, unresolved: 0)])
        XCTAssertNotNil(try disk.catalog()[0].progress.locator)
        let snapshot = disk.root.appendingPathComponent("LocatorMigration/catalog-before-v1.json")
        let originalSnapshot = try Data(contentsOf: snapshot)
        let old = try JSONDecoder().decode([ShelfEntry].self, from: originalSnapshot)
        XCTAssertNil(old[0].progress.locator)
        let committed = try Data(contentsOf: disk.root.appendingPathComponent("catalog.json"))
        let bookURL = try disk.file(book.id), backup = try Data(contentsOf: bookURL)
        try Data("bad json".utf8).write(to: bookURL)
        await model.migrateLocators(book.id)
        if case .failed(_)? = model.locatorMigration.states[book.id] {} else { XCTFail("Failed book must have a retryable state") }
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), committed)
        try backup.write(to: bookURL)
        await model.migrateLocators(book.id)
        XCTAssertEqual(model.locatorMigration.states[book.id], .completed(exact: 1, relocated: 0, approximate: 0, unresolved: 0))
        XCTAssertNotNil(model.locatorMigration.receipts[book.id])
        XCTAssertNotNil(try disk.locatorReceipt(book.id))
        XCTAssertNotNil(try disk.catalog()[0].progress.locator)
        XCTAssertEqual(try Data(contentsOf: snapshot), originalSnapshot, "The first catalog snapshot survives retries")
    }
    func testRepairSameIDRevokesOldLocatorAndRelocatesOnlyOnPreciseConversion() async throws {
        let base = try LocatorTestSupport.temporary(self), disk = try LibraryDisk(owner: "repair-" + UUID().uuidString, base: base)
        var old = LocatorTestSupport.book(["旧章。", "目标句。后句。"])
        old.fields["id"] = .string(UUID().uuidString)
        let oldBridge = try await LocatorTestSupport.bridge(old, self)
        var entry = ShelfEntry(book: old, progress: .init(chapter: 1, position: 0, anchor: .init(quote: "目标句。")))
        entry.bookmarks = [.init(chapter: 1, position: 0, excerpt: "目标句。", anchor: .init(quote: "目标句。"))]
        entry.highlights = [.init(chapter: 1, start: 0, end: 1, text: "目标句。后句。", anchor: .init(quote: "目标句。"), note: "旧笔记")]
        let (migrated, _) = try await LocatorMigration().convert(entry, using: oldBridge)
        try disk.write(old); try disk.saveCatalog([migrated])
        let model = try isolatedModel(disk: disk)
        let replacement = LocatorTestSupport.book(["目标句。后句。", "新增章。", "旧章。"])
        let built = try await LegacyEPUBBuilder().build(replacement, to: base.appendingPathComponent("replacement"))
        try await model.repair(old.id, from: built.url)
        XCTAssertNil(model.entries[0].progress.publicationRevision)
        XCTAssertEqual(model.entries[0].progress.chapter, 1)
        XCTAssertEqual(model.entries[0].notes[0].id, migrated.notes[0].id)
        let protected = model.entries[0].progress
        model.saveProgress(old.id, chapter: 0, position: 0, locator: migrated.progress.locator,
                           revision: migrated.progress.publicationRevision, generation: nil)
        XCTAssertEqual(model.entries[0].progress, protected, "A replaced reader session cannot overwrite the repaired entry")
        model.scheduleIdleLocatorMigration(after: .zero)
        await model.migrateLocators(old.id)
        let next = try XCTUnwrap(model.entries.first { $0.id == old.id })
        let receipt = try XCTUnwrap(model.locatorMigration.receipts[old.id])
        XCTAssertEqual(receipt.references["reading"], .textRelocated)
        XCTAssertEqual(receipt.references["bookmark:\(migrated.bookmarks[0].id)"], .textRelocated)
        XCTAssertEqual(receipt.references["highlight:\(migrated.notes[0].id)"], .textRelocated)
        XCTAssertEqual(model.locatorMigration.states[old.id], .completed(exact: 0, relocated: 3, approximate: 0, unresolved: 0))
        XCTAssertEqual(try disk.locatorReceipt(old.id)?.revision, receipt.revision)
        XCTAssertEqual(try disk.catalog()[0].progress, next.progress)
        XCTAssertNotEqual(next.progress.publicationRevision, migrated.progress.publicationRevision)
        XCTAssertEqual(next.progress.chapter, 0); XCTAssertEqual(next.notes[0].note, "旧笔记")
        XCTAssertEqual(next.progress.locator?.object?["locations"]?.object?["tingyeChapter"]?.int, 0)
    }
    func testCatalogCommitFailureLeavesInMemoryReferencesUntouched() async throws {
        let base = try LocatorTestSupport.temporary(self), disk = try LibraryDisk(owner: "failure-locators", base: base)
        let book = LocatorTestSupport.book(format: "TXT"), row = ShelfEntry(book: LocatorTestSupport.book(format: "TXT"))
        try disk.write(book); try disk.saveCatalog([row]); try disk.snapshotForLocatorMigration(row)
        let suite = "failure-locator." + UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: LocatorKeyValueStore(), defaults: defaults, account: { false }))
        defer { model.cancelAllLocatorMigrations() }
        let catalog = disk.root.appendingPathComponent("catalog.json"), saved = disk.root.appendingPathComponent("catalog.saved")
        try FileManager.default.moveItem(at: catalog, to: saved)
        try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: false)
        await model.migrateLocators(book.id)
        XCTAssertNil(model.entries[0].progress.locator)
        if case .failed(_)? = model.locatorMigration.states[book.id] {} else { XCTFail("Expected commit failure") }
        XCTAssertEqual(try JSONDecoder().decode([ShelfEntry].self, from: Data(contentsOf: saved))[0].progress, row.progress)
        try FileManager.default.removeItem(at: catalog); try FileManager.default.moveItem(at: saved, to: catalog)
        await model.migrateLocators(book.id)
        XCTAssertNotNil(model.entries[0].progress.locator)
    }
    func testKVSCoexistsWithOldFieldsAndSameSentenceLocatorUpdates() async throws {
        let book = LocatorTestSupport.book(["同一句内有多个位置。"], format: "TXT")
        let bridge = try LocatorBridge(book: book)
        let result = try await bridge.resolve(.init(chapter: 0, position: 0))
        let store = LocatorKeyValueStore(), suite = "locator-sync." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let sync = ProgressSync(store: store, defaults: defaults, account: { true })
        var entry = ShelfEntry(book: book, progress: .init(chapter: 0, position: 0, updatedAt: 100,
                            anchor: .init(quote: "同一句内有多个位置。"), locator: result.locator, locatorVersion: 1, publicationRevision: bridge.revision))
        XCTAssertTrue(sync.push(entry))
        for key in [ProgressSync.key(entry), ProgressSync.legacyKey(entry)] {
            let payload = try XCTUnwrap(store.dictionary(forKey: key))
            XCTAssertEqual(payload["c"] as? Int, 0); XCTAssertEqual(payload["p"] as? Int, 0); XCTAssertEqual(payload["t"] as? Double, 100)
            XCTAssertNotNil(payload["locator"]); XCTAssertNil(payload["anchor"], "文本锚点只留本机，不应上传云端"); XCTAssertNotNil(payload["revision"])
            let locatorJSON = try XCTUnwrap(payload["locator"] as? String)
            let decoded = try XCTUnwrap(JSONDecoder().decode(Tingye.JSONValue.self, from: Data(locatorJSON.utf8)).object)
            XCTAssertNil(decoded["text"], "云端定位器不得携带正文摘句")
        }
        var raw = try XCTUnwrap(result.locator?.object), locations = try XCTUnwrap(result.locator?.object?["locations"]?.object)
        locations["tingyeRange"] = LocatorBridge.rangeJSON(NSRange(location: 2, length: 2)); raw["locations"] = .object(locations)
        let changed = try XCTUnwrap(sync.update(entry, chapter: 0, position: 0, locator: .object(raw), revision: bridge.revision, now: 1))
        XCTAssertGreaterThan(changed.updatedAt, 100)
        entry.progress = changed; XCTAssertTrue(sync.push(entry))
        var old = entry; old.progress = .init(chapter: 0, position: 0, updatedAt: 100)
        let newerProgress = try XCTUnwrap(sync.newer(than: old))
        XCTAssertEqual(newerProgress.chapter, 0)
        XCTAssertNil(newerProgress.locator?.object?["text"], "读回的云端定位不含正文摘句")
        XCTAssertNotNil(newerProgress.locator?.object?["locations"]?.object?["tingyeRange"], "精确字符范围应保留")
        XCTAssertEqual(sync.merge([old], protected: [book.id]).kept, 1)
        store.values = [ProgressSync.legacyKey(old): ["c": 0, "p": 0, "t": 800.0]]
        XCTAssertNil(sync.newer(than: entry), "An old-client same-sentence echo must not erase precise location")
    }
    func testKVSBoundedFieldsIgnoreInvalidLocatorWithoutLosingProgress() {
        let store = LocatorKeyValueStore(), suite = "locator-payload." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let sync = ProgressSync(store: store, defaults: defaults, account: { true })
        let entry = ShelfEntry(book: LocatorTestSupport.book(format: "TXT"))
        store.values[ProgressSync.key(entry)] = ["c": 0, "p": 1, "t": 500.0, "locator": "{\"href\":7}", "anchor": "bad"]
        let progress = sync.newer(than: entry)
        XCTAssertEqual(progress?.position, 1); XCTAssertNil(progress?.locator); XCTAssertNil(progress?.anchor)
        var huge = ReadingProgress(chapter: 0, position: 1, updatedAt: 1)
        huge.locator = .object(["href": .string("tingye://book/b/chapter/0"), "type": .string("text/plain"), "text": .object(["highlight": .string(String(repeating: "字", count: 20_000))])])
        XCTAssertNil(ProgressSync.payload(huge)["locator"])
        XCTAssertEqual(ProgressSync.payload(huge)["p"] as? Int, 1)
    }
    func testArchiveAndPacketRetainOptionalLocatorFieldsInTheirExistingScopes() async throws {
        let book = LocatorTestSupport.book(format: "TXT"), bridge = try LocatorBridge(book: LocatorTestSupport.book(format: "TXT"))
        let result = try await bridge.resolve(.init(chapter: 0, position: 1))
        let progress = ReadingProgress(chapter: 0, position: 1, updatedAt: 1, locator: result.locator, locatorVersion: 1, publicationRevision: bridge.revision)
        let mark = Bookmark(chapter: 0, position: 1, excerpt: "重复。", locator: result.locator, locatorVersion: 1, publicationRevision: bridge.revision)
        let note = Highlight(chapter: 0, start: 1, end: 1, text: "重复。", locator: result.locator, locatorVersion: 1, publicationRevision: bridge.revision, note: "笔记")
        let archive = ICloudArchive(owner: "owner", books: [.init(packet: .init(book: book, progress: progress), bookmarks: [mark], highlights: [note], listeningProgress: progress)])
        let decoded = try JSONDecoder().decode(ICloudArchive.self, from: JSONEncoder().encode(archive)).validated(owner: "owner")
        XCTAssertEqual(decoded.books[0].packet.progress.locator, result.locator)
        XCTAssertEqual(decoded.books[0].bookmarks[0].locator, result.locator)
        XCTAssertEqual(decoded.books[0].highlights?[0].note, "笔记")
        XCTAssertEqual(decoded.books[0].listeningProgress?.locator, result.locator)
    }

    func testLocatorMigrationKeepsRecentReadingOrder() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "recency-" + UUID().uuidString, base: base)
        var recent = LocatorTestSupport.book(["最近读过的一句。", "第二句。"], format: "TXT")
        recent.fields["id"] = .string("recent-book")
        var older = LocatorTestSupport.book(["更早的一句。"], format: "TXT")
        older.fields["id"] = .string("older-book")
        try disk.write(recent)
        try disk.write(older)
        let recentRow = ShelfEntry(book: recent, progress: .init(chapter: 1, position: 0, updatedAt: 200))
        let olderRow = ShelfEntry(book: older, progress: .init(chapter: 0, position: 0, updatedAt: 100))
        try disk.saveCatalog([recentRow, olderRow])
        let model = try isolatedModel(disk: disk)
        defer { model.cancelAllLocatorMigrations() }
        await model.migrateLocators(recent.id)
        await model.migrateLocators(older.id)
        let recentEntry = try XCTUnwrap(model.entries.first { $0.id == recent.id })
        let olderEntry = try XCTUnwrap(model.entries.first { $0.id == older.id })
        XCTAssertNotNil(recentEntry.progress.locator)
        XCTAssertNotNil(olderEntry.progress.locator)
        XCTAssertEqual(model.lastReadingBook?.id, recent.id, "后迁移的书不能变成最近在读")
        XCTAssertGreaterThan(recentEntry.progress.updatedAt, olderEntry.progress.updatedAt)
        XCTAssertLessThan(recentEntry.progress.updatedAt - 200, 1)
        XCTAssertLessThan(olderEntry.progress.updatedAt - 100, 1)
    }
}

// MARK: - TY-12 TXT 重新分章：预览/提交契约（新增用例，不改动上方既有用例）

extension LocatorMigrationTests {
    func testResplitPlanMergesChaptersAndMigratesEveryReferenceExactly() throws {
        var book = Book(id: "resplit-merge", title: "合并测试", format: "TXT", chapters: [
            Chapter(title: "卷首", text: "甲一。甲二。"),
            Chapter(title: "第一章 旧", text: "乙一。乙二。"),
        ])
        book.fields["nativeReadChapters"] = .array([.number(0)])
        var entry = ShelfEntry(book: book, progress: .init(chapter: 1, position: 1, updatedAt: 100))
        entry.bookmarks = [Bookmark(chapter: 1, position: 0, excerpt: "乙一。")]
        entry.highlights = [Highlight(chapter: 0, start: 0, end: 1, text: "甲一。甲二。", note: "卷首笔记")]
        entry.listeningProgress = .init(chapter: 1, position: 0, updatedAt: 90)
        let rule = try XCTUnwrap(TxtChapterRules.compile("^绝不匹配的标题$"))
        let plan = try TXTResplitter.makePlan(book: book, entry: entry, rule: rule, maxLength: TxtChapterRules.defaultMaxLength, customRule: true)
        XCTAssertEqual(plan.bookID, book.id)
        XCTAssertEqual(plan.oldChapterCount, 2); XCTAssertEqual(plan.newChapterCount, 1)
        XCTAssertEqual(plan.unmapped, 0, plan.unmappedDetails.joined(separator: "；"))
        XCTAssertEqual(plan.movedBookmarks, 1); XCTAssertEqual(plan.movedHighlights, 1)
        XCTAssertEqual(plan.migrated.progress.chapter, 0); XCTAssertEqual(plan.migrated.progress.position, 4)
        XCTAssertEqual(plan.migrated.progress.anchor?.quote, "乙二。")
        XCTAssertEqual(plan.migrated.bookmarks[0].chapter, 0); XCTAssertEqual(plan.migrated.bookmarks[0].position, 3)
        XCTAssertEqual(plan.migrated.listeningProgress?.position, 3)
        XCTAssertEqual(plan.migrated.notes[0].start, 0); XCTAssertEqual(plan.migrated.notes[0].end, 1)
        XCTAssertEqual(plan.migrated.notes[0].note, "卷首笔记")
        XCTAssertEqual(plan.chapterMap[1], 0)
        XCTAssertEqual(plan.migrated.sentenceCounts, [5])
        XCTAssertNil(plan.migrated.progress.publicationRevision)
        // 合章后新章句子来自两个旧章，只有旧章 0 已读 → 新章不标记已读，宁缺毋滥。
        XCTAssertNil(plan.replacement.fields["nativeReadChapters"])
        XCTAssertTrue(plan.summary.contains("2 章 → 1 章"))
    }

    func testResplitSplitMapsHeadingToChapterStartAndRefusesLossyCommit() async throws {
        let book = Book(id: "resplit-split", title: "拆分测试", format: "TXT", chapters: [
            Chapter(title: "第一章 旧", text: "甲一。\n第二章 新\n乙一。乙二。"),
        ])
        var entry = ShelfEntry(book: book, progress: .init(chapter: 0, position: 3, updatedAt: 50))
        entry.bookmarks = [Bookmark(chapter: 0, position: 1, excerpt: "第二章 新"),
                           Bookmark(chapter: 0, position: 9, excerpt: "越界旧书签")]
        entry.highlights = [Highlight(chapter: 0, start: 0, end: 2, text: "甲一。第二章 新乙一。", note: "跨章")]
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "resplit-split-" + UUID().uuidString, base: base)
        try disk.write(book); try disk.saveCatalog([entry])
        let model = try isolatedModel(disk: disk)
        model.cancelAllLocatorMigrations()
        let plan = try await model.previewResplit(book.id)
        XCTAssertEqual(plan.newChapterCount, 2)
        // 旧正文里的标题行成为新章标题：书签精确落到新章开头；越界书签与跨章划线计入 unmapped。
        XCTAssertEqual(plan.migrated.bookmarks[0].chapter, 1)
        XCTAssertEqual(plan.migrated.bookmarks[0].position, 0)
        XCTAssertEqual(plan.unmapped, 2)
        XCTAssertEqual(plan.movedBookmarks, 1)
        XCTAssertEqual(plan.movedHighlights, 0)
        XCTAssertThrowsError(try model.commitResplit(plan))
        XCTAssertEqual(try disk.read(book.id).chapters.count, 1, "拒绝提交后原书不得改动")
        XCTAssertEqual(try disk.catalog()[0].bookmarks.count, 2)
        XCTAssertEqual(try disk.catalog()[0].progress.position, 3)
    }

    func testResplitCommitIsAtomicIdempotentAndRefusesStalePreview() async throws {
        var book = Book(id: "resplit-atomic", title: "事务测试", format: "TXT", chapters: [
            Chapter(title: "第一章 起", text: "甲一。甲二。"),
            Chapter(title: "第二章 承", text: "乙一。乙二。"),
        ])
        book.fields["nativeReadChapters"] = .array([.number(0)])
        var entry = ShelfEntry(book: book, progress: .init(chapter: 1, position: 1, updatedAt: 100))
        entry.bookmarks = [Bookmark(chapter: 0, position: 1, excerpt: "甲二。")]
        entry.highlights = [Highlight(chapter: 1, start: 0, end: 1, text: "乙一。乙二。", note: "笔记")]
        entry.listeningProgress = .init(chapter: 0, position: 0, updatedAt: 90)
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "resplit-atomic-" + UUID().uuidString, base: base)
        try disk.write(book); try disk.saveCatalog([entry])
        let model = try isolatedModel(disk: disk)
        model.cancelAllLocatorMigrations()
        let plan = try await model.previewResplit(book.id)
        XCTAssertEqual(plan.unmapped, 0, plan.unmappedDetails.joined(separator: "；"))
        XCTAssertEqual(plan.newChapterCount, 2)
        try model.commitResplit(plan)
        await model.migrateLocators(book.id)
        let saved = try XCTUnwrap(disk.catalog().first)
        XCTAssertEqual(saved.chapterCount, 2)
        XCTAssertEqual(saved.sentenceCounts, [2, 2])
        XCTAssertEqual(saved.progress.chapter, 1); XCTAssertEqual(saved.progress.position, 1)
        XCTAssertEqual(saved.bookmarks[0].chapter, 0); XCTAssertEqual(saved.bookmarks[0].position, 1)
        XCTAssertEqual(saved.notes[0].note, "笔记"); XCTAssertEqual(saved.notes[0].end, 1)
        XCTAssertEqual(saved.listeningProgress?.chapter, 0)
        XCTAssertEqual(try disk.read(book.id).chapters.map(\.title), ["第一章 起", "第二章 承"])
        XCTAssertEqual(try disk.read(book.id).fields["nativeReadChapters"]?.array?.compactMap(\.int), [0])
        XCTAssertNotNil(saved.progress.locator, "提交后后台迁移应补齐定位器")
        // 同规则再分一次：章数、标题、正文、坐标不变，不重复插入标题。
        let again = try await model.previewResplit(book.id)
        XCTAssertEqual(again.unmapped, 0, again.unmappedDetails.joined(separator: "；"))
        XCTAssertEqual(again.newChapterCount, 2)
        try model.commitResplit(again)
        await model.migrateLocators(book.id)
        XCTAssertEqual(try disk.read(book.id).chapters.map(\.title), ["第一章 起", "第二章 承"])
        XCTAssertEqual(try disk.read(book.id).chapters.map(\.text), ["甲一。甲二。", "乙一。乙二。"])
        XCTAssertEqual(try disk.catalog()[0].progress.position, 1)
        // 预览后进度被改动：旧计划必须被代际校验拒绝，而不是覆盖新进度。
        let stale = try await model.previewResplit(book.id)
        model.saveProgress(book.id, chapter: 0, position: 0)
        XCTAssertThrowsError(try model.commitResplit(stale))
    }

    func testResplitPlanReportsUnmappedWhenLimitLengthCutsASentence() throws {
        let long = String(repeating: "字", count: 3000)
        let book = Book(id: "resplit-cut", title: "截断测试", format: "TXT", chapters: [Chapter(title: "第一章 长", text: long)])
        var entry = ShelfEntry(book: book)
        entry.bookmarks = [Bookmark(chapter: 0, position: 10, excerpt: String(long.prefix(12)))]
        let plan = try TXTResplitter.makePlan(book: book, entry: entry, rule: nil, maxLength: 1000, customRule: false)
        XCTAssertEqual(plan.newChapterCount, 3)
        XCTAssertEqual(plan.unmapped, 1)
        XCTAssertEqual(plan.movedBookmarks, 0)
        XCTAssertFalse(plan.unmappedDetails.isEmpty)
    }

    func testResplitPreviewRejectsNonTXTAndDiscardingPlanWritesNothing() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "resplit-guard-" + UUID().uuidString, base: base)
        let epub = LocatorTestSupport.book(["甲一。"], format: "EPUB")
        let txt = Book(id: "resplit-discard", title: "放弃测试", format: "TXT", chapters: [Chapter(title: "第一章 起", text: "甲一。甲二。")])
        try disk.write(epub); try disk.write(txt)
        try disk.saveCatalog([ShelfEntry(book: epub), ShelfEntry(book: txt)])
        let model = try isolatedModel(disk: disk)
        model.cancelAllLocatorMigrations()
        do { _ = try await model.previewResplit(epub.id); XCTFail("非 TXT 必须抛错") } catch { }
        let beforeBook = try Data(contentsOf: disk.file(txt.id))
        let beforeCatalog = try Data(contentsOf: disk.root.appendingPathComponent("catalog.json"))
        let plan = try await model.previewResplit(txt.id)
        XCTAssertEqual(plan.unmapped, 0)
        // 放弃预览 = 取消：不提交，磁盘分毫未动。
        XCTAssertEqual(try Data(contentsOf: disk.file(txt.id)), beforeBook)
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), beforeCatalog)
    }
}


// MARK: - TY-11 / TY-21 / TY-38（新增用例，不改变既有测试）

extension LocatorMigrationTests {
    func testIdenticalRawImportSkipsAndBackfillsLegacyIdentityButDifferentContentStaysSeparate() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "identity-" + UUID().uuidString, base: base)
        let model = try isolatedModel(disk: disk)
        model.cancelAllLocatorMigrations()
        let url = base.appendingPathComponent("同一份原稿.txt")
        try Data("第一段原文。第二段原文。".utf8).write(to: url)

        try await model.importFiles([url])
        XCTAssertEqual(model.entries.count, 1)
        let existingID = try XCTUnwrap(model.entries.first?.id)
        let original = try Data(contentsOf: disk.file(existingID))
        try await model.importFiles([url])
        XCTAssertEqual(model.entries.count, 1)
        XCTAssertEqual(model.importReport?.items[0].skippedExistingID, existingID)
        XCTAssertEqual(model.importReport?.successes, 1, "跳过仍是一项成功处理的文件，兼容旧导入报告契约")
        XCTAssertTrue(model.importReport?.summary.contains("跳过 1 个相同文件") == true)
        XCTAssertEqual(try Data(contentsOf: disk.file(existingID)), original, "重复导入不得重写原书")

        // 旧目录没有身份：导入时仅读取同名候选，命中后补身份并落盘。
        model.entries[0].contentIdentity = nil
        try disk.saveCatalog(model.entries)
        try await model.importFiles([url])
        XCTAssertEqual(model.entries.count, 1)
        XCTAssertEqual(model.importReport?.items[0].skippedExistingID, existingID)
        model.flushPendingSaves()
        let expectedIdentity = try XCTUnwrap(ShelfEntry.identity(for: disk.read(existingID)))
        XCTAssertEqual(try disk.catalog()[0].contentIdentity, expectedIdentity)

        try Data("同名但内容已经不同。".utf8).write(to: url)
        try await model.importFiles([url])
        XCTAssertEqual(model.entries.count, 2, "同名不同版本必须各自保留")
        XCTAssertEqual(Set(model.entries.map(\.id)).count, 2)
        XCTAssertNil(model.importReport?.items[0].skippedExistingID)
    }

    func testFinishedStateIsExplicitPersistentUndoableAndIndependentOfFullProgress() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "finished-" + UUID().uuidString, base: base)
        let book = LocatorTestSupport.book(["第一句。第二句。"], format: "TXT")
        let model = try isolatedModel(disk: disk)
        model.cancelAllLocatorMigrations()
        try await model.add(book)
        model.saveProgress(book.id, chapter: 0, position: 1)
        model.flushPendingSaves()
        XCTAssertEqual(model.entries[0].readFraction, 1)
        XCTAssertFalse(model.entries[0].isFinished, "100% 位置也不能自动迁移成读完")

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        model.setFinished([book.id], true, at: date)
        XCTAssertEqual(model.entries[0].finishedAt, date)
        XCTAssertTrue(model.entries[0].isFinished)
        XCTAssertEqual(try disk.catalog()[0].finishedAt, date)

        // 同 ID 内容替换保留显式状态；普通进度变化也不会撤销它。
        try await model.add(book)
        model.saveProgress(book.id, chapter: 0, position: 0)
        XCTAssertEqual(model.entries[0].finishedAt, date)
        model.setFinished([book.id], false)
        XCTAssertNil(model.entries[0].finishedAt)
        XCTAssertNil(try disk.catalog()[0].finishedAt)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Integrity.encoder().encode(model.entries[0])) as? [String: Any])
        object.removeValue(forKey: "finishedAt")
        let legacy = try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(legacy.finishedAt)
        XCTAssertFalse(legacy.isFinished)
    }

    func testSentenceCountPrefixMatchesLegacyMathRoundtripsWithoutPersistingCacheAndInvalidates() throws {
        let counts = [2, 0, 6]
        let index = SentenceCountIndex(counts: counts)
        XCTAssertEqual(index.cumulative, [0, 2, 3, 9])
        for chapter in counts.indices {
            for position in 0..<3 {
                let old = ReaderProgress(chapter: chapter, count: counts.count, position: position, counts: counts)
                let cached = ReaderProgress(chapter: chapter, count: counts.count, position: position, counts: counts, precomputed: index)
                XCTAssertEqual(cached.whole, old.whole, accuracy: 0.000_000_1)
                XCTAssertEqual(cached.within, old.within)
            }
        }

        let book = Book(id: "prefix", title: "累计句数", format: "TXT", chapters: [
            Chapter(title: "一", text: "甲。乙。"), Chapter(title: "插图", text: ""), Chapter(title: "三", text: "一。二。三。四。五。六。"),
        ])
        var row = ShelfEntry(book: book, progress: .init(chapter: 2, position: 0, updatedAt: 1))
        XCTAssertEqual(row.sentenceCountIndex, index)
        let expected = row.readFraction
        let data = try Integrity.encoder().encode(row)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["sentenceCountIndex"], "派生缓存不得写进目录或备份")
        var decoded = try JSONDecoder().decode(ShelfEntry.self, from: data)
        XCTAssertNil(decoded.sentenceCountIndex)
        XCTAssertEqual(decoded.readFraction, expected, accuracy: 0.000_000_1, "无缓存旧目录仍按旧算法正确解码")
        decoded.rebuildSentenceCountIndexIfNeeded()
        XCTAssertEqual(decoded.sentenceCountIndex, index)
        XCTAssertEqual(decoded.readFraction, expected, accuracy: 0.000_000_1)

        decoded.sentenceCounts = [1, 4]
        XCTAssertEqual(decoded.sentenceCountIndex?.cumulative, [0, 1, 5], "内容句数版本变化必须替换累计表")
        let many = Array(repeating: 1, count: 3_001)
        let large = SentenceCountIndex(counts: many)
        XCTAssertEqual(large.cumulative.count, 3_002)
        XCTAssertEqual(large.cumulative.last, 3_001)
        let last = ReaderProgress(chapter: 3_000, count: 3_001, position: 0, counts: many, precomputed: large)
        XCTAssertEqual(last.whole, 1)
    }
}


extension LocatorMigrationTests {
    func testDebouncedCatalogWriteEncodesAndSavesOffMainActor() async throws {
        let base = try LocatorTestSupport.temporary(self)
        let disk = try LibraryDisk(owner: "background-catalog-" + UUID().uuidString, base: base)
        let book = LocatorTestSupport.book(["后台保存。"], format: "TXT")
        let row = ShelfEntry(book: book, progress: .init(chapter: 0, position: 0, updatedAt: 10))
        final class WriteExpectation: @unchecked Sendable {
            let value: XCTestExpectation
            init(_ value: XCTestExpectation) { self.value = value }
        }
        let wrote = WriteExpectation(expectation(description: "catalog saved on a background thread"))
        let coordinator = CatalogWriteCoordinator(snapshot: { [row] in [row] }, disk: { disk }, write: { disk, rows in
            XCTAssertFalse(Thread.isMainThread, "目录编码与 IO 不得占用 MainActor")
            try disk.saveCatalog(rows)
            wrote.value.fulfill()
        }, onFailure: { error in XCTFail("后台目录保存失败：\(error.localizedDescription)") })
        coordinator.schedule(after: .zero)
        await fulfillment(of: [wrote.value], timeout: 3)
        for _ in 0..<100 where coordinator.isDirty { await Task.yield() }
        XCTAssertEqual(try disk.catalog()[0].progress, row.progress)
        XCTAssertFalse(coordinator.isDirty)
    }
}

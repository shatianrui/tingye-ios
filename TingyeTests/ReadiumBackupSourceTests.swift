import XCTest
import ReadiumShared
@testable import Tingye

@MainActor
final class ReadiumBackupSourceTests: XCTestCase {
    private func imported(_ name: String = "snapshot") async throws -> BookImporter.Imported {
        try await BookImporter.read(ReadiumUnit4Support.fixture(self, name))
    }
    private func commit(_ imported: BookImporter.Imported, to disk: LibraryDisk) throws -> Book {
        let write = try disk.prepareImport(imported.book, source: imported.source)
        try disk.commitImport(write, catalog: [ShelfEntry(book: write.book)])
        return write.book
    }
    func testSingleBookPacketJSONRoundTripRestoresOriginalAndRebuildsTextMap() async throws {
        let disk = try ReadiumUnit4Support.disk(self), source = try await imported()
        let book = try commit(source, to: disk), attachment = try XCTUnwrap(disk.backupAttachment(for: book))
        let bridge = try LocatorBridge(book: book, map: JSONDecoder().decode(PublicationMap.self, from: Integrity.encoder().encode(book.fields["epubTextMap"])))
        // Store a real source Locator with its old compatibility coordinates and anchor.
        let publication = try await ReadiumService().open(XCTUnwrap(disk.sourceURL(for: book)))
        let live = try LocatorBridge(book: book, map: bridge.map, publication: publication)
        let resolved = try await live.resolve(.init(chapter: 0, position: 1))
        var progress = ReadingProgress(chapter: 0, position: 1, updatedAt: 123, anchor: resolved.target.anchor)
        progress.locator = resolved.locator; progress.publicationRevision = live.revision
        let packet = BackupPacket(book: book, progress: progress, epubAttachment: attachment)
        let url = disk.root.appendingPathComponent("export.json")
        try Integrity.encoder().encode(packet).write(to: url)
        let restored = try await BookImporter.read(url)
        XCTAssertEqual(restored.progress, progress)
        XCTAssertEqual(restored.book.id, book.id); XCTAssertEqual(restored.book.chapters, book.chapters)
        XCTAssertEqual(restored.source?.sha256, book.epubSource?.sha256)
        let newDisk = try ReadiumUnit4Support.disk(self), stored = try commit(restored, to: newDisk)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(newDisk.sourceURL(for: stored))), attachment.data)
        let store = PublicationStore(disk: newDisk), prepared = try await store.prepare(stored)
        XCTAssertEqual(prepared.revision, live.revision)
    }
    func testLibraryFileRoundTripKeepsOriginalFourReferencesAndOtherBooks() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let attachment = try XCTUnwrap(disk.backupAttachment(for: book))
        let model = try ReadiumUnit4Support.model(self, disk)
        let exportURL = try await model.makeLibraryExportFile()
        addTeardownBlock { try? FileManager.default.removeItem(at: exportURL) }
        let exported = try JSONDecoder().decode(ICloudArchive.self, from: Data(contentsOf: exportURL))
        XCTAssertEqual(exported.books.first?.epubAttachment?.data, attachment.data)
        let mark = Bookmark(chapter: 0, position: 1, excerpt: "春&风，归来😀。")
        let note = Highlight(chapter: 0, start: 1, end: 1, text: mark.excerpt, note: "笔记")
        let packet = BackupPacket(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 42))
        let archive = ICloudArchive(owner: "old-owner", books: [.init(packet: packet, bookmarks: [mark], highlights: [note], listeningProgress: .init(chapter: 0, position: 2, updatedAt: 43), epubAttachment: attachment)])
        let bytes = try Integrity.encoder().encode(archive), recovered = try JSONDecoder().decode(ICloudArchive.self, from: bytes)
        XCTAssertEqual(recovered.version, 1)
        let destination = try ReadiumUnit4Support.disk(self)
        let other = Book(id: "other", title: "保留", format: "TXT", chapters: [Chapter(title: "一", text: "原文。")])
        try destination.write(other); try destination.saveCatalog([ShelfEntry(book: other)])
        let rows = try await destination.restore(recovered, owner: destination.root.lastPathComponent, entries: destination.catalog())
        let row = try XCTUnwrap(rows.first { $0.id == book.id }), restored = try destination.read(book.id)
        XCTAssertEqual(rows.count, 2); XCTAssertEqual(try destination.read(other.id), other)
        XCTAssertEqual(row.progress.position, 1); XCTAssertEqual(row.listeningProgress?.position, 2)
        XCTAssertEqual(try Integrity.encoder().encode(row.bookmarks), try Integrity.encoder().encode([mark])); XCTAssertEqual(row.notes, [note])
        XCTAssertEqual(restored.chapters, book.chapters); XCTAssertNotNil(restored.fields["epubTextMap"])
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(destination.sourceURL(for: restored))), attachment.data)
        let cloud = ICloudBackupStore(root: destination.root.appendingPathComponent("cloud"))
        var combined = recovered
        combined.books.append(.init(packet: .init(book: other, progress: .init()), bookmarks: []))
        let bothURL = try cloud.save(combined)
        var only = recovered; only.owner = "only"
        let onlyURL = try cloud.save(only)
        let removal = try await cloud.removeBook(book.id)
        XCTAssertEqual(removal.rewritten, 1); XCTAssertEqual(removal.deleted, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: onlyURL.path))
        let kept = try cloud.read(bothURL, owner: combined.owner)
        XCTAssertEqual(kept.books.map { $0.packet.book.id }, [other.id])
        XCTAssertFalse(String(decoding: try Data(contentsOf: bothURL), as: UTF8.self).contains(attachment.base64))
    }
    func testOldBackupWithSameIDRevokesSourceAndCacheEpochButKeepsPinnedSession() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let store = PublicationStore(disk: disk)
        let pin = try await store.pin(try await store.prepare(book))
        let epoch = try disk.publicationCacheEpoch(book.id)
        let row = ShelfEntry(book: book)
        let archive = ICloudArchive(owner: "old", books: [.init(packet: .init(book: book, progress: .init()), bookmarks: [])])
        _ = try await disk.restore(archive, owner: disk.root.lastPathComponent, entries: [row])
        let restored = try disk.read(book.id)
        XCTAssertNil(restored.epubSource); XCTAssertNil(try disk.sourceURL(for: restored))
        XCTAssertNotEqual(try disk.publicationCacheEpoch(book.id), epoch)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pin.url.path))
        let derived = try await store.prepare(restored)
        XCTAssertTrue(derived.revision.hasPrefix("legacy-"))
        try await store.clearCache()
        XCTAssertTrue(FileManager.default.fileExists(atPath: pin.url.path))
        await store.release(pin)
    }
    func testCorruptMissingWrongTypeAndUnreadableAttachmentsFallBackWithoutRejectingBook() async throws {
        let source = try await imported(), valid = EPUBBackupAttachment(data: try Data(contentsOf: XCTUnwrap(source.source).url))
        var badHash = valid; badHash.sha256 = String(repeating: "0", count: 64)
        var badBase64 = valid; badBase64.base64 = "!invalid!"
        for attachment in [nil, badHash, badBase64, EPUBBackupAttachment(data: Data("not epub".utf8))] {
            let result = try await BookImporter.restored(.init(book: source.book, progress: .init(), epubAttachment: attachment))
            XCTAssertNil(result.source); XCTAssertNil(result.book.epubSource)
            XCTAssertEqual(result.book.chapters, source.book.chapters)
        }
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Integrity.encoder().encode(BackupPacket(book: source.book, progress: .init()))) as? [String: Any])
        json["epubAttachment"] = ["base64": 123, "sha256": false]
        let decoded = try JSONDecoder().decode(BackupPacket.self, from: JSONSerialization.data(withJSONObject: json))
        let result = try await BookImporter.restored(decoded)
        XCTAssertNil(result.source)
    }
    func testSameIDArchiveReplacementUsesNewBytesAndInvalidatesStoredRevision() async throws {
        let disk = try ReadiumUnit4Support.disk(self), old = try commit(try await imported("original"), to: disk)
        let epoch = try disk.publicationCacheEpoch(old.id), next = try await imported()
        let model = try ReadiumUnit4Support.model(self, disk)
        await model.migrateLocators(old.id)
        let oldGeneration = model.publicationGeneration[old.id]
        let oldLocator = try XCTUnwrap(model.entries.first?.progress.locator)
        let priorRows = try await model.beginLibraryRestore()
        var book = next.book; book.fields["id"] = .string(old.id)
        let attachment = EPUBBackupAttachment(data: try Data(contentsOf: XCTUnwrap(next.source).url))
        var progress = ReadingProgress(chapter: 0, position: 1)
        progress.publicationRevision = "old-revision"
        let archive = ICloudArchive(owner: "backup", books: [.init(packet: .init(book: book, progress: progress), bookmarks: [], epubAttachment: attachment)])
        let rows = try await disk.restore(archive, owner: disk.root.lastPathComponent, entries: priorRows)
        model.endLibraryRestore(rows)
        model.saveProgress(old.id, chapter: 0, position: 0, locator: oldLocator, revision: "old-revision", generation: oldGeneration)
        XCTAssertEqual(model.entries.first?.progress.position, 1, "Revoked reader callbacks cannot overwrite restored progress")
        let stored = try disk.read(old.id)
        XCTAssertNotEqual(stored.epubSource?.sha256, old.epubSource?.sha256)
        XCTAssertEqual(stored.epubSource?.sha256, attachment.sha256)
        XCTAssertNotEqual(try disk.publicationCacheEpoch(old.id), epoch)
        XCTAssertNil(rows.first?.progress.publicationRevision)
    }
    func testStorageSeparatesOriginalsAndCacheAndCleanupPreservesSourceAndPins() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let store = PublicationStore(disk: disk, cacheBase: try LocatorTestSupport.temporary(self))
        let prepared = try await store.prepare(book), pin = try await store.pin(prepared)
        let usage = StorageUsage.scan(libraryRoot: disk.root, derivedRoot: await store.cacheRoot)
        XCTAssertGreaterThan(try XCTUnwrap(usage.first { $0.kind == .originals }).bytes, 0)
        XCTAssertFalse(StorageUsage.Kind.originals.clearable)
        let bytes = try Data(contentsOf: XCTUnwrap(disk.sourceURL(for: book)))
        // Simulate a new Store after restore while an old reader still retains its pin.
        let replacementStore = PublicationStore(disk: disk, cacheBase: await store.cacheRoot.deletingLastPathComponent().deletingLastPathComponent())
        try await replacementStore.clearCache()
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(disk.sourceURL(for: book))), bytes)
        XCTAssertEqual(try Data(contentsOf: pin.url), bytes)
        await store.release(pin)
    }
}

// MARK: - 审查落实：TY-06 云端不含正文 / TY-02 还原事务 / TY-08 重试来源 / TY-09 还原位置保护

extension ReadiumBackupSourceTests {
    private func syncSuite(_ store: ProgressKeyValueStore, enabled: Bool = true) throws -> (ProgressSync, UserDefaults, String) {
        let suite = "backup-source-sync." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(enabled, forKey: ProgressSync.enabledKey)
        return (ProgressSync(store: store, defaults: defaults, account: { true }), defaults, suite)
    }
    /// 递归扫描键值载荷（含嵌套 JSON 字符串），确保正文标记不出现。
    private func assertNoBookText(_ value: Any, markers: [String], file: StaticString = #filePath, line: UInt = #line) {
        if let text = value as? String {
            for marker in markers { XCTAssertFalse(text.contains(marker), "云端载荷出现正文标记", file: file, line: line) }
            if text.hasPrefix("{") || text.hasPrefix("["), let data = text.data(using: .utf8),
               let nested = try? JSONSerialization.jsonObject(with: data) {
                assertNoBookText(nested, markers: markers, file: file, line: line)
            }
        } else if let dict = value as? [String: Any] {
            for (key, item) in dict {
                assertNoBookText(key, markers: markers, file: file, line: line)
                assertNoBookText(item, markers: markers, file: file, line: line)
            }
        } else if let array = value as? [Any] {
            for item in array { assertNoBookText(item, markers: markers, file: file, line: line) }
        }
    }
    private func privacyTXTLocator(highlight: String, before: String, after: String) -> Tingye.JSONValue {
        .object([
            "href": .string("tingye://book/privacy/chapter/0"),
            "type": .string("text/plain"),
            "locations": .object(["tingyeSentence": .number(1), "tingyeRange": .object(["start": .number(0), "end": .number(4)])]),
            "text": .object(["highlight": .string(highlight), "before": .string(before), "after": .string(after)])
        ])
    }
    private func privacyEPUBLocator(highlight: String) -> Tingye.JSONValue {
        .object([
            "href": .string("OEBPS/chapter1.xhtml"),
            "type": .string("application/xhtml+xml"),
            "locations": .object(["progression": .number(0.25), "position": .number(3)]),
            "text": .object(["highlight": .string(highlight)])
        ])
    }
    @MainActor private func waitUntil(timeout: TimeInterval = 30, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { XCTFail("等待条件超时"); return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func testCloudProgressKeysCarryCoordinatesOnlyWithoutBookText() throws {
        let store = MemoryKeyValueStore()
        let (sync, defaults, suite) = try syncSuite(store)
        defer { defaults.removePersistentDomain(forName: suite) }
        let quote = "QUOTE-MARK-" + UUID().uuidString, before = "BEFORE-MARK-" + UUID().uuidString
        let after = "AFTER-MARK-" + UUID().uuidString, highlight = "HIGHLIGHT-MARK-" + UUID().uuidString
        let markers = [quote, before, after, highlight]
        let book = Book(id: "privacy-txt", title: "隐私书", author: "作者", format: "TXT", chapters: [Chapter(title: "一", text: "第一句。第二句。")])
        var progress = ReadingProgress(chapter: 0, position: 1, updatedAt: 100)
        progress.anchor = TextAnchor(quote: quote, before: before, after: after)
        progress.locator = privacyTXTLocator(highlight: highlight, before: before, after: after)
        progress.locatorVersion = LocatorBridge.version
        progress.publicationRevision = "rev-privacy"
        var entry = ShelfEntry(book: book, progress: progress)
        XCTAssertTrue(sync.push(entry))
        for key in [ProgressSync.key(entry), ProgressSync.legacyKey(entry)] {
            let payload = try XCTUnwrap(store.dictionary(forKey: key))
            XCTAssertEqual(payload["c"] as? Int, 0); XCTAssertEqual(payload["p"] as? Int, 1); XCTAssertEqual(payload["t"] as? Double, 100)
            XCTAssertNil(payload["anchor"], "文本锚点不得写入云端")
            XCTAssertEqual(payload["revision"] as? String, "rev-privacy")
            XCTAssertEqual(payload["locatorVersion"] as? Int, LocatorBridge.version)
            let locatorText = try XCTUnwrap(payload["locator"] as? String)
            let locator = try XCTUnwrap(JSONDecoder().decode(Tingye.JSONValue.self, from: Data(locatorText.utf8)).object)
            XCTAssertNil(locator["text"], "定位器摘句不得写入云端")
            XCTAssertEqual(locator["href"]?.string, "tingye://book/privacy/chapter/0")
            XCTAssertNotNil(locator["locations"], "数字匹配标识仍要保留")
            assertNoBookText(payload, markers: markers)
        }
        // 隐藏书同样不得带出正文。
        entry.hidden = true; entry.progress.updatedAt = 200
        XCTAssertTrue(sync.push(entry))
        for key in [ProgressSync.key(entry), ProgressSync.legacyKey(entry)] {
            assertNoBookText(try XCTUnwrap(store.dictionary(forKey: key)), markers: markers)
        }
        // EPUB：数字 progression/position 保留，摘句不上传。
        let epub = Book(id: "privacy-epub", title: "EPUB", author: "作者", format: "EPUB", chapters: [Chapter(title: "一", text: "第一句。第二句。")])
        var epubProgress = ReadingProgress(chapter: 0, position: 1, updatedAt: 100)
        epubProgress.anchor = TextAnchor(quote: quote, before: before, after: after)
        epubProgress.locator = privacyEPUBLocator(highlight: highlight)
        epubProgress.locatorVersion = LocatorBridge.version
        epubProgress.publicationRevision = "rev-epub"
        let epubEntry = ShelfEntry(book: epub, progress: epubProgress)
        XCTAssertTrue(sync.push(epubEntry))
        for key in [ProgressSync.key(epubEntry), ProgressSync.legacyKey(epubEntry)] {
            let payload = try XCTUnwrap(store.dictionary(forKey: key))
            XCTAssertNil(payload["anchor"])
            let locatorText = try XCTUnwrap(payload["locator"] as? String)
            let locator = try XCTUnwrap(JSONDecoder().decode(Tingye.JSONValue.self, from: Data(locatorText.utf8)).object)
            XCTAssertNil(locator["text"])
            XCTAssertEqual(locator["locations"]?.object?["progression"], .number(0.25))
            assertNoBookText(payload, markers: markers)
        }
    }

    func testLegacyRemoteValuesApplyCoordinatesWithoutBackfillingText() throws {
        let store = MemoryKeyValueStore()
        let (sync, defaults, suite) = try syncSuite(store)
        defer { defaults.removePersistentDomain(forName: suite) }
        let quote = "LEGACY-QUOTE-" + UUID().uuidString, highlight = "LEGACY-HL-" + UUID().uuidString
        let markers = [quote, highlight]
        let book = Book(id: "legacy-txt", title: "旧值书", format: "TXT", chapters: [Chapter(title: "一", text: "第一句。第二句。第三句。")])
        var localProgress = ReadingProgress(chapter: 0, position: 1, updatedAt: 100)
        localProgress.locator = privacyTXTLocator(highlight: highlight, before: "前", after: "后")
        localProgress.locatorVersion = LocatorBridge.version
        localProgress.publicationRevision = "rev-1"
        let local = ShelfEntry(book: book, progress: localProgress)
        // 旧云端值：同句同投影但带摘句 → 不算差异，本机精确定位保留。
        var stripped = try XCTUnwrap(localProgress.locator?.object); stripped.removeValue(forKey: "text")
        let anchorString = String(data: try Integrity.encoder().encode(TextAnchor(quote: quote)), encoding: .utf8)!
        let strippedString = String(data: try Integrity.encoder().encode(Tingye.JSONValue.object(stripped)), encoding: .utf8)!
        store.values[ProgressSync.key(local)] = [
            "c": 0, "p": 1, "t": 200.0, "locator": strippedString, "anchor": anchorString,
            "revision": "rev-1", "locatorVersion": LocatorBridge.version
        ]
        XCTAssertNil(sync.newer(than: local), "远端缺少摘句不构成差异，不得覆盖本机精确定位")
        // 旧云端值位置不同：应用数字坐标，但 anchor/摘句不回填进可上传结构。
        let fullString = String(data: try Integrity.encoder().encode(localProgress.locator!), encoding: .utf8)!
        store.values[ProgressSync.legacyKey(local)] = ["c": 0, "p": 2, "t": 300.0, "locator": fullString, "anchor": anchorString]
        let incoming = try XCTUnwrap(sync.newer(than: local))
        XCTAssertEqual(incoming.chapter, 0); XCTAssertEqual(incoming.position, 2); XCTAssertEqual(incoming.updatedAt, 300)
        XCTAssertNil(incoming.anchor)
        XCTAssertNil(incoming.locator?.object?["text"])
        let merged = sync.merge([local], protected: [])
        XCTAssertEqual(merged.applied, [book.id])
        var applied = merged.entries[0]
        applied.progress.updatedAt = 350  // 模拟随后的本机提交，使其新于远端
        XCTAssertTrue(sync.push(applied))
        for key in [ProgressSync.key(local), ProgressSync.legacyKey(local)] {
            assertNoBookText(try XCTUnwrap(store.dictionary(forKey: key)), markers: markers)
        }
        // 仅 anchor 的更旧格式也能读回坐标，且不回填正文。
        store.values = [ProgressSync.key(local): ["c": 0, "p": 0, "t": 400.0, "anchor": anchorString]]
        let numeric = try XCTUnwrap(sync.newer(than: applied))
        XCTAssertEqual(numeric.position, 0); XCTAssertNil(numeric.anchor); XCTAssertNil(numeric.locator)
    }

    func testStartSanitizesLegacyCloudValuesInPlace() throws {
        let store = MemoryKeyValueStore()
        let (sync, defaults, suite) = try syncSuite(store)
        defer { defaults.removePersistentDomain(forName: suite) }
        let quote = "START-QUOTE-" + UUID().uuidString, highlight = "START-HL-" + UUID().uuidString
        let book = Book(id: "start-txt", title: "升级书", format: "TXT", chapters: [Chapter(title: "一", text: "第一句。第二句。")])
        let entry = ShelfEntry(book: book)
        var progress = ReadingProgress(chapter: 0, position: 1, updatedAt: 500)
        progress.locator = privacyTXTLocator(highlight: highlight, before: "前", after: "后")
        let locatorString = String(data: try Integrity.encoder().encode(progress.locator!), encoding: .utf8)!
        let anchorString = String(data: try Integrity.encoder().encode(TextAnchor(quote: quote)), encoding: .utf8)!
        for key in [ProgressSync.key(entry), ProgressSync.legacyKey(entry)] {
            store.values[key] = ["c": 0, "p": 1, "t": 500.0, "locator": locatorString, "anchor": anchorString, "revision": "rev-1"]
        }
        sync.start(onChange: {})
        for key in [ProgressSync.key(entry), ProgressSync.legacyKey(entry)] {
            let payload = try XCTUnwrap(store.dictionary(forKey: key))
            XCTAssertNil(payload["anchor"], "升级后旧值中的摘句应被清理")
            XCTAssertEqual(payload["t"] as? Double, 500, "清理不得改动时间戳")
            XCTAssertEqual(payload["p"] as? Int, 1)
            let locatorText = try XCTUnwrap(payload["locator"] as? String)
            let locator = try XCTUnwrap(JSONDecoder().decode(Tingye.JSONValue.self, from: Data(locatorText.utf8)).object)
            XCTAssertNil(locator["text"])
            assertNoBookText(payload, markers: [quote, highlight])
        }
        // 关闭同步时启动同样清理已上传的正文（只移除，不提交新位置）。
        let disabledStore = MemoryKeyValueStore()
        let (disabled, disabledDefaults, disabledSuite) = try syncSuite(disabledStore, enabled: false)
        defer { disabledDefaults.removePersistentDomain(forName: disabledSuite) }
        disabledStore.values[ProgressSync.key(entry)] = ["c": 0, "p": 1, "t": 500.0, "anchor": anchorString]
        disabled.start(onChange: {})
        XCTAssertNil(try XCTUnwrap(disabledStore.dictionary(forKey: ProgressSync.key(entry)))["anchor"])
    }

    func testRestoreTransactionKeepsSiblingLibrariesAndOriginalOnFailure() async throws {
        let disk = try ReadiumUnit4Support.disk(self)
        let book = try commit(try await imported(), to: disk)
        let other = Book(id: "restore-sibling-book", title: "保留书", format: "TXT", chapters: [Chapter(title: "一", text: "原文。")])
        try disk.write(other)
        try disk.saveCatalog([ShelfEntry(book: book), ShelfEntry(book: other)])
        let parent = disk.root.deletingLastPathComponent()
        // 合法账号恰好叫 restore-*：旧实现会按前缀误删。
        let sibling = parent.appendingPathComponent("restore-legacy-account", isDirectory: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        let marker = sibling.appendingPathComponent("catalog.json")
        try Data("keep-me".utf8).write(to: marker)
        addTeardownBlock { try? FileManager.default.removeItem(at: sibling) }
        let attachment = try XCTUnwrap(disk.backupAttachment(for: book))
        let archive = ICloudArchive(owner: "backup-owner", books: [
            .init(packet: .init(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 42)), bookmarks: [], epubAttachment: attachment),
            .init(packet: .init(book: other, progress: .init()), bookmarks: [])
        ])
        // 第一本暂存完成后取消：事务失败，原库必须原样保留。
        final class CancelBox: @unchecked Sendable { var task: Task<[ShelfEntry], Error>? }
        let box = CancelBox()
        let progress: ICloudProgress = { completed, _ in if completed == 1 { box.task?.cancel() } }
        box.task = Task { try await disk.restore(archive, owner: disk.root.lastPathComponent, entries: disk.catalog(), progress: progress) }
        do { _ = try await XCTUnwrap(box.task).value; XCTFail("取消后还原应当失败") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(try disk.catalog().map(\.id).sorted(), [book.id, other.id].sorted())
        XCTAssertEqual(try Data(contentsOf: marker), Data("keep-me".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path).filter { $0.hasPrefix("restore-") }, ["restore-legacy-account"])
        let transactions = parent.appendingPathComponent(".restore-transactions")
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: transactions.path))?.count ?? 0, 0)
        // 目录损坏（被目录顶替）时仍能还原：暂存副本里的坏目录先移除，再写入新目录；
        // 成功还原同样不触碰兄弟目录，事务目录用后即清。
        let catalogURL = disk.root.appendingPathComponent("catalog.json")
        try FileManager.default.removeItem(at: catalogURL)
        try FileManager.default.createDirectory(at: catalogURL, withIntermediateDirectories: false)
        let rows = try await disk.restore(archive, owner: disk.root.lastPathComponent, entries: [ShelfEntry(book: book), ShelfEntry(book: other)])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(try disk.read(other.id), other)
        XCTAssertEqual(try disk.catalog().map(\.id).sorted(), [book.id, other.id].sorted())
        XCTAssertEqual(try Data(contentsOf: marker), Data("keep-me".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path).filter { $0.hasPrefix("restore-") }, ["restore-legacy-account"])
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: transactions.path))?.count ?? 0, 0)
    }

    func testRetryReturnsToFileSelectionForLocalRestoreFailures() async throws {
        let disk = try ReadiumUnit4Support.disk(self)
        _ = try commit(try await imported(), to: disk)
        let model = try ReadiumUnit4Support.model(self, disk)
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        try Data("not a backup".utf8).write(to: bad)
        addTeardownBlock { try? FileManager.default.removeItem(at: bad) }
        model.prepareRestoreFromFile(bad)
        try await waitUntil { model.icloud?.stage == .failed }
        XCTAssertEqual(model.icloud?.restoreSource, .file(bad))
        model.retryICloud()
        XCTAssertEqual(model.icloud?.fileSelectionRequested, true, "本地文件失败重试应重新选文件，而不是查 iCloud")
        XCTAssertEqual(model.icloud?.stage, .failed)
        XCTAssertFalse(model.busy)
        // 重新选择有效归档后可预览；取消不改书库。
        let good = try await model.makeLibraryExportFile()
        addTeardownBlock { try? FileManager.default.removeItem(at: good) }
        model.icloud?.fileSelectionRequested = false
        model.prepareRestoreFromFile(good)
        try await waitUntil { model.icloud?.stage == .confirming }
        XCTAssertEqual(model.icloud?.restoreSource, .file(good))
        XCTAssertNotNil(model.pendingRestore)
        let before = try disk.catalog().map(\.id)
        model.cancelPendingRestore()
        XCTAssertNil(model.pendingRestore)
        XCTAssertEqual(try disk.catalog().map(\.id), before)
        // iCloud 来源失败：重试仍查云端，而不是打开文件选择器。
        model.readLatestICloudBackup()
        try await waitUntil { model.icloud?.stage == .failed }
        XCTAssertEqual(model.icloud?.restoreSource, .icloud)
        let previousID = model.icloud?.id
        model.retryICloud()
        XCTAssertNotEqual(model.icloud?.fileSelectionRequested, true)
        try await waitUntil { model.icloud?.id != previousID && model.icloud?.stage == .failed }
    }

    func testRestoredPositionSurvivesNewerCloudUntilReadingResumes() async throws {
        let disk = try ReadiumUnit4Support.disk(self)
        let book = try commit(try await imported(), to: disk)
        let store = MemoryKeyValueStore()
        let suite = "restore-protect." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: ProgressSync.enabledKey)
        let sync = ProgressSync(store: store, defaults: defaults, account: { true })
        let model = AppModel(disk: disk, progressSync: sync)
        addTeardownBlock { @MainActor in
            _ = try await model.beginLibraryRestore()
            try await model.publicationStore().clearCache()
            defaults.removePersistentDomain(forName: suite)
        }
        let entry = try XCTUnwrap(model.entries.first { $0.id == book.id })
        // 云端已有更新位置。
        store.values[ProgressSync.key(entry)] = ["c": 0, "p": 5, "t": 900.0]
        model.pullProgress()
        XCTAssertEqual(model.entries.first?.progress.position, 5)
        // 还原备份中的旧位置。
        let attachment = try XCTUnwrap(disk.backupAttachment(for: book))
        let archive = ICloudArchive(owner: "backup", books: [.init(packet: .init(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 42)), bookmarks: [], epubAttachment: attachment)])
        model.restoreICloud(archive)
        try await waitUntil(timeout: 60) { model.icloud?.stage == .done }
        XCTAssertEqual(model.entries.first?.progress.position, 1, "还原后应保留备份位置")
        XCTAssertTrue(sync.restoreProtectedIDs().contains(book.id))
        // 还原完成立即触发的同步与后续更新都不能覆盖刚还原的位置。
        store.values[ProgressSync.key(entry)] = ["c": 0, "p": 7, "t": 950.0]
        model.refreshProgressSync()
        XCTAssertEqual(model.entries.first?.progress.position, 1)
        // 保护跨重启有效。
        let reopened = ProgressSync(store: store, defaults: defaults, account: { true })
        XCTAssertTrue(reopened.restoreProtectedIDs().contains(book.id))
        // 继续阅读后解除保护，恢复正常同步。
        model.saveProgress(book.id, chapter: 0, position: 2)
        XCTAssertEqual(model.entries.first?.progress.position, 2)
        XCTAssertFalse(sync.restoreProtectedIDs().contains(book.id))
        store.values[ProgressSync.key(entry)] = ["c": 0, "p": 9, "t": sync.clock + 1000]
        model.pullProgress()
        XCTAssertEqual(model.entries.first?.progress.position, 9)
    }
}

// MARK: - 审查落实：TY-05 隐藏范围 / TY-09 冲突选择 / TY-10 墓碑 / TY-11 内容键 / TY-34 分书归档

extension ReadiumBackupSourceTests {
    func testContentIdentitySeparatesSameMetadataAndNeverReadsOldFingerprintForIdentifiedBook() throws {
        let store = MemoryKeyValueStore(), (sync, defaults, suite) = try syncSuite(store)
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = Book(id: "version-a", title: "同名", author: "同作者", format: "TXT", chapters: [Chapter(title: "一", text: "版本甲")])
        let b = Book(id: "version-b", title: "同名", author: "同作者", format: "TXT", chapters: [Chapter(title: "一", text: "版本乙")])
        var first = ShelfEntry(book: a, progress: .init(chapter: 0, position: 0, updatedAt: 100))
        let second = ShelfEntry(book: b, progress: .init(chapter: 0, position: 0, updatedAt: 100))
        XCTAssertNotNil(first.contentIdentity); XCTAssertNotEqual(ProgressSync.syncKey(first), ProgressSync.syncKey(second))
        var old = first; old.contentIdentity = nil
        XCTAssertNotEqual(ProgressSync.syncKey(first), ProgressSync.syncKey(old), "有可靠内容标识时不得降级同名旧键")
        // 模拟旧版本按同名指纹写入另一版本的位置；新版本不得读回。
        store.values[ProgressSync.key(old)] = ["c": 0, "p": 99, "t": 900.0]
        let safe = sync.merge([first, second], protected: [])
        XCTAssertTrue(safe.applied.isEmpty, "同名多版本不得通过旧键互串")
        first.progress.position = 1; first.progress.updatedAt = 1000
        XCTAssertTrue(sync.push(first))
        XCTAssertNotNil(store.dictionary(forKey: ProgressSync.syncKey(first)))
        // 无内容标识的历史目录仍走旧指纹，兼容旧库。
        old.progress.updatedAt = 1100
        XCTAssertTrue(sync.push(old)); XCTAssertNotNil(store.dictionary(forKey: ProgressSync.key(old)))
    }

    func testDeletionTombstoneRejectsOfflineOldDeviceAndSurvivesPruneUntilReadingResumes() throws {
        let store = MemoryKeyValueStore(), (sync, defaults, suite) = try syncSuite(store)
        defer { defaults.removePersistentDomain(forName: suite) }
        let book = Book(id: "deleted-book", title: "删除", author: "作者", format: "TXT", chapters: [Chapter(title: "一", text: "内容")])
        var entry = ShelfEntry(book: book, progress: .init(chapter: 0, position: 3, updatedAt: 100))
        sync.removeProgress(entry, now: 500)
        // 旧客户端只重写它认识的进度键，独立墓碑仍在；离线旧进度既不能拉回也不能推回。
        store.values[ProgressSync.legacyKey(entry)] = ["c": 0, "p": 3, "t": 100.0]
        XCTAssertNil(sync.newer(than: entry)); XCTAssertFalse(sync.push(entry))
        let tombstones = store.values.filter { $0.key.hasPrefix("progress.tombstone.") }
        XCTAssertFalse(tombstones.isEmpty)
        for (key, raw) in tombstones {
            let value = try XCTUnwrap(raw as? [String: Any])
            XCTAssertEqual(value["deleted"] as? Bool, true); XCTAssertEqual(value["v"] as? Int, 1)
            XCTAssertEqual(value["t"] as? Double, 500)
        }
        // 主动继续阅读产生新时间，允许重新同步；首次 push 会触发 prune，墓碑不得被清掉。
        entry.progress = try XCTUnwrap(sync.update(entry, chapter: 0, position: 4, now: 700))
        XCTAssertTrue(sync.push(entry))
        XCTAssertEqual(Set(store.values.filter { $0.key.hasPrefix("progress.tombstone.") }.keys), Set(tombstones.keys))
        XCTAssertNotNil(store.dictionary(forKey: ProgressSync.key(entry)))
    }

    func testStreamExportRoundTripAndLegacyJSONAndCompressedDecoding() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let model = try ReadiumUnit4Support.model(self, disk)
        let url = try await model.makeLibraryExportFile(format: .stream)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let raw = try Data(contentsOf: url)
        XCTAssertTrue(raw.starts(with: ICloudBackupStore.streamMagic))
        let decoded = try ICloudBackupStore.decodeArchive(contentsOf: url).validated(owner: model.owner)
        XCTAssertEqual(decoded.books.map { $0.packet.book.id }, [book.id])
        XCTAssertEqual(decoded.books.first?.epubAttachment?.sha256, book.epubSource?.sha256)
        // 旧版单文件 JSON 与整包 LZFSE 均可继续读取。
        let legacy = ICloudArchive(owner: "legacy", books: [.init(packet: .init(book: book, progress: .init()), bookmarks: [])])
        let json = try Integrity.encoder().encode(legacy)
        XCTAssertEqual(try ICloudBackupStore.decodeArchive(json, url: disk.root.appendingPathComponent("old.json")).books.count, 1)
        let compressed = try (json as NSData).compressed(using: .lzfse) as Data
        XCTAssertEqual(try ICloudBackupStore.decodeArchive(compressed, url: disk.root.appendingPathComponent("old.tybackup")).books.count, 1)
        // 截断的分书记录必须失败，不得当作少书的成功备份。
        let truncated = raw.prefix(raw.count - 1)
        XCTAssertThrowsError(try ICloudBackupStore.decodeArchive(truncated, url: url))
    }

    func testHiddenBookExcludedWithoutScopeAndIncludedOnlyForExplicitAuthorizedScope() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let model = try ReadiumUnit4Support.model(self, disk)
        model.setHidden([book.id], true)
        let temp = FileManager.default.temporaryDirectory
        func exports() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: temp.path).filter { $0.hasPrefix("TingyeLibrary-") }
        }
        let before = try exports()
        do { _ = try await model.makeLibraryExportFile(includeHidden: false, format: .stream); XCTFail("普通范围不应静默带出隐藏书") }
        catch { XCTAssertTrue(error.localizedDescription.contains("所选范围")) }
        XCTAssertEqual(try exports(), before, "失败或取消不得遗留含隐藏书的临时文件")
        let url = try await model.makeLibraryExportFile(includeHidden: true, format: .stream)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let archive = try ICloudBackupStore.decodeArchive(contentsOf: url)
        XCTAssertEqual(archive.books.count, 1); XCTAssertEqual(archive.books.first?.hidden, true)
    }

    func testKeepNewestRestorePolicyAppliesNewerCloudImmediately() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let store = MemoryKeyValueStore(), (sync, defaults, suite) = try syncSuite(store)
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(disk: disk, progressSync: sync)
        addTeardownBlock { @MainActor in
            _ = try await model.beginLibraryRestore(); try await model.publicationStore().clearCache()
        }
        let entry = try XCTUnwrap(model.entries.first { $0.id == book.id })
        store.values[ProgressSync.key(entry)] = ["c": 0, "p": 5, "t": 900.0]
        let attachment = try XCTUnwrap(disk.backupAttachment(for: book))
        let archive = ICloudArchive(owner: "backup", books: [.init(packet: .init(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 42)), bookmarks: [], epubAttachment: attachment)])
        model.restoreICloud(archive, progressPolicy: .keepNewest)
        try await waitUntil(timeout: 60) { model.icloud?.stage == .done }
        XCTAssertEqual(model.entries.first?.progress.position, 5)
        XCTAssertFalse(sync.restoreProtectedIDs().contains(book.id))
    }
}

extension ReadiumBackupSourceTests {
    func testStreamPendingRestoreKeepsOnlyMetadataAndRestoresAfterOriginalFileIsRemoved() async throws {
        let disk = try ReadiumUnit4Support.disk(self), book = try commit(try await imported(), to: disk)
        let model = try ReadiumUnit4Support.model(self, disk)
        let exported = try await model.makeLibraryExportFile(format: .stream)
        model.prepareRestoreFromFile(exported)
        try await waitUntil(timeout: 60) { model.icloud?.stage == .confirming && !model.busy }
        let pending = try XCTUnwrap(model.pendingRestore)
        XCTAssertEqual(pending.bookIDs, [book.id]); XCTAssertEqual(pending.bookCount, 1); XCTAssertFalse(pending.isLegacy)
        let temporary: URL
        switch pending.content {
        case .stream(let url, let isTemporary):
            temporary = url; XCTAssertTrue(isTemporary); XCTAssertNotEqual(url, exported)
        case .legacy: XCTFail("新分书归档不得物化为 legacy 全量 books"); return
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporary.path))
        // 证明后续恢复只依赖应用持有的流式副本，而不是重新读取原导出或全量 archive。
        try FileManager.default.removeItem(at: exported)
        model.restoreICloud(pending)
        try await waitUntil(timeout: 60) { model.icloud?.stage == .done }
        XCTAssertEqual(try disk.catalog().map(\.id), [book.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporary.path), "完成后应清理待确认流式副本")
        XCTAssertNil(model.pendingRestore)
    }
}

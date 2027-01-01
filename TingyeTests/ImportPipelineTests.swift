import XCTest
import PDFKit
import UIKit
@testable import Tingye

private final class ImportPipelinePause: @unchecked Sendable {
    let reached: XCTestExpectation
    private let resume = DispatchSemaphore(value: 0)

    init(_ reached: XCTestExpectation) { self.reached = reached }

    func wait() throws {
        reached.fulfill()
        guard resume.wait(timeout: .now() + 10) == .success else {
            throw ReaderError.message("Timed out waiting to resume staged write")
        }
    }

    func release() { resume.signal() }
}

@MainActor
final class ImportPipelineTests: XCTestCase {
    func testSingleSelectionImportsTXTAndPersistsBook() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = try LibraryDisk(owner: "import-test", base: root)
        let suite = "ImportPipelineTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let sync = ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false })
        let model = AppModel(disk: disk, progressSync: sync)

        let url = root.appendingPathComponent("听页导入回归.txt")
        let sample = "从系统文件选择器导入成功。第二句。"
        try Data(sample.utf8).write(to: url, options: .atomic)

        model.requestFileImport()
        model.presentRequestedFileImport()
        XCTAssertFalse(try XCTUnwrap(model.fileImportPicker).multiple)
        // 模型管理安全作用域和协调副本，测试只提交原始 URL 并保留文件直到导入结束。
        model.completeFileImportSelection([url])
        XCTAssertNil(model.fileImportPicker)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        while model.busy && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertFalse(model.busy, "单选导入应在限时内完成")
        XCTAssertNil(model.message)
        XCTAssertEqual(model.notice?.importResults, true, "完成导入后应提供逐项结果入口")
        let report = try XCTUnwrap(model.importReport)
        XCTAssertTrue(report.finished)
        XCTAssertEqual(report.items.map(\.name), [url.lastPathComponent])
        let item = try XCTUnwrap(report.items.first)
        guard case .imported(let bookID) = item.state else {
            return XCTFail("\(item.name) 应已加入书库，实际状态为 \(item.state)")
        }

        let title = url.deletingPathExtension().lastPathComponent
        XCTAssertEqual(model.entries.first(where: { $0.id == bookID })?.title, title)
        XCTAssertEqual(try disk.catalog().first(where: { $0.id == bookID })?.title, title)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try disk.file(bookID).path))
        let saved = try disk.read(bookID)
        XCTAssertEqual(saved.title, title)
        XCTAssertEqual(saved.chapters.map(\.text).joined(separator: "\n"), sample)
    }

    func testCancellingDuringAddKeepsCommittedBookAndDiscardsStagedBook() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = try LibraryDisk(owner: "cancel-import", base: root)
        let suite = "ImportPipelineTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let sync = ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false })
        let pause = ImportPipelinePause(expectation(description: "Second book staged before commit"))
        defer { pause.release() }
        let model = AppModel(disk: disk, progressSync: sync, prepareImportPublication: { disk, book, source in
            let prepared = try disk.prepareImport(book, source: source)
            if book.id == "second" { try pause.wait() }
            return prepared
        })
        let urls = try ["first", "second", "third"].map { id in
            let book = Book(id: id, title: id, format: "TXT", chapters: [Chapter(title: "正文", text: "第一句。")])
            let url = root.appendingPathComponent(id + ".json")
            try Integrity.encoder().encode(book).write(to: url)
            return url
        }
        let operation = Task { try await model.importFiles(urls) }
        await fulfillment(of: [pause.reached], timeout: 5)
        XCTAssertEqual(model.entries.map(\.id), ["first"])
        model.cancelImport()
        pause.release()
        do {
            try await operation.value
            XCTFail("Cancelled import returned normally")
        } catch is CancellationError {}

        XCTAssertEqual(model.importReport?.items.map(\.state), [.imported("first"), .failed("导入已取消"), .failed("导入已取消")])
        XCTAssertEqual(model.entries.map(\.id), ["first"])
        XCTAssertEqual(try disk.catalog().map(\.id), ["first"])
        XCTAssertEqual(try disk.read("first").id, "first")
        XCTAssertFalse(FileManager.default.fileExists(atPath: try disk.file("second").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: try disk.file("third").path))
        let staging = disk.root.appendingPathComponent(".PublicationTransactions")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: staging.path), [])
    }

    func testCancellingImportStopsActiveParserFromButtonOrCaller() async throws {
        for cancelFromButton in [true, false] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let disk = try LibraryDisk(owner: "cancel-parser", base: root)
            let started = expectation(description: "Parser reached cancellable work")
            let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), account: { false }),
                                 readImportBook: { _ in
                started.fulfill()
                try await Task.sleep(for: .seconds(5))
                let book = Book(title: "不应保存", format: "TXT", chapters: [.init(title: "正文", text: "正文。")])
                return BookImporter.Imported(book: book)
            })
            let operation = Task { try await model.importFiles([root.appendingPathComponent("sample.txt")]) }
            await fulfillment(of: [started], timeout: 5)
            let clock = ContinuousClock()
            let start = clock.now
            if cancelFromButton { model.cancelImport() } else { operation.cancel() }
            do {
                try await operation.value
                XCTFail("Cancelled import returned normally")
            } catch is CancellationError {}
            XCTAssertLessThan(clock.now - start, .seconds(2), "Cancellation should interrupt the parser's five-second wait")
            XCTAssertEqual(model.importReport?.items.map(\.state), [.failed("导入已取消")])
            XCTAssertTrue(try disk.catalog().isEmpty)
        }
    }
}

// MARK: - TY-25/26/28 收尾回归：云语音重试策略、坏缓存淘汰顺序、调速发布

extension ImportPipelineTests {
    /// 模拟 503→成功与 401：前者有限重试后恢复，后者不重试；计费不确定的网关错误不盲目重试。
    @MainActor func testCloudSpeechSynthesisRetryRecovers503ButNot401() async throws {
        let ok = CloudSpeech.Result(audio: Data([0x52, 0x49, 0x46, 0x46]), words: [])
        var calls503 = 0
        let recovered = try await CloudSpeech.withSynthesisRetry {
            calls503 += 1
            if calls503 == 1 { throw CloudSpeech.failure(503) }
            return ok
        }
        XCTAssertEqual(calls503, 2)
        XCTAssertEqual(recovered.audio, ok.audio)

        var calls401 = 0
        do {
            _ = try await CloudSpeech.withSynthesisRetry {
                calls401 += 1
                throw CloudSpeech.failure(401)
            }
            XCTFail("401 不应重试，应直接抛出")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 401)
        }
        XCTAssertEqual(calls401, 1)

        // 无 Retry-After 的 502：无法判断是否已计费，不重试。
        var calls502 = 0
        do {
            _ = try await CloudSpeech.withSynthesisRetry {
                calls502 += 1
                throw CloudSpeech.failure(502)
            }
            XCTFail("无重试指示的 502 不应重试")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 502)
        }
        XCTAssertEqual(calls502, 1)

        // 限流最多重试两次，随后抛出保留状态码的错误。
        var calls429 = 0
        do {
            _ = try await CloudSpeech.withSynthesisRetry {
                calls429 += 1
                throw APIError(status: 429, code: "TTS_RATE_LIMIT", retryAfter: 0.05, message: "请求过快")
            }
            XCTFail("持续限流应在有限重试后抛出")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 429)
        }
        XCTAssertEqual(calls429, 3)

        XCTAssertEqual(CloudSpeech.failure(503).status, 503)
        XCTAssertEqual(CloudSpeech.failure(401).status, 401)
        XCTAssertGreaterThanOrEqual(CloudSpeech.failure(429).retryAfter, 2)
    }

    /// 坏缓存淘汰与写入在同一串行队列按序执行：淘汰不会误删新写入，写入也不会复活已淘汰的坏条目。
    @MainActor func testCloudSpeechCacheEvictionOrdering() async throws {
        let key = "import-pipeline-evict-" + UUID().uuidString
        let neighbor = key + "-neighbor"
        let result = CloudSpeech.Result(audio: Data([0x52, 0x49, 0x46, 0x46, 0x01]), words: [.init(text: "甲", start: 0, end: 0.5)])
        defer {
            CloudSpeech.removeCachedResult(forKey: key)
            CloudSpeech.removeCachedResult(forKey: neighbor)
            _ = CloudSpeech.cachedResult(forKey: key) // 同步读排空队列，确保清理完成
        }
        CloudSpeech.enqueueCacheWrite(result, forKey: key)
        let stored = try XCTUnwrap(CloudSpeech.cachedResult(forKey: key))
        XCTAssertEqual(stored.audio, result.audio)
        XCTAssertEqual(stored.words.count, 1)

        // 先写后淘汰：重试读取不能再命中坏条目。
        CloudSpeech.removeCachedResult(forKey: key)
        XCTAssertNil(CloudSpeech.cachedResult(forKey: key))

        // 淘汰后再写：新结果不会被先前的淘汰误删。
        CloudSpeech.enqueueCacheWrite(result, forKey: key)
        XCTAssertNotNil(CloudSpeech.cachedResult(forKey: key))

        // 只淘汰坏条目本身，相邻键不受影响（不需要清整库缓存）。
        CloudSpeech.enqueueCacheWrite(result, forKey: neighbor)
        _ = CloudSpeech.cachedResult(forKey: neighbor)
        CloudSpeech.removeCachedResult(forKey: key)
        XCTAssertNil(CloudSpeech.cachedResult(forKey: key))
        XCTAssertNotNil(CloudSpeech.cachedResult(forKey: neighbor))
    }

    /// 倍率是可观察状态：云调速立即更新发布值并钳制；暂停后跟读时钟必须停止。
    @MainActor func testSpeechPlayerRatePublishedAndClockStoppedOnPause() throws {
        let defaults = UserDefaults.standard
        let savedProvider = defaults.object(forKey: "voice.provider")
        let savedRate = defaults.object(forKey: "voice.rate")
        defaults.set("glm", forKey: "voice.provider")
        defaults.set(1.0, forKey: "voice.rate")
        defer {
            defaults.set(savedProvider, forKey: "voice.provider")
            defaults.set(savedRate, forKey: "voice.rate")
        }
        let player = SpeechPlayer()
        defer { player.stop() }
        XCTAssertEqual(player.rate, 1.0, accuracy: 0.001)
        player.changeRate(1.25)
        XCTAssertEqual(player.rate, 1.25, accuracy: 0.001, "云调速应立即更新发布的倍率")
        XCTAssertEqual(defaults.double(forKey: "voice.rate"), 1.25, accuracy: 0.001)
        player.changeRate(9)
        XCTAssertEqual(player.rate, 2.0, accuracy: 0.001)
        player.changeRate(0.1)
        XCTAssertEqual(player.rate, 0.5, accuracy: 0.001)
        player.pause()
        XCTAssertFalse(player.followClockActive, "暂停后应取消跟读时钟")
    }
}


// MARK: - 目录写入协调（TY-48）
@MainActor
final class CatalogWriteCoordinatorTests: XCTestCase {
    func testCatalogWritesOwnDebounceCommitAndFailureState() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "catalog-writer", base: base)
        let book = Book(title: "目录", format: "TXT", chapters: [Chapter(title: "一", text: "正文")])
        let rows = [ShelfEntry(book: book)]
        final class WriteCount: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            var value: Int { lock.withLock { count } }
            func increment() { lock.withLock { count += 1 } }
        }
        let writes = WriteCount()
        var errors: [String] = []
        func coordinator(publish: @escaping @Sendable (LibraryDisk, PreparedCatalogWrite) throws -> Void) -> CatalogWriteCoordinator {
            CatalogWriteCoordinator(snapshot: { rows }, disk: { disk }, publish: publish, onFailure: { errors.append($0.localizedDescription) })
        }
        let writer = coordinator { disk, prepared in writes.increment(); try disk.publishCatalog(prepared) }
        try writer.commit()
        XCTAssertEqual(writes.value, 0, "没有变更时不应写目录")
        writer.schedule()
        writer.schedule()
        try writer.commit()
        try writer.commit()
        XCTAssertEqual(writes.value, 1, "同一次提交不得重复写盘")
        XCTAssertFalse(writer.isDirty)
        XCTAssertEqual(try disk.catalog().map(\.id), [book.id])

        await writer.schedule(after: .zero).value
        XCTAssertEqual(writes.value, 2, "普通防抖写盘完成后只提交一次")
        XCTAssertFalse(writer.isDirty)

        let failing = coordinator { _, _ in throw ReaderError.message("磁盘已满") }
        try failing.commit()
        await failing.schedule(after: .zero).value
        XCTAssertEqual(errors.last, "磁盘已满")
        XCTAssertTrue(failing.isDirty, "写盘失败不能假装已保存")
    }

    func testOlderPreparedSnapshotCannotOverwriteImportTransactionOrFlush() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let chapters = [Chapter(title: "正文", text: "第一句。")]
        let old = Book(id: "old", title: "旧", format: "TXT", chapters: chapters)
        let fresh = Book(id: "fresh", title: "新", format: "TXT", chapters: chapters)
        for importing in [true, false] {
            let disk = try LibraryDisk(owner: importing ? "transaction" : "flush", base: base)
            var rows = [ShelfEntry(book: old)]
            try disk.write(old)
            try disk.saveCatalog(rows)
            let pause = ImportPipelinePause(expectation(description: "Old catalog encoded before newer \(disk.root.lastPathComponent)"))
            defer { pause.release() }
            let writer = CatalogWriteCoordinator(snapshot: { rows }, disk: { disk }, prepare: { rows in
                let prepared = try LibraryDisk.prepareCatalog(rows)
                if rows.first?.id == old.id { try pause.wait() }
                return prepared
            }, publish: { disk, prepared in
                // Inspect disk before returning to the coordinator, so a later repair cannot hide a stale write.
                try disk.publishCatalog(prepared)
                XCTAssertEqual(try disk.catalog().map(\.id), [fresh.id])
            }, onFailure: { XCTFail($0.localizedDescription) })
            let pending = writer.schedule(after: .zero)
            await fulfillment(of: [pause.reached], timeout: 5)
            rows = [ShelfEntry(book: fresh)]
            if importing {
                let prepared = try disk.prepareImport(fresh, source: nil)
                try writer.transaction { try disk.commitImport(prepared, catalog: rows) }
            } else {
                try writer.commit()
            }
            XCTAssertEqual(try disk.catalog().map(\.id), [fresh.id])
            pause.release()
            await pending.value
            XCTAssertEqual(try disk.catalog().map(\.id), [fresh.id])
            let mirror = disk.root.appendingPathComponent("catalog.last-good.json")
            XCTAssertEqual(try JSONDecoder().decode([ShelfEntry].self, from: Data(contentsOf: mirror)).map(\.id), [fresh.id])
            XCTAssertFalse(writer.isDirty)
        }
    }
}


// MARK: - TY-33 原件外置、旧库迁移与备份兼容

extension ImportPipelineTests {
    func testMisfiledLegacyPDFCannotOverwriteAnotherBookDuringRead() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "misfiled", base: base)
        let chapters = [Chapter(title: "第一章", text: "正文")]
        let original = Book(id: "original", title: "原书", format: "TXT", chapters: chapters)
        try disk.write(original)
        let originalURL = try disk.file(original.id)
        let before = try Data(contentsOf: originalURL)
        let misplaced = Book(id: original.id, title: "错放的 PDF", format: "PDF", chapters: chapters,
                             extras: ["pdf": .string(Data("%PDF-1.4".utf8).base64EncodedString())])
        let misplacedURL = try disk.file("other")
        let encoded = try Integrity.encoder().encode(misplaced)
        try encoded.write(to: misplacedURL)

        XCTAssertThrowsError(try disk.read("other"))
        XCTAssertEqual(try Data(contentsOf: originalURL), before)
        XCTAssertEqual(try Data(contentsOf: misplacedURL), encoded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try disk.publicationDirectory(original.id).path))
    }

    func testOriginalPDFAndComicFilesSurviveReadWriteAndBackupWithoutBase64JSON() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "originals", base: base)
        let pdfBytes = Data([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x34, 0x0a])
        let legacyPDF = Book(id: "pdf-original", title: "PDF", format: "PDF", chapters: [Chapter(title: "第 1 页", text: "正文")], extras: ["pdf": .string(pdfBytes.base64EncodedString())])
        // 模拟上一版已经落盘的整书 JSON；首次打开自动迁移，而不是要求用户重导。
        try Integrity.encoder().encode(legacyPDF).write(to: disk.file(legacyPDF.id), options: .atomic)
        let readerPDF = try disk.readForReader(legacyPDF.id)
        XCTAssertNotNil(readerPDF.readerAssets?.pdf)
        XCTAssertNil(readerPDF.pdf)
        var openedPDF = try disk.read(legacyPDF.id)
        XCTAssertEqual(openedPDF.pdf, pdfBytes, "旧版本备份仍需要完整 PDF 数据")
        var changedPDF = legacyPDF; changedPDF.fields["pdf"] = .string(Data("replacement".utf8).base64EncodedString())
        XCTAssertNotEqual(try LocatorBridge.logicalRevision(for: openedPDF), try LocatorBridge.logicalRevision(for: changedPDF), "换源 revision 必须跟随原件内容，而非相对路径占位符")
        var storedPDF = try JSONDecoder().decode(Book.self, from: Data(contentsOf: disk.file(legacyPDF.id)))
        XCTAssertNotNil(storedPDF.fields["originalFiles"])
        XCTAssertEqual(storedPDF.fields["pdf"]?.string, "tingye-file:original.pdf")
        XCTAssertEqual(try Data(contentsOf: disk.publicationDirectory(legacyPDF.id).appendingPathComponent("original.pdf")), pdfBytes)
        XCTAssertFalse(String(decoding: try Data(contentsOf: disk.file(legacyPDF.id)), as: UTF8.self).contains(pdfBytes.base64EncodedString()))
        XCTAssertFalse(String(decoding: try Data(contentsOf: disk.file(legacyPDF.id)), as: UTF8.self).contains(base.path))
        // 普通阅读状态写回不能把兼容水合的 Base64 再塞回 JSON，也不能丢原件。
        openedPDF.fields["nativeReadChapters"] = .array([.number(0)])
        try disk.write(openedPDF)
        storedPDF = try JSONDecoder().decode(Book.self, from: Data(contentsOf: disk.file(legacyPDF.id)))
        XCTAssertEqual(storedPDF.fields["pdf"]?.string, "tingye-file:original.pdf")
        XCTAssertEqual(try disk.read(legacyPDF.id).pdf, pdfBytes)
        // 新备份仍携带完整 Book，恢复入口不依赖原设备绝对路径；入库后再次外置。
        let packetURL = base.appendingPathComponent("pdf-backup.json")
        try Integrity.encoder().encode(BackupPacket(book: try disk.read(legacyPDF.id), progress: .init())).write(to: packetURL, options: .atomic)
        let restored = try await BookImporter.read(packetURL)
        let restoredDisk = try LibraryDisk(owner: "restored", base: base)
        try restoredDisk.commitImport(restoredDisk.prepareImport(restored.book, source: restored.source))
        XCTAssertEqual(try restoredDisk.read(legacyPDF.id).pdf, pdfBytes)
        XCTAssertEqual(try JSONDecoder().decode(Book.self, from: Data(contentsOf: restoredDisk.file(legacyPDF.id))).fields["pdf"]?.string, "tingye-file:original.pdf")

        let page0 = Data([0x89, 0x50, 0x4e, 0x47, 0x01]), page1 = Data([0xff, 0xd8, 0xff, 0x02])
        let resources: [String: JSONValue] = ["p0": .string("data:image/png;base64," + page0.base64EncodedString()), "p1": .string("data:image/jpeg;base64," + page1.base64EncodedString())]
        let chapters = [0, 1].map { Chapter(title: "第 \($0 + 1) 页", text: "", extras: ["nativeImages": .array([.string("tingye-resource:p\($0)")])]) }
        let comic = Book(id: "comic-original", title: "漫画", format: "CBZ", chapters: chapters, extras: ["resources": .object(resources), "cover": .string("tingye-resource:p0"), "comic": .bool(true)])
        try disk.commitImport(disk.prepareImport(comic, source: nil))
        let storedComic = try JSONDecoder().decode(Book.self, from: Data(contentsOf: disk.file(comic.id)))
        XCTAssertEqual(storedComic.resourceMap["p0"]?.string, "tingye-file:p0")
        XCTAssertNotNil(storedComic.fields["originalFiles"])
        XCTAssertEqual(try Data(contentsOf: disk.publicationDirectory(comic.id).appendingPathComponent("pages/p0.png")), page0)
        XCTAssertEqual(try Data(contentsOf: disk.publicationDirectory(comic.id).appendingPathComponent("pages/p1.jpg")), page1)
        let openedComic = try disk.read(comic.id)
        XCTAssertEqual(openedComic.resourceData("tingye-resource:p0"), page0)
        XCTAssertEqual(openedComic.resourceData("tingye-resource:p1"), page1)
        XCTAssertEqual(openedComic.coverData, page0, "封面索引与 ComicReaderView 无需改接口")
    }

    func testOpeningCachedPDFUsesOriginalURLAndReaderExportStillIncludesPDFBytes() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "file-reader", base: base)
        let suite = "ImportPipelineTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        let bytes = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 100, height: 100)).pdfData { $0.beginPage() }
        let book = Book(id: "cached-pdf", title: "PDF", format: "PDF", chapters: [.init(title: "第 1 页", text: "")],
                        extras: ["pdf": .string(bytes.base64EncodedString())])
        try await model.add(book)
        model.open(try XCTUnwrap(model.entries.first(where: { $0.id == book.id })))
        let clock = ContinuousClock(), deadline = ContinuousClock().now + .seconds(5)
        while model.selectedBook == nil && model.message == nil && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let opened = try XCTUnwrap(model.selectedBook)
        let source = try XCTUnwrap(opened.readerAssets?.pdf)
        XCTAssertEqual(source.url, try disk.publicationDirectory(book.id).appendingPathComponent("original.pdf"))
        XCTAssertNil(opened.pdf)
        XCTAssertEqual(ReaderDocument(book: opened).pdf?.pageCount, 1)

        let exported = ExportedBook(url: try ReaderBookExport.write(book: opened, progress: .init(), disk: disk))
        defer { exported.removeTemporaryFile() }
        let packet = try JSONDecoder().decode(BackupPacket.self, from: Data(contentsOf: exported.url))
        XCTAssertEqual(packet.book.pdf, bytes)
        XCTAssertNil(packet.book.readerAssets)

        try Data("corrupt".utf8).write(to: source.url, options: .atomic)
        XCTAssertThrowsError(try disk.readForReader(book.id))
        XCTAssertThrowsError(try disk.read(book.id))
    }
}

// MARK: - TY-32/36 后台分享与 WiFi 幂等、取消回归

extension ImportPipelineTests {
    func testWiFiRetryNeverRestartsActiveOrCompletedJob() {
        var store = WiFiTransferJobStore()
        let id = UUID().uuidString
        guard case .started = store.begin(id: id, name: "大书.epub") else { return XCTFail("首次上传应开始") }
        store.update(id: id, phase: .parsing)
        guard case .existing(let parsing) = store.begin(id: id, name: "大书.epub") else {
            return XCTFail("解析中重试必须查询原任务，不得再次导入")
        }
        XCTAssertEqual(parsing.phase, .parsing)
        store.update(id: id, phase: .saving)
        guard case .existing(let saving) = store.begin(id: id, name: "大书.epub") else {
            return XCTFail("入库中重试必须返回原任务")
        }
        XCTAssertEqual(saving.phase, .saving)
        store.finish(id: id, message: "✓ 大书.epub", succeeded: true)
        guard case .existing(let completed) = store.begin(id: id, name: "大书.epub") else {
            return XCTFail("完成后重试应返回成功结果")
        }
        XCTAssertEqual(completed.phase, .completed)
        XCTAssertEqual(completed.message, "✓ 大书.epub")
    }

    func testWiFiCancellationFinishesConnectionAndThenAllowsRetry() {
        var store = WiFiTransferJobStore()
        let id = UUID().uuidString
        _ = store.begin(id: id, name: "慢书.txt")
        store.cancel(id: id)
        XCTAssertEqual(store.jobs[id]?.phase, .cancelling)
        store.disconnected(id: id)
        XCTAssertEqual(store.jobs[id]?.phase, .cancelled)
        guard case .started = store.begin(id: id, name: "慢书.txt") else { return XCTFail("取消完成后应允许手动重试") }
        store.update(id: id, phase: .parsing)
        store.cancel(id: id)
        store.disconnected(id: id)
        XCTAssertEqual(store.jobs[id]?.phase, .cancelling, "解析中断线必须等旧导入收尾，不能提前允许重试")
        XCTAssertTrue(store.jobs[id]?.importing == true)
        guard case .existing = store.begin(id: id, name: "慢书.txt") else { return XCTFail("旧导入收尾前不得开始同 ID 新任务") }
        store.finish(id: id, message: "✗ 导入已取消", succeeded: false)
        XCTAssertEqual(store.jobs[id]?.phase, .cancelled)
        store.update(id: id, phase: .saving)
        XCTAssertEqual(store.jobs[id]?.phase, .cancelled, "取消后的迟到阶段不能复活任务")
    }

    func testWiFiStatusAndCancelRoutesStayBehindSameToken() {
        let token = "abc234"
        XCTAssertEqual(TransferRoute.resolve("/\(token)/status?id=task", token: token), .status)
        XCTAssertEqual(TransferRoute.resolve("/\(token)/cancel", token: token), .cancel)
        XCTAssertEqual(TransferRoute.resolve("/wrong/status?id=task", token: token), .forbidden)
        XCTAssertEqual(TransferRoute.resolve("/status", token: token), .forbidden)
        XCTAssertEqual(TransferRoute.resolve("/\(token)/upload", token: token), .upload)
    }

    func testReaderBookExportRunsInDetachedTaskAndUsesTemporaryCleanup() async throws {
        let book = Book(id: "reader-export", title: "后台导出", format: "TXT",
                        chapters: [.init(title: "第一章", text: "正文")])
        let progress = ReadingProgress(chapter: 0, position: 1, updatedAt: 42)
        let url = try await Task.detached(priority: .userInitiated) {
            try ReaderBookExport.write(book: book, progress: progress, disk: nil)
        }.value
        let exported = ExportedBook(url: url)
        defer { exported.removeTemporaryFile() }
        let packet = try JSONDecoder().decode(BackupPacket.self, from: Data(contentsOf: url))
        XCTAssertEqual(packet.book, book)
        XCTAssertEqual(packet.progress, progress)
        XCTAssertNil(packet.epubAttachment)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        exported.removeTemporaryFile()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}

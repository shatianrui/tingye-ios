import XCTest
@testable import Tingye

/// FTS5 trigram 全文索引：中文子串匹配、增量同步、短查询回退。
final class FullTextSearchTests: XCTestCase {
    private func makeIndex() throws -> FullTextIndex {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tingye-fts-\(UUID().uuidString)/index.sqlite")
        return try FullTextIndex(url: url)
    }

    private func book(_ id: String, _ title: String, _ text: String) -> Book {
        Book(id: id, title: title, format: "TXT", chapters: [Chapter(title: "第一章", text: text)])
    }

    func testChineseSubstringMatch() throws {
        let index = try makeIndex()
        try index.sync(books: [
            book("a", "湖畔随笔", "清晨，湖面还没有醒来。让光缓缓移过纸面。"),
            book("b", "山间笔记", "雨落在青石板上，听叶的声音很轻。"),
        ])
        let hits = try index.search("听叶")
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.bookID, "b")
        XCTAssertTrue(hits.first?.snippet.contains("听叶") ?? false)
        XCTAssertEqual(try index.search("湖面").first?.bookID, "a")
        XCTAssertTrue(try index.search("不存在的词").isEmpty)
    }

    func testSingleCharacterQuery() throws {
        let index = try makeIndex()
        try index.sync(books: [book("a", "书", "叶落归根。")])
        XCTAssertEqual(try index.search("叶").count, 1)
    }

    func testShortQueryTreatsWildcardsLiterallyAndCentersSnippetOnMatch() throws {
        let index = try makeIndex()
        try index.sync(books: [
            book("a", "折扣", "优惠 5%"),
            book("b", "变量", "a_b"),
            book("c", "正文", String(repeating: "正", count: 60) + "iOS"),
        ])
        XCTAssertEqual(try index.search("%").map(\.bookID), ["a"])
        XCTAssertEqual(try index.search("_b").map(\.bookID), ["b"])
        let hit = try XCTUnwrap(index.search("io").first)
        XCTAssertEqual(hit.bookID, "c")
        XCTAssertTrue(hit.snippet.contains("iOS"))
    }

    func testSyncDetectsTextMovedFromBodyToChapterTitle() throws {
        let index = try makeIndex()
        let original = book("a", "书", "春日游湖面微风。")
        try index.sync(books: [original])
        XCTAssertEqual(try index.search("春日游").count, 1)

        let revised = Book(id: "a", title: "书", format: "TXT", chapters: [
            Chapter(title: "第一章春日游", text: "湖面微风。"),
        ])
        try index.sync(books: [revised])
        XCTAssertTrue(try index.search("春日游").isEmpty)
        XCTAssertEqual(try index.search("湖面微风").first?.chapterTitle, "第一章春日游")
    }

    @MainActor func testRequestRejectsLockedRemoteAndStaleResults() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "fts-test", base: base)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), account: { false }))
        let url = base.appendingPathComponent("index.sqlite")
        let visible = book("visible", "公开", "相同关键词")
        let secret = book("secret", "隐藏", "相同关键词")
        let remote = book("remote", "非本地", "相同关键词")
        for item in [visible, secret, remote] { try disk.write(item) }
        var hidden = ShelfEntry(book: secret)
        hidden.hidden = true
        var cloud = ShelfEntry(book: remote)
        cloud.local = false
        model.entries = [ShelfEntry(book: visible), hidden, cloud]
        model.hiddenUnlocked = true
        let unlocked = try XCTUnwrap(FullTextRequest(model: model, query: "关键词"))
        XCTAssertEqual(unlocked.ids, [visible.id, secret.id])
        XCTAssertEqual(try unlocked.search(disk: disk, indexURL: url).count, 2)

        model.relockHiddenBooks()
        let locked = try XCTUnwrap(FullTextRequest(model: model, query: "关键词"))
        XCTAssertNotEqual(unlocked, locked)
        XCTAssertEqual(locked.ids, [visible.id])
        XCTAssertEqual(try locked.search(disk: disk, indexURL: url).map(\.bookID), [visible.id])
        XCTAssertEqual(try FullTextIndex(url: url).search("关键词").map(\.bookID), [visible.id])
        XCTAssertNotEqual(locked, FullTextRequest(model: model, query: "其他词"))
        XCTAssertNil(FullTextRequest(model: model, query: " \n"))
        model.entries.removeFirst()
        XCTAssertNotEqual(locked, FullTextRequest(model: model, query: "关键词"))
        model.restoringLibrary = true
        XCTAssertNil(FullTextRequest(model: model, query: "关键词"))
    }

    @MainActor func testSelectionTargetsTheFirstMatchingSentenceAndRechecksAccessBeforeOpening() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "fts-selection", base: base)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), account: { false }))
        let book = Book(id: "target", title: "正文搜索", format: "TXT", chapters: [
            .init(title: "第一章", text: "不是目标。"),
            .init(title: "第二章", text: "前句😀。这里有 Needle。下一处 needle。"),
        ])
        try disk.write(book)
        var row = ShelfEntry(book: book)
        row.hidden = true
        model.entries = [row]
        model.hiddenUnlocked = true
        let request = try XCTUnwrap(FullTextRequest(model: model, query: "needle"))
        let hit = try XCTUnwrap(request.search(disk: disk, indexURL: base.appendingPathComponent("index.sqlite")).first)
        let selection = try await request.selection(for: hit, in: model)
        XCTAssertEqual(selection.target.chapter, 1)
        XCTAssertEqual(selection.target.position, 1)
        XCTAssertEqual(selection.target.anchor?.quote, "这里有 Needle。")

        model.relockHiddenBooks()
        selection.open(in: model)
        XCTAssertNil(model.readerJump)
        XCTAssertNotNil(model.notice)
        do {
            _ = try await request.selection(for: hit, in: model)
            XCTFail("Locked search result can still resolve a reader target")
        } catch is ReaderError {}
    }

    func testDiskSyncDropsStalePagesWhenBookFileHasWrongID() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "fts-test", base: base)
        let index = try FullTextIndex(url: base.appendingPathComponent("index.sqlite"))
        try disk.write(book("a", "公开", "原有正文"))
        try index.sync(ids: ["a"], disk: disk)
        XCTAssertEqual(try index.search("正文").count, 1)
        try JSONEncoder().encode(book("b", "隐藏", "私密正文")).write(to: disk.file("a"), options: .atomic)
        try index.sync(ids: ["a"], disk: disk)
        XCTAssertTrue(try index.search("正文").isEmpty)
    }

    func testDiskSyncRefreshesChangedBookAndKeepsUnchangedBooks() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "fts-refresh", base: base)
        let index = try FullTextIndex(url: base.appendingPathComponent("index.sqlite"))
        try disk.write(book("a", "甲", "旧版正文"))
        try disk.write(book("b", "乙", "保留正文"))
        try index.sync(ids: ["a", "b"], disk: disk)
        try disk.write(book("a", "甲", "新版正文"))
        XCTAssertEqual(try index.sync(ids: ["a", "b"], disk: disk), Set(["a", "b"]))
        XCTAssertTrue(try index.search("旧版").isEmpty)
        XCTAssertEqual(try index.search("新版").map(\.bookID), ["a"])
        XCTAssertEqual(try index.search("保留").map(\.bookID), ["b"])
    }

    func testIncrementalSyncAndRemoval() throws {
        let index = try makeIndex()
        let a = book("a", "初版", "旧内容甲。")
        try index.sync(books: [a])
        XCTAssertEqual(try index.search("旧内容").count, 1)
        let a2 = book("a", "修订", "新内容乙。")
        try index.sync(books: [a2])
        XCTAssertTrue(try index.search("旧内容").isEmpty)
        XCTAssertEqual(try index.search("新内容").count, 1)
        try index.sync(books: [])
        XCTAssertTrue(try index.search("新内容").isEmpty)
    }
}

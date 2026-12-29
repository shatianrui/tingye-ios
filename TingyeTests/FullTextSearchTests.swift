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

    func testShortQueryFallsBackToLike() throws {
        let index = try makeIndex()
        try index.sync(books: [book("a", "书", "叶落归根。")])
        XCTAssertEqual(try index.search("叶").count, 1)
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

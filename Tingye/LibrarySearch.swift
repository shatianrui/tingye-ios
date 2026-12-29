import Foundation
import SQLite3
import CryptoKit
import SwiftUI

/// 书库全文搜索：系统 SQLite3 FTS5（trigram 分词，中文子串可匹配），零新增依赖。
/// 索引存 App Support；按书签名增量同步，搜索在后台线程。
final class FullTextIndex: @unchecked Sendable {
    struct Hit: Identifiable, Sendable {
        let id = UUID()
        let bookID: String
        let bookTitle: String
        let chapterTitle: String
        let chapterIndex: Int
        let snippet: String
    }

    private var db: OpaquePointer?
    private let lock = NSLock()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func bind(_ stmt: OpaquePointer?, _ i: Int32, _ s: String) {
        sqlite3_bind_text(stmt, i, s, -1, Self.transient)
    }

    init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            throw ReaderError.message("无法打开搜索索引。")
        }
        exec("CREATE TABLE IF NOT EXISTS meta(bookID TEXT PRIMARY KEY, sig TEXT)")
        exec("CREATE VIRTUAL TABLE IF NOT EXISTS pages USING fts5(bookID UNINDEXED, title UNINDEXED, chapter UNINDEXED, body, tokenize='trigram')")
    }

    deinit { sqlite3_close(db) }

    private func exec(_ sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private static func signature(_ book: Book) -> String {
        var hasher = SHA256()
        hasher.update(data: Data(book.title.utf8))
        for ch in book.chapters {
            hasher.update(data: Data(ch.title.utf8))
            hasher.update(data: Data(ch.text.utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 增量同步：新增/变更的书重建页索引，移除的书删除。
    func sync(books: [Book]) throws {
        lock.lock(); defer { lock.unlock() }
        var known: [String: String] = [:]
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT bookID, sig FROM meta", -1, &stmt, nil)
        while sqlite3_step(stmt) == SQLITE_ROW {
            known[String(cString: sqlite3_column_text(stmt, 0))] = String(cString: sqlite3_column_text(stmt, 1))
        }
        sqlite3_finalize(stmt)
        let live = Set(books.map(\.id))
        for (id, _) in known where !live.contains(id) {
            try remove(bookID: id)
        }
        for book in books {
            let sig = Self.signature(book)
            if known[book.id] == sig { continue }
            try remove(bookID: book.id)
            sqlite3_prepare_v2(db, "INSERT INTO pages(bookID, title, chapter, body) VALUES(?,?,?,?)", -1, &stmt, nil)
            for (i, ch) in book.chapters.enumerated() where !ch.text.isEmpty {
                bind(stmt, 1, book.id)
                bind(stmt, 2, book.title)
                bind(stmt, 3, "\(i)|\(ch.title)")
                bind(stmt, 4, ch.text)
                sqlite3_step(stmt)
                sqlite3_reset(stmt)
            }
            sqlite3_finalize(stmt)
            sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO meta(bookID, sig) VALUES(?,?)", -1, &stmt, nil)
            bind(stmt, 1, book.id)
            bind(stmt, 2, sig)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    private func remove(bookID: String) throws {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "DELETE FROM pages WHERE bookID = ?", -1, &stmt, nil)
        bind(stmt, 1, bookID)
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
        sqlite3_prepare_v2(db, "DELETE FROM meta WHERE bookID = ?", -1, &stmt, nil)
        bind(stmt, 1, bookID)
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    /// trigram MATCH 需 ≥3 字符；更短的查询回退 LIKE。
    func search(_ query: String, limit: Int = 60) throws -> [Hit] {
        lock.lock(); defer { lock.unlock() }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var stmt: OpaquePointer?
        if q.count >= 3 {
            let escaped = q.replacingOccurrences(of: "\"", with: "\"\"")
            sqlite3_prepare_v2(db, """
                SELECT bookID, title, chapter, snippet(pages, 3, '【', '】', '…', 10)
                FROM pages WHERE pages MATCH ? LIMIT ?
                """, -1, &stmt, nil)
            bind(stmt, 1, "\"\(escaped)\"")
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_prepare_v2(db, """
                SELECT bookID, title, chapter, substr(body, max(1, instr(body, ?) - 12), 40)
                FROM pages WHERE body LIKE ? LIMIT ?
                """, -1, &stmt, nil)
            bind(stmt, 1, q)
            bind(stmt, 2, "%\(q)%")
            sqlite3_bind_int(stmt, 3, Int32(limit))
        }
        var hits: [Hit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let chapterRaw = String(cString: sqlite3_column_text(stmt, 2))
            let parts = chapterRaw.split(separator: "|", maxSplits: 1).map(String.init)
            hits.append(Hit(bookID: String(cString: sqlite3_column_text(stmt, 0)),
                            bookTitle: String(cString: sqlite3_column_text(stmt, 1)),
                            chapterTitle: parts.count > 1 ? parts[1] : chapterRaw,
                            chapterIndex: Int(parts.first ?? "0") ?? 0,
                            snippet: String(cString: sqlite3_column_text(stmt, 3))))
        }
        sqlite3_finalize(stmt)
        return hits
    }
}

/// 全文搜索界面（书库搜索栏入口）。结果可直达书籍详情。
struct FullTextSearchView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [FullTextIndex.Hit] = []
    @State private var busy = false
    @State private var note = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.space2) {
                ThemeIcon(symbol: Icon.search, size: 20).foregroundStyle(Theme.ink3)
                TextField("搜索所有书的正文…", text: $query)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { run() }
                    .accessibilityIdentifier("fulltext.field")
                Button("搜索") { run() }
                    .font(.subheadline.weight(.medium))
                    .disabled(busy || query.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("fulltext.go")
            }
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            if busy {
                ProgressView("正在建立/查询全文索引…").tint(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if hits.isEmpty {
                VStack(spacing: 8) {
                    Text(note.isEmpty ? "输入关键词，搜索书库全部正文。" : note)
                        .font(.subheadline).foregroundStyle(Theme.ink3)
                    Text("中文按子串匹配（FTS5 trigram），无需分词。")
                        .font(.caption2).foregroundStyle(Theme.ink3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(hits) { hit in
                    NavigationLink {
                        BookDetailView(entryID: hit.bookID)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hit.bookTitle).font(.subheadline.weight(.medium)).lineLimit(1)
                            Text(hit.chapterTitle).font(.caption).foregroundStyle(Theme.ink3).lineLimit(1)
                            Text(hit.snippet).font(.caption).foregroundStyle(Theme.ink2).lineLimit(2)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .background(Theme.bg)
        .navigationTitle("全文搜索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
    }

    private func run() {
        let q = query
        busy = true
        note = ""
        let ids = model.entries.map(\.id)
        let model = self.model
        Task.detached(priority: .userInitiated) {
            do {
                let books = ids.compactMap { try? model.book($0) }
                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("tingye", isDirectory: true)
                let index = try FullTextIndex(url: dir.appendingPathComponent("search-index.sqlite"))
                try index.sync(books: books)
                let result = try index.search(q)
                await MainActor.run {
                    hits = result
                    busy = false
                    if result.isEmpty { note = "没有匹配的正文。" }
                }
            } catch {
                await MainActor.run {
                    busy = false
                    note = "搜索失败：\(error.localizedDescription)"
                }
            }
        }
    }
}

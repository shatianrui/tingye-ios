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
        // 多个后台任务可能同时打开同一索引文件：设置 busy_timeout，
        // 写事务拿不到锁时等待而不是直接 SQLITE_BUSY 让搜索失败。
        sqlite3_busy_timeout(db, 5000)
        try exec("CREATE TABLE IF NOT EXISTS meta(bookID TEXT PRIMARY KEY, sig TEXT)")
        try exec("CREATE VIRTUAL TABLE IF NOT EXISTS pages USING fts5(bookID UNINDEXED, title UNINDEXED, chapter UNINDEXED, body, tokenize='trigram')")
    }

    deinit { sqlite3_close(db) }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw ReaderError.message("无法更新全文索引。")
        }
    }

    private func writeRow(_ stmt: OpaquePointer?) throws {
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            sqlite3_finalize(stmt)
            throw ReaderError.message("无法写入全文索引。")
        }
    }

    private static func signature(_ book: Book) -> String {
        var hasher = SHA256()
        // 把字段边界计入签名，否则把正文开头移入章名后，拼接文本相同会漏掉更新。
        func append(_ value: String) {
            let bytes = Data(value.utf8)
            hasher.update(data: Data("\(bytes.count):".utf8))
            hasher.update(data: bytes)
        }
        append(book.title)
        for ch in book.chapters {
            append(ch.title)
            append(ch.text)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 只读目录快照中的 JSON，不经 AppModel 缓存，也不触发 disk.read 的旧原件迁移或图片回填。
    @discardableResult
    func sync(ids: [String], disk: LibraryDisk) throws -> Set<String> {
        var loaded: Set<String> = []
        try update { known in
            for id in ids {
                try Task.checkCancellation()
                try autoreleasepool {
                    guard let file = try? disk.file(id), let version = Self.fileVersion(file) else { return }
                    if known[id] != version {
                        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
                              let book = try? JSONDecoder().decode(Book.self, from: data).validated(),
                              book.id == id, Self.fileVersion(file) == version else { return }
                        try replace(book, signature: version)
                    }
                    known.removeValue(forKey: id)
                    loaded.insert(id)
                }
            }
        }
        return loaded
    }

    private static func fileVersion(_ file: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, let inode = attrs[.systemFileNumber] as? NSNumber,
              let modified = attrs[.modificationDate] as? Date else { return nil }
        return "file-v1:\(inode):\(size):\(modified.timeIntervalSinceReferenceDate)"
    }

    /// 逐本消费；未读到的书（包括已隐藏、已删除和读取失败）不保留旧索引。
    func sync<Books: Sequence>(books: Books) throws where Books.Element == Book {
        try update { known in
            for book in books {
                try Task.checkCancellation()
                let sig = Self.signature(book)
                if known.removeValue(forKey: book.id) != sig { try replace(book, signature: sig) }
            }
        }
    }

    private func update(_ apply: (inout [String: String]) throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        try Task.checkCancellation()
        try exec("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { try? exec("ROLLBACK") } }
        var known: [String: String] = [:]
        let select = try prepare("SELECT bookID, sig FROM meta")
        var status = sqlite3_step(select)
        while status == SQLITE_ROW {
            known[columnText(select, 0)] = columnText(select, 1)
            status = sqlite3_step(select)
        }
        sqlite3_finalize(select)
        guard status == SQLITE_DONE else { throw ReaderError.message("无法读取全文索引。") }
        try apply(&known)
        try Task.checkCancellation()
        for id in known.keys { try remove(bookID: id) }
        try exec("COMMIT")
        committed = true
    }

    private func replace(_ book: Book, signature: String) throws {
        try remove(bookID: book.id)
        let insert = try prepare("INSERT INTO pages(bookID, title, chapter, body) VALUES(?,?,?,?)")
        for (i, ch) in book.chapters.enumerated() where !ch.text.isEmpty {
            bind(insert, 1, book.id)
            bind(insert, 2, book.title)
            bind(insert, 3, "\(i)|\(ch.title)")
            bind(insert, 4, ch.text)
            try writeRow(insert)
            sqlite3_reset(insert)
        }
        sqlite3_finalize(insert)
        let meta = try prepare("INSERT OR REPLACE INTO meta(bookID, sig) VALUES(?,?)")
        bind(meta, 1, book.id)
        bind(meta, 2, signature)
        try writeRow(meta)
        sqlite3_finalize(meta)
    }

    private func remove(bookID: String) throws {
        let pages = try prepare("DELETE FROM pages WHERE bookID = ?")
        bind(pages, 1, bookID)
        try writeRow(pages)
        sqlite3_finalize(pages)
        let meta = try prepare("DELETE FROM meta WHERE bookID = ?")
        bind(meta, 1, bookID)
        try writeRow(meta)
        sqlite3_finalize(meta)
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            sqlite3_finalize(stmt)
            throw ReaderError.message("无法准备全文索引查询。")
        }
        return stmt
    }

    private func columnText(_ stmt: OpaquePointer?, _ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: c)
    }

    /// trigram MATCH 需 ≥3 字符；短查询用 instr 按字面匹配（LIKE 会误把 % 和 _ 当作通配符）。
    func search(_ query: String, limit: Int = 60) throws -> [Hit] {
        lock.lock(); defer { lock.unlock() }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        // trigram 按 unicode scalar 分词，含代理对的 emoji 算多个 scalar；用 scalar 数判断 ≥3。
        let stmt: OpaquePointer
        if q.unicodeScalars.count >= 3 {
            let escaped = q.replacingOccurrences(of: "\"", with: "\"\"")
            stmt = try prepare("""
                SELECT bookID, title, chapter, snippet(pages, 3, '【', '】', '…', 10)
                FROM pages WHERE pages MATCH ? LIMIT ?
                """)
            bind(stmt, 1, "\"\(escaped)\"")
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            stmt = try prepare("""
                SELECT bookID, title, chapter, substr(body, max(1, instr(lower(body), lower(?1)) - 12), 40)
                FROM pages WHERE instr(lower(body), lower(?1)) > 0 LIMIT ?2
                """)
            bind(stmt, 1, q)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        }
        var hits: [Hit] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            let chapterRaw = columnText(stmt, 2)
            let parts = chapterRaw.split(separator: "|", maxSplits: 1).map(String.init)
            hits.append(Hit(bookID: columnText(stmt, 0),
                            bookTitle: columnText(stmt, 1),
                            chapterTitle: parts.count > 1 ? parts[1] : chapterRaw,
                            chapterIndex: Int(parts.first ?? "0") ?? 0,
                            snippet: columnText(stmt, 3)))
            status = sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
        guard status == SQLITE_DONE else { throw ReaderError.message("无法查询全文索引。") }
        return hits
    }
}

/// 仅在主线程读取书架授权和版本；后台任务不能访问 AppModel。
struct FullTextRequest: Equatable, Sendable {
    let query: String
    let root: URL
    let ids: [String]
    let unlocked: Bool
    let versions: [String: UUID]

    @MainActor init?(model: AppModel, query: String) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !model.restoringLibrary, !model.libraryNeedsRecovery,
              let disk = model.disk else { return nil }
        self.query = term
        root = disk.root
        ids = model.visibleEntries.filter(\.local).map(\.id)
        unlocked = model.hiddenUnlocked
        versions = model.publicationGeneration
    }

    func search(disk: LibraryDisk, indexURL: URL) throws -> [FullTextIndex.Hit] {
        guard disk.root == root else { throw CancellationError() }
        let index = try FullTextIndex(url: indexURL)
        let allowed = try index.sync(ids: ids, disk: disk)
        try Task.checkCancellation()
        return try index.search(query).filter { allowed.contains($0.bookID) }
    }

    @MainActor func currentEntry(for id: String, in model: AppModel) -> ShelfEntry? {
        guard self == FullTextRequest(model: model, query: query), ids.contains(id) else { return nil }
        return model.visibleEntries.first { $0.id == id && $0.local }
    }

    @MainActor func selection(for hit: FullTextIndex.Hit, in model: AppModel) async throws -> FullTextSelection {
        let changed = ReaderError.message(String(localized: "书库已更改，请重新搜索。"))
        guard currentEntry(for: hit.bookID, in: model) != nil else { throw changed }
        let book = try await model.loadBookMetadata(hit.bookID)
        try Task.checkCancellation()
        guard currentEntry(for: hit.bookID, in: model) != nil,
              book.chapters.indices.contains(hit.chapterIndex) else { throw changed }
        let chapter = book.chapters[hit.chapterIndex], keyword = query
        let worker = Task.detached(priority: .userInitiated) { () -> LocatorTarget? in
            guard let match = ReaderSearch.matches(in: [chapter], query: keyword, limit: 1).first,
                  ReaderSearch.hitRange(in: chapter, query: keyword, offset: match.offset) != nil else { return nil }
            let sentences = Sentence.split(chapter.text)
            let position = Sentence.index(at: match.offset, in: sentences)
            return LocatorTarget(chapter: hit.chapterIndex, position: position, anchor: Locator.anchor(in: sentences, at: position))
        }
        let target = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        guard currentEntry(for: hit.bookID, in: model) != nil, let target else { throw changed }
        return FullTextSelection(request: self, bookID: hit.bookID, target: target)
    }
}

struct FullTextSelection {
    let request: FullTextRequest
    let bookID: String
    let target: LocatorTarget

    @MainActor func open(in model: AppModel) {
        guard let entry = request.currentEntry(for: bookID, in: model) else {
            model.notify(String(localized: "书库已更改，请重新搜索。"))
            return
        }
        model.open(entry, target: target)
    }
}

/// 全文搜索界面（书库搜索栏入口）。结果直达匹配正文。
struct FullTextSearchView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let onOpen: (FullTextSelection) -> Void
    @State private var query = ""
    @State private var hits: [FullTextIndex.Hit] = []
    @State private var worker: Task<[FullTextIndex.Hit], Error>?
    @State private var opening: Task<Void, Never>?
    @State private var displayed: FullTextRequest?
    private var busy: Bool { worker != nil }
    private var request: FullTextRequest? { FullTextRequest(model: model, query: query) }
    @State private var note = ""
    @State private var openError: String?

    var body: some View {
        let current = request
        let visibleHits = displayed == current ? hits : []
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
                    .disabled(busy || opening != nil || current == nil)
                    .accessibilityIdentifier("fulltext.go")
            }
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            if let openError {
                Text(openError).font(.subheadline).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.space4)
            }
            if busy {
                ProgressView("正在建立/查询全文索引…").tint(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if opening != nil {
                ProgressView("正在定位正文…").tint(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visibleHits.isEmpty {
                VStack(spacing: 8) {
                    Text(note.isEmpty ? "输入关键词，搜索书库全部正文。" : note)
                        .font(.subheadline).foregroundStyle(Theme.ink3)
                    Text("中文按子串匹配（FTS5 trigram），无需分词。")
                        .font(.caption2).foregroundStyle(Theme.ink3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visibleHits) { hit in
                    Button { open(hit, request: current) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hit.bookTitle).font(.subheadline.weight(.medium)).lineLimit(1)
                            Text(hit.chapterTitle).font(.caption).foregroundStyle(Theme.ink3).lineLimit(1)
                            Text(hit.snippet).font(.caption).foregroundStyle(Theme.ink2).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("fulltext.result")
                }
                .listStyle(.plain)
            }
        }
        .background(Theme.bg)
        .navigationTitle("全文搜索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        .onChange(of: current) { _, _ in
            worker?.cancel()
            opening?.cancel()
            displayed = nil
            hits = []
            note = ""
            openError = nil
        }
        .onChange(of: model.hiddenUnlocked) { _, unlocked in
            if !unlocked { query = "" }
        }
        .onDisappear { worker?.cancel(); opening?.cancel() }
    }

    private func open(_ hit: FullTextIndex.Hit, request: FullTextRequest?) {
        guard opening == nil, !busy, let request else { return }
        openError = nil
        opening = Task { @MainActor in
            defer { opening = nil }
            do {
                let selection = try await request.selection(for: hit, in: model)
                try Task.checkCancellation()
                guard request == self.request else { return }
                onOpen(selection)
                dismiss()
            } catch is CancellationError {} catch {
                openError = error.localizedDescription
            }
        }
    }

    private func run() {
        guard !busy, opening == nil, let snapshot = request, let disk = model.disk else { return }
        hits = []
        note = ""
        openError = nil
        let task = Task.detached(priority: .userInitiated) {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("tingye", isDirectory: true)
            return try snapshot.search(disk: disk, indexURL: dir.appendingPathComponent("search-index.sqlite"))
        }
        worker = task
        Task { @MainActor in
            let result = await task.result
            worker = nil
            guard !task.isCancelled, snapshot == request else { return }
            displayed = snapshot
            switch result {
            case .success(let matches):
                hits = matches
                if matches.isEmpty { note = "没有匹配的正文。" }
            case .failure(let error):
                note = "搜索失败：\(error.localizedDescription)"
            }
        }
    }
}

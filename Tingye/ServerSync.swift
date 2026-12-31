import Foundation
import SwiftUI

/// 自建漫画/书库服务器进度同步：Komga（MIT）与 Kavita（服务器 GPL，客户端自写不传染）。
/// 浏览走既有 OPDS；这里补 REST 双向阅读进度。API 密钥存钥匙串。
enum ComicServer {
    enum Kind: String, CaseIterable, Identifiable {
        case komga, kavita
        var id: String { rawValue }
        var title: String { self == .komga ? "Komga" : "Kavita" }
    }

    struct Config: Equatable {
        var kind: Kind
        var baseURL: URL
        var apiKey: String
    }

    struct RemoteBook {
        let id: String
        let title: String
        let pages: Int
        /// Kavita 同步所需的层级 id。
        var seriesID: String = ""
        var volumeID: String = ""
        var chapterID: String = ""
        var libraryID: String = ""
    }

    struct RemoteProgress {
        let page: Int          // 0 起，与本地 page 同语义
        let completed: Bool
    }

    // MARK: - 配置

    static func loadConfig() -> Config? {
        guard let raw = UserDefaults.standard.string(forKey: "serversync.kind"),
              let kind = Kind(rawValue: raw),
              let urlStr = UserDefaults.standard.string(forKey: "serversync.url"),
              let url = URL(string: urlStr),
              let keyData = try? Keychain.data("serversync.apikey"),
              let key = String(data: keyData, encoding: .utf8), !key.isEmpty else { return nil }
        return Config(kind: kind, baseURL: url, apiKey: key)
    }

    static func saveConfig(_ config: Config?) {
        if let config {
            UserDefaults.standard.set(config.kind.rawValue, forKey: "serversync.kind")
            UserDefaults.standard.set(config.baseURL.absoluteString, forKey: "serversync.url")
            try? Keychain.save(Data(config.apiKey.utf8), key: "serversync.apikey")
        } else {
            UserDefaults.standard.removeObject(forKey: "serversync.kind")
            UserDefaults.standard.removeObject(forKey: "serversync.url")
            try? Keychain.remove("serversync.apikey")
        }
    }

    // MARK: - HTTP

    static func endpoint(baseURL: URL, path: String, query: [URLQueryItem] = []) throws -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = query.isEmpty ? nil : query
        guard let url = components?.url else { throw ReaderError.message("服务器地址无效。") }
        return url
    }

    private static func request(_ config: Config, _ path: String, query: [URLQueryItem] = [],
                                method: String = "GET", body: [String: Any]? = nil,
                                token: String? = nil) throws -> URLRequest {
        var req = URLRequest(url: try endpoint(baseURL: config.baseURL, path: path, query: query))
        req.httpMethod = method
        req.timeoutInterval = 20
        if config.kind == .komga {
            req.setValue(config.apiKey, forHTTPHeaderField: "X-API-Key")
        } else if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    private static func response(_ req: URLRequest, session: URLSession = .shared) async throws -> Data {
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ReaderError.message("服务器返回 \((resp as? HTTPURLResponse)?.statusCode ?? -1)。")
        }
        return data
    }

    private static func json(_ req: URLRequest, session: URLSession = .shared) async throws -> Any {
        try JSONSerialization.jsonObject(with: await response(req, session: session))
    }

    private static func kavitaToken(_ config: Config) async throws -> String {
        let url = try endpoint(baseURL: config.baseURL, path: "api/Plugin/authenticate", query: [
            .init(name: "pluginName", value: "Tingye"), .init(name: "apiKey", value: config.apiKey)
        ])
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        guard let obj = try await json(req) as? [String: Any], let token = obj["token"] as? String else {
            throw ReaderError.message("Kavita 认证失败。")
        }
        return token
    }

    // MARK: - 搜索 / 进度

    static func search(_ config: Config, query: String) async throws -> [RemoteBook] {
        switch config.kind {
        case .komga:
            let obj = try await json(try request(config, "api/v1/books", query: [
                .init(name: "search", value: query), .init(name: "size", value: "50")
            ]))
            guard let dict = obj as? [String: Any], let content = dict["content"] as? [[String: Any]] else { return [] }
            return content.compactMap { b in
                guard let id = b["id"] as? String else { return nil }
                let media = b["media"] as? [String: Any]
                return RemoteBook(id: id, title: (b["name"] as? String) ?? "",
                                  pages: (media?["pagesCount"] as? Int) ?? 0)
            }
        case .kavita:
            let token = try await kavitaToken(config)
            let obj = try await json(try request(config, "api/series/search", method: "POST",
                                             body: ["queryString": query], token: token))
            guard let arr = obj as? [[String: Any]] else { return [] }
            var books: [RemoteBook] = []
            for s in arr.prefix(3) {
                guard let sid = s["id"] as? Int else { continue }
                let vols = try await json(try request(config, "api/series/volumes",
                                                    query: [.init(name: "seriesId", value: String(sid))], token: token))
                guard let varr = vols as? [[String: Any]],
                      let vol = varr.first, let vid = vol["id"] as? Int,
                      let chapters = vol["chapters"] as? [[String: Any]],
                      let ch = chapters.first, let cid = ch["id"] as? Int else { continue }
                books.append(RemoteBook(id: "\(cid)", title: (s["name"] as? String) ?? "", pages: 0,
                                        seriesID: "\(sid)", volumeID: "\(vid)", chapterID: "\(cid)",
                                        libraryID: "\(s["libraryId"] as? Int ?? 0)"))
            }
            return books
        }
    }

    static func progress(_ config: Config, book: RemoteBook, session: URLSession = .shared) async throws -> RemoteProgress {
        switch config.kind {
        case .komga:
            struct BookDetails: Decodable {
                struct Progress: Decodable { let page: Int; let completed: Bool }
                let id: String
                let readProgress: Progress?
            }
            let data = try await response(request(config, "api/v1/books/\(book.id)"), session: session)
            let details = try JSONDecoder().decode(BookDetails.self, from: data)
            guard details.id == book.id else { throw ReaderError.message("服务器返回的书籍标识不符。") }
            let page = details.readProgress?.page ?? 0
            return RemoteProgress(page: page > 0 ? page - 1 : 0, completed: details.readProgress?.completed ?? false)
        case .kavita:
            let token = try await kavitaToken(config)
            let obj = try await json(try request(config, "api/reader/get-progress",
                                                   query: [.init(name: "chapterId", value: book.chapterID)], token: token))
            let dict = obj as? [String: Any]
            return RemoteProgress(page: dict?["pageNum"] as? Int ?? 0, completed: false)
        }
    }

    static func push(_ config: Config, book: RemoteBook, page: Int, session: URLSession = .shared) async throws {
        switch config.kind {
        case .komga:
            _ = try await response(request(config, "api/v1/books/\(book.id)/read-progress", method: "PATCH",
                                           body: ["page": page + 1]), session: session)
        case .kavita:
            let token = try await kavitaToken(config)
            _ = try await response(request(config, "api/reader/progress", method: "POST", body: [
                "libraryId": Int(book.libraryID) ?? 0, "seriesId": Int(book.seriesID) ?? 0,
                "volumeId": Int(book.volumeID) ?? 0, "chapterId": Int(book.chapterID) ?? 0,
                "pageNum": page,
            ], token: token), session: session)
        }
    }

    static func matchingBook(in candidates: [RemoteBook], title: String) -> RemoteBook? {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = candidates.filter {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(wanted) == .orderedSame
        }
        return matches.count == 1 ? matches.first : nil
    }

    /// 双向：远端更靠前则拉到本地，否则把本地推上去。返回操作描述。
    static func sync(_ config: Config, bookTitle: String, localPage: Int,
                     applyPage: (Int) -> Void) async throws -> String {
        let candidates = try await search(config, query: bookTitle)
        guard let remote = matchingBook(in: candidates, title: bookTitle) else {
            return "服务器上没找到与「\(bookTitle)」唯一精确同名的书籍，已停止同步以免写错进度。"
        }
        let remoteProgress = try await progress(config, book: remote)
        if remoteProgress.page > localPage {
            applyPage(remoteProgress.page)
            return "已拉取服务器进度：第 \(remoteProgress.page + 1) 页。"
        }
        try await push(config, book: remote, page: localPage)
        return "已推送本地进度到服务器：第 \(localPage + 1) 页。"
    }
}

/// 漫画阅读器内的服务器同步页：配置 + 一键双向同步。
struct ServerSyncView: View {
    let bookTitle: String
    let currentPage: Int
    let applyPage: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ComicServer.Kind = .komga
    @State private var url = ""
    @State private var key = ""
    @State private var configured = false
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                if configured {
                    Section("双向进度同步") {
                        Text("按书名匹配服务器条目；远端更靠前则拉取，否则推送本地页码。")
                            .font(.caption).foregroundStyle(Theme.ink3)
                        Button(busy ? "同步中…" : "同步本书进度") { run() }
                            .disabled(busy)
                            .accessibilityIdentifier("serversync.go")
                        if !message.isEmpty {
                            Text(message).font(.caption).foregroundStyle(Theme.ink2)
                        }
                        Button("修改服务器配置", role: .destructive) { configured = false }
                            .font(.caption)
                    }
                } else {
                    Section("服务器") {
                        Picker("类型", selection: $kind) {
                            ForEach(ComicServer.Kind.allCases) { Text($0.title).tag($0) }
                        }
                        TextField("地址（https://…）", text: $url)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.URL)
                        SecureField("API 密钥（存钥匙串）", text: $key)
                        Button("保存") {
                            guard let u = URL(string: url), !key.isEmpty else {
                                message = "地址与密钥都要填写。"
                                return
                            }
                            ComicServer.saveConfig(.init(kind: kind, baseURL: u, apiKey: key))
                            configured = true
                            message = ""
                        }
                        .accessibilityIdentifier("serversync.save")
                    }
                }
            }
            .navigationTitle("服务器同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onAppear {
                if let c = ComicServer.loadConfig() {
                    kind = c.kind; url = c.baseURL.absoluteString; key = c.apiKey
                    configured = true
                }
            }
        }
    }

    private func run() {
        guard let config = ComicServer.loadConfig() else { return }
        busy = true
        message = ""
        Task {
            do {
                let result = try await ComicServer.sync(config, bookTitle: bookTitle, localPage: currentPage) { page in
                    applyPage(page)
                }
                message = result
            } catch {
                message = "同步失败：\(error.localizedDescription)"
            }
            busy = false
        }
    }
}

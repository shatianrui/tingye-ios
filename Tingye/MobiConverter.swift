import Foundation
import WebKit

/// MOBI / AZW / AZW3（含 KF8）→ 与 FB2 同构的 HTML 章节 + 书内资源，由 LegacyEPUBBuilder 重建 EPUB 交给 Readium。
/// KF8 的骨架/片段由 foliate-js 的解析器还原（隐藏 WKWebView，不显示），导入与旧书首次打开时各执行一次。
@MainActor
final class MobiConverter: NSObject, WKNavigationDelegate {
    /// 转换规则变更时加一，旧版本转换的书在下次打开时按原件重转。
    nonisolated static let version = 1
    nonisolated static let families: Set<String> = ["MOBI", "AZW", "AZW3", "PRC"]

    private struct Payload: Decodable {
        struct Section: Decodable { let title: String; let html: String; let css: String }
        let title: String, author: String, language: String, description: String
        let cover: String?
        let resources: [String: String]
        let sections: [Section]
    }

    private let scheme = ReaderSchemeHandler()
    private var webView: WKWebView?
    private var pending: CheckedContinuation<String, Error>?

    static func book(_ url: URL, fallbackTitle: String, format: String) async throws -> Book {
        let converter = MobiConverter()
        let json = try await withTaskCancellationHandler {
            try await converter.convert(url)
        } onCancel: {
            Task { @MainActor in converter.cancel() }
        }
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated) {
            try Self.book(from: Data(json.utf8), fallbackTitle: fallbackTitle, format: format)
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }

    private func convert(_ url: URL) async throws -> String {
        defer { close() }
        try Task.checkCancellation()
        let config = WKWebViewConfiguration()
        scheme.resourceRoot = Bundle.main.resourceURL?.appendingPathComponent("foliatejs", isDirectory: true)
        scheme.bookFile = url
        config.setURLSchemeHandler(scheme, forURLScheme: ReaderSchemeHandler.scheme)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        web.navigationDelegate = self
        webView = web
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            web.load(URLRequest(url: URL(string: "\(ReaderSchemeHandler.scheme)://res/convert.html")!))
        }
    }

    private func close() {
        webView?.navigationDelegate = nil
        webView = nil
    }

    private func cancel() {
        guard pending != nil else { return }
        finish(.failure(CancellationError()))
        webView?.stopLoading()
        webView?.loadHTMLString("", baseURL: nil)
    }

    private func finish(_ result: Result<String, Error>) {
        let continuation = pending
        pending = nil
        continuation?.resume(with: result)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            guard pending != nil, let url = scheme.bookFile else { return }
            // foliate 读取文件头识别 MOBI，文件名只决定其他格式。
            webView.callAsyncJavaScript("return await convertBook(path, 'book.mobi')",
                arguments: ["path": ReaderSchemeHandler.bookURL(for: url)], in: nil, in: .page, completionHandler: { [weak self] result in
                    self?.finish(result.flatMap { value in
                        guard let json = value as? String else {
                            return .failure(ReaderError.message("MOBI 转换没有返回内容。"))
                        }
                        return .success(json)
                    })
                })
        }
    }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        MainActor.assumeIsolated { finish(.failure(ReaderError.message("MOBI 转换进程意外退出。"))) }
    }

    /// 有目录时，目录条目开启新章，没有条目的小节（封面页、分页文件）并入前一章；没有目录时每节各成一章。
    nonisolated private static func book(from data: Data, fallbackTitle: String, format: String) throws -> Book {
        try Task.checkCancellation()
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let hasContents = payload.sections.contains { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var groups: [(title: String, html: String, css: [String])] = []
        for section in payload.sections {
            try Task.checkCancellation()
            let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if groups.isEmpty || !title.isEmpty || !hasContents { groups.append((title, section.html, [section.css])) }
            else {
                groups[groups.count - 1].html += "\n" + section.html
                if !groups[groups.count - 1].css.contains(section.css) { groups[groups.count - 1].css.append(section.css) }
            }
        }
        var chapters: [Chapter] = []
        for group in groups {
            try Task.checkCancellation()
            var chapter = HTMLText.chapter(group.html, title: group.title.isEmpty ? "第 \(chapters.count + 1) 节" : group.title)
            let hasImage = !HTMLText.imageSources(chapter.documentHTML ?? "").isEmpty
            guard !chapter.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasImage else { continue }
            if !group.title.isEmpty { chapter.fields["title"] = .string(String(group.title.prefix(200))) }
            if var document = chapter.fields["document"]?.object {
                document["css"] = .string(group.css.joined(separator: "\n"))
                chapter.fields["document"] = .object(document)
            }
            chapters.append(chapter)
        }
        guard chapters.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw ReaderError.message("未找到可阅读的文字。")
        }
        var extras: [String: JSONValue] = ["mobiConverter": .number(Double(version))]
        if !payload.resources.isEmpty { extras["resources"] = .object(payload.resources.mapValues { .string($0) }) }
        if let cover = payload.cover { extras["cover"] = .string("tingye-resource:" + cover) }
        if !payload.language.isEmpty { extras["language"] = .string(payload.language) }
        if !payload.description.isEmpty { extras["description"] = .string(payload.description) }
        let title = payload.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = payload.author.trimmingCharacters(in: .whitespacesAndNewlines)
        return Book(title: title.isEmpty ? fallbackTitle : title, author: author.isEmpty ? "佚名" : author,
                    format: format, chapters: chapters, extras: extras)
    }
}

extension Book {
    var isMobiFamily: Bool { MobiConverter.families.contains(format.uppercased()) }
    /// 保留了原件、但还没按当前规则转换过的 MOBI 系书：打开前先用原件重转。
    var needsMobiConversion: Bool {
        isMobiFamily && epubSource != nil && fields["mobiConverter"]?.int != MobiConverter.version
    }
}

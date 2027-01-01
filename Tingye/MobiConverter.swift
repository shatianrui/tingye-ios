import Foundation
import WebKit

/// MOBI / AZW / AZW3（含 KF8）→ 与 FB2 同构的 HTML 章节 + 书内资源，由 LegacyEPUBBuilder 重建 EPUB 交给 Readium。
/// KF8 的骨架/片段由 foliate-js 的解析器还原（隐藏 WKWebView，不显示），导入与旧书首次打开时各执行一次。
@MainActor
final class MobiConverter: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    /// 转换规则变更时加一，旧版本转换的书在下次打开时按原件重转。
    static let version = 1
    static let families: Set<String> = ["MOBI", "AZW", "AZW3", "PRC"]

    private struct Payload: Decodable {
        struct Section: Decodable { let title: String; let html: String; let css: String }
        let title: String, author: String, language: String, description: String
        let cover: String?
        let resources: [String: String]
        let sections: [Section]
    }

    private let scheme = ReaderSchemeHandler()
    private var webView: WKWebView?
    private var booted: CheckedContinuation<Void, Error>?

    static func book(_ url: URL, fallbackTitle: String, format: String) async throws -> Book {
        let converter = MobiConverter()
        defer { converter.close() }
        let json = try await converter.convert(url)
        return try Self.book(from: Data(json.utf8), fallbackTitle: fallbackTitle, format: format)
    }

    private func convert(_ url: URL) async throws -> String {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "convert")
        scheme.resourceRoot = Bundle.main.resourceURL?.appendingPathComponent("foliatejs", isDirectory: true)
        scheme.bookFile = url
        config.setURLSchemeHandler(scheme, forURLScheme: ReaderSchemeHandler.scheme)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        web.navigationDelegate = self
        webView = web
        try await withCheckedThrowingContinuation { continuation in
            booted = continuation
            web.load(URLRequest(url: URL(string: "\(ReaderSchemeHandler.scheme)://res/convert.html")!))
        }
        // foliate 靠文件头识别 MOBI；文件名只决定非 MOBI 格式，这里固定 .mobi。
        let result = try await web.callAsyncJavaScript("return await convertBook(path, 'book.mobi')",
                                                       arguments: ["path": ReaderSchemeHandler.bookURL(for: url)],
                                                       contentWorld: .page)
        guard let json = result as? String else { throw ReaderError.message("MOBI 转换没有返回内容。") }
        return json
    }

    private func close() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "convert")
        webView = nil
        finishBoot(ReaderError.message("MOBI 转换已取消。"))
    }

    private func finishBoot(_ error: Error?) {
        guard let booted else { return }
        self.booted = nil
        if let error { booted.resume(throwing: error) } else { booted.resume() }
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { finishBoot(nil) }
    }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finishBoot(error) }
    }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finishBoot(error) }
    }
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        MainActor.assumeIsolated { finishBoot(ReaderError.message("MOBI 转换进程意外退出。")) }
    }

    /// 有目录时，目录条目开启新章，没有条目的小节（封面页、分页文件）并入前一章；没有目录时每节各成一章。
    private static func book(from data: Data, fallbackTitle: String, format: String) throws -> Book {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let hasContents = payload.sections.contains { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var groups: [(title: String, html: String, css: [String])] = []
        for section in payload.sections {
            let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if groups.isEmpty || !title.isEmpty || !hasContents { groups.append((title, section.html, [section.css])) }
            else {
                groups[groups.count - 1].html += "\n" + section.html
                if !groups[groups.count - 1].css.contains(section.css) { groups[groups.count - 1].css.append(section.css) }
            }
        }
        var chapters: [Chapter] = []
        for group in groups {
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

import Foundation
import WebKit

/// 网页阅读器（epub.js / foliate-js）统一自定义 scheme：tingye-book://res/… 供宿主页
/// 与脚本资源，tingye-book://book/… 供书籍原件。loadFileURL 的读授权只覆盖单一目录，
/// 宿主目录与书籍目录不同源时脚本会被沙箱拦截；自定义 scheme 同源加载无此问题。
/// 仅本地文件，路径严格限制在注册根目录内（防穿越）。
final class ReaderSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "tingye-book"
    /// host（res/book）→ 根目录。
    var roots: [String: URL] = [:]

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.scheme == Self.scheme,
              let host = url.host else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        var rel = String(url.path.dropFirst())
        var root = roots[host]
        // 书籍与宿主页同源（res host 下的 __book__/ 前缀），避免真机自定义 scheme 跨源 fetch 的不确定性。
        if host == "res", rel.hasPrefix("__book__/") {
            rel = String(rel.dropFirst("__book__/".count))
            root = roots["book"]
        }
        guard let root else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        // 先拒路径段里的 ".."，再做前缀比较；前缀必须带路径边界（root + "/"），
        // 否则与书目录同名前缀的兄弟目录（如 abc123evil）也能通过 hasPrefix 读取。
        let rootPath = root.standardizedFileURL.path
        let boundary = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard !rel.split(separator: "/").contains("..") else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let file = root.appendingPathComponent(rel).standardizedFileURL
        guard file.path == rootPath || file.path.hasPrefix(boundary),
              let data = try? Data(contentsOf: file) else {
            // 404 + CORS：让 JS 拿到可读的状态码而不是笼统的 Load failed。
            let missing = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1",
                                          headerFields: ["Access-Control-Allow-Origin": "*", "Content-Length": "0"])
            task.didReceive(missing ?? URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
            task.didFinish()
            return
        }
        // res 与 book 不同 host，fetch 书籍需 CORS 头。
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: [
                                           "Content-Type": Self.mime(file.pathExtension),
                                           "Access-Control-Allow-Origin": "*",
                                           "Content-Length": "\(data.count)",
                                       ])
        task.didReceive(response ?? URLResponse(url: url, mimeType: Self.mime(file.pathExtension),
                                                expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    static func mime(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html"
        case "js", "mjs": return "text/javascript"
        case "css": return "text/css"
        case "json": return "application/json"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "epub": return "application/epub+zip"
        case "xml": return "application/xml"
        default: return "application/octet-stream"
        }
    }

    /// 书籍文件的 scheme URL（与宿主页同源；文件名百分号编码）。
    static func bookURL(for fileURL: URL) -> String {
        let raw = fileURL.lastPathComponent
        let name = raw.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? raw
        return "\(scheme)://res/__book__/\(name)"
    }
}

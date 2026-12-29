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
              let host = url.host, let root = roots[host] else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let rel = String(url.path.dropFirst())
        let file = root.appendingPathComponent(rel).standardizedFileURL
        guard file.path.hasPrefix(root.standardizedFileURL.path),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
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

    /// 书籍文件的 scheme URL（文件名百分号编码）。
    static func bookURL(for fileURL: URL) -> String {
        let raw = fileURL.lastPathComponent
        let name = raw.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? raw
        return "\(scheme)://book/\(name)"
    }
}

import Foundation
import WebKit

/// 网页阅读器（epub.js / foliate-js）统一自定义 scheme：tingye-book://res/… 供宿主页
/// 与脚本资源，tingye-book://res/__book__/… 仅供本次打开的原件，两者同源。
final class ReaderSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "tingye-book"
    var resourceRoot: URL?
    var bookFile: URL?

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.scheme == Self.scheme,
              url.host == "res" else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        guard let file = file(for: url.path),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            let missing = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1",
                                          headerFields: ["Access-Control-Allow-Origin": "*", "Content-Length": "0"])
            task.didReceive(missing ?? URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
            task.didFinish()
            return
        }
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

    private func file(for path: String) -> URL? {
        if path.hasPrefix("/__book__/") {
            guard let bookFile, path == "/__book__/" + bookFile.lastPathComponent else { return nil }
            return bookFile
        }
        let relative = String(path.dropFirst())
        guard let resourceRoot, !relative.split(separator: "/").contains("..") else { return nil }
        let root = resourceRoot.resolvingSymlinksInPath().standardizedFileURL
        let file = root.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
        guard file.path.hasPrefix(root.path + "/") else { return nil }
        return file
    }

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
        var url = URLComponents()
        url.scheme = scheme
        url.host = "res"
        url.path = "/__book__/" + fileURL.lastPathComponent
        return url.string!
    }
}

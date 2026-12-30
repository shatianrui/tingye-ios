import Foundation
import SwiftUI
import WebKit

/// epub.js 网页渲染实验模式（设置 → 阅读排版 → 「网页渲染（epub.js 实验）」开启）。
///
/// 与 Readium Navigator（默认）并存：用 WKWebView + 本地 epub.js 渲染可重排 EPUB，
/// 进度以 CFI 经 ReadingProgress.locator 持久化，与 Readium 路径共用同一套 chapter/position。
/// 仅本地文件，不联网。epub.js 为 BSD-2-Clause（见 Resources/epubjs/NOTICE.txt）。
struct EPUBJSReaderView: View {
    let book: Book
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("reader.epubjs") private var enabled = false
    @State private var toc: [EPUBJSTocItem] = []
    @State private var spine: [String] = []
    @State private var showingToc = false
    @State private var error: String?
    @State private var pageLabel = ""
    @State private var host = EPUBJSWebViewHost()

    private var progress: ReadingProgress { model.entries.first(where: { $0.id == book.id })?.progress ?? .init() }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            EPUBJSWebView(host: host)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: Theme.space3) {
                    Button { dismiss() } label: { ThemeIcon(symbol: Icon.back, size: 24).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel("返回")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).font(Theme.serif(18)).lineLimit(1)
                        Text(pageLabel.isEmpty ? "epub.js 实验渲染" : pageLabel)
                            .font(.caption).foregroundStyle(Theme.ink3).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { showingToc = true } label: { ThemeIcon(symbol: Icon.contents, size: 24).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel("目录")
                    .disabled(toc.isEmpty)
                }
                .padding(.horizontal, Theme.space3).padding(.vertical, Theme.space2)
                .background(Theme.bg.opacity(0.92))
                Spacer()
                if let error {
                    Text(error).font(.caption).foregroundStyle(Theme.danger)
                        .padding(8).background(Theme.surface, in: Capsule())
                        .padding(.bottom, 16)
                }
            }
        }
        .sheet(isPresented: $showingToc) {
            NavigationStack {
                List(toc) { item in
                    Button { host.jump(href: item.href); showingToc = false } label: {
                        Text(item.title).font(.subheadline)
                    }
                }
                .navigationTitle("目录（epub.js）")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showingToc = false } } }
            }
        }
        .task { await start() }
    }

    private func start() async {
        guard let disk = model.disk, let url = try? disk.sourceURL(for: book) else {
            error = "找不到原始 EPUB 文件。"
            return
        }
        host.bookURL = url
        // 恢复上次位置：优先 CFI locator，其次章节号对应 spine
        var cfi: String?
        if let locator = progress.locator?.object, let c = locator["cfi"]?.string { cfi = c }
        host.initialCFI = cfi ?? spineHref(progress.chapter)
        host.onMessage = { msg in handle(msg) }
        host.load()
    }

    private func spineHref(_ chapter: Int) -> String? {
        guard !spine.isEmpty, chapter >= 0, chapter < spine.count else { return nil }
        return spine[chapter]
    }

    private func handle(_ msg: [String: Any]) {
        guard let type = msg["type"] as? String else { return }
        switch type {
        case "bookReady":
            if let items = msg["spine"] as? [String] { spine = items }
            if host.initialCFI == nil, let href = spineHref(progress.chapter) { host.jump(href: href) }
        case "toc":
            if let items = msg["items"] as? [[String: String]] {
                toc = items.compactMap { EPUBJSTocItem(id: UUID(), title: $0["title"] ?? "", href: $0["href"] ?? "") }
            }
        case "relocated":
            // JS 回传的 spineIndex 可能越界，先钳制再用于显示与保存进度。
            let spineIndex = min(max(0, (msg["spine"] as? Int) ?? progress.chapter), max(0, spine.count - 1))
            let href = msg["href"] as? String ?? ""
            let cfi = msg["cfi"] as? String
            let progression = msg["progression"] as? Double ?? 0
            pageLabel = "第 \(spineIndex + 1) / \(max(1, spine.count)) 章 · \(Int(progression * 100))%"
            if let cfi {
                let locator: JSONValue = .object(["cfi": .string(cfi), "href": .string(href)])
                model.saveProgress(book.id, chapter: spineIndex, position: 0, locator: locator)
            }
        case "error":
            error = msg["message"] as? String
        default: break
        }
    }
}

struct EPUBJSTocItem: Identifiable, Hashable {
    let id: UUID
    let title: String
    let href: String
}

/// 持有 WKWebView 配置与 JS 桥的宿主对象（跨 SwiftUI 更新安全）。
@MainActor
final class EPUBJSWebViewHost: ObservableObject {
    var bookURL: URL?
    var initialCFI: String?
    var onMessage: (([String: Any]) -> Void)?
    private(set) var webView: WKWebView?
    private var loaded = false
    private var pendingOpen = false

    /// 创建并返回唯一的 WKWebView（SwiftUI makeUIView 与 task 共用）。
    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.userContentController.add(EPUBJSMessageHandler(host: self), name: "epubjs")
        let handler = ReaderSchemeHandler()
        handler.roots = [
            "res": Bundle.main.resourceURL!.appendingPathComponent("epubjs", isDirectory: true),
            "book": bookURL?.deletingLastPathComponent() ?? FileManager.default.temporaryDirectory,
        ]
        config.setURLSchemeHandler(handler, forURLScheme: ReaderSchemeHandler.scheme)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        web.backgroundColor = .white
        web.scrollView.bounces = false
        webView = web
        return web
    }

    func load() {
        guard !loaded, let bookURL else { return }
        loaded = true
        let web = ensureWebView()
        // 自定义 scheme 同源供给宿主资源与书籍原件（仅本地文件，无网络权限）
        web.load(URLRequest(url: URL(string: "\(ReaderSchemeHandler.scheme)://res/index.html")!))
        pendingOpen = true
    }

    fileprivate func receive(_ msg: [String: Any]) {
        if (msg["type"] as? String) == "boot", pendingOpen, let bookURL {
            pendingOpen = false
            let cfi = initialCFI ?? ""
            webView?.evaluateJavaScript("window.openBook(\(jsString(ReaderSchemeHandler.bookURL(for: bookURL))), \(jsString(cfi)))", completionHandler: nil)
        }
        onMessage?(msg)
    }

    func jump(href: String) {
        webView?.evaluateJavaScript("window.jumpTo(\(jsString(href)))", completionHandler: nil)
    }

    private func jsString(_ s: String) -> String {
        let escaped = s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }
}

private final class EPUBJSMessageHandler: NSObject, WKScriptMessageHandler {
    weak var host: EPUBJSWebViewHost?
    init(host: EPUBJSWebViewHost) { self.host = host }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let dict = message.body as? [String: Any] { host?.receive(dict) }
    }
}

private struct EPUBJSWebView: UIViewRepresentable {
    let host: EPUBJSWebViewHost
    func makeUIView(context: Context) -> WKWebView {
        let web = host.ensureWebView()
        host.load()
        return web
    }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}

import Foundation
import SwiftUI
import WebKit

/// foliate-js 网页渲染（MIT，见 Resources/foliatejs/NOTICE.txt）：
/// 接管 MOBI/AZW3(KF8)/FB2——自研 MobiReader 仅覆盖老 MOBI 的场景由 Foliate 同款
/// 渲染器补齐。进度以全书 fraction 经 ReadingProgress.locator 持久化。仅本地文件。
struct FoliateReaderView: View {
    let book: Book
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var toc: [FoliateTocItem] = []
    @State private var showingToc = false
    @State private var error: String?
    @State private var pageLabel = ""
    @State private var host = FoliateWebViewHost()

    private var progress: ReadingProgress { model.entries.first(where: { $0.id == book.id })?.progress ?? .init() }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            FoliateWebView(host: host)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: Theme.space3) {
                    Button { dismiss() } label: { ThemeIcon(symbol: Icon.back, size: 24).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel("返回")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).font(Theme.serif(18)).lineLimit(1)
                        Text(pageLabel.isEmpty ? "foliate-js 渲染" : pageLabel)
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
                .navigationTitle("目录（foliate-js）")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showingToc = false } } }
            }
        }
        .task { await start() }
    }

    private func start() async {
        guard let disk = model.disk, let url = try? disk.sourceURL(for: book) else {
            error = "找不到原始书籍文件。"
            return
        }
        host.bookURL = url
        if case .number(let f)? = progress.locator?.object?["foliate"] { host.initialFraction = f }
        host.onMessage = { msg in handle(msg) }
        host.load()
    }

    private func handle(_ msg: [String: Any]) {
        guard let type = msg["type"] as? String else { return }
        switch type {
        case "bookReady":
            if let items = msg["toc"] as? [[String: String]] {
                toc = items.compactMap { FoliateTocItem(id: UUID(), title: $0["title"] ?? "", href: $0["href"] ?? "") }
            }
        case "relocated":
            let fraction = msg["fraction"] as? Double ?? 0
            let label = msg["label"] as? String ?? ""
            pageLabel = label.isEmpty ? "\(Int(fraction * 100))%" : "\(label) · \(Int(fraction * 100))%"
            let locator: JSONValue = .object(["foliate": .number(fraction)])
            model.saveProgress(book.id, chapter: 0, position: 0, locator: locator)
        case "error":
            error = msg["message"] as? String
        default: break
        }
    }
}

struct FoliateTocItem: Identifiable, Hashable {
    let id: UUID
    let title: String
    let href: String
}

@MainActor
final class FoliateWebViewHost: ObservableObject {
    var bookURL: URL?
    var initialFraction: Double = 0
    var onMessage: (([String: Any]) -> Void)?
    private(set) var webView: WKWebView?
    private var loaded = false
    private var pendingOpen = false

    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.userContentController.add(FoliateMessageHandler(host: self), name: "foliate")
        let handler = ReaderSchemeHandler()
        handler.roots = [
            "res": Bundle.main.resourceURL!.appendingPathComponent("foliatejs", isDirectory: true),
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
        web.load(URLRequest(url: URL(string: "\(ReaderSchemeHandler.scheme)://res/index.html")!))
        pendingOpen = true
    }

    /// 宿主页 boot 后才调用 openBook，避免盲等竞态。
    fileprivate func receive(_ msg: [String: Any]) {
        if (msg["type"] as? String) == "boot", pendingOpen, let bookURL {
            pendingOpen = false
            webView?.evaluateJavaScript("window.openBook(\(jsString(ReaderSchemeHandler.bookURL(for: bookURL))), \(initialFraction))", completionHandler: nil)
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

private final class FoliateMessageHandler: NSObject, WKScriptMessageHandler {
    weak var host: FoliateWebViewHost?
    init(host: FoliateWebViewHost) { self.host = host }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let dict = message.body as? [String: Any] { host?.receive(dict) }
    }
}

private struct FoliateWebView: UIViewRepresentable {
    let host: FoliateWebViewHost
    func makeUIView(context: Context) -> WKWebView {
        let web = host.ensureWebView()
        host.load()
        return web
    }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}

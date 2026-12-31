import Foundation
import SwiftUI
import WebKit

/// foliate-js 网页渲染（MIT，见 Resources/foliatejs/NOTICE.txt）：
/// 接管 MOBI/AZW3(KF8)/FB2——自研 MobiReader 仅覆盖老 MOBI 的场景由 Foliate 同款
/// 渲染器补齐。进度以全书 fraction 经 ReadingProgress.locator 持久化。仅本地文件。
struct FoliateReaderView: View {
    let book: Book
    @EnvironmentObject var model: AppModel
    @AppStorage(WebTypography.fontSizeKey) private var fontSize = WebTypography.defaultFontSize
    @AppStorage(WebTypography.paperKey) private var paper = WebTypography.papers[0].id
    @State private var toc: [WebReaderTocItem] = []
    @State private var error: String?
    @State private var pageLabel = ""
    @State private var fraction = 0.0
    @State private var host = FoliateWebViewHost()
    @State private var ready = false
    @State private var useNative = false
    @State private var sessionEpoch: UUID?

    private var progress: ReadingProgress { model.entries.first(where: { $0.id == book.id })?.progress ?? .init() }

    var body: some View {
        if useNative {
            ReaderView(book: book, player: model.player)
        } else {
            WebReaderShell(book: book, pageLabel: pageLabel.isEmpty ? "网页排版" : pageLabel,
                           error: error, toc: toc, progress: ReaderProgress(fraction: fraction), remaining: nil,
                           onBack: { model.selectedBook = nil }, onJump: { host.jump(href: $0) },
                           onLocate: { target in
                               // 网页渲染没有章句坐标：搜索命中 / 摘记定位切到原生排版执行。
                               model.readerJump = .init(id: book.id, target: target, followsSpeech: false)
                               useNative = true
                           }) {
                EmptyView()
            } content: {
                WebReaderWebView(host: host)
            }
            .task { await start() }
            .onDisappear { host.detach() }
            .onChange(of: fontSize) { _, _ in applyStyles() }
            .onChange(of: paper) { _, _ in applyStyles() }
        }
    }

    private func start() async {
        guard let disk = model.disk, let url = try? disk.sourceURL(for: book) else {
            if !book.chapters.isEmpty {
                useNative = true
                model.message = "无原件可供网页渲染，已使用原生排版。"
            } else {
                error = "找不到原始书籍文件。"
            }
            return
        }
        guard !Task.isCancelled else { return }
        sessionEpoch = model.publicationGeneration[book.id]
        host.bookURL = url
        // 持久化数据可能损坏：NaN/Inf/越界会拼进 JS 造成语法错误白屏，读取时钳制到 [0, 1]。
        if case .number(let f)? = progress.locator?.object?["foliate"], f.isFinite { host.initialFraction = min(1, max(0, f)) }
        host.onMessage = { msg in handle(msg) }
        host.load()
    }

    private func applyStyles() {
        guard ready else { return }
        host.applyStyles(fontSize: fontSize, paper: paper)
    }

    private func handle(_ msg: [String: Any]) {
        guard let type = msg["type"] as? String else { return }
        switch type {
        case "bookReady":
            ready = true
            if let items = msg["toc"] as? [[String: String]] {
                toc = items.compactMap { WebReaderTocItem(title: $0["title"] ?? "", href: $0["href"] ?? "") }
            }
            applyStyles()
        case "relocated":
            fraction = WebReaderHost.normalizedFraction(msg["fraction"] as? Double)
            let label = msg["label"] as? String ?? ""
            pageLabel = label.isEmpty ? "\(Int(fraction * 100))%" : "\(label) · \(Int(fraction * 100))%"
            let locator: JSONValue = .object(["foliate": .number(fraction)])
            model.saveProgress(book.id, chapter: 0, position: 0, locator: locator, generation: sessionEpoch)
        case "error":
            if !ready {
                // 网页渲染打不开（真机 fetch/进程问题）：MOBI/AZW3/FB2 都有原生章节，自动回退保证可读。
                useNative = true
                model.message = "网页渲染失败，已改用原生排版。"
            } else {
                error = msg["message"] as? String
            }
        default: break
        }
    }
}

/// foliate-js 宿主：共用 WebReaderHost 的 WKWebView 装载与 boot 竞态，只提供 foliate 专属的消息名、资源目录与 openBook 调用。
@MainActor
final class FoliateWebViewHost: WebReaderHost {
    var initialFraction: Double = 0
    override var handlerName: String { "foliate" }
    override var resDirName: String { "foliatejs" }
    override func openBookJS(bookURL: URL) -> String {
        "window.openBook(\(JS.quote(ReaderSchemeHandler.bookURL(for: bookURL))), \(initialFraction))"
    }
    override func stylesJS(fontSize: Int, paper: String) -> String {
        "window.setStyles(\(JS.quote(WebTypography.styles(fontSize: fontSize, paper: paper))))"
    }
}

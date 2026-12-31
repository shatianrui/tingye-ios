import Foundation
import SwiftUI
import WebKit

/// 网页渲染阅读器（foliate-js）使用的 WKWebView 宿主基类。
/// 统一自定义 scheme 装载、boot 竞态处理与跳转；子类只提供脚本消息名、
/// 渲染器资源目录名和 openBook 调用，消息体的业务分发各子类自行处理。
@MainActor
class WebReaderHost: ObservableObject {
    var bookURL: URL? {
        didSet { schemeHandler?.bookFile = bookURL }
    }
    var onMessage: (([String: Any]) -> Void)?
    private(set) var webView: WKWebView?
    private var loaded = false
    private var pendingOpen = false
    private var schemeHandler: ReaderSchemeHandler?
    private let navDelegate = WebReaderNavDelegate()

    /// WKScriptMessageHandler 注册名（如 "foliate"）。
    var handlerName: String { "" }
    /// Bundle resources 下的渲染器目录名（如 "foliatejs"）。
    var resDirName: String { "" }
    /// 宿主页 boot 后执行的打开书籍调用。
    func openBookJS(bookURL: URL) -> String { "" }

    /// 创建并返回唯一的 WKWebView（SwiftUI makeUIView 与 task 共用）。
    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.userContentController.add(WebReaderMessageHandler(host: self), name: handlerName)
        let handler = ReaderSchemeHandler()
        schemeHandler = handler
        handler.resourceRoot = Bundle.main.resourceURL?.appendingPathComponent(resDirName, isDirectory: true)
        handler.bookFile = bookURL
        config.setURLSchemeHandler(handler, forURLScheme: ReaderSchemeHandler.scheme)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        web.backgroundColor = .white
        web.scrollView.bounces = false
        navDelegate.host = self
        web.navigationDelegate = navDelegate
        webView = web
        return web
    }

    func load() {
        guard !loaded, bookURL != nil else { return }
        loaded = true
        let web = ensureWebView()
        // 自定义 scheme 同源供给宿主资源与书籍原件（仅本地文件，无网络权限）
        pendingOpen = true
        web.load(URLRequest(url: URL(string: "\(ReaderSchemeHandler.scheme)://res/index.html")!))
    }

    /// 宿主页 boot 后才调用 openBook，避免盲等竞态。
    func receive(_ msg: [String: Any]) {
        if (msg["type"] as? String) == "boot", pendingOpen, let bookURL {
            pendingOpen = false
            webView?.evaluateJavaScript("void " + openBookJS(bookURL: bookURL)) { [weak self] _, error in
                guard let error else { return }
                self?.onMessage?(["type": "error", "message": error.localizedDescription])
            }
        }
        onMessage?(msg)
    }

    func jump(href: String) {
        webView?.evaluateJavaScript("window.jumpTo(\(JS.quote(href)))", completionHandler: nil)
    }

    nonisolated static func explicitJump(_ jump: AppModel.ReaderJump?, for bookID: String) -> AppModel.ReaderJump? {
        guard jump?.id == bookID else { return nil }
        return jump
    }

    /// 阅读页关闭：停止加载并把网页从窗口移除，避免残留的 WKWebView 盖住书架。
    func detach() {
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        schemeHandler = nil
        loaded = false
        pendingOpen = false
        onMessage = nil
    }

    /// 注入统一排版（字号、纸色）；子类给出各自渲染器的样式脚本，宿主页未就绪时忽略。
    func applyStyles(fontSize: Int, paper: String) {
        webView?.evaluateJavaScript(stylesJS(fontSize: fontSize, paper: paper), completionHandler: nil)
    }
    func stylesJS(fontSize: Int, paper: String) -> String { "" }

    /// 网页消息来自书档与布局引擎，NaN/Inf 不能直接用于 Int 转换或 Codable 持久化。
    nonisolated static func normalizedFraction(_ value: Double?) -> Double {
        guard let value, value.isFinite else { return 0 }
        return min(1, max(0, value))
    }
}

private final class WebReaderMessageHandler: NSObject, WKScriptMessageHandler {
    weak var host: WebReaderHost?
    init(host: WebReaderHost) { self.host = host }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let dict = message.body as? [String: Any] { host?.receive(dict) }
    }
}

private final class WebReaderNavDelegate: NSObject, WKNavigationDelegate {
    weak var host: WebReaderHost?
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        host?.onMessage?(["type": "error", "message": "页面加载失败：\(error.localizedDescription)"])
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        host?.onMessage?(["type": "error", "message": "渲染进程终止"])
    }
}

/// 共用的 WKWebView 包装：makeUIView 时确保宿主已创建并触发加载。
struct WebReaderWebView: UIViewRepresentable {
    let host: WebReaderHost
    /// 用容器承载 WKWebView：SwiftUI 只管理容器，关闭阅读页时连同网页一起从窗口移除，
    /// 不让宿主强引用的网页留在窗口上盖住书架。
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .white
        let web = host.ensureWebView()
        web.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            web.topAnchor.constraint(equalTo: container.topAnchor),
            web.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        host.load()
        return container
    }
    func updateUIView(_ container: UIView, context: Context) {}
    static func dismantleUIView(_ container: UIView, coordinator: ()) {
        container.subviews.compactMap { $0 as? WKWebView }.forEach { $0.stopLoading(); $0.removeFromSuperview() }
        container.removeFromSuperview()
    }
}

/// 网页渲染阅读器共用的目录条目。
struct WebReaderTocItem: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let href: String
}


/// 网页渲染阅读器共用的面板：目录（网页目录）/ 摘记与搜索（原生坐标）/ 听书页 / 网页排版。
enum WebReaderSheet: String, Identifiable {
    case toc, notes, search, player, preferences
    var id: String { rawValue }
}

/// 网页渲染器的排版：字号与纸色（两种渲染器都能注入的样式），各阅读器共用一套设置。
enum WebTypography {
    static let fontSizeKey = "webReader.fontSize"
    static let paperKey = "webReader.paper"
    static let defaultFontSize = 19
    static let papers: [(id: String, title: String, color: String, background: String)] = [
        ("paper", "纸色", "#2b2620", "#fbf7ee"),
        ("light", "白纸", "#1f1f1f", "#ffffff"),
        ("night", "夜间", "#c9c4bd", "#17151a"),
    ]
    static func paper(_ id: String) -> (id: String, title: String, color: String, background: String) {
        papers.first { $0.id == id } ?? papers[0]
    }
    /// 注入渲染器的样式对象（JSON），键名与 foliate-js setStyles 一致。
    static func styles(fontSize: Int, paper id: String) -> String {
        let p = paper(id)
        return "{\"fontSize\":\"\(fontSize)px\",\"color\":\"\(p.color)\",\"background\":\"\(p.background)\"}"
    }
}

/// 网页渲染没有章句坐标：搜索和摘记定位交给原生排版执行，听书按全书比例就近开播、不跟随高亮。
struct WebReaderShell<Navigation: View, Content: View>: View {
    let book: Book
    let pageLabel: String
    let error: String?
    let toc: [WebReaderTocItem]
    let progress: ReaderProgress?
    var remaining: String?
    let onBack: () -> Void
    let onJump: (String) -> Void
    /// 原生坐标目标（搜索命中、摘记）：网页无法定位，交由调用方切到原生排版跳转。
    let onLocate: (LocatorTarget) -> Void
    @ViewBuilder var navigation: Navigation
    @ViewBuilder var content: Content
    @EnvironmentObject private var model: AppModel
    @State private var chrome = false
    @State private var sheet: WebReaderSheet?
    @State private var listeningExpanded = false
    @State private var dayPaper: String?
    @AppStorage(WebTypography.paperKey) private var paper = WebTypography.papers[0].id
    @AppStorage(GeneralSettings.hideHomeIndicatorKey) private var hideHomeIndicator = true
    private var listening: Bool { model.player.book?.id == book.id }
    private var entry: ShelfEntry? { model.entries.first { $0.id == book.id } }
    private var hasText: Bool {
        !book.requiresMobiSource && ReaderListeningContext.hasText(book.chapters, indexedCounts: entry?.sentenceCounts)
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            content
                .ignoresSafeArea()
                .simultaneousGesture(TapGesture().onEnded {
                    withAnimation(.snappy(duration: 0.24)) { chrome.toggle() }
                })
            if chrome {
                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 88)
                    ReaderToolsPanel { menu }
                }
            }
            if let error, !chrome {
                Text(error).font(.caption).foregroundStyle(Theme.danger)
                    .padding(8).background(Theme.surface, in: Capsule())
                    .padding(.bottom, 44)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(Theme.ink)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
        .persistentSystemOverlays(hideHomeIndicator ? .hidden : .automatic)
        .sheet(item: $sheet) { value in
            switch value {
            case .toc:
                NavigationStack { tocList }
            case .notes, .search:
                NavigationStack {
                    ContentsView(book: book, chapters: book.chapters, currentChapter: 0,
                                 listeningChapter: listening ? model.player.chapter : nil,
                                 bookmarks: entry?.bookmarks ?? [],
                                 initialMode: value == .notes ? 3 : 0, startsSearching: value == .search,
                                 onTarget: { target in sheet = nil; onLocate(target) },
                                 jump: { chapter, position in sheet = nil; onLocate(.init(chapter: chapter, position: position)) })
                }
                .presentationDetents([.large]).presentationDragIndicator(.visible)
            case .player:
                PlayerView(player: model.player, fromReader: true)
            case .preferences:
                NavigationStack { WebTypographyView() }
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
        }
        .environmentObject(model)
        .tint(Theme.accent)
        .accessibilityAction(named: "显示阅读工具") { chrome = true }
    }

    private var topBar: some View {
        ReaderTopBar(title: book.title, detail: pageLabel, onBack: onBack,
                     paper: .init(isDark: paper == "night", perform: toggleNightMode)) {
            EmptyView()
        } supplement: {
            EmptyView()
        }
    }

    private func toggleNightMode() {
        if paper == "night" {
            paper = dayPaper ?? WebTypography.papers[0].id
        } else {
            dayPaper = paper
            paper = "night"
        }
    }

    private var listeningContext: ReaderListeningContext? {
        guard hasText || listening else { return nil }
        // 网页没有章句锚点，按全书进度就近从已提取的章节开头朗读。
        let chapter = WebReaderHost.chapterIndex(fraction: progress?.whole ?? 0, chapters: book.chapters)
        let current = ReadingProgress(chapter: chapter, position: 0)
        return ReaderListeningContext(
            player: model.player, bookID: book.id, current: current, saved: entry?.listeningProgress,
            start: { model.startListening(book, showPlayer: false, from: $0 ?? current) },
            openPlayer: { sheet = .player }
        )
    }

    private var menu: some View {
        ReaderBottomMenu(progress: progress, remaining: remaining, listening: listeningContext,
                         listeningExpanded: $listeningExpanded) {
            navigation
        } actions: { listen in
            ReaderMenuActions(
                listening: listening,
                contents: { sheet = .toc }, search: hasText ? { sheet = .search } : nil,
                listen: listen,
                notes: { sheet = .notes }, preferences: { sheet = .preferences }
            )
        }
    }

    private var tocList: some View {
        List(toc) { item in
            Button { onJump(item.href); sheet = nil } label: {
                Text(item.title).font(.subheadline)
            }
        }
        .navigationTitle("目录")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } }
    }

}

/// 网页渲染排版面板：字号与纸色。设置即时注入当前渲染器，并作为下次打开的初始样式。
struct WebTypographyView: View {
    @AppStorage(WebTypography.fontSizeKey) private var fontSize = WebTypography.defaultFontSize
    @AppStorage(WebTypography.paperKey) private var paper = WebTypography.papers[0].id

    var body: some View {
        ReaderDisplaySettings(title: "网页排版") {
            Form {
                Section {
                    Stepper(value: $fontSize, in: 14...26, step: 1) {
                        HStack {
                            Text("字号")
                            Spacer()
                            Text("\(fontSize)").monospacedDigit().foregroundStyle(Theme.ink2)
                                .accessibilityIdentifier("webTypography.fontSize")
                        }
                    }
                    Text("听页听雨").font(.system(size: CGFloat(fontSize))).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity).padding(.vertical, 4).accessibilityHidden(true)
                } header: { Text("字号") } footer: { Text("网页渲染只支持字号与纸色；更细的排版请切回原生排版。") }
                Section("纸色") {
                    Picker("纸色", selection: $paper) {
                        ForEach(WebTypography.papers, id: \.id) { p in
                            Text(L(p.title)).tag(p.id)
                        }
                    }
                    .pickerStyle(.segmented).accessibilityIdentifier("webTypography.paper")
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

extension WebReaderHost {
    nonisolated static func chapterLengths(_ chapters: [Chapter]) -> [Int] {
        chapters.map { max(1, $0.text.count) }
    }

    nonisolated static func chapterFraction(_ chapter: Int, lengths: [Int]) -> Double {
        guard !lengths.isEmpty else { return 0 }
        let start = lengths.prefix(min(max(0, chapter), lengths.count - 1)).reduce(0, +)
        return Double(start) / Double(lengths.reduce(0, +))
    }

    /// 全书比例 → 最近的原生章节：按各章字数累加，取累计长度首次达到比例位置的章。
    nonisolated static func chapterIndex(fraction: Double, chapters: [Chapter]) -> Int {
        chapterIndex(fraction: fraction, lengths: chapterLengths(chapters))
    }

    nonisolated static func chapterIndex(fraction: Double, lengths: [Int]) -> Int {
        guard !lengths.isEmpty else { return 0 }
        let total = lengths.reduce(0, +)
        let target = normalizedFraction(fraction) * Double(total)
        var cumulative = 0
        for (index, length) in lengths.enumerated() {
            cumulative += length
            if Double(cumulative) > target { return index }
        }
        return lengths.count - 1
    }
}

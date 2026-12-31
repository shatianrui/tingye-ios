import os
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
    @AppStorage(WebTypography.fontSizeKey) private var fontSize = WebTypography.defaultFontSize
    @AppStorage(WebTypography.paperKey) private var paper = WebTypography.papers[0].id
    @State private var toc: [WebReaderTocItem] = []
    @State private var spine: [String] = []
    @State private var spineIndex = 0
    @State private var progression = 0.0
    @State private var error: String?
    @State private var pageLabel = ""
    @State private var host = EPUBJSWebViewHost()
    @State private var ready = false
    @State private var useNative = false
    @State private var sessionEpoch: UUID?

    private var progress: ReadingProgress { model.entries.first(where: { $0.id == book.id })?.progress ?? .init() }
    private var explicitJump: AppModel.ReaderJump? { WebReaderHost.explicitJump(model.readerJump, for: book.id) }

    /// 与原生/Readium 统一的底栏进度：章号来自 spine，章内进度来自 JS 回传的 progression。
    private var menuProgress: ReaderProgress {
        ReaderProgress(chapter: spineIndex, count: max(1, spine.count), position: Int(progression * 100), counts: nil, currentCount: 100)
    }

    var body: some View {
        // Native owns the exact shelf locator (including sentence anchors); epub.js cannot resolve it.
        if useNative || explicitJump != nil {
            ReaderView(book: book, player: model.player)
                .onAppear { useNative = true }
        } else {
            WebReaderShell(book: book, pageLabel: pageLabel.isEmpty ? "epub.js 实验渲染" : pageLabel,
                           error: error, toc: toc, progress: menuProgress, remaining: pageLabel,
                           onBack: { model.selectedBook = nil },
                           onJump: { host.jump(href: $0) },
                           onLocate: { target in
                               // 网页渲染没有章句坐标：搜索命中 / 摘记定位切到原生排版执行。
                               model.readerJump = .init(id: book.id, target: target, followsSpeech: false)
                           }) {
                if spine.count > 1 {
                    ChapterScrubber(chapter: spineIndex, count: spine.count, isPDF: false,
                                    onStep: { delta in if let href = spineHref(spineIndex + delta) { host.jump(href: href) } },
                                    onCommit: { value in if let href = spineHref(value) { host.jump(href: href) } })
                }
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
        guard let disk = model.disk else { return }
        // 优先原件；无原件的 EPUB（如走查夹具、旧导入）用与 Readium 相同的派生 EPUB。
        let url: URL?
        if let source = try? disk.sourceURL(for: book) { url = source }
        else { url = try? await model.publicationStore().prepare(book).url }
        guard let url else {
            os_log("epub.js 打开失败: 无原件也无派生 EPUB %{public}@", log: AppModel.launchLog, type: .default, book.id)
            if !book.chapters.isEmpty { useNative = true } else { error = "找不到原始 EPUB 文件。" }
            return
        }
        guard !Task.isCancelled else { return }
        sessionEpoch = model.publicationGeneration[book.id]
        host.bookURL = url
        // 恢复上次位置：优先 CFI locator，其次章节号对应 spine
        var cfi: String?
        if let locator = progress.locator?.object, let c = locator["cfi"]?.string { cfi = c }
        host.initialCFI = cfi ?? spineHref(progress.chapter)
        host.onMessage = { msg in handle(msg) }
        host.load()
    }

    private func applyStyles() {
        guard ready else { return }
        host.applyStyles(fontSize: fontSize, paper: paper)
    }

    private func spineHref(_ chapter: Int) -> String? {
        guard !spine.isEmpty, chapter >= 0, chapter < spine.count else { return nil }
        return spine[chapter]
    }

    private func handle(_ msg: [String: Any]) {
        guard explicitJump == nil else { return }
        guard let type = msg["type"] as? String else { return }
        switch type {
        case "bookReady":
            ready = true
            if let items = msg["spine"] as? [String] { spine = items }
            applyStyles()
            if host.initialCFI == nil, let href = spineHref(progress.chapter) { host.jump(href: href) }
        case "toc":
            if let items = msg["items"] as? [[String: String]] {
                toc = items.compactMap { WebReaderTocItem(title: $0["title"] ?? "", href: $0["href"] ?? "") }
            }
        case "relocated":
            // JS 回传的 spineIndex 可能越界，先钳制再用于显示与保存进度。
            spineIndex = min(max(0, (msg["spine"] as? Int) ?? progress.chapter), max(0, spine.count - 1))
            let href = msg["href"] as? String ?? ""
            let cfi = msg["cfi"] as? String
            progression = WebReaderHost.normalizedFraction(msg["progression"] as? Double)
            pageLabel = "第 \(spineIndex + 1) / \(max(1, spine.count)) 章 · \(Int(progression * 100))%"
            if let cfi {
                let locator: JSONValue = .object(["cfi": .string(cfi), "href": .string(href)])
                model.saveProgress(book.id, chapter: spineIndex, position: 0, locator: locator, generation: sessionEpoch)
            }
        case "error":
            if !ready, !book.chapters.isEmpty { useNative = true } else { error = msg["message"] as? String }
        default: break
        }
    }
}

/// epub.js 宿主：共用 WebReaderHost 的 WKWebView 装载与 boot 竞态，只提供 epub.js 专属的消息名、资源目录与 openBook 调用。
@MainActor
final class EPUBJSWebViewHost: WebReaderHost {
    var initialCFI: String?
    override var handlerName: String { "epubjs" }
    override var resDirName: String { "epubjs" }
    override func openBookJS(bookURL: URL) -> String {
        let cfi = initialCFI ?? ""
        return "window.openBook(\(JS.quote(ReaderSchemeHandler.bookURL(for: bookURL))), \(JS.quote(cfi)))"
    }
    override func stylesJS(fontSize: Int, paper: String) -> String {
        "window.setStyles(\(JS.quote(WebTypography.styles(fontSize: fontSize, paper: paper))))"
    }
}

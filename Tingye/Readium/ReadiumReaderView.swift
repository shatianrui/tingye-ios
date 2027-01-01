import SwiftUI
import Combine
import UIKit
import ReadiumShared
import ReadiumNavigator

/// 资源内比例与旧章句之间的近似转换。绝不使用 Readium locations.position 作为句序号。
enum EPUBApproximateProgress {
    static func progression(position: Int, sentenceCount: Int) -> Double {
        Double(min(max(0, position), max(0, sentenceCount - 1))) / Double(max(1, sentenceCount))
    }
    static func position(progression: Double, sentenceCount: Int) -> Int {
        guard progression.isFinite else { return 0 }
        return min(max(0, sentenceCount - 1), max(0, Int((min(1, max(0, progression)) * Double(max(1, sentenceCount))).rounded(.down))))
    }
}

/// 跟读仅自动向后续章节推进，强制对齐可以定位到任意章节。
enum ReadiumSpeechNavigation {
    static func shouldReconcile(force: Bool, speechChapter: Int, readingChapter: Int) -> Bool {
        force || speechChapter > readingChapter
    }
    static func shouldTurnPage(offset: Int, visibleEnd: Int, attemptedEnd: Int?, navigationPending: Bool) -> Bool {
        offset >= visibleEnd && attemptedEnd != visibleEnd && !navigationPending
    }
}

@MainActor
final class ReadiumReaderSession: ObservableObject {
    struct ContentsItem: Identifiable {
        let id: String
        let link: ReadiumShared.Link
        let depth: Int
    }
    @Published private(set) var publication: Publication?
    @Published private(set) var contents: [ContentsItem] = []
    @Published var error: String?
    @Published private(set) var loading = false
    private(set) var map: PublicationMap?
    private(set) var initialLocation: ReadiumShared.Locator?
    private(set) var initialChapter = 0
    private(set) var bridge: LocatorBridge?
    private(set) var initialOriginal: JSONValue?
    private var store: PublicationStore?
    private var pin: PublicationStore.SessionFile?
    private let service = ReadiumService()
    private var generation = UUID()
    private var bookID: String?

    static func flatten(_ links: [ReadiumShared.Link], prefix: String = "", depth: Int = 0) -> [ContentsItem] {
        links.enumerated().flatMap { index, link in
            let id = prefix + String(index)
            return [ContentsItem(id: id, link: link, depth: depth)] + flatten(link.children, prefix: id + ".", depth: depth + 1)
        }
    }
    func open(book: Book, store: PublicationStore, progress: ReadingProgress, counts: [Int], target: LocatorTarget? = nil, displayMode: String = "none") async {
        // SwiftUI 重复求值/同书再打开复用当前会话；有错误时重试才重新 prepare/pin。
        guard bookID != book.id || error != nil || (!loading && publication == nil) else { return }
        close()
        bookID = book.id
        let token = generation
        loading = true; error = nil
        var acquired: PublicationStore.SessionFile?
        do {
            var prepared: PublicationStore.Prepared?
            // 导入、修书或 MOBI 整理刚提交时，旧缓存的作废会异步打断这次准备；打开本身未取消就重来。
            for attempt in 0..<4 where prepared == nil {
                do { prepared = try await store.prepare(book) }
                catch is CancellationError where attempt < 3 && !Task.isCancelled && generation == token {
                    try await Task.sleep(for: .milliseconds(150))
                }
            }
            guard let prepared else { throw CancellationError() }
            let file = try await store.pin(prepared)
            acquired = file
            try Task.checkCancellation()
            let publication = try await service.open(file.url)
            // 无目录不是打开失败：退到文本层章列表。
            let toc = (try? await publication.tableOfContents().get()) ?? []
            let rows = Self.flatten(toc)
            var titles: [String: String] = [:]
            for link in publication.readingOrder { titles[link.href] = link.title }
            for row in rows {
                if let href = publication.readingOrder.first(where: { PublicationMap.normalized($0.href) == PublicationMap.normalized(row.link.href) })?.href,
                   titles[href] == nil { titles[href] = row.link.title }
            }
            let map = prepared.map ?? PublicationMap(book: book, readingOrder: publication.readingOrder.map(\.href), titles: titles, revision: prepared.revision)
            let bridge = try LocatorBridge(book: book, map: map, publication: publication)
            let resolved = try await bridge.resolve(target ?? .init(progress))
            guard let initial = try await bridge.displayLocator(resolved.locator, mode: displayMode) else {
                throw ReaderError.message(String(localized: "无法将当前章节映射到 EPUB 资源。阅读位置已保留，请用修书补齐原文件后重试。"))
            }
            let displayed: Publication
            if EPUBTextTransform.enabled(displayMode) { displayed = try await service.open(file.url, displayMode: displayMode) }
            else { displayed = publication }
            let chapter = resolved.target.chapter
            try Task.checkCancellation()
            guard generation == token else { throw CancellationError() }
            self.store = store; pin = file; acquired = nil
            self.map = map; initialLocation = initial; initialChapter = chapter
            self.bridge = bridge; initialOriginal = resolved.locator
            contents = rows
            self.publication = displayed
            loading = false
        } catch {
            if let acquired { await store.release(acquired) }
            guard generation == token else { return }
            loading = false
            self.error = error is CancellationError ? String(localized: "打开已取消，请重试。") : error.localizedDescription
        }
    }
    static func location(chapter: Int, position: Int, counts: [Int], map: PublicationMap, publication: Publication) -> ReadiumShared.Locator? {
        guard let href = map.href(for: chapter),
              let link = publication.readingOrder.first(where: { PublicationMap.normalized($0.href) == PublicationMap.normalized(href) }) else { return nil }
        let count = counts.indices.contains(chapter) ? counts[chapter] : 0
        return ReadiumShared.Locator(href: link.url(), mediaType: link.mediaType ?? .xhtml, title: link.title,
                                    locations: .init(progression: EPUBApproximateProgress.progression(position: position, sentenceCount: count)))
    }
    func close() {
        generation = UUID()
        bookID = nil; loading = false
        publication = nil; initialLocation = nil; map = nil; contents = []; bridge = nil; initialOriginal = nil
        if let pin, let store { Task { await store.release(pin) } }
        pin = nil; store = nil
    }
    deinit {
        if let pin, let store { Task { await store.release(pin) } }
    }
}

struct ReadiumReaderView: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(GeneralSettings.hideHomeIndicatorKey) private var hideHomeIndicator = true
    @StateObject private var session = ReadiumReaderSession()
    @State private var chapter = 0
    @State private var position = 0
    @State private var currentTitle: String?
    @State private var mappedChapter = false
    @State private var locationPrecisionLimited = false
    @State private var notifiedPrecisionLimit = false
    @State private var ready = false
    @State private var visible = false
    @State private var chrome = true
    @State private var menuHeight: CGFloat = 116
    @State private var listeningExpanded = false
    @State private var footerHeight: CGFloat = 24
    @State private var sheet: Sheet?
    @State private var retry = UUID()
    @State private var request: EPUBNavigatorHost.Request?
    @State private var expectedLocation: ReadiumShared.Locator?
    @State private var expectedChapter: Int?
    @State private var pendingJump: (chapter: Int, position: Int)?
    @State private var fonts = ReadiumFontProvider.files()
    @State private var sessionEpoch: UUID?
    @State private var originalLocation: JSONValue?
    @State private var expectedOriginal: JSONValue?
    @State private var decorations: [Decoration] = []
    @State private var speechDecorations: [Decoration] = []
    @State private var pausedMark = false
    @State private var searchDecorations: [Decoration] = []
    @State private var startSpeechTask: Task<Void, Never>?
    @State private var preparingSpeech = false
    @State private var speechTask: Task<Void, Never>?
    @State private var searchTask: Task<Void, Never>?
    @State private var following = false
    @State private var audioActive = false
    @State private var speechCanHighlight = true
    @State private var speechNavigation = false
    @State private var speechReconcilePending = false
    @State private var pendingSearch: Decoration?
    @State private var unresolvedAnnotations: [UUID] = []
    @State private var draft: Highlight?
    @State private var locationTask: Task<Void, Never>?
    @State private var jumpTask: Task<Void, Never>?
    @State private var visibleEndTask: Task<Void, Never>?
    @State private var speechPageTask: Task<Void, Never>?
    @State private var visibleSpeechChapter: Int?
    @State private var visibleNativeEnd: Int?
    @State private var speechTurnAttempt: (end: Int, offset: Int)?
    @State private var locationGeneration = UUID()
    @State private var epubPageToken = ""
    @State private var autoTurn = 0
    @State private var pageForward: UUID?
    private var layout = ReaderLayoutSettings()
    @AppStorage("reader.doublePage") private var doublePage = true
    private enum Sheet: String, Identifiable { case contents, preferences, player, annotation, note, search; var id: String { rawValue } }
    @State private var contentsMode = 0
    @State private var dayPaper: String?
    private var entry: ShelfEntry? { model.entries.first { $0.id == book.id } }
    private var fixedLayout: Bool { session.publication?.metadata.layout == .fixed }
    private var palette: ReaderPaper.Palette { layout.palette }
    private var isDarkPaper: Bool { palette.isDark }
    private var convert: String { layout.convert }
    @State private var readingCounts: [Int] = []
    private var readingProgress: ReaderProgress {
        ReaderProgress(chapter: chapter, count: readingCounts.count, position: position, counts: readingCounts)
    }
    private var counts: [Int] {
        if let counts = entry?.sentenceCounts, counts.count == book.chapters.count { return counts }
        return book.chapters.map { Sentence.split($0.text).count }
    }
    private var title: String {
        if mappedChapter, book.chapters.indices.contains(chapter), !book.chapters[chapter].title.isEmpty { return book.chapters[chapter].title }
        return currentTitle ?? book.title
    }
    var body: some View {
        ZStack {
            Color(hex: palette.background).ignoresSafeArea()
            GeometryReader { geometry in
                if let publication = session.publication, let initial = session.initialLocation {
                    let prefs = layout.rendered(allowsEdition: !fixedLayout)
                    // 听书菜单只覆盖原书，不调整滚动窗口，避免 WKWebView 把当前句顶上去。
                    ReaderPageWindow(bottomInset: audioActive ? 0 : (chrome ? menuHeight + 12 : footerHeight + 8),
                                     pageID: epubPageToken) {
                        EPUBNavigatorHost(
                            publication: publication, initialLocation: initial,
                            preferences: ReadiumPreferencesBridge.preferences(
                                prefs, darkAppearance: layout.darkAppearance, alwaysLight: layout.alwaysLight,
                                doublePage: doublePage, viewportWidth: geometry.size.width,
                                fixedLayout: fixedLayout,
                                fontFamily: ReadiumFontProvider.family(for: prefs.font, files: fonts),
                                fontLineHeight: ReadiumFontProvider.lineHeight(for: prefs.font, size: prefs.fontSize, files: fonts)),
                            palette: palette, fonts: fonts, request: request, decorations: decorations,
                            speechDecorations: speechDecorations, searchDecorations: searchDecorations,
                            onSelection: selection, onDecoration: activateDecoration,
                            onLocation: locationChanged,
                            onVisibleEnd: noteVisibleEnd,
                            onTap: { withAnimation(.snappy(duration: 0.25)) { chrome.toggle() } },
                            onNavigationFailed: navigationFailed,
                            onError: { session.error = $0; updateVisibility() },
                            pageForward: pageForward
                        )
                        .accessibilityIdentifier("reader.epubNavigator")
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in
                            guard expectedLocation == nil else { return }
                            following = false; speechNavigation = false
                        })
                    }
                }
            }
            if session.loading {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("正在打开书籍…").font(.headline)
                    Text("正在准备原书与阅读位置").font(.subheadline)
                }.padding(24).background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
                .accessibilityElement(children: .combine)
            }
            if let error = session.error {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle").font(.title2).accessibilityHidden(true)
                    Text("书籍打开失败").font(.title3.weight(.semibold))
                    Text(error).font(.callout).multilineTextAlignment(.center)
                    Text("阅读位置和摘记已保留。可重试，或返回书架通过修书补齐文件。")
                        .font(.footnote).foregroundStyle(Theme.ink3)
                    Button("重试") { persist(); ready = false; retry = UUID() }.buttonStyle(.borderedProminent)
                }
                .padding(24).frame(maxWidth: 500)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
                .padding(20)
            }
        }
        .overlay(alignment: .topLeading) {
            #if DEBUG
            if UIReview.isolated {
                // 网页无障碍坐标会持续跳动。UI 测试改读这个稳定页码，阅读栏位置仍用网页视图本身的 frame。
                // 只占左上角 8 点，避免挡住翻页点击。
                Text("·")
                    .font(.system(size: 4))
                    .foregroundStyle(Color(hex: palette.background))
                    .frame(width: 8, height: 8)
                    .accessibilityIdentifier("reader.epubPage")
                    .accessibilityLabel(epubPageToken.isEmpty ? "未分页" : epubPageToken)
                    .allowsHitTesting(false)
            }
            #endif
        }
        .overlay(alignment: .bottom) {
            if autoTurn > 0 && !chrome && !audioActive && ready && session.error == nil {
                ReaderAutoTurnBadge(seconds: $autoTurn).padding(.bottom, footerHeight + 20)
            }
        }
        .task(id: autoTurn) {
            guard autoTurn > 0 else { return }
            chrome = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(autoTurn)) } catch { return }
                // 打开工具栏、正在划线或在听书时暂停翻页
                guard !chrome, draft == nil, !(audioActive && model.player.playing) else { continue }
                pageForward = UUID()
            }
        }
        .overlay {
            VStack(spacing: 0) {
                if chrome || session.error != nil || session.loading { topBar }
                Spacer(minLength: 88)
                if chrome && ready && session.error == nil {
                    ReaderToolsPanel { bottomBar }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            if !listeningExpanded { menuHeight = height }
                        }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if !chrome && ready && session.error == nil {
                if mappedChapter && !readingCounts.isEmpty {
                    ReaderProgressFooter(progress: readingProgress, foreground: Color(hex: palette.secondary))
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
                } else {
                    ReaderStatusLine(foreground: Color(hex: palette.secondary))
                        .padding(.bottom, 6)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("reader.statusLine")
                }
            }
        }
        .overlay { ReadingEyeComfortOverlay() }
        .foregroundStyle(Theme.ink)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
        .persistentSystemOverlays(hideHomeIndicator ? .hidden : .automatic)
        .keepScreenAwake()
        .accessibilityAction(named: "显示阅读工具") { chrome = true }
        .onAppear { visible = true; updateVisibility() }
        .task(id: retry) { await open() }
        .onDisappear {
            visible = false; updateVisibility(); persist(); model.readerClosed(book.id)
            locationTask?.cancel(); jumpTask?.cancel(); speechTask?.cancel(); startSpeechTask?.cancel(); searchTask?.cancel()
            visibleEndTask?.cancel(); speechPageTask?.cancel(); locationGeneration = UUID()
            session.close()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { persist() }
            else { refreshSpeech(playing: model.player.playing, chapter: model.player.chapter, position: model.player.position, reconcile: following) }
        }
        .onChange(of: sheet) { previous, value in
            updateVisibility()
            if value == nil {
                refreshSpeech(playing: model.player.playing, chapter: model.player.chapter, position: model.player.position,
                              reconcile: previous == .player)
            }
        }
        .task(id: annotationKey) { await refreshAnnotations() }
        .onChange(of: model.publicationGeneration[book.id]) { _, _ in
            locationTask?.cancel(); jumpTask?.cancel(); speechTask?.cancel(); startSpeechTask?.cancel(); searchTask?.cancel()
            visibleEndTask?.cancel(); speechPageTask?.cancel(); locationGeneration = UUID()
            ready = false; sheet = nil; draft = nil; session.close(); retry = UUID()
        }
        .onChange(of: convert) { _, _ in
            persist(); ready = false; session.close(); retry = UUID()
        }
        .onChange(of: model.readerJump) { _, jump in
            guard let jump, jump.id == book.id, session.bridge != nil else { return }
            handleReaderJump(jump)
        }
        .onReceive(model.player.$playing.combineLatest(model.player.$chapter, model.player.$position).receive(on: DispatchQueue.main)) { _ in
            if model.player.playing { pausedMark = false }
            refreshSpeech(playing: model.player.playing, chapter: model.player.chapter, position: model.player.position)
        }
        .onReceive(model.player.followPublisher.receive(on: DispatchQueue.main)) { _ in
            turnSpeechPageIfNeeded()
        }
        .onChange(of: layout.fontOverride) { _, _ in fonts = ReadiumFontProvider.files() }
        .onReceive(model.$selectedBook) { selected in
            guard selected?.id == book.id, session.publication != nil, let jump = model.readerJump, jump.id == book.id else { return }
            handleReaderJump(jump)
        }
        .sheet(item: $sheet, onDismiss: {
            fonts = ReadiumFontProvider.files()
            updateVisibility()
        }) { value in
            Group {
                switch value {
                case .preferences:
                    NavigationStack { displaySettings }
                case .contents: NavigationStack { contentsView }
                case .player: PlayerView(player: model.player, fromReader: true)
                case .search:
                    NavigationStack {
                        ContentsView(book: book, chapters: book.chapters, currentChapter: chapter,
                                     bookmarks: entry?.bookmarks ?? [], startsSearching: true,
                                     onTarget: { target in jumpTo(target, search: true); sheet = nil }) { c, p in
                            jumpTo(chapter: c, position: p); sheet = nil
                        }
                    }
                case .annotation: annotationPanel
                case .note:
                    if let draft {
                        NoteEditor(quote: draft.text, text: draft.note ?? "") { note in
                            var changed = draft; changed.note = note.isEmpty ? nil : note
                            saveAnnotation(changed)
                        }
                    }
                }
            }
            .environmentObject(model).tint(Theme.accent)
            .presentationDetents([.large]).presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var displaySettings: some View {
        if fixedLayout {
            ReaderDisplaySettings(title: "显示设置") {
                Form {
                    Picker("纸色", selection: layout.$paper) {
                        Text("跟随主题").tag(ReaderPaper.followTheme)
                        ForEach(ReaderPaper.choices(selected: layout.paper)) { paper in
                            Text(L(paper.name)).tag(paper.rawValue)
                        }
                    }
                    Toggle("浅纸常亮", isOn: layout.$alwaysLight)
                    if !layout.scrolling {
                        Toggle("宽屏自动双页", isOn: $doublePage)
                    }
                }
                .scrollContentBackground(.hidden)
            }
        } else {
            ReadingPreferencesView(showsPreview: false,
                                   footerNote: "简繁转换仅作用于显示，摘记保存原文位置。")
        }
    }

    private var topBar: some View {
        let marked = entry?.bookmarks.contains { $0.chapter == chapter && $0.position == position } == true
        return ReaderTopBar(title: book.title, detail: title == book.title ? "" : title,
                            onBack: { persist(); dismiss() },
                            bookmark: .init(marked: marked, isEnabled: ready && mappedChapter, perform: toggleBookmark),
                            paper: .init(isDark: isDarkPaper, perform: { Haptics.selection(); toggleNightMode() })) {
            ReaderMoreMenu(book: book, progress: entry?.progress ?? .init(),
                           autoTurn: layout.scrolling || fixedLayout ? nil : $autoTurn)
        } supplement: {
            EmptyView()
        }
    }
    private func toggleBookmark() {
        Haptics.selection()
        let text = book.chapters.indices.contains(chapter) ? Sentence.split(book.chapters[chapter].text).dropFirst(position).first?.text ?? "" : ""
        model.bookmark(book.id, chapter: chapter, position: position, excerpt: text,
                       locator: originalLocation, revision: session.bridge?.revision, generation: sessionEpoch)
    }
    private var listeningContext: ReaderListeningContext? {
        guard audioActive || readingCounts.contains(where: { $0 > 0 }) else { return nil }
        return ReaderListeningContext(
            player: model.player, bookID: book.id,
            current: ready && expectedLocation == nil && session.bridge != nil
                ? .init(chapter: chapter, position: position) : nil,
            saved: entry?.listeningProgress, preparing: preparingSpeech,
            follow: mappedChapter && speechCanHighlight
                ? .init(enabled: following, highlighted: !speechDecorations.isEmpty, toggle: toggleSpeechFollowing) : nil,
            start: startSpeech, openPlayer: { sheet = .player }
        )
    }

    private var bottomBar: some View {
        let mapped = mappedChapter && !readingCounts.isEmpty
        return ReaderBottomMenu(progress: mapped ? readingProgress : nil, listening: listeningContext,
                                listeningExpanded: $listeningExpanded) {
            if mapped && readingCounts.count > 1 {
                ChapterScrubber(chapter: chapter, count: readingCounts.count, isPDF: false,
                                onStep: { delta in
                                    // TY-20：边界步进不触发跳转，避免把本章重读到第 0 句。
                                    let target = chapter + delta
                                    guard readingCounts.indices.contains(target) else { return }
                                    jumpTo(chapter: target, position: 0)
                                },
                                onCommit: { jumpTo(chapter: $0, position: 0) })
            }
        } actions: { listen in
            ReaderMenuActions(
                listening: audioActive,
                contents: { contentsMode = 0; sheet = .contents }, search: openBookSearch,
                listen: listen,
                notes: { contentsMode = 2; sheet = .contents }, preferences: { sheet = .preferences }
            )
        }
    }

    private func toggleSpeechFollowing() {
        if following {
            following = false
            speechNavigation = false
            speechDecorations = []
        } else if model.player.playing {
            following = true
            refreshSpeech(playing: true, chapter: model.player.chapter, position: model.player.position, reconcile: true)
        } else {
            jumpTo(ReadiumSpeechBridge.sentence(book: book, chapter: model.player.chapter, position: model.player.position), follow: true)
        }
    }
    private func toggleNightMode() {
        let prefs = layout.rendered(allowsEdition: !fixedLayout)
        if isDarkPaper {
            layout.paper = dayPaper ?? (prefs.kind.dark ? ReaderPaper.terracotta.rawValue : layout.paper)
            dayPaper = nil
            if isDarkPaper { layout.alwaysLight = true }
        } else {
            dayPaper = layout.paper
            layout.paper = ReaderPaper.night.rawValue
        }
    }
    private func openBookSearch() {
        following = false
        sheet = .search
    }

    private var contentsView: some View {
        List {
            EditorialIntro(title: "目录与摘记", detail: book.title, eyebrow: "阅读导航")
            Button("搜索书内文字") { openBookSearch() }.accessibilityIdentifier("reader.contentsSearch")
            SegmentedBar(options: [0, 1, 2], selection: contentsMode,
                         title: { ["目录", "书签", "摘记"][$0] }, onSelect: { contentsMode = $0 })
                .listRowBackground(Color.clear)
            if contentsMode == 0 {
            if !session.contents.isEmpty {
                ForEach(session.contents) { item in
                    let current = session.contents.first(where: { session.map?.chapter(for: $0.link.href) == chapter })?.id == item.id
                    Button {
                        navigateLink(item.link)
                        sheet = nil
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(item.link.title ?? item.link.href).font(Theme.serif(17))
                                .foregroundStyle(current ? Theme.clayDeep : Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: Theme.space2)
                            if current { SealDot(text: "在读") }
                        }.padding(.leading, CGFloat(min(item.depth, 8)) * Theme.space3).padding(.vertical, Theme.space2).frame(minHeight: Theme.rowMinHeight)
                    }
                    .listRowBackground(current ? Theme.claySoft : Theme.surface)
                }
            } else {
                ForEach(book.chapters.indices, id: \.self) { index in
                    Button { jumpTo(chapter: index, position: 0); sheet = nil } label: {
                        HStack {
                            Text(book.chapters[index].title).font(Theme.serif(17)).foregroundStyle(index == chapter ? Theme.clayDeep : Theme.ink)
                            Spacer()
                            if index == chapter { SealDot(text: "在读") }
                        }.frame(minHeight: Theme.rowMinHeight)
                    }
                        .disabled(session.map?.href(for: index) == nil)
                }
            }
            }
            if contentsMode == 1 { Section("书签") {
                if entry?.bookmarks.isEmpty != false {
                    EditorialNotice(title: "还没有书签", detail: "轻点阅读页右上角的书签，记住当前的位置。")
                }
                ForEach(entry?.bookmarks ?? []) { mark in
                    Button(mark.excerpt) { jumpTo(.init(mark)); sheet = nil }
                        .swipeActions { Button("删除", role: .destructive) { model.removeBookmark(book.id, id: mark.id) } }
                }
            } }
            if contentsMode == 2 { Section("摘记") {
                if !unresolvedAnnotations.isEmpty {
                    EditorialNotice(title: "部分标注尚未定位", detail: "有 \(unresolvedAnnotations.count) 条原文与笔记已保留。可稍后重试定位。")
                }
                NotesList(entryID: book.id, unresolvedIDs: Set(unresolvedAnnotations)) { note in jumpTo(.init(note)); sheet = nil }
            } }
        }
        .editorialList()
        .accessibilityIdentifier("reader.epubContents")
        .navigationTitle("目录与摘记").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } }
    }
    @MainActor private func open() async {
        ready = false; mappedChapter = false; locationPrecisionLimited = false; notifiedPrecisionLimit = false
        speechDecorations = []; searchDecorations = []; pendingSearch = nil; speechNavigation = false; speechReconcilePending = false
        visibleNativeEnd = nil; visibleSpeechChapter = nil; speechTurnAttempt = nil
        locationTask?.cancel(); jumpTask?.cancel(); speechTask?.cancel(); startSpeechTask?.cancel(); searchTask?.cancel()
        visibleEndTask?.cancel(); speechPageTask?.cancel(); locationGeneration = UUID()
        request = nil; expectedLocation = nil; expectedChapter = nil; expectedOriginal = nil
        updateVisibility()
        do {
            sessionEpoch = model.publicationGeneration[book.id]
            let stored = entry?.displayProgress ?? .init()
            let jump = model.readerJump.flatMap { $0.id == book.id ? $0 : nil }
            following = model.shouldFollowSpeech(onOpening: book.id)
            pausedMark = following && !model.player.playing
            let initialTarget = following ? LocatorTarget(chapter: model.player.chapter, position: model.player.position) : jump?.target
            pendingJump = jump.map { ($0.chapter, $0.position) }
            chapter = stored.chapter; position = stored.position
            readingCounts = counts
            await session.open(book: book, store: try model.publicationStore(), progress: stored, counts: readingCounts,
                               target: initialTarget, displayMode: convert)
            guard !Task.isCancelled, session.publication != nil else { return }
            expectedLocation = session.initialLocation; expectedChapter = session.initialChapter
            // 打开原书期间可能已换句，等首屏导航确认后再按最新光标对齐。
            speechReconcilePending = following && model.player.playing
            expectedOriginal = session.initialOriginal; originalLocation = session.initialOriginal
            if let latest = model.readerJump, latest.id == book.id, latest != jump { handleReaderJump(latest) }
            await refreshAnnotations()
            refreshSpeech(playing: model.player.playing, chapter: model.player.chapter, position: model.player.position)
        } catch { session.error = error.localizedDescription }
    }
    private func navigateLink(_ link: ReadiumShared.Link) {
        following = false
        guard let bridge = session.bridge else { return }
        jumpTask?.cancel()
        jumpTask = Task { @MainActor in
            guard let result = await bridge.resolve(link: link), let locator = try? await bridge.displayLocator(result.locator, mode: convert), !Task.isCancelled, session.bridge === bridge else { return }
            speechNavigation = false; pendingSearch = nil
            expectedLocation = locator; expectedOriginal = result.locator
            expectedChapter = bridge.map?.chapter(for: locator.href.string)
            request = .init(locator: locator)
        }
    }
    private func handleReaderJump(_ jump: AppModel.ReaderJump) {
        // 播放器收起时会再次核对实时光标，不再并发投递一个可能已过期的普通跳转。
        if jump.followsSpeech, model.player.book?.id == book.id, model.player.playing {
            model.readerJump = nil
            following = true
            refreshSpeech(playing: true, chapter: model.player.chapter, position: model.player.position, reconcile: true)
        } else {
            jumpTo(jump.target, explicit: true, follow: jump.followsSpeech)
        }
    }
    private func jumpTo(chapter: Int, position: Int, explicit: Bool = false) {
        jumpTo(.init(chapter: chapter, position: position), explicit: explicit)
    }
    private func jumpTo(_ target: LocatorTarget, explicit: Bool = false, search: Bool = false, follow: Bool = false) {
        following = follow && model.player.book?.id == book.id
        // 手动跳转即脱离跟读：暂停时没有新的朗读回调，旧高亮要在这里撤掉。
        if !following { speechDecorations = []; pausedMark = false }
        guard let bridge = session.bridge else { return }
        jumpTask?.cancel()
        jumpTask = Task { @MainActor in
            do {
                let resolved = try await bridge.resolve(target)
                let locator = try await bridge.displayLocator(resolved.locator, mode: convert)
                try Task.checkCancellation()
                guard session.bridge === bridge else { return }
                guard let locator else { throw ReaderError.message("无法定位所选原文，标注已保留。") }
                var hitDecoration: Decoration?
                if search, target.textRange != nil, resolved.precise, let hit = try await bridge.displayLocator(resolved.locator, mode: convert, requireRange: true) {
                    hitDecoration = Decoration(id: "search-hit", locator: hit, style: ReadiumAnnotations.style(color: "yellow", kind: "background"))
                }
                try Task.checkCancellation()
                guard session.bridge === bridge else { return }
                speechNavigation = false; pendingSearch = hitDecoration
                expectedOriginal = resolved.locator; expectedLocation = locator; expectedChapter = resolved.target.chapter
                if explicit { pendingJump = (target.chapter, target.position) }
                request = .init(locator: locator)
                if following {
                    pausedMark = !model.player.playing
                    refreshSpeech(playing: model.player.playing, chapter: model.player.chapter, position: model.player.position)
                }
            } catch is CancellationError {} catch { model.message = error.localizedDescription }
        }
    }
    private func pageToken(for locator: ReadiumShared.Locator) -> String {
        let href = PublicationMap.normalized(locator.href.string) ?? locator.href.string
        // 用原始 JSON 读 domRange：经合法性校验的定位器可能因 position < 1 被整条丢掉，
        // 那时页码标记会退回旧口径，同一章翻页时不再变化，UI 回归会误判成「没有翻页」。
        let start = StoredLocator.rawJSON(locator)?.object?["locations"]?.object?["domRange"]?.object?["start"]?.object
        if let selector = start?["cssSelector"]?.string, !selector.isEmpty {
            // 同一段跨页时选择器不变，字符偏移会变。40 字一档，避开首字可见性的来回跳动。
            let offset = (start?["charOffset"]?.int ?? 0) / 40
            return "page|\(href)|\(selector)|\(offset)"
        }
        let position = locator.locations.position.map(String.init) ?? "-"
        let bucket = Int(((locator.locations.progression ?? 0) * 50).rounded())
        return "page|\(href)#\(position)@\(bucket)"
    }
    private func locationChanged(resource: Int?, locator: ReadiumShared.Locator, confirmedRequest: UUID?) {
        guard session.error == nil, let bridge = session.bridge else { return }
        if expectedLocation != nil, let request, confirmedRequest != request.id { return }
        if let expectedLocation, PublicationMap.normalized(expectedLocation.href.string) != PublicationMap.normalized(locator.href.string) { return }
        let page = pageToken(for: locator)
        if epubPageToken != page { epubPageToken = page }
        locationTask?.cancel()
        let token = UUID(); locationGeneration = token
        let pending = expectedOriginal, mode = convert
        locationTask = Task { @MainActor in
            do {
                let input = StoredLocator.readium(pending) ?? locator
                let result = try await bridge.reverse(input, chapterHint: expectedChapter ?? chapter,
                                                      displayMode: pending == nil ? mode : "none")
                try Task.checkCancellation()
                guard locationGeneration == token, session.bridge === bridge else { return }
                mappedChapter = result.status != .unresolved
                locationPrecisionLimited = result.precisionLimited
                if locationPrecisionLimited, !notifiedPrecisionLimit {
                    notifiedPrecisionLimit = true
                    model.notify(String(localized: "本章内容较大，可正常阅读；精确定位、简繁转换和进度保存暂不可用。"))
                }
                currentTitle = locator.title
                guard mappedChapter else {
                    // TY-15：无映射插页不覆盖上一个可靠坐标，但已确认的跳转预期必须在此释放，
                    // 否则后续正文翻页会被旧请求过滤，位置不再保存。
                    pendingSearch = nil
                    expectedLocation = nil; expectedChapter = nil; expectedOriginal = nil
                    if let pendingJump, let jump = model.readerJump, jump.id == book.id,
                       jump.chapter == pendingJump.chapter, jump.position == pendingJump.position { model.readerJump = nil }
                    pendingJump = nil
                    ready = true; updateVisibility(); return
                }
                chapter = result.target.chapter; position = result.target.position
                originalLocation = result.locator
                if let pendingSearch { showSearch(pendingSearch); self.pendingSearch = nil }
                expectedLocation = nil; expectedChapter = nil; expectedOriginal = nil
                if let pendingJump, let jump = model.readerJump, jump.id == book.id,
                   jump.chapter == pendingJump.chapter, jump.position == pendingJump.position { model.readerJump = nil }
                pendingJump = nil
                if !ready { model.recordActivity(.reading, for: book.id) }
                ready = true; updateVisibility(); persist()
                // 前进若因前一次跳转在途而暂缓，位置确认后再核对一次。
                if following, ReadiumSpeechNavigation.shouldReconcile(
                    force: speechReconcilePending, speechChapter: model.player.chapter, readingChapter: chapter) {
                    refreshSpeech(playing: model.player.playing, chapter: model.player.chapter, position: model.player.position)
                }
            } catch is CancellationError {} catch { model.message = error.localizedDescription }
        }
    }
    private func navigationFailed(requestID: UUID, silent: Bool, message: String) {
        if request?.id == requestID {
            request = nil
            expectedLocation = nil
            expectedChapter = nil
            expectedOriginal = nil
            pendingSearch = nil
            speechNavigation = false
            if let pendingJump, let jump = model.readerJump, jump.id == book.id,
               jump.chapter == pendingJump.chapter, jump.position == pendingJump.position {
                model.readerJump = nil
            }
            pendingJump = nil
            if silent { speechTurnAttempt = nil }
        }
        // 自动跟读翻页在 Readium 忙态下偶尔失败时静默恢复；用户主动跳章失败且书已打开时改用轻提示，
        // 绝不在已打开的正文上弹出「EPUB 打开失败」遮罩。
        guard !silent else { return }
        if session.publication != nil {
            model.message = message
        } else {
            session.error = message
            updateVisibility()
        }
    }
    private func persist() {
        guard ready, mappedChapter, !locationPrecisionLimited, !following, !speechNavigation, expectedLocation == nil, session.error == nil else { return }
        // 与 ReaderView.persist 共用 sync.update / TextAnchor / KVS / 1200ms catalog 防抖。
        model.saveProgress(book.id, chapter: chapter, position: position, locator: originalLocation, revision: session.bridge?.revision, generation: sessionEpoch)
    }
    private var annotationKey: Int {
        var hasher = Hasher()
        hasher.combine(convert)
        hasher.combine(session.publication != nil)
        let notes = entry?.notes ?? []
        hasher.combine(notes.count)
        for item in notes {
            hasher.combine(item.id)
            hasher.combine(item.chapter)
            hasher.combine(item.start)
            hasher.combine(item.end)
            hasher.combine(item.text)
            hasher.combine(item.note)
            hasher.combine(item.color)
            hasher.combine(item.style)
            hasher.combine(item.publicationRevision)
            hasher.combine(item.locatorVersion)
            hasher.combine(item.locator != nil)
        }
        return hasher.finalize()
    }
    @MainActor private func refreshAnnotations() async {
        guard let bridge = session.bridge else { return }
        let key = annotationKey
        do {
            let batch = try await ReadiumAnnotations.decorations(entry?.notes ?? [], bridge: bridge, mode: convert)
            try Task.checkCancellation()
            guard key == annotationKey, session.bridge === bridge else { return }
            decorations = batch.decorations; unresolvedAnnotations = batch.unresolved
        } catch is CancellationError {} catch { model.message = error.localizedDescription }
    }
    private func selection(_ locator: ReadiumShared.Locator, action: ReadiumAnnotations.SelectionAction) {
        guard let bridge = session.bridge else { return }
        Task { @MainActor in
            do {
                let result = try await bridge.reverse(locator, chapterHint: chapter, displayMode: convert)
                guard visible, session.bridge === bridge, sessionEpoch == model.publicationGeneration[book.id] else { return }
                guard result.precise, let raw = result.locator else { throw ReaderError.message("选区无法与原文精确对齐，请重新选择。") }
                let target = result.target
                if action == .bookmark {
                    model.bookmark(book.id, chapter: target.chapter, position: target.position, excerpt: target.text ?? "",
                                   locator: raw, revision: bridge.revision, generation: sessionEpoch)
                } else {
                    draft = Highlight(chapter: target.chapter, start: target.position, end: target.end ?? target.position,
                                      text: target.text ?? "", anchor: target.anchor, locator: raw,
                                      locatorVersion: LocatorBridge.version, publicationRevision: bridge.revision,
                                      color: ReaderMark.newColor(UserDefaults.standard.string(forKey: "highlight.lastColor")),
                                      style: UserDefaults.standard.string(forKey: "highlight.lastStyle") ?? "background")
                    sheet = action == .note ? .note : .annotation
                }
            } catch { model.message = error.localizedDescription }
        }
    }
    private func activateDecoration(_ id: String) {
        guard let item = entry?.notes.first(where: { $0.id.uuidString == id }) else { return }
        draft = item; sheet = .annotation
    }
    @ViewBuilder private var annotationPanel: some View {
        if let draft {
            SelectionPanel(text: draft.text, existing: entry?.notes.first { $0.id == draft.id },
                           canExtendBack: false, canExtendForward: false, tint: Theme.ink,
                           paper: Theme.surface, accent: Theme.clayDeep,
                           onMark: { color, style in var changed = draft; changed.color = color; changed.style = style; saveAnnotation(changed) },
                           onRemove: { model.removeHighlight(book.id, id: draft.id); sheet = nil },
                           onNote: { sheet = .note },
                           onListen: {
                               following = true
                               model.startListening(book, showPlayer: false, from: .init(chapter: draft.chapter, position: draft.start))
                               sheet = .player
                           },
                           onCopy: { UIPasteboard.general.string = draft.text }, onExtend: { _ in }, onClose: { sheet = nil })
        }
    }
    private func saveAnnotation(_ highlight: Highlight) {
        guard sessionEpoch == model.publicationGeneration[book.id] else { return }
        if entry?.notes.contains(where: { $0.id == highlight.id }) == true { model.updateHighlight(book.id, highlight) }
        else { model.addHighlight(book.id, highlight) }
        sheet = nil
    }
    private func startSpeech(at saved: ReadingProgress?) {
        guard !preparingSpeech else { return }
        if let saved {
            following = false
            speechCanHighlight = true
            model.startListening(book, showPlayer: false, from: saved)
            return
        }
        guard ready, expectedLocation == nil, let bridge = session.bridge else {
            model.message = L("正在准备阅读位置")
            return
        }
        preparingSpeech = true
        startSpeechTask = Task { @MainActor in
            defer { preparingSpeech = false }
            do {
                await locationTask?.value
                try Task.checkCancellation()
                let progress = try await ReadiumSpeechBridge.start(visible: originalLocation, chapter: chapter, position: position, bridge: bridge)
                try Task.checkCancellation()
                guard visible, session.bridge === bridge, sessionEpoch == model.publicationGeneration[book.id] else { return }
                following = mappedChapter
                speechCanHighlight = true
                model.startListening(book, showPlayer: false, from: progress)
            } catch is CancellationError {} catch { model.message = error.localizedDescription }
        }
    }
    private func refreshSpeech(playing: Bool, chapter c: Int, position p: Int, reconcile: Bool = false) {
        speechTask?.cancel()
        audioActive = model.player.book?.id == book.id
        if reconcile { speechReconcilePending = true }
        // 暂停会撤掉高亮；暂停中主动回到朗读处时例外，标出将要继续的那一句。
        guard playing || (following && pausedMark), audioActive, let bridge = session.bridge else {
            speechDecorations = []; speechReconcilePending = false
            return
        }
        if !following { speechReconcilePending = false }
        let mode = convert
        speechTask = Task { @MainActor in
            do {
                let (result, locator, mark) = try await ReadiumSpeechBridge.playback(chapter: c, position: p, bridge: bridge, mode: mode)
                try Task.checkCancellation()
                guard visible, session.bridge === bridge, sessionEpoch == model.publicationGeneration[book.id] else { return }
                speechDecorations = following ? (mark.map { [$0] } ?? []) : []
                speechCanHighlight = mark != nil
                if mark == nil { following = false; speechNavigation = false }
                let force = speechReconcilePending
                let shouldReconcile = ReadiumSpeechNavigation.shouldReconcile(
                    force: force, speechChapter: result.target.chapter, readingChapter: chapter)
                // 普通句内进度只更新高亮；页末翻页统一交给 turnSpeechPageIfNeeded。
                if following, playing, sheet != .player, scenePhase == .active, shouldReconcile,
                   ready, expectedLocation == nil {
                    var destination = locator
                    var original = result.locator
                    if let offset = model.player.followOffset,
                       let page = try await ReadiumSpeechBridge.pageLocator(chapter: c, offset: offset, bridge: bridge, mode: mode) {
                        destination = page.display
                        original = page.original ?? original
                    }
                    try Task.checkCancellation()
                    guard following, sheet != .player, scenePhase == .active,
                          model.player.book?.id == book.id, model.player.playing else { return }
                    speechPageTask?.cancel()
                    speechNavigation = true
                    speechReconcilePending = false
                    expectedOriginal = original; expectedLocation = destination; expectedChapter = result.target.chapter
                    request = .init(locator: destination, silentOnFailure: true)
                }
            } catch is CancellationError {} catch {
                speechDecorations = []; speechCanHighlight = false; following = false; speechNavigation = false
            }
        }
    }
    /// 当前页最后一个可见字的原生偏移。朗读光标越过它时立刻翻页。
    private func noteVisibleEnd(_ point: JSONValue, _ href: String) {
        visibleEndTask?.cancel()
        let mode = convert
        visibleEndTask = Task { @MainActor in
            guard let bridge = session.bridge else { return }
            do {
                guard let end = try await bridge.nativePageEnd(href: href, pageEnd: point, mode: mode) else { return }
                try Task.checkCancellation()
                guard session.bridge === bridge else { return }
                visibleSpeechChapter = end.chapter
                visibleNativeEnd = end.offset
                if let offset = model.player.followOffset, model.player.chapter == end.chapter, offset < end.offset {
                    speechTurnAttempt = nil
                }
                turnSpeechPageIfNeeded()
            } catch is CancellationError {} catch {}
        }
    }
    private func turnSpeechPageIfNeeded() {
        guard following, sheet != .player, scenePhase == .active,
              model.player.book?.id == book.id, model.player.playing,
              let offset = model.player.followOffset,
              let end = visibleNativeEnd, let pageChapter = visibleSpeechChapter,
              model.player.chapter == pageChapter,
              let bridge = session.bridge else { return }
        guard ReadiumSpeechNavigation.shouldTurnPage(
            offset: offset, visibleEnd: end, attemptedEnd: speechTurnAttempt?.end,
            navigationPending: expectedLocation != nil) else { return }
        speechTurnAttempt = (end, offset)
        let mode = convert
        speechPageTask?.cancel()
        speechPageTask = Task { @MainActor in
            var submitted = false
            defer {
                // 定位失败或被取消时允许下一次光标事件重试；已提交则等导航失败回调清理。
                if !submitted, speechTurnAttempt?.end == end, speechTurnAttempt?.offset == offset {
                    speechTurnAttempt = nil
                }
            }
            do {
                guard let page = try await ReadiumSpeechBridge.pageLocator(chapter: pageChapter, offset: offset, bridge: bridge, mode: mode) else { return }
                try Task.checkCancellation()
                guard following, sheet != .player, scenePhase == .active,
                      model.player.book?.id == book.id, model.player.playing,
                      model.player.chapter == pageChapter, session.bridge === bridge,
                      let currentOffset = model.player.followOffset, currentOffset >= end,
                      visibleNativeEnd == end, visibleSpeechChapter == pageChapter,
                      expectedLocation == nil else { return }
                speechNavigation = true
                expectedOriginal = page.original
                expectedLocation = page.display
                expectedChapter = pageChapter
                request = .init(locator: page.display, silentOnFailure: true)
                submitted = true
            } catch is CancellationError {} catch {}
        }
    }
    private func showSearch(_ decoration: Decoration) {
        searchTask?.cancel(); searchDecorations = [decoration]
        searchTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)); try Task.checkCancellation(); searchDecorations = [] }
            catch {}
        }
    }
    private func updateVisibility() {
        model.setReadingSurface(book.id, visible: visible && ready && session.error == nil && sheet != .player)
    }
}

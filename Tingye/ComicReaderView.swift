import SwiftUI
import ImageIO
import Pow

/// 漫画模式（参照 PureLibro）：左→右翻页、右→左（日漫）、上下条漫三种；轻点中间显示工具栏，双击放大。
/// 每页对应一个章节，进度按页保存，与书籍的「章 + 句」进度、iCloud 同步一致。
struct ComicReaderView: View {
    let book: Book
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(GeneralSettings.hideHomeIndicatorKey) private var hideHomeIndicator = true
    /// 每部漫画单独记住阅读方式；没设置过的用「漫画默认阅读方式」。
    @State private var mode: String
    init(book: Book) {
        self.book = book
        _mode = State(initialValue: ComicPreset.mode(for: book.id))
    }
    @State private var page = 0
    @State private var chrome = false
    @State private var menuHeight: CGFloat = 210
    @State private var showingPages = false
    @State private var pagesGrid = false
    @State private var ocrItem: OCRScanItem?
    @State private var showingServerSync = false
    @State private var showingHelp = false
    @State private var onlyBookmarks = false
    @State private var pageJumpRevision = 0
    /// 打开本书时的内容代际；同 ID 换书后旧页码保存会被 AppModel 拒绝。
    @State private var sessionEpoch: UUID?
    /// TY-19：恢复跳转完成前暂停可见页回写，避免中间页覆盖目标页。
    @State private var restoring = false
    @State private var stripHeight: CGFloat = 0
    /// 内容版本：同 ID 换源时让图片缓存失效并重载。
    private var contentVersion: String { model.publicationGeneration[book.id]?.uuidString ?? "" }
    private var bookmarks: [Bookmark] { model.entries.first(where: { $0.id == book.id })?.bookmarks ?? [] }
    private var marked: Bool { bookmarks.contains { $0.chapter == page && $0.position == 0 } }
    private var directoryPages: [Int] {
        onlyBookmarks ? Array(Set(bookmarks.map(\.chapter))).filter { $0 >= 0 && $0 < count }.sorted() : Array(0..<count)
    }
    private var count: Int { book.chapters.count }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            // 漫画主题：漫画页底下铺网点 + 拟声词水印，阅读器本身也是一页漫画。
            if Theme.direction.isManga {
                MangaHalftoneField()
                MangaBackdropSfx()
            }
            if mode == "vertical" {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(0..<count, id: \.self) { index in
                                ComicPage(book: book, index: index, fit: .width, version: contentVersion)
                                    .id(index)
                                    .background {
                                        GeometryReader { geo in
                                            Color.clear.preference(key: ComicPageOffsetKey.self, value: [index: geo.frame(in: .named("comic.strip")).minY])
                                        }
                                    }
                            }
                        }
                    }
                    .coordinateSpace(.named("comic.strip"))
                    .onPreferenceChange(ComicPageOffsetKey.self) { offsets in visiblePageChanged(offsets) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stripHeight = $0 }
                    .onTapGesture { toggle() }
                    .onAppear {
                        restoring = true
                        proxy.scrollTo(page, anchor: .top)
                        releaseRestore()
                    }
                    .onChange(of: pageJumpRevision) { _, _ in
                        restoring = true
                        proxy.scrollTo(page, anchor: .top)
                        releaseRestore()
                    }
                }
                .padding(.bottom, chrome ? menuHeight + 12 : 0)
                .ignoresSafeArea(edges: chrome ? [] : .all)
            } else if mode == "double" {
                // 双页连看：每屏一对页（左偶右奇），page 记录该对的左页。
                let pairs = (count + 1) / 2
                TabView(selection: Binding(get: { min(page / 2, max(0, pairs - 1)) },
                                            set: { page = min($0 * 2, max(0, count - 1)) })) {
                    ForEach(0..<pairs, id: \.self) { p in
                        HStack(spacing: 0) {
                            ComicPage(book: book, index: p * 2, fit: .width, onTap: toggle, version: contentVersion)
                                .frame(maxWidth: .infinity)
                            if p * 2 + 1 < count {
                                ComicPage(book: book, index: p * 2 + 1, fit: .width, onTap: toggle, version: contentVersion)
                                    .frame(maxWidth: .infinity)
                            } else {
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                        .tag(p)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .padding(.bottom, chrome ? menuHeight + 12 : 0)
                .ignoresSafeArea(edges: chrome ? [] : .all)
            } else {
                TabView(selection: $page) {
                    ForEach(0..<count, id: \.self) { index in
                        ComicPage(book: book, index: index, fit: .page, onTap: toggle, version: contentVersion)
                            .tag(index)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .environment(\.layoutDirection, mode == "rtl" ? .rightToLeft : .leftToRight)
                .padding(.bottom, chrome ? menuHeight + 12 : 0)
                .ignoresSafeArea(edges: chrome ? [] : .all)
            }

            VStack(spacing: 0) {
                HStack(spacing: Theme.space3) {
                    Button { dismiss() } label: {
                        ThemeIcon(symbol: Icon.back, size: 24)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回")
                    VStack(alignment: .leading, spacing: Theme.space1) {
                        HStack(spacing: 8) {
                            Text(book.title).font(Theme.serif(20, relativeTo: .headline)).lineLimit(2)
                            if Theme.direction.isManga {
                                MangaSpeechBubble(text: Theme.direction.sfxWord, filled: true)
                            }
                        }
                        Text("\(page + 1) / \(count) 页 · \(modeLabel)")
                            .font(Theme.serif(17)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 与文字阅读页一致：书签放顶栏，底栏只放打开面板与切换方式
                    Button {
                        Haptics.selection()
                        model.bookmark(book.id, chapter: page, position: 0, excerpt: "第 \(page + 1) 页", generation: sessionEpoch)
                    } label: {
                        ThemeIcon(symbol: Icon.bookmark(marked), size: 24)
                            .foregroundStyle(marked ? Theme.accent : Theme.ink)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                            .id(marked)
                            .transition(marked ? .movingParts.pop(Theme.accent) : .identity)
                            .animation(.easeOut(duration: 0.25), value: marked)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(marked ? "移除本页书签" : "为本页添加书签")
                    .accessibilityAddTraits(marked ? .isSelected : [])
                    .accessibilityIdentifier("comic.bookmark")
                    Menu {
                        Button { onlyBookmarks = true; showingPages = true } label: { Label("查看书签", systemImage: Icon.bookmark(false)) }
                        Button { showingHelp = true } label: { Label("阅读操作说明", systemImage: Icon.help) }
                    } label: {
                        ThemeIcon(symbol: Icon.more, size: 24).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("更多漫画操作")
                }
                .padding(Theme.space3)
                .readingControlSurface(illustrated: true)
                Spacer(minLength: 88)
                ViewThatFits(in: .vertical) {
                    pageMenu.fixedSize(horizontal: false, vertical: true)
                    ScrollView { pageMenu }
                }
                .readerMenuSurface()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { menuHeight = $0 }
            }
            .foregroundStyle(Theme.ink)
            .opacity(chrome ? 1 : 0)
            .allowsHitTesting(chrome)
            .accessibilityHidden(!chrome)
        }
        .overlay { ReadingEyeComfortOverlay() }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(!chrome)
        .persistentSystemOverlays(hideHomeIndicator ? .hidden : .automatic)
        .keepScreenAwake()
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: chrome)
        .sheet(isPresented: $showingPages) { pageDirectory }
        .sheet(item: $ocrItem) { item in OCRScanView(image: item.image) }
        .sheet(isPresented: $showingServerSync) {
            ServerSyncView(bookTitle: book.title, currentPage: page) { goToPage($0) }
        }
        .alert("漫画阅读操作", isPresented: $showingHelp) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(mode == "vertical" ? "上下滑动阅读，轻点画面显示或收起工具。底部页码条和页面目录都可以跳到指定页。" : "左右滑动翻页，轻点画面显示或收起工具。双击或双指可以放大画面，底部可切换日漫方向。")
        }
        .accessibilityAction(named: "显示阅读工具") { chrome = true }
        .onAppear {
            model.setReadingSurface(book.id, visible: true)
            sessionEpoch = model.publicationGeneration[book.id]
            if !applyReaderJump(model.readerJump) {
                let saved = model.entries.first { $0.id == book.id }?.progress.chapter ?? 0
                restorePage(saved)
            }
        }
        .onChange(of: model.readerJump) { _, jump in _ = applyReaderJump(jump) }
        .onChange(of: page) { _, value in
            model.saveProgress(book.id, chapter: value, position: 0, generation: sessionEpoch)
            BookImages.prefetch(book: book, around: value, version: contentVersion)
        }
        .onChange(of: mode) { _, value in
            ComicPreset.save(value, for: book.id)
            if value == "vertical" { restoring = true; releaseRestore() }
        }
        .onDisappear {
            model.setReadingSurface(book.id, visible: false)
            BookImages.stopPrefetch()
        }
    }
    private var pageMenu: some View {
        ReaderBottomMenu(progress: ReaderProgress(page: page, count: count)) {
            if count > 1 {
                ChapterScrubber(chapter: page, count: count, isPDF: true, reversed: mode == "rtl",
                                onStep: { goToPage(page + $0) }, onCommit: goToPage)
            }
        } actions: {
            HStack(spacing: 4) {
                Button { onlyBookmarks = false; showingPages = true } label: {
                    ReaderMenuLabel(icon: Icon.grid, title: "缩略图")
                }
                .accessibilityIdentifier("reader.contents")
                Menu {
                    Picker("阅读方向", selection: $mode) {
                        Label("从左往右", systemImage: Icon.nextDirection).tag("ltr")
                        Label("从右往左（日漫）", systemImage: Icon.prevDirection).tag("rtl")
                        Label("上下滚动（条漫）", systemImage: Icon.downDirection).tag("vertical")
                    }
                } label: {
                    ReaderMenuLabel(icon: Icon.readingDirection, title: modeLabel, prominent: true)
                }
                .accessibilityLabel("翻页方式，当前\(modeLabel)")
                .accessibilityIdentifier("reader.preferences")
                Button { onlyBookmarks = true; showingPages = true } label: {
                    ReaderMenuLabel(icon: Icon.bookmark(false), title: "书签")
                }
                .accessibilityIdentifier("reader.notes")
                Button {
                    Task {
                        let screen = UIScreen.main
                        let maxPixel = max(screen.bounds.width, screen.bounds.height) * screen.scale
                        if let img = await BookImages.comicPage(book: book, index: page, version: contentVersion, maxPixel: maxPixel) {
                            ocrItem = OCRScanItem(image: img)
                        }
                    }
                } label: {
                    ReaderMenuLabel(icon: "text.viewfinder", title: "识别")
                }
                .accessibilityIdentifier("reader.ocr")
                Button { showingServerSync = true } label: {
                    ReaderMenuLabel(icon: "arrow.triangle.2.circlepath", title: "同步")
                }
                .accessibilityIdentifier("comic.serversync")
            }
            // 与文字阅读页同一按压反馈与键位标识（目录 / 摘记 / 识别 / 排版）。
            .buttonStyle(PressButtonStyle(scale: 0.94))
        } playback: {
            EmptyView()
        }
    }

    private func goToPage(_ target: Int) {
        guard count > 0 else { return }
        let clamped = min(max(0, target), count - 1)
        guard clamped != page else { return }
        restoring = true
        page = clamped
        pageJumpRevision += 1
        Haptics.selection()
    }

    @discardableResult
    private func applyReaderJump(_ jump: AppModel.ReaderJump?) -> Bool {
        guard let jump, jump.id == book.id, count > 0 else { return false }
        model.readerJump = nil
        let previous = page
        restorePage(jump.chapter)
        if page == previous {
            model.saveProgress(book.id, chapter: page, position: 0, generation: sessionEpoch)
        }
        return true
    }

    private func restorePage(_ target: Int) {
        page = min(max(0, target), max(0, count - 1))
        if mode == "vertical" {
            restoring = true
            pageJumpRevision += 1
        }
    }
    /// TY-19：视口顶部定义当前页——取已滚过顶部的最后一页；都还在顶部之下时取最靠上的一页。
    private func visiblePageChanged(_ offsets: [Int: CGFloat]) {
        guard mode == "vertical", !restoring, stripHeight > 0, !offsets.isEmpty else { return }
        let passed = offsets.filter { $0.value <= 1 }
        let candidate = passed.max(by: { $0.value < $1.value }) ?? offsets.min(by: { $0.value < $1.value })
        if let index = candidate?.key, index != page, (0..<count).contains(index) { page = index }
    }
    private func releaseRestore() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { restoring = false }
    }
    private var pageDirectory: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    EditorialIntro(title: "翻到想看的那一页", detail: book.title, eyebrow: "漫画目录")
                    SegmentedBar(options: [false, true], selection: onlyBookmarks,
                                 title: { $0 ? "书签 \(bookmarks.count)" : "全部页面" },
                                 onSelect: { onlyBookmarks = $0 })
                        .accessibilityLabel("页面类型").listRowBackground(Color.clear)
                    if pagesGrid { pagesGridBody }
                    if onlyBookmarks && directoryPages.isEmpty {
                        Text("还没有书签。阅读时轻点顶部的书签图标，保存当前页。")
                            .font(.subheadline).foregroundStyle(Theme.ink2).listRowBackground(Color.clear)
                    }
                    if !pagesGrid {
                    ForEach(directoryPages, id: \.self) { index in
                        Button { goToPage(index); showingPages = false } label: {
                            PaperCard(padding: Theme.space3) {
                            HStack(spacing: Theme.space3) {
                                ComicPage(book: book, index: index, fit: .thumbnail, version: contentVersion)
                                    .frame(width: 44, height: 60).clipped().allowsHitTesting(false)
                                Text(String(format: "%02d", index + 1)).font(.system(size: 13, weight: .medium).monospacedDigit())
                                    .foregroundStyle(index == page ? Theme.clayDeep : Theme.ink3).frame(width: 36)
                                Text("第 \(index + 1) 页").font(Theme.serif(17)).monospacedDigit().foregroundStyle(Theme.ink)
                                Spacer()
                                if bookmarks.contains(where: { $0.chapter == index }) { Image(systemName: Icon.bookmark(true)).font(.system(size: 13)).foregroundStyle(Theme.accent) }
                                if index == page { SealDot(text: "在读") }
                            }
                            .frame(minHeight: Theme.rowMinHeight).contentShape(Rectangle())
                            }
                        }
                        .buttonStyle(.plain).listRowBackground(Color.clear).id(index)
                    }
                    }
                }
                .editorialList()
                .navigationTitle("页面目录").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { pagesGrid.toggle() } label: {
                            ThemeIcon(symbol: pagesGrid ? "list.bullet" : "square.grid.2x2", size: 20)
                        }
                        .accessibilityLabel(pagesGrid ? "切换为列表" : "切换为缩略图网格")
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("完成") { showingPages = false } }
                }
                .onAppear { proxy.scrollTo(page, anchor: .center) }
            }
        }
        .tint(Theme.clayDeep).presentationDetents([.medium, .large])
    }
    /// 缩略图网格（poji 式）：4 列小图 + 页码，点按跳转。
    private var pagesGridBody: some View {
        let columns = [GridItem(.adaptive(minimum: 72), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(directoryPages, id: \.self) { index in
                Button { goToPage(index); showingPages = false } label: {
                    ZStack(alignment: .bottomLeading) {
                        ComicPage(book: book, index: index, fit: .thumbnail, version: contentVersion)
                            .frame(height: 110).clipped()
                            .overlay {
                                if index == page { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accent, lineWidth: 2) }
                            }
                        Text(String(format: "%02d", index + 1))
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(4)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("第 \(index + 1) 页")
            }
        }
        .listRowBackground(Color.clear)
    }

    private var modeLabel: String {
        switch mode {
        case "rtl": "从右向左"
        case "vertical": "上下滚动"
        case "double": "双页连看"
        default: "从左向右"
        }
    }
    private func toggle() { chrome.toggle() }
}

/// 一页漫画：后台按屏幕尺寸降采样解码，避免几十张原图同时占满内存；双击放大 / 还原。
private struct ComicPage: View {
    enum Fit { case page, width, thumbnail }
    let book: Book
    let index: Int
    let fit: Fit
    var onTap: (() -> Void)? = nil
    /// TY-19：内容版本参与缓存键，同 ID 换源后旧图失效。
    var version: String = ""
    @State private var image: UIImage?
    @State private var attempted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if let image {
                if fit == .width || fit == .thumbnail {
                    Image(uiImage: image).resizable().scaledToFit()
                        .transition(reduceMotion ? .opacity : .movingParts.blur(radius: 10))
                } else {
                    ZoomableComicImage(image: image, onTap: onTap)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(reduceMotion ? .opacity : .movingParts.blur(radius: 10))
                }
            } else if attempted {
                VStack(spacing: 12) {
                    Image(systemName: Icon.warning).font(.title2).accessibilityHidden(true)
                    Text("这一页暂时无法显示").font(.subheadline)
                    Text("可以返回书库，通过修复原书补齐图片。").font(.footnote)
                }.foregroundStyle(Theme.ink2).padding(16).frame(maxWidth: .infinity, minHeight: fit == .width ? 200 : nil)
            } else {
                ProgressView("正在加载图片…").tint(Theme.accent).frame(maxWidth: .infinity, minHeight: fit == .width ? 400 : nil, maxHeight: fit == .width ? nil : .infinity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: image != nil)
        // 漫画主题：每一页漫画镶在白纸分格里，配粗墨线和错位墨影。
        // 错位实心影画在背景形状层，避免 .shadow(radius: 0) 透传到图片、边框与加载文案导致重影。
        .padding(.vertical, Theme.direction.isManga && fit != .thumbnail ? 8 : 0)
        .padding(.horizontal, Theme.direction.isManga && fit != .thumbnail ? 12 : 0)
        .background {
            if Theme.direction.isManga && fit != .thumbnail {
                let panelShape = RoundedRectangle(cornerRadius: 4, style: .continuous)
                ZStack {
                    panelShape.fill(Theme.ink.opacity(0.9)).offset(x: 4, y: 4)
                    panelShape.fill(Theme.surface)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .overlay {
            if Theme.direction.isManga && fit != .thumbnail {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Theme.ink, lineWidth: Theme.ruleHeavy)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityLabel("第 \(index + 1) 页")
        .onChange(of: version) { _, _ in image = nil; attempted = false }
        .task(id: "\(index)-\(version)") {
            defer { if !Task.isCancelled { attempted = true } }
            let screen = UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.screen }
                .first
            let screenBounds = screen?.bounds ?? CGRect(x: 0, y: 0, width: 430, height: 932)
            let screenScale = screen?.scale ?? 3
            let maxPixel = fit == .thumbnail ? 180 : max(screenBounds.width, screenBounds.height) * screenScale
            // Nuke 统一管线：后台降采样解码、内存缓存、请求合并；版本参与缓存键。
            if let decoded = await BookImages.comicPage(book: book, index: index, version: version, maxPixel: maxPixel) {
                image = decoded
            }
        }
    }
}

/// 原生 UIScrollView 缩放容器：支持双指缩放、放大后自由拖拽平移、双击按触点放大/还原、单击显隐工具栏。
private struct ZoomableComicImage: UIViewRepresentable {
    let image: UIImage
    var onTap: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    func makeUIView(context: Context) -> ComicScrollView {
        let scroll = ComicScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.bouncesZoom = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.backgroundColor = .clear
        scroll.contentInsetAdjustmentBehavior = .never

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scroll.addSubview(imageView)
        scroll.imageView = imageView
        context.coordinator.scrollView = scroll
        context.coordinator.imageView = imageView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(singleTap)

        return scroll
    }

    func updateUIView(_ scroll: ComicScrollView, context: Context) {
        context.coordinator.onTap = onTap
        if scroll.imageView?.image !== image {
            scroll.zoomScale = 1
            scroll.imageView?.image = image
            scroll.setNeedsLayout()
        }
    }

    final class ComicScrollView: UIScrollView {
        weak var imageView: UIImageView?
        private var lastSize: CGSize = .zero
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != .zero, let imageView else { return }
            if lastSize != bounds.size {
                lastSize = bounds.size
                zoomScale = 1
                imageView.frame = bounds
                contentSize = bounds.size
            }
            let offsetX = max((bounds.width - contentSize.width) * 0.5, 0)
            let offsetY = max((bounds.height - contentSize.height) * 0.5, 0)
            imageView.center = CGPoint(x: contentSize.width * 0.5 + offsetX, y: contentSize.height * 0.5 + offsetY)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var onTap: (() -> Void)?
        weak var scrollView: ComicScrollView?
        weak var imageView: UIImageView?
        init(onTap: (() -> Void)?) { self.onTap = onTap }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.setNeedsLayout()
            scrollView.layoutIfNeeded()
        }

        @objc func handleSingleTap() { onTap?() }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll = scrollView, let imageView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let scale: CGFloat = 2.2
                let size = CGSize(width: scroll.bounds.width / scale, height: scroll.bounds.height / scale)
                let origin = CGPoint(x: point.x - size.width * 0.5, y: point.y - size.height * 0.5)
                scroll.zoom(to: CGRect(origin: origin, size: size), animated: true)
            }
        }
    }
}


/// 漫画阅读方式：全局默认（新加入的漫画使用）+ 每部漫画自己的选择。
enum ComicPreset {
    static let defaultKey = "comic.mode"
    static let modes: [(value: String, label: String)] = [("ltr", "左右翻页（从左到右）"), ("rtl", "左右翻页（日漫，从右到左）"), ("vertical", "上下滚动（条漫）"), ("double", "双页连看")]
    static func key(_ id: String) -> String { "comic.mode." + id }
    static var defaultMode: String { UserDefaults.standard.string(forKey: defaultKey) ?? "ltr" }
    static func mode(for id: String) -> String { UserDefaults.standard.string(forKey: key(id)) ?? defaultMode }
    static func save(_ mode: String, for id: String) { UserDefaults.standard.set(mode, forKey: key(id)) }
}

/// TY-19：条漫各页在视口中的顶部偏移，用于计算真正可见的当前页。
private struct ComicPageOffsetKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

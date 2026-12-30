import SwiftUI
import PDFKit
import Pow
import UIKit

struct ReaderView: View {
    @AppStorage(GeneralSettings.hideHomeIndicatorKey) private var hideHomeIndicator = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var measuredStripHeight: CGFloat = 54 + 4 * Theme.space2
    @State private var measuredToolsHeight: CGFloat = 240
    @State private var measuredTopBarHeight: CGFloat = 76
    private var layout = ReaderLayoutSettings()
    let book: Book
    @ObservedObject var player: SpeechPlayer
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var scenePhase
    @StateObject private var document: ReaderDocument
    /// PDF 书的阅读表面：false = 原版页面（PDFView），true = 文字阅读（重排正文）。
    /// 按书记忆、默认原版（与旧行为一致）；文字模式走 textContent，与 EPUB/TXT 共用同一套跟读机制。
    @State private var pdfTextMode = false
    @State private var ocrItem: OCRScanItem?
    @State private var chapter = 0
    @State private var sentencePosition = 0
    @State private var jumpRevision = 0
    /// 打开本书时的内容代际；同 ID 换书/修书后旧坐标保存会被 AppModel 拒绝。
    @State private var sessionEpoch: UUID?
    @State private var pageIndex = 0
    /// 最近一次翻页方向，决定滑动动画进出场边。
    @State private var turnDelta = 1
    @State private var pages: [ReaderPage] = []
    @State private var paginationKey: RebuildKey?
    /// 当前章的块（构建 141）：含图片/表格块时分页走块级分页、滚动走附件增强串；空 = 纯文本章。
    @State private var displayBlocks: [ChapterBlock] = []
    /// 滚动模式的附件增强串与坐标换算表（仅滚动 + 有块时非 nil）；attributed 始终保持纯正文串。
    @State private var scrollAttributed: NSAttributedString?
    @State private var scrollMap: ScrollBlockMap?
    @State private var attributed = NSAttributedString(string: "")
    @State private var sheet: ReaderSheet?
    @State private var ready = false
    @State private var following = false
    /// v29 阶段三（p3a）：结束听书与听书页统一走确认流程，不再立即停止。
    @State private var endingListening = false
    @State private var chrome = false
    @State private var doublePage = false
    @State private var dayPaper: String?
    @State private var shareItem: ExportedBook?
    @State private var shareInProgress = false
    @State private var shareExportTask: Task<Void, Never>?
    /// 「更多」工具面板（自制 popover，替代系统 Menu 以便跟随阅读纸面配色）；子页为自动翻页选项。
    @State private var morePresented = false
    @State private var moreShowsAutoTurn = false
    /// 面板条目的待执行动作：先等 popover 完全收起再执行，避免在同一步里
    /// 既收 popover 又 present sheet（书内搜索等），两个呈现抢同一时机导致 App 失去响应/断连。
    @State private var pendingMoreAction: (() -> Void)?
    /// 长按选中的句区间（划线 / 笔记 / 从这句听）
    @State private var selection: ReaderSelection?
    /// TY-17：书内搜索命中的词（chapter.text 坐标），短暂高亮后自动清除。
    @State private var searchHit: NSRange?
    @State private var searchHitRevision = 0
    /// TY-16：滚动模式眼前首字符（正文坐标）；字号等真正重排时用它找回原处，而不是退回句首。
    @State private var scrollVisibleOffset: Int?
    @State private var noteTarget: Highlight?
    @AppStorage("reader.pageTurn") private var pageTurn = "slide"
    @AppStorage("reader.doublePage") private var automaticDouble = true
    /// 自动翻页间隔（秒），0 为关闭；只在本次阅读有效
    @State private var autoTurn = 0

    init(book: Book, player: SpeechPlayer) {
        self.book = book; self.player = player
        _document = StateObject(wrappedValue: ReaderDocument(book: book))
        _pdfTextMode = State(initialValue: UserDefaults.standard.bool(forKey: "reader.pdfText." + book.id))
    }
    /// 正在显示 PDF 原版页面（文字模式下为 false，跟读/翻页按文字书处理）。
    private func startOCR() {
        guard let data = document.pdf, let doc = PDFDocument(data: data),
              let page = doc.page(at: max(0, min(chapter, doc.pageCount - 1))) else { return }
        ocrItem = OCRScanItem(image: page.thumbnail(of: CGSize(width: 1400, height: 1900), for: .cropBox))
    }

    private var showsPDFPages: Bool { document.isPDF && !pdfTextMode }
    private func setPDFTextMode(_ enabled: Bool) {
        pdfTextMode = enabled
        UserDefaults.standard.set(enabled, forKey: "reader.pdfText." + book.id)
        if enabled { ready = false }
    }
    private var prefs: ReaderPreferences { layout.rendered(allowsEdition: !document.isPDF) }
    private var scrolling: Bool { layout.scrolling }
    private var isDarkPaper: Bool { layout.palette.isDark }
    private var edition: AppThemeDirection { document.isPDF ? .terracotta : layout.direction }
    /// 工具栏随界面主题，正文页眉随阅读纸色。
    private var readerAccent: Color { Theme.accent }
    private var readerPanelPaper: Color { Theme.surface }
    private var chapters: [Chapter] { document.chapters }
    /// 空章节的损坏书籍不能崩溃：返回占位章（validated() 正常会拒绝这类书，这里兜底）。
    private var current: Chapter {
        chapters.isEmpty ? Chapter(title: "", text: "") : chapters[min(max(0, chapter), chapters.count - 1)]
    }
    private var sentences: [Sentence] { document.sentences(chapter) }
    private var active: Bool { player.book?.id == book.id }
    private var entry: ShelfEntry? { model.entries.first(where: { $0.id == book.id }) }
    private var marked: Bool { entry?.bookmarks.contains { $0.chapter == chapter && $0.position == sentencePosition } == true }
    private var highlightRange: NSRange? { active && following && player.chapter == chapter ? player.sentenceRange : nil }
    /// 跟读高亮提示色随界面主题变化：每套主题用自己的主色（含日/夜），漫画主题另有下划线装饰。
    private var sentenceHighlight: UIColor { Theme.speechHighlight }
    private var readingProgress: ReaderProgress {
        if document.isPDF { return ReaderProgress(page: chapter, count: chapters.count) }
        return ReaderProgress(chapter: chapter, count: chapters.count, position: sentencePosition,
                              counts: entry?.sentenceCounts, currentCount: sentences.count)
    }
    private var chapterRemainingLabel: String? {
        guard !document.isPDF else { return nil }
        let total = (current.text as NSString).length
        guard total > 0 else { return nil }
        let remaining = max(1, total - min(total, currentOffset))
        return ReaderComfortEstimator.remainingText(characters: remaining)
    }
    private var pageLabel: String {
        if scrolling { return "第 \(chapter + 1) / \(chapters.count) 章" }
        let shown = doublePage ? min(pages.count, pageIndex + 2) : pageIndex + 1
        return "\(shown) / \(max(1, pages.count)) 页"
    }

    /// 翻页动画：slide 按翻页方向平移，fade/blur 对称过渡，none 直切；开启减弱动态效果时全部直切。
    private var pageTurnTransition: AnyTransition {
        guard !reduceMotion else { return .identity }
        let forward = turnDelta >= 0
        switch pageTurn {
        case "fade": return .opacity
        case "blur": return .movingParts.blur(radius: 14)
        case "none": return .identity
        default: return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
        }
    }

    var body: some View {
        let showsListeningStrip = active && (!chrome || selection != nil)
        ZStack(alignment: .bottom) {
            (showsPDFPages ? Theme.bg : prefs.background).ignoresSafeArea()
            if sheet == nil {
                Group {
                    Button("") { turn(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Button("") { turn(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                    Button("") { sheet = .search }.keyboardShortcut("f", modifiers: .command)
                    Button("") {
                        if selection != nil { selection = nil }
                        else if chrome { chrome = false }
                        else { dismiss() }
                    }.keyboardShortcut(.escape, modifiers: [])
                }
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            }
            GeometryReader { geometry in
                // 菜单单独滚动，至少保留一段可操作的正文。
                let minimumReadingHeight = min(160.0, geometry.size.height * 0.35)
                let toolsHeight = min(measuredToolsHeight, max(80, geometry.size.height - measuredTopBarHeight - minimumReadingHeight - 12))
                let stripInset = active ? max(66, measuredStripHeight + 12) : 0
                // 听书时只为常驻播放条留位，展开菜单覆盖纸面，不改变正文高度或滚动锚点。
                let bottomInset = !active && chrome && selection == nil ? toolsHeight + 12 : 0
                Group {
                    if let pdf = document.pdf, !pdfTextMode {
                        ReaderPageWindow(bottomInset: active || chrome ? bottomInset : 36, pageID: book.id) {
                            PDFReader(data: pdf, bookID: book.id, page: $chapter, onPageChange: { value in
                                // TY-18：手动翻原版页时页码与页内句序号一起写入；书签与退出持久化不再读到旧句序号。
                                chapter = value
                                sentencePosition = 0
                                pageIndex = 0
                                persist()
                            })
                            .simultaneousGesture(TapGesture().onEnded { toggleChrome() })
                        }
                    } else if scrolling {
                        textContent.padding(.bottom, bottomInset)
                    } else {
                        ReaderPageWindow(bottomInset: bottomInset, pageID: "\(chapter)-\(pageIndex)") {
                            textContent
                        }
                    }
                }
                .padding(.bottom, stripInset)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay(alignment: .bottom) {
                    VStack(spacing: 10) {
                        if let selection { selectionPanel(selection).transition(.move(edge: .bottom).combined(with: .opacity)) }
                        if autoTurn > 0 && selection == nil && !active && !chrome {
                            Button { autoTurn = 0 } label: {
                                Label("自动翻页 · 每 \(autoTurn) 秒 · 轻点停止", systemImage: Icon.autoTurn)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(readerPanelPaper, in: Capsule())
                            }
                            .buttonStyle(.plain).foregroundStyle(Theme.ink3)
                            .padding(.bottom, 26)
                        }
                        if showsListeningStrip {
                            // 只记录独立听条的尺寸，菜单中的内嵌控件不能反向改变正文高度。
                            listeningStrip
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredStripHeight = $0 }
                        }
                    }
                    .frame(maxWidth: 760)
                    .padding(.horizontal, 24)
                    .padding(.bottom, chrome || active || selection != nil || autoTurn > 0 ? 12 : 0)
                }
                .overlay(alignment: .bottom) {
                    if chrome && selection == nil {
                        ScrollView {
                            chapterBar
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredToolsHeight = $0 }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .accessibilityIdentifier("reader.tools")
                        .frame(height: toolsHeight)
                        .readerMenuSurface()
                    }
                }
                .overlay(alignment: .bottom) {
                    if showsPDFPages && selection == nil && !chrome {
                        ReaderProgressFooter(progress: readingProgress, foreground: Theme.ink2)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Theme.surface, in: Capsule())
                            .padding(.horizontal, 16)
                            .padding(.bottom, active ? measuredStripHeight + 24 : 6)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .top) {
                    if chrome {
                        topBar
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredTopBarHeight = $0 }
                    }
                }
            }
            .overlay { ReadingEyeComfortOverlay() }
        }
        .foregroundStyle(prefs.foreground)
        .toolbar(.hidden, for: .navigationBar)
        // 状态栏显隐同样会改变部分设备的安全区，阅读时保持一致。
        .statusBarHidden(true)
        // 工具显隐只改变覆盖层，不改变系统安全区策略。
        .persistentSystemOverlays(hideHomeIndicator ? .hidden : .automatic)
        .keepScreenAwake()
        .animation(.snappy(duration: 0.25), value: chrome)
        .animation(Theme.smoothSpring, value: active)
        .animation(.snappy(duration: 0.2), value: following)
        .animation(Theme.smoothSpring, value: selection)
        .onChange(of: chapter) { _, _ in selection = nil }
        .task(id: autoTurn) {
            guard autoTurn > 0 else { return }
            chrome = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(autoTurn)) } catch { return }
                // 打开工具栏、正在划线或在听书时暂停翻页
                guard !chrome, selection == nil, !(active && player.playing) else { continue }
                if pageIndex + (doublePage ? 2 : 1) >= pages.count && chapter + 1 >= chapters.count { autoTurn = 0; return }
                turn(1)
            }
        }
        .sheet(item: $noteTarget) { note in
            NoteEditor(quote: note.text, text: note.note ?? "") { text in
                var next = note; next.note = text.isEmpty ? nil : text
                if entry?.notes.contains(where: { $0.id == note.id }) == true { model.updateHighlight(book.id, next) }
                else { model.addHighlight(book.id, next) }
            }
        }
        .onChange(of: model.readerJump) { _, jumpTarget in
            guard let jumpTarget, jumpTarget.id == book.id else { return }
            model.readerJump = nil
            if jumpTarget.followsSpeech && active { resumeFollowing(); return }
            let target = LocatorBridge.textTarget(jumpTarget.target, in: book).0
            following = false
            jump(chapter: target.chapter, position: target.position)
        }
        .task(id: searchHitRevision) {
            guard searchHit != nil else { return }
            do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
            searchHit = nil
        }
        .feedbackOverlay()
        .respectReducedMotion()
        .onAppear {
            model.setReadingSurface(book.id, visible: true)
            model.recordActivity(.reading, for: book.id)
            sessionEpoch = model.publicationGeneration[book.id]
            if model.shouldFollowSpeech(onOpening: book.id) {
                if model.readerJump?.id == book.id { model.readerJump = nil }
                resumeFollowing()
                return
            }
            let progress = entry?.displayProgress ?? .init()
            chapter = chapters.isEmpty ? 0 : min(max(0, progress.chapter), chapters.count - 1)
            // 构建 142：有锚点时先校验坐标处的句子，不一致就在本章内按文本重定位；
            // 无锚点 / 全部失败时回落原句序号钳制（旧行为）。随后 persist() 会把解析
            // 结果连同新锚点写回，阅读进度在每次打开时自愈，不需要批量迁移旧数据。
            sentencePosition = Locator.resolve(position: progress.position, anchor: progress.anchor, in: document.sentences(chapter))
            jumpRevision += 1
            following = false
            if let jump = model.readerJump, jump.id == book.id, chapters.indices.contains(jump.chapter) {
                // 今日一句「从这句读」：一次性定位，不打断正在进行的朗读跟随之外的东西。
                model.readerJump = nil
                following = false
                let target = LocatorBridge.textTarget(jump.target, in: book).0
                chapter = target.chapter; sentencePosition = max(0, target.position)
            }
            persist()
        }
        .onChange(of: player.position) { _, _ in followSpeech() }
        .onChange(of: player.chapter) { _, _ in followSpeech() }
        // 逐字进度单独订阅：只在需要翻页时改动页码，不让整页（含悬浮面板）随每个字重算。
        .onReceive(player.followPublisher.removeDuplicates()) { _ in if !scrolling { followSpeech() } }
        .onDisappear {
            model.setReadingSurface(book.id, visible: false); persist(); model.readerClosed(book.id)
            shareExportTask?.cancel(); shareExportTask = nil
            shareItem?.removeTemporaryFile(); shareItem = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { followSpeech() } else { persist() }
        }
        .onChange(of: sheet) { _, value in model.setReadingSurface(book.id, visible: value != .focus) }
        #if DEBUG
        .task {
            switch UIReview.screen {
            case "reader-contents": sheet = .contents
            case "reader-preferences": sheet = .preferences
            case "reader-voice": sheet = .voice
            case "reader-nochrome", "reader-listen", nil: break
            default: chrome = true
            }
        }
        #endif
        .sheet(item: $sheet) { value in
            Group {
                switch value {
                case .preferences: NavigationStack { ReadingPreferencesView(allowsEdition: !document.isPDF) }.presentationDetents([.large]).presentationDragIndicator(.visible)
                case .voice: NavigationStack { VoiceSettingsView() }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                case .focus: PlayerView(player: player, fromReader: true)
                case .dictionary:
                    DictionarySheet().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                case .contents, .notes, .search:
                    NavigationStack {
                        ContentsView(book: book, chapters: chapters, currentChapter: chapter,
                                     listeningChapter: active ? player.chapter : nil, bookmarks: entry?.bookmarks ?? [],
                                     initialMode: value == .notes ? 3 : 0, startsSearching: value == .search,
                                     onTarget: { target in
                            // TY-17：复用完整 LocatorTarget；搜索命中按字符范围定位并短暂高亮命中词。
                            following = false
                            let resolved = LocatorBridge.textTarget(target, in: book).0
                            jump(chapter: resolved.chapter, position: resolved.position)
                            if target.textRange != nil, let hit = resolved.textRange {
                                searchHit = hit
                                searchHitRevision += 1
                                if ready { locate(hit.location) }
                            }
                            sheet = nil
                        }) { c, p in
                            following = false; jump(chapter: c, position: p); sheet = nil
                        }
                    }
                    .presentationDetents(value == .contents ? [.medium, .large] : [.large])
                    .presentationDragIndicator(.visible)
                }
            }.environmentObject(model).tint(Theme.accent)
        }
        .sheet(item: $shareItem) { item in ShareSheet(items: [item.url], onFinish: { $0.removeTemporaryFile() }) }
        .sheet(item: $ocrItem) { item in OCRScanView(image: item.image) }
        .confirmationDialog("结束这次听书？", isPresented: $endingListening, titleVisibility: .visible) {
            Button("结束听书", role: .destructive) { player.stop(); following = false }
            Button("取消", role: .cancel) {}
        } message: { Text("阅读进度会保留，随时可以继续。") }
    }

    // MARK: 正文

    private var textContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(book.title)
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(prefs.foreground)
                Text("·")
                    .foregroundStyle(prefs.secondary.opacity(0.5))
                Text(current.title)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(prefs.secondary)
                Spacer()
                if active && player.playing {
                    HStack(spacing: 4) {
                        Image(systemName: Icon.listening)
                            .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                        Text("正在朗读")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(prefs.kind.color(\.accent))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("正在朗读")
                }
            }
            .font(.system(size: 12))
            .frame(minHeight: 46, alignment: .bottom)
            .padding(.bottom, 10)
            .opacity(chrome ? 0 : 1)
            .accessibilityHidden(chrome)

            ReaderEditionHeading(title: current.title,
                                 detail: document.isPDF ? L("第 \(chapter + 1) 页") : L("第 \(chapter + 1) 章"),
                                 direction: edition, ink: prefs.foreground, secondary: prefs.secondary, accent: prefs.accent)
                .padding(.top, typeSize.isAccessibilitySize ? Theme.space2 : Theme.space4)
                .padding(.bottom, Theme.space2)

            GeometryReader { geometry in
                // task 挂在稳定容器上，不能经透明 Group 传给带 pageIndex 身份的页视图。
                // 否则翻页重建子视图时会再次分页，并按跨页长句的句首退回上一页。
                ZStack {
                    if !ready { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else if current.text.isEmpty && displayBlocks.isEmpty { ContentUnavailableView("本章为插图", systemImage: Icon.illustration, description: Text("本章图片可在目录的「插图」中查看。")).contentShape(Rectangle()).onTapGesture { toggleChrome() } }
                    else if scrolling {
                        ScrollingText(attributed: scrollAttributed ?? attributed, highlight: scrollConverted(highlightRange), color: sentenceHighlight, marks: scrollMarksWithHit, initialOffset: scrollConvertedOffset(scrollAnchorOffset) ?? scrollAnchorOffset, chapterID: "\(book.id)-\(chapter)-\(jumpRevision)", followOffset: active && following ? scrollConvertedOffset(highlightRange?.location) : nil, onSelect: { select(offset: scrollRestoredOffset($0)) }, onOverscroll: { delta in turn(delta) }) { offset in
                            following = false
                            let restored = scrollRestoredOffset(offset)
                            scrollVisibleOffset = restored
                            let position = Sentence.index(at: restored, in: sentences)
                            if position != sentencePosition { sentencePosition = position }
                        }
                        .simultaneousGesture(TapGesture().onEnded { toggleChrome() })
                        .accessibilityAction(named: "显示阅读工具") { chrome = true }
                    } else {
                        HStack(spacing: 36) {
                            readerPageView(pageIndex)
                            if doublePage {
                                readerPageView(pageIndex + 1)
                            }
                        }
                        .overlay {
                            if doublePage {
                                Rectangle()
                                    .fill(prefs.secondary.opacity(0.16))
                                    .frame(width: 0.6)
                                    .padding(.vertical, 8)
                                    .allowsHitTesting(false)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            let width = geometry.size.width
                            if selection != nil { selection = nil }
                            else if location.x < width * 0.28 { turn(layout.singleHandNext ? 1 : -1) } else if location.x > width * 0.72 { turn(1) } else { toggleChrome() }
                        }
                        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { gesture in if abs(gesture.translation.width) > abs(gesture.translation.height) { turn(gesture.translation.width < 0 ? 1 : -1) } })
                        // 章 + 页共同决定身份；只有 turn() 里的手动翻页带动画，跟读、跳转、重排直接切换。
                        .id("\(chapter)-\(pageIndex)")
                        .transition(pageTurnTransition)
                        .accessibilityAction(named: "下一页") { turn(1) }.accessibilityAction(named: "上一页") { turn(-1) }
                        .accessibilityAction(named: "显示阅读工具") { chrome = true }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .task(id: RebuildKey(chapter: chapter, size: geometry.size, prefs: prefs, automaticDouble: automaticDouble)) { await rebuild(size: geometry.size) }
            }
            .padding(.top, 18)
            .padding(.bottom, 6)
            ReaderProgressFooter(progress: readingProgress, foreground: prefs.secondary,
                                 detail: document.isPDF || sentences.isEmpty ? nil : pageLabel)
                .frame(minHeight: 26)
                .opacity(chrome || selection != nil ? 0 : 1)
                .accessibilityHidden(chrome || selection != nil)
        }
        .padding(.horizontal, prefs.margin)
    }

    // MARK: 导航、章节进度与阅读操作

    private var readingModeToggle: some View {
        Picker("阅读或听书", selection: Binding(get: { active ? 1 : 0 }, set: { value in
            if value == 1 {
                if !active { startReadingAloud() }
            } else if active {
                player.pause()
            }
        })) {
            Text("阅读").tag(0)
            Text("听书").tag(1)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("reader.modeToggle")
    }

    private var topBar: some View {
        VStack(spacing: 6) {
        HStack(spacing: Theme.space1) {
            Button { dismiss() } label: { barIcon(Icon.back) }
                .accessibilityLabel("返回书架")
                .accessibilityIdentifier("reader.back")
            ReaderEditionHeading(title: chapterHeading, detail: chapterSubheading,
                                 direction: edition, ink: Theme.ink, secondary: Theme.ink3,
                                 accent: Theme.accent, compact: true)
            // 书签只针对当前位置，放在顶栏随手可点；底栏留给打开面板类的操作
            Button {
                Haptics.selection()
                model.bookmark(book.id, chapter: chapter, position: sentencePosition, excerpt: sentences.indices.contains(sentencePosition) ? sentences[sentencePosition].text : String(current.text.prefix(80)), generation: sessionEpoch)
            } label: {
                barIcon(Icon.bookmark(marked))
                    .foregroundStyle(marked ? readerAccent : Theme.ink)
                    .id(marked)
                    .transition(marked ? .movingParts.pop(readerAccent) : .identity)
                    .animation(.easeOut(duration: 0.25), value: marked)
            }
            .accessibilityLabel(marked ? "移除当前位置的书签" : "为当前位置添加书签")
            .accessibilityAddTraits(marked ? .isSelected : [])
            .accessibilityIdentifier("reader.bookmark")
            Button { toggleNightMode() } label: { barIcon(Icon.dayNight(isDark: isDarkPaper)) }
                .accessibilityLabel(isDarkPaper ? "切换日间纸色" : "切换夜间纸色")
                .accessibilityIdentifier("reader.dayNight")
            moreMenu
        }
        if Theme.direction == .soundField { readingModeToggle }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.insetCompact)
        .padding(.vertical, Theme.space2)
        .frame(maxWidth: 760)
        .padding(.top, Theme.space1)
        .frame(maxWidth: .infinity)
        .readingControlSurface(illustrated: true)
    }

    private func barIcon(_ name: String) -> some View {
        ThemeIcon(symbol: name, size: 24)
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private var chapterHeading: String { current.title.isEmpty ? book.title : current.title }
    private var chapterSubheading: String {
        if document.isPDF { return "第 \(chapter + 1) / \(chapters.count) 页" }
        return "第 \(chapter + 1) / \(chapters.count) 章"
    }

    private var chapterBar: some View {
        ReaderBottomMenu(progress: readingProgress, remaining: chapterRemainingLabel) {
            if chapters.count > 1 {
                ChapterScrubber(chapter: chapter, count: chapters.count, isPDF: document.isPDF,
                                onStep: { changeChapter($0) }) { value in
                    following = false
                    jump(chapter: value, position: 0)
                }
            }
        } actions: {
            ReaderMenuActions(
                listening: active, listenID: active ? "reader.openPlayer" : "reader.startListening",
                contents: { sheet = .contents }, search: { sheet = .search },
                listen: { if active { sheet = .focus } else { startReadingAloud() } },
                notes: { sheet = .notes }, preferences: { sheet = .preferences },
                ocr: document.isPDF ? { startOCR() } : nil
            )
        } playback: {
            if active {
                VStack(spacing: 0) {
                    if !following { returnPill }
                    listeningControls(showsPlayerLink: true)
                }
            }
        }
    }

    /// 「更多」工具面板（构建 136）：原为系统 Menu，弹层底色/圆角由系统外观决定，
    /// 与阅读纸面脱节（浅纸上弹出深灰大圆角层）。改为自制 popover：容器跟随 chrome 纸面
    /// （readerPanelPaper，与底部面板同色）、圆角 Theme.radius、Theme.line 描边；
    /// 分区、条目、动作与无障碍标识与原 Menu 逐一一致，仅呈现容器不同。
    private var moreMenu: some View {
        Button { morePresented = true } label: { barIcon(Icon.more) }
            .buttonStyle(.plain)
            .accessibilityLabel("更多阅读操作")
            .accessibilityIdentifier("reader.more")
            .popover(isPresented: $morePresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                morePanel
                    .presentationCompactAdaptation(.popover)
                    .onDisappear {
                        moreShowsAutoTurn = false
                        let action = pendingMoreAction
                        pendingMoreAction = nil
                        action?()
                    }
            }
    }

    private var morePanel: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(moreShowsAutoTurn ? "自动翻页" : "阅读工具")
                    .font(Theme.serif(20)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16).padding(.vertical, 12).accessibilityAddTraits(.isHeader)
                Divider().overlay(Theme.ink3.opacity(0.3))
                if moreShowsAutoTurn { autoTurnPanelRows } else { morePanelRows }
            }
            .padding(.vertical, 8)
        }
        .frame(width: 300)
        .frame(maxHeight: 540)
        .background(readerPanelPaper)
        .foregroundStyle(Theme.ink)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Theme.line, lineWidth: 1)
        }
    }

    @ViewBuilder
    private var morePanelRows: some View {
        if document.isPDF {
            moreSectionHeader("PDF 阅读")
            moreRow(Icon.readingDirection, pdfTextMode ? "切回原版页面" : "文字阅读（可跟随朗读）", identifier: "reader.pdfTextMode") { setPDFTextMode(!pdfTextMode) }
        }
        if !showsPDFPages && !scrolling {
            moreSectionHeader("阅读方式")
            moreRow(Icon.autoTurn, "自动翻页", trailing: autoTurn == 0 ? "关闭" : "每 \(autoTurn) 秒", closesPanel: false) { moreShowsAutoTurn = true }
        }
        moreSectionHeader("工具")
        moreRow(Icon.search, "查词典（离线 ECDICT）", identifier: "reader.dictionary") { sheet = .dictionary }
        moreSectionHeader("书籍")
        moreRow(Icon.share, shareInProgress ? "正在准备备份…" : "导出备份", identifier: "reader.export") { shareBook() }
        Text("备份只含原书与阅读进度，不含书签、摘记与听书位置。")
            .font(.caption2).foregroundStyle(Theme.ink3)
            .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 8)
    }

    /// 自动翻页子页：与主列表同一容器，选项行以主题强调色对勾标记当前值，选定后关面板。
    @ViewBuilder
    private var autoTurnPanelRows: some View {
        Button { moreShowsAutoTurn = false } label: {
            HStack(spacing: 8) {
                ThemeIcon(symbol: Icon.back, size: 16)
                Text("自动翻页").font(.subheadline.weight(.medium))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("返回更多面板")
        ForEach([0, 10, 20, 30, 45, 60], id: \.self) { seconds in
            moreRow(Icon.autoTurn, seconds == 0 ? "关闭" : "每 \(seconds) 秒翻一页", checkmarked: autoTurn == seconds) { autoTurn = seconds }
        }
    }

    private func moreSectionHeader(_ title: String) -> some View {
        Text(L(title))
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink3)
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func moreRow(_ icon: String, _ title: String, identifier: String? = nil, checkmarked: Bool = false, trailing: String? = nil, closesPanel: Bool = true, action: @escaping () -> Void) -> some View {
        let row = Button {
            if closesPanel {
                pendingMoreAction = action
                morePresented = false
            } else { action() }
        } label: {
            HStack(spacing: 12) {
                ThemeIcon(symbol: icon, size: 18).frame(width: 22)
                Text(L(title)).font(.subheadline)
                Spacer()
                if let trailing {
                    Text(trailing).font(.caption).foregroundStyle(Theme.ink3)
                    ThemeIcon(symbol: Icon.disclosure, size: 13).foregroundStyle(Theme.ink3)
                }
                if checkmarked {
                    ThemeIcon(symbol: Icon.checkmark, size: 16).foregroundStyle(Theme.accent)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if let identifier { row.accessibilityIdentifier(identifier) } else { row }
    }

    /// 阅读中的听条只承担播放状态与切换；精细控制统一在听书页。
    private var listeningStrip: some View {
        listeningControls(showsPlayerLink: true)
            .padding(Theme.space2)
            .readingControlSurface()
            .contentShape(Rectangle())
            .onTapGesture { }
    }

    /// 听条内容：单独作为听条显示，或在工具层打开时并入章节栏。
    private func listeningControls(showsPlayerLink: Bool) -> some View {
        HStack(spacing: 12) {
            if showsPlayerLink {
                Button { sheet = .focus } label: {
                    HStack(spacing: 8) {
                        listeningStatus
                        ThemeIcon(symbol: Icon.expandUp, size: 18)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("展开听书页")
                .accessibilityIdentifier("reader.expandPlayer")
            } else { listeningStatus }
            Button { togglePlayback() } label: {
                ZStack {
                    Circle().fill(Theme.ink.opacity(0.07))
                    if player.buffering { ProgressView().tint(Theme.ink) }
                    else { Image(systemName: Icon.playback(player.playing)).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink) }
                }
                .frame(width: 46, height: 46)
            }
            .buttonStyle(PressButtonStyle(scale: 0.94))
            .accessibilityLabel(player.playing ? "暂停朗读" : "继续朗读")
            .accessibilityIdentifier("reader.toggle")
            .accessibilityValue(highlightRange == nil ? "无跟读高亮" : "跟读高亮")
            Button { endingListening = true } label: {
                ThemeIcon(symbol: Icon.stopListening, size: 20)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("结束辅助听书")
            .accessibilityIdentifier("reader.stopListening")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 8).padding(.vertical, 4).frame(minHeight: 52)
        .simultaneousGesture(DragGesture(minimumDistance: 16).onEnded { value in
            if value.translation.height < -24 { sheet = .focus }
        })
    }

    private var listeningStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(player.buffering ? "正在准备声音…" : (player.playing ? (following ? "跟随朗读" : "辅助听书中") : "朗读已暂停"))
                .font(.caption.weight(.medium))
            Text(player.error ?? "第 \(player.chapter + 1) 章 · \(player.rate.rateText)× · \(player.timingLabel)")
                .font(.caption).foregroundStyle(player.error == nil ? Theme.ink2 : Theme.danger)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var returnPill: some View {
        Button { resumeFollowing() } label: {
            Label(player.chapter == chapter ? "回到朗读处" : "回到朗读处 · 第 \(player.chapter + 1) 章", systemImage: Icon.listening)
                .font(.caption.weight(.medium)).foregroundStyle(Theme.accent)
                .padding(.horizontal, 12).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.returnToSpeech")
    }

    private func startReadingAloud() {
        persist()
        model.startListening(book, showPlayer: false, from: .init(chapter: chapter, position: sentencePosition))
        resumeFollowing()
    }

    // MARK: 行为

    private var currentOffset: Int { sentences.indices.contains(sentencePosition) ? sentences[sentencePosition].range.location : 0 }
    /// 分页模式下一个页槽的内容：正文页走原生文本页，媒体页整页放一个图片/表格块，越界槽位留空。
    @ViewBuilder private func readerPageView(_ index: Int) -> some View {
        if pages.indices.contains(index) {
            switch pages[index] {
            case .text:
                NativeTextPage(attributed: pageText(index), onSelect: { offset in select(offset: pageStart(index) + offset) })
            case .media(let blockIndex):
                if displayBlocks.indices.contains(blockIndex) {
                    ReaderMediaPage(block: displayBlocks[blockIndex], book: book, foreground: prefs.foreground, secondary: prefs.secondary)
                } else { Color.clear }
            }
        } else { Color.clear }
    }
    /// 页首在本章正文中的字符位置（媒体页取其块的正文位置），坐标始终是 chapter.text 空间。
    private func pageStart(_ index: Int) -> Int {
        guard pages.indices.contains(index) else { return 0 }
        switch pages[index] {
        case .text(let range): return range.location
        case .media(let blockIndex): return displayBlocks.indices.contains(blockIndex) ? displayBlocks[blockIndex].range.location : 0
        }
    }
    /// 只为当前页复制富文本并加高亮，避免每个朗读回调复制整章。
    private func pageText(_ index: Int) -> NSAttributedString {
        guard pages.indices.contains(index), case .text(let range) = pages[index], NSMaxRange(range) <= attributed.length else { return NSAttributedString(string: "") }
        let page = ReaderMark.apply(chapterMarks, to: NativeTypesetter.page(attributed, range: range), pageRange: range)
        guard let sentence = highlightRange else { return withSearchHit(page, range: range) }
        let overlap = NSIntersectionRange(sentence, range)
        guard overlap.length > 0 else { return withSearchHit(page, range: range) }
        // 分页与滚动共用纸色解析后的跟读浅底。
        let spoken = SpeechHighlight.apply(to: page, sentence: NSRange(location: overlap.location - range.location, length: overlap.length), color: sentenceHighlight)
        return withSearchHit(spoken, range: range)
    }
    /// TY-17：搜索命中词的短暂高亮，叠在朗读句之上，保证命中词可见。
    private func withSearchHit(_ page: NSAttributedString, range: NSRange) -> NSAttributedString {
        guard let hit = searchHit else { return page }
        let overlap = NSIntersectionRange(hit, range)
        guard overlap.length > 0 else { return page }
        return SpeechHighlight.apply(to: page, sentence: NSRange(location: overlap.location - range.location, length: overlap.length), color: UIColor(Theme.accent).withAlphaComponent(0.38))
    }
    // MARK: 滚动模式的块坐标换算（正文坐标 ↔ 附件增强串坐标；无块时恒等）
    private func scrollConverted(_ range: NSRange?) -> NSRange? { range.map { scrollMap?.augmentedRange($0) ?? $0 } }
    private func scrollConvertedOffset(_ offset: Int?) -> Int? { offset.map { scrollMap?.augmentedOffset($0) ?? $0 } }
    private var scrollConvertedMarks: [ReaderMark] {
        guard let map = scrollMap else { return chapterMarks }
        return chapterMarks.map { ReaderMark(range: map.augmentedRange($0.range), color: $0.color, kind: $0.kind) }
    }
    /// TY-17：滚动模式同样短暂高亮搜索命中词。
    private var scrollMarksWithHit: [ReaderMark] {
        var marks = scrollConvertedMarks
        if let hit = searchHit, let converted = scrollConverted(hit) {
            marks.append(ReaderMark(range: converted, color: "yellow", kind: "background"))
        }
        return marks
    }
    /// TY-16/17：滚动重排锚点——优先搜索命中词，其次眼前首字符，最后当前句首。
    private var scrollAnchorOffset: Int {
        if let hit = searchHit { return hit.location }
        if let visible = scrollVisibleOffset { return min(visible, max(0, attributed.length - 1)) }
        return currentOffset
    }
    private func scrollRestoredOffset(_ offset: Int) -> Int { scrollMap?.textOffset(offset) ?? offset }
    private func rebuild(size: CGSize) async {
        let key = RebuildKey(chapter: chapter, size: size, prefs: prefs, automaticDouble: automaticDouble)
        // 覆盖层刷新或 task 重新挂载不应让当前页按句首重新定位。
        guard !ready || paginationKey != key else { return }
        // TY-16：滚动模式菜单开合只改可见高度——不重建整章、不重设定位，眼前这一行保持稳定。
        if scrolling, ready, let previous = paginationKey,
           previous.chapter == chapter, previous.prefs == prefs,
           previous.automaticDouble == automaticDouble, previous.size.width == size.width {
            paginationKey = key
            return
        }
        // 真正改变字号/窗口时，以眼前页首字符重排；跨页长句的句首可能还在上一页。
        let preservesPageStart = ready && paginationKey?.chapter == chapter
            && paginationKey?.prefs.scrolling == false && !scrolling
        let double = automaticDouble && prefs.kind != .press && size.width > 650 && !scrolling
        let string = NativeTypesetter.attributed(current, preferences: prefs)
        let blocks = document.blocks(chapter)
        let pageSize = CGSize(width: double ? (size.width - 36) / 2 : size.width, height: size.height)
        if scrolling {
            // 滚动模式：图片/表格以附件形式回到正文原位（UITextView 原生渲染附件），坐标经 scrollMap 换算。
            if let blocks {
                let built = ScrollAugmenter.build(base: string, blocks: blocks, book: book, width: size.width, preferences: prefs)
                scrollAttributed = built.string; scrollMap = built.map
            } else { scrollAttributed = nil; scrollMap = nil }
            guard !Task.isCancelled else { return }
            doublePage = double; attributed = string; displayBlocks = blocks ?? []
            pages = [.text(NSRange(location: 0, length: string.length))]
            locate(active && following && player.chapter == chapter ? (highlightRange?.location ?? currentOffset) : currentOffset)
            paginationKey = key; ready = true
            return
        }
        scrollAttributed = nil; scrollMap = nil
        let box = UncheckedBox(value: string)
        let result: [ReaderPage]
        if let blocks {
            // 块级分页：正文块沿用既有 CoreText 分页，图片/表格块各自独占一页，永不被拦腰切断。
            result = await Task.detached(priority: .userInitiated) { BlockPaginator.pages(blocks: blocks, string: box.value, size: pageSize) }.value
        } else {
            let ranges = await Task.detached(priority: .userInitiated) { NativeTypesetter.pages(box.value, size: pageSize) }.value
            result = ranges.map(ReaderPage.text)
        }
        guard !Task.isCancelled else { return }
        let offset: Int
        if active && following && player.chapter == chapter { offset = player.followOffset ?? currentOffset }
        else if let hit = searchHit { offset = hit.location }
        else { offset = preservesPageStart ? pageStart(pageIndex) : currentOffset }
        doublePage = double; attributed = string; displayBlocks = blocks ?? []; pages = result
        locate(offset); paginationKey = key; ready = true
    }
    private func locate(_ offset: Int) {
        var index = pages.firstIndex { page in if case .text(let range) = page { return NSLocationInRange(offset, range) }; return false }
        if index == nil {
            // 句落在表格块内部时正文页不覆盖该区间，落到表格所在页。
            index = pages.firstIndex { page in
                if case .media(let blockIndex) = page, displayBlocks.indices.contains(blockIndex) {
                    let range = displayBlocks[blockIndex].range
                    return range.length > 0 && offset >= range.location && offset < NSMaxRange(range)
                }
                return false
            }
        }
        let found = index ?? (offset >= attributed.length ? max(0, pages.count - 1) : 0)
        pageIndex = doublePage ? found / 2 * 2 : found
    }
    /// 启动或重新跟读时直接使用播放器快照，不能依赖下一次换句（同句重听不会发变化通知）。
    private func resumeFollowing() {
        guard active else { return }
        if showsPDFPages { pdfTextMode = true; ready = false }
        following = true
        scrollVisibleOffset = nil; searchHit = nil
        followSpeech()
    }
    private func followSpeech() {
        guard following, active, scenePhase == .active else { return }
        if chapter != player.chapter, chapters.indices.contains(player.chapter) { ready = false; scrollVisibleOffset = nil; chapter = player.chapter }
        sentencePosition = player.position
        if ready, !scrolling { locate(player.followOffset ?? currentOffset) }
    }
    /// 阅读只保存眼前的正文位置；听书回调保存另一份位置。
    private func persist() {
        guard !following || !active else { return }
        model.saveProgress(book.id, chapter: chapter, position: sentencePosition, generation: sessionEpoch)
    }

    /// 手动打开读完收尾页（「更多」菜单）。
    private func toggleChrome() { withAnimation(.snappy(duration: 0.24)) { chrome.toggle() } }
    private func togglePlayback() {
        if active {
            player.toggle()
        } else { startReadingAloud() }
    }
    private func listenAt(offset: Int) {
        sentencePosition = Sentence.index(at: offset, in: sentences)
        model.saveProgress(book.id, chapter: chapter, position: sentencePosition, generation: sessionEpoch)
        if active { player.seek(chapter: chapter, position: sentencePosition); if !player.playing { player.resume() } }
        else { model.startListening(book, showPlayer: false, from: .init(chapter: chapter, position: sentencePosition)) }
        resumeFollowing()
    }
    // MARK: 划线与笔记

    /// 本章要画的标记：已保存的划线 + 当前选择
    private var chapterMarks: [ReaderMark] {
        var marks = (entry?.highlights ?? []).filter { $0.chapter == chapter }.compactMap { item -> ReaderMark? in
            // 构建 142：带锚点的划线先在内存里重定位再渲染（不写回存储，回写只发生在
            // 修书 / 同 ID 替换时）；无锚点的旧划线走原样坐标，与旧行为一致。
            let effective = item.anchor != nil ? Locator.resolve(item, sentences: sentences) : item
            return ReaderMark.range(start: effective.start, end: effective.end, in: sentences).map { ReaderMark(range: $0, color: item.color, kind: item.style) }
        }
        if let selection, selection.chapter == chapter, let range = ReaderMark.range(start: selection.start, end: selection.end, in: sentences) {
            marks.append(ReaderMark(range: range, color: "", kind: "selection"))
        }
        return marks
    }
    /// 选择区里已有的划线（长按落在划线上时整段选中它）
    private func existingHighlight(_ selection: ReaderSelection) -> Highlight? {
        entry?.notes.first { $0.chapter == selection.chapter && $0.start == selection.start && $0.end == selection.end }
    }
    private func select(offset: Int) {
        guard !sentences.isEmpty else { return }
        let index = Sentence.index(at: offset, in: sentences)
        if let hit = entry?.notes.first(where: { $0.contains(chapter: chapter, sentence: index) }) {
            selection = ReaderSelection(chapter: chapter, start: hit.start, end: hit.end)
        } else {
            selection = ReaderSelection(chapter: chapter, start: index, end: index)
        }
        withAnimation(.snappy(duration: 0.2)) { chrome = false }
    }
    private func selectedText(_ selection: ReaderSelection) -> String {
        guard sentences.indices.contains(selection.start), sentences.indices.contains(selection.end) else { return "" }
        return sentences[selection.start...selection.end].map(\.text).joined()
    }
    private func selectionPanel(_ value: ReaderSelection) -> some View {
        let existing = existingHighlight(value)
        let text = selectedText(value)
        return SelectionPanel(
            text: text,
            existing: existing,
            canExtendBack: value.start > 0,
            canExtendForward: value.end + 1 < sentences.count,
            tint: Theme.ink,
            paper: readerPanelPaper,
            accent: Theme.accent,
            onMark: { color, style in
                Haptics.selection()
                if var item = existing { item.color = color; item.style = style; model.updateHighlight(book.id, item) }
                else { model.addHighlight(book.id, Highlight(chapter: value.chapter, start: value.start, end: value.end, text: text, anchor: Locator.anchor(in: sentences, at: value.start), color: color, style: style)) }
                selection = nil
            },
            onRemove: { if let existing { model.removeHighlight(book.id, id: existing.id) }; selection = nil },
            onNote: {
                let defaults = UserDefaults.standard
                noteTarget = existing ?? Highlight(chapter: value.chapter, start: value.start, end: value.end, text: text,
                                                   anchor: Locator.anchor(in: sentences, at: value.start),
                                                   color: ReaderMark.newColor(defaults.string(forKey: "highlight.lastColor")),
                                                   style: defaults.string(forKey: "highlight.lastStyle") ?? "background")
                selection = nil
            },
            onListen: {
                if sentences.indices.contains(value.start) { listenAt(offset: sentences[value.start].range.location) }
                selection = nil
            },
            onCopy: { UIPasteboard.general.string = text; Haptics.light(); selection = nil },
            onExtend: { delta in
                guard var next = selection else { return }
                if delta < 0 { next.start = max(0, next.start - 1) } else { next.end = min(sentences.count - 1, next.end + 1) }
                selection = next
            },
            onClose: { selection = nil }
        )
    }

    private func changeChapter(_ delta: Int) {
        // 阅读导航只改变眼前的正文，不能偷偷跳转正在播放的声音。
        following = false
        jump(chapter: chapter + delta, position: 0)
    }
    private func jump(chapter newChapter: Int, position: Int) {
        guard chapters.indices.contains(newChapter) else { return }
        let sameChapter = newChapter == chapter
        scrollVisibleOffset = nil; searchHit = nil
        chapter = newChapter; sentencePosition = max(0, position); pageIndex = 0; jumpRevision += 1; persist()
        if sameChapter { locate(currentOffset) } else { ready = false }
    }
    private func turn(_ delta: Int) {
        following = false
        turnDelta = delta
        if showsPDFPages || scrolling {
            jump(chapter: chapter + delta, position: 0); return
        }
        let next = pageIndex + delta * (doublePage ? 2 : 1)
        if next < 0, chapter > 0 { jump(chapter: chapter - 1, position: max(0, document.sentences(chapter - 1).count - 1)) }
        else if next >= pages.count, chapter + 1 < chapters.count { jump(chapter: chapter + 1, position: 0) }
        else if pages.indices.contains(next) {
            if reduceMotion || pageTurn == "none" { pageIndex = next }
            else { withAnimation(.easeInOut(duration: 0.3)) { pageIndex = next } }
            sentencePosition = Sentence.index(at: pageStart(next), in: sentences)
            // 手动阅读始终由读者决定位置；只有显式“回到朗读处”才恢复跟随。
            persist()
        }
    }
    private func toggleNightMode() {
        if isDarkPaper {
            layout.paper = dayPaper ?? (prefs.kind.dark ? ReaderPaper.terracotta.rawValue : layout.paper)
            dayPaper = nil
            if isDarkPaper { layout.alwaysLight = true }
        } else {
            dayPaper = layout.paper
            layout.paper = ReaderPaper.night.rawValue
        }
    }
    private func shareBook() {
        guard !shareInProgress else { return }
        shareInProgress = true
        // 快照离开主线程后再读附件、编码和写盘；失败或页面关闭后的完成结果都会清理临时文件。
        let snapshot = book, progress = entry?.progress ?? .init(), disk = model.disk
        shareExportTask = Task { @MainActor in
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try ReaderBookExport.write(book: snapshot, progress: progress, disk: disk)
                }.value
                do { try Task.checkCancellation() }
                catch {
                    ExportedBook(url: url).removeTemporaryFile()
                    throw error
                }
                shareItem = ExportedBook(url: url)
            } catch is CancellationError {
                shareItem?.removeTemporaryFile(); shareItem = nil
            } catch { model.message = error.localizedDescription }
            shareInProgress = false
            shareExportTask = nil
        }
    }
}

/// 单书分享的纯文件操作。调用方从 detached task 调用，避免大 EPUB 附件和 JSON 编码阻塞主线程。
enum ReaderBookExport {
    nonisolated static func write(book: Book, progress: ReadingProgress, disk: LibraryDisk?) throws -> URL {
        let exported = ExportedBook(url: ExportedBook.temporaryURL(prefix: book.id))
        do {
            try Task.checkCancellation()
            // TY-07：只含原书与阅读进度（及 EPUB 附件），不含书签、摘记与听书位置。
            let attachment = try disk?.backupAttachment(for: book)
            try Task.checkCancellation()
            let data = try Integrity.encoder().encode(BackupPacket(book: book, progress: progress, epubAttachment: attachment))
            try Task.checkCancellation()
            try data.write(to: exported.url, options: .atomic)
            return exported.url
        } catch {
            exported.removeTemporaryFile()
            throw error
        }
    }
}
private struct RebuildKey: Equatable { let chapter: Int; let size: CGSize; let prefs: ReaderPreferences; let automaticDouble: Bool }
enum ReaderSheet: String, Identifiable { case contents, notes, search, preferences, voice, focus, dictionary; var id: String { rawValue } }

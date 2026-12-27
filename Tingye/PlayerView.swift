import SwiftUI
import AVFoundation

/// 正在听：书封、跟读卡与播放控制；句序号与定位始终真实。
/// 矮屏并排显示书封与标题。大字号或更矮窗口可整页滚动，播放控制固定。
struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingCover = false
    @ObservedObject var player: SpeechPlayer
    /// 从阅读页打开时，「看原文」只需收起；从迷你播放器打开时要翻开这本书。
    var fromReader = false
    @State private var settings = false
    @State private var chaptersSheet = false
    @State private var morePanelShown = false
    @State private var ratePanelShown = false
    @State private var sleepPanelShown = false
    @State private var endingListening = false
    @State private var showingContext = false
    /// 句子流可见高度与当前句高度：长句会被底部控制区挡住，换句时据此把当前句滚进视野。
    @State private var viewportHeight: CGFloat = 0
    @State private var currentHeight: CGFloat = 0
    /// 长句跟读：逐词进度每秒推送数次，用引用类型承载，跟读滚动不触发整页重算（与 followPublisher 的设计一致）。
    @State private var follow = SentenceFollow()
    #if DEBUG
    @State private var isLandscapeLayout = false
    #endif

    private var content: Color { Theme.ink }
    private var theme: AppThemeDirection { AppThemeDirection.current }
    private var usesEdition: Bool { theme.collectionIndex != nil }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            if let book = player.book {
                GeometryReader { geometry in
                    let height = geometry.size.height
                    let coverWidth: CGFloat = height < 800 ? 112 : 144
                    if typeSize.isAccessibilitySize || height < 580 {
                        let visibleWidth = geometry.size.width
                        VStack(spacing: 0) {
                            ScrollView {
                                VStack(spacing: 0) {
                                    hero(book, coverWidth: coverWidth, compact: usesEdition)
                                    VStack(spacing: Theme.space3) {
                                        SentenceProgressControl(player: player)
                                        footer(book)
                                    }
                                    .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space3)
                                    readingContent
                                }
                                // 按可见宽度排版，避免长标题把 ScrollView 无障碍框报到内容理想宽度（如 466pt）。
                                .frame(width: visibleWidth)
                            }
                            .frame(width: visibleWidth)
                            .clipped()
                            .accessibilityIdentifier("player.tools")
                            .accessibilityValue(typeSize.isAccessibilitySize ? "辅助功能字号" : "紧凑高度")
                            // 只固定最重要的播放 / 跳句，其他控件随内容滚动，不挤压正文。
                            transportRow
                                .frame(maxWidth: usesEdition ? 560 : .infinity)
                                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space2)
                                .frame(maxWidth: .infinity)
                                .background(Theme.bg)
                                .overlay(alignment: .top) { InkRule(height: 1.5) }
                                .accessibilityElement(children: .contain)
                                .accessibilitySortPriority(1)
                        }
                        .frame(width: visibleWidth, height: geometry.size.height)
                        .clipped()
                        // 大字号时不自动抢走滚动位置。
                    } else {
                        let compact = height < 700 || (usesEdition && (height < 760 || typeSize >= .xLarge))
                        VStack(spacing: 0) {
                            hero(book, coverWidth: compact ? 72 : coverWidth, compact: compact)
                            followingReadingContent
                            controls(book)
                        }
                    }
                }
                // 横屏时把左右安全区（刘海/灵动岛侧边）让给播放器，几何宽度才是真实全屏宽，
                // 宽>高 的横屏判定才成立；竖屏左右安全区为 0，布局不受影响。
                .ignoresSafeArea(.container, edges: .horizontal)
                #if DEBUG
                .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isLandscapeLayout = $0 }
                #endif
            } else { emptyState }
        }
        .foregroundStyle(content)
        .tint(Theme.accent)
        // 不要同时设 presentationDetents：大号 detent 会把横屏 iPhone 钉成高大于宽的侧卡，
        // compact adaptation / page sizing 无法把播放器铺成宽大于高。
        .presentationDragIndicator(.visible)
        .presentationCompactAdaptation(.fullScreenCover)
        .modifier(PlayerLandscapePageSizing())
        .feedbackOverlay()
        .keepScreenAwake()
        .respectReducedMotion()
        .sheet(isPresented: $showingCover) {
            if let book = player.book {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: Theme.cardInset) {
                            if usesEdition, Theme.jacket(model.covers[book.id], bookID: book.id) == nil {
                                EditionArtwork(theme: theme)
                                    .frame(width: 220, height: 220)
                            } else {
                                BookCoverView(title: book.title, color: book.color, author: book.author, image: Theme.jacket(model.covers[book.id], bookID: book.id), width: 220)
                            }
                            Text(book.title)
                                .font(usesEdition ? Theme.display(22, relativeTo: .title2) : Theme.serif(22))
                                .multilineTextAlignment(.center)
                            Text(book.author).font(.body)
                        }.padding(Theme.space5).frame(maxWidth: .infinity)
                    }
                    .paperBackground().navigationTitle("书籍封面")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showingCover = false } } }
                }
            }
        }
        .confirmationDialog("结束这次听书？", isPresented: $endingListening, titleVisibility: .visible) {
            Button("结束听书", role: .destructive) {
                player.stop()
                if !fromReader { model.showingPlayer = false }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: { Text("阅读进度会保留，随时可以继续。") }
        .sheet(isPresented: $settings) {
            NavigationStack { VoiceSettingsView() }.environmentObject(model).tint(Theme.accent)
        }
        .sheet(isPresented: $chaptersSheet) {
            if let book = player.book {
                NavigationStack { ChapterListView(book: book, player: player).environmentObject(model) }
                    .tint(Theme.accent)
                    .presentationDetents([.medium, .large])
            }
        }
        #if DEBUG
        .task {
            switch UIReview.screen {
            case "player-voice": settings = true
            case "player-chapters": chaptersSheet = true
            default: break
            }
        }
        #endif
    }

    private var readingContent: some View {
        VStack(alignment: .leading, spacing: Theme.space4) {
            VStack(alignment: .leading, spacing: Theme.space1) {
                readingStatus
                sentenceStream
            }
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .modifier(PlayerReadingPanel(theme: theme, inScroll: true))
            if let error = player.error { errorNotice(error).id("player.error") }
        }
        .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space2)
        .frame(maxWidth: 600, alignment: .leading).frame(maxWidth: .infinity)
    }

    /// 只滚动正文，换句时把状态留在卡片顶部。
    private var followingReadingContent: some View {
        VStack(alignment: .leading, spacing: Theme.space1) {
            readingStatus
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.space4) {
                        sentenceStream
                        if let error = player.error { errorNotice(error).id("player.error") }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in follow.manualAt = Date() })
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
                .onAppear { updateFollow(player.followPublisher.value); revealCurrent(proxy, animated: false) }
                .onChange(of: player.position) { updateFollow(player.followPublisher.value); revealCurrent(proxy) }
                .onChange(of: player.chapter) { updateFollow(player.followPublisher.value); revealCurrent(proxy) }
                .onChange(of: currentHeight) { revealCurrent(proxy) }
                .onChange(of: player.error) { _, error in
                    if error != nil { proxy.scrollTo("player.error", anchor: .bottom) }
                }
                .onReceive(player.followPublisher) { offset in
                    updateFollow(offset)
                    // 长句随朗读滚动；手动翻阅后暂停 5 秒，不打断主动阅读。
                    guard sentenceOverflows, Date().timeIntervalSince(follow.manualAt) > 5 else { return }
                    revealCurrent(proxy)
                }
            }
        }
        .modifier(PlayerReadingPanel(theme: theme, inScroll: false))
        .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space2)
        .frame(maxWidth: 600, alignment: .leading).frame(maxWidth: .infinity)
    }

    // MARK: 紧凑书名栏

    private func hero(_ book: Book, coverWidth: CGFloat, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: compact ? Theme.space2 : Theme.space3) {
            HStack(spacing: Theme.space1) {
                Button { dismiss() } label: {
                    HStack(spacing: Theme.space2) {
                        Text("正在听").font(Theme.display(28, relativeTo: .title))
                            .lineLimit(1).minimumScaleFactor(0.75)
                        ThemeIcon(symbol: Icon.collapse, size: 20)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("收起播放器")
                .accessibilityIdentifier("player.collapse")
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    AirPlayButton().frame(width: 44, height: 44)
                    if !typeSize.isAccessibilitySize {
                        Text("音频输出").font(.caption)
                            .foregroundStyle(Theme.ink2)
                            .accessibilityHidden(true)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                Button { morePanelShown = true } label: {
                    ThemeIcon(symbol: Icon.more, size: 24).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("更多听书操作")
                .accessibilityIdentifier("player.more")
                .sheet(isPresented: $morePanelShown) {
                    playerMorePanel(book)
                        .presentationDetents([.medium])
                }
            }
            .buttonStyle(.plain)
            let voiceLayout = usesEdition && typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.space1))
                : AnyLayout(HStackLayout())
            voiceLayout {
                Label(player.voiceLabel, systemImage: Icon.voice)
                if !usesEdition || !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text("辅助朗读").font(.caption)
            }
            .font(.subheadline).foregroundStyle(Theme.ink2)
            if usesEdition {
                editionHero(book, compact: compact)
            } else {
                RowDivider().padding(.vertical, Theme.space1)
                standardHero(book, coverWidth: coverWidth, compact: compact)
            }
        }
        .foregroundStyle(content)
        .padding(.horizontal, Theme.inset).padding(.top, Theme.space2).padding(.bottom, Theme.space2)
        .frame(maxWidth: 600, alignment: .leading).frame(maxWidth: .infinity)
    }

    private func editionHero(_ book: Book, compact: Bool) -> some View {
        let layout = compact && !typeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            coverButton(book) {
                EditionArtwork(theme: theme, animated: player.playing && !player.buffering)
                    .frame(width: compact ? 76 : 166, height: compact ? 76 : 166)
                    .overlay(alignment: .bottomTrailing) {
                        if let cover = model.covers[book.id] {
                            Image(uiImage: cover).resizable().scaledToFit()
                                .frame(width: compact ? 30 : 50, height: compact ? 38 : 64)
                                .shadow(color: .black.opacity(0.23), radius: 4, y: 2)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if Theme.animeEnabled {
                            KitsuneMascot(expression: player.playing ? .listen : .idle, size: compact ? 36 : 52)
                                .offset(x: compact ? -8 : -14, y: compact ? -10 : -18)
                        }
                    }
            }
            bookHeading(book, compact: compact, centered: !compact || typeSize.isAccessibilitySize)
        }
        .frame(maxWidth: .infinity)
    }

    private func standardHero(_ book: Book, coverWidth: CGFloat, compact: Bool) -> some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: Theme.space3)) : AnyLayout(VStackLayout(spacing: Theme.space3))
        return layout {
            coverButton(book) {
                BookCoverView(title: book.title, color: book.color, author: book.author, image: Theme.jacket(model.covers[book.id], bookID: book.id), width: coverWidth)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.heroRadius, style: .continuous))
            }
            bookHeading(book, compact: compact, centered: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.space2)
        .background { VStack { Spacer(); InkRule() } }
        .foregroundStyle(Theme.ink)
    }

    private func coverButton<Cover: View>(_ book: Book, @ViewBuilder cover: () -> Cover) -> some View {
        Button { showingCover = true } label: { cover().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel("查看《\(book.title)》封面")
            .accessibilityIdentifier("player.cover")
    }

    private func bookHeading(_ book: Book, compact: Bool, centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: compact || usesEdition ? Theme.space1 : Theme.space3) {
            Text(book.title)
                .font(usesEdition ? Theme.display(22, relativeTo: .title2) : Theme.serif(22, relativeTo: .title2))
                .foregroundStyle(Theme.ink)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            Text(player.chapterTitle.isEmpty ? "第 \(player.chapter + 1) 章" : player.chapterTitle)
                .font(usesEdition ? .caption.monospacedDigit() : Theme.sans(13))
                .foregroundStyle(Theme.ink3)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .accessibilityLabel("第 \(player.chapter + 1) / \(max(1, player.chapterCount)) 章")
                .accessibilityIdentifier("player.currentChapter")
        }
        .multilineTextAlignment(centered ? .center : .leading)
    }

    // MARK: 句子流：状态固定，正文跟随朗读；上下文可读，轻点定位

    private var readingStatus: some View {
        HStack(spacing: 6) {
            if theme.collectionIndex != nil {
                ThemeSpectrumGlyph(active: player.playing && !player.buffering, color: Theme.accent, secondary: Theme.ink2)
            } else if player.playing && !player.buffering {
                Image(systemName: Icon.listening).symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
            }
            Text(player.buffering ? "正在准备声音" : (player.playing ? "正在朗读" : "朗读已暂停"))
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(Theme.accent)
        .accessibilityIdentifier("player.readingStatus")
    }

    private var sentenceStream: some View {
        VStack(alignment: .leading, spacing: Theme.space3) {
            if showingContext {
                ForEach([2, 1], id: \.self) { back in
                    if player.position - back >= 0, let previous = player.surroundingSentence(before: player.position - back + 1) {
                        lyricLine(previous.text, offset: -back)
                    }
                }
            }
            if let sentence = player.currentSentence {
                Text(sentence.text)
                    .font(Theme.serif(20, relativeTo: .title3))
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(theme.collectionIndex != nil ? 9 : 7)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 将留白纳入滚动目标，句首/句尾定位后字形仍与裁切边界保持距离。
                    .padding(.vertical, Theme.space2)
                    .modifier(PlayerCurrentSentence(theme: theme))
                    .id(player.position)
                    .transition(.opacity)
                    .accessibilityLabel("当前句：\(sentence.text)")
                    .accessibilityIdentifier(Self.currentSentenceID)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { currentHeight = $0 }
                    .id(Self.currentSentenceID)
            } else {
                Text(player.book?.chapters.first?.text ?? "暂无内容")
                    .font(.body).lineSpacing(7).lineLimit(4)
            }
            if showingContext {
                ForEach([1, 2, 3], id: \.self) { ahead in
                    if let next = player.surroundingSentence(after: player.position + ahead - 1) {
                        lyricLine(next.text, offset: ahead)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: player.position)
    }

    private static let currentSentenceID = "player.currentSentence"

    /// 长句跟读状态：fraction 为朗读进度在当前句内的比例（0–1）；manualAt 记录手动翻阅时刻，跟读随后暂停几秒。
    private final class SentenceFollow {
        var fraction = 0.0
        var manualAt = Date.distantPast
    }

    /// 当前句卡片是否比句子流可见区还高（24pt 余量），决定是否启用句内跟读。
    private var sentenceOverflows: Bool { viewportHeight > 0 && currentHeight > viewportHeight - 24 }

    /// 词级朗读进度换算成当前句内比例；换句、跳转或停止时回到句首。
    private func updateFollow(_ chapterOffset: Int?) {
        guard let offset = chapterOffset, let range = player.sentenceRange, range.length > 0 else { follow.fraction = 0; return }
        follow.fraction = min(1, max(0, Double(offset - range.location) / Double(range.length)))
    }

    /// 把当前句滚进视野：放得下时停在上方约四分之一处（上一句仍露出一截）；
    /// 比可见区还高的长句按朗读比例跟随滚动，正在朗读的位置始终留在视野内。内容本就放得下时 ScrollView 不会移动。
    private func revealCurrent(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let anchor = sentenceOverflows ? UnitPoint(x: 0.5, y: follow.fraction) : UnitPoint(x: 0.5, y: 0.25)
        if animated && !reduceMotion { withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.currentSentenceID, anchor: anchor) } }
        else { proxy.scrollTo(Self.currentSentenceID, anchor: anchor) }
    }

    private func lyricLine(_ text: String, offset: Int) -> some View {
        Button { Haptics.light(); player.skip(offset) } label: {
            Text(text)
                .font(Theme.serif(18, relativeTo: .body)).lineSpacing(6)
                .foregroundStyle(Theme.ink2)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("跳到\(offset < 0 ? "前" : "后") \(abs(offset)) 句：\(text)")
    }

    // MARK: 控制区：句子进度、圆形播放键、四个轻量工具

    private func controls(_ book: Book) -> some View {
        VStack(spacing: Theme.space2) {
            InkRule()
            SentenceProgressControl(player: player)
            transportRow
            footer(book)
        }
        .padding(.top, Theme.space2).padding(.bottom, Theme.space2)
        .frame(maxWidth: 560)
        .padding(.horizontal, Theme.inset).padding(.bottom, Theme.space2)
        .frame(maxWidth: 600).frame(maxWidth: .infinity)
        .background(Theme.bg.ignoresSafeArea(edges: .bottom))
    }

    private func returnToReader(_ book: Book) -> some View {
        Button {
            Haptics.light()
            if book.format.uppercased() != "EPUB" {
                if fromReader { dismiss() }
                else { dismiss(); model.showingPlayer = false; model.selectedBook = book }
                return
            }
            if let entry = model.entries.first(where: { $0.id == book.id }) {
                let stored = entry.listeningProgress
                var target = ReadiumSpeechBridge.sentence(book: book, chapter: player.chapter, position: player.position)
                if stored?.chapter == player.chapter && stored?.position == player.position {
                    target.locator = stored?.locator; target.publicationRevision = stored?.publicationRevision
                }
                model.open(entry, target: target)
            }
            dismiss(); model.showingPlayer = false
        } label: {
            footerItem(Icon.read, "原文", primary: true)
        }
        .buttonStyle(PressButtonStyle(scale: 0.94))
        .accessibilityLabel("看原文")
        .accessibilityIdentifier("player.backToReader")
    }

    /// v29 阶段三（p3b）：为当前朗读位置加书签，复用阅读页同款的切换式书签 API（同位置再点即移除）。
    private func listeningBookmarked(_ book: Book) -> Bool {
        model.entries.first { $0.id == book.id }?.bookmarks.contains { $0.chapter == player.chapter && $0.position == player.position } ?? false
    }

    private func toggleListeningBookmark(_ book: Book) {
        Haptics.selection()
        model.bookmark(book.id, chapter: player.chapter, position: player.position, excerpt: player.currentText)
    }

    private var transportRow: some View {
        // 播放键绝对居中，左右跳句键再宽也不会把播放键挤离工具表面中心。
        let playSize: CGFloat = Theme.space7 + Theme.space5
        return ZStack {
            HStack(spacing: typeSize.isAccessibilitySize ? 8 : 20) {
                TransportButton(systemName: Icon.previousLine, label: "上一句") { player.skip(-1) }
                    .frame(maxWidth: .infinity)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .accessibilityIdentifier("player.previousSentence")
                Color.clear.frame(width: playSize, height: 72)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                TransportButton(systemName: Icon.nextLine, label: "下一句") { player.skip(1) }
                    .frame(maxWidth: .infinity)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .accessibilityIdentifier("player.nextSentence")
            }
            ClayButton(systemName: Icon.playback(player.playing),
                       label: player.buffering ? "正在准备声音" : (player.playing ? "暂停朗读" : "继续朗读"),
                       loading: player.buffering) { Haptics.light(); player.toggle() }
            .frame(width: playSize, height: 72)
            .keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(player.buffering ? "正在准备声音" : (player.playing ? "暂停朗读" : "继续朗读"))
            .accessibilityIdentifier("player.toggle")
            #if DEBUG
            .accessibilityValue(isLandscapeLayout ? "横屏布局" : "竖屏布局")
            #endif
        }
        .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 12)
        .frame(maxWidth: .infinity, minHeight: 78)
    }

    private func footer(_ book: Book) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: typeSize >= .xxLarge ? 2 : 5), spacing: Theme.space1) {
            Button { chaptersSheet = true } label: { footerItem(Icon.labeledContents, "目录") }
                .accessibilityLabel("听书目录，第 \(player.chapter + 1) 章")
                .accessibilityIdentifier("player.contents")
            Button { ratePanelShown = true } label: { footerItem(Icon.rate, "\(player.rate.rateText)×", highlighted: player.rate != 1.0) }
                .accessibilityLabel("语速，当前 \(player.rate.rateText) 倍")
                .accessibilityIdentifier("player.rate")
                .sheet(isPresented: $ratePanelShown) { ratePanel.presentationDetents([.medium]) }
            returnToReader(book)
            Button { settings = true } label: { footerItem(Icon.voice, "声音") }
                .accessibilityLabel("声音设置，当前 \(player.voiceLabel)")
                .accessibilityIdentifier("player.voice")
            if player.sleepUntil != nil {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let activeSleep = player.sleepAtChapterEnd || (player.sleepUntil.map { $0 > context.date } ?? false)
                    Button { sleepPanelShown = true } label: { footerItem(Icon.sleepTimer, sleepLabel(at: context.date), highlighted: activeSleep) }
                        .accessibilityLabel("定时停止")
                        .accessibilityValue(activeSleep ? sleepLabel(at: context.date) : "未开启")
                        .accessibilityIdentifier("player.sleep")
                        .sheet(isPresented: $sleepPanelShown) { sleepPanel.presentationDetents([.medium]) }
                }
            } else {
                let activeSleep = player.sleepAtChapterEnd
                Button { sleepPanelShown = true } label: { footerItem(Icon.sleepTimer, sleepLabel(at: Date()), highlighted: activeSleep) }
                    .accessibilityLabel("定时停止")
                    .accessibilityValue(activeSleep ? sleepLabel(at: Date()) : "未开启")
                    .accessibilityIdentifier("player.sleep")
                    .sheet(isPresented: $sleepPanelShown) { sleepPanel.presentationDetents([.medium]) }
            }
        }
        .buttonStyle(.plain)
    }

    /// 语速/定时/更多操作改为带稳定标识的面板，UI 测试不再穿越系统菜单。
    private var ratePanel: some View {
        SheetChrome(title: "语速", onClose: { ratePanelShown = false }) {
            VStack(spacing: Theme.space3) {
                HStack(spacing: Theme.space3) {
                    Button {
                        let next = (max(0.5, player.rate - 0.05) * 20).rounded() / 20
                        Haptics.soft(); player.changeRate(next)
                    } label: {
                        Text("−0.05").font(.subheadline.weight(.medium)).monospacedDigit()
                            .frame(minWidth: 68, minHeight: 44)
                    }
                    .buttonStyle(ChipPillStyle(selected: false))
                    .disabled(player.rate <= 0.501)
                    .accessibilityLabel("减慢语速")
                    .accessibilityIdentifier("player.rate.slower")

                    Text(player.rate.rateText + "×")
                        .font(Theme.display(24, relativeTo: .title3)).monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity)

                    Button {
                        let next = (min(2.0, player.rate + 0.05) * 20).rounded() / 20
                        Haptics.soft(); player.changeRate(next)
                    } label: {
                        Text("+0.05").font(.subheadline.weight(.medium)).monospacedDigit()
                            .frame(minWidth: 68, minHeight: 44)
                    }
                    .buttonStyle(ChipPillStyle(selected: false))
                    .disabled(player.rate >= 1.999)
                    .accessibilityLabel("加快语速")
                    .accessibilityIdentifier("player.rate.faster")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: Theme.space2) {
                    ForEach([0.5, 0.75, 0.8, 0.9, 1.0, 1.1, 1.2, 1.25, 1.35, 1.5, 1.75, 2.0], id: \.self) { value in
                        let selected = abs(player.rate - value) < 0.001
                        Button { Haptics.selection(); player.changeRate(value); ratePanelShown = false } label: { Text(value.rateText + "×") }
                            .buttonStyle(ChipPillStyle(selected: selected))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("player.rate.\(value.rateText)")
                    }
                }
            }
        }
    }

    private var sleepPanel: some View {
        SheetChrome(title: "定时停止", onClose: { sleepPanelShown = false }) {
            VStack(alignment: .leading, spacing: Theme.space3) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: Theme.space2) {
                    Button { Haptics.selection(); player.setSleep(minutes: 0); sleepPanelShown = false } label: { Text("关闭定时") }
                        .buttonStyle(ChipPillStyle(selected: !player.sleepAtChapterEnd && player.sleepUntil == nil))
                        .accessibilityAddTraits(!player.sleepAtChapterEnd && player.sleepUntil == nil ? .isSelected : [])
                        .accessibilityIdentifier("player.sleep.off")
                    Button { Haptics.selection(); player.setSleepAtChapterEnd(true); sleepPanelShown = false } label: { Text("播完本章") }
                        .buttonStyle(ChipPillStyle(selected: player.sleepAtChapterEnd))
                        .accessibilityAddTraits(player.sleepAtChapterEnd ? .isSelected : [])
                        .accessibilityIdentifier("player.sleep.chapterEnd")
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        let selected = !player.sleepAtChapterEnd && player.sleepUntil != nil && player.sleepMinutes == minutes
                        Button { Haptics.selection(); player.setSleep(minutes: minutes); sleepPanelShown = false } label: { Text("\(minutes) 分钟") }
                            .buttonStyle(ChipPillStyle(selected: selected))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("player.sleep.\(minutes)")
                    }
                }
                Text("定时到点前音量会柔和渐弱，避免突然断音惊扰。")
                    .font(.caption).foregroundStyle(Theme.ink3)
            }
        }
    }

    private func playerMorePanel(_ book: Book) -> some View {
        SheetChrome(title: "听书操作", onClose: { morePanelShown = false }) {
            VStack(spacing: 0) {
                HairlineRow { Toggle("显示前后文", isOn: $showingContext).accessibilityIdentifier("player.context") }
                playerMoreRow(Icon.bookmark(listeningBookmarked(book)), listeningBookmarked(book) ? "移除听到处书签" : "为听到处加书签", id: "player.bookmarkListening") { toggleListeningBookmark(book); morePanelShown = false }
                playerMoreRow(Icon.stopListening, "结束听书", id: "player.endListening") { endingListening = true; morePanelShown = false }
            }
        }
    }

    private func playerMoreRow(_ icon: String, _ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HairlineRow(title: title, symbol: icon, disclosure: false)
        }
        .buttonStyle(PressButtonStyle(scale: 0.99))
        .accessibilityIdentifier(id)
    }

    private func footerItem(_ symbol: String, _ title: String, highlighted: Bool = false, primary: Bool = false) -> some View {
        VStack(spacing: 4) {
            ThemeIcon(symbol: symbol, size: 20)
            Text(L(title)).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(highlighted || primary ? .semibold : .regular))
        .foregroundStyle(highlighted || primary ? Theme.accent : Theme.ink2)
        .padding(.vertical, 4)
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: Theme.rowMinHeight)
        .readerToolTile(selected: highlighted, prominent: primary)
        .contentShape(Rectangle())
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }

    private func errorNotice(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.space3) {
            EditorialNotice(title: "朗读暂时中断", detail: error, kind: .failure)
            ViewThatFits(in: .horizontal) {
                HStack { recoveryButtons }
                VStack(alignment: .leading) { recoveryButtons }
            }
        }
        .padding(.leading, Theme.space3).padding(.vertical, 6)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.danger).frame(width: 3) }
    }

    @ViewBuilder private var recoveryButtons: some View {
        Button("重试朗读") { player.resume() }.frame(minHeight: 44)
        Button("检查声音设置") { settings = true }.frame(minHeight: 44)
    }

    private func sleepLabel(at date: Date) -> String {
        if player.sleepAtChapterEnd { return "播完本章" }
        if let until = player.sleepUntil, until > date {
            return "\(Int(ceil(until.timeIntervalSince(date) / 60))) 分后停"
        }
        return "定时"
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("听一卷书，歇一歇眼", systemImage: Icon.listen)
        } description: { Text("打开一本书，轻点耳机，继续书中的旅程。") } actions: {
            if let last = model.lastListenableBook {
                Button("听《\(last.title)》") { model.listen(last.id) }
                    .buttonStyle(PrimaryButtonStyle(height: 44)).frame(maxWidth: 240)
            }
        }
        .foregroundStyle(content)
    }
}

// MARK: - 子组件

/// iOS 18+ 把播放器按页面尺寸铺满容器，横屏时宽大于高，DEBUG 值才能变成「横屏布局」。
/// 只在紧凑宽度（标准 iPhone）上用 page sizing；iPhone Duo 这类宽屏设备属常规宽度，
/// page sizing 会把全屏封面钉成居中的高大于宽侧卡，反而进不了横屏，故常规宽度不施加。
private struct PlayerLandscapePageSizing: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *), horizontalSizeClass == .compact {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}

/// 封套以外的装帧线只落在跟读区边缘，正文、状态和错误提示仍使用独立语义。
private struct PlayerReadingPanel: ViewModifier {
    let theme: AppThemeDirection
    let inScroll: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if theme.collectionIndex != nil {
            content
                .padding(Theme.cardInset)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .glassCard(cornerRadius: Theme.heroRadius)
                .softCardShadow()
        } else if inScroll {
            content.paperPanel()
        } else {
            content
                .padding(Theme.cardInset)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(Theme.surface)
                .overlay { VStack { Spacer(); InkRule() } }
        }
    }
}

private struct PlayerCurrentSentence: ViewModifier {
    let theme: AppThemeDirection

    @ViewBuilder func body(content: Content) -> some View {
        // v33 浪漫主义：四套精品主题的跟读当前句统一为柔底 + 左侧金条。
        if theme.collectionIndex != nil {
            content.padding(.horizontal, 14)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.accent)
                        .frame(width: 3).allowsHitTesting(false).accessibilityHidden(true)
                }
        } else {
            content
        }
    }
}

private struct TransportButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button { action(); Haptics.light() } label: {
            VStack(spacing: 4) {
                ThemeIcon(symbol: systemName, size: 24)
                Text(L(label)).font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.ink)
            .frame(minWidth: 44, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressButtonStyle(scale: 0.94))
        .accessibilityLabel(Text(L(label)))
    }
}

/// 直接拖动本章句子；触摸松手才跳转，VoiceOver / 键盘逐句调整。
/// 拖动中自然跨章或换书时放弃旧目标，不能误跳新章节。
/// 进度轨保留 44pt 触摸区域，拖动手势直接作用在可访问控件上。
private struct SentenceProgressControl: View {
    @ObservedObject var player: SpeechPlayer
    @State private var dragging = false
    @State private var draft: Double = 0
    @State private var originBook: String?
    @State private var originChapter = 0
    private var maxPosition: Double { Double(max(1, player.count - 1)) }
    private var shown: Int { max(0, min(max(0, player.count - 1), dragging ? Int(draft.rounded()) : player.position)) }
    private var progress: Double { player.count <= 1 ? 0 : Double(shown) / maxPosition }
    private var sentenceLabel: String { player.count == 0 ? "本章暂无可朗读文字" : "本章第 \(shown + 1) / \(player.count) 句" }
    private var scrubbing: Bool { player.count > 1 }

    /// Bar heights reflect sampled sentence lengths, not fabricated audio levels.
    private func sentenceTrack(_ tint: Color) -> some View {
        let bars = 56
        return HStack(spacing: 2) {
            ForEach(0..<bars, id: \.self) { bar in
                let index = Int((Double(bar * max(0, player.count - 1)) / Double(bars - 1)).rounded())
                let length = player.sentenceLength(at: index)
                let height = CGFloat(6 + min(28, length / 2))
                Capsule().fill(Double(bar) / Double(bars - 1) <= progress ? tint : Theme.controlTrack)
                    .frame(maxWidth: 4).frame(height: height)
                    .frame(maxWidth: .infinity)
            }
        }
        .background { Capsule().fill(Theme.line.opacity(0.4)).frame(height: 1) }
        .accessibilityHidden(true)
    }

    var body: some View {
        let theme = AppThemeDirection.current
        let edition = theme.collectionIndex != nil
        let tint = edition ? Theme.accent : Theme.ink2
        return VStack(alignment: .leading, spacing: Theme.space2) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    if edition {
                        sentenceTrack(tint)
                    } else {
                        ProgressLine(value: progress, track: Theme.controlTrack, tint: tint, height: Theme.progressHeight)
                            .accessibilityHidden(true)
                    }
                    Circle()
                        .fill(tint)
                        .frame(width: 14, height: 14)
                        .shadow(color: theme.collectionIndex != nil ? tint.opacity(0.4) : .clear, radius: 5)
                        .position(x: min(max(7, geo.size.width * progress), max(7, geo.size.width - 7)), y: 22)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard scrubbing, geo.size.width > 0 else { return }
                        if !dragging {
                            originBook = player.book?.id; originChapter = player.chapter
                            draft = Double(player.position); dragging = true
                        }
                        draft = min(max(0, Double(value.location.x / geo.size.width)), 1) * maxPosition
                    }
                    .onEnded { _ in
                        // 无条件复位：拖动中即使已切到单句章或换书，也不留下 dragging 状态。
                        let target = shown
                        let sameContext = originBook == player.book?.id && originChapter == player.chapter
                        dragging = false; originBook = nil
                        if scrubbing, sameContext { player.seek(target) }
                    })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("播放进度")
                .accessibilityValue(sentenceLabel)
                .accessibilityHint("左右拖动选择句子，松手跳转")
                .accessibilityIdentifier("player.sentence-progress")
                .accessibilityAdjustableAction { direction in
                    guard scrubbing else { return }
                    switch direction {
                    case .increment: player.seek(min(player.position + 1, player.count - 1))
                    case .decrement: player.seek(max(player.position - 1, 0))
                    @unknown default: break
                    }
                }
            }
            .frame(height: 44)
            ViewThatFits(in: .horizontal) {
                HStack { Text(sentenceLabel); Spacer(); estimate }
                VStack(alignment: .leading, spacing: Theme.space1) { Text(sentenceLabel); estimate }
            }
            .font(.caption).monospacedDigit().foregroundStyle(Theme.ink2)

        }
        // 拖动中换书或自然跨章：丢弃旧草稿，松手不再沿用旧进度。
        .onChange(of: player.book?.id) { _, _ in dragging = false; originBook = nil }
        .onChange(of: player.chapter) { _, _ in dragging = false; originBook = nil }
    }
    private var estimate: some View {
        Text(player.estimatedRemainingLabel(from: shown)).foregroundStyle(Theme.ink3)
    }
}

/// 章节滑杆：拖动结束后跳转章节
private struct ChapterProgressSlider: View {
    @ObservedObject var player: SpeechPlayer
    @State private var dragging = false
    @State private var value: Double = 0
    var body: some View {
        Slider(
            value: Binding(
                get: { dragging ? value : Double(player.chapter) },
                set: { value = $0 }
            ),
            in: 0...max(1, Double(player.chapterCount - 1)),
            step: 1
        ) { editing in
            if editing {
                value = Double(player.chapter)
                dragging = true
            } else {
                dragging = false
                let target = max(0, min(player.chapterCount - 1, Int(value.rounded())))
                player.seek(chapter: target, position: 0)
            }
        }
        .tint(Theme.accent)
        .disabled(player.chapterCount <= 1)
        .accessibilityLabel("章节进度")
        .accessibilityValue("第 \(player.chapter + 1) 章，共 \(max(1, player.chapterCount)) 章")
        .onChange(of: player.book?.id) { _, _ in dragging = false; value = Double(player.chapter) }
    }
}

// MARK: - 章节列表（原生 List）

struct ChapterListView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let book: Book
    @ObservedObject var player: SpeechPlayer
    @State private var query = ""
    private var filtered: [(index: Int, chapter: Chapter)] {
        book.chapters.enumerated()
            .filter { query.isEmpty || $0.element.title.localizedCaseInsensitiveContains(query) }
            .map { (index: $0.offset, chapter: $0.element) }
    }
    var body: some View {
        ScrollViewReader { proxy in
            List {
                EditorialIntro(title: book.title,
                    detail: "共 \(book.chapters.count) 章 · 正在听第 \(player.chapter + 1) 章 · \(player.timingLabel) · \(player.rate.rateText)×", eyebrow: "听书目录")
                VStack(spacing: Theme.space2) {
                    HStack {
                        Button { player.skipChapter(-1) } label: { Label("上一章", systemImage: Icon.back) }
                            .disabled(player.chapter == 0)
                        Spacer()
                        Button { player.skipChapter(1) } label: { Label("下一章", systemImage: Icon.disclosure) }
                            .disabled(player.chapter + 1 >= player.chapterCount)
                    }
                    .font(.subheadline).buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    ChapterProgressSlider(player: player)
                }
                .listRowBackground(Theme.surface)
                if filtered.isEmpty { ContentUnavailableView.search(text: query) }
                ForEach(filtered, id: \.index) { item in
                    let current = item.index == player.chapter
                    Button {
                        player.seek(chapter: item.index, position: 0)
                        dismiss()
                    } label: {
                        HStack(spacing: Theme.space3) {
                            Text(String(format: "%02d", item.index + 1))
                                .font(.system(size: 12, weight: current ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(current ? Theme.accent : Theme.ink3)
                                .frame(width: 30, alignment: .leading)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.chapter.title)
                                    .font(Theme.serif(17))
                                    .foregroundStyle(current ? Theme.clayDeep : Theme.ink2)
                                if current {
                                    Text("正在听 · \(Int(player.progress * 100))%")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if current {
                                SealDot(text: "正在听")
                            }
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden)
                    .listRowBackground(current ? Theme.accentSoft : Theme.surface)
                    .id(item.index)
                }
            }
            .listStyle(.insetGrouped)
            .editorialList()
            .background(Theme.bg)
            .searchable(text: $query, prompt: "搜索章节")
            .navigationTitle("听书目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: Icon.close)
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .accessibilityLabel("关闭章节列表")
                }
            }
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(player.chapter, anchor: .center)
                }
            }
        }
    }

}

// MARK: - 听书与声音设置面板（原生 Form）

struct VoiceSettingsView: View {
    @EnvironmentObject var app: AppModel
    @State private var fetchedVoices: [CloudVoice] = []
    @State private var openRouterModels = OpenRouterSpeech.cachedModels
    @State private var loadingOpenRouter = false
    @State private var fetchedGeminiModels: [CloudSpeech.GeminiModel] = VoiceOptions.cachedGeminiModels()
    @State private var voices: [SpeechVoiceCache.Voice] = []
    @State private var voicesLoaded = false
    @State private var notice = ""
    typealias CloudVoice = CloudSpeech.Voice
    @Environment(\.dismiss) var dismiss
    @State private var provider = UserDefaults.standard.string(forKey: "voice.provider") ?? "system"
    @State private var rate = Double(VoiceOptions.load().rate)
    @State private var groupID = UserDefaults.standard.string(forKey: "voice.groupID") ?? ""
    @State private var customURL = UserDefaults.standard.string(forKey: VoiceOptions.customURLKey) ?? ""
    @State private var azureRegion = UserDefaults.standard.string(forKey: "voice.azureRegion") ?? ""
    @State private var voice = ""
    @State private var modelName = ""
    @State private var apiKey = ""
    @State private var error: String?
    @State private var preview: AVAudioPlayer?
    @State private var systemPreview: AVSpeechSynthesizer?
    @State private var previewTask: Task<Void, Never>?
    @State private var previewing = false
    @State private var pausedBookForPreview = false
    @State private var previewRevision = UUID()
    /// 各服务商未保存的修改：切换朗读方式时先存草稿，保存时一并写入，互不覆盖。
    @State private var drafts: [String: Draft] = [:]
    @State private var loadedProvider = ""
    private struct Draft { var voice: String; var model: String; var key: String }
    var body: some View {
        Form {
            EditorialIntro(title: "让文字有自己的声音", detail: "先试听，再保存。声音设置与阅读进度分开保留。")
            Section {
                voiceHero
                    .listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            }
            .listRowBackground(Theme.surface)
            Section {
                NavigationLink {
                    voiceDetail("选择音色") { voiceSection }
                        .task { await loadSystemVoices() }
                } label: { voiceSettingLabel("音色", value: currentVoiceName) }
            }
            .listRowBackground(Theme.surface)
            Section {
                NavigationLink {
                    voiceDetail("朗读节奏") { rateSection }
                } label: { voiceSettingLabel("语速", value: rate.rateText + "×") }
            }
            .listRowBackground(Theme.surface)
            Section {
                NavigationLink { cloudConfiguration } label: {
                    VStack(alignment: .leading, spacing: Theme.space1) {
                        Text("连接云语音服务").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                        Text("GLM / MiniMax / Azure / ElevenLabs / Gemini / OpenRouter / 自定义")
                            .font(.caption).foregroundStyle(Theme.ink2)
                    }.padding(.vertical, 6)
                }
                .accessibilityIdentifier("voice.cloud")
            }
            .listRowBackground(Theme.surface)
            // 底部保存栏会盖住最后一行。留出与保存栏相当的滚动余量。
            Section {
                Color.clear.frame(height: 76).accessibilityHidden(true)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            if error != nil || !notice.isEmpty { voiceNotices }
        }
        .editorialList()
        .navigationTitle("声音与朗读")
        .navigationBarBackButtonHidden().navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }.accessibilityLabel("取消声音设置，不保存修改")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("保存并应用") { save() }
                .buttonStyle(PrimaryButtonStyle(height: 50))
                .accessibilityIdentifier("voice.save")
                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space3)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
                .background(Theme.bg)
        }
        .feedbackOverlay()
        .respectReducedMotion()
        .onAppear {
            if loadedProvider.isEmpty { load(provider) }
            if let cached = SpeechVoiceCache.cached {
                voices = cached
                voicesLoaded = true
            }
        }
        .onDisappear { stopPreview() }
    }

    private var voiceHero: some View {
        VStack(alignment: .leading, spacing: Theme.space3) {
            HStack {
                ThemeIcon(symbol: Icon.listening, size: 32).foregroundStyle(Theme.ink2)
                Spacer()
                Text(provider == "system" ? "离线可用" : "云端合成")
                    .font(.caption).foregroundStyle(Theme.accent)
            }
            Text(VoiceOptions.providerName(provider)).font(Theme.serif(20, relativeTo: .title3))
                .foregroundStyle(Theme.ink)
            Text(provider == "system" ? "使用这台设备的声音，无需密钥。" : currentVoiceSubtitle)
                .font(.caption).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Button { previewing ? stopPreview() : testVoice() } label: {
                Text(previewing ? "停止试听" : "试听当前声音")
            }
            .buttonStyle(TextButtonStyle())
            .accessibilityIdentifier("voice.preview")
        }
        .padding(Theme.cardInset).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func voiceSettingLabel(_ title: String, value: String) -> some View {
        HairlineRow(showsDivider: false) {
            EditorialRow(title: title, value: value, disclosure: false)
        }
    }

    private func voiceDetail<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Form {
            EditorialIntro(title: title, detail: "调整后可返回试听，保存并应用后用于听书。")
            content().listRowBackground(Theme.surface)
        }
        .editorialList()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }

    private var cloudConfiguration: some View {
        Form {
            EditorialIntro(title: "连接云语音", detail: "使用你自己的服务。密钥仅保存在本机钥匙串，试听也会连接服务商。")
            providerSection.listRowBackground(Theme.surface)
            connectionSection.listRowBackground(Theme.surface)
            voiceSection.listRowBackground(Theme.surface)
            voiceNotices
        }
        .editorialList()
        .navigationTitle("连接云语音").navigationBarTitleDisplayMode(.inline)
        .task(id: provider) { await loadSystemVoices() }
        .onDisappear { stopPreview() }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Theme.space3) {
                Button { previewing ? stopPreview() : testVoice() } label: {
                    Text(previewing ? "停止试听" : "试听")
                }
                .buttonStyle(TextButtonStyle())
                .accessibilityIdentifier("voice.preview")
                Button("保存并应用") { save() }
                    .buttonStyle(PrimaryButtonStyle(height: 50))
                    .accessibilityIdentifier("voice.save")
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space3)
            .frame(maxWidth: 760).frame(maxWidth: .infinity).background(Theme.bg)
        }
    }

    private var voiceNotices: some View {
        Section {
            Text(auditionHint).font(.footnote).foregroundStyle(Theme.ink2)
            if let error { EditorialNotice(title: "声音设置需要检查", detail: error, kind: .failure) }
            if !notice.isEmpty { EditorialNotice(title: notice) }
        }
        .listRowBackground(Theme.surface)
    }

    private var providerSection: some View {
        Section {
            Picker("提供方", selection: $provider) {
                Text("系统声音 · 离线").tag("system")
                Text("智谱 GLM").tag("glm")
                Text("MiniMax").tag("minimax")
                Text("Microsoft Azure").tag("azure")
                Text("ElevenLabs").tag("elevenlabs")
                Text("Google Gemini").tag("gemini")
                Text("OpenRouter").tag("openrouter")
                Text("自定义 TTS（OpenAI 兼容）").tag("custom")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("voice.provider")
            .onChange(of: provider) { old, new in
                stopPreview()
                drafts[old] = Draft(voice: voice, model: modelName, key: apiKey)
                fetchedVoices = []; notice = ""; error = nil
                load(new)
            }
        } header: { Text("选择朗读服务") } footer: { Text(providerNote) }
    }

    @ViewBuilder private var connectionSection: some View {
        if provider != "system" {
            Section {
                if provider == "custom" {
                    TextField("服务地址，如 https://example.com/v1", text: $customURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("voice.customURL")
                }
                SecureField(provider == "azure" ? "Speech Key（必填）" : provider == "custom" ? "API Key（自建服务可留空）" : "API Key（必填）", text: $apiKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if provider == "azure" {
                    TextField("区域，例如 eastasia", text: $azureRegion).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if provider == "minimax" {
                    TextField("Group ID（选填）", text: $groupID).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if provider == "openrouter" {
                    AnyView(openRouterConnection)
                } else if provider == "gemini" {
                    Picker("模型", selection: $modelName) {
                        if !geminiOtherModels.isEmpty {
                            Section("语音合成模型 (TTS)") {
                                ForEach(geminiTTSModels, id: \.id) { Text($0.id).tag($0.id) }
                            }
                            Section("其他 Gemini API 模型") {
                                ForEach(geminiOtherModels, id: \.id) { Text($0.id).tag($0.id) }
                            }
                        } else {
                            ForEach(geminiTTSModels, id: \.id) { Text($0.id).tag($0.id) }
                        }
                        if !modelName.isEmpty, !allGeminiModelIDs.contains(modelName) {
                            Text(modelName).tag(modelName)
                        }
                    }
                    Button { refreshGeminiModels() } label: { Label("刷新 Gemini 模型列表", systemImage: Icon.refresh) }
                        .disabled(app.busy || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("voice.gemini.refreshModels")
                    DisclosureGroup("自定义模型") {
                        TextField("模型 ID（如 gemini-3.8-flash-tts）", text: $modelName)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                } else if provider != "azure" {
                    Picker("模型", selection: $modelName) {
                        ForEach(presetModels, id: \.self) { Text($0).tag($0) }
                        if !presetModels.contains(modelName) { Text(modelName).tag(modelName) }
                    }
                    DisclosureGroup("自定义模型") {
                        TextField(provider == "glm" ? "模型 ID（需以 glm 开头，如 glm-tts）" : "模型 ID", text: $modelName).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
            } header: { Text("连接 \(VoiceOptions.providerName(provider))") } footer: { Text(cloudNote) }
        }
    }

    private var voiceSection: some View {
        Section {
            HairlineRow(showsDivider: false) {
                HStack(spacing: Theme.space3) {
                    ThemeIcon(symbol: Icon.voice, size: 21).foregroundStyle(Theme.ink2)
                    VStack(alignment: .leading, spacing: Theme.space1) {
                        Text(currentVoiceName).font(Theme.serif(17)).foregroundStyle(Theme.ink)
                        Text(currentVoiceSubtitle).font(Theme.sans(13)).foregroundStyle(Theme.ink3)
                    }
                    Spacer(minLength: Theme.space2)
                    ThemeIcon(symbol: Icon.checkmark, size: 16).foregroundStyle(Theme.clayDeep)
                }
                .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space2)
                .background(Theme.claySoft)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.clay).frame(width: Theme.ruleMedium) }
            }
            .listRowInsets(EdgeInsets())
            voicePicker
            if provider == "minimax" || provider == "elevenlabs" || provider == "gemini" {
                Button { refreshVoices() } label: { Label("刷新账号音色", systemImage: Icon.refresh) }
                    .disabled(app.busy || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: { Text("音色") }
    }

    private var rateSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.space2) {
                HStack {
                    Text("语速").font(.subheadline)
                    Spacer()
                    Text(rate.rateText + "×").font(.title3.weight(.medium)).monospacedDigit().foregroundStyle(Theme.accent)
                }
                ReaderPreferenceSlider(value: $rate, in: 0.5...2, step: 0.05)
                    .accessibilityLabel("试听与朗读语速").accessibilityValue(rate.rateText + "倍")
            }
        } header: { Text("朗读节奏") } footer: { Text("试听使用当前语速，保存后应用到听书。") }
    }

    // MARK: - Voice Picker

    @ViewBuilder
    private var voicePicker: some View {
        if provider == "system" {
            if !voicesLoaded {
                HStack(spacing: Theme.space2) {
                    ProgressView().controlSize(.small)
                    Text("正在加载音色…").font(.subheadline).foregroundStyle(Theme.ink2)
                }
            }
            Picker("系统声音", selection: $voice) {
                Text("默认中文声音").tag("")
                ForEach(voices, id: \.identifier) { v in
                    Text("\(v.name) · \(v.language)").tag(v.identifier)
                }
                if !voice.isEmpty, !voices.contains(where: { $0.identifier == voice }) {
                    Text(currentVoiceName).tag(voice)
                }
            }
        } else if provider == "glm" {
            Picker("音色", selection: $voice) {
                ForEach(glmVoices, id: \.value) { v in
                    Text(v.label).tag(v.value)
                }
                if !glmVoices.contains(where: { $0.value == voice }) { Text("自定义音色").tag(voice) }
            }
            DisclosureGroup("自定义 / 复刻音色") {
                TextField("音色 ID（如 tongtong 或复刻音色 ID）", text: $voice)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } else if provider == "custom" {
            Picker("音色", selection: $voice) {
                ForEach(customVoices, id: \.value) { Text($0.label).tag($0.value) }
                if !customVoices.contains(where: { $0.value == voice }) { Text(voice.isEmpty ? "未填写" : voice).tag(voice) }
            }
            TextField("音色名（以你的服务为准）", text: $voice)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } else if provider == "azure" {
            Picker("音色", selection: $voice) {
                ForEach(AzureVoices.all, id: \.value) { v in Text(v.label).tag(v.value) }
                if !AzureVoices.all.contains(where: { $0.value == voice }) { Text(voice).tag(voice) }
            }
        } else if provider == "elevenlabs" {
            Picker("音色", selection: $voice) {
                ForEach(elevenVoices, id: \.value) { v in Text(v.label).tag(v.value) }
                if !elevenVoices.contains(where: { $0.value == voice }) { Text("自定义音色").tag(voice) }
            }
            TextField("音色 ID（可从 ElevenLabs 音色库复制）", text: $voice)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } else if provider == "openrouter" {
            AnyView(openRouterVoicePicker)
        } else if provider == "gemini" {
            Picker("音色", selection: $voice) {
                ForEach(geminiVoices, id: \.value) { v in Text(v.label).tag(v.value) }
                if !geminiVoices.contains(where: { $0.value == voice }) { Text("自定义音色").tag(voice) }
            }
            DisclosureGroup("自定义 / 扩展音色") {
                TextField("音色名或 ID（如 Kore、voice_…）", text: $voice)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } else {
            Picker("预设音色", selection: $voice) {
                ForEach(minimaxVoices, id: \.value) { v in Text(v.label).tag(v.value) }
                if !minimaxVoices.contains(where: { $0.value == voice }) { Text("自定义音色").tag(voice) }
            }
        }
    }

    private var glmVoices: [CloudVoice] {
        [("tongtong", "彤彤"), ("chuichui", "锤锤"), ("xiaochen", "小陈"), ("jam", "动动"), ("kazi", "卡子"), ("douji", "豆吉"), ("luodo", "洛多")].map { CloudVoice(value: $0.0, label: $0.1) }
    }

    private var minimaxVoices: [CloudVoice] {
        if !fetchedVoices.isEmpty { return fetchedVoices }
        return zip(["male-qn-qingse", "female-shaonv", "female-yujie", "female-chengshu", "female-tianmei", "presenter_male", "presenter_female", "audiobook_male_1", "audiobook_male_2", "audiobook_female_1", "audiobook_female_2", "male-qn-jingying", "male-qn-badao", "male-qn-daxuesheng", "female-qn-qingse", "female-qn-yujie", "female-qn-chengshu", "female-qn-tianmei"], ["青涩青年", "少女", "御姐", "成熟女性", "甜美女性", "男性主持人", "女性主持人", "有声书男声 1", "有声书男声 2", "有声书女声 1", "有声书女声 2", "精英青年", "霸道青年", "大学生", "青涩女声", "御姐女声", "成熟女声", "甜美女声"]).map { CloudVoice(value: $0.0, label: $0.1) }
    }

    private var geminiVoices: [CloudVoice] {
        fetchedVoices.isEmpty ? GeminiVoices.all : fetchedVoices
    }

    private var geminiTTSModels: [CloudSpeech.GeminiModel] {
        let fetchedTTS = fetchedGeminiModels.filter(\.isTTS)
        guard !fetchedTTS.isEmpty else { return CloudSpeech.geminiPresetModels }
        var seen = Set(fetchedTTS.map(\.id))
        var merged = fetchedTTS
        for preset in CloudSpeech.geminiPresetModels where seen.insert(preset.id).inserted {
            merged.append(preset)
        }
        return merged
    }

    private var geminiOtherModels: [CloudSpeech.GeminiModel] {
        fetchedGeminiModels.filter { !$0.isTTS }
    }

    private var allGeminiModelIDs: Set<String> {
        Set((geminiTTSModels + geminiOtherModels).map(\.id))
    }

    private var providerNote: String {
        switch provider {
        case "system": return "使用设备自带声音，无需联网、免费。可在系统设置 → 辅助功能 → 朗读内容 → 声音中下载更多声音。"
        case "azure": return "使用你自己的 Azure 语音资源（Speech Key + 区域），提供大量中文神经网络音色，有免费额度。"
        case "elevenlabs": return "使用你自己的 ElevenLabs API Key，多语言音色自然，带逐字时间戳。"
        case "openrouter": return "通过 OpenRouter API Key 使用中文语音模型，优先展示低成本选项。"
        case "gemini": return "使用你自己的 Google Gemini API Key，支持所有 Gemini API 可用模型与 30 种预置音色及扩展音色库。"
        case "custom": return "连接任何兼容 OpenAI /audio/speech 接口的朗读服务，包括自建或本机运行的 TTS。"
        default: return "使用你自己的 API Key 直连服务商，音质更自然，按服务商计费。"
        }
    }
    private var cloudNote: String {
        let privacy = "密钥只保存在本机钥匙串；朗读时会将当前句及后续少量句子发送给服务商预合成，试听也会联网，费用按服务商规则计算。"
        switch provider {
        case "minimax": return "支持 MiniMax 国内版按量付费与 Token Plan（sk-cp- 开头）密钥，自动连接 api.minimax.cn。追求低延迟可选 speech-2.8-turbo。" + privacy
        case "azure": return "区域必须与 Azure 语音资源所在区域一致（在 Azure 门户的「密钥和终结点」中查看）。" + privacy
        case "elevenlabs": return "Flash 与 Turbo 模型延迟更低，Multilingual 适合长篇听书。" + privacy
        case "openrouter": return "只列出支持中文且符合价格筛选的模型。试听和播放前会核验可用路由的报价。" + privacy
        case "gemini": return "直连 Google Gemini API（v1beta）。可点击「刷新 Gemini 模型列表」拉取当前密钥支持的全部模型，推荐优先选择带 tts 的语音模型（如 gemini-3.8-flash-tts、gemini-3.8-flash-lite-tts）。" + privacy
        case "custom": return "只接受 https 地址，或局域网 / 本机的 http 地址。模型与音色名以你的服务为准。" + privacy
        default: return "不经过听页服务器。" + privacy
        }
    }
    private var presetModels: [String] {
        switch provider {
        case "glm": return ["glm-tts"]
        case "elevenlabs": return ["eleven_multilingual_v2", "eleven_turbo_v2_5", "eleven_flash_v2_5", "eleven_v3"]
        case "gemini": return CloudSpeech.geminiPresetModels.map(\.id)
        case "custom": return ["tts-1", "tts-1-hd", "gpt-4o-mini-tts"]
        default: return ["speech-2.8-hd", "speech-2.8-turbo", "speech-2.6-hd", "speech-2.6-turbo", "speech-02-hd", "speech-02-turbo", "speech-01-hd", "speech-01-turbo", "t2a-01-hd", "t2a-01"]
        }
    }
    private var customVoices: [CloudVoice] {
        ["alloy", "echo", "fable", "onyx", "nova", "shimmer"].map { CloudVoice(value: $0, label: $0) }
    }
    private var elevenVoices: [CloudVoice] {
        if !fetchedVoices.isEmpty { return fetchedVoices }
        return [CloudVoice(value: "21m00Tcm4TlvDq8ikWAM", label: "Rachel"), CloudVoice(value: "pNInz6obpgDQGcFmaJgB", label: "Adam"),
                CloudVoice(value: "EXAVITQu4vr4xnSDxMaL", label: "Sarah"), CloudVoice(value: "onwK4e9ZLuTAKqWW03F9", label: "Daniel")]
    }

    private var currentVoiceName: String {
        if provider == "system" {
            if voice.isEmpty { return "默认中文声音" }
            return SpeechVoiceCache.name(for: voice) ?? "系统声音"
        }
        if provider == "glm" {
            return glmVoices.first(where: { $0.value == voice })?.label ?? voice
        }
        if provider == "azure" { return AzureVoices.all.first { $0.value == voice }?.label ?? voice }
        if provider == "elevenlabs" { return elevenVoices.first { $0.value == voice }?.label ?? voice }
        if provider == "openrouter" { return voice.isEmpty ? "模型默认音色" : voice }
        if provider == "gemini" {
            return geminiVoices.first(where: { $0.value == voice })?.label
                ?? UserDefaults.standard.string(forKey: "voice.label.gemini." + voice)
                ?? voice
        }
        return minimaxVoices.first(where: { $0.value == voice })?.label ?? voice
    }

    private var currentVoiceSubtitle: String {
        if provider == "system" {
            if voice.isEmpty { return "系统 · 离线" }
            return voices.first(where: { $0.identifier == voice })?.language ?? ""
        }
        return ["glm": "智谱 GLM · 云端", "minimax": "MiniMax · 云端", "azure": "Microsoft Azure · 云端", "elevenlabs": "ElevenLabs · 云端", "gemini": "Google Gemini · 云端", "openrouter": "OpenRouter · 云端"][provider] ?? "云端"
    }

    private func refreshVoices() {
        let key = apiKey, group = groupID, target = provider
        app.run("正在刷新音色") {
            let voices: [CloudVoice]
            if target == "elevenlabs" {
                voices = try await CloudSpeech.elevenLabsVoices(key: key)
                for v in voices { UserDefaults.standard.set(v.label, forKey: "voice.label.elevenlabs." + v.value) }
            } else if target == "gemini" {
                voices = try await CloudSpeech.geminiVoices(key: key)
                for v in voices { UserDefaults.standard.set(v.label, forKey: "voice.label.gemini." + v.value) }
            } else {
                voices = try await CloudSpeech.minimaxVoices(key: key, groupID: group)
            }
            guard provider == target else { return }
            fetchedVoices = voices; notice = "已加载 \(voices.count) 个音色。"
        }
    }

    private var selectedOpenRouterModel: OpenRouterSpeech.Model? {
        openRouterModels.first { $0.id == modelName }
    }

    @ViewBuilder private var openRouterConnection: some View {
        Picker("模型", selection: Binding(
            get: { modelName },
            set: { id in
                stopPreview()
                modelName = id
                voice = selectedOpenRouterModel?.defaultVoice ?? ""
            }
        )) {
            if selectedOpenRouterModel == nil { Text("选择可用模型").tag(modelName) }
            ForEach(openRouterModels) { model in
                let name = model.id == OpenRouterSpeech.recommendedModel ? "推荐 · " + model.name : model.name
                Text(name + " · " + model.price.label).tag(model.id)
            }
        }
        .accessibilityIdentifier("voice.openrouter.model")
        Button {
            Task { await refreshOpenRouterModels(force: true) }
        } label: {
            Label(loadingOpenRouter ? "正在刷新模型…" : "刷新 OpenRouter 模型列表", systemImage: Icon.refresh)
        }
        .disabled(loadingOpenRouter)
        .accessibilityIdentifier("voice.openrouter.refreshModels")
        .task { await refreshOpenRouterModels(force: false) }
        if let selectedOpenRouterModel {
            openRouterVoicePicker
            Text(selectedOpenRouterModel.price.label).font(.footnote)
        }
    }

    @ViewBuilder private var openRouterVoicePicker: some View {
        if let model = selectedOpenRouterModel, !model.voices.isEmpty {
            Picker("音色", selection: $voice) {
                ForEach(model.voices, id: \.self) { Text($0).tag($0) }
                if !model.voices.contains(voice) { Text("模型默认音色").tag(voice) }
            }
            .accessibilityIdentifier("voice.openrouter.voice")
        } else {
            LabeledContent("音色", value: "模型默认音色")
        }
    }

    private func refreshOpenRouterModels(force: Bool) async {
        guard provider == "openrouter", !loadingOpenRouter else { return }
        loadingOpenRouter = true
        defer { loadingOpenRouter = false }
        do {
            let models = try await OpenRouterSpeech.catalog(refresh: force)
            guard !Task.isCancelled, provider == "openrouter" else { return }
            openRouterModels = models
            voice = selectedOpenRouterModel?.selectedVoice(voice) ?? ""
            if models.isEmpty { notice = "暂时没有符合价格筛选的中文语音模型。" }
            else if force { notice = "已加载 \(models.count) 个中文语音模型。" }
            if force { error = nil }
        } catch is CancellationError {} catch {
            if !Task.isCancelled && provider == "openrouter" { self.error = error.localizedDescription }
        }
    }

    private func refreshGeminiModels() {
        let key = apiKey, target = provider
        app.run("正在刷新 Gemini 模型") {
            let models = try await CloudSpeech.geminiModels(key: key)
            VoiceOptions.saveCachedGeminiModels(models)
            guard provider == target else { return }
            fetchedGeminiModels = models
            let ttsCount = models.filter(\.isTTS).count
            notice = "已加载 \(models.count) 个 Gemini 模型（其中 \(ttsCount) 个语音模型）。"
        }
    }

    private var auditionHint: String {
        if previewing { return pausedBookForPreview ? "正在试听，听书已暂停。" : "正在试听当前配置…" }
        if pausedBookForPreview { return "试听后听书保持暂停；返回听书页轻点「播放」即可继续。" }
        return "确认音色后，试听并保存。试听会暂停当前听书。"
    }

    private var configurationIssue: String? {
        if provider == "custom" { return CloudSpeech.customSpeechEndpoint(customURL) == nil ? "请填写有效的自定义 TTS 地址（https，或局域网 / 本机 http）。" : nil }
        if provider != "system" && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请先填写提供方密钥，或选择系统声音。" }
        if provider == "azure" && azureRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写 Azure 语音资源所在区域。" }
        if provider == "openrouter" && selectedOpenRouterModel == nil { return "请刷新 OpenRouter 模型列表并选择可用的中文模型。" }
        if provider == "gemini" && CloudSpeech.geminiNormalizedModelID(modelName) == nil { return "请填写有效的 Gemini 模型 ID。" }
        return nil
    }

    private func stopPreview() {
        previewRevision = UUID(); previewTask?.cancel(); previewTask = nil
        preview?.stop(); preview = nil; systemPreview?.stopSpeaking(at: .immediate); previewing = false
    }

    private func testVoice() {
        if let issue = configurationIssue { error = issue; return }
        stopPreview(); error = nil
        if app.player.playing { app.player.pause(); pausedBookForPreview = true }
        let chosen = VoiceOptions.sanitized(provider: provider, model: modelName, voice: voice)
        let config = (provider, chosen.model, chosen.voice, apiKey, provider == "azure" ? azureRegion : provider == "custom" ? customURL : groupID)
        let speed = rate, revision = previewRevision
        previewing = true
        previewTask = Task { @MainActor in
            defer { if previewRevision == revision { previewing = false } }
            do {
                try Task.checkCancellation()
                try SpeechAudioSession.activate()
                let sample = "你好，这是听页的试听。选一种声音，让阅读慢慢继续。"
                if config.0 == "system" {
                    let line = AVSpeechUtterance(string: sample)
                    line.voice = config.2.isEmpty ? AVSpeechSynthesisVoice(language: "zh-CN") : AVSpeechSynthesisVoice(identifier: config.2)
                    line.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(speed)))
                    let synthesizer = systemPreview ?? AVSpeechSynthesizer()
                    systemPreview = synthesizer
                    synthesizer.speak(line)
                    try await Task.sleep(for: .milliseconds(300))
                    while synthesizer.isSpeaking { try await Task.sleep(for: .milliseconds(150)) }
                } else {
                    let result = try await CloudSpeech.synthesize(sample, provider: config.0, model: config.1, voice: config.2, key: config.3, groupID: config.4)
                    try Task.checkCancellation()
                    guard previewRevision == revision else { return }
                    let audio = try AVAudioPlayer(data: result.audio)
                    audio.enableRate = true; audio.rate = Float(speed); audio.prepareToPlay(); audio.play(); preview = audio
                    while audio.isPlaying { try await Task.sleep(for: .milliseconds(150)) }
                }
            } catch is CancellationError {} catch {
                if previewRevision == revision { self.error = error.localizedDescription }
            }
        }
    }

    private func loadSystemVoices() async {
        guard provider == "system" else { return }
        if let cached = SpeechVoiceCache.cached {
            voices = cached
            voicesLoaded = true
        } else {
            voicesLoaded = false
        }
        let list = await SpeechVoiceCache.load()
        guard !Task.isCancelled else { return }
        voices = list
        voicesLoaded = true
        if let savedVoice = UserDefaults.standard.string(forKey: VoiceOptions.voiceKey("system")),
           let saved = list.first(where: { $0.identifier == savedVoice }) {
            SpeechVoiceCache.rememberName(saved.name, for: saved.identifier)
        }
    }

    /// 读取某个服务商自己的模型、音色与密钥（与播放器同一套键），有未保存的草稿时优先用草稿。
    private func load(_ target: String) {
        VoiceOptions.migrateLegacy()
        loadedProvider = target
        if let draft = drafts[target] { voice = draft.voice; modelName = draft.model; apiKey = draft.key; return }
        let d = UserDefaults.standard
        let chosen = VoiceOptions.sanitized(provider: target, model: d.string(forKey: VoiceOptions.modelKey(target)), voice: d.string(forKey: VoiceOptions.voiceKey(target)))
        voice = chosen.voice; modelName = chosen.model
        apiKey = VoiceOptions.apiKey(target)
    }

    /// 仅保存时提交草稿；切换提供方不会改变正在使用的配置。
    private func save() {
        if let issue = configurationIssue { error = issue; return }
        drafts[provider] = Draft(voice: voice, model: modelName, key: apiKey)
        let d = UserDefaults.standard
        do {
            for (target, draft) in drafts where target != "system" {
                let key = draft.key.trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty { try Keychain.remove(VoiceOptions.secretKey(target)) }
                else { try Keychain.save(Data(key.utf8), key: VoiceOptions.secretKey(target)) }
            }
        } catch { self.error = "无法保存密钥：" + error.localizedDescription; return }
        for (target, draft) in drafts {
            let chosen = VoiceOptions.sanitized(provider: target, model: draft.model, voice: draft.voice)
            d.set(chosen.voice, forKey: VoiceOptions.voiceKey(target))
            if target == "system", let selected = voices.first(where: { $0.identifier == chosen.voice }) {
                SpeechVoiceCache.rememberName(selected.name, for: selected.identifier)
            }
            if target != "system" { d.set(chosen.model, forKey: VoiceOptions.modelKey(target)) }
        }
        d.set(provider, forKey: "voice.provider"); d.set(rate, forKey: "voice.rate")
        d.set(groupID, forKey: "voice.groupID"); d.set(azureRegion, forKey: "voice.azureRegion")
        d.set(customURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: VoiceOptions.customURLKey)
        if provider == "elevenlabs", let label = elevenVoices.first(where: { $0.value == voice })?.label { d.set(label, forKey: "voice.label.elevenlabs." + voice) }
        if provider == "gemini", let label = geminiVoices.first(where: { $0.value == voice })?.label { d.set(label, forKey: "voice.label.gemini." + voice) }
        stopPreview(); app.player.applyOptions(); dismiss()
    }

}

extension Double {
    /// 语速文字，最多两位小数：%.2g 会把 1.75 写成「1.8」。
    var rateText: String { formatted(.number.precision(.fractionLength(0...2))) }
}

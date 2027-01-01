import SwiftUI
import UIKit
import Pow

struct ReaderEditionHeading: View {
    let title: String
    let detail: String
    let direction: AppThemeDirection
    let ink: Color
    let secondary: Color
    let accent: Color
    var compact = false
    var titleIdentifier: String? = nil
    var detailIdentifier: String? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    // v33 浪漫主义：四套精品主题统一居中章题。
    private var centered: Bool { direction.collectionIndex != nil }
    private var font: Font {
        let style: Font.TextStyle = compact ? .headline : .title2
        return Theme.serif(compact ? 17 : (direction.collectionIndex == nil ? 23 : 26), relativeTo: style)
    }

    var body: some View {
        HStack(spacing: 8) {
            if compact && !typeSize.isAccessibilitySize && direction.collectionIndex != nil {
                ThemeBrandEmblem(theme: direction, size: 16, tint: accent)
            }
            VStack(alignment: centered ? .center : .leading, spacing: compact ? Theme.space1 : Theme.space2) {
                if !compact { subtitle }
                if !title.isEmpty {
                    if let titleIdentifier { heading.accessibilityIdentifier(titleIdentifier) }
                    else { heading }
                }
                if compact { subtitle }
            }
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            if !compact && direction.collectionIndex != nil && !typeSize.isAccessibilitySize {
                HStack(spacing: 8) {
                    if direction.isManga {
                        MangaSpeechBubble(text: direction.sfxWord, filled: true)
                            .offset(y: -26)
                    } else if direction.collectionIndex != nil {
                        RomanticMottoBadge(theme: direction)
                            .offset(y: -30)
                    }
                    EditionArtwork(theme: direction)
                        .frame(width: 68, height: 68)
                }
            }
        }
        .padding(.bottom, !compact && direction.collectionIndex != nil ? 9 : 0)
        .overlay(alignment: .bottom) {
            if !compact && direction.collectionIndex != nil {
                Rectangle().fill(ink.opacity(0.18)).frame(height: 1).accessibilityHidden(true)
            }
        }
    }

    private var heading: some View {
        Text(title)
            .font(font)
            .tracking(!compact && direction.collectionIndex != nil ? 2 : 0)
            .foregroundStyle(ink)
            .multilineTextAlignment(centered ? .center : .leading)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }

    private var subtitle: some View {
        let label = Text(detail)
            .font(.caption)
            .foregroundStyle(secondary)
            .lineLimit(1)
        return Group {
            if let detailIdentifier { label.accessibilityIdentifier(detailIdentifier) }
            else { label }
        }
    }
}

struct ReaderTopBar<More: View, Supplement: View>: View {
    struct BookmarkAction {
        let marked: Bool
        var isEnabled = true
        let perform: () -> Void
    }

    struct PaperAction {
        let isDark: Bool
        let perform: () -> Void
    }

    let title: String
    let detail: String
    let onBack: () -> Void
    var bookmark: BookmarkAction?
    var paper: PaperAction?
    @ViewBuilder var more: More
    @ViewBuilder var supplement: Supplement

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: Theme.space1) {
                Button(action: onBack) { ReaderTopBarIcon(symbol: Icon.back) }
                    .accessibilityLabel("返回")
                    .accessibilityIdentifier("reader.back")
                ReaderEditionHeading(title: title, detail: detail, direction: Theme.direction,
                                     ink: Theme.ink, secondary: Theme.ink3, accent: Theme.accent,
                                     compact: true, titleIdentifier: "reader.bookTitle",
                                     detailIdentifier: "reader.currentTitle")
                more
                if let paper {
                    Button(action: paper.perform) { ReaderTopBarIcon(symbol: Icon.dayNight(isDark: paper.isDark)) }
                        .accessibilityLabel(paper.isDark ? "切换日间纸色" : "切换夜间纸色")
                        .accessibilityIdentifier("reader.dayNight")
                }
                if let bookmark {
                    Button(action: bookmark.perform) {
                        ReaderTopBarIcon(symbol: Icon.bookmark(bookmark.marked))
                            .foregroundStyle(bookmark.marked ? Theme.accent : Theme.ink)
                            .id(bookmark.marked)
                            .transition(bookmark.marked ? .movingParts.pop(Theme.accent) : .identity)
                            .animation(.easeOut(duration: 0.25), value: bookmark.marked)
                    }
                    .disabled(!bookmark.isEnabled)
                    .accessibilityLabel(bookmark.marked ? "移除当前位置的书签" : "为当前位置添加书签")
                    .accessibilityAddTraits(bookmark.marked ? .isSelected : [])
                    .accessibilityIdentifier("reader.bookmark")
                }
            }
            supplement
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.insetCompact)
        .padding(.vertical, Theme.space2)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .readingControlSurface(illustrated: true)
    }
}

struct ReaderTopBarIcon: View {
    let symbol: String

    var body: some View {
        ThemeIcon(symbol: symbol, size: 24)
            .frame(width: Theme.iconButtonSize, height: Theme.iconButtonSize)
            .contentShape(Rectangle())
    }
}

struct ReaderDisplaySettings<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            content
            Button("完成") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(height: 50))
                .padding(.horizontal, Theme.space5)
                .padding(.vertical, Theme.space3)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .tint(Theme.accent)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 菜单改变可见范围，分页器仍接收原来的整页尺寸。工具展开后可以纵向滚到页尾。
struct ReaderPageWindow<Content: View>: View {
    let bottomInset: CGFloat
    let pageID: String
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .overlay(alignment: .top) {
                            Color.clear.frame(height: 1).id("reader.pageStart").allowsHitTesting(false)
                        }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                .accessibilityIdentifier("reader.pageWindow")
                .padding(.bottom, bottomInset)
                .onChange(of: pageID) { _, _ in
                    if bottomInset > 0 { proxy.scrollTo("reader.pageStart", anchor: .top) }
                }
            }
        }
    }
}

struct ReaderBottomMenu<Navigation: View, Actions: View>: View {
    private let progress: ReaderProgress?
    private let remaining: String?
    private let listening: ReaderListeningContext?
    @Binding private var listeningExpanded: Bool
    private let navigation: Navigation
    private let actions: ((() -> Void)?) -> Actions

    init(progress: ReaderProgress?, remaining: String? = nil, listening: ReaderListeningContext? = nil,
         listeningExpanded: Binding<Bool> = .constant(false), @ViewBuilder navigation: () -> Navigation,
         @ViewBuilder actions: @escaping ((() -> Void)?) -> Actions) {
        self.progress = progress
        self.remaining = remaining
        self.listening = listening
        _listeningExpanded = listeningExpanded
        self.navigation = navigation()
        self.actions = actions
    }

    var body: some View {
        Group {
            if listeningExpanded, let listening {
                ReaderListeningPanel(player: listening.player, context: listening) { listeningExpanded = false }
            } else {
                VStack(spacing: 2) {
                    if let progress { ReaderProgressSummary(progress: progress, remaining: remaining) }
                    navigation
                    if progress != nil {
                        Rectangle().fill(Theme.line).frame(height: Theme.hairline).accessibilityHidden(true)
                    }
                    actions(listening == nil ? nil : { listeningExpanded = true })
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .foregroundStyle(Theme.ink)
    }
}

struct ReaderToolsPanel<Content: View>: View {
    var height: CGFloat?
    var onContentHeightChange: ((CGFloat) -> Void)?
    @ViewBuilder var content: Content

    var body: some View {
        Group {
            if let height {
                scrollingContent.frame(height: height)
            } else {
                ViewThatFits(in: .vertical) {
                    content.fixedSize(horizontal: false, vertical: true)
                    scrollingContent
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.tools")
        .modifier(ReaderMenuSurface())
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var scrollingContent: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onContentHeightChange?($0) }
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct ReaderMenuSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        return content.clipShape(shape)
            .background { shape.fill(Theme.surface).shadow(color: .black.opacity(0.09), radius: 12, y: 4) }
            .overlay { shape.strokeBorder(Theme.line, lineWidth: Theme.hairline).allowsHitTesting(false) }
    }
}

private struct ReaderProgressSummary: View {
    let progress: ReaderProgress
    let remaining: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { labels; if let remaining { Text(remaining) } }
                .fixedSize(horizontal: true, vertical: false)
            HStack(spacing: 8) { labels }
                .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 2) {
                labels
                if let remaining { Text(remaining) }
            }
        }
        .font(.caption2.weight(.medium))
        .monospacedDigit()
        .foregroundStyle(Theme.ink2)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var labels: some View {
        HStack(spacing: 3) {
            Text(progress.ordinal).accessibilityIdentifier("reader.currentChapter")
            if !progress.unit.isEmpty { Text(L(progress.unit)) }
        }
        Text(L("全书") + " " + ReaderProgress.percent(progress.whole)).accessibilityIdentifier("reader.bookPercent")
        if let within = progress.within {
            Text(L("本章") + " " + ReaderProgress.percent(within)).accessibilityIdentifier("reader.chapterPercent")
        }
    }
}

struct ReaderMenuLabel: View {
    let icon: String
    let title: String
    var prominent = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(prominent ? Theme.accent : Theme.ink)
                .frame(width: 38, height: 24)
                .background(prominent ? Theme.accentSoft : Color.clear, in: Capsule())
            Text(L(title))
                .font(.caption.weight(prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? Theme.accent : Theme.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 46)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L(title))
    }
}

struct ReaderMenuActions: View {
    var listening = false
    let contents: () -> Void
    var search: (() -> Void)?
    var listen: (() -> Void)?
    let notes: () -> Void
    var notesAreBookmarks = false
    let preferences: () -> Void
    var ocr: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize >= .xxLarge {
                Grid(horizontalSpacing: 4, verticalSpacing: 8) {
                    GridRow {
                        contentsButton
                        if let search { searchButton(search) }
                        else if let ocr { ocrButton(ocr) }
                    }
                    GridRow { notesButton; preferencesButton }
                    if search != nil, let ocr {
                        GridRow {
                            ocrButton(ocr)
                            if let listen { listenButton(listen) }
                        }
                    } else if let listen {
                        listenButton(listen).gridCellColumns(2)
                    }
                }
            } else {
                HStack(spacing: 4) {
                    contentsButton
                    if let search { searchButton(search) }
                    if let listen { listenButton(listen) }
                    notesButton
                    if let ocr { ocrButton(ocr) }
                    preferencesButton
                }
            }
        }
        .buttonStyle(PressButtonStyle(scale: 0.94))
    }

    private var contentsButton: some View {
        Button(action: contents) { ReaderMenuLabel(icon: Icon.contents, title: "导航") }
            .accessibilityIdentifier("reader.contents")
    }
    private func searchButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { ReaderMenuLabel(icon: Icon.search, title: "搜索") }
            .accessibilityLabel(L("书内搜索")).accessibilityIdentifier("reader.search")
    }
    private func listenButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ReaderMenuLabel(icon: listening ? Icon.listening : Icon.listen, title: listening ? "听书中" : "听书", prominent: true)
        }
        .accessibilityAddTraits(listening ? .isSelected : [])
        .accessibilityIdentifier(listening ? "reader.openPlayer" : "reader.startListening")
    }
    private var notesButton: some View {
        Button(action: notes) {
            ReaderMenuLabel(icon: notesAreBookmarks ? Icon.bookmark(false) : Icon.excerpt,
                            title: notesAreBookmarks ? "书签" : "摘记")
        }
        .accessibilityLabel(L(notesAreBookmarks ? "查看书签" : "查看本书摘记"))
        .accessibilityIdentifier("reader.notes")
    }
    private var preferencesButton: some View {
        Button(action: preferences) { ReaderMenuLabel(icon: Icon.settings, title: "显示") }
            .accessibilityIdentifier("reader.preferences")
    }
    private func ocrButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { ReaderMenuLabel(icon: "text.viewfinder", title: "识别") }
            .accessibilityLabel("识别本页文字").accessibilityIdentifier("reader.ocr")
    }
}

struct ReaderListeningContext {
    struct Follow {
        let enabled: Bool
        let highlighted: Bool
        let toggle: () -> Void
    }

    let player: SpeechPlayer
    let bookID: String
    let current: ReadingProgress?
    let saved: ReadingProgress?
    var isPDF = false
    var preparing = false
    var follow: Follow?
    let start: (ReadingProgress?) -> Void
    let openPlayer: () -> Void

    static func hasText(_ chapters: [Chapter], indexedCounts: [Int]?) -> Bool {
        if let indexedCounts, indexedCounts.count == chapters.count { return indexedCounts.contains { $0 > 0 } }
        return chapters.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

private struct ReaderListeningPanel: View {
    @ObservedObject var player: SpeechPlayer
    let context: ReaderListeningContext
    let onCollapse: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var settings: PlaybackSettingsPanel.Section?

    private var active: Bool { player.book?.id == context.bookID }

    var body: some View {
        VStack(spacing: 3) {
            header
            if active {
                if let error = player.error {
                    Text(error).font(.caption).foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                transport
            } else {
                startActions
            }
            Rectangle().fill(Theme.line).frame(height: Theme.hairline).accessibilityHidden(true)
            tools
        }
        .buttonStyle(.plain)
        .sheet(item: $settings) { section in
            PlaybackSettingsPanel(player: player, section: section)
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                metadata.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                headerActions
            }
            VStack(alignment: .leading, spacing: 0) {
                metadata
                HStack { Spacer(minLength: 0); headerActions }
            }
        }
    }

    private var metadata: some View {
        HStack(spacing: 7) {
            Image(systemName: Icon.listen)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("听书").font(.subheadline.weight(.semibold))
                positionLabel
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.ink2)
                    .accessibilityIdentifier("reader.listeningPosition")
            }
        }
    }

    @ViewBuilder private var positionLabel: some View {
        if context.preparing || (active && player.buffering) {
            Text("正在准备朗读")
        } else if active {
            if context.isPDF {
                Text("第 \(player.chapter + 1) 页 · 第 \(player.position + 1) / \(player.count) 句")
            } else {
                Text("第 \(player.chapter + 1) 章 · 第 \(player.position + 1) / \(player.count) 句")
            }
        } else if let saved = context.saved {
            if context.isPDF { Text("上次听到第 \(saved.chapter + 1) 页 · 第 \(saved.position + 1) 句") }
            else { Text("上次听到第 \(saved.chapter + 1) 章 · 第 \(saved.position + 1) 句") }
        } else if let current = context.current {
            if context.isPDF { Text("第 \(current.chapter + 1) 页 · 第 \(current.position + 1) 句") }
            else { Text("第 \(current.chapter + 1) 章 · 第 \(current.position + 1) 句") }
        } else {
            Text("正在准备阅读位置")
        }
    }

    private var headerActions: some View {
        HStack(spacing: 4) {
            if active, let follow = context.follow {
                Button(action: follow.toggle) {
                    Label("跟读", systemImage: follow.enabled ? Icon.checkmark : Icon.listening)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .foregroundStyle(follow.enabled ? Theme.accent : Theme.ink2)
                        .background(follow.enabled ? Theme.accentSoft : Color.clear, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(follow.enabled ? "停止跟随" : "回到朗读处")
                .accessibilityValue(follow.highlighted ? "跟读高亮" : "无跟读高亮")
                .accessibilityAddTraits(follow.enabled ? .isSelected : [])
                .accessibilityIdentifier("reader.returnToSpeech")
            }
            Button(action: onCollapse) {
                Label("收起", systemImage: "chevron.down")
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.ink2)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("reader.collapseListening")
        }
    }

    private var transport: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { sentenceButton(-1); playbackButton; sentenceButton(1) }
            VStack(spacing: 0) { playbackButton; HStack { sentenceButton(-1); sentenceButton(1) } }
        }
        .frame(maxWidth: .infinity)
    }

    private func sentenceButton(_ delta: Int) -> some View {
        Button { player.skip(delta) } label: {
            Label(L(delta < 0 ? "上一句" : "下一句"), systemImage: delta < 0 ? Icon.previousLine : Icon.nextLine)
                .font(.caption.weight(.medium))
                .fixedSize()
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier(delta < 0 ? "reader.previousSentence" : "reader.nextSentence")
    }

    private var playbackButton: some View {
        Button { player.toggle() } label: {
            primaryControl {
                ZStack {
                    Label("暂停", systemImage: Icon.playback(true))
                        .opacity(player.playing ? 1 : 0).accessibilityHidden(!player.playing)
                    Label("继续朗读", systemImage: Icon.playback(false))
                        .opacity(player.playing ? 0 : 1).accessibilityHidden(player.playing)
                }
            }
        }
        .accessibilityLabel(player.playing ? "暂停朗读" : "继续朗读")
        .accessibilityValue(context.follow?.highlighted == true ? "跟读高亮" : "无跟读高亮")
        .accessibilityIdentifier("reader.toggle")
    }

    private var startActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { startButtons }
            VStack(spacing: 0) { startButtons }
        }
        .frame(maxWidth: .infinity)
        .disabled(context.preparing)
    }

    @ViewBuilder private var startButtons: some View {
        Button { context.start(context.saved) } label: {
            primaryControl {
                Label(L(context.saved == nil ? "开始朗读" : "继续听"), systemImage: Icon.playback(false))
            }
        }
        .disabled(context.saved == nil && context.current == nil)
        .accessibilityIdentifier("reader.playListening")
        if context.saved != nil, context.current != nil {
            Button { context.start(nil) } label: {
                Text("从此处听").font(.caption.weight(.medium))
                    .fixedSize().padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("reader.playFromCurrent")
        }
    }

    private func primaryControl<Content: View>(@ViewBuilder _ label: () -> Content) -> some View {
        label()
            .font(.caption.weight(.semibold)).fixedSize()
            .padding(.horizontal, 12)
            .frame(minWidth: 82, minHeight: 34)
            .foregroundStyle(Theme.onClay)
            .background(Theme.accent, in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
    }

    private var tools: some View {
        let columns = typeSize >= .xxLarge ? 2 : 4
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 2) {
            Button { settings = .rate } label: { tool(player.rate.rateText + "×", icon: Icon.rate) }
                .accessibilityLabel("语速，当前 \(player.rate.rateText) 倍")
                .accessibilityIdentifier("reader.listeningRate")
            Button { settings = .voice } label: { tool("声音", icon: Icon.voice) }
                .accessibilityIdentifier("reader.listeningVoice")
            Button { settings = .sleep } label: {
                tool("定时", icon: Icon.sleepTimer, highlighted: active && player.hasActiveSleep)
            }
            .disabled(!active)
            .accessibilityIdentifier("reader.listeningSleep")
            Button(action: context.openPlayer) { tool("播放器", icon: Icon.expandUp) }
                .disabled(!active)
                .accessibilityIdentifier("reader.expandPlayer")
        }
    }

    private func tool(_ title: String, icon: String, highlighted: Bool = false) -> some View {
        Label(L(title), systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(highlighted ? Theme.accent : Theme.ink2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// 页脚优先保留两个百分比，空间足够时再显示页码、时间和电量。
struct ReaderProgressFooter: View {
    let progress: ReaderProgress
    let foreground: Color
    var detail: String?

    private var summary: String {
        let book = String(format: L("全书 %@"), ReaderProgress.percent(progress.whole))
        if let within = progress.within {
            return book + "   " + String(format: L("本章 %@"), ReaderProgress.percent(within))
        }
        return book + "   " + progress.ordinal + " " + L(progress.unit)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(summary)
                Spacer(minLength: 0)
                ReaderStatusLine(foreground: foreground)
                if let detail {
                    Spacer(minLength: 0)
                    Text(detail)
                }
            }
            if let detail {
                HStack(spacing: 10) {
                    Text(summary)
                    Spacer(minLength: 0)
                    Text(detail)
                }
            }
            Text(summary).minimumScaleFactor(0.7)
        }
        .font(.caption2).monospacedDigit().lineLimit(1)
        .foregroundStyle(foreground)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reader.statusLine")
    }
}

/// 阅读状态小字：沉浸阅读时系统状态栏隐藏，这里在页面底部常驻当前时间与电量。
/// 时间由 TimelineView 每 30 秒刷新一帧（不逐秒重绘），每帧都直接重读系统电量；
/// 电量 / 充电状态的系统通知只用来立即触发一次重绘。
struct ReaderStatusLine: View {
    let foreground: Color
    @State private var refresh = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let _ = refresh
            let level = UIDevice.current.batteryLevel
            let state = UIDevice.current.batteryState
            let charging = state == .charging || state == .full
            HStack(spacing: 5) {
                Text(Self.timeText(context.date))
                if level >= 0 {
                    Text("·").accessibilityHidden(true)
                    ReaderBatteryGlyph(level: level, charging: charging, tint: foreground)
                    Text("\(Int((level * 100).rounded()))%")
                    if charging { Text(L("充电中")) }
                }
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(foreground)
            .accessibilityElement(children: .combine)
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refresh += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in refresh += 1 }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in refresh += 1 }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func timeText(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
}

/// 按实际百分比填充的电池图形（系统 battery.* 符号只有 5 档）。低电量未充电时用警示色。
struct ReaderBatteryGlyph: View {
    let level: Float
    let charging: Bool
    let tint: Color
    @ScaledMetric(relativeTo: .caption2) private var width: CGFloat = 20
    @ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 9.5

    var body: some View {
        let fraction = CGFloat(min(1, max(0, level)))
        let fill: Color = !charging && level <= 0.2 ? .red : tint
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.28, style: .continuous)
                    .strokeBorder(tint.opacity(0.5), lineWidth: 1)
                RoundedRectangle(cornerRadius: height * 0.16, style: .continuous)
                    .fill(fill)
                    .frame(width: max(1.5, (width - 4) * fraction), height: height - 4)
                    .padding(.leading, 2)
            }
            .frame(width: width, height: height)
            RoundedRectangle(cornerRadius: 0.8)
                .fill(tint.opacity(0.5))
                .frame(width: 1.5, height: height * 0.4)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// 实心的工具层压在正文之上，材质与边线沿用当前典藏主题（TXT / EPUB / 漫画共用）。
    func readingControlSurface(illustrated spansWidth: Bool = false) -> some View {
        let activeTheme = Theme.direction
        let shape = RoundedRectangle(cornerRadius: spansWidth ? 0 : Theme.radius, style: .continuous)
        let fillColor = Theme.surface
        return self.padding(.horizontal, Theme.space3).padding(.vertical, Theme.space2)
            .background {
                if activeTheme.isManga {
                    ZStack {
                        if !spansWidth {
                            shape.fill(Theme.ink.opacity(0.9)).offset(x: 4, y: 4)
                        }
                        shape.fill(fillColor)
                    }
                    .allowsHitTesting(false)
                } else {
                    shape.fill(fillColor)
                        .shadow(color: spansWidth ? .clear : Color.black.opacity(0.08),
                                radius: 12, x: 0, y: 4)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if !spansWidth && activeTheme.collectionIndex != nil {
                    if activeTheme.isManga {
                        // 漫画主题：阅读工具栏变成粗墨线分格面板。
                        shape.strokeBorder(Theme.ink, lineWidth: Theme.ruleHeavy)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    } else {
                        shape.strokeBorder(Theme.chromeStrokeColor, lineWidth: Theme.chromeStrokeWidth)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if spansWidth {
                    Rectangle().fill(activeTheme.isManga ? Theme.ink : Theme.chromeStrokeColor)
                        .frame(height: activeTheme.isManga ? Theme.ruleHeavy : Theme.chromeStrokeWidth)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }

    func readerToolTile(selected: Bool, prominent: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(14, Theme.buttonRadius), style: .continuous)
        return self.background {
            if selected || prominent { shape.fill(Theme.accentSoft) }
        }
        .overlay {
            if selected {
                shape.strokeBorder(Theme.accent, lineWidth: Theme.ruleMedium)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// 阅读页顶栏「更多」：各格式共用的工具面板——自动翻页、离线查词典、导出备份；PDF 另有原版/文字切换。
/// 自制 popover：容器跟随 chrome 纸面（Theme.surface）、圆角 Theme.radius、Theme.line 描边。
struct ReaderMoreMenu: View {
    let book: Book
    let progress: ReadingProgress
    /// 非 nil 时显示「PDF 阅读」分区。
    var pdfTextMode: Binding<Bool>? = nil
    /// 非 nil 时显示「自动翻页」（滚动排版与 PDF 原版页面不适用）。
    var autoTurn: Binding<Int>? = nil
    @EnvironmentObject private var model: AppModel
    @State private var presented = false
    @State private var showsAutoTurn = false
    @State private var pendingAction: (() -> Void)?
    @State private var dictionary = false
    @State private var exporting = false
    @State private var exportTask: Task<Void, Never>?
    @State private var shareItem: ExportedBook?

    var body: some View {
        Button { presented = true } label: { ReaderTopBarIcon(symbol: Icon.more) }
            .buttonStyle(.plain)
            .accessibilityLabel("更多阅读操作")
            .accessibilityIdentifier("reader.more")
            .popover(isPresented: $presented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                panel
                    .presentationCompactAdaptation(.popover)
                    .onDisappear {
                        showsAutoTurn = false
                        let action = pendingAction
                        pendingAction = nil
                        action?()
                    }
            }
            .sheet(isPresented: $dictionary) {
                DictionarySheet().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(item: $shareItem) { item in ShareSheet(items: [item.url], onFinish: { $0.removeTemporaryFile() }) }
            .onDisappear {
                exportTask?.cancel(); exportTask = nil
                shareItem?.removeTemporaryFile(); shareItem = nil
            }
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(showsAutoTurn ? "自动翻页" : "阅读工具")
                    .font(Theme.serif(20)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16).padding(.vertical, 12).accessibilityAddTraits(.isHeader)
                Divider().overlay(Theme.ink3.opacity(0.3))
                if showsAutoTurn, let autoTurn { autoTurnRows(autoTurn) } else { rows }
            }
            .padding(.vertical, 8)
        }
        .frame(width: 300)
        .frame(maxHeight: 540)
        .background(Theme.surface)
        .foregroundStyle(Theme.ink)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }
    }

    @ViewBuilder
    private var rows: some View {
        if let pdfTextMode {
            header("PDF 阅读")
            row(Icon.readingDirection, pdfTextMode.wrappedValue ? "切回原版页面" : "文字阅读（可跟随朗读）", identifier: "reader.pdfTextMode") {
                pdfTextMode.wrappedValue.toggle()
            }
        }
        if let autoTurn {
            header("阅读方式")
            row(Icon.autoTurn, "自动翻页", trailing: autoTurn.wrappedValue == 0 ? "关闭" : "每 \(autoTurn.wrappedValue) 秒", closesPanel: false) {
                showsAutoTurn = true
            }
        }
        header("工具")
        row(Icon.search, "查词典（离线 ECDICT）", identifier: "reader.dictionary") { dictionary = true }
        header("书籍")
        row(Icon.share, exporting ? "正在准备备份…" : "导出备份", identifier: "reader.export") { export() }
        Text("备份只含原书与阅读进度，不含书签、摘记与听书位置。")
            .font(.caption2).foregroundStyle(Theme.ink3)
            .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 8)
    }

    /// 自动翻页子页：选项行以主题强调色对勾标记当前值，选定后关面板。
    @ViewBuilder
    private func autoTurnRows(_ autoTurn: Binding<Int>) -> some View {
        Button { showsAutoTurn = false } label: {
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
            row(Icon.autoTurn, seconds == 0 ? "关闭" : "每 \(seconds) 秒翻一页", checkmarked: autoTurn.wrappedValue == seconds) {
                autoTurn.wrappedValue = seconds
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(L(title))
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink3)
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func row(_ icon: String, _ title: String, identifier: String? = nil, checkmarked: Bool = false, trailing: String? = nil,
                     closesPanel: Bool = true, action: @escaping () -> Void) -> some View {
        let button = Button {
            if closesPanel {
                pendingAction = action
                presented = false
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
        if let identifier { button.accessibilityIdentifier(identifier) } else { button }
    }

    private func export() {
        guard !exporting else { return }
        exporting = true
        // 快照离开主线程后再读附件、编码和写盘；失败或页面关闭后的完成结果都会清理临时文件。
        let snapshot = book, progress = progress, disk = model.disk
        exportTask = Task { @MainActor in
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
            exporting = false
            exportTask = nil
        }
    }
}

/// 自动翻页进行中的提示条：轻点停止。
struct ReaderAutoTurnBadge: View {
    @Binding var seconds: Int
    var body: some View {
        Button { seconds = 0 } label: {
            Label("自动翻页 · 每 \(seconds) 秒 · 轻点停止", systemImage: Icon.autoTurn)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink3)
    }
}

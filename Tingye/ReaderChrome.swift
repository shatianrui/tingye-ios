import SwiftUI
import UIKit

struct ReaderEditionHeading: View {
    let title: String
    let detail: String
    let direction: AppThemeDirection
    let ink: Color
    let secondary: Color
    let accent: Color
    var compact = false
    var titleIdentifier: String? = nil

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
        Text(detail)
            .font(.caption)
            .foregroundStyle(secondary)
            .lineLimit(1)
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

/// 进度与导航共用一块纸面。只有中间的轨道可拖动，两个圆环始终表示实际阅读位置。
struct ReaderBottomMenu<Navigation: View, Actions: View, Playback: View>: View {
    let progress: ReaderProgress?
    var remaining: String?
    @ViewBuilder var navigation: Navigation
    @ViewBuilder var actions: Actions
    @ViewBuilder var playback: Playback

    var body: some View {
        VStack(spacing: 8) {
            if let progress {
                ReaderProgressPanel(progress: progress, remaining: remaining)
                navigation
                Rectangle().fill(Theme.line).frame(height: Theme.hairline)
                    .accessibilityHidden(true)
            }
            actions
            playback
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .padding(.horizontal, 18)
        .padding(.top, 18).padding(.bottom, 10)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Theme.ink)
    }
}

extension View {
    func readerMenuSurface() -> some View {
        let radius: CGFloat = 24
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius)
        return clipShape(shape)
            .background {
                shape.fill(Theme.surface)
                    .shadow(color: Color.black.opacity(0.10), radius: 14, y: -3)
                    .ignoresSafeArea(edges: .bottom)
            }
    }
}

private struct ReaderProgressPanel: View {
    let progress: ReaderProgress
    let remaining: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            meter("全书", symbol: Icon.read, value: progress.whole, tint: Theme.accent, id: "reader.bookPercent") {
                HStack(spacing: 3) {
                    Text(progress.ordinal).accessibilityIdentifier("reader.currentChapter")
                    Text(L(progress.unit))
                }
            }
            if let within = progress.within {
                if !stacked {
                    Rectangle().fill(Theme.line).frame(width: Theme.hairline, height: 30)
                        .accessibilityHidden(true)
                }
                meter("本章", symbol: "text.alignleft", value: within, tint: Theme.ink2, id: "reader.chapterPercent") {
                    Text(remaining ?? progress.sentence ?? "")
                }
            }
        }
        .monospacedDigit()
    }

    private func meter<Detail: View>(_ title: String, symbol: String, value: Double, tint: Color, id: String,
                                     @ViewBuilder detail: () -> Detail) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Theme.controlTrack, lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(value))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(tint)
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(L(title)).font(.caption.weight(.medium)).foregroundStyle(Theme.ink2)
                        .accessibilityHidden(true)
                    Text(ReaderProgress.percent(value)).font(.headline)
                        .accessibilityLabel(L(title) + " " + ReaderProgress.percent(value))
                        .accessibilityIdentifier(id)
                }
                detail().font(.caption).foregroundStyle(Theme.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: typeSize >= .xxLarge ? .leading : .center)
    }
}

struct ReaderMenuLabel: View {
    let icon: String
    let title: String
    var prominent = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: prominent ? 21 : 20, weight: prominent ? .medium : .regular))
                .foregroundStyle(prominent ? Theme.onClay : Theme.ink)
                .frame(width: 42, height: 42)
                .background(prominent ? Theme.accent : Color.clear, in: Circle())
            Text(L(title))
                .font(.caption.weight(prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? Theme.accent : Theme.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L(title))
    }
}

struct ReaderMenuActions: View {
    let listening: Bool
    let listenID: String
    var canListen = true
    let contents: () -> Void
    let search: () -> Void
    let listen: () -> Void
    let notes: () -> Void
    let preferences: () -> Void
    var ocr: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize >= .xxLarge {
                Grid(horizontalSpacing: 4, verticalSpacing: 8) {
                    GridRow { contentsButton; searchButton }
                    GridRow { notesButton; preferencesButton }
                    if let ocr {
                        GridRow { ocrButton(ocr); listenButton }
                    } else {
                        listenButton.gridCellColumns(2)
                    }
                }
            } else {
                HStack(spacing: 4) {
                    contentsButton
                    searchButton
                    listenButton
                    notesButton
                    if let ocr { ocrButton(ocr) }
                    preferencesButton
                }
            }
        }
        .buttonStyle(PressButtonStyle(scale: 0.94))
    }

    private var contentsButton: some View {
        Button(action: contents) { ReaderMenuLabel(icon: Icon.contents, title: "目录") }
            .accessibilityIdentifier("reader.contents")
    }
    private var searchButton: some View {
        Button(action: search) { ReaderMenuLabel(icon: Icon.search, title: "搜索") }
            .accessibilityLabel(L("书内搜索")).accessibilityIdentifier("reader.search")
    }
    private var listenButton: some View {
        Button(action: listen) {
            ReaderMenuLabel(icon: listening ? Icon.listening : Icon.listen, title: listening ? "听书中" : "听书", prominent: true)
        }
        .disabled(!canListen)
        .accessibilityAddTraits(listening ? .isSelected : [])
        .accessibilityIdentifier(listenID)
    }
    private var notesButton: some View {
        Button(action: notes) { ReaderMenuLabel(icon: Icon.excerpt, title: "摘记") }
            .accessibilityLabel(L("查看本书摘记")).accessibilityIdentifier("reader.notes")
    }
    private var preferencesButton: some View {
        Button(action: preferences) { ReaderMenuLabel(icon: Icon.typography, title: "排版") }
            .accessibilityIdentifier("reader.preferences")
    }
    private func ocrButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { ReaderMenuLabel(icon: "text.viewfinder", title: "识别") }
            .accessibilityLabel("识别本页文字").accessibilityIdentifier("reader.ocr")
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
/// 时间由 TimelineView 每 30 秒刷新一帧（不逐秒重绘）；电量走系统变更通知（以 5% 步进），
/// 另在每次时间刷新时顺带重读一次，双保险且都不是轮询热路径。
struct ReaderStatusLine: View {
    let foreground: Color
    @State private var batteryLevel: Float = UIDevice.current.batteryLevel
    @State private var batteryState: UIDevice.BatteryState = UIDevice.current.batteryState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 5) {
                Text(Self.timeText(context.date))
                if batteryLevel >= 0 {
                    Text("·").accessibilityHidden(true)
                    Image(systemName: Self.batterySymbol(level: batteryLevel)).accessibilityHidden(true)
                    Text("\(Int((batteryLevel * 100).rounded()))%")
                    if batteryState == .charging || batteryState == .full { Text(L("充电中")) }
                }
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(foreground)
            .accessibilityElement(children: .combine)
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            batteryLevel = UIDevice.current.batteryLevel
            batteryState = UIDevice.current.batteryState
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            batteryLevel = UIDevice.current.batteryLevel
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            batteryState = UIDevice.current.batteryState
            batteryLevel = UIDevice.current.batteryLevel
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func timeText(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
    private static func batterySymbol(level: Float) -> String {
        switch level {
        case 0.95...: return "battery.100"
        case 0.65...: return "battery.75"
        case 0.40...: return "battery.50"
        case 0.15...: return "battery.25"
        default: return "battery.0"
        }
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

private extension View {
    /// 阅读工具采用实体圆角表面，深浅取决于正文纸色，而非系统材质。
    func readerPaperPanel(paper: Color, ink: Color) -> some View {
        self.background(paper, in: RoundedRectangle(cornerRadius: Theme.heroRadius, style: .continuous))
    }
}

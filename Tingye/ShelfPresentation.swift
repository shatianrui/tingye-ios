import SwiftUI
import UIKit

extension ShelfView {
    /// 「书房」页眉副行：日期 · 星期 + 今日已读时长。
    private var studySubtitle: String { "\(todayDateText) · \(todayReadingText)" }

    private static let studyDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.app
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return formatter
    }()

    var todayDateText: String {
        Self.studyDateFormatter.string(from: Date())
    }

    /// 今日已读口径与统计同源：visibleSessions 中 start 落在今日的 seconds 汇总。
    var todayReadingText: String {
        let calendar = Calendar.current
        let seconds = model.visibleSessions.filter { calendar.isDateInToday($0.start) }.reduce(0) { $0 + $1.seconds }
        let minutes = Int(seconds / 60)
        guard minutes > 0 else { return L("今日还没开始读") }
        return minutes >= 60 ? String(format: L("今日已读 %lld 小时 %lld 分钟"), minutes / 60, minutes % 60) : String(format: L("今日已读 %lld 分钟"), minutes)
    }

    /// 正在读大卡选书，与 StudyRootView 启动自动打开同一口径：最近在读优先，
    /// 其次第一本本地非漫画，再其次第一本本地书；lastReadingBook 本身不排除漫画（用户正在读的优先）。
    private var heroEntry: ShelfEntry? {
        model.lastReadingBook
            ?? model.visibleEntries.first { $0.local && !$0.isComic }
            ?? model.visibleEntries.first { $0.local }
    }

    /// 今日一句数据源：全部可见书目的划线按 date 取最新一条（划线存于各书 entry.highlights，时间字段为 date）。
    var latestHighlight: Highlight? {
        model.visibleEntries.flatMap { $0.highlights ?? [] }.max { $0.date < $1.date }
    }

    @ViewBuilder
    func filmStage(_ books: [ShelfEntry]) -> some View {
        let theme = AppThemeDirection.current
        let preferred = projectedID ?? model.lastReadingBook?.id
        let index = books.firstIndex { $0.id == preferred } ?? 0
        if theme.collectionIndex != nil {
            editionStage(books, index: index, theme: theme)
        } else {
            standardStage(books, index: index, theme: theme)
        }
    }

    private func editionStage(_ books: [ShelfEntry], index: Int, theme: AppThemeDirection) -> some View {
        let entry = theme == .paperEdit ? (books.first { $0.id == model.lastReadingBook?.id } ?? books[index]) : books[index]
        let wideListen = theme == .distantPeaks
        let actions = wideListen || typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 10) {
            if theme != .paperEdit {
                HStack {
                    reelArrow("上一本", Icon.back, enabled: index > 0, showsLabel: !typeSize.isAccessibilitySize) {
                        projectedID = books[index - 1].id
                    }
                    Text(theme == .swissGrid ? "\(activeSortOrder == "progress" ? "按进度" : "最近阅读") · \(index + 1) / \(books.count)" : "正在阅读 · \(index + 1) / \(books.count)")
                        .font(theme == .paperEdit ? Theme.serif(13, relativeTo: .caption) : .caption.monospacedDigit())
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    reelArrow("下一本", Icon.disclosure, enabled: index + 1 < books.count, showsLabel: !typeSize.isAccessibilitySize) {
                        projectedID = books[index + 1].id
                    }
                }.buttonStyle(.plain)
            } else {
                Text("继续读《\(entry.title)》")
                    .font(Theme.serif(13, relativeTo: .caption)).foregroundStyle(Theme.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            EditionFeature(theme: theme, entry: entry)
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                    let delta = value.translation
                    guard abs(delta.width) > max(40, abs(delta.height) * 1.5) else { return }
                    let next = index + (delta.width < 0 ? 1 : -1)
                    if books.indices.contains(next) { projectedID = books[next].id }
                })
            actions {
                Button { Haptics.light(); model.open(entry) } label: {
                    HStack {
                        ThemeIcon(symbol: Icon.read, size: 17)
                        Text(entry.started ? "继续阅读" : "开始阅读")
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(
                    fill: theme == .distantPeaks ? Color.clear : Theme.primaryFill,
                    foreground: theme == .distantPeaks ? Theme.accent : Theme.primaryForeground))
                .accessibilityIdentifier("study.heroContinue")
                if !entry.isComic {
                    let title = model.player.book?.id == entry.id && model.player.playing ? "正在听" : "听书"
                    Button { Haptics.light(); model.listen(entry.id) } label: {
                        HStack {
                            ThemeIcon(symbol: Icon.listen, size: 17)
                            Text(L(title))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(fill: wideListen ? Theme.accent : (theme == .distantPeaks ? .clear : Theme.surface), foreground: wideListen ? Theme.onClay : Theme.ink))
                    .overlay {
                        if theme != .distantPeaks {
                            RoundedRectangle(cornerRadius: Theme.buttonRadius).strokeBorder(Theme.line, lineWidth: 1).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel(Text(L(title)))
                    .accessibilityIdentifier("study.heroListen")
                }
            }
            .overlay(alignment: .top) { if theme == .distantPeaks { RowDivider() } }
            .overlay(alignment: .bottom) { if theme == .distantPeaks { RowDivider() } }
        }.foregroundStyle(Theme.ink)
    }

    private func standardStage(_ books: [ShelfEntry], index: Int, theme: AppThemeDirection) -> some View {
        let boundEdition = theme == .terracotta
        let entry = books[index]
        let countLabel = Text("正在阅读 · \(index + 1) / \(books.count)")
            .font(.caption.monospacedDigit()).foregroundStyle(Theme.accent)
        // 封面轮播：真实书封优先；滑动或箭头换书，选中书由 projectedID 承载。
        let carousel = TabView(selection: Binding(get: { entry.id }, set: { projectedID = $0 })) {
            ForEach(books, id: \.id) { book in
                Group {
                    if let image = model.covers[book.id] {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        BookCoverView(title: book.title, color: book.color, image: nil, width: 114)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).tag(book.id)
                    .task(id: book.id) { await model.loadCoverIfNeeded(book.id) }
            }
        }.tabViewStyle(.page(indexDisplayMode: .never)).accessibilityHidden(true)
        let arrows = HStack {
            reelArrow("上一本", "chevron.left", enabled: index > 0) { projectedID = books[index - 1].id }
            Spacer()
            reelArrow("下一本", "chevron.right", enabled: index + 1 < books.count) { projectedID = books[index + 1].id }
        }
        let cover = ZStack {
            carousel
            arrows
        }.frame(height: boundEdition ? 174 : 156)
        let details = VStack(alignment: .leading, spacing: Theme.space2) {
            Text(entry.title)
                .font(Theme.display(30, relativeTo: .largeTitle))
                .lineSpacing(6)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("study.heroTitle")
            Text(entry.author.isEmpty ? "作者未注明" : entry.author).font(.subheadline)
            if entry.started && entry.chapterCount > 0 {
                Text("第 \(min(max(1, entry.progress.chapter + 1), entry.chapterCount)) / \(entry.chapterCount) \(entry.isComic ? "页" : "章")")
                    .font(.caption).accessibilityIdentifier("study.heroChapter")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        return VStack(alignment: .leading, spacing: Theme.space4) {
            countLabel
            if boundEdition {
                adaptiveRow {
                    cover.frame(width: 128)
                        .background {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Theme.surface2.opacity(0.55))
                                .padding(.horizontal, 18)
                        }
                    VStack(alignment: .leading, spacing: Theme.space2) {
                        details
                        heroActions(entry)
                    }
                }
                ProgressLine(value: entry.started ? entry.readFraction : 0, track: Theme.line, height: 1.5)
                    .accessibilityIdentifier("study.boundEditionProgress")
            } else if typeSize.isAccessibilitySize {
                cover.frame(width: 168)
                details
                heroActions(entry)
            } else {
                ZStack(alignment: .topTrailing) {
                    VStack(alignment: .leading, spacing: Theme.space3) {
                        details
                        heroActions(entry)
                    }
                    .padding(.trailing, 92)
                    cover.frame(width: 128)
                        .offset(x: Theme.space4, y: Theme.space1)
                }
            }
            InkRule()
        }
        .padding(.vertical, Theme.space3)
        .buttonStyle(.plain).foregroundStyle(Theme.heroInk)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func heroActions(_ entry: ShelfEntry) -> some View {
        let continueTitle = entry.started ? "继续阅读" : "开始阅读"
        adaptiveRow {
            Button { Haptics.light(); model.open(entry) } label: {
                HStack(spacing: Theme.space1) {
                    Text(continueTitle).font(Theme.serif(17, relativeTo: .headline))
                    ThemeIcon(symbol: Icon.disclosure, size: 13)
                }
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("study.heroContinue")
            if !entry.isComic {
                Button { Haptics.light(); model.listen(entry.id) } label: {
                    HStack(spacing: Theme.space1) {
                        ThemeIcon(symbol: Icon.listen, size: 14)
                        Text(model.player.book?.id == entry.id && model.player.playing ? "正在听" : "听书")
                            .font(Theme.serif(15, relativeTo: .subheadline))
                    }
                    .foregroundStyle(Theme.ink2)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("study.heroListen")
            }
        }
    }

    private func reelArrow(_ label: String, _ symbol: String, enabled: Bool, showsLabel: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if symbol == Icon.back { ThemeIcon(symbol: symbol, size: 15) }
                if showsLabel { Text(L(label)).font(.caption) }
                if symbol != Icon.back { ThemeIcon(symbol: symbol, size: 15) }
            }
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
            .disabled(!enabled).opacity(enabled ? 1 : 0.3).accessibilityLabel(label)
    }

    @ViewBuilder
    private func heroProgress(_ entry: ShelfEntry) -> some View {
        ProgressLine(value: entry.started ? entry.readFraction : 0)
        if entry.finishedAt != nil {
            Text("已读完 · \(entry.percentText)").font(.caption).foregroundStyle(Theme.accent)
        } else if !entry.started {
            Text("还没开始读").font(.caption).foregroundStyle(Theme.ink3)
        } else {
            HStack(spacing: Theme.space2) {
                Text(entry.percentText)
                    .font(.caption2).foregroundStyle(Theme.ink2).monospacedDigit()
            }
            .padding(.top, Theme.space1)
        }
    }

    /// 保留最新划线数据源，以各主题专属扉页引文卡呈现；不改变每日摘句的轮换规则。
    func todayQuote(_ highlight: Highlight) -> some View {
        let activeTheme = AppThemeDirection.current
        let useLeftBar = activeTheme == .paperEdit || activeTheme == .swissGrid
        return VStack(alignment: .leading, spacing: Theme.space3) {
            HStack {
                Text("今日摘句")
                    .font(Theme.masthead).tracking(Theme.mastheadTracking)
                    .foregroundStyle(Theme.accent)
                Spacer()
                Image(systemName: Icon.quote)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent.opacity(0.75))
                    .accessibilityHidden(true)
            }
            Text("“\(highlight.text)”")
                .font(Theme.serif(18, relativeTo: .body))
                .lineSpacing(6)
                .foregroundStyle(Theme.ink)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            if let entry = model.visibleEntries.first(where: { ($0.highlights ?? []).contains(where: { $0.id == highlight.id }) }) {
                Text("《\(entry.title)》 · \(entry.author.isEmpty ? "佚名" : entry.author)")
                    .font(activeTheme == .swissGrid || activeTheme == .soundField ? .caption.monospaced() : Theme.sans(12))
                    .foregroundStyle(Theme.ink2)
            }
        }
        .padding(.leading, useLeftBar ? Theme.space3 : 0)
        .overlay(alignment: .leading) {
            if useLeftBar {
                RoundedRectangle(cornerRadius: 2).fill(Theme.clay).frame(width: 3)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardInset)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            shape.fill(activeTheme == .paperEdit || activeTheme == .swissGrid ? Theme.surface2 : Theme.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Theme.lineField, lineWidth: activeTheme == .swissGrid ? 1 : Theme.rule)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .softCardShadow()
    }
}

// MARK: - 精品装帧

/// The scenery is tied to the edition. Switching books never replaces the scene
/// with a cover, and never loads a whole publication to manufacture an excerpt.
private struct EditionFeature: View {
    let theme: AppThemeDirection
    let entry: ShelfEntry
    @Environment(\.dynamicTypeSize) private var typeSize

    private var stacked: Bool { typeSize >= .xxLarge }
    private var author: String { entry.author.isEmpty ? "作者未注明" : entry.author }
    private var chapter: String {
        guard entry.started, entry.chapterCount > 0 else { return entry.format }
        let page = min(max(1, entry.progress.chapter + 1), entry.chapterCount)
        return "第 \(page) / \(entry.chapterCount) \(entry.isComic ? "页" : "章")"
    }

    var body: some View {
        VStack(spacing: 12) {
            if theme == .soundField {
                EditionArtwork(theme: theme, animated: true)
                    .frame(height: stacked ? 118 : 229)
                details(centered: true)
            } else if stacked {
                EditionArtwork(theme: theme).frame(height: 106)
                details(centered: false)
            } else if theme == .distantPeaks {
                bamboo
            } else if theme == .swissGrid {
                HStack(spacing: 0) {
                    details(centered: false).frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0).frame(maxWidth: .infinity)
                }
                .frame(minHeight: 188)
                .background(alignment: .trailing) {
                    EditionArtwork(theme: theme, animated: true)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                    .init(color: .black, location: 0.34)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(maxWidth: 218, maxHeight: 210)
                }
            } else {
                HStack(spacing: 4) {
                    details(centered: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    EditionArtwork(theme: theme, animated: true)
                        .frame(maxWidth: 145)
                }
                .frame(minHeight: 136)
            }
            if theme == .paperEdit, let excerpt = entry.editionExcerpt {
                HStack(alignment: .top, spacing: 6) {
                    Text("“").font(Theme.serifBold(28)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                    Text(excerpt).font(Theme.serif(16)).lineSpacing(5)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(theme.plateInk)
        .frame(maxWidth: .infinity)
        .padding(theme == .swissGrid || theme == .soundField ? 12 : 0)
        .background {
            ZStack {
                theme.plateColor
                if Theme.animeEnabled {
                    ScreentoneView(color: theme.plateInk.opacity(0.07))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .overlay(alignment: .topTrailing) {
            if Theme.animeEnabled {
                KitsuneMascot(expression: .read, size: 44)
                    .offset(x: 8, y: -16)
            }
        }
        .overlay(alignment: .topLeading) {
            if Theme.animeEnabled, let index = theme.collectionIndex {
                PanelTalkBadge(number: index)
                    .offset(x: -4, y: -10)
            }
        }
    }

    private func details(centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 10) {
            Text(entry.percentText).font(.caption.bold().monospacedDigit())
                .foregroundStyle(theme == .soundField ? Color(hex: 0xE8C26A) : Theme.accent)
            Text(entry.title)
                .font(Theme.serifBold(entry.title.count > 6 ? 22 : 30, relativeTo: .title))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("study.heroTitle")
                .overlay(alignment: .bottom) {
                    if theme == .paperEdit {
                        Capsule().fill(Theme.accent.opacity(0.42)).frame(height: 2).rotationEffect(.degrees(-1))
                    }
                }
            Text("\(author) · \(chapter)").font(.caption)
                .foregroundStyle(theme == .soundField ? Color(hex: 0xA79A83) : Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("study.heroChapter")
        }.multilineTextAlignment(centered ? .center : .leading)
    }

    private var verticalHeading: some View {
        let split = entry.title.count > 7 ? (entry.title.count + 1) / 2 : entry.title.count
        let left = entry.title.dropFirst(split)
        return HStack(alignment: .top, spacing: 4) {
            if !left.isEmpty { Text(left.map(String.init).joined(separator: "\n")) }
            Text(entry.title.prefix(split).map(String.init).joined(separator: "\n"))
        }
        .font(Theme.serifBold(entry.title.count <= 5 ? 31 : 21, relativeTo: .title2))
        .lineSpacing(3).fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(entry.title))
        .accessibilityIdentifier("study.heroTitle")
    }

    private var bamboo: some View {
        HStack(spacing: 4) {
            if !entry.title.isEmpty && entry.title.count <= 14 && entry.title.allSatisfy({ !$0.isASCII && !$0.isWhitespace }) {
                HStack(alignment: .top, spacing: 7) {
                    Text(chapter.filter { !$0.isWhitespace }.map(String.init).joined(separator: "\n"))
                        .font(.caption).foregroundStyle(Theme.ink2)
                        .accessibilityLabel(Text(chapter)).accessibilityIdentifier("study.heroChapter")
                    VStack(spacing: 6) {
                        Text(author.prefix(6).map(String.init).joined(separator: "\n"))
                            .font(Theme.serif(14)).accessibilityLabel(Text(author))
                        Text(entry.percentText).font(.caption2.bold()).fixedSize()
                            .padding(4).foregroundStyle(Theme.onClay).background(Theme.accent)
                    }
                    verticalHeading
                }
            } else {
                details(centered: false).frame(maxWidth: .infinity, alignment: .leading)
            }
            EditionArtwork(theme: theme, animated: true).frame(maxWidth: 253)
        }
        .frame(maxWidth: .infinity, minHeight: 190)
        .padding(.vertical, 4)
    }
}

extension ShelfEntry {
    var editionExcerpt: String? {
        for candidate in [progress.anchor?.quote, highlights?.max(by: { $0.date < $1.date })?.text, intro] {
            let text = String((candidate ?? "").prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    func spineTitle(limit: Int) -> String {
        guard limit > 0 else { return "" }
        let clean = String(title.lazy.filter { !$0.isWhitespace }.prefix(limit + 1))
        let visible = clean.count > limit ? String(clean.prefix(limit - 1)) + "…" : clean
        return visible.map(String.init).joined(separator: "\n")
    }
    // A stable per-book accent across launches, sort changes and sync.
    var editionIndex: Int { Int(id.utf8.reduce(UInt8(0)) { ($0 &* 31) &+ $1 }) % 6 }
}

struct EditionSpine: View {
    let entry: ShelfEntry
    let cover: UIImage?
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 63
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 216
    private static let tones: [UInt32] = [0x354D49, 0xE9DDC5, 0x59697A, 0xA44B37, 0xD8D3BC, 0x343540]
    var body: some View {
        let index = entry.editionIndex
        let light = index == 1 || index == 4
        return VStack(spacing: 6) {
            if let cover {
                Image(uiImage: cover).resizable().scaledToFit().frame(height: 38)
            }
            Text(entry.spineTitle(limit: cover == nil ? 7 : 5))
                .font(Theme.serifBold(16)).lineSpacing(1)
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
            Text(entry.local ? (entry.started ? entry.percentText : "未读") : "iCloud")
                .font(.caption2.monospacedDigit())
        }
        .padding(.vertical, 14)
        .frame(width: max(width, 54), height: height)
        .foregroundStyle(light ? Color(hex: 0x292820) : Color(hex: 0xFFF8EB))
        .background(Color(hex: Self.tones[index]))
        .overlay {
            VStack {
                Divider().overlay(Color.primary.opacity(0.22))
                Spacer()
                Divider().overlay(Color.primary.opacity(0.22))
            }.padding(.vertical, 7)
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(.white.opacity(0.24)).frame(width: 1).padding(.leading, 5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.15), radius: 2, y: 3)
    }
}

struct FlowerCard: View {
    let entry: ShelfEntry
    let cover: UIImage?
    @Environment(\.colorScheme) private var scheme
    private static let paper: [UInt32] = [0xFAE4DC, 0xE4ECFA, 0xF7EDCA, 0xF1E2F0, 0xF5DDD9, 0xDDECDC]
    private static let night: [UInt32] = [0x473131, 0x273849, 0x413820, 0x423046, 0x492D30, 0x254036]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.title).font(Theme.serifBold(16)).lineLimit(2, reservesSpace: true)
            Text([entry.author, entry.format].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).lineLimit(1)
            HStack(alignment: .bottom, spacing: 4) {
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFit().frame(width: 34, height: 46)
                }
                Spacer(minLength: 0)
                EditionBloom(index: entry.editionIndex).frame(width: 54, height: 54)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Theme.ink)
        .background(Color(hex: (scheme == .dark ? Self.night : Self.paper)[entry.editionIndex]),
                    in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

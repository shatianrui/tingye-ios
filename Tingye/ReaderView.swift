import SwiftUI
import CoreText
import PDFKit
import Pow

enum NativeTypesetter {
    static func attributed(_ chapter: Chapter, preferences: ReaderPreferences) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = preferences.lineSpacing
        paragraph.paragraphSpacing = preferences.paragraphSpacing
        paragraph.firstLineHeadIndent = preferences.indent ? preferences.fontSize * 2 : 0
        paragraph.alignment = preferences.justified ? .justified : .left
        var attributes: [NSAttributedString.Key: Any] = [.font: preferences.uiFont, .foregroundColor: UIColor(preferences.foreground), .paragraphStyle: paragraph]
        if preferences.letterSpacing != 0 { attributes[.kern] = preferences.letterSpacing }
        let string = NSMutableAttributedString(string: ChineseConvert.apply(chapter.text, preferences.convert), attributes: attributes)
        for value in chapter.fields["marks"]?.array ?? [] {
            guard let mark = value.object, let start = mark["start"]?.int, let end = mark["end"]?.int, start >= 0, end > start, end <= string.length else { continue }
            var traits: UIFontDescriptor.SymbolicTraits = []
            if mark["bold"]?.bool == true { traits.insert(.traitBold) }
            if mark["italic"]?.bool == true { traits.insert(.traitItalic) }
            if let descriptor = preferences.uiFont.fontDescriptor.withSymbolicTraits(traits) { string.addAttribute(.font, value: UIFont(descriptor: descriptor, size: preferences.fontSize), range: NSRange(location: start, length: end - start)) }
        }
        return string
    }
    static func pages(_ string: NSAttributedString, size: CGSize) -> [NSRange] {
        guard string.length > 0, size.width > 40, size.height > 40 else { return [NSRange(location: 0, length: string.length)] }
        let setter = CTFramesetterCreateWithAttributedString(string)
        let path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        var result: [NSRange] = [], start = 0
        while start < string.length {
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            var length = visible.length
            if length <= 0 { length = (string.string as NSString).rangeOfComposedCharacterSequence(at: start).length }
            result.append(NSRange(location: start, length: length)); start += length
        }
        return result
    }
    /// 截取一页文字。页首落在段落中间时，单独排版会把它当作段首加上首行缩进，与分页时的宽度不符，页尾的字会被挤出画面，所以去掉这一行的缩进。
    static func page(_ string: NSAttributedString, range: NSRange) -> NSAttributedString {
        let page = string.attributedSubstring(from: range)
        guard range.location > 0, page.length > 0 else { return page }
        let previous = (string.string as NSString).character(at: range.location - 1)
        guard let scalar = Unicode.Scalar(previous), !CharacterSet.newlines.contains(scalar) else { return page }
        let result = NSMutableAttributedString(attributedString: page)
        let first = (page.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        result.enumerateAttribute(.paragraphStyle, in: first) { value, subrange, _ in
            guard let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { return }
            style.firstLineHeadIndent = style.headIndent
            result.addAttribute(.paragraphStyle, value: style, range: subrange)
        }
        return result
    }
}

enum SpeechHighlight {
    static func apply(to source: NSAttributedString, sentence: NSRange?, monochrome: Bool = false, color: UIColor? = nil) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: source)
        let full = NSRange(location: 0, length: result.length)
        if let sentence { let range = NSIntersectionRange(sentence, full); if range.length > 0 { result.addAttribute(.backgroundColor, value: color ?? (monochrome ? UIColor.lightGray : UIColor(Theme.wash)), range: range) } }
        return result
    }
}

/// 一页（构建 141）：正文页是 chapter.text 的字符区间；媒体页是块在 displayBlocks 中的序号，整页只放一个图片/表格块。
enum ReaderPage: Equatable {
    case text(NSRange)
    case media(Int)
}

/// 块级分页：正文块沿用 NativeTypesetter 的 CoreText 分页（坐标仍是 chapter.text 全局区间），
/// 图片/表格块各自独占一页——分页器是纯文本管线（CTFramesetter 切 NSRange，CoreTextPageView 自绘，
/// 不渲染 NSTextAttachment），整块成页保证图片与表格永不被拦腰切断。
enum BlockPaginator {
    static func pages(blocks: [ChapterBlock], string: NSAttributedString, size: CGSize) -> [ReaderPage] {
        let full = NSRange(location: 0, length: string.length)
        var result: [ReaderPage] = []
        for (index, block) in blocks.enumerated() {
            switch block.kind {
            case .text:
                let range = NSIntersectionRange(block.range, full)
                guard range.length > 0 else { continue }
                let sub = string.attributedSubstring(from: range)
                // 块间纯空白（如标签留下的单个换行）不单独成页；其中的字符也不含任何句子，跳过不影响定位。
                guard !sub.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                for local in NativeTypesetter.pages(sub, size: size) {
                    result.append(.text(NSRange(location: range.location + local.location, length: local.length)))
                }
            case .image, .table:
                result.append(.media(index))
            }
        }
        if result.isEmpty { result = [.text(full)] }
        return result
    }
}

/// 滚动模式的坐标换算表：附件增强串与 chapter.text 之间的偏移映射。
/// 每个媒体块在增强串里恰好占 1 个字符（图片是零宽插入，表格是整段替换为 1 字）。
struct ScrollBlockMap: Equatable {
    struct Entry: Equatable { var textRange: NSRange; var augmentedLocation: Int }
    var entries: [Entry] = []
    /// 正文偏移 → 增强串偏移。落在表格内部的偏移折叠到表格附件本身。
    func augmentedOffset(_ offset: Int) -> Int {
        var result = offset
        for entry in entries {
            if offset >= NSMaxRange(entry.textRange) { result -= entry.textRange.length - 1 }
            else if offset > entry.textRange.location { return entry.augmentedLocation }
        }
        return result
    }
    func augmentedRange(_ range: NSRange) -> NSRange {
        let start = augmentedOffset(range.location)
        var end = augmentedOffset(NSMaxRange(range))
        if end < start { end = start }
        if end == start, range.length > 0,
           let entry = entries.first(where: { NSIntersectionRange($0.textRange, range).length > 0 }) {
            // 整段落在一个块内（如表格内部的句子）：高亮落在块本身那一个字符上。
            return NSRange(location: entry.augmentedLocation, length: 1)
        }
        return NSRange(location: start, length: end - start)
    }
    /// 增强串偏移 → 正文偏移。点中附件本身回到块的正文起点。
    func textOffset(_ offset: Int) -> Int {
        var result = offset
        for entry in entries {
            if offset > entry.augmentedLocation { result += entry.textRange.length - 1 }
            else if offset == entry.augmentedLocation { return entry.textRange.location }
        }
        return result
    }
}

/// 滚动模式的附件增强：把图片与表格按块位置织回正文串（UITextView/TextKit 原生渲染 NSTextAttachment）。
/// attributed 主串始终保持纯正文，增强串只供滚动视图使用，两套坐标靠 ScrollBlockMap 换算。
enum ScrollAugmenter {
    static func build(base: NSAttributedString, blocks: [ChapterBlock], book: Book, width: CGFloat, preferences: ReaderPreferences) -> (string: NSAttributedString, map: ScrollBlockMap) {
        let result = NSMutableAttributedString(attributedString: base)
        var map = ScrollBlockMap()
        var shift = 0
        let maxWidth = max(80, width)
        for block in blocks {
            switch block.kind {
            case .text: continue
            case .image(let ref):
                guard let data = book.resourceData(ref), let image = UIImage(data: data) else { continue }
                let size = fitted(image.size, maxWidth: maxWidth, maxHeight: 1200)
                let at = block.range.location + shift
                guard at >= 0, at <= result.length else { continue }
                result.insert(attachmentPiece(image: image, size: size, base: base, at: block.range.location), at: at)
                map.entries.append(.init(textRange: block.range, augmentedLocation: at))
                shift += 1
            case .table(let rows, let header):
                guard let image = TableImageRenderer.image(rows: rows, header: header, maxWidth: maxWidth, preferences: preferences) else { continue }
                let at = block.range.location + shift
                guard at >= 0, at + block.range.length <= result.length else { continue }
                result.replaceCharacters(in: NSRange(location: at, length: block.range.length), with: attachmentPiece(image: image, size: image.size, base: base, at: block.range.location))
                map.entries.append(.init(textRange: block.range, augmentedLocation: at))
                shift += 1 - block.range.length
            }
        }
        return (result, map)
    }
    private static func fitted(_ natural: CGSize, maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        guard natural.width > 0, natural.height > 0 else { return CGSize(width: maxWidth, height: 120) }
        var w = min(natural.width, maxWidth), h = natural.height * w / natural.width
        if h > maxHeight { h = maxHeight; w = natural.width * h / natural.height }
        return CGSize(width: w.rounded(), height: h.rounded())
    }
    /// 附件占位符（U+FFFC）：沿用所在段落样式但去掉首行缩进，避免图片被当作段首文字缩进。
    private static func attachmentPiece(image: UIImage, size: CGSize, base: NSAttributedString, at textOffset: Int) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(origin: .zero, size: size)
        let piece = NSMutableAttributedString(string: "\u{FFFC}", attributes: [.attachment: attachment])
        if base.length > 0 {
            let probe = min(max(0, textOffset), base.length - 1)
            if let style = base.attribute(.paragraphStyle, at: probe, effectiveRange: nil) as? NSParagraphStyle,
               let mutable = style.mutableCopy() as? NSMutableParagraphStyle {
                mutable.firstLineHeadIndent = mutable.headIndent
                piece.addAttribute(.paragraphStyle, value: mutable, range: NSRange(location: 0, length: piece.length))
            }
            if let font = base.attribute(.font, at: probe, effectiveRange: nil) { piece.addAttribute(.font, value: font, range: NSRange(location: 0, length: piece.length)) }
        }
        return piece
    }
}

/// 把表格块栅格化为一张图（滚动模式的附件）：按当前纸色/字体的前景与次色绘制网格，
/// 列宽先按单行自然宽分配、超宽时等比压缩并换行；超高时整体缩放，避免无界大图。
enum TableImageRenderer {
    static func image(rows: [[String]], header: Bool, maxWidth: CGFloat, preferences: ReaderPreferences) -> UIImage? {
        guard !rows.isEmpty else { return nil }
        let columns = max(1, rows.map(\.count).max() ?? 1)
        let fontSize = max(11, preferences.fontSize * 0.66)
        let baseFont = UIFont(descriptor: preferences.uiFont.fontDescriptor, size: fontSize)
        let boldFont = baseFont.fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: fontSize) } ?? baseFont
        let foreground = UIColor(preferences.foreground)
        let lineColor = UIColor(preferences.secondary).withAlphaComponent(0.4)
        let wrap = NSMutableParagraphStyle(); wrap.lineBreakMode = .byWordWrapping
        let pad: CGFloat = 7
        func font(_ row: Int) -> UIFont { header && row == 0 ? boldFont : baseFont }
        var widths = [CGFloat](repeating: 0, count: columns)
        for row in rows {
            for (column, cell) in row.enumerated() {
                widths[column] = max(widths[column], (cell as NSString).size(withAttributes: [.font: baseFont]).width + pad * 2)
            }
        }
        widths = widths.map { max(30, $0) }
        if widths.reduce(0, +) > maxWidth {
            let scale = maxWidth / widths.reduce(0, +)
            widths = widths.map { $0 * scale }
            if widths.reduce(0, +) > maxWidth { let again = maxWidth / widths.reduce(0, +); widths = widths.map { $0 * again } }
        }
        func cellHeight(_ cell: String, width: CGFloat, font: UIFont) -> CGFloat {
            guard !cell.isEmpty else { return font.lineHeight }
            let rect = (cell as NSString).boundingRect(with: CGSize(width: max(10, width - pad * 2), height: .greatestFiniteMagnitude),
                                                       options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                       attributes: [.font: font, .paragraphStyle: wrap], context: nil)
            return ceil(rect.height)
        }
        var rowHeights: [CGFloat] = []
        for (rowIndex, row) in rows.enumerated() {
            var height = font(rowIndex).lineHeight
            for column in 0..<columns { height = max(height, cellHeight(column < row.count ? row[column] : "", width: widths[column], font: font(rowIndex))) }
            rowHeights.append(height + pad * 1.4)
        }
        let width = widths.reduce(0, +), height = rowHeights.reduce(0, +)
        guard width > 0, height > 0 else { return nil }
        let shrink = height > 3000 ? 3000 / height : 1
        let format = UIGraphicsImageRendererFormat(); format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width * shrink, height: height * shrink), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            cg.scaleBy(x: shrink, y: shrink)
            var y: CGFloat = 0
            for (rowIndex, row) in rows.enumerated() {
                let rowHeight = rowHeights[rowIndex]
                if header && rowIndex == 0 { UIColor(preferences.secondary).withAlphaComponent(0.08).setFill(); cg.fill(CGRect(x: 0, y: y, width: width, height: rowHeight)) }
                var x: CGFloat = 0
                for column in 0..<columns {
                    let cell = column < row.count ? row[column] : ""
                    if !cell.isEmpty {
                        (cell as NSString).draw(in: CGRect(x: x + pad, y: y + pad * 0.7, width: widths[column] - pad * 2, height: rowHeight - pad * 1.4),
                                                withAttributes: [.font: font(rowIndex), .foregroundColor: foreground, .paragraphStyle: wrap])
                    }
                    x += widths[column]
                }
                y += rowHeight
                lineColor.setFill(); cg.fill(CGRect(x: 0, y: y - 0.5, width: width, height: 0.5))
            }
            var boundary: CGFloat = 0
            lineColor.setFill()
            for column in 0..<columns { boundary += widths[column]; if boundary < width { cg.fill(CGRect(x: boundary - 0.25, y: 0, width: 0.5, height: height)) } }
            cg.setStrokeColor(lineColor.cgColor); cg.setLineWidth(1)
            cg.stroke(CGRect(x: 0.5, y: 0.5, width: width - 1, height: height - 1))
        }
    }
}

/// 一本书在阅读页中的只读缓存：章节数组、PDF 数据和逐章句子只解析一次。
@MainActor
final class ReaderDocument: ObservableObject {
    let book: Book
    let chapters: [Chapter]
    let isPDF: Bool
    private(set) lazy var pdf: Data? = isPDF ? book.pdf : nil
    private var sentenceCache: [Int: [Sentence]] = [:]
    private var blockCache: [Int: [ChapterBlock]] = [:]
    private var blockMisses: Set<Int> = []
    init(book: Book) { self.book = book; chapters = book.chapters; isPDF = book.isPDF }
    func sentences(_ index: Int) -> [Sentence] {
        if let cached = sentenceCache[index] { return cached }
        let value = chapters.indices.contains(index) ? Sentence.split(chapters[index].text) : []
        sentenceCache[index] = value; return value
    }
    /// 章节块（构建 141）：从既有 document HTML 现算并缓存；nil = 本章无可用块（纯文本章或口径不一致回退）。
    func blocks(_ index: Int) -> [ChapterBlock]? {
        if let cached = blockCache[index] { return cached }
        if blockMisses.contains(index) { return nil }
        let value = chapters.indices.contains(index) ? ChapterBlockParser.blocks(for: chapters[index]) : nil
        if let value { blockCache[index] = value } else { blockMisses.insert(index) }
        return value
    }
}

private struct UncheckedBox<T>: @unchecked Sendable { let value: T }

enum ReaderComfortPreset: String, CaseIterable, Identifiable {
    case balanced, airy, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .balanced: "标准均衡"
        case .airy: "舒朗长读"
        case .large: "护眼大字"
        }
    }
    var metrics: (size: Double, lineSpacing: Double, paragraphSpacing: Double, margin: Double) {
        switch self {
        case .balanced: (19, 12, 16, 26)
        case .airy: (20, 16, 22, 30)
        case .large: (23, 18, 24, 24)
        }
    }
}

/// Only unset typography choices inherit from the edition. A saved choice, including “system”
/// or an explicit indent, keeps the same meaning when changing the interface or the paper.
struct ReaderLayoutSettings: DynamicProperty {
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0
    @AppStorage(AppThemeDirection.storageKey) private var theme = AppThemeDirection.defaultDirection.rawValue
    @AppStorage("app.appearance") private var appearance = "system"
    @AppStorage("reader.fontSize") var size = 19.0
    @AppStorage("reader.font") var fontOverride: String?
    @AppStorage("reader.lineSpacing") var lineSpacingOverride: Double?
    @AppStorage("reader.paragraphSpacing") var paragraphSpacingOverride: Double?
    @AppStorage("reader.margin") var marginOverride: Double?
    @AppStorage("reader.indent") var indentOverride: Bool?
    @AppStorage(ReaderPaper.storageKey) var paper = ReaderPaper.followTheme
    @AppStorage(ReaderPaper.alwaysLightKey) var alwaysLight = false
    @AppStorage("reader.scrolling") var scrolling = false
    @AppStorage("reader.justified") var justified = true
    @AppStorage("reader.letterSpacing") var letterSpacing = 0.0
    @AppStorage("reader.convert") var convert = "none"
    @AppStorage(GeneralSettings.extraDimKey) var extraDim = 0.0
    @AppStorage(GeneralSettings.warmthKey) var warmth = 0.0
    @AppStorage(GeneralSettings.singleHandNextKey) var singleHandNext = false

    func apply(_ preset: ReaderComfortPreset) {
        let m = preset.metrics
        size = m.size
        lineSpacingOverride = m.lineSpacing
        paragraphSpacingOverride = m.paragraphSpacing
        marginOverride = m.margin
    }

    func matches(_ preset: ReaderComfortPreset, allowsEdition: Bool = true) -> Bool {
        let v = values(allowsEdition: allowsEdition)
        let m = preset.metrics
        return abs(size - m.size) < 0.1
            && abs(v.lineSpacing - m.lineSpacing) < 0.1
            && abs(v.paragraphSpacing - m.paragraphSpacing) < 0.1
            && abs(v.margin - m.margin) < 0.1
    }

    var direction: AppThemeDirection { .init(storedValue: theme) }
    var darkAppearance: Bool {
        direction.forcesDarkAppearance || appearance == "dark" || (appearance == "system" && colorScheme == .dark)
    }
    var palette: ReaderPaper.Palette {
        ReaderPaper(storedValue: paper).resolve(darkAppearance: darkAppearance, alwaysLight: alwaysLight)
    }

    func values(allowsEdition: Bool = true) -> ReaderPreferences {
        var prefs = ReaderPreferences()
        if allowsEdition {
            switch direction {
            case .letterpress:
                prefs.font = "serif"; prefs.lineSpacing = 12; prefs.margin = 26
            case .beeswaxRoom:
                prefs.font = "serif"; prefs.lineSpacing = 13; prefs.paragraphSpacing = 18; prefs.indent = false; prefs.margin = 26
            case .cyanotype:
                prefs.font = "serif"; prefs.lineSpacing = 11; prefs.margin = 24
            case .terracottaSteps:
                prefs.font = "serif"; prefs.lineSpacing = 12; prefs.paragraphSpacing = 16; prefs.margin = 26
            case .mintGallery:
                prefs.font = "serif"; prefs.lineSpacing = 13; prefs.margin = 26
            case .grapeGallery:
                prefs.font = "serif"; prefs.lineSpacing = 14; prefs.paragraphSpacing = 20; prefs.indent = false; prefs.margin = 26
            case .pineWorkshop:
                prefs.font = "serif"; prefs.lineSpacing = 11; prefs.paragraphSpacing = 15; prefs.margin = 24
            case .deepSpaceRadio:
                prefs.font = "serif"; prefs.lineSpacing = 12; prefs.margin = 26
            default: break
            }
        }
        prefs.fontSize = size
        prefs.font = fontOverride ?? prefs.font
        prefs.lineSpacing = lineSpacingOverride ?? prefs.lineSpacing
        prefs.paragraphSpacing = paragraphSpacingOverride ?? prefs.paragraphSpacing
        prefs.margin = marginOverride ?? prefs.margin
        prefs.indent = indentOverride ?? prefs.indent
        prefs.paper = paper
        prefs.scrolling = scrolling
        prefs.justified = justified
        prefs.letterSpacing = letterSpacing
        prefs.convert = convert
        prefs.resolvedPaper = palette
        return prefs
    }

    func rendered(allowsEdition: Bool = true) -> ReaderPreferences {
        var prefs = values(allowsEdition: allowsEdition)
        prefs.fontSize *= textScale
        prefs.lineSpacing *= textScale
        prefs.paragraphSpacing *= textScale
        prefs.letterSpacing *= textScale
        return prefs
    }

    func reset() {
        size = 19
        fontOverride = nil
        lineSpacingOverride = nil
        paragraphSpacingOverride = nil
        marginOverride = nil
        indentOverride = nil
        paper = ReaderPaper.followTheme
        scrolling = false
        justified = true
        letterSpacing = 0
        convert = "none"
        extraDim = 0
        warmth = 0
    }
}

struct ReaderEditionHeading: View {
    let title: String
    let detail: String
    let direction: AppThemeDirection
    let ink: Color
    let secondary: Color
    let accent: Color
    var compact = false
    var titleIdentifier: String? = nil

    private var centered: Bool { !compact && direction == .beeswaxRoom }
    private var font: Font {
        let style: Font.TextStyle = compact ? .headline : .title2
        switch direction {
        case .mintGallery: return .system(style, design: .rounded).weight(.semibold)
        default: return Theme.serif(compact ? 17 : 23, relativeTo: style)
        }
    }

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: compact ? Theme.space1 : Theme.space2) {
            if direction.collectionIndex != nil && !compact && direction != .letterpress && direction != .pineWorkshop {
                ReaderEditionMark(direction: direction, color: accent)
            }
            if !compact { subtitle }
            if !title.isEmpty {
                if let titleIdentifier { heading.accessibilityIdentifier(titleIdentifier) }
                else { heading }
            }
            if compact { subtitle }
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(.leading, !compact && (direction == .letterpress || direction == .pineWorkshop) ? 12 : 0)
        .padding(.top, !compact && direction == .cyanotype ? 6 : 0)
        .overlay(alignment: .leading) {
            if !compact && (direction == .letterpress || direction == .pineWorkshop) {
                Canvas { context, size in
                    var lines = Path()
                    let offsets: [CGFloat] = direction == .letterpress ? [0.5, 3.5] : [1.5]
                    for x in offsets {
                        lines.move(to: CGPoint(x: x, y: 0))
                        lines.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    let stroke = direction == .letterpress ? StrokeStyle(lineWidth: 1) : StrokeStyle(lineWidth: 2, dash: [3, 3])
                    context.stroke(lines, with: .color(accent), style: stroke)
                }
                .frame(width: 4)
                .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            if !compact && direction == .cyanotype {
                Rectangle().fill(accent).frame(height: 1)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
    }

    private var heading: some View {
        Text(title)
            .font(font)
            .tracking(!compact && direction == .mintGallery ? 2 : 0)
            .foregroundStyle(ink)
            .multilineTextAlignment(centered ? .center : .leading)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }

    private var subtitle: some View {
        Text(detail)
            .font(direction == .cyanotype || direction == .deepSpaceRadio ? .caption.monospaced() : .caption)
            .foregroundStyle(secondary)
            .lineLimit(1)
    }
}

private struct ReaderEditionMark: View {
    let direction: AppThemeDirection
    let color: Color

    @ViewBuilder var body: some View {
        Group {
            switch direction {
            case .beeswaxRoom:
                HStack(spacing: 6) {
                    Rectangle().fill(color.opacity(0.45)).frame(width: 18, height: 1)
                    Rectangle().fill(color).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                    Rectangle().fill(color.opacity(0.45)).frame(width: 18, height: 1)
                }
            case .cyanotype:
                HStack(spacing: 4) {
                    ForEach(0..<9, id: \.self) { index in
                        Rectangle().fill(color).frame(width: 1, height: index.isMultiple(of: 4) ? 7 : 4)
                    }
                }
            case .terracottaSteps:
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
                    Rectangle().fill(color.opacity(0.5)).frame(width: 28, height: 1.5)
                }
            case .grapeGallery:
                HStack(spacing: 6) {
                    Image(systemName: "diamond.fill").font(.system(size: 7)).foregroundStyle(color)
                    Capsule().fill(color.opacity(0.45)).frame(width: 26, height: 1.5)
                }
            case .mintGallery:
                Capsule().fill(color.opacity(0.6)).frame(width: 34, height: 2.5)
            case .deepSpaceRadio:
                HStack(spacing: 5) {
                    Circle().strokeBorder(color, lineWidth: 1).frame(width: 8, height: 8)
                    Rectangle().fill(color.opacity(0.5)).frame(width: 34, height: 1)
                }
            default:
                Rectangle().fill(color).frame(width: 44, height: 1.5)
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct ReaderView: View {
    @AppStorage(GeneralSettings.hideHomeIndicatorKey) private var hideHomeIndicator = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var measuredStripHeight: CGFloat = 52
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
    @State private var chapter = 0
    @State private var sentencePosition = 0
    @State private var jumpRevision = 0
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
    /// 「更多」工具面板（自制 popover，替代系统 Menu 以便跟随阅读纸面配色）；子页为自动翻页选项。
    @State private var morePresented = false
    @State private var moreShowsAutoTurn = false
    /// 面板条目的待执行动作：先等 popover 完全收起再执行，避免在同一步里
    /// 既收 popover 又 present sheet（书内搜索等），两个呈现抢同一时机导致 App 失去响应/断连。
    @State private var pendingMoreAction: (() -> Void)?
    /// 长按选中的句区间（划线 / 笔记 / 从这句听）
    @State private var selection: ReaderSelection?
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
    private var current: Chapter { chapters[min(max(0, chapter), chapters.count - 1)] }
    private var sentences: [Sentence] { document.sentences(chapter) }
    private var active: Bool { player.book?.id == book.id }
    private var entry: ShelfEntry? { model.entries.first(where: { $0.id == book.id }) }
    private var marked: Bool { entry?.bookmarks.contains { $0.chapter == chapter && $0.position == sentencePosition } == true }
    private var highlightRange: NSRange? { active && following && player.chapter == chapter ? player.sentenceRange : nil }
    private var chapterProgress: Double {
        let total = sentences.count
        guard total > 0 else { return 0 }
        return Double(min(max(0, sentencePosition), total - 1) + 1) / Double(total)
    }
    private var chapterProgressLabel: String { "\(Int(chapterProgress * 100))%" }
    private var chapterRemainingLabel: String? {
        guard !document.isPDF else { return nil }
        let total = (current.text as NSString).length
        guard total > 0 else { return nil }
        let remaining = max(1, total - min(total, currentOffset))
        return ReaderComfortEstimator.remainingText(characters: remaining)
    }
    private var pageLabel: String {
        if document.isPDF { return "第 \(chapter + 1) / \(chapters.count) 页" }
        if scrolling { return "第 \(chapter + 1) / \(chapters.count) 章" }
        let shown = doublePage ? min(pages.count, pageIndex + 2) : pageIndex + 1
        return "\(shown) / \(max(1, pages.count))"
    }

    /// 阅读状态小字的底边距（只在沉浸阅读、即 selection == nil 且工具面板未显示时调用）：
    /// 听书条浮现时位于听书条上方，自动翻页浮排在时位于其上方，其余时候贴近底边。
    private func statusLineBottomPadding() -> CGFloat {
        if active { return measuredStripHeight + 24 }
        if autoTurn > 0 { return 64 }
        return 4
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
            GeometryReader { geometry in
                // 正文始终占据同一视口，悬浮工具只覆盖其上，开合不会触发重新分页。
                let minimumReadingHeight = min(160.0, geometry.size.height * 0.35)
                let toolsHeight = min(measuredToolsHeight, max(80, geometry.size.height - measuredTopBarHeight - minimumReadingHeight - 12))
                Group {
                    if let pdf = document.pdf, !pdfTextMode {
                        PDFReader(data: pdf, bookID: book.id, page: $chapter)
                            .simultaneousGesture(TapGesture().onEnded { toggleChrome() })
                            .onChange(of: chapter) { _, value in model.saveProgress(book.id, chapter: value, position: 0) }
                    } else {
                        textContent
                    }
                }
                .padding(.bottom, active ? max(66, measuredStripHeight + 12) : 0)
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
                        }
                        if !(chrome && selection == nil) && showsListeningStrip {
                            listeningStrip
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredStripHeight = $0 }
                        }
                    }
                    .frame(maxWidth: 760)
                    .padding(.horizontal, 24)
                    .padding(.bottom, chrome || active || selection != nil || autoTurn > 0 ? 12 : 0)
                }
                .overlay(alignment: .bottom) {
                    // 底部菜单栏独立成贴边全宽面板（构建 136）：不再与上面的浮层共用居中限宽容器，
                    // chapterBar 的实心背景由此连续覆盖到屏幕底边，卡间缝与悬浮边距不再透出正文。
                    if chrome && selection == nil {
                        ScrollView {
                            VStack(spacing: 10) {
                                if active && !following { returnPill }
                                chapterBar(bottomInset: geometry.safeAreaInsets.bottom)
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredToolsHeight = $0 }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .accessibilityIdentifier("reader.tools")
                        .frame(height: toolsHeight)
                    }
                }
                .overlay(alignment: .bottom) {
                    // 阅读状态小字（时间 · 电量）：只在沉浸阅读时常驻底部；选区面板浮现或底部
                    // 工具面板打开时整行隐藏（构建 139：面板打开时它压在面板上沿的正文上看不清），
                    // 听书条 / 自动翻页浮排出现时上移到其上方，不重叠、不拦截手势。
                    if selection == nil && !chrome {
                        ReaderStatusLine(foreground: prefs.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.bottom, statusLineBottomPadding())
                            .allowsHitTesting(false)
                            .accessibilityIdentifier("reader.statusLine")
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
            let target = LocatorBridge.textTarget(jumpTarget.target, in: book).0
            model.readerJump = nil; following = false
            jump(chapter: target.chapter, position: target.position)
        }
        .feedbackOverlay()
        .respectReducedMotion()
        .onAppear {
            model.setReadingSurface(book.id, visible: true)
            model.recordActivity(.reading, for: book.id)
            let progress = entry?.progress ?? .init()
            chapter = min(max(0, progress.chapter), chapters.count - 1)
            // 构建 142：有锚点时先校验坐标处的句子，不一致就在本章内按文本重定位；
            // 无锚点 / 全部失败时回落原句序号钳制（旧行为）。随后 persist() 会把解析
            // 结果连同新锚点写回，阅读进度在每次打开时自愈，不需要批量迁移旧数据。
            sentencePosition = Locator.resolve(position: progress.position, anchor: progress.anchor, in: document.sentences(chapter))
            jumpRevision += 1
            // 翻开书先恢复阅读位置；后台音频不能把正文拉去另一章。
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
        .onDisappear { model.setReadingSurface(book.id, visible: false); persist(); model.readerClosed(book.id) }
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
                case .contents, .notes, .search:
                    NavigationStack {
                        ContentsView(book: book, chapters: chapters, currentChapter: chapter,
                                     listeningChapter: active ? player.chapter : nil, bookmarks: entry?.bookmarks ?? [],
                                     initialMode: value == .notes ? 3 : 0, startsSearching: value == .search) { c, p in
                            following = false; jump(chapter: c, position: p); sheet = nil
                        }
                    }
                    .presentationDetents(value == .contents ? [.medium, .large] : [.large])
                    .presentationDragIndicator(.visible)
                }
            }.environmentObject(model).tint(Theme.accent)
        }
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]) }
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
                        ScrollingText(attributed: scrollAttributed ?? attributed, highlight: scrollConverted(highlightRange), color: prefs.highlight, marks: scrollConvertedMarks, initialOffset: scrollConvertedOffset(currentOffset) ?? currentOffset, chapterID: "\(book.id)-\(chapter)-\(jumpRevision)", followOffset: active && following ? scrollConvertedOffset(highlightRange?.location) : nil, onSelect: { select(offset: scrollRestoredOffset($0)) }, onOverscroll: { delta in turn(delta) }) { offset in
                            following = false; let position = Sentence.index(at: scrollRestoredOffset(offset), in: sentences)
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
                        .gesture(DragGesture(minimumDistance: 30).onEnded { gesture in if abs(gesture.translation.width) > abs(gesture.translation.height) { turn(gesture.translation.width < 0 ? 1 : -1) } })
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
            HStack {
                if document.isPDF {
                    Text("第 \(chapter + 1) 页")
                } else if let remain = chapterRemainingLabel {
                    Text("本章 \(chapterProgressLabel) · \(remain)")
                } else {
                    Text("本章 \(chapterProgressLabel)")
                }
                Spacer()
                Text(pageLabel)
            }
            .monospacedDigit()
            .font(.caption2)
            .foregroundStyle(prefs.secondary)
            .frame(minHeight: 26)
            .opacity(chrome ? 0 : 1)
            .accessibilityHidden(chrome)
        }
        .padding(.horizontal, prefs.margin)
    }

    // MARK: 导航、章节进度与阅读操作

    private var topBar: some View {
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
                model.bookmark(book.id, chapter: chapter, position: sentencePosition, excerpt: sentences.indices.contains(sentencePosition) ? sentences[sentencePosition].text : String(current.text.prefix(80)))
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
            Button { sheet = .search } label: { barIcon(Icon.search) }
                .accessibilityLabel("书内搜索")
                .accessibilityIdentifier("reader.search")
            Button { toggleNightMode() } label: { barIcon(Icon.dayNight(isDark: isDarkPaper)) }
                .accessibilityLabel(isDarkPaper ? "切换日间纸色" : "切换夜间纸色")
                .accessibilityIdentifier("reader.dayNight")
            moreMenu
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

    /// 顶栏居中两行：第一行章节标题；第二行「第 X 章 · 全书 %」，
    /// 全书百分比沿用 ShelfEntry.percentText 的既有口径，未开卷时只报章节序号。
    private var chapterHeading: String { current.title.isEmpty ? book.title : current.title }
    private var chapterSubheading: String {
        if document.isPDF { return "第 \(chapter + 1) / \(chapters.count) 页" }
        if let entry, entry.started { return "第 \(chapter + 1) 章 · 全书 \(entry.percentText)" }
        return "第 \(chapter + 1) / \(chapters.count) 章"
    }

    /// 底部菜单栏（构建 136 重做）：滑杆区与动作排合并为一块贴边全宽的实心面板——
    /// 背景自顶边发丝线连续覆盖到屏幕底边（含安全区），内部只留一条发丝线，不再有两张卡之间的缝。
    /// 内容仍居中限宽 760，与顶栏同宽口径；面板底色沿用 chrome 浮层的 readerPanelPaper。
    private func chapterBar(bottomInset: CGFloat) -> some View {
        SheetChrome(title: chapterHeading, onClose: toggleChrome, showsHeader: false) {
            VStack(spacing: Theme.space2) {
                HStack {
                    Label(document.isPDF ? "页码进度" : "章节进度", systemImage: document.isPDF ? Icon.document : Icon.contents)
                    Spacer()
                    Text("\(chapter + 1) / \(chapters.count)").monospacedDigit()
                        .accessibilityIdentifier("reader.currentChapter")
                }
                .font(Theme.sans(13)).foregroundStyle(Theme.ink3)
                if chapters.count > 1 {
                    ChapterScrubber(chapter: chapter, count: chapters.count, isPDF: document.isPDF, tint: Theme.ink2, onStep: { changeChapter($0) }) { value in
                        following = false; jump(chapter: value, position: 0)
                    }
                } else {
                    Text(pageLabel).font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink3).frame(minHeight: Theme.iconButtonSize)
                }
                RowDivider()
                if typeSize.isAccessibilitySize {
                    Grid(horizontalSpacing: Theme.space1, verticalSpacing: Theme.space2) {
                        GridRow {
                            readerAction(Icon.contents, "目录", selected: sheet == .contents) { sheet = .contents }
                                .accessibilityIdentifier("reader.contents")
                            readerAction(Icon.typography, "排版", selected: sheet == .preferences) { sheet = .preferences }
                                .accessibilityIdentifier("reader.preferences")
                        }
                        GridRow {
                            readerAction(Icon.note, "摘记", selected: sheet == .notes) { sheet = .notes }
                                .accessibilityLabel("查看本书摘记").accessibilityIdentifier("reader.notes")
                            readerAction(active ? Icon.listening : Icon.listen, active ? "听书中" : "听书", selected: active) {
                                if active { sheet = .focus } else { startReadingAloud() }
                            }
                            .accessibilityIdentifier(active ? "reader.openPlayer" : "reader.startListening")
                        }
                    }
                } else {
                    HStack(spacing: Theme.space1) {
                        readerAction(Icon.contents, "目录", selected: sheet == .contents) { sheet = .contents }
                            .accessibilityIdentifier("reader.contents")
                        readerAction(Icon.typography, "排版", selected: sheet == .preferences) { sheet = .preferences }
                            .accessibilityIdentifier("reader.preferences")
                        readerAction(Icon.note, "摘记", selected: sheet == .notes) { sheet = .notes }
                            .accessibilityLabel("查看本书摘记").accessibilityIdentifier("reader.notes")
                        readerAction(active ? Icon.listening : Icon.listen, active ? "听书中" : "听书", selected: active) {
                            if active { sheet = .focus } else { startReadingAloud() }
                        }
                        .accessibilityIdentifier(active ? "reader.openPlayer" : "reader.startListening")
                    }
                }
                if active {
                    listeningControls(showsPlayerLink: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredStripHeight = $0 }
                }
                Color.clear.frame(height: bottomInset)
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.ink)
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
        moreSectionHeader("书籍")
        moreRow(Icon.share, "导出备份", identifier: "reader.export") { shareBook() }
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

    private func readerActionLabel(_ icon: String, _ title: String, selected: Bool = false) -> some View {
        VStack(spacing: Theme.space2) {
            ThemeIcon(symbol: icon, size: 21)
            Text(L(title)).font(.footnote).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(selected ? Theme.accent : Theme.ink2)
        .frame(maxWidth: .infinity, minHeight: Theme.rowMinHeight)
        .readerToolTile(selected: selected)
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func readerAction(_ icon: String, _ title: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { readerActionLabel(icon, title, selected: selected) }
            .buttonStyle(.plain)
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
        Button { following = true; followSpeech() } label: {
            Label(player.chapter == chapter ? "回到朗读处" : "回到朗读处 · 第 \(player.chapter + 1) 章", systemImage: Icon.listening)
                .font(.caption).foregroundStyle(prefs.secondary)
                .padding(.horizontal, 12).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.returnToSpeech")
    }

    private func startReadingAloud() {
        persist()
        model.startListening(book, showPlayer: false, from: .init(chapter: chapter, position: sentencePosition))
        following = true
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
        guard let sentence = highlightRange else { return page }
        let overlap = NSIntersectionRange(sentence, range)
        guard overlap.length > 0 else { return page }
        // 分页与滚动共用纸色解析后的跟读浅底。
        return SpeechHighlight.apply(to: page, sentence: NSRange(location: overlap.location - range.location, length: overlap.length), color: prefs.highlight)
    }
    // MARK: 滚动模式的块坐标换算（正文坐标 ↔ 附件增强串坐标；无块时恒等）
    private func scrollConverted(_ range: NSRange?) -> NSRange? { range.map { scrollMap?.augmentedRange($0) ?? $0 } }
    private func scrollConvertedOffset(_ offset: Int?) -> Int? { offset.map { scrollMap?.augmentedOffset($0) ?? $0 } }
    private var scrollConvertedMarks: [ReaderMark] {
        guard let map = scrollMap else { return chapterMarks }
        return chapterMarks.map { ReaderMark(range: map.augmentedRange($0.range), color: $0.color, kind: $0.kind) }
    }
    private func scrollRestoredOffset(_ offset: Int) -> Int { scrollMap?.textOffset(offset) ?? offset }
    private func rebuild(size: CGSize) async {
        let key = RebuildKey(chapter: chapter, size: size, prefs: prefs, automaticDouble: automaticDouble)
        // 覆盖层刷新或 task 重新挂载不应让当前页按句首重新定位。
        guard !ready || paginationKey != key else { return }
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
        let offset = active && following && player.chapter == chapter
            ? (highlightRange?.location ?? currentOffset)
            : (preservesPageStart ? pageStart(pageIndex) : currentOffset)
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
    private func followSpeech() {
        guard following, active, scenePhase == .active else { return }
        if chapter != player.chapter, chapters.indices.contains(player.chapter) { ready = false; chapter = player.chapter }
        sentencePosition = player.position
        if ready, !scrolling { locate(player.followOffset ?? currentOffset) }
        persist()
    }
    /// 阅读只保存眼前的正文位置；听书回调保存另一份位置。
    private func persist() { model.saveProgress(book.id, chapter: chapter, position: sentencePosition) }

    /// 手动打开读完收尾页（「更多」菜单）。
    private func toggleChrome() { withAnimation(.snappy(duration: 0.24)) { chrome.toggle() } }
    private func togglePlayback() {
        if active {
            player.toggle()
        } else { startReadingAloud() }
    }
    private func listenAt(offset: Int) {
        sentencePosition = Sentence.index(at: offset, in: sentences)
        model.saveProgress(book.id, chapter: chapter, position: sentencePosition)
        if active { player.seek(chapter: chapter, position: sentencePosition); if !player.playing { player.resume() } }
        else { model.startListening(book, showPlayer: false, from: .init(chapter: chapter, position: sentencePosition)) }
        following = true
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
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(book.id + ".json")
            try Integrity.encoder().encode(BackupPacket(book: book, progress: entry?.progress ?? .init(), epubAttachment: try model.disk?.backupAttachment(for: book))).write(to: url, options: .atomic)
            shareItem = ExportedBook(url: url)
        } catch { model.message = error.localizedDescription }
    }
}
private struct RebuildKey: Equatable { let chapter: Int; let size: CGSize; let prefs: ReaderPreferences; let automaticDouble: Bool }
enum ReaderSheet: String, Identifiable { case contents, notes, search, preferences, voice, focus; var id: String { rawValue } }

final class CoreTextPageView: UIView {
    var onSelect: ((Int) -> Void)?
    private var textFrame: CTFrame?
    var attributed = NSAttributedString(string: "") { didSet { guard attributed != oldValue else { return }; accessibilityLabel = attributed.string; setNeedsDisplay() } }
    override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; backgroundColor = .clear; contentMode = .redraw; isAccessibilityElement = true; accessibilityTraits = .staticText; addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(selectSentence(_:))))
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: CoreTextPageView, _: UITraitCollection) in view.setNeedsDisplay() }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.textMatrix = .identity; context.translateBy(x: 0, y: bounds.height); context.scaleBy(x: 1, y: -1)
        let setter = CTFramesetterCreateWithAttributedString(attributed)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: attributed.length), CGPath(rect: bounds, transform: nil), nil)
        textFrame = frame
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        for (index, line) in lines.enumerated() {
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let mark = attributes[NSAttributedString.Key.tyMark] as? ReaderMark.Style
                let speech = attributes[NSAttributedString.Key.backgroundColor] as? UIColor
                guard mark != nil || speech != nil else { continue }
                let range = CTRunGetStringRange(run)
                var ascent: CGFloat = 0, descent: CGFloat = 0
                let width = CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &ascent, &descent, nil)
                let x = CTLineGetOffsetForStringIndex(line, range.location, nil)
                // 划线：浅底 / 直线 / 波浪线
                if let mark { ReaderMark.draw(mark, in: context, box: CGRect(x: origins[index].x + x, y: origins[index].y - descent - 1, width: width, height: ascent + descent + 2)) }
                guard let color = speech else { continue }
                context.setFillColor(color.resolvedColor(with: traitCollection).cgColor)
                context.fill(CGRect(x: origins[index].x + x, y: origins[index].y - descent - 1, width: width, height: ascent + descent + 2))
            }
        }
        CTFrameDraw(frame, context)
    }
    @objc private func selectSentence(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let frame = textFrame else { return }
        let point = gesture.location(in: self)
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        guard let index = origins.indices.min(by: { abs(origins[$0].y - (bounds.height - point.y)) < abs(origins[$1].y - (bounds.height - point.y)) }) else { return }
        let offset = CTLineGetStringIndexForPosition(lines[index], CGPoint(x: point.x - origins[index].x, y: 0))
        if offset != kCFNotFound { UIImpactFeedbackGenerator(style: .light).impactOccurred(); onSelect?(offset) }
    }
}
struct NativeTextPage: UIViewRepresentable {
    let attributed: NSAttributedString
    var onSelect: ((Int) -> Void)? = nil
    func makeUIView(context: Context) -> CoreTextPageView {
        let view = CoreTextPageView()
        view.accessibilityIdentifier = "reader.nativePage"
        return view
    }
    func updateUIView(_ view: CoreTextPageView, context: Context) { view.attributed = attributed; view.onSelect = onSelect }
}
/// 分页模式的媒体页（构建 141）：整页只放一个图片或表格块。图片后台解码、等比缩放居中；
/// 表格用原生网格绘制（行数越多字号越小），发丝线与纸面次色同源。不自带手势，翻页走容器手势。
private struct ReaderMediaPage: View {
    let block: ChapterBlock
    let book: Book
    let foreground: Color
    let secondary: Color
    @State private var image: UIImage?
    @State private var loadFailed = false
    private var imageRef: String? { if case .image(let ref) = block.kind { return ref }; return nil }
    var body: some View {
        ZStack {
            switch block.kind {
            case .text: Color.clear
            case .image:
                if let image { Image(uiImage: image).resizable().scaledToFit().padding(8) }
                else if loadFailed { Image(systemName: Icon.illustration).font(.largeTitle).foregroundStyle(secondary) }
                else { ProgressView() }
            case .table(let rows, let header):
                tableGrid(rows: rows, header: header).padding(4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: imageRef) {
            guard let ref = imageRef, image == nil else { return }
            let target = book
            let decoded = await Task.detached(priority: .userInitiated) { target.resourceData(ref).flatMap { UIImage(data: $0) } }.value
            image = decoded
            loadFailed = decoded == nil
        }
    }
    private func tableGrid(rows: [[String]], header: Bool) -> some View {
        let columns = max(1, rows.map(\.count).max() ?? 1)
        let fontSize: CGFloat = rows.count > 24 ? 10.5 : rows.count > 12 ? 12 : 13
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<columns, id: \.self) { column in
                        Text(column < rows[row].count ? rows[row][column] : "")
                            .font(.system(size: fontSize, weight: header && row == 0 ? .semibold : .regular))
                            .foregroundStyle(foreground)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6).padding(.vertical, 5)
                            .overlay(alignment: .trailing) {
                                if column < columns - 1 { Rectangle().fill(secondary.opacity(0.3)).frame(width: 0.5) }
                            }
                    }
                }
                .background(header && row == 0 ? secondary.opacity(0.08) : Color.clear)
                .overlay(alignment: .bottom) { Rectangle().fill(secondary.opacity(0.3)).frame(height: 0.5) }
            }
        }
        .overlay { RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(secondary.opacity(0.3), lineWidth: 1) }
    }
}
/// 连续滚动：只在朗读句变化时增删高亮属性，不重设整章文字。
struct ScrollingText: UIViewRepresentable {
    let attributed: NSAttributedString
    var highlight: NSRange?
    var color: UIColor
    var marks: [ReaderMark] = []
    let initialOffset: Int
    let chapterID: String
    var followOffset: Int? = nil
    var onSelect: ((Int) -> Void)? = nil
    /// 滚到章末（或章首）再继续拉、松手时触发：顺势翻章（+1 下一章 / -1 上一章）。
    var onOverscroll: ((Int) -> Void)? = nil
    let onPosition: (Int) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> ReaderScrollTextView {
        let view = ReaderScrollTextView(usingTextLayoutManager: false); view.isEditable = false; view.isSelectable = false; view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 40, right: 0); view.textContainer.lineFragmentPadding = 0; view.delegate = context.coordinator
        view.addGestureRecognizer(UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.longPress(_:))))
        return view
    }
    func updateUIView(_ view: ReaderScrollTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if coordinator.base !== attributed { coordinator.base = attributed; view.attributedText = attributed; coordinator.highlight = nil; coordinator.marks = []; coordinator.chapterID = ""; coordinator.followOffset = nil }
        if coordinator.highlight != highlight || coordinator.marks != marks {
            // 先清掉旧的划线与朗读样式，再按「划线 → 朗读句」的顺序重画，朗读句永远在最上层
            let storage = view.textStorage
            storage.beginEditing()
            let full = NSRange(location: 0, length: storage.length)
            for range in coordinator.marks.map(\.range) + [coordinator.highlight].compactMap({ $0 }) {
                let r = NSIntersectionRange(range, full)
                storage.removeAttribute(.backgroundColor, range: r); storage.removeAttribute(.underlineStyle, range: r); storage.removeAttribute(.underlineColor, range: r)
            }
            for mark in marks {
                let r = NSIntersectionRange(mark.range, full); guard r.length > 0 else { continue }
                let style = mark.style
                switch mark.kind {
                case "underline": storage.addAttributes([.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: style.color], range: r)
                case "wavy": storage.addAttributes([.underlineStyle: NSUnderlineStyle([.single, .patternDot]).rawValue | NSUnderlineStyle.thick.rawValue, .underlineColor: style.color], range: r)
                default: storage.addAttribute(.backgroundColor, value: style.color.withAlphaComponent(mark.kind == "selection" ? 0.22 : 0.32), range: r)
                }
            }
            if let new = highlight, NSMaxRange(new) <= storage.length { storage.addAttribute(.backgroundColor, value: color, range: new) }
            storage.endEditing(); coordinator.highlight = highlight; coordinator.marks = marks
        }
        if let followOffset, coordinator.followOffset != followOffset {
            coordinator.followOffset = followOffset
            view.requestPosition(followOffset)
        }
        if followOffset == nil { coordinator.followOffset = nil }
        if coordinator.chapterID != chapterID && followOffset == nil {
            coordinator.chapterID = chapterID
            view.requestPosition(initialOffset)
        }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ScrollingText; var chapterID = ""; var followOffset: Int?; var base: NSAttributedString?; var highlight: NSRange?; var marks: [ReaderMark] = []
        init(_ parent: ScrollingText) { self.parent = parent }
        @objc func longPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let view = gesture.view as? UITextView,
                  let position = view.closestPosition(to: gesture.location(in: view)) else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            parent.onSelect?(view.offset(from: view.beginningOfDocument, to: position))
        }
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            (scrollView as? ReaderScrollTextView)?.releasePosition()
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let view = scrollView as? UITextView, view.isDragging || view.isDecelerating,
                  let position = view.closestPosition(to: CGPoint(x: 0, y: view.contentOffset.y + 4)) else { return }
            parent.onPosition(view.offset(from: view.beginningOfDocument, to: position))
        }
        /// 拖拽松手时若已越出内容边界一段（回弹区），视为「继续读」的明确意图，顺势翻章；
        /// 普通滑行落定不触发（松手时偏移还在界内），避免读到章末附近就被抢走。
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard parent.onOverscroll != nil else { return }
            let top = -scrollView.adjustedContentInset.top
            let bottom = max(top, scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
            if scrollView.contentOffset.y > bottom + 60 { parent.onOverscroll?(1) }
            else if scrollView.contentOffset.y < top - 60 { parent.onOverscroll?(-1) }
        }
    }
}

/// Resolve long-document positions only after the view has its final width and
/// TextKit has laid out the full text. Estimated layout can land hundreds of lines early.
final class ReaderScrollTextView: UITextView {
    private var requestedOffset: Int?
    private var pendingPosition = false
    private var lastSize = CGSize.zero
    func requestPosition(_ offset: Int) {
        requestedOffset = max(0, offset); pendingPosition = true; setNeedsLayout()
    }
    func releasePosition() { requestedOffset = nil; pendingPosition = false }
    override func layoutSubviews() {
        super.layoutSubviews()
        let sizeChanged = bounds.size != lastSize
        lastSize = bounds.size
        guard bounds.width > 0, bounds.height > 0, textStorage.length > 0,
              let offset = requestedOffset, pendingPosition || sizeChanged else { return }
        pendingPosition = false
        layoutManager.ensureLayout(for: textContainer)
        let range = NSRange(location: min(offset, textStorage.length - 1), length: 1)
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        let height = layoutManager.usedRect(for: textContainer).maxY + textContainerInset.top + textContainerInset.bottom
        contentSize = CGSize(width: bounds.width, height: height)
        let y = max(-adjustedContentInset.top, min(rect.minY + textContainerInset.top - 8, height - bounds.height + adjustedContentInset.bottom))
        setContentOffset(CGPoint(x: 0, y: y), animated: false)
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
                    if batteryState == .charging || batteryState == .full { Text("充电中") }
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

#if DEBUG
/// UI 回归读取 PDFKit 的真实页位置与缩放，避免仅凭 SwiftUI 状态误判正文没有移动。
private final class ReviewPDFView: PDFView {
    override var accessibilityValue: String? {
        get {
            guard UIReview.isolated, let document, let currentPage else { return super.accessibilityValue }
            let rect = convert(currentPage.bounds(for: displayBox), from: currentPage)
            let state: [String: Double] = ["page": Double(document.index(for: currentPage)), "scale": scaleFactor,
                                           "pageX": rect.minX, "pageY": rect.minY,
                                           "pageWidth": rect.width, "pageHeight": rect.height]
            guard let data = try? JSONSerialization.data(withJSONObject: state, options: .sortedKeys) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set { super.accessibilityValue = newValue }
    }
}
#endif

/// PDF 页面的内容边界（版心）：整页文字选区的并集；无文字的页（扫描图）回退裁切框。
enum PDFContentBounds {
    static func rect(for page: PDFPage) -> CGRect {
        let box = page.bounds(for: .cropBox)
        guard let selection = page.selection(for: box), let text = selection.string, !text.isEmpty else { return box }
        let rect = selection.bounds(for: page)
        guard rect.width > 10, rect.height > 10 else { return box }
        return rect.insetBy(dx: -6, dy: -6).intersection(box)
    }
}

struct PDFReader: UIViewRepresentable {
    let data: Data
    let bookID: String
    @Binding var page: Int
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> PDFView {
#if DEBUG
        let view: PDFView = ReviewPDFView()
        if UIReview.isolated {
            view.isAccessibilityElement = true
            view.accessibilityIdentifier = "reader.pdf"
            view.accessibilityLabel = "PDF 正文"
        }
#else
        let view = PDFView()
#endif
        view.document = PDFDocument(data: data)
        // 不再 autoScales 整页适宽：整页连大白边一起塞进屏宽正是原版模式字小的主因。
        // 改为手动管理缩放：默认按内容边界适宽（裁掉白边、放大版心），见 Coordinator.applyInitialScale。
        view.autoScales = false
        view.displayMode = .singlePageContinuous; view.displayDirection = .vertical
        view.displaysPageBreaks = true; view.pageBreakMargins = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        view.backgroundColor = UIColor(Theme.bg)
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)
        context.coordinator.observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak coordinator = context.coordinator] _ in
            guard let coordinator, let current = view.currentPage, let doc = view.document else { return }
            let index = doc.index(for: current)
            if coordinator.parent.page != index { coordinator.parent.page = index }
        }
        context.coordinator.scaleObserver = NotificationCenter.default.addObserver(forName: Notification.Name("PDFViewScaleChangedNotification"), object: view, queue: .main) { [weak coordinator = context.coordinator] _ in
            guard let coordinator, view.scaleFactor > 0 else { return }
            UserDefaults.standard.set(Double(view.scaleFactor), forKey: coordinator.scaleKey)
        }
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.parent = self
        view.backgroundColor = UIColor(Theme.bg)
        context.coordinator.applyInitialScale(to: view)
        if let doc = view.document, let target = doc.page(at: page), view.currentPage !== target { view.go(to: target) }
    }
    final class Coordinator: NSObject {
        var parent: PDFReader; var observer: NSObjectProtocol?; var scaleObserver: NSObjectProtocol?
        private var didApplyInitialScale = false
        init(_ parent: PDFReader) { self.parent = parent }
        var scaleKey: String { "reader.pdfScale." + parent.bookID }
        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            if let scaleObserver { NotificationCenter.default.removeObserver(scaleObserver) }
        }
        /// 首次布局完成时定初始缩放（只做一次，之后不与读者的手动缩放相争）：
        /// 有按书记忆的缩放就恢复记忆；否则按当前页内容边界适宽，并把版心左上角送到视口左上。
        func applyInitialScale(to view: PDFView) {
            guard !didApplyInitialScale, view.bounds.width > 10,
                  let document = view.document, let first = document.page(at: parent.page) else { return }
            let fit = view.scaleFactorForSizeToFit
            guard fit > 0 else { return }
            didApplyInitialScale = true
            view.minScaleFactor = fit * 0.5
            view.maxScaleFactor = fit * 6
            if let saved = UserDefaults.standard.object(forKey: scaleKey) as? Double, saved > 0 {
                view.scaleFactor = CGFloat(saved)
                return
            }
            let content = PDFContentBounds.rect(for: first)
            let pageWidth = first.bounds(for: .cropBox).width
            guard content.width > 10, pageWidth > 0 else { view.scaleFactor = fit; return }
            view.scaleFactor = fit * pageWidth / content.width
            view.go(to: PDFDestination(page: first, at: CGPoint(x: content.minX, y: content.maxY)))
        }
        /// 双击缩放：在「内容适宽」与「2.2 倍内容适宽（以点击处为中心）」之间切换；
        /// 结果经 PDFViewScaleChangedNotification 落入按书记忆。
        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PDFView, view.document != nil else { return }
            let point = gesture.location(in: view)
            guard let page = view.page(for: point, nearest: true) else { return }
            let fit = view.scaleFactorForSizeToFit
            let content = PDFContentBounds.rect(for: page)
            let pageWidth = page.bounds(for: .cropBox).width
            let contentFit = content.width > 10 && pageWidth > 0 ? fit * pageWidth / content.width : fit
            if view.scaleFactor > contentFit * 1.15 {
                view.scaleFactor = contentFit
                view.go(to: PDFDestination(page: page, at: CGPoint(x: content.minX, y: content.maxY)))
            } else {
                view.scaleFactor = min(contentFit * 2.2, fit * 6)
                view.go(to: PDFDestination(page: page, at: view.convert(point, to: page)))
            }
        }
    }
}

// MARK: - 目录

/// 全文检索保留同章内每一次命中，使用 UTF-16 坐标与正文定位保持一致。
enum ReaderSearch {
    struct Match: Identifiable, Sendable {
        var id: String { "\(index):\(offset)" }
        let index: Int
        let snippet: String
        let offset: Int
    }
    /// Recover the exact body hit range. A title-only result has no body range to decorate.
    static func hitRange(in chapter: Chapter, query: String, offset: Int) -> NSRange? {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines), text = chapter.text as NSString
        guard !keyword.isEmpty, offset >= 0, offset < text.length else { return nil }
        let range = text.range(of: keyword, options: [.caseInsensitive, .anchored], range: NSRange(location: offset, length: text.length - offset))
        return range.location == offset && range.length > 0 ? range : nil
    }
    static func matches(in chapters: [Chapter], query: String, limit: Int = 200) -> [Match] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, limit > 0 else { return [] }
        var results: [Match] = []
        for (index, chapter) in chapters.enumerated() {
            if Task.isCancelled { return [] }
            let text = chapter.text as NSString
            var cursor = 0, matchedBody = false
            while cursor < text.length {
                if Task.isCancelled { return [] }
                let range = text.range(of: keyword, options: .caseInsensitive, range: NSRange(location: cursor, length: text.length - cursor))
                guard range.location != NSNotFound, range.length > 0 else { break }
                matchedBody = true
                let start = max(0, range.location - 24), end = min(text.length, NSMaxRange(range) + 64)
                let context = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
                let snippet = (context.location > 0 ? "…" : "") + text.substring(with: context) + (NSMaxRange(context) < text.length ? "…" : "")
                results.append(Match(index: index, snippet: snippet, offset: range.location))
                if results.count >= limit { return results }
                cursor = NSMaxRange(range)
            }
            if !matchedBody, chapter.title.localizedCaseInsensitiveContains(keyword) {
                results.append(Match(index: index, snippet: String(chapter.text.prefix(80)), offset: 0))
                if results.count >= limit { return results }
            }
        }
        return results
    }
}

struct ContentsView: View {
    let book: Book
    let chapters: [Chapter]
    let currentChapter: Int
    /// 正在朗读的章（朗读这本书时），目录里标出声波
    var listeningChapter: Int? = nil
    let bookmarks: [Bookmark]
    var initialMode: Int = 0
    var startsSearching: Bool = false
    var onTarget: ((LocatorTarget) -> Void)? = nil
    let jump: (Int, Int) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    @State private var hits: [ReaderSearch.Match]? = nil
    @State private var selectedMode: Int?
    @State private var searchPresented = false
    @State private var bookmarkToRemove: Bookmark?
    @EnvironmentObject var model: AppModel
    private var mode: Int { selectedMode ?? initialMode }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var noteCount: Int { model.entries.first { $0.id == book.id }?.notes.count ?? 0 }
    var body: some View {
        ScrollViewReader { proxy in
            List {
                if !trimmedQuery.isEmpty {
                    if let hits {
                        if !hits.isEmpty {
                            Text(hits.count >= 200 ? "显示前 200 处匹配，可输入更完整的词句缩小范围。" : "找到 \(hits.count) 处匹配")
                                .font(.caption).foregroundStyle(Theme.ink2)
                                .accessibilityIdentifier("reader.searchResultCount")
                                .listRowBackground(Color.clear)
                        }
                        ForEach(hits) { hit in
                            if chapters.indices.contains(hit.index) {
                                chapterRow(index: hit.index, chapter: chapters[hit.index], snippet: hit.snippet, matchOffset: hit.offset)
                            }
                        }
                        if hits.isEmpty {
                            ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
                        }
                    } else {
                        EditorialNotice(title: "正在搜索原文…", kind: .working)
                            .accessibilityIdentifier("reader.searchLoading")
                    }
                } else {
                    EditorialIntro(title: book.title, detail: "共 \(chapters.count) 章 · 阅读到第 \(currentChapter + 1) 章", eyebrow: "目录与摘记")
                    SegmentedBar(options: [0, 1, 3, 2], selection: mode, title: { value in
                        switch value {
                        case 1: return "书签 \(bookmarks.count)"
                        case 3: return "笔记 \(noteCount)"
                        case 2: return "插图"
                        default: return "章节"
                        }
                    }, onSelect: { selectedMode = $0 })
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: Theme.space1, leading: 0, bottom: Theme.space3, trailing: 0))
                    if mode == 0 {
                        ForEach(Array(chapters.enumerated()), id: \.offset) { index, chapter in
                            chapterRow(index: index, chapter: chapter, snippet: nil, matchOffset: nil)
                        }
                    } else if mode == 3 {
                        NotesList(entryID: book.id, chapterTitle: { chapters.indices.contains($0) ? chapters[$0].title : "第 \($0 + 1) 章" }) { note in openTarget(.init(note)) }
                    } else if mode == 1 {
                        if bookmarks.isEmpty { Text("在阅读页顶部轻点书签图标，为当前页留下记号。").font(.subheadline).foregroundStyle(Theme.ink2).listRowBackground(Color.clear) }
                        ForEach(bookmarks.sorted { ($0.chapter, $0.position) < ($1.chapter, $1.position) }) { bookmark in
                            // 构建 142：跳转用锚点解析后的目标；下方移除仍用存储原坐标匹配切换。
                            HStack(spacing: 10) {
                                Button { openTarget(.init(bookmark)) } label: {
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(chapters.indices.contains(bookmark.chapter) ? chapters[bookmark.chapter].title : "第 \(bookmark.chapter + 1) 章")
                                            .font(.body).foregroundStyle(Theme.ink)
                                        Text(bookmark.excerpt).font(.caption).lineLimit(3).foregroundStyle(Theme.ink2)
                                        Label("回到此处", systemImage: Icon.jumpHere)
                                            .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("打开书签，\(bookmark.excerpt)")
                                Menu {
                                    Button { openTarget(.init(bookmark)) } label: { Label("回到此处", systemImage: Icon.read) }
                                    Button(role: .destructive) { bookmarkToRemove = bookmark } label: { Label("移除书签", systemImage: Icon.removeBookmark) }
                                } label: {
                                    Image(systemName: Icon.more).frame(width: 44, height: 44).contentShape(Rectangle())
                                }
                                .accessibilityLabel("书签的更多操作")
                            }
                            .padding(.vertical, 6).listRowBackground(Theme.surface)
                        }
                    } else {
                        let refs = imageRefs
                        if refs.isEmpty { Text("本章没有可显示的插图。").font(.subheadline).foregroundStyle(Theme.ink2).listRowBackground(Color.clear) }
                        ForEach(Array(refs.enumerated()), id: \.offset) { _, ref in IllustrationRow(book: book, ref: ref) }
                    }
                }
            }
            .editorialList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("目录与摘记").navigationBarTitleDisplayMode(.inline)
            // 半高弹层里默认搜索抽屉没有有效点击区域。书内搜索改成展开的导航栏抽屉，并只用全高弹层。
            .searchable(text: $query, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索章节与全文")
            .task(id: query) {
                let keyword = trimmedQuery
                guard !keyword.isEmpty else { hits = nil; return }
                selectedMode = 0
                hits = nil
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                let snapshot = UncheckedBox(value: chapters)
                let searchTask = Task.detached(priority: .userInitiated) { ReaderSearch.matches(in: snapshot.value, query: keyword) }
                let results = await withTaskCancellationHandler { await searchTask.value } onCancel: { searchTask.cancel() }
                if !Task.isCancelled { hits = results }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("移除这枚书签？", isPresented: Binding(get: { bookmarkToRemove != nil }, set: { if !$0 { bookmarkToRemove = nil } }), titleVisibility: .visible, presenting: bookmarkToRemove) { bookmark in
                Button("移除书签", role: .destructive) {
                    if model.entries.first(where: { $0.id == book.id })?.bookmarks.contains(where: { $0.id == bookmark.id }) == true {
                        model.bookmark(book.id, chapter: bookmark.chapter, position: bookmark.position, excerpt: bookmark.excerpt)
                    }
                    bookmarkToRemove = nil
                }
                Button("取消", role: .cancel) { bookmarkToRemove = nil }
            } message: { _ in Text("正文与阅读进度会保留。") }
            .onAppear {
                if initialMode == 0 { proxy.scrollTo("chapter:\(currentChapter)", anchor: .center) }
                searchPresented = startsSearching
            }
        }
    }
    private func chapterRow(index: Int, chapter: Chapter, snippet: String?, matchOffset: Int?) -> some View {
        Button { open(index, chapter, matchOffset: matchOffset) } label: {
            HStack(spacing: 12) {
                Text(String(format: "%02d", index + 1)).font(.caption.weight(index == currentChapter ? .semibold : .regular)).monospacedDigit().foregroundStyle(index == currentChapter ? Theme.accent : Theme.ink3).frame(minWidth: 26, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text(chapter.title).font(Theme.serif(17)).foregroundStyle(index == currentChapter ? Theme.accent : Theme.ink)
                    if let snippet, !snippet.isEmpty { Text(snippet).font(.caption).lineLimit(2).foregroundStyle(Theme.ink2) }
                }
                Spacer()
                if index == listeningChapter { Image(systemName: Icon.listening).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent).accessibilityLabel("正在朗读") }
                if index == currentChapter {
                    SealDot(text: "在读")
                }
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(index == currentChapter ? Theme.accentSoft : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .id(matchOffset.map { "\(index):\($0)" } ?? "chapter:\(index)")
    }
    private func open(_ index: Int, _ chapter: Chapter, matchOffset: Int?) {
        guard let matchOffset else { openTarget(.init(chapter: index, position: 0)); return }
        let sentences = Sentence.split(chapter.text)
        let position = Sentence.index(at: matchOffset, in: sentences)
        let range: NSRange?
        if book.format.uppercased() == "EPUB" { range = ReaderSearch.hitRange(in: chapter, query: query, offset: matchOffset) }
        else { range = NSRange(location: matchOffset, length: max(1, min(query.utf16.count, chapter.text.utf16.count - matchOffset))) }
        openTarget(.init(chapter: index, position: position, textRange: range, anchor: Locator.anchor(in: sentences, at: position)))
    }
    private func openTarget(_ target: LocatorTarget) {
        if let onTarget { onTarget(target); return }
        let resolved = LocatorBridge.textTarget(target, in: book).0
        jump(resolved.chapter, resolved.position)
    }
    /// 只取引用；图片由每一行在后台按需解码，多图章节打开目录不再卡顿。
    private var imageRefs: [String] {
        guard chapters.indices.contains(currentChapter) else { return [] }
        let chapter = chapters[currentChapter]
        return chapter.nativeImageRefs ?? HTMLText.imageSources(chapter.documentHTML ?? "")
    }
}

/// 阅读定位：箭头与滑杆都只改变阅读位置。触摸松手提交，辅助功能直接调整即时提交。
struct ChapterScrubber: View {
    let chapter: Int
    let count: Int
    let isPDF: Bool
    /// 上一章/下一章的常态前景（纸面墨色）；滑杆绘制已改走 Theme 主题强调色令牌，不再用此色。
    let tint: Color
    let onStep: (Int) -> Void
    let onCommit: (Int) -> Void
    @State private var dragging = false
    @State private var draft: Double = 0
    @State private var originChapter = 0
    @State private var invalidated = false
    private var unit: String { isPDF ? "页" : "章" }
    private var shown: Int { max(0, min(count - 1, Int((dragging ? draft : Double(chapter)).rounded()))) }
    var body: some View {
        VStack(spacing: 0) {
            scrubTrack
            HStack {
                Text("\(shown + 1)").monospacedDigit()
                Spacer()
                Text("\(count)").monospacedDigit()
            }
            .font(Theme.sans(13)).foregroundStyle(Theme.ink3)
            HStack {
                Button { onStep(-1) } label: { stepLabel(Icon.back, "上一" + unit) }
                    .buttonStyle(ChapterStepButtonStyle(normal: tint))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(chapter == 0).opacity(chapter == 0 ? 0.35 : 1)
                    .accessibilityIdentifier("reader.previousChapter")
                Button { onStep(1) } label: { stepLabel(Icon.disclosure, "下一" + unit) }
                    .buttonStyle(ChapterStepButtonStyle(normal: tint))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .disabled(chapter + 1 >= count).opacity(chapter + 1 >= count ? 0.35 : 1)
                    .accessibilityIdentifier("reader.nextChapter")
            }
        }
        .buttonStyle(.plain)
        .onChange(of: chapter) { _, _ in if dragging { invalidated = true } }
    }

    /// 自绘滑杆：加粗 ProgressLine（底 Theme.line、已读 Theme.clay），滑块为 18pt 墨色圆，
    /// 取代系统 Slider 的钴蓝粗轨与白色药丸滑块。拖动语义与原 Slider 完全一致：按下记原点、
    /// 拖动只改草稿、松手才提交；外部改章会作废本次拖动；VoiceOver 用可调动作即时步进提交。
    private var scrubTrack: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let maximum = Double(max(1, count - 1))
            let value = dragging ? draft : Double(chapter)
            let fraction = min(1, max(0, value / maximum))
            // 滑块中心在轨道内缩一个半径行程，填充宽度正好到达滑块中心。
            let knobCenter = 9 + fraction * max(0, width - 18)
            ZStack(alignment: .leading) {
                ProgressLine(value: width > 0 ? knobCenter / width : 0, height: Theme.ruleHeavy * 2)
                    .accessibilityHidden(true)
                Circle().fill(Theme.ink).frame(width: Theme.radius, height: Theme.radius).offset(x: knobCenter - 9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !dragging {
                            originChapter = chapter; draft = Double(chapter); invalidated = false; dragging = true
                        }
                        let span = max(1, width - 18)
                        let ratio = min(1, max(0, (gesture.location.x - 9) / span))
                        draft = ratio * maximum
                    }
                    .onEnded { _ in
                        let target = shown
                        dragging = false
                        if !invalidated && chapter == originChapter && target != chapter { onCommit(target) }
                    },
                including: count > 1 ? .all : .none
            )
        }
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPDF ? "页码进度" : "章节进度")
        .accessibilityValue("第 \(shown + 1) \(unit)，共 \(count) \(unit)")
        .accessibilityIdentifier("reader.chapter-progress")
        .accessibilityAdjustableAction { direction in
            if direction == .increment { onCommit(min(count - 1, chapter + 1)) }
            else if direction == .decrement { onCommit(max(0, chapter - 1)) }
        }
    }

    private func stepLabel(_ name: String, _ title: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ThemeIcon(symbol: name, size: 18)
                Text(L(title)).font(.caption)
            }.fixedSize(horizontal: true, vertical: true)
            VStack(spacing: 4) {
                ThemeIcon(symbol: name, size: 18)
                Text(L(title)).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// 上一章/下一章按钮：常态用传入的墨色，按下时整体转主题强调色（前景由样式统一施加，
/// 标签内部不再单独着色，否则显式色会压过样式）。
private struct ChapterStepButtonStyle: ButtonStyle {
    let normal: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Theme.accent : normal)
    }
}

/// 目录「插图」中的一行：滚动到时才在后台解码，并缩成列表宽度的缩略图，避免整章原图同时进内存。
private struct IllustrationRow: View {
    let book: Book
    let ref: String
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(Rectangle()) }
            else { Rectangle().fill(Theme.surface2).aspectRatio(16 / 10, contentMode: .fit) }
        }
        .accessibilityLabel("本章插图")
        .task(id: ref) {
            let book = book, ref = ref
            image = await Task.detached(priority: .userInitiated) {
                book.resourceData(ref).flatMap(UIImage.init(data:))?.preparingThumbnail(of: CGSize(width: 900, height: 1400))
            }.value
        }
    }
}

// MARK: - 字样与排版

/// 字样：第一屏放常用项（字号、字体、纸色、翻页方式），其余收进「更多排版」。
/// 在阅读页以半高 sheet 打开，正文实时预览；从设置进入时显示示例文字。
struct ReadingPreferencesView: View {
    var showsPreview = true
    /// EPUB 等宿主可传入说明文字；随滚动内容展示，避免再叠一层底部 safeAreaInset 挡住纸色格。
    var footerNote: String? = nil
    var allowsEdition = true
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var layout = ReaderLayoutSettings()
    @AppStorage("reader.pageTurn") private var pageTurn = "slide"
    private var values: ReaderPreferences { layout.values(allowsEdition: allowsEdition) }

    var body: some View {
        VStack(spacing: 0) {
            settingsScroll
            Button("完成") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(height: 50))
                .padding(.horizontal, Theme.space5)
                .padding(.vertical, Theme.space3)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .tint(Theme.accent)
        .navigationTitle("阅读排版").navigationBarTitleDisplayMode(.inline)
    }

    private var settingsScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.space4) {
                EditorialIntro(title: "让这一页更舒服", detail: "设置即时应用。排版与纸色始终由你的阅读偏好决定。", eyebrow: "阅读排版")
                if showsPreview {
                    let prefs = layout.rendered(allowsEdition: allowsEdition)
                    ReaderTypographyPreview(preferences: prefs)
                        .padding(.horizontal, prefs.margin)
                        .padding(.vertical, Theme.cardInset)
                        .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
                        .background(prefs.background, in: RoundedRectangle(cornerRadius: Theme.heroRadius))
                        .accessibilityLabel("排版预览")
                }

                PaperCard {
                    VStack(spacing: Theme.space2) {
                    HStack(spacing: Theme.space2) {
                        Text("字号").font(.body.weight(.medium))
                        stepButton("A−", label: "减小字号") { layout.size = max(14, layout.size - 1) }
                        Spacer(minLength: 0)
                        Text("\(Int(layout.size))").font(.body.weight(.medium)).monospacedDigit()
                        stepButton("A+", label: "增大字号") { layout.size = min(34, layout.size + 1) }
                    }
                    ReaderPreferenceSlider(value: layout.$size, in: 14...34, step: 1)
                        .accessibilityLabel("字号").accessibilityValue("\(Int(layout.size))")
                    let presetLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: Theme.space2))
                        : AnyLayout(HStackLayout(spacing: Theme.space2))
                    presetLayout {
                        ForEach(ReaderComfortPreset.allCases) { preset in
                            Chip(title: preset.title, selected: layout.matches(preset, allowsEdition: allowsEdition)) {
                                Haptics.selection()
                                layout.apply(preset)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("reader.preset.\(preset.rawValue)")
                        }
                    }
                    .padding(.top, Theme.space1)
                    }
                }

                PaperCard {
                    VStack(spacing: Theme.space2) {
                        HStack {
                            Text("行距").font(Theme.sans(15))
                            Spacer()
                            Text("\(Int(values.lineSpacing))").font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink3)
                        }
                        ReaderPreferenceSlider(value: Binding(get: { values.lineSpacing }, set: { layout.lineSpacingOverride = $0 }), in: 2...28, step: 1).accessibilityLabel("行距")
                    }
                }

                PaperCard {
                VStack(alignment: .leading, spacing: Theme.space2) {
                    HStack {
                        Text("字体").font(.caption).foregroundStyle(Theme.ink3)
                        Spacer()
                        NavigationLink { MyFontsView() } label: {
                            Text(values.font.hasPrefix("custom:") ? (FontLibrary.fonts.first { "custom:" + $0.postScript == values.font }?.name ?? "我的字体") : "我的字体")
                                .font(.caption).lineLimit(2).frame(minHeight: 44)
                        }
                    }
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: Theme.space2) { fontChoices }
                    } else {
                        Grid(horizontalSpacing: Theme.space2, verticalSpacing: Theme.space2) {
                            GridRow {
                                fontChip("serif", "思源宋体")
                                fontChip("kai", "霞鹜文楷")
                                fontChip("hansans", "思源黑体")
                            }
                            GridRow {
                                fontChip("xixihei", "霞鹜新晰黑")
                                fontChip("system", "系统字体")
                                if allowsEdition && layout.direction.collectionIndex != nil {
                                    editionFontChip
                                } else {
                                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                                }
                            }
                        }
                    }
                }

                }
                PaperCard {
                VStack(alignment: .leading, spacing: Theme.space2) {
                    Text("纸色").font(.caption).foregroundStyle(Theme.ink3)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.space3), count: dynamicTypeSize.isAccessibilitySize ? 2 : 4), spacing: Theme.space3) {
                        ForEach(ReaderPaper.allCases) { item in
                            let selected = layout.paper != ReaderPaper.followTheme && ReaderPaper(storedValue: layout.paper) == item
                            Button { Haptics.selection(); layout.paper = item.rawValue } label: {
                                VStack(spacing: Theme.space2) {
                                    RoundedRectangle(cornerRadius: Theme.radiusField)
                                        .fill(item.swatch)
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .overlay {
                                            RoundedRectangle(cornerRadius: Theme.radiusField)
                                                .strokeBorder(selected ? Theme.ink : Theme.line, lineWidth: selected ? 2 : 1)
                                        }
                                        .overlay {
                                            if selected {
                                                ThemeIcon(symbol: Icon.checkmark, size: 18)
                                                    .foregroundStyle(ReaderPreferences(paper: item.rawValue).foreground)
                                            }
                                        }
                                    Text(L(item.name)).font(.caption2).foregroundStyle(Theme.ink3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L(item.name))
                            .accessibilityIdentifier("reader.paper.\(item.rawValue)")
                            // 条件式 addTraits 在纸色切换后有时不撤销/不刷新；先显式移除再按需加回，保证 isSelected 与存储同步。
                            .accessibilityRemoveTraits(.isSelected)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    Button("跟随主题") { layout.paper = ReaderPaper.followTheme }
                        .buttonStyle(ChipPillStyle(selected: layout.paper == ReaderPaper.followTheme))
                        .accessibilityRemoveTraits(.isSelected)
                        .accessibilityAddTraits(layout.paper == ReaderPaper.followTheme ? .isSelected : [])
                        .accessibilityIdentifier("reader.paper.theme")
                }

                }
                PaperCard {
                Toggle(isOn: layout.$alwaysLight) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("浅纸常亮").font(.body.weight(.medium))
                        Text("深色外观下，纸色也保持日间值")
                            .font(.caption).foregroundStyle(Theme.ink3)
                    }
                }
                }

                SegmentedBar(options: [false, true], selection: layout.scrolling,
                             title: { $0 ? "上下滚动" : "左右翻页" }, onSelect: { layout.scrolling = $0 })
                    .accessibilityLabel("翻页方式")

                if !layout.scrolling {
                    SegmentedBar(options: ["slide", "fade", "blur", "none"], selection: pageTurn,
                                 title: { ["slide": "滑动", "fade": "淡入", "blur": "模糊", "none": "无"][$0] ?? $0 },
                                 onSelect: { pageTurn = $0 })
                        .accessibilityLabel("翻页动画")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                NavigationLink { MoreTypographyView(allowsEdition: allowsEdition) } label: {
                    HStack(spacing: Theme.space3) {
                        ThemeIcon(symbol: Icon.moreTypography, size: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("更多排版").font(.body.weight(.medium))
                            Text("行距、段距、页边距与简繁转换")
                                .font(.caption).foregroundStyle(Theme.ink3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ThemeIcon(symbol: Icon.disclosure, size: 18)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(Theme.space4)
                    .frame(minHeight: 64)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.heroRadius))
                }
                .buttonStyle(.plain)

                if let footerNote {
                    Text(footerNote)
                        .font(.footnote).foregroundStyle(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Theme.space5).padding(.top, Theme.space2).padding(.bottom, Theme.cardInset)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("reader.typographyScroll")
    }

    @ViewBuilder private var fontChoices: some View {
        fontChip("serif", "思源宋体")
        fontChip("kai", "霞鹜文楷")
        fontChip("hansans", "思源黑体")
        fontChip("xixihei", "霞鹜新晰黑")
        fontChip("system", "系统字体")
        if allowsEdition && layout.direction.collectionIndex != nil {
            editionFontChip
        }
    }

    private var editionFontChip: some View {
        Chip(title: "主题字体", selected: layout.fontOverride == nil) {
            Haptics.selection(); layout.fontOverride = nil
        }
        .frame(maxWidth: .infinity)
    }

    private func fontChip(_ key: String, _ title: String) -> some View {
        Chip(title: title, selected: values.font == key && (layout.direction.collectionIndex == nil || !allowsEdition || layout.fontOverride != nil)) {
            Haptics.selection(); layout.fontOverride = key
        }
            .frame(maxWidth: .infinity)
    }

    private func stepButton(_ text: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.body.weight(.medium))
                .foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct ReaderTypographyPreview: UIViewRepresentable {
    let preferences: ReaderPreferences

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let sample = Chapter(title: "", text: String(localized: "清晨，湖面还没有醒来。\n让光缓缓移过纸面。"))
        label.attributedText = NativeTypesetter.attributed(sample, preferences: preferences)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return CGSize(width: width, height: uiView.sizeThatFits(.init(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

/// 原生 Slider 仍接收输入；ProgressLine 只绘制轨道，滑块周围留出原生命中位置。
struct ReaderPreferenceSlider: View {
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step: Double = 1
    init(value: Binding<Double>, in bounds: ClosedRange<Double>, step: Double = 1) {
        _value = value; self.bounds = bounds; self.step = step
    }
    var body: some View {
        Slider(value: $value, in: bounds, step: step)
            .tint(Theme.ink2)
            .overlay {
                GeometryReader { geometry in
                    let fraction = min(1, max(0, (value - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)))
                    let thumb = Theme.space6
                    let center = thumb / 2 + (geometry.size.width - thumb) * fraction
                    ProgressLine(value: fraction, tint: Theme.ink2)
                        .mask {
                            HStack(spacing: 0) {
                                Rectangle().frame(width: max(0, center - thumb / 2))
                                Color.clear.frame(width: thumb)
                                Rectangle()
                            }
                        }
                        .frame(maxHeight: .infinity)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}

/// 不常用的排版项：行距、段距、边距、缩进、对齐、双页、恢复默认。
private struct MoreTypographyView: View {
    var allowsEdition = true
    private var layout = ReaderLayoutSettings()
    @AppStorage("reader.doublePage") private var doublePage = true
    private var values: ReaderPreferences { layout.values(allowsEdition: allowsEdition) }

    var body: some View {
        Form {
            EditorialIntro(title: "细调阅读的节奏", detail: "字与字、段与段之间，留出适合自己的距离。")
            Section("护眼与握持") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("护眼暗度")
                        Spacer()
                        Text("\(Int((layout.extraDim * 100).rounded()))%").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    ReaderPreferenceSlider(value: layout.$extraDim, in: 0...0.6, step: 0.05)
                        .accessibilityLabel("护眼暗度")
                        .accessibilityIdentifier("reader.extraDim")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("暖光滤镜")
                        Spacer()
                        Text("\(Int((layout.warmth * 100).rounded()))%").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    ReaderPreferenceSlider(value: layout.$warmth, in: 0...0.5, step: 0.05)
                        .accessibilityLabel("暖光滤镜")
                        .accessibilityIdentifier("reader.warmth")
                }
                Toggle("单手轻点翻下一页", isOn: layout.$singleHandNext)
                    .accessibilityIdentifier("reader.singleHandNext")
            }
            Section("版式") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("字间距")
                        Spacer()
                        Text(layout.letterSpacing.formatted(.number.precision(.fractionLength(0...1)))).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    ReaderPreferenceSlider(value: layout.$letterSpacing, in: -1...6, step: 0.5).accessibilityLabel("字间距")
                }
                adjustment("行距", value: Binding(get: { values.lineSpacing }, set: { layout.lineSpacingOverride = $0 }), range: 2...28)
                adjustment("段落间距", value: Binding(get: { values.paragraphSpacing }, set: { layout.paragraphSpacingOverride = $0 }), range: 0...36)
                adjustment("页边距", value: Binding(get: { values.margin }, set: { layout.marginOverride = $0 }), range: 16...52)
                Toggle("首行两字缩进", isOn: Binding(get: { values.indent }, set: { layout.indentOverride = $0 }))
                Toggle("两端对齐", isOn: layout.$justified)
            }
            if !layout.scrolling {
                Section {
                    Toggle(isOn: $doublePage) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("宽屏自动双页")
                            Text("iPad 或横屏时并排显示两页").font(.caption).foregroundStyle(Theme.ink3)
                        }
                    }
                }
            }
            Section {
                SegmentedBar(options: ["none", "s2t", "t2s"], selection: layout.convert,
                             title: { ["none": "原文", "s2t": "简→繁", "t2s": "繁→简"][$0] ?? $0 },
                             onSelect: { layout.convert = $0 }).accessibilityLabel("简繁")
            } header: { Text("简繁转换") } footer: { Text("只改变显示，不修改书籍文件；朗读仍按原文。") }
            Section {
                Button("恢复护眼默认排版") {
                    layout.reset()
                    doublePage = true
                }
                .frame(maxWidth: .infinity)
            }
        }
        .editorialList()
        .background(Theme.bg)
        .navigationTitle("更多排版").navigationBarTitleDisplayMode(.inline)
    }
    private func adjustment(_ name: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int(value.wrappedValue))").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
            }
            ReaderPreferenceSlider(value: value, in: range, step: 1).accessibilityLabel(name)
        }
    }
}

extension View {
    /// 实心的工具层压在正文之上，材质与边线沿用当前典藏主题（TXT / EPUB / 漫画共用）。
    func readingControlSurface(illustrated spansWidth: Bool = false) -> some View {
        let activeTheme = Theme.direction
        let shape = RoundedRectangle(cornerRadius: spansWidth ? 0 : Theme.radius, style: .continuous)
        return self.padding(.horizontal, Theme.space3).padding(.vertical, Theme.space2)
            .background {
                ZStack {
                    shape.fill(Theme.surface)
                    if activeTheme == .mintGallery {
                        shape.fill(LinearGradient(colors: [Color.white.opacity(0.52), .clear], startPoint: .top, endPoint: .bottom))
                    } else if activeTheme == .beeswaxRoom || activeTheme == .deepSpaceRadio {
                        shape.fill(LinearGradient(colors: [Theme.accent.opacity(0.08), .clear], startPoint: .top, endPoint: .bottom))
                    }
                }
            }
            .overlay {
                if !spansWidth && activeTheme.collectionIndex != nil {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                activeTheme == .mintGallery ? Color.white.opacity(0.85) : (activeTheme == .beeswaxRoom || activeTheme == .deepSpaceRadio ? Theme.accent.opacity(0.32) : Theme.chromeStrokeColor),
                                Theme.chromeStrokeColor
                            ],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: Theme.chromeStrokeWidth
                    )
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                if spansWidth {
                    if activeTheme == .letterpress {
                        VStack(spacing: 1.5) {
                            Rectangle().fill(Theme.line).frame(height: Theme.hairline)
                            Rectangle().fill(Theme.line).frame(height: Theme.hairline)
                        }
                        .allowsHitTesting(false).accessibilityHidden(true)
                    } else {
                        Rectangle().fill(Theme.chromeStrokeColor).frame(height: Theme.chromeStrokeWidth)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .shadow(color: spansWidth ? .clear : Color.black.opacity(activeTheme == .beeswaxRoom || activeTheme == .deepSpaceRadio ? 0.30 : 0.08), radius: 12, x: 0, y: 4)
    }

    func readerToolTile(selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(14, Theme.buttonRadius), style: .continuous)
        return self.background {
            if Theme.direction.collectionIndex != nil {
                shape.fill(selected ? Theme.accentSoft : Color.clear)
            }
        }
        .overlay {
            if Theme.direction.collectionIndex != nil {
                shape.strokeBorder(selected ? Theme.accent : Theme.lineField, lineWidth: selected ? 1.5 : Theme.hairline)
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

import SwiftUI
import CoreText
import PDFKit
import UIKit

enum NativeTypesetter {
    static func attributed(_ chapter: Chapter, preferences: ReaderPreferences) -> NSAttributedString {
        let converted = ChineseConvert.apply(chapter.text, preferences.convert)
        // HTML 化的 TXT/网文章节：走 DTCoreText 富文本排版（分页器对任意 NSAttributedString 生效）；
        // marks 偏移基于纯文本，HTML 章节跳过划线覆盖。
        if let rich = RichHTMLText.attributedIfHTML(converted, fontSize: CGFloat(preferences.fontSize)) {
            return rich
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = preferences.lineSpacing
        paragraph.paragraphSpacing = preferences.paragraphSpacing
        paragraph.firstLineHeadIndent = preferences.indent ? preferences.fontSize * 2 : 0
        paragraph.alignment = preferences.justified ? .justified : .left
        var attributes: [NSAttributedString.Key: Any] = [.font: preferences.uiFont, .foregroundColor: UIColor(preferences.foreground), .paragraphStyle: paragraph]
        if preferences.letterSpacing != 0 { attributes[.kern] = preferences.letterSpacing }
        let string = NSMutableAttributedString(string: converted, attributes: attributes)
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
        if let sentence {
            let range = NSIntersectionRange(sentence, full)
            if range.length > 0 {
                result.addAttribute(.backgroundColor, value: color ?? (monochrome ? UIColor.lightGray : UIColor(Theme.wash)), range: range)
                // 漫画主题的动漫元素：跟读高亮上叠一道主题色下划线（少年热血 / 少女星光 / 暗夜推理 / 波普涂鸦各自主色）。
                if let underline = Theme.speechHighlightUnderline {
                    result.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                    result.addAttribute(.underlineColor, value: underline, range: range)
                }
            }
        }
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

    /// 偏移所在页。落在块间被跳过的空白或零长图片上时取起点不超过它的最后一页，
    /// 不能回到第 0 页——跟读逐字推进时那会闪回章首再跳回来。
    static func pageIndex(for offset: Int, pages: [ReaderPage], blocks: [ChapterBlock]) -> Int {
        func mediaRange(_ blockIndex: Int) -> NSRange? {
            blocks.indices.contains(blockIndex) ? blocks[blockIndex].range : nil
        }
        if let hit = pages.firstIndex(where: { page in
            switch page {
            case .text(let range): return NSLocationInRange(offset, range)
            // 句落在表格块内部时正文页不覆盖该区间，落到表格所在页。
            case .media(let index): return mediaRange(index).map { $0.length > 0 && NSLocationInRange(offset, $0) } ?? false
            }
        }) { return hit }
        return pages.lastIndex { page in
            switch page {
            case .text(let range): return range.location <= offset
            case .media(let index): return (mediaRange(index)?.location ?? .max) <= offset
            }
        } ?? 0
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

/// 一本书在阅读页中的只读缓存：章节数组、PDF 文档和逐章句子只解析一次。
@MainActor
final class ReaderDocument: ObservableObject {
    let book: Book
    let chapters: [Chapter]
    let isPDF: Bool
    private(set) lazy var pdf: PDFDocument? = {
        guard isPDF else { return nil }
        if let source = book.readerAssets?.pdf { return PDFDocument(url: source.url) }
        return book.pdf.flatMap { PDFDocument(data: $0) }
    }()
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
struct ReaderMediaPage: View {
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

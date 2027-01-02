import Foundation
import CoreFoundation
import PDFKit
import ReadiumZIPFoundation
import SwiftSoup

/// 本地、远程和 WiFi 统一按此分发；识别格式不代表可以直接导入。
enum ImportableFile {
    enum Format: Equatable {
        case epub, docx, mobi, comic, pdf, json, html, markdown, text
        case convert(String), unknown

        var rejection: String? {
            switch self {
            case .convert(let name): return "暂不支持 \(name) 漫画包，请先转换为 CBZ 后重新导入。"
            case .unknown: return "不支持此文件格式。支持 EPUB、MOBI、AZW、AZW3、PRC、FB2、TXT、PDF、HTML、Markdown、DOCX、CBZ、CBR、CB7、图片 ZIP、CBT 和听页备份 JSON。"
            default: return nil
            }
        }
        var action: String {
            switch self {
            case .convert: return "请转为 CBZ"
            case .unknown: return "不支持此格式"
            default: return "导入"
            }
        }
    }
    static let formats: [String: Format] = [
        "epub": .epub, "docx": .docx, "pdf": .pdf, "json": .json,
        "mobi": .mobi, "azw": .mobi, "azw3": .mobi, "prc": .mobi,
        "cbz": .comic, "zip": .comic, "cbt": .comic,
        "cbr": .comic, "cb7": .comic, "rar": .comic, "7z": .comic,
        "fb2": .text,
        "html": .html, "htm": .html, "xhtml": .html,
        "md": .markdown, "markdown": .markdown, "txt": .text, "text": .text
    ]
    static func format(_ name: String) -> Format {
        formats[(name as NSString).pathExtension.lowercased()] ?? .unknown
    }
    static func accepts(_ name: String) -> Bool { format(name).rejection == nil }
    static func localFormat(_ url: URL) throws -> Format {
        // 保留本机用户主动选择无扩展名纯文本的兼容行为；远程链接不猜格式。
        if url.pathExtension.isEmpty { return .text }
        let result = format(url.lastPathComponent)
        if let reason = result.rejection { throw ReaderError.message(reason) }
        return result
    }
}

enum BookImporter {
    struct Imported: Sendable { let book: Book; var progress = ReadingProgress(); var source: EPUBSourceStaging? = nil }
    /// Snapshot the provider's coordinated readable URL before async parsing. The caller
    /// retains its security scope for this entire async operation, including Readium work.
    static func readCoordinated(_ url: URL) async throws -> Imported {
        try Task.checkCancellation()
        _ = try ImportableFile.localFormat(url)
        let snapshot = try CoordinatedBookFile(copying: url)
        defer { snapshot.remove() }
        try Task.checkCancellation()
        return try await read(snapshot.url)
    }
    static func read(_ url: URL) async throws -> Imported {
        try Task.checkCancellation()
        let title = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        let format = try ImportableFile.localFormat(url)
        if format == .epub {
            let source = try EPUBSourceStaging(copying: url)
            // Parse the exact copy we retain, avoiding a source-file change between parsing and hashing.
            let snapshot = try await EPUBTextSnapshotBuilder.open(source.url, fallbackTitle: title, revision: "source-" + source.sha256)
            return Imported(book: try snapshot.book.validated(), source: source)
        }
        if format == .docx { return Imported(book: try docx(url, title: title).validated()) }
        if format == .mobi {
            // 自研解析校验文件头与 DRM；正文（含 KF8）由 foliate-js 解析器转成 HTML 章节交给 Readium。
            // 转换失败时退回自研的文字快照；原件保留，转换规则升级后打开时重转。
            let source = try EPUBSourceStaging(copying: url)
            let native = try MobiReader.book(source.url, fallbackTitle: title, originalExtension: ext)
            do {
                let converted = try await MobiConverter.book(source.url, fallbackTitle: native.title, format: native.format)
                return Imported(book: try converted.validated(), source: source)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                if native.requiresMobiSource { throw error }
                return Imported(book: try native.validated(), source: source)
            }
        }
        if ext == "fb2" {
            let source = try EPUBSourceStaging(copying: url)
            return Imported(book: try fb2(source.url, title: title).validated(), source: source)
        }
        if format == .comic { return Imported(book: try ComicImporter.book(url, title: title).validated()) }
        // Mapped when possible: decoding/JSON parsing below fault pages in on demand instead of
        // charging the whole file to resident memory up front (matters for 100 MB+ books).
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        if format == .pdf {
            // Open from the file so PDFKit streams pages instead of holding a second in-memory
            // copy of the whole document next to `data` (which is only kept for the base64 payload).
            guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else { throw ReaderError.message("PDF 无法读取或已加密。") }
            let chapters = try PDFLayoutExtractor.chapters(from: document)
            let source = try EPUBSourceStaging(copying: url)
            return Imported(book: try Book(title: title, format: "PDF", chapters: chapters, extras: ["pdf": .string(data.base64EncodedString())]).validated(), source: source)
        }
        if format == .json {
            if let packet = try? JSONDecoder().decode(BackupPacket.self, from: data) {
                let valid = try packet.validated(id: packet.book.id)
                return try await restored(valid)
            }
            return Imported(book: try JSONDecoder().decode(Book.self, from: data).validated())
        }
        let text = try decode(data)
        let chapters: [Chapter]
        if format == .html { chapters = [HTMLText.chapter(text, title: title)] }
        // Markdown 的原书文档由正文同源生成（构建 141 后仅作块解析来源），保证句级高亮与进度一致。
        else if format == .markdown { chapters = splitText(markdown(text), title: title).map(withOriginalDocument) }
        else { chapters = splitTextWithUserRules(text, title: title) }
        guard chapters.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw ReaderError.message("未找到可阅读的文字。") }
        return Imported(book: try Book(title: title, format: ext.uppercased(), chapters: chapters).validated())
    }
    /// FB2（FictionBook 2）：顶层 section 分章，生成与正文逐字一致的 HTML（标题、段落、强调、诗与引文、插图），
    /// `<binary>` 图片转为书内资源。阅读时由 LegacyEPUBBuilder 重建 EPUB 交给 Readium，跟读与标注与 EPUB 同源。
    static func fb2(_ url: URL, title: String) throws -> Book {
        var source = try decode(try Data(contentsOf: url, options: .mappedIfSafe))
        var resources: [String: JSONValue] = [:], keys: [String: String] = [:]
        let binary = try NSRegularExpression(pattern: #"(?is)<binary\b([^>]*)>(.*?)</binary\s*>"#)
        for match in binary.matches(in: source, range: NSRange(location: 0, length: (source as NSString).length)) {
            try Task.checkCancellation()
            let ns = source as NSString, attributes = ns.substring(with: match.range(at: 1))
            guard let id = fb2Attribute("id", in: attributes),
                  let mime = fb2Attribute("content-type", in: attributes)?.lowercased(),
                  ["image/png", "image/jpeg", "image/jpg", "image/gif", "image/webp"].contains(mime) else { continue }
            let payload = ns.substring(with: match.range(at: 2)).components(separatedBy: .whitespacesAndNewlines).joined()
            guard let data = Data(base64Encoded: payload), !data.isEmpty else { continue }
            let key = "r\(resources.count)"
            resources[key] = .string("data:\(mime == "image/jpg" ? "image/jpeg" : mime);base64," + data.base64EncodedString())
            keys[id] = key
        }
        // 图片在解析前换成 <img>：HTML 解析器对未知的 <image> 处理不一，且大段 base64 不必进 DOM。
        source = binary.stringByReplacingMatches(in: source, range: NSRange(location: 0, length: (source as NSString).length), withTemplate: "")
        let image = try NSRegularExpression(pattern: #"(?is)<(?:[a-z]+:)?image\b([^>]*?)/?>(?:\s*</(?:[a-z]+:)?image\s*>)?"#)
        for match in image.matches(in: source, range: NSRange(location: 0, length: (source as NSString).length)).reversed() {
            try Task.checkCancellation()
            let ns = source as NSString
            let href = fb2Attribute("href", in: ns.substring(with: match.range(at: 1)))?.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            let replacement = href.flatMap { keys[$0] }.map { "<img src=\"tingye-resource:\($0)\" alt=\"\"/>" } ?? ""
            source = ns.replacingCharacters(in: match.range, with: replacement)
        }
        try Task.checkCancellation()
        let doc = try SwiftSoup.parse(source)
        let bookTitle = (try? doc.select("title-info book-title").first()?.text()) ?? title
        var chapters: [Chapter] = []
        for (index, section) in try doc.select("body > section").array().enumerated() {
            try Task.checkCancellation()
            let heading = (try? section.select("> title").first()?.text())?.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = heading.flatMap { $0.isEmpty ? nil : $0 } ?? "第 \(index + 1) 节"
            let chapter = HTMLText.chapter(fb2HTML(section, depth: 2), title: fallback)
            let hasImage = !HTMLText.imageSources(chapter.documentHTML ?? "").isEmpty
            if !chapter.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasImage { chapters.append(chapter) }
        }
        if chapters.isEmpty, let body = try doc.select("body").first() {
            chapters = [HTMLText.chapter(fb2HTML(body, depth: 2), title: bookTitle.isEmpty ? title : bookTitle)]
        }
        guard chapters.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw ReaderError.message("未找到可阅读的文字。")
        }
        var extras: [String: JSONValue] = ["fb2RichText": .bool(true)]
        if !resources.isEmpty { extras["resources"] = .object(resources) }
        if let cover = try? doc.select("title-info coverpage img").first()?.attr("src"), !cover.isEmpty { extras["cover"] = .string(cover) }
        let author = ((try? doc.select("title-info author").first()) ?? nil).flatMap { element -> String? in
            let names = ["first-name", "middle-name", "last-name"].compactMap { try? element.select($0).first()?.text() }.filter { !$0.isEmpty }
            let name = names.isEmpty ? (try? element.select("nickname").first()?.text()) ?? "" : names.joined(separator: " ")
            return name.isEmpty ? nil : name
        }
        return Book(title: bookTitle.isEmpty ? title : bookTitle, author: author ?? "佚名", format: "FB2", chapters: chapters, extras: extras)
    }
    private static func fb2Attribute(_ name: String, in attributes: String) -> String? {
        let pattern = #"(?i)(?:^|\s)(?:[a-z]+:)?"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*["']([^"']*)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: attributes, range: NSRange(location: 0, length: (attributes as NSString).length)) else { return nil }
        return (attributes as NSString).substring(with: match.range(at: 1))
    }
    /// FB2 元素树 → 精简 HTML；未知元素只保留其文字。
    private static func fb2HTML(_ element: SwiftSoup.Element, depth: Int) -> String {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        func inline(_ node: SwiftSoup.Node) -> String {
            if let text = node as? SwiftSoup.TextNode { return escape(text.text()) }
            guard let element = node as? SwiftSoup.Element else { return "" }
            let inner = element.getChildNodes().map(inline).joined()
            switch element.tagName().lowercased() {
            case "emphasis": return "<em>\(inner)</em>"
            case "strong": return "<strong>\(inner)</strong>"
            case "img": return "<img src=\"\(escape((try? element.attr("src")) ?? ""))\" alt=\"\"/>"
            default: return inner
            }
        }
        var html = ""
        for node in element.getChildNodes() {
            guard let child = node as? SwiftSoup.Element else {
                if let text = node as? SwiftSoup.TextNode, !text.isBlank() { html += "<p>\(escape(text.text()))</p>" }
                continue
            }
            // HTMLText 只把 h1–h4 当块级换行，更深的标题封顶到 h4。
            let level = min(4, depth)
            switch child.tagName().lowercased() {
            case "title":
                let lines = ((try? child.select("p").array()) ?? []).map { inline($0) }.filter { !$0.isEmpty }
                let text = lines.isEmpty ? inline(child) : lines.joined(separator: " ")
                if !text.isEmpty { html += "<h\(level)>\(text)</h\(level)>" }
            case "section": html += fb2HTML(child, depth: depth + 1)
            case "p", "v", "text-author": html += "<p>\(inline(child))</p>"
            case "subtitle": html += "<p><strong>\(inline(child))</strong></p>"
            case "empty-line": continue
            case "img": html += "<p>\(inline(child))</p>"
            case "poem", "stanza", "epigraph", "cite", "annotation": html += "<blockquote>\(fb2HTML(child, depth: depth + 1))</blockquote>"
            default: html += fb2HTML(child, depth: depth)
            }
        }
        return html
    }

    static func decode(_ data: Data) throws -> String {
        if let text = String(data: data, encoding: .utf8) { return normalize(text) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) { return normalize(text) }
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let text = String(data: data, encoding: gb) { return normalize(text) }
        throw ReaderError.message("文字编码无法识别，请保存为 UTF-8 后重新导入。")
    }
    static func normalize(_ text: String) -> String { text.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
    private static let headingRegex = try! NSRegularExpression(pattern: #"(?m)^(?:第[零〇一二三四五六七八九十百千万两\d]+[章回卷部篇节].{0,65}|Chapter\s+\d+.{0,65}|#{1,3}\s+.{1,65})$"#, options: [.caseInsensitive])
    /// 按标题行分章；`rule` 为用户自定义正则（nil 用内置规则）。超过 `maxLength` 字的章节在段落处继续切分。
    static func splitText(_ source: String, title: String, rule: NSRegularExpression? = nil, maxLength: Int = TxtChapterRules.defaultMaxLength) -> [Chapter] {
        limitLength(splitByHeadings(source, title: title, regex: rule ?? headingRegex), maxLength: maxLength)
    }
    /// 导入 TXT 时使用用户在「TXT 分章规则」里选用的规则与最大字数。
    static func splitTextWithUserRules(_ source: String, title: String) -> [Chapter] {
        splitText(source, title: title, rule: TxtChapterRules.activeRegex(), maxLength: TxtChapterRules.maxLength)
    }
    static func limitLength(_ chapters: [Chapter], maxLength: Int) -> [Chapter] {
        guard maxLength >= 1000 else { return chapters }
        return chapters.flatMap { chapter -> [Chapter] in
            let text = chapter.text
            // 与内部 total/段落切分统一按 Character 计数；utf8 字节数会让 CJK 章节误判。
            guard text.count > maxLength else { return [chapter] }
            var parts: [String] = [], current = "", used = 0
            var total = -1 // 段间有一个换行，首段前没有。
            for paragraph in text.components(separatedBy: "\n") {
                // 只向前移动 Character 索引，不反复计算超长段落剩余字数。
                // 整除时最后一块也留给下方的段落合并逻辑。
                var start = paragraph.startIndex
                while let end = paragraph.index(start, offsetBy: maxLength, limitedBy: paragraph.endIndex), end < paragraph.endIndex {
                    if !current.isEmpty { parts.append(current); current = ""; used = 0 }
                    parts.append(String(paragraph[start..<end]))
                    start = end
                    total += maxLength
                }
                let tail = paragraph[start...]
                let length = tail.count
                total += length + 1
                if !current.isEmpty && used + length + 1 > maxLength {
                    parts.append(current); current = ""; used = 0
                }
                if !current.isEmpty { current += "\n"; used += 1 }
                current.append(contentsOf: tail)
                used += length
            }
            guard total > maxLength else { return [chapter] }
            if !current.isEmpty { parts.append(current) }
            return parts.enumerated().map { index, text in
                Chapter(title: parts.count > 1 ? "\(chapter.title)（\(index + 1)）" : chapter.title, text: text)
            }
        }
    }
    private static func splitByHeadings(_ source: String, title: String, regex: NSRegularExpression) -> [Chapter] {
        let text = normalize(source)
        let ns = text as NSString
        let headings = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !headings.isEmpty else { return [Chapter(title: title, text: text)] }
        var chapters: [Chapter] = []
        if headings[0].range.location > 0 {
            let preface = ns.substring(to: headings[0].range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preface.isEmpty { chapters.append(Chapter(title: "卷首", text: preface)) }
        }
        for (i, heading) in headings.enumerated() {
            let end = i + 1 < headings.count ? headings[i + 1].range.location : ns.length
            let start = NSMaxRange(heading.range)
            chapters.append(Chapter(title: ns.substring(with: heading.range).replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression), text: ns.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return chapters
    }
    static func markdown(_ source: String) -> String {
        // Native semantic text; links remain readable and embedded HTML never executes.
        var text = source.replacingOccurrences(of: #"\A(?:\uFEFF)?---\s*\n[\s\S]*?\n(?:---|\.\.\.)\s*(?:\n|$)"#, with: "", options: .regularExpression)
        for (pattern, template) in [(#"!\[([^\]]*)\]\([^)]*\)"#, "$1"), (#"\[([^\]]+)\]\([^)]*\)"#, "$1"), (#"(?m)^\s*```[^\n]*\n?"#, ""), (#"\*\*(.*?)\*\*"#, "$1"), (#"`([^`]+)`"#, "$1"), (#"(?m)^>\s?"#, "")] { text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression) }
        return text
    }
    /// 给章节补上与正文同源的原书文档（Markdown 等没有出版物 HTML 的格式）；
    /// 构建 141 起它只作 ChapterBlockParser 的块解析来源（图片/表格定位），不再单独渲染。
    private static func withOriginalDocument(_ chapter: Chapter) -> Chapter {
        var chapter = chapter
        var document = chapter.fields["document"]?.object ?? [:]
        document["html"] = .string(OriginalDocument.fromText(chapter.text))
        document["css"] = .string("")
        document["path"] = .string("")
        chapter.fields["document"] = .object(document)
        return chapter
    }
    static func resolve(base: String, href: String) throws -> String {
        guard !href.hasPrefix("/"), !href.contains(":"), !href.contains("\\"), let decoded = href.components(separatedBy: CharacterSet(charactersIn: "?#")).first?.removingPercentEncoding else { throw ReaderError.message("EPUB 资源路径无效。") }
        var parts = base.split(separator: "/").dropLast().map(String.init)
        for part in decoded.split(separator: "/") {
            if part == ".." { guard !parts.isEmpty else { throw ReaderError.message("EPUB 资源路径越界。") }; parts.removeLast() }
            else if part != "." { parts.append(String(part)) }
        }
        return parts.joined(separator: "/")
    }
    private static func docx(_ url: URL, title: String) throws -> Book {
        let zip = try SafeArchive(url: url)
        let document = try XMLNode.parse(zip.data("word/document.xml"))
        var text = ""
        for p in document.descendants("p") {
            let content = p.descendants("t").map(\.allText).joined()
            if !content.isEmpty { text += content + "\n\n" }
        }
        guard !text.isEmpty else { throw ReaderError.message("DOCX 中未找到文字。") }
        return Book(title: title, format: "DOCX", chapters: splitText(text, title: title))
    }
}

// MARK: - PDF 版面提取

/// PDFKit 的 `page.string` 是内容流原始顺序：双栏串栏、页眉页脚页码混入正文、逐行硬断、
/// 连字符断词原样保留，导入后排版全乱。这里按行几何重排（构建 157）：
/// 行矩形 → 双栏识别 → 阅读顺序排序 → 跨页重复的页眉/页脚/页码剔除 → 断行合并与段落重建。
/// 章节仍是一页一章（标题与计数和旧行为一致），元数据与 extras 不变；
/// 几何提取为空的页回退该页的 `page.string`，与旧行为等价。
enum PDFLayoutExtractor {
    private struct Line {
        var text: String
        var rect: CGRect
        var column = 0
    }
    private struct PageLines {
        var bounds: CGRect
        var lines: [Line]
        var fallback: String
    }

    static func chapters(from document: PDFDocument) throws -> [Chapter] {
        let pages = try (0..<document.pageCount).map { index in
            try Task.checkCancellation()
            return autoreleasepool { extract(document.page(at: index)) }
        }
        let running = try runningHeads(in: pages)
        return try pages.enumerated().map { index, page in
            try Task.checkCancellation()
            return Chapter(title: "第 \(index + 1) 页", text: pageText(page, dropping: running))
        }
    }

    private static func extract(_ page: PDFPage?) -> PageLines {
        guard let page else { return PageLines(bounds: .zero, lines: [], fallback: "") }
        let bounds = page.bounds(for: .cropBox)
        let fallback = page.string ?? ""
        guard let selection = page.selection(for: bounds) else {
            return PageLines(bounds: bounds, lines: [], fallback: fallback)
        }
        let byLine = selection.selectionsByLine()
        var lines: [Line] = []
        for line in byLine {
            let text = (line.string ?? "")
                .replacingOccurrences(of: " +", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            let rect = line.bounds(for: page)
            guard !text.isEmpty, rect.width > 0, rect.height > 0 else { continue }
            lines.append(Line(text: text, rect: rect))
        }
        return PageLines(bounds: bounds, lines: order(lines), fallback: fallback)
    }

    /// 阅读顺序：先按栏（通栏行归第一栏，靠 y 落位），栏内按视觉行自上而下、同行按 x。
    /// PDF 坐标原点在左下，y 大者在页的上方。
    private static func order(_ lines: [Line]) -> [Line] {
        var lines = lines
        if let gutter = gutter(in: lines) {
            let center = (gutter.lowerBound + gutter.upperBound) / 2
            for index in lines.indices {
                let rect = lines[index].rect
                let spans = rect.minX < gutter.lowerBound && rect.maxX > gutter.upperBound
                lines[index].column = spans ? 0 : (rect.midX < center ? 0 : 1)
            }
        }
        let heights = lines.map(\.rect.height).sorted()
        let median = heights.isEmpty ? 0 : heights[heights.count / 2]
        var result: [Line] = []
        for column in [0, 1] {
            let group = lines.filter { $0.column == column }.sorted { $0.rect.maxY > $1.rect.maxY }
            var row: [Line] = []
            var rowTop: CGFloat?
            func flush() { result += row.sorted { $0.rect.minX < $1.rect.minX }; row = [] }
            for line in group {
                if let top = rowTop, top - line.rect.maxY > max(median * 0.6, 2) { flush(); rowTop = nil }
                if rowTop == nil { rowTop = line.rect.maxY }
                row.append(line)
            }
            flush()
        }
        return result
    }

    /// 栏间空带：内容区中段里没有任何一行跨越的竖直空带，且两侧各有足够行数才认定双栏。
    private static func gutter(in lines: [Line]) -> ClosedRange<CGFloat>? {
        guard lines.count >= 6 else { return nil }
        let minX = lines.map(\.rect.minX).min() ?? 0
        let maxX = lines.map(\.rect.maxX).max() ?? 0
        guard maxX - minX > 140 else { return nil }
        let low = minX + (maxX - minX) * 0.22, high = maxX - (maxX - minX) * 0.22
        var best: ClosedRange<CGFloat>?
        var runStart: CGFloat?
        var x = low
        while x <= high {
            let crossed = lines.contains { $0.rect.minX < x - 1 && $0.rect.maxX > x + 1 }
            if crossed {
                if let start = runStart, x - start >= 12, best == nil || (x - start) > (best!.upperBound - best!.lowerBound) { best = start...x }
                runStart = nil
            } else if runStart == nil { runStart = x }
            x += 3
        }
        if let start = runStart, high - start >= 12, best == nil || (high - start) > (best!.upperBound - best!.lowerBound) { best = start...high }
        guard let best else { return nil }
        let center = (best.lowerBound + best.upperBound) / 2
        let left = lines.filter { $0.rect.maxX <= center }.count
        let right = lines.filter { $0.rect.minX >= center }.count
        return left >= 3 && right >= 3 ? best : nil
    }

    /// 页眉/页脚：落在页顶/页底边距带、且在过半页面重复出现的行（数字归一化后比对，
    /// 使「书名 · 12」「书名 · 13」算同一条）；边距带里的纯页码行无论是否重复都剔除。
    private static func runningHeads(in pages: [PageLines]) throws -> Set<String> {
        guard pages.count >= 3 else { return [] }
        var counts: [String: Int] = [:]
        for page in pages {
            try Task.checkCancellation()
            var seen: Set<String> = []
            for line in page.lines where isMarginLine(line, in: page.bounds) {
                seen.insert(normalized(line.text))
            }
            for key in seen { counts[key, default: 0] += 1 }
        }
        let threshold = max(2, Int((Double(pages.count) * 0.5).rounded(.up)))
        return Set(counts.filter { $0.value >= threshold }.map(\.key))
    }

    private static func isMarginLine(_ line: Line, in bounds: CGRect) -> Bool {
        guard bounds.height > 0 else { return false }
        return line.rect.minY >= bounds.minY + bounds.height * 0.90
            || line.rect.maxY <= bounds.minY + bounds.height * 0.10
    }

    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "[0-9]+", with: "#", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
    }

    private static func isPageNumber(_ text: String) -> Bool {
        let stripped = text.replacingOccurrences(of: "[\\s\\-—·/]", with: "", options: .regularExpression)
        return !stripped.isEmpty && stripped.allSatisfy(\.isNumber)
    }

    private static func pageText(_ page: PageLines, dropping running: Set<String>) -> String {
        let kept = page.lines.filter { line in
            guard isMarginLine(line, in: page.bounds) else { return true }
            if isPageNumber(line.text) { return false }
            return !running.contains(normalized(line.text))
        }
        let text = rebuildParagraphs(kept).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? page.fallback : text
    }

    /// 段落重建：栏内用行距突增、短行收尾、首行缩进、标题行高四种启发式断段；
    /// 段内断行合并——连字符断词按下一行首字母大小写决定去留，CJK 直连，西文以空格连。
    private static func rebuildParagraphs(_ lines: [Line]) -> [String] {
        guard !lines.isEmpty else { return [] }
        let heights = lines.map(\.rect.height).sorted()
        let medianH = heights[heights.count / 2]
        var paragraphs: [String] = []
        var current = ""
        func flush() { if !current.isEmpty { paragraphs.append(current); current = "" } }
        for column in [0, 1] {
            let group = lines.filter { $0.column == column }
            guard !group.isEmpty else { continue }
            flush()
            let left = group.map(\.rect.minX).min() ?? 0
            let width = group.map(\.rect.width).max() ?? 0
            var previous: Line?
            for line in group {
                let heading = line.rect.height > medianH * 1.3 && line.text.count <= 60
                if let prev = previous {
                    let gap = prev.rect.minY - line.rect.maxY
                    let shortPrev = width > 0 && prev.rect.width < width * 0.55
                    let indented = line.rect.minX > left + medianH * 0.9
                    if heading || gap > medianH * 0.85
                        || (shortPrev && (indented || endsSentence(prev.text)))
                        || (indented && endsSentence(prev.text)) {
                        flush()
                    }
                }
                current = current.isEmpty ? line.text : join(current, line.text)
                if heading { flush() }
                previous = line
            }
        }
        flush()
        return paragraphs
    }

    private static func endsSentence(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return "。！？.!?…".contains(last)
    }

    private static func join(_ head: String, _ tail: String) -> String {
        if head.hasSuffix("-") || head.hasSuffix("‐") {
            // 断词连字符：下一行小写开头才去掉连字符直连；大写（专名）保留连字符。
            if let first = tail.first, first.isLowercase { return String(head.dropLast()) + tail }
            return head + tail
        }
        if isCJK(head.last) || isCJK(tail.first) { return head + tail }
        return head + " " + tail
    }

    private static func isCJK(_ character: Character?) -> Bool {
        guard let scalar = character?.unicodeScalars.first else { return false }
        return (0x2E80...0x9FFF).contains(scalar.value)
            || (0xAC00...0xD7AF).contains(scalar.value)
            || (0xF900...0xFAFF).contains(scalar.value)
            || (0xFF00...0xFF60).contains(scalar.value)
    }
}

/// ZIPFoundation 会从文件末尾逐字节回扫整个文件寻找目录结尾记录，损坏的大文件要卡几分钟。
/// 规范规定该记录（22 字节 + 至多 65535 字节注释）位于文件最后 65557 字节内，先只查这一段。
enum ZIPEndRecordProbe {
    private static let recordSize = 22
    private static let window = recordSize + Int(UInt16.max)

    /// 只有确实读到末尾且找不到签名时才返回 true；读取失败交给后续解析报错。
    static func isDefinitelyMissing(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let length = try? handle.seekToEnd() else { return false }
        guard length >= UInt64(recordSize) else { return true }
        let count = min(length, UInt64(window))
        guard (try? handle.seek(toOffset: length - count)) != nil,
              let tail = try? handle.read(upToCount: Int(count)), tail.count == Int(count) else { return false }
        return tail.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for i in stride(from: bytes.count - recordSize, through: 0, by: -1)
            where bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                return false
            }
            return true
        }
    }
}

/// Compatibility boundary for the synchronous legacy importers. The fork is an async actor.
/// Legacy callers remain synchronous; the independent task only talks to the archive actor.
final class SafeArchive {
    let archive: [Entry]
    private let reader: Archive
    init(url: URL) throws {
        guard !ZIPEndRecordProbe.isDefinitelyMissing(url) else { throw ReaderError.message("压缩包已损坏：缺少 ZIP 目录结构。") }
        reader = try Self.blocking { try await Archive(url: url, accessMode: .read) }
        let reader = reader
        archive = try Self.blocking { try await reader.entries() }
    }
    private static let maxEntryBytes = 256 * 1024 * 1024
    private static let maxBatchBytes = 512 * 1024 * 1024

    func data(_ path: String) throws -> Data {
        guard let entry = archive.first(where: { $0.path == path }), entry.type == .file else {
            throw ReaderError.message("压缩书籍缺少资源：\(path)")
        }
        guard entry.uncompressedSize <= UInt64(Self.maxEntryBytes) else {
            throw ReaderError.message("压缩包内单个文件超过安全体积上限：\(path)")
        }
        let reader = reader
        return try Self.blocking {
            let buffer = ArchiveBuffer(limit: Self.maxEntryBytes)
            _ = try await reader.extract(entry) { chunk in try await buffer.append(chunk) }
            return await buffer.data
        }
    }
    /// Batch extraction for page archives (CBZ): one path index and one bridged async pass
    /// instead of a semaphore round-trip plus an O(n) entry scan per file, which made
    /// thousand-page books quadratic in bookkeeping before any bytes were decoded.
    /// Missing or non-file paths throw the same error as `data(_:)`.
    func data(for paths: [String]) throws -> [String: Data] {
        var index: [String: Entry] = [:]
        index.reserveCapacity(archive.count)
        for entry in archive where index[entry.path] == nil { index[entry.path] = entry }
        var entries: [(path: String, entry: Entry)] = []
        entries.reserveCapacity(paths.count)
        for path in paths {
            guard let entry = index[path], entry.type == .file else {
                throw ReaderError.message("压缩书籍缺少资源：\(path)")
            }
            entries.append((path, entry))
        }
        let reader = reader
        let capturedEntries = entries
        return try Self.blocking {
            var result: [String: Data] = [:]
            result.reserveCapacity(capturedEntries.count)
            var totalBytes = 0
            for (path, entry) in capturedEntries {
                try Task.checkCancellation()
                guard entry.uncompressedSize <= UInt64(Self.maxEntryBytes) else {
                    throw ReaderError.message("压缩包内单个文件超过安全体积上限：\(path)")
                }
                let buffer = ArchiveBuffer(limit: Self.maxEntryBytes)
                _ = try await reader.extract(entry) { chunk in try await buffer.append(chunk) }
                let bytes = await buffer.data
                totalBytes += bytes.count
                guard totalBytes <= Self.maxBatchBytes else {
                    throw ReaderError.message("压缩包解压总大小超过安全上限。")
                }
                result[path] = bytes
            }
            return result
        }
    }
    /// Only the legacy synchronous API uses this bridge; new Readium code uses async directly.
    static func blocking<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) throws -> T {
        let result = BlockingResult<T>(), semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            do { result.value = .success(try await operation()) }
            catch { result.value = .failure(error) }
            semaphore.signal()
        }
        semaphore.wait()
        return try result.value!.get()
    }
    private final class BlockingResult<T>: @unchecked Sendable { var value: Result<T, Error>? }
    private actor ArchiveBuffer {
        var data = Data()
        let limit: Int
        init(limit: Int) { self.limit = limit }
        func append(_ chunk: Data) throws {
            guard data.count + chunk.count <= limit else {
                throw ReaderError.message("压缩包解压内容超过安全上限。")
            }
            data.append(chunk)
        }
    }
}

private final class XMLNode: NSObject, XMLParserDelegate {
    var name = ""
    var attributes: [String: String] = [:]
    var children: [XMLNode] = []
    var text = ""
    private var stack: [XMLNode] = []
    var allText: String { text + children.map(\.allText).joined() }
    func descendants(_ name: String) -> [XMLNode] { children.flatMap { ($0.name == name ? [$0] : []) + $0.descendants(name) } }
    static func parse(_ data: Data) throws -> XMLNode {
        let root = XMLNode(), parser = XMLParser(data: data)
        root.stack = [root]; parser.delegate = root; parser.shouldResolveExternalEntities = false
        guard parser.parse() else { throw ReaderError.message("书籍目录 XML 无法解析。") }
        root.stack = []; return root
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        let node = XMLNode(); node.name = elementName.components(separatedBy: ":").last ?? elementName; node.attributes = attributeDict
        stack.last?.children.append(node); stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { if stack.count > 1 { stack.removeLast() } }
}

enum HTMLText {
    private static let tokenRegex = try! NSRegularExpression(pattern: #"<[^>]*>|[^<]+"#)
    private static let imgSrcRegex = try! NSRegularExpression(pattern: #"(?i)<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["']"#)
    private static let entityRegex = try! NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|[0-9]+);"#)
    static func chapter(_ source: String, title fallback: String) -> Chapter {
        // 机器还原的译文 EPUB 常插入大量「原文链接」回链，属转换残留，导入时剔除。
        let cleaned = source.replacingOccurrences(of: #"(?is)<a\b[^>]*class\s*=\s*["'][^"']*restored-source-link[^"']*"[^>]*>.*?</a\s*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<(script|style|head|nav|noscript)\b[^>]*>.*?</\1\s*>|<!--.*?-->"#, with: "", options: .regularExpression)
        let ns = cleaned as NSString
        var text = "", title = fallback, marks: [JSONValue] = [], stack: [(String, Int)] = []
        var headingStart: Int?
        for match in tokenRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: match.range)
            if token.hasPrefix("<") {
                let tag = token.lowercased().replacingOccurrences(of: #"^</?\s*|[\s/>].*$"#, with: "", options: .regularExpression)
                let close = token.hasPrefix("</")
                if ["p", "div", "section", "article", "blockquote", "li", "h1", "h2", "h3", "h4", "br", "tr"].contains(tag), !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
                if ["h1", "h2", "h3"].contains(tag) {
                    if close, let start = headingStart, title == fallback { title = (text as NSString).substring(from: start).trimmingCharacters(in: .whitespacesAndNewlines); headingStart = nil }
                    else if !close { headingStart = text.utf16.count }
                }
                if ["b", "strong", "i", "em"].contains(tag) {
                    if close, let index = stack.lastIndex(where: { $0.0 == tag }) {
                        let start = stack.remove(at: index).1
                        if text.utf16.count > start { marks.append(.object(["start": .number(Double(start)), "end": .number(Double(text.utf16.count)), "bold": .bool(tag == "b" || tag == "strong"), "italic": .bool(tag == "i" || tag == "em")])) }
                    } else if !close { stack.append((tag, text.utf16.count)) }
                }
            } else { text += entities(token.replacingOccurrences(of: #"[\t\r\n ]+"#, with: " ", options: .regularExpression)) }
        }
        return Chapter(title: String(title.prefix(200)), text: text, extras: ["marks": .array(marks), "document": .object(["html": .string(OriginalDocument.sanitized(source)), "css": .string("")])])
    }
    static func imageSources(_ html: String) -> [String] {
        imgSrcRegex.matches(in: html, range: NSRange(location: 0, length: html.utf16.count)).map { (html as NSString).substring(with: $0.range(at: 1)) }
    }
    /// 仅替换 `<img>` 标签内的 `src` 属性值，避免短文件名（如 `1.jpg`）误替换正文或其他属性。
    static func replacingImageSources(in html: String, transform: (String) -> String?) -> String {
        var output = html
        for match in imgSrcRegex.matches(in: html, range: NSRange(location: 0, length: html.utf16.count)).reversed() {
            let srcRange = match.range(at: 1)
            let source = (html as NSString).substring(with: srcRange)
            if let replacement = transform(source), let range = Range(srcRange, in: output) {
                output.replaceSubrange(range, with: replacement)
            }
        }
        return output
    }
    static func entities(_ source: String) -> String {
        var text = source
        for match in entityRegex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).reversed() {
            let raw = (text as NSString).substring(with: match.range(at: 1))
            if let code = UInt32(raw.hasPrefix("x") ? String(raw.dropFirst()) : raw, radix: raw.hasPrefix("x") ? 16 : 10), let scalar = UnicodeScalar(code), let range = Range(match.range, in: text) { text.replaceSubrange(range, with: String(scalar)) }
        }
        for (entity, value) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")] { text = text.replacingOccurrences(of: entity, with: value) }
        return text
    }
}


// MARK: - 章节块解析（构建 141：阅读引擎合并）

/// 章节正文的一个块：渲染时由 ChapterBlockParser 从既有存储（document HTML）现算，
/// 不落盘、不改导入与备份格式。range 是该块在 chapter.text 中的字符区间：
/// 正文块即其文本区间；图片块为零宽（图片所在的字符位置）；
/// 表格块为其文字在导入时被压平进正文所占的区间。
struct ChapterBlock: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case text
        case image(ref: String)
        case table(rows: [[String]], header: Bool)
    }
    var kind: Kind
    var range: NSRange
    var isMedia: Bool { if case .text = kind { return false }; return true }
}

/// 把章节的原书 HTML 按与 HTMLText.chapter 完全相同的规则重放一遍抽取纯文本，
/// 重放结果必须与 chapter.text 逐字一致，否则整章放弃块解析（返回 nil，调用方回退纯文本），
/// 杜绝口径漂移。在重放出的文本坐标上标出图片与表格的位置，产出块序列：
/// 句子切分永远只跑 chapter.text，图片是零宽插入、表格整段对应一个块，块本身不产生新句子。
enum ChapterBlockParser {
    // 以下正则与 HTMLText.chapter 内部使用的逐字相同，保证重放口径一致（HTMLText 的是 private，无法直接引用）。
    private static let tokenRegex = try! NSRegularExpression(pattern: #"<[^>]*>|[^<]+"#)
    private static let imgSrcRegex = try! NSRegularExpression(pattern: #"(?i)\bsrc\s*=\s*["']([^"']+)["']"#)

    static func blocks(for chapter: Chapter) -> [ChapterBlock]? {
        guard let html = chapter.documentHTML, !html.isEmpty else {
            // 无原书 HTML 的图片章（MOBI 图片页等）：图片引用在 nativeImages 里，整章即图片块序列。
            let refs = chapter.nativeImageRefs ?? []
            guard chapter.text.isEmpty, !refs.isEmpty else { return nil }
            return refs.map { ChapterBlock(kind: .image(ref: $0), range: NSRange(location: 0, length: 0)) }
        }
        // 与 HTMLText.chapter 相同的清洗（剔除回链与脚本/样式/头部块），保证重放出的文本可逐字比对。
        let cleaned = html.replacingOccurrences(of: #"(?is)<a\b[^>]*class\s*=\s*["'][^"']*restored-source-link[^"']*"[^>]*>.*?</a\s*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<(script|style|head|nav|noscript)\b[^>]*>.*?</\1\s*>|<!--.*?-->"#, with: "", options: .regularExpression)
        let ns = cleaned as NSString
        var text = ""
        var events: [ChapterBlock] = []
        // 表格捕获状态：只捕获最外层表格，嵌套表格按压平处理（其行并入外层）。
        var tableStart: Int?
        var rows: [[String]] = []
        var headerFlags: [Bool] = []
        var currentRow: [String]?
        var rowIsHeader = false
        var cellStart: Int?
        var cellIsHeader = false
        func finishCell() {
            guard let start = cellStart else { return }
            let raw = (text as NSString).substring(with: NSRange(location: start, length: text.utf16.count - start))
            if currentRow == nil { currentRow = [] }
            currentRow!.append(raw.trimmingCharacters(in: .whitespacesAndNewlines))
            if cellIsHeader { rowIsHeader = true }
            cellStart = nil
        }
        func finishRow() {
            finishCell()
            if let row = currentRow, row.contains(where: { !$0.isEmpty }) { rows.append(row); headerFlags.append(rowIsHeader) }
            currentRow = nil; rowIsHeader = false
        }
        for match in tokenRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: match.range)
            if token.hasPrefix("<") {
                let tag = token.lowercased().replacingOccurrences(of: #"^</?\s*|[\s/>].*$"#, with: "", options: .regularExpression)
                let close = token.hasPrefix("</")
                // 块级换行规则与 HTMLText.chapter 逐字相同（开闭标签都触发）。
                if ["p", "div", "section", "article", "blockquote", "li", "h1", "h2", "h3", "h4", "br", "tr"].contains(tag), !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
                if tag == "img", !close, tableStart == nil,
                   let found = imgSrcRegex.firstMatch(in: token, range: NSRange(location: 0, length: token.utf16.count)) {
                    let src = (token as NSString).substring(with: found.range(at: 1))
                    if !src.isEmpty { events.append(ChapterBlock(kind: .image(ref: src), range: NSRange(location: text.utf16.count, length: 0))) }
                }
                if tag == "table" {
                    if !close, tableStart == nil {
                        tableStart = text.utf16.count; rows = []; headerFlags = []; currentRow = nil; rowIsHeader = false; cellStart = nil
                    } else if close, let start = tableStart {
                        finishRow()
                        if !rows.isEmpty {
                            events.append(ChapterBlock(kind: .table(rows: rows, header: headerFlags.first == true),
                                                         range: NSRange(location: start, length: text.utf16.count - start)))
                        }
                        tableStart = nil; rows = []; headerFlags = []
                    }
                }
                if tableStart != nil {
                    if tag == "tr", !close { finishRow(); currentRow = [] }
                    if tag == "td" || tag == "th" {
                        if !close { finishCell(); if currentRow == nil { currentRow = [] }; cellStart = text.utf16.count; cellIsHeader = tag == "th" }
                        else { finishCell() }
                    }
                }
            } else { text += HTMLText.entities(token.replacingOccurrences(of: #"[\t\r\n ]+"#, with: " ", options: .regularExpression)) }
        }
        // 重放口径与导入时不一致（文档被其他客户端改写等）：整章回退纯文本，不冒险错位。
        guard text == chapter.text, events.contains(where: \.isMedia) else { return nil }
        var blocks: [ChapterBlock] = []
        var cursor = 0
        for event in events {
            if event.range.location > cursor { blocks.append(ChapterBlock(kind: .text, range: NSRange(location: cursor, length: event.range.location - cursor))) }
            blocks.append(event)
            cursor = max(cursor, NSMaxRange(event.range))
        }
        if cursor < text.utf16.count { blocks.append(ChapterBlock(kind: .text, range: NSRange(location: cursor, length: text.utf16.count - cursor))) }
        return blocks
    }
}

// MARK: - TXT 自定义分章规则

/// 用户自定义的 TXT 分章正则：只影响之后导入或「重新分章」的 TXT，不改动已有书籍。
enum TxtChapterRules {
    static let rulesKey = "txt.rules"
    static let activeKey = "txt.activeRule"
    static let maxLengthKey = "txt.maxChapterLength"
    static let defaultMaxLength = 50_000
    /// 常用预设，供一键加入。
    static let presets: [(name: String, pattern: String)] = [
        ("第X章 / 回 / 卷", #"^\s*第[零〇一二三四五六七八九十百千万两\d]+[章回卷部篇节].{0,40}$"#),
        ("纯数字标题", #"^\s*\d{1,4}[\.、\s].{0,40}$"#),
        ("Chapter N", #"^\s*Chapter\s+\d+.{0,60}$"#),
        ("【标题】", #"^\s*【.{1,40}】\s*$"#),
    ]
    static var rules: [String] {
        get { UserDefaults.standard.stringArray(forKey: rulesKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: rulesKey) }
    }
    static var maxLength: Int {
        let value = UserDefaults.standard.integer(forKey: maxLengthKey)
        return value >= 1000 ? value : defaultMaxLength
    }
    /// 校验并编译；多行匹配，行首行尾锚定。非法正则返回 nil。
    static func compile(_ pattern: String) -> NSRegularExpression? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? NSRegularExpression(pattern: trimmed, options: [.anchorsMatchLines, .caseInsensitive])
    }
    static func activeRegex() -> NSRegularExpression? {
        guard let pattern = UserDefaults.standard.string(forKey: activeKey) else { return nil }
        return compile(pattern)
    }
}


/// A private immutable file. Never retain the external provider URL for a retry.
/// Coordination is synchronous only for copying; async parsing cannot outlive its snapshot.
struct CoordinatedBookFile: Sendable {
    let directory: URL
    let url: URL
    init(copying source: URL) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-provider-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        var coordinationError: NSError?
        var copied: Swift.Result<Void, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readableURL in
            copied = Swift.Result { try FileManager.default.copyItem(at: readableURL, to: destination) }
        }
        do {
            if let coordinationError { throw coordinationError }
            guard let copied else { throw ReaderError.message("文件提供方未能交付文件，请下载到本机后重新选择。") }
            try copied.get()
            directory = folder; url = destination
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
    func remove() { try? FileManager.default.removeItem(at: directory) }
}

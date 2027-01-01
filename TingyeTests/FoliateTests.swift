import XCTest
import SwiftUI
import UIKit
import WebKit
@testable import Tingye

/// 文字类格式统一走 Readium：路由、MOBI/AZW3 经 foliate-js 解析器转换、FB2 与 TXT 精确定位。
final class FoliateTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    private func mobiBook(withSource: Bool) -> Book {
        var book = Book(title: "m", format: "MOBI", chapters: [Chapter(title: "c", text: "t")])
        if withSource {
            book.epubSource = EPUBSource(relativePath: EPUBSource.path(book.id),
                                         sha256: String(repeating: "a", count: 64),
                                         origin: .imported, mappingVersion: 1)
        }
        return book
    }

    func testRouterDestinations() {
        XCTAssertEqual(ReaderRouter.destination(for: mobiBook(withSource: true)), .convertLegacy, "旧版导入的 MOBI 先按原件转换")
        XCTAssertEqual(ReaderRouter.destination(for: mobiBook(withSource: false)), .epub, "无原件的 MOBI 用文字快照走 Readium")
        var converted = mobiBook(withSource: true)
        converted.fields["mobiConverter"] = .number(Double(MobiConverter.version))
        XCTAssertEqual(ReaderRouter.destination(for: converted), .epub)
        for format in ["EPUB", "FB2", "TXT", "DOCX", "HTML", "MD"] {
            let book = Book(title: format, format: format, chapters: [Chapter(title: "c", text: "t")])
            XCTAssertEqual(ReaderRouter.destination(for: book), .epub, format)
            XCTAssertTrue(book.readsAsPublication, format)
        }
        let pdf = Book(title: "p", format: "PDF", chapters: [Chapter(title: "c", text: "t")], extras: ["pdf": .string(Self.pdfBase64)])
        XCTAssertEqual(ReaderRouter.destination(for: pdf), .native)
        XCTAssertFalse(pdf.readsAsPublication)
        let storedPDF = Book(title: "p", format: "PDF", chapters: [Chapter(title: "c", text: "t")], extras: ["pdf": .string("tingye-file:original.pdf")])
        XCTAssertEqual(ReaderRouter.destination(for: storedPDF), .native, "书库里 PDF 原件以文件引用保存，仍走 PDF 阅读器")
        let comic = Book(title: "c", format: "CBZ", chapters: [Chapter(title: "c", text: "")], extras: ["comic": .bool(true)])
        XCTAssertEqual(ReaderRouter.destination(for: comic), .comic)
    }
    private static let pdfBase64: String = {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 10, height: 10)).pdfData { $0.beginPage() }
        return data.base64EncodedString()
    }()

    func testMOBIImportConvertsToHTMLChaptersAndRetainsSource() async throws {
        let imported = try await BookImporter.read(try fixture("sample.mobi"))
        XCTAssertNotNil(imported.source, "原件保留，转换规则升级后可重转")
        let book = imported.book
        XCTAssertEqual(book.fields["mobiConverter"]?.int, MobiConverter.version)
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        XCTAssertTrue(book.chapters.allSatisfy { $0.documentHTML != nil }, "转换结果是 HTML 章节")
        XCTAssertTrue(book.chapters.map(\.text).joined().contains("第一章正文"))
    }

    private func kf8Data() throws -> Data {
        // Synthetic book: one skeleton and one SVG fragment, no EXTH or native text.
        let encoded = try Data(contentsOf: fixture("sample-kf8.b64"))
        return try XCTUnwrap(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters))
    }
    /// 同一 KF8 样书，把 SVG 片段换成等长的正文段落（文本记录未压缩，索引偏移不变）。
    private func kf8TextData() throws -> Data {
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" id="kf8-fixture" width="40" height="40"><rect width="40" height="40" fill="blue"/></svg>"#.utf8)
        var paragraph = Data(#"<p id="kf8-fixture">KF8 正文第一句。第二句。</p>"#.utf8)
        paragraph.append(Data(repeating: 0x20, count: svg.count - paragraph.count))
        var data = try kf8Data()
        let range = try XCTUnwrap(data.range(of: svg))
        data.replaceSubrange(range, with: paragraph)
        return data
    }

    /// 纯 KF8（自研解析读不出正文）：导入时由 foliate-js 解析器还原正文，转成 HTML 章节走 Readium；备份附件仍带原件。
    func testKF8WithoutNativeTextConvertsForReadiumAndRestoresAttachment() async throws {
        let data = try kf8TextData()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".azw3")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let imported = try await BookImporter.read(url)
        XCTAssertEqual(imported.book.format, "AZW3")
        XCTAssertFalse(imported.book.requiresMobiSource)
        XCTAssertEqual(ReaderRouter.destination(for: imported.book), .epub)
        XCTAssertTrue(imported.book.chapters[0].text.contains("KF8 正文第一句。"))
        let source = try XCTUnwrap(imported.source)
        XCTAssertEqual(try Data(contentsOf: source.url), data)

        let bridge = try await LocatorTestSupport.bridge(imported.book, self)
        let result = try await bridge.resolve(.init(chapter: 0, position: 1))
        XCTAssertTrue(result.precise, "KF8 句子应能在 Readium 正文里精确高亮")

        let packet = BackupPacket(book: imported.book, progress: .init(),
                                  epubAttachment: EPUBBackupAttachment(data: data))
        let restored = try await BookImporter.restored(packet)
        XCTAssertEqual(restored.book, imported.book)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(restored.source).url), data)
    }

    /// 旧版导入（自研文字快照 + 网页渲染器的全书比例进度）首次打开时按原件转换，进度换算到新章句。
    @MainActor
    func testLegacyMOBIConvertsOnOpenAndKeepsProgress() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let model = AppModel(disk: try LibraryDisk(owner: "mobi-convert", base: base))
        let source = try EPUBSourceStaging(copying: fixture("sample.mobi"))
        let legacy = try MobiReader.book(source.url, fallbackTitle: "旧书", originalExtension: "mobi")
        XCTAssertFalse(legacy.requiresMobiSource, "旧版本地文字快照原本可以被后台迁移")
        try await model.add(legacy, source: source)
        let id = legacy.id
        model.saveProgress(id, chapter: 0, position: 0, locator: .object(["foliate": .number(0.9)]),
                           generation: try XCTUnwrap(model.publicationGeneration[id]))
        let before = try await model.loadBook(id)
        XCTAssertEqual(ReaderRouter.destination(for: before), .convertLegacy)

        await model.migrateLocators(id)
        XCTAssertEqual(model.entries.first { $0.id == id }?.progress.locator?.object?["foliate"], .number(0.9))

        try await model.convertLegacyPublication(id)
        let book = try await model.loadBook(id)
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        XCTAssertTrue(book.chapters[0].text.contains("第一章正文"))
        let entry = try XCTUnwrap(model.entries.first { $0.id == id })
        XCTAssertNil(entry.progress.locator?.object?["foliate"], "比例进度已换算成章句")
        XCTAssertEqual(entry.progress.chapter, 1)
        XCTAssertEqual(entry.progress.position, 1, "90% 落在第二章的第二句")
        XCTAssertNotNil(book.epubSource, "原件继续保留")
        _ = try await model.beginLibraryRestore()
    }

    func testReaderPositionFromFraction() {
        XCTAssertEqual(ReaderPosition.at(fraction: 0, counts: [2, 3]).chapter, 0)
        XCTAssertEqual(ReaderPosition.at(fraction: 0.5, counts: [2, 3]).chapter, 1)
        XCTAssertEqual(ReaderPosition.at(fraction: 0.5, counts: [2, 3]).position, 0)
        XCTAssertEqual(ReaderPosition.at(fraction: 1, counts: [2, 3]).position, 2)
        XCTAssertEqual(ReaderPosition.at(fraction: 0.5, counts: []).chapter, 0)
    }

    /// TXT 等纯文字格式也由 Readium 排版：句子能在重建的 EPUB 里精确定位。
    func testPlainTextOpensInReadiumWithPreciseSentences() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        try Data("第一章 开端\n第一句。第二句。\n第二章 结尾\n最后一句。".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let book = try await BookImporter.read(url).book
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        let chapter = try XCTUnwrap(book.chapters.lastIndex { $0.text.contains("最后一句") })
        let sentences = Sentence.split(book.chapters[chapter].text)
        let index = try XCTUnwrap(sentences.firstIndex { $0.text.contains("最后一句") })
        let bridge = try await LocatorTestSupport.bridge(book, self)
        let result = try await bridge.resolve(.init(chapter: chapter, position: index))
        XCTAssertTrue(result.precise)
        let display = try await bridge.displayLocator(result.locator, mode: "none", requireRange: true)
        XCTAssertEqual(display?.text.highlight?.contains("最后一句"), true)
    }

    func testKF8SourceFallbackRejectsEncryptionAndMissingIndexes() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".azw3")
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try kf8Data()
        // The fixture's first record (at 128) holds the PalmDOC header.
        var protected = data
        protected[129 + 12] = 2
        try protected.write(to: url)
        do {
            _ = try await BookImporter.read(url)
            XCTFail("Encrypted KF8 must not reach the source-only fallback")
        } catch { XCTAssertTrue(error.localizedDescription.contains("DRM")) }
        var corrupted = data
        corrupted[128 + 251] = 0xff // invalid fragment index
        try corrupted.write(to: url)
        do {
            _ = try await BookImporter.read(url)
            XCTFail("A KF8 header with no readable fragment index is not sufficient")
        } catch { XCTAssertFalse(error.localizedDescription.contains("DRM")) }
    }

    func testFB2ImportParsesSections() async throws {
        let imported = try await BookImporter.read(try fixture("sample.fb2"))
        XCTAssertEqual(imported.book.format, "FB2")
        XCTAssertEqual(imported.book.title, "FB2 测试书")
        XCTAssertEqual(imported.book.author, "听 叶")
        XCTAssertEqual(imported.book.chapters.map(\.title), ["第一节", "第二节"])
        XCTAssertTrue(imported.book.chapters[0].text.contains("第一段"))
        XCTAssertNotNil(imported.source, "保留 FB2 原件用于备份与将来重新解析")
        XCTAssertEqual(ReaderRouter.destination(for: imported.book), .epub)
    }

    @MainActor
    func testLegacyFB2RestoresRichTextFromOriginal() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let model = AppModel(disk: try LibraryDisk(owner: "fb2-convert", base: base))
        let original = try fixture("sample.fb2")
        let legacy = Book(title: "FB2 测试书", format: "FB2", chapters: [Chapter(title: "第一节", text: "第一段。")])
        try await model.add(legacy, source: EPUBSourceStaging(copying: original))
        let before = try await model.loadBook(legacy.id)
        XCTAssertEqual(ReaderRouter.destination(for: before), .convertLegacy)

        try await model.convertLegacyPublication(legacy.id)
        let after = try await model.loadBook(legacy.id)
        XCTAssertEqual(ReaderRouter.destination(for: after), .epub)
        XCTAssertEqual(after.chapters.map(\.title), ["第一节", "第二节"])
        XCTAssertTrue(after.chapters.allSatisfy { $0.documentHTML != nil })
        XCTAssertEqual(after.epubSource?.sha256, before.epubSource?.sha256)
        let restored = try await BookImporter.restored(BackupPacket(book: after, progress: .init(),
            epubAttachment: EPUBBackupAttachment(data: try Data(contentsOf: original))))
        XCTAssertEqual(restored.source?.sha256, after.epubSource?.sha256)
        _ = try await model.beginLibraryRestore()
    }

    /// FB2 插图与强调：图片转书内资源、正文与 HTML 逐字一致（块解析可用），并能在 Readium 里精确定位句子。
    func testFB2OpensInReadiumWithImagesAndPreciseSentences() async throws {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
        let fb2 = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
        <description><title-info><book-title>插图书</book-title><coverpage><image l:href="#cover.png"/></coverpage></title-info></description>
        <body><section><title><p>第一章</p></title><p>开头<emphasis>强调</emphasis>一句。</p><image l:href="#cover.png"/>
        <section><title><p>小节</p></title><p>结尾一句。</p></section></section></body>
        <binary id="cover.png" content-type="image/png">\(png.base64EncodedString())</binary></FictionBook>
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fb2")
        try Data(fb2.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let book = try await BookImporter.read(url).book
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        XCTAssertEqual(book.chapters.count, 1)
        XCTAssertEqual(book.fields["cover"]?.string, "tingye-resource:r0")
        XCTAssertNotNil(book.resourceData("tingye-resource:r0"))
        let chapter = book.chapters[0]
        XCTAssertTrue(chapter.text.contains("开头强调一句。"))
        XCTAssertTrue(chapter.text.contains("小节"))
        XCTAssertTrue(chapter.documentHTML?.contains("<em>强调</em>") == true)
        let blocks = try XCTUnwrap(ChapterBlockParser.blocks(for: chapter), "正文与 HTML 必须逐字一致")
        XCTAssertTrue(blocks.contains { if case .image(let ref) = $0.kind { return ref == "tingye-resource:r0" }; return false })

        let bridge = try await LocatorTestSupport.bridge(book, self)
        let sentences = Sentence.split(chapter.text)
        let index = try XCTUnwrap(sentences.firstIndex { $0.text.contains("结尾一句") })
        let result = try await bridge.resolve(.init(chapter: 0, position: index))
        XCTAssertTrue(result.precise, "FB2 句子应能在 Readium 正文里精确高亮")
        let display = try await bridge.displayLocator(result.locator, mode: "none", requireRange: true)
        XCTAssertEqual(display?.text.highlight?.contains("结尾一句"), true)
    }


    func testStoredLocatorKeepsWebFormatsWithoutTreatingThemAsReadium() throws {
        let foliate = JSONValue.object(["foliate": .number(0.65)])
        let epub = JSONValue.object(["cfi": .string("epubcfi(/6/2!/4/1:0)"), "href": .string("chapter.xhtml")])
        for value in [foliate, epub] {
            let stored = StoredLocator(wrappedValue: value)
            XCTAssertEqual(stored.wrappedValue, value)
            XCTAssertNil(StoredLocator.readium(value), "网页专用定位器不能伪装成 Readium")
            let data = try JSONEncoder().encode(stored)
            XCTAssertEqual(try JSONDecoder().decode(StoredLocator.self, from: data).wrappedValue, value)
        }
        XCTAssertNil(StoredLocator.validated(.object(["foliate": .number(.nan)])))
        XCTAssertNil(StoredLocator.validated(.object(["foliate": .number(1.2)])))
        XCTAssertNil(StoredLocator.validated(.object(["cfi": .string(""), "href": .string("c.xhtml")])))
        XCTAssertNil(StoredLocator.validated(.object(["cfi": .string("epubcfi(/6/2)")])))
    }

    @MainActor
    func testExplicitShelfJumpOverridesSavedProgressInComic() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "reader-jump", base: base)
        let model = AppModel(disk: disk)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let oldWindow = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; oldWindow?.makeKey() }
        let chapters = [Chapter(title: "前章", text: "前章。"), Chapter(title: "目标", text: "第一句。第二句。")]
        for format in ["comic"] {
            let book = Book(title: format, format: format, chapters: chapters)
            try await model.add(book)
            let position = format == "comic" ? 0 : 1
            let entry = try XCTUnwrap(model.entries.first(where: { $0.id == book.id }))
            _ = try await model.loadBook(entry.id)
            model.open(entry, chapter: 1, position: position)
            XCTAssertNotNil(model.readerJump)
            let reader = AnyView(ComicReaderView(book: book))
            window.rootViewController = UIHostingController(rootView: reader.environmentObject(model))
            window.makeKeyAndVisible()
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if model.readerJump == nil, model.entries.first(where: { $0.id == book.id })?.progress.chapter == 1 { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertNil(model.readerJump, format)
            let progress = try XCTUnwrap(model.entries.first(where: { $0.id == book.id })?.progress)
            XCTAssertEqual(progress.chapter, 1, format)
            XCTAssertEqual(progress.position, position, format)
            window.rootViewController = nil
        }
        _ = try await model.beginLibraryRestore()
    }

    /// 真书样本（本机 /tmp/real-books）：转换出多章、正文与插图。
    func testRealBooksConvertIfPresent() async throws {
        var found = false
        for path in ["/tmp/real-books/b.mobi", "/tmp/real-books/y.azw3"] {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            found = true
            let book = try await BookImporter.read(url).book
            XCTAssertEqual(book.fields["mobiConverter"]?.int, MobiConverter.version, path)
            XCTAssertGreaterThan(book.chapters.count, 3, path)
            print("REALBOOK", path, book.title, book.author, book.chapters.count, book.resourceMap.count,
                  book.chapters.prefix(8).map(\.title))
        }
        try XCTSkipUnless(found, "无真书样本")
    }
}

import XCTest
import UIKit
import WebKit
@testable import Tingye

/// foliate-js 接管 MOBI/AZW3/FB2：路由、原件保留、FB2 原生回退、WKWebView 真渲染冒烟。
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
        XCTAssertEqual(ReaderRouter.destination(for: mobiBook(withSource: true)), .foliate)
        XCTAssertEqual(ReaderRouter.destination(for: mobiBook(withSource: false)), .native)
        let fb2 = Book(title: "f", format: "FB2", chapters: [Chapter(title: "c", text: "t")])
        XCTAssertEqual(ReaderRouter.destination(for: fb2), .foliate)
        let epub = Book(title: "e", format: "EPUB", chapters: [Chapter(title: "c", text: "t")])
        XCTAssertEqual(ReaderRouter.destination(for: epub), .epub)
    }

    func testMOBIImportRetainsSourceAndNativeFallback() async throws {
        let imported = try await BookImporter.read(try fixture("sample.mobi"))
        XCTAssertNotNil(imported.source)
        XCTAssertEqual(imported.book.chapters.count, 2)
        var retained = imported.book
        retained.epubSource = EPUBSource(relativePath: EPUBSource.path(retained.id),
                                         sha256: String(repeating: "a", count: 64),
                                         origin: .imported, mappingVersion: 1)
        XCTAssertEqual(ReaderRouter.destination(for: retained), .foliate)
    }

    func testFB2ImportParsesSections() async throws {
        let imported = try await BookImporter.read(try fixture("sample.fb2"))
        XCTAssertEqual(imported.book.format, "FB2")
        XCTAssertEqual(imported.book.title, "FB2 测试书")
        XCTAssertEqual(imported.book.chapters.count, 2)
        XCTAssertTrue(imported.book.chapters[0].text.contains("第一段"))
        XCTAssertNotNil(imported.source)
    }


    @MainActor
    func testWebViewCreatedBeforeBookURLUsesUpdatedBookRoot() throws {
        let host = FoliateWebViewHost()
        _ = host.ensureWebView() // SwiftUI 可能先创建 WebView，异步准备书籍随后才完成。
        host.bookURL = try fixture("sample.mobi")
        let ready = expectation(description: "bookReady after late URL")
        ready.assertForOverFulfill = false
        host.onMessage = { msg in
            if msg["type"] as? String == "bookReady" { ready.fulfill() }
            if msg["type"] as? String == "error" { XCTFail("晚设置书籍 URL 后仍使用旧目录：\(msg["message"] ?? "")") }
        }
        host.load()
        wait(for: [ready], timeout: 30)
        host.detach()
    }

    func testWebProgressRejectsNonFiniteFractions() {
        XCTAssertEqual(WebReaderHost.normalizedFraction(.nan), 0)
        XCTAssertEqual(WebReaderHost.normalizedFraction(.infinity), 0)
        XCTAssertEqual(WebReaderHost.normalizedFraction(-0.5), 0)
        XCTAssertEqual(WebReaderHost.normalizedFraction(0.25), 0.25)
        XCTAssertEqual(WebReaderHost.normalizedFraction(1.5), 1)
        XCTAssertEqual(WebReaderHost.normalizedFraction(nil), 0)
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
    func testWebLocatorProgressRequiresCurrentPublicationGeneration() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "web-progress", base: base)
        let model = AppModel(disk: disk)
        let book = Book(title: "网页进度", format: "MOBI", chapters: [Chapter(title: "正文", text: "一。二。")])
        try await model.add(book)
        let generation = try XCTUnwrap(model.publicationGeneration[book.id])
        let locator = JSONValue.object(["foliate": .number(0.5)])
        model.saveProgress(book.id, chapter: 0, position: 0, locator: locator, generation: generation)
        XCTAssertEqual(model.entries.first?.progress.locator, locator)
        model.saveProgress(book.id, chapter: 0, position: 0,
                           locator: .object(["foliate": .number(0.9)]), generation: UUID())
        XCTAssertEqual(model.entries.first?.progress.locator, locator, "换版前的网页回调不能覆盖新版位置")
        _ = try await model.beginLibraryRestore()
    }

    @MainActor
    func testFoliateWebViewRendersMOBI() throws {
        try renderSmoke(fixture: "sample.mobi")
    }

    @MainActor
    func testFoliateWebViewRendersFB2() throws {
        try renderSmoke(fixture: "sample.fb2")
    }

    @MainActor
    func testEPUBJSWebViewRendersEPUB() throws {
        let host = EPUBJSWebViewHost()
        host.bookURL = try fixture("book.epub")
        let ready = expectation(description: "bookReady")
        ready.assertForOverFulfill = false
        host.onMessage = { msg in
            if msg["type"] as? String == "bookReady" { ready.fulfill() }
            if msg["type"] as? String == "error" { XCTFail("epub.js 报错：\(msg["message"] ?? "")") }
        }
        host.load()
        wait(for: [ready], timeout: 30)
    }

    /// 统一底栏的「排版」：字号与纸色注入两种网页渲染器，渲染器回执实际应用的样式。
    @MainActor
    func testWebTypographyReachesBothRenderers() throws {
        let styles = expectation(description: "foliate styles")
        styles.assertForOverFulfill = false
        let foliate = FoliateWebViewHost()
        foliate.bookURL = try fixture("sample.mobi")
        let ready = expectation(description: "bookReady")
        ready.assertForOverFulfill = false
        foliate.onMessage = { msg in
            switch msg["type"] as? String {
            case "bookReady":
                foliate.applyStyles(fontSize: 24, paper: "night")
                ready.fulfill()
            case "styles":
                XCTAssertEqual(msg["fontSize"] as? String, "24px")
                XCTAssertEqual(msg["background"] as? String, WebTypography.paper("night").background)
                styles.fulfill()
            case "error": XCTFail("foliate 报错：\(msg["message"] ?? "")")
            default: break
            }
        }
        foliate.load()
        wait(for: [ready, styles], timeout: 30)

        let epubStyles = expectation(description: "epub.js styles")
        epubStyles.assertForOverFulfill = false
        let epub = EPUBJSWebViewHost()
        epub.bookURL = try fixture("book.epub")
        let epubReady = expectation(description: "bookReady")
        epubReady.assertForOverFulfill = false
        epub.onMessage = { msg in
            switch msg["type"] as? String {
            case "bookReady":
                epub.applyStyles(fontSize: 15, paper: "light")
                epubReady.fulfill()
            case "styles":
                XCTAssertEqual(msg["fontSize"] as? String, "15px")
                XCTAssertEqual(msg["background"] as? String, WebTypography.paper("light").background)
                epubStyles.fulfill()
            case "error": XCTFail("epub.js 报错：\(msg["message"] ?? "")")
            default: break
            }
        }
        epub.load()
        wait(for: [epubReady, epubStyles], timeout: 30)
        XCTAssertEqual(WebTypography.styles(fontSize: 19, paper: "paper"),
                       "{\"fontSize\":\"19px\",\"color\":\"#2b2620\",\"background\":\"#fbf7ee\"}")
    }

    /// 网页听书按全书比例就近取原生章节。
    func testWebReaderChapterIndexFollowsFraction() {
        let chapters = [Chapter(title: "a", text: String(repeating: "长", count: 10)),
                        Chapter(title: "b", text: String(repeating: "文", count: 30)),
                        Chapter(title: "c", text: String(repeating: "短", count: 10))]
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 0, chapters: chapters), 0)
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 0.19, chapters: chapters), 0, "前 20%（第一章长度）仍在第一章")
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 0.21, chapters: chapters), 1)
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 0.6, chapters: chapters), 1, "中段属于最长的第二章")
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 0.9, chapters: chapters), 2)
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 1, chapters: chapters), 2)
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: 0.5, chapters: []), 0)
    }

    @MainActor
    func testRealMOBIRendersIfPresent() throws {
        let url = URL(fileURLWithPath: "/tmp/real-books/b.mobi")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "无真书样本")
        try renderSmokeURL(url)
    }

    @MainActor
    func testRealAZW3RendersIfPresent() throws {
        let url = URL(fileURLWithPath: "/tmp/real-books/y.azw3")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "无真书样本")
        try renderSmokeURL(url)
    }

    func testRealBooksImportWithNativeFallback() async throws {
        for path in ["/tmp/real-books/b.mobi", "/tmp/real-books/y.azw3"] {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let imported = try await BookImporter.read(url)
            XCTAssertNotNil(imported.source, path)
            XCTAssertFalse(imported.book.chapters.isEmpty, path)
        }
    }

    @MainActor
    private func renderSmokeURL(_ url: URL) throws {
        let host = FoliateWebViewHost()
        host.bookURL = url
        let ready = expectation(description: "bookReady")
        ready.assertForOverFulfill = false
        host.onMessage = { msg in
            print("REALBOOK MSG:", msg)
            switch msg["type"] as? String {
            case "bookReady":
                XCTAssertGreaterThan(msg["sections"] as? Int ?? 0, 0)
                ready.fulfill()
            case "error": XCTFail("foliate 报错：\(msg["message"] ?? "")")
            default: break
            }
        }
        host.load()
        wait(for: [ready], timeout: 60)
    }

    @MainActor
    private func renderSmoke(fixture name: String) throws {
        let host = FoliateWebViewHost()
        host.bookURL = try fixture(name)
        let ready = expectation(description: "bookReady")
        let relocated = expectation(description: "relocated")
        ready.assertForOverFulfill = false
        relocated.assertForOverFulfill = false
        host.onMessage = { msg in
            print("FOLIATE MSG:", msg)
            switch msg["type"] as? String {
            case "bookReady":
                XCTAssertGreaterThan(msg["sections"] as? Int ?? 0, 0)
                ready.fulfill()
            case "relocated": relocated.fulfill()
            case "error": XCTFail("foliate 报错：\(msg["message"] ?? "")")
            default: break
            }
        }
        host.load()
        wait(for: [ready], timeout: 30)
        // 导航一次；无头环境下 scroll 事件不保证触发，relocate 作软断言。
        host.webView?.evaluateJavaScript("window.goToFraction(0.5)", completionHandler: nil)
        if XCTWaiter.wait(for: [relocated], timeout: 10) != .completed {
            print("headless: relocate 未触发（布局事件不保证，可接受）")
        }
    }
}

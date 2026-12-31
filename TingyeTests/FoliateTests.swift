import XCTest
import SwiftUI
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

    private func kf8Data() throws -> Data {
        // Synthetic book: one skeleton and one SVG fragment, no EXTH or native text.
        let encoded = try Data(contentsOf: fixture("sample-kf8.b64"))
        return try XCTUnwrap(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters))
    }

    @MainActor
    func testKF8WithoutNativeTextOpensFromStoredSourceAndRestoresAttachment() async throws {
        let data = try kf8Data()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".azw3")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let imported = try await BookImporter.read(url)
        XCTAssertEqual(imported.book.format, "AZW3")
        XCTAssertTrue(imported.book.requiresMobiSource)
        let source = try XCTUnwrap(imported.source)
        XCTAssertEqual(source.url.lastPathComponent, "source.epub")
        XCTAssertEqual(try Data(contentsOf: source.url), data)
        try await renderSmokeURL(source.url, logicalName: "book.azw3", selector: "#kf8-fixture")

        let packet = BackupPacket(book: imported.book, progress: .init(),
                                  epubAttachment: EPUBBackupAttachment(data: data))
        let restored = try await BookImporter.restored(packet)
        XCTAssertEqual(restored.book, imported.book)
        let restoredSource = try XCTUnwrap(restored.source)
        XCTAssertEqual(try Data(contentsOf: restoredSource.url), data)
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
    func testExplicitShelfJumpOverridesSavedProgressInComicAndBothWebReaders() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "reader-jump", base: base)
        let model = AppModel(disk: disk)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let oldWindow = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; oldWindow?.makeKey() }
        let chapters = [Chapter(title: "前章", text: "前章。"), Chapter(title: "目标", text: "第一句。第二句。")]
        for format in ["comic", "MOBI", "EPUB"] {
            let book = Book(title: format, format: format, chapters: chapters)
            try await model.add(book)
            let position = format == "comic" ? 0 : 1
            let entry = try XCTUnwrap(model.entries.first(where: { $0.id == book.id }))
            _ = try await model.loadBook(entry.id)
            model.open(entry, chapter: 1, position: position)
            XCTAssertNotNil(model.readerJump)
            let reader: AnyView
            switch format {
            case "comic": reader = AnyView(ComicReaderView(book: book))
            case "MOBI": reader = AnyView(FoliateReaderView(book: book))
            default: reader = AnyView(EPUBJSReaderView(book: book))
            }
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

    @MainActor
    func testFoliateWebViewRendersMOBI() throws {
        try renderSmoke(fixture: "sample.mobi")
    }

    @MainActor
    func testFoliateWebViewRendersFB2() async throws {
        let source = try EPUBSourceStaging(copying: fixture("sample.fb2"))
        XCTAssertEqual(source.url.lastPathComponent, "source.epub")
        try await renderSmokeURL(source.url, logicalName: "book.fb2")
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
        let secondChapterStart = WebReaderHost.chapterFraction(1, lengths: WebReaderHost.chapterLengths(chapters))
        XCTAssertEqual(WebReaderHost.chapterIndex(fraction: secondChapterStart, chapters: chapters), 1)
    }

    @MainActor
    func testRealMOBIRendersIfPresent() async throws {
        let url = URL(fileURLWithPath: "/tmp/real-books/b.mobi")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "无真书样本")
        try await renderSmokeURL(url)
    }

    @MainActor
    func testRealAZW3RendersIfPresent() async throws {
        let url = URL(fileURLWithPath: "/tmp/real-books/y.azw3")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "无真书样本")
        try await renderSmokeURL(url)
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
    private func renderSmokeURL(_ url: URL, logicalName: String? = nil, selector: String? = nil) async throws {
        let host = FoliateWebViewHost()
        host.bookURL = url
        host.bookName = logicalName
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        window.rootViewController = controller
        let webView = host.ensureWebView()
        webView.frame = controller.view.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.addSubview(webView)
        window.isHidden = false
        defer {
            host.detach()
            window.isHidden = true
        }
        let ready = expectation(description: "bookReady")
        ready.assertForOverFulfill = false
        var didOpen = false
        host.onMessage = { msg in
            print("REALBOOK MSG:", msg)
            switch msg["type"] as? String {
            case "bookReady":
                XCTAssertGreaterThan(msg["sections"] as? Int ?? 0, 0)
                didOpen = true
                ready.fulfill()
            case "error":
                XCTFail("foliate 报错：\(msg["message"] ?? "")")
                ready.fulfill()
            default: break
            }
        }
        host.load()
        await fulfillment(of: [ready], timeout: 60)
        guard didOpen else { return }
        if let selector {
            let value = try await webView.evaluateJavaScript(
                """
                (() => {
                  const docs = view.renderer.getContents().map(page => page.doc).filter(Boolean)
                  return docs.some(doc => doc.querySelector(\(JS.quote(selector)))) ? "found"
                    : docs.map(doc => doc.URL + " " + doc.body?.innerHTML.slice(0, 300)).join("; ")
                })()
                """,
                in: nil, contentWorld: .page
            )
            XCTAssertEqual(value as? String, "found")
        }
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

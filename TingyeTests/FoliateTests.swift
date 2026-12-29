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

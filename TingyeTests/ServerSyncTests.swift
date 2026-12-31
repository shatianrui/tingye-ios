import XCTest
@testable import Tingye

/// Komga/Kavita 同步：配置往返、进度语义映射。
final class ServerSyncTests: XCTestCase {
    func testConfigRoundtrip() throws {
        let url = URL(string: "https://komga.example.com")!
        ComicServer.saveConfig(.init(kind: .kavita, baseURL: url, apiKey: "k-123"))
        let loaded = try XCTUnwrap(ComicServer.loadConfig())
        XCTAssertEqual(loaded.kind, .kavita)
        XCTAssertEqual(loaded.baseURL, url)
        XCTAssertEqual(loaded.apiKey, "k-123")
        ComicServer.saveConfig(nil)
        XCTAssertNil(ComicServer.loadConfig())
    }


    func testSyncTargetRequiresExactTitleInsteadOfFirstSearchHit() {
        let candidates = [
            ComicServer.RemoteBook(id: "other", title: "科幻全集 下", pages: 100),
            ComicServer.RemoteBook(id: "match", title: " 科幻全集 ", pages: 200),
        ]
        XCTAssertEqual(ComicServer.matchingBook(in: candidates, title: "科幻全集")?.id, "match")
        XCTAssertNil(ComicServer.matchingBook(in: candidates, title: "科幻"), "近似书名不能写进度")
        XCTAssertEqual(ComicServer.matchingBook(in: [candidates[1]], title: "科幻全集")?.id, "match")
    }

    func testKomgaProgressIsOneBased() throws {
        // pagesRead 5 → 本地 0 起 page 4
        let json = #"{"pagesRead":5,"completed":false}"#
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let read = dict["pagesRead"] as? Int ?? 0
        XCTAssertEqual(max(0, read - 1), 4)
    }
}

extension ServerSyncTests {
    func testEndpointKeepsQueryOutOfPathAndEncodesBookTitle() throws {
        let base = try XCTUnwrap(URL(string: "https://komga.example.com/root/"))
        let url = try ComicServer.endpoint(baseURL: base, path: "api/v1/books", query: [
            URLQueryItem(name: "search_term", value: "科幻 & 100%?"),
            URLQueryItem(name: "size", value: "5"),
        ])
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/root/api/v1/books")
        XCTAssertEqual(components.queryItems, [
            URLQueryItem(name: "search_term", value: "科幻 & 100%?"),
            URLQueryItem(name: "size", value: "5"),
        ])
        XCTAssertFalse(url.absoluteString.contains("%3Fsearch_term"))
        XCTAssertFalse(url.absoluteString.contains("%2520"))
    }

    func testKavitaProgressEndpointUsesChapterIDQueryItem() throws {
        let base = try XCTUnwrap(URL(string: "http://kavita.local:5000"))
        let url = try ComicServer.endpoint(baseURL: base, path: "api/reader/get-progress",
                                           query: [URLQueryItem(name: "chapterId", value: "42")])
        XCTAssertEqual(url.path, "/api/reader/get-progress")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "42")
    }
}

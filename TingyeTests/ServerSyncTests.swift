import XCTest
@testable import Tingye

private final class KomgaProgressProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let response: (Int, Data)
        switch (request.httpMethod, url.path) {
        case ("GET", "/api/v1/books/book"):
            response = (200, Data(#"{"id":"book","readProgress":{"page":5,"completed":false}}"#.utf8))
        case ("PATCH", "/api/v1/books/book/read-progress"):
            response = (204, Data())
        default:
            response = (404, Data())
        }
        guard let http = HTTPURLResponse(url: url, statusCode: response.0, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        if !response.1.isEmpty { client?.urlProtocol(self, didLoad: response.1) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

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
        XCTAssertNil(ComicServer.matchingBook(in: [candidates[1], .init(id: "duplicate", title: "科幻全集", pages: 100)], title: "科幻全集"))
    }

    func testKomgaProgressUsesBookDetailsAndAcceptsEmptyPatchResponse() async throws {
        let url = try XCTUnwrap(URL(string: "https://komga.example.com"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KomgaProgressProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let config = ComicServer.Config(kind: .komga, baseURL: url, apiKey: "test")
        let book = ComicServer.RemoteBook(id: "book", title: "书", pages: 20)
        let progress = try await ComicServer.progress(config, book: book, session: session)
        XCTAssertEqual(progress.page, 4)
        XCTAssertFalse(progress.completed)
        try await ComicServer.push(config, book: book, page: progress.page, session: session)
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

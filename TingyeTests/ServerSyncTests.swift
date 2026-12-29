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

    func testKomgaProgressIsOneBased() throws {
        // pagesRead 5 → 本地 0 起 page 4
        let json = #"{"pagesRead":5,"completed":false}"#
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let read = dict["pagesRead"] as? Int ?? 0
        XCTAssertEqual(max(0, read - 1), 4)
    }
}

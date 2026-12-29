import XCTest
@testable import Tingye

/// libarchive 后端：RAR/RAR5/7z 漫画包读取、tar.bz2 解包、导入格式映射。
final class ArchiveReaderTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    func testRARListAndRead() throws {
        let reader = try LibarchiveReader(url: try fixture("sample.rar"))
        let paths = try reader.listPaths()
        XCTAssertFalse(paths.isEmpty)
        let data = try reader.data(for: [paths[0]])
        XCTAssertEqual(data.count, 1)
        XCTAssertFalse(data[paths[0]]?.isEmpty ?? true)
    }

    func testRAR5ListAndRead() throws {
        let reader = try LibarchiveReader(url: try fixture("sample-rar5.rar"))
        let paths = try reader.listPaths()
        XCTAssertFalse(paths.isEmpty)
        let data = try reader.data(for: paths)
        XCTAssertEqual(data.count, paths.count)
    }

    func test7zListAndRead() throws {
        let reader = try LibarchiveReader(url: try fixture("sample.7z"))
        let paths = try reader.listPaths()
        XCTAssertFalse(paths.isEmpty)
        let data = try reader.data(for: paths)
        XCTAssertEqual(data.count, paths.count)
    }

    func testMissingPathThrows() throws {
        let reader = try LibarchiveReader(url: try fixture("sample.rar"))
        XCTAssertThrowsError(try reader.data(for: ["不存在的页.png"]))
    }

    func testTarBz2Extract() throws {
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("tingye-extract-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest) }
        try LibarchiveReader.extract(url: try fixture("sample.tar.bz2"), to: dest)
        let a = try String(contentsOf: dest.appendingPathComponent("sub/a.txt"), encoding: .utf8)
        XCTAssertEqual(a.trimmingCharacters(in: .whitespacesAndNewlines), "hello 听叶")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.appendingPathComponent("b.txt").path))
    }

    func testComicArchiveOpensCBRAndCB7() throws {
        for name in ["sample.rar", "sample-rar5.rar", "sample.7z"] {
            let archive = try ComicArchive.open(url: try fixture(name))
            XCTAssertFalse(archive.filePaths.isEmpty, name)
            let data = try archive.data(for: [archive.filePaths[0]])
            XCTAssertEqual(data.count, 1, name)
        }
    }

    func testImportFormatsAcceptCBRCB7() {
        XCTAssertNil(ImportableFile.format("book.cbr").rejection)
        XCTAssertNil(ImportableFile.format("book.cb7").rejection)
        XCTAssertEqual(ImportableFile.format("book.cbr"), .comic)
        XCTAssertEqual(ImportableFile.format("book.cb7"), .comic)
    }
}

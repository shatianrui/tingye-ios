import XCTest
@testable import Tingye

/// libarchive 后端：RAR/RAR5/7z 漫画包读取、tar.bz2 解包、导入格式映射。
final class ArchiveReaderTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    /// 最小 ustar 条目（不含归档结束块），供两种后端验证损坏边界。
    private func tarEntry(_ name: String, content: String, type: UInt8 = 0x30) -> Data {
        var header = Data(count: 512)
        func put(_ value: String, at offset: Int) {
            header.replaceSubrange(offset..<(offset + value.utf8.count), with: value.utf8)
        }
        let bytes = Data(content.utf8)
        put(name, at: 0)
        put("0000644", at: 100)
        put(String(format: "%011o", bytes.count), at: 124)
        put("        ", at: 148)
        header[156] = type
        put("ustar\0" + "00", at: 257)
        let checksum = header.reduce(0) { $0 + Int($1) }
        put(String(format: "%06o", checksum) + "\0 ", at: 148)
        return header + bytes + Data(count: (512 - bytes.count % 512) % 512)
    }

    func testCBTRejectsOverflowingSecondPaxRecord() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).cbt")
        defer { try? FileManager.default.removeItem(at: url) }
        let page = tarEntry("fallback.png", content: "page") + Data(count: 1024)
        let path = "14 path=a.png\n"
        try (tarEntry("pax", content: path, type: 0x78) + page).write(to: url)
        XCTAssertEqual(try ComicArchive.open(url: url).filePaths, ["a.png"])

        let broken = path + "\(Int.max) path=b.png\n"
        try (tarEntry("pax", content: broken, type: 0x78) + page).write(to: url)
        XCTAssertThrowsError(try ComicArchive.open(url: url))
    }

    func testLibarchiveRejectsTruncatedDirectoryInsteadOfImportingPrefix() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("pages.tar")
        let first = tarEntry("a.png", content: "first")
        let second = tarEntry("b.png", content: "second")
        try (first + second + Data(count: 1024)).write(to: url)
        let reader = try LibarchiveReader(url: url)
        XCTAssertEqual(try reader.listPaths(), ["a.png", "b.png"])
        XCTAssertEqual(try reader.data(for: ["b.png"])["b.png"], Data("second".utf8))

        try (first + second.prefix(100)).write(to: url)
        XCTAssertThrowsError(try LibarchiveReader(url: url))
        XCTAssertThrowsError(try LibarchiveReader.extract(url: url, to: root.appendingPathComponent("out")))
    }

    func testVoicePackInstallPublishesOnlyCompleteArchivesAndPreservesPreviousVersion() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let pack = VoicePacks.kokoro
        let archive = root.appendingPathComponent("pack.tar")
        let destination = root.appendingPathComponent("installed", isDirectory: true)
        let model = destination.appendingPathComponent(pack.rootDirectory)
        let voices = model.appendingPathComponent("voices.bin")
        let prefix = pack.rootDirectory + "/"
        let files = tarEntry(prefix + "model.int8.onnx", content: "model")
            + tarEntry(prefix + "tokens.txt", content: "tokens")
        let old = tarEntry(prefix + "voices.bin", content: "old")
        let new = tarEntry(prefix + "voices.bin", content: "new")
        let end = Data(count: 1024)
        func install(_ data: Data) throws {
            try data.write(to: archive)
            try VoicePacks.install(pack, archive: archive, to: destination)
        }

        // 两个核心文件已解出后才遇到坏头，也不能留下已安装假象。
        let truncated = new + files + old.prefix(100)
        XCTAssertThrowsError(try install(truncated))
        XCTAssertFalse(fm.fileExists(atPath: destination.path))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), ["pack.tar"])
        XCTAssertThrowsError(try install(tarEntry(prefix + "voices.bin", content: "") + files + end))
        XCTAssertFalse(pack.isComplete(at: destination))

        try install(old + files + end)
        XCTAssertTrue(pack.isComplete(at: destination))
        XCTAssertThrowsError(try install(truncated))
        XCTAssertThrowsError(try install(new + end), "新包不能借旧版本中的模型通过校验")
        XCTAssertEqual(try Data(contentsOf: voices), Data("old".utf8))
        XCTAssertTrue(pack.isComplete(at: destination))
        let stale = model.appendingPathComponent("obsolete")
        try Data().write(to: stale)
        try install(new + files + end)
        XCTAssertFalse(fm.fileExists(atPath: stale.path))
        XCTAssertEqual(try Data(contentsOf: voices), Data("new".utf8))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path).sorted(), ["installed", "pack.tar"])
    }

    func testVoicePackRequiresUsableFilesForTheSelectedModel() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let pack = VoicePacks.kokoro
        let model = root.appendingPathComponent(pack.rootDirectory)
        try fm.createDirectory(at: model, withIntermediateDirectories: true)
        for file in ["model.onnx", "voices.bin"] {
            try Data([1]).write(to: model.appendingPathComponent(file))
        }
        XCTAssertFalse(pack.isComplete(at: root), "缺少词表不能标记为已安装")
        try Data([1]).write(to: model.appendingPathComponent("tokens.txt"))
        XCTAssertTrue(pack.isComplete(at: root), "支持非 int8 版本")
        let int8 = model.appendingPathComponent("model.int8.onnx")
        try Data().write(to: int8)
        XCTAssertFalse(pack.isComplete(at: root), "引擎优先选择 int8 文件")
        try fm.removeItem(at: int8)
        try fm.createDirectory(at: int8, withIntermediateDirectories: false)
        XCTAssertFalse(pack.isComplete(at: root), "同名目录不是有效模型")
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

import Foundation
import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

/// 跨线程报告"已处理 / 总数"。
typealias ICloudProgress = @Sendable (_ completed: Int, _ total: Int) -> Void

/// An independent archive: existing v2 account backups remain unchanged.
struct ICloudArchive: Codable, Sendable {
    var format = "tingye-icloud"
    var version = 1
    var owner: String
    var createdAt = Date()
    var books: [Item]
    struct Item: Codable, Sendable {
        var packet: BackupPacket
        var bookmarks: [Bookmark]
        /// 本机整理信息（分组、隐藏、划线）。可选：旧备份没有这些字段，旧版本读新备份会忽略它们。
        var group: String?
        var hidden: Bool?
        var highlights: [Highlight]?
        var listeningProgress: ReadingProgress?
        var lastReadAt: Double?
        var epubAttachment: EPUBBackupAttachment? = nil
        func validated() throws -> Self {
            let packet = try packet.validated(id: packet.book.id)
            if let listeningProgress {
                guard packet.book.chapters.indices.contains(listeningProgress.chapter), listeningProgress.position >= 0,
                      listeningProgress.updatedAt.isFinite, listeningProgress.updatedAt >= 0 else {
                    throw ReaderError.message("iCloud 备份中的听书位置无效，本机书架未更改。")
                }
            }
            if let lastReadAt, !lastReadAt.isFinite || lastReadAt < 0 {
                throw ReaderError.message("iCloud 备份中的阅读时间无效，本机书架未更改。")
            }
            for mark in bookmarks {
                guard packet.book.chapters.indices.contains(mark.chapter), mark.position >= 0 else {
                    throw ReaderError.message("iCloud 备份中《\(packet.book.title)》的书签无效，本机书架未更改。")
                }
            }
            // 划线范围必须自洽且在章内：损坏数据（start > end / 负值 / 越界）会让
            // 渲染侧 Range 构造与重定位溢出崩溃，还原前拒绝。
            for highlight in highlights ?? [] {
                guard packet.book.chapters.indices.contains(highlight.chapter), highlight.hasValidRange else {
                    throw ReaderError.message("iCloud 备份中《\(packet.book.title)》的划线范围无效，本机书架未更改。")
                }
            }
            return self
        }
    }
    /// 只校验格式、账号与目录；逐本校验见 `Item.validated()`。
    func validatedHeader(owner expected: String) throws -> Self {
        guard format == "tingye-icloud", version == 1, owner == expected,
              Set(books.map { $0.packet.book.id }).count == books.count else {
            throw ReaderError.message("iCloud 备份版本、账号或目录无效，本机书架未更改。")
        }
        guard !books.isEmpty else { throw ReaderError.message("该 iCloud 备份不包含书籍，本机书架未更改。") }
        return self
    }
    func validated(owner expected: String, progress: ICloudProgress? = nil) throws -> Self {
        _ = try validatedHeader(owner: expected)
        progress?(0, books.count)
        for (index, item) in books.enumerated() {
            _ = try item.validated()
            progress?(index + 1, books.count)
        }
        return self
    }
}

/// 确认页只持有轻量目录和归档位置；新分书格式绝不把 Book/附件数组留在待确认状态。
struct PendingRestore: Sendable {
    enum Content: Sendable { case stream(url: URL, temporary: Bool), legacy(ICloudArchive) }
    let owner: String
    let createdAt: Date
    let bookIDs: [String]
    let content: Content
    var bookCount: Int { bookIDs.count }
    var isLegacy: Bool { if case .legacy = content { return true }; return false }
    init(archive: ICloudArchive) {
        owner = archive.owner; createdAt = archive.createdAt; bookIDs = archive.books.map { $0.packet.book.id }
        content = .legacy(archive)
    }
    init(owner: String, createdAt: Date, bookIDs: [String], content: Content) {
        self.owner = owner; self.createdAt = createdAt; self.bookIDs = bookIDs; self.content = content
    }
    func cleanupTemporary() {
        if case .stream(let url, true) = content { try? FileManager.default.removeItem(at: url) }
    }
}

struct ICloudBackupStore: Sendable {
    static let containerID = "iCloud.com.shatianrui.wereader"
    enum DownloadState: Equatable, Sendable { case ready, downloading, failed(String) }
    enum UploadState: Equatable, Sendable { case notUbiquitous, waiting, uploading, uploaded, failed(String) }
    let root: URL
    init(root: URL) { self.root = root }
    /// Called off the main thread: resolving a ubiquity container can block.
    static func connected() throws -> Self {
        guard let url = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else {
            throw ReaderError.message("iCloud Drive 不可用。请在系统设置中登录 Apple 账号并开启 iCloud Drive；开发安装还需启用 iCloud 签名权限。")
        }
        return Self(root: url.appendingPathComponent("Documents/Backups", isDirectory: true))
    }
    func directory(owner: String) throws -> URL {
        guard Book.validID(owner) else { throw ReaderError.message("备份账号无效。") }
        return root.appendingPathComponent(owner, isDirectory: true)
    }
    static let compressedExtension = "tybackup"

    private static func encodeArchive(_ archive: ICloudArchive, compressed: Bool) throws -> Data {
        let json = try Integrity.encoder().encode(archive)
        guard compressed else { return json }
        return try (json as NSData).compressed(using: .lzfse) as Data
    }

    /// v2 文件清单 + 逐书独立压缩记录。正文不再同时生成整库 JSON 与整库压缩 Data。
    /// 旧单文件 JSON / LZFSE 仍由 decodeArchive 读取；v1 归档的 Codable 版本保持不变。
    static let streamMagic = Data("TINGYE-BOOKS-2\n".utf8)
    private struct StreamHeader: Codable {
        var format = "tingye-icloud-stream"
        var version = 2
        var owner: String
        var createdAt: Date
        var bookIDs: [String]
    }
    private static func lengthData(_ value: UInt64) -> Data {
        var little = value.littleEndian
        return Data(bytes: &little, count: MemoryLayout<UInt64>.size)
    }
    private static func uint64(_ data: Data) -> UInt64? {
        guard data.count == 8 else { return nil }
        return data.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }.littleEndian
    }
    private final class StreamWriter {
        let handle: FileHandle
        init(url: URL, owner: String, createdAt: Date, ids: [String]) throws {
            guard !ids.isEmpty, Set(ids).count == ids.count, ids.allSatisfy(Book.validID) else {
                throw ReaderError.message("备份目录为空或书籍标识无效。")
            }
            FileManager.default.createFile(atPath: url.path, contents: nil)
            handle = try FileHandle(forWritingTo: url)
            try handle.write(contentsOf: ICloudBackupStore.streamMagic)
            let header = try Integrity.encoder().encode(StreamHeader(owner: owner, createdAt: createdAt, bookIDs: ids))
            try handle.write(contentsOf: ICloudBackupStore.lengthData(UInt64(header.count)))
            try handle.write(contentsOf: header)
        }
        func append(_ item: ICloudArchive.Item) throws {
            _ = try item.validated()
            let json = try Integrity.encoder().encode(item)
            let payload = try (json as NSData).compressed(using: .lzfse) as Data
            try handle.write(contentsOf: ICloudBackupStore.lengthData(UInt64(payload.count)))
            try handle.write(contentsOf: payload)
        }
        func finish() throws { try handle.synchronize(); try handle.close() }
        func close() { try? handle.close() }
    }
    static func requireSpace(at url: URL, bytes: Int64) throws {
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let values = try parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values.volumeAvailableCapacityForImportantUsage, Int64(available) < bytes {
            throw ReaderError.message("可用空间不足：本次备份至少需要约 \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))，请清理空间后重试；尚未生成备份文件。")
        }
    }
    private static func directoryBytes(_ root: URL) -> Int64 {
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { total += Int64(size) }
        }
        return total
    }
    /// 本地导出与 iCloud 快照共用：预估空间、同目录临时文件、逐书校验/压缩、最后原子发布。
    private static func stream(owner: String, rows: [ShelfEntry], disk: LibraryDisk, destination: URL,
                               progress: ICloudProgress? = nil) throws -> URL {
        guard !rows.isEmpty else { throw ReaderError.message("没有可备份的本机书籍。") }
        let estimate = max(1_048_576, directoryBytes(disk.root) + 1_048_576)
        try requireSpace(at: destination, bytes: estimate)
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        let writer = try StreamWriter(url: temporary, owner: owner, createdAt: Date(), ids: rows.map(\.id))
        var published = false
        defer { writer.close(); if !published { try? FileManager.default.removeItem(at: temporary) } }
        progress?(0, rows.count)
        for (index, row) in rows.enumerated() {
            try Task.checkCancellation()
            let book = try disk.read(row.id)
            let attachment = try disk.backupAttachment(for: book)
            try writer.append(.init(packet: .init(book: book, progress: row.progress), bookmarks: row.bookmarks,
                                    group: row.group, hidden: row.hidden, highlights: row.highlights,
                                    listeningProgress: row.listeningProgress, lastReadAt: row.lastReadAt,
                                    epubAttachment: attachment))
            progress?(index + 1, rows.count)
        }
        try Task.checkCancellation()
        try writer.finish()
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.moveItem(at: temporary, to: destination)
        published = true
        return destination
    }
    func save(owner: String, rows: [ShelfEntry], disk: LibraryDisk, progress: ICloudProgress? = nil) throws -> URL {
        let directory = try directory(owner: owner)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString).\(Self.compressedExtension)")
        return try Self.stream(owner: owner, rows: rows, disk: disk, destination: url, progress: progress)
    }
    static func export(owner: String, rows: [ShelfEntry], disk: LibraryDisk, destination: URL, progress: ICloudProgress? = nil) throws -> URL {
        try stream(owner: owner, rows: rows, disk: disk, destination: destination, progress: progress)
    }
    /// 顺序游标：任一时刻只解码一本书；next() 完成后调用方可立即释放该 Item。
    final class StreamCursor {
        private let handle: FileHandle
        let owner: String
        let createdAt: Date
        let bookIDs: [String]
        private var index = 0
        init(url: URL) throws {
            handle = try FileHandle(forReadingFrom: url)
            do {
                guard try Self.readExact(handle, count: ICloudBackupStore.streamMagic.count) == ICloudBackupStore.streamMagic else { throw ReaderError.message("分书备份文件头无效。") }
                guard let length = ICloudBackupStore.uint64(try Self.readExact(handle, count: 8)), length <= 16 * 1024 * 1024 else { throw ReaderError.message("分书备份清单无效。") }
                let header = try JSONDecoder().decode(ICloudBackupStore.StreamHeader.self, from: Self.readExact(handle, count: Int(length)))
                guard header.format == "tingye-icloud-stream", header.version == 2, Book.validID(header.owner),
                      !header.bookIDs.isEmpty, Set(header.bookIDs).count == header.bookIDs.count else { throw ReaderError.message("分书备份版本、账号或清单无效。") }
                owner = header.owner; createdAt = header.createdAt; bookIDs = header.bookIDs
            } catch { try? handle.close(); throw error }
        }
        private static func readExact(_ handle: FileHandle, count: Int) throws -> Data {
            guard count >= 0, let data = try handle.read(upToCount: count), data.count == count else {
                throw ReaderError.message("分书备份不完整，可能已损坏，本机书架未更改。")
            }
            return data
        }
        func next() throws -> ICloudArchive.Item? {
            guard index < bookIDs.count else {
                guard try handle.read(upToCount: 1)?.isEmpty != false else { throw ReaderError.message("分书备份含未登记的多余数据。") }
                return nil
            }
            guard let length = ICloudBackupStore.uint64(try Self.readExact(handle, count: 8)), length > 0, length <= 2 * 1024 * 1024 * 1024 else { throw ReaderError.message("分书备份记录大小无效。") }
            let compressed = try Self.readExact(handle, count: Int(length))
            let json = try (compressed as NSData).decompressed(using: .lzfse) as Data
            let item = try JSONDecoder().decode(ICloudArchive.Item.self, from: json).validated()
            guard item.packet.book.id == bookIDs[index] else { throw ReaderError.message("分书备份清单与书籍记录不一致。") }
            index += 1
            return item
        }
        func close() { try? handle.close() }
        deinit { close() }
    }
    static func isStream(_ url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        return try handle.read(upToCount: streamMagic.count) == streamMagic
    }
    private static func decodeStream(_ url: URL) throws -> ICloudArchive {
        let cursor = try StreamCursor(url: url); defer { cursor.close() }
        var books: [ICloudArchive.Item] = []; books.reserveCapacity(cursor.bookIDs.count)
        while let item = try cursor.next() { books.append(item) }
        return ICloudArchive(owner: cursor.owner, createdAt: cursor.createdAt, books: books)
    }
    /// 确认前逐书校验但不保留 Item；旧 JSON 因格式限制保留兼容物化路径。
    static func pendingArchive(at url: URL, owner expected: String?, temporary: Bool = false,
                               progress: ICloudProgress? = nil) throws -> PendingRestore {
        if try isStream(url) {
            let cursor = try StreamCursor(url: url); defer { cursor.close() }
            guard expected == nil || cursor.owner == expected else { throw ReaderError.message("iCloud 备份账号或目录无效，本机书架未更改。") }
            progress?(0, cursor.bookIDs.count)
            var completed = 0
            while let item = try cursor.next() {
                _ = try item.validated(); completed += 1; progress?(completed, cursor.bookIDs.count)
                try Task.checkCancellation()
            }
            return PendingRestore(owner: cursor.owner, createdAt: cursor.createdAt, bookIDs: cursor.bookIDs,
                                  content: .stream(url: url, temporary: temporary))
        }
        let decoded = try decodeArchive(Data(contentsOf: url), url: url)
        let archive = try decoded.validatedHeader(owner: decoded.owner)
        if let expected { _ = try archive.validatedHeader(owner: expected) }
        progress?(0, archive.books.count)
        for (index, item) in archive.books.enumerated() { _ = try item.validated(); progress?(index + 1, archive.books.count) }
        return PendingRestore(archive: archive)
    }
    static func decodeArchive(_ raw: Data, url: URL) throws -> ICloudArchive {
        if raw.starts(with: streamMagic) {
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(compressedExtension)
            try raw.write(to: temporary, options: .atomic)
            defer { try? FileManager.default.removeItem(at: temporary) }
            return try decodeArchive(contentsOf: temporary)
        }
        let payload: Data
        if url.pathExtension.lowercased() == compressedExtension {
            do { payload = try (raw as NSData).decompressed(using: .lzfse) as Data }
            catch { throw ReaderError.message("iCloud 备份文件无法解析，可能已损坏，本机书架未更改。") }
        } else { payload = raw }
        return try JSONDecoder().decode(ICloudArchive.self, from: payload)
    }
    static func decodeArchive(contentsOf url: URL) throws -> ICloudArchive {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let prefix = try handle.read(upToCount: streamMagic.count) ?? Data()
        try handle.seek(toOffset: 0)
        if prefix == streamMagic { return try decodeStream(url) }
        return try decodeArchive(Data(contentsOf: url), url: url)
    }

    func save(_ archive: ICloudArchive) throws -> URL {
        _ = try archive.validated(owner: archive.owner)
        let directory = try directory(owner: archive.owner)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Immutable snapshots avoid overwriting a newer backup made on another device.
        let url = directory.appendingPathComponent("\(Int(archive.createdAt.timeIntervalSince1970 * 1000))-\(UUID().uuidString).\(Self.compressedExtension)")
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).tmp")
        let writer = try StreamWriter(url: temporary, owner: archive.owner, createdAt: archive.createdAt, ids: archive.books.map { $0.packet.book.id })
        var published = false
        defer { writer.close(); if !published { try? FileManager.default.removeItem(at: temporary) } }
        for item in archive.books { try writer.append(item) }
        try writer.finish()
        var coordinationError: NSError?, writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { target in
            do { try FileManager.default.moveItem(at: temporary, to: target) } catch { writeError = error } }
        if let error = coordinationError ?? writeError { throw error }
        published = true
        return url
    }
    /// 新到旧排序。尚未下载的占位文件（`.名称.tybackup.icloud` / 旧版 `.名称.json.icloud`）按真实文件名列出。
    func snapshots(owner: String) throws -> [URL] {
        let directory = try directory(owner: owner)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        var names = Set<String>()
        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let name = url.lastPathComponent
            if name.hasPrefix("."),
               (name.hasSuffix(".\(Self.compressedExtension).icloud") || name.hasSuffix(".json.icloud")) {
                names.insert(String(name.dropFirst().dropLast(".icloud".count)))
            } else if url.pathExtension == Self.compressedExtension || url.pathExtension == "json" {
                names.insert(name)
            }
        }
        return names.sorted(by: >).map { directory.appendingPathComponent($0) }
    }
    /// Backups 下全部账号目录。新设备可能以 guest 运行，而旧备份在登录账号目录下。
    func snapshotOwners() throws -> [String] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true && Book.validID($0.lastPathComponent) }
            .map(\.lastPathComponent)
    }
    /// 全部账号目录中最新的一份快照及其所属账号；快照名以毫秒时间戳开头，可直接按文件名比较新旧。
    func latestSnapshotAcrossOwners() throws -> (owner: String, url: URL)? {
        var best: (owner: String, url: URL)?
        for owner in try snapshotOwners() {
            guard let url = try snapshots(owner: owner).first else { continue }
            if best == nil || url.lastPathComponent > best!.url.lastPathComponent { best = (owner, url) }
        }
        return best
    }
    /// 从全部账号目录的所有快照中移除指定书籍：含该书且还有其他书的快照改写回原文件，只含该书的快照删除。
    /// 未下载的快照先请求 iCloud 下载。返回 (改写数, 删除数)。
    func removeBook(_ bookID: String) async throws -> (rewritten: Int, deleted: Int) {
        var rewritten = 0, deleted = 0
        for owner in try snapshotOwners() {
            for url in try snapshots(owner: owner) {
                var waited = 0
                while true {
                    let state = try downloadState(url, owner: owner, request: waited == 0)
                    if state == .ready { break }
                    if case .failed(let reason) = state { throw ReaderError.message("iCloud 下载备份失败：\(reason)。请检查网络后重试。") }
                    if waited >= 120 { throw ReaderError.message("部分 iCloud 备份尚未下载完成，系统会在后台继续下载，请保持联网后重试。") }
                    try await Task.sleep(for: .seconds(1)); waited += 1
                }
                let archive = try decode(url, owner: owner)
                guard archive.books.contains(where: { $0.packet.book.id == bookID }) else { continue }
                var next = archive
                next.books.removeAll { $0.packet.book.id == bookID }
                if next.books.isEmpty {
                    try FileManager.default.removeItem(at: url)
                    deleted += 1
                } else {
                    let data = try Self.encodeArchive(next, compressed: url.pathExtension == Self.compressedExtension)
                    var coordinationError: NSError?, writeError: Error?
                    NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { target in
                        do { try data.write(to: target, options: .atomic) } catch { writeError = error }
                    }
                    if let error = coordinationError ?? writeError { throw error }
                    rewritten += 1
                }
            }
        }
        return (rewritten, deleted)
    }
    private func checked(_ url: URL, owner: String) throws -> URL {
        guard url.deletingLastPathComponent().standardizedFileURL == (try directory(owner: owner)).standardizedFileURL else {
            throw ReaderError.message("备份路径无效。")
        }
        return url
    }
    /// `request` 为 true 时（每次读取的首次检查）向系统发起下载，忽略上次遗留的下载错误。
    func downloadState(_ url: URL, owner: String, request: Bool) throws -> DownloadState {
        let url = try checked(url, owner: owner), fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            let placeholder = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
            guard fm.fileExists(atPath: placeholder.path) else { throw ReaderError.message("这份 iCloud 备份已被移除，请重新读取。") }
            if request { try fm.startDownloadingUbiquitousItem(at: url) }
            return .downloading
        }
        var fresh = url; fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey, .ubiquitousItemDownloadingErrorKey])
        guard values.isUbiquitousItem == true else { return .ready }
        // 快照不可变，已下载的旧版本与最新版本内容一致。
        if values.ubiquitousItemDownloadingStatus == .current || values.ubiquitousItemDownloadingStatus == .downloaded { return .ready }
        if request { try fm.startDownloadingUbiquitousItem(at: url); return .downloading }
        if let error = values.ubiquitousItemDownloadingError { return .failed(error.localizedDescription) }
        return .downloading
    }
    func uploadState(_ url: URL) throws -> UploadState {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey])
        guard values.isUbiquitousItem == true else { return .notUbiquitous }
        if values.ubiquitousItemIsUploaded == true { return .uploaded }
        if let error = values.ubiquitousItemUploadingError { return .failed(error.localizedDescription) }
        return values.ubiquitousItemIsUploading == true ? .uploading : .waiting
    }
    /// 解码但不逐本校验，便于调用方分步报告校验进度。
    func decode(_ url: URL, owner: String) throws -> ICloudArchive {
        let url = try checked(url, owner: owner)
        guard try downloadState(url, owner: owner, request: false) == .ready else {
            throw ReaderError.message("备份尚未从 iCloud 下载完成，请稍后重试。")
        }
        var coordinationError: NSError?, result: Result<ICloudArchive, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
            result = Result { try Self.decodeArchive(contentsOf: target) }
        }
        if let error = coordinationError { throw error }
        guard let result else { throw ReaderError.message("无法读取 iCloud 备份。") }
        do { return try result.get().validatedHeader(owner: owner) }
        catch is DecodingError { throw ReaderError.message("iCloud 备份文件无法解析，可能已损坏，本机书架未更改。") }
        catch let error as CocoaError where error.code == .fileReadCorruptFile { throw ReaderError.message("iCloud 备份文件无法解析，可能已损坏，本机书架未更改。") }
    }
    func prepare(_ url: URL, owner: String, progress: ICloudProgress? = nil) throws -> PendingRestore {
        let url = try checked(url, owner: owner)
        guard try downloadState(url, owner: owner, request: false) == .ready else { throw ReaderError.message("备份尚未从 iCloud 下载完成，请稍后重试。") }
        var coordinationError: NSError?, result: Result<PendingRestore, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
            result = Result { try Self.pendingArchive(at: target, owner: owner, progress: progress) }
        }
        if let error = coordinationError { throw error }
        guard let result else { throw ReaderError.message("无法读取 iCloud 备份。") }
        return try result.get()
    }
    func read(_ url: URL, owner: String, progress: ICloudProgress? = nil) throws -> ICloudArchive {
        try decode(url, owner: owner).validated(owner: owner, progress: progress)
    }
}

extension LibraryDisk {
    /// 旧单文件归档兼容入口；新分书归档走 PendingRestore，不在内存保留全量 Item。
    func restore(_ archive: ICloudArchive, owner: String, entries: [ShelfEntry], progress: ICloudProgress? = nil, willReplace: (@Sendable () -> Void)? = nil) async throws -> [ShelfEntry] {
        try Task.checkCancellation(); _ = try archive.validated(owner: archive.owner)
        var index = 0
        return try await restoreItems(owner: archive.owner, bookIDs: archive.books.map { $0.packet.book.id }, entries: entries, progress: progress, willReplace: willReplace) {
            guard index < archive.books.count else { return nil }
            defer { index += 1 }
            return archive.books[index]
        }
    }
    func restore(_ pending: PendingRestore, owner: String, entries: [ShelfEntry], progress: ICloudProgress? = nil, willReplace: (@Sendable () -> Void)? = nil) async throws -> [ShelfEntry] {
        switch pending.content {
        case .legacy(let archive): return try await restore(archive, owner: owner, entries: entries, progress: progress, willReplace: willReplace)
        case .stream(let url, _):
            let cursor = try ICloudBackupStore.StreamCursor(url: url); defer { cursor.close() }
            guard cursor.owner == pending.owner, cursor.createdAt == pending.createdAt, cursor.bookIDs == pending.bookIDs else {
                throw ReaderError.message("备份在确认后发生变化，请重新读取；本机书架未更改。")
            }
            return try await restoreItems(owner: pending.owner, bookIDs: pending.bookIDs, entries: entries, progress: progress, willReplace: willReplace) {
                try cursor.next()
            }
        }
    }
    /// 逐条读取 → 校验 → 导入暂存；完成一本后立即释放其 Book 和附件，再读取下一条。
    private func restoreItems(owner: String, bookIDs: [String], entries: [ShelfEntry], progress: ICloudProgress?,
                              willReplace: (@Sendable () -> Void)?, nextItem: () throws -> ICloudArchive.Item?) async throws -> [ShelfEntry] {
        try Task.checkCancellation()
        let fm = FileManager.default, parent = root.deletingLastPathComponent()
        let transactions = parent.appendingPathComponent(".restore-transactions", isDirectory: true)
        Self.cleanAbandonedTransactions(in: transactions)
        let transaction = transactions.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: transaction, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: transaction) }
        Self.markTransaction(transaction, state: "staging")
        let stagingOwner = root.lastPathComponent
        let staging = transaction.appendingPathComponent("TingyeNative", isDirectory: true).appendingPathComponent(stagingOwner, isDirectory: true)
        let rollback = root.appendingPathExtension("restore-backup")
        try fm.createDirectory(at: staging.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: root, to: staging)
        let stageDisk = try LibraryDisk(owner: stagingOwner, base: transaction)
        var next = entries
        progress?(0, bookIDs.count)
        var completed = 0
        while let item = try nextItem() {
            try Task.checkCancellation()
            var packet = item.packet
            packet.epubAttachment = item.epubAttachment ?? packet.epubAttachment
            let imported = try await BookImporter.restored(packet)
            try Task.checkCancellation()
            let prepared = try stageDisk.prepareImport(imported.book, source: imported.source)
            try stageDisk.commitImport(prepared)
            let book = prepared.book
            var row = ShelfEntry(book: book, progress: item.packet.progress)
            row.bookmarks = item.bookmarks
            row.group = item.group; row.hidden = item.hidden; row.highlights = item.highlights
            row.listeningProgress = item.listeningProgress; row.lastReadAt = item.lastReadAt
            row.hasListened = item.listeningProgress != nil
            row = LocatorMigration.invalidated(row)
            if let i = next.firstIndex(where: { $0.id == book.id }) {
                row.addedAt = next[i].addedAt; row.cloudRevision = next[i].cloudRevision; row.backupAt = next[i].backupAt
                next[i] = row
            } else { next.append(row) }
            for ext in ["json", "jpg"] {
                let indexURL = staging.appendingPathComponent("Index/\(book.id).\(ext)")
                if fm.fileExists(atPath: indexURL.path) { try fm.removeItem(at: indexURL) }
            }
            completed += 1; progress?(completed, bookIDs.count)
        }
        guard completed == bookIDs.count else { throw ReaderError.message("备份书籍数量与清单不一致，本机书架未更改。") }
        let stagedCatalog = staging.appendingPathComponent("catalog.json")
        if fm.fileExists(atPath: stagedCatalog.path) { try fm.removeItem(at: stagedCatalog) }
        try stageDisk.saveCatalog(next)
        try Task.checkCancellation()
        Self.markTransaction(transaction, state: "replacing")
        willReplace?()
        if fm.fileExists(atPath: rollback.path) { try fm.removeItem(at: rollback) }
        try fm.moveItem(at: root, to: rollback)
        do { try fm.moveItem(at: staging, to: root) }
        catch { try fm.moveItem(at: rollback, to: root); throw error }
        try? fm.removeItem(at: rollback)
        return next
    }
    /// 事务清单：记录状态与开始时间，只用于在 .restore-transactions 内识别崩溃遗留。
    private static func markTransaction(_ transaction: URL, state: String) {
        let manifest = transaction.appendingPathComponent("transaction.json")
        var info: [String: Any] = ["state": state, "startedAt": Date().timeIntervalSince1970]
        if let data = try? Data(contentsOf: manifest),
           let previous = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let started = previous["startedAt"] as? Double {
            info["startedAt"] = started
        }
        if let data = try? JSONSerialization.data(withJSONObject: info) { try? data.write(to: manifest, options: .atomic) }
    }
    /// 只清理 .restore-transactions 内已确认失效的事务：标记 failed，或超过 24 小时仍未完成（崩溃遗留）。
    /// 读取失败不当作空目录，也不触碰事务根之外的任何目录。
    private static func cleanAbandonedTransactions(in transactions: URL) {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: transactions, includingPropertiesForKeys: nil) else { return }
        let cutoff = Date().timeIntervalSince1970 - 24 * 60 * 60
        for child in children {
            guard let data = try? Data(contentsOf: child.appendingPathComponent("transaction.json")),
                  let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let state = info["state"] as? String else { continue }
            let started = info["startedAt"] as? Double ?? 0
            if state == "failed" || started < cutoff { try? fm.removeItem(at: child) }
        }
    }
}

/// 手动 iCloud 备份 / 还原的阶段与真实计数。总数为 0 的阶段无法预估，界面显示不确定进度。
struct ICloudTransfer: Equatable {
    enum Kind: Equatable { case backup, restore }
    enum Stage: Equatable {
        case connecting, readingLocal, writing
        case finding, downloading, reading, validating, confirming
        case restoring, replacing, reloading
        case done, failed, cancelled
    }
    let id = UUID()
    var kind: Kind
    var stage: Stage
    /// 失败或取消时所处的阶段。
    var lastActive: Stage
    var completed = 0
    var total = 0
    var detail = ""
    /// 还原数据来源：重试据此决定重查 iCloud 还是重新打开文件选择器。
    enum RestoreSource: Equatable { case icloud, file(URL) }
    var restoreSource: RestoreSource = .icloud
    /// 本地文件还原失败后，重试请求重新打开文件选择器（由视图层响应）。
    var fileSelectionRequested = false
    init(kind: Kind, stage: Stage, detail: String = "") { self.kind = kind; self.stage = stage; lastActive = stage; self.detail = detail }

    var steps: [Stage] {
        switch kind {
        case .backup: return [.connecting, .readingLocal, .writing]
        case .restore: return [.restoring, .replacing, .reloading].contains(lastActive)
            ? [.restoring, .replacing, .reloading] : [.connecting, .finding, .downloading, .reading, .validating]
        }
    }
    var finished: Bool { [.done, .failed, .cancelled].contains(stage) }
    var running: Bool { !finished && stage != .confirming }
    var cancellable: Bool { [.connecting, .readingLocal, .finding, .downloading, .reading, .validating].contains(stage) }
    var countable: Bool { total > 0 && [.readingLocal, .validating, .restoring].contains(stage) }
    var fraction: Double? { countable ? min(1, max(0, Double(completed) / Double(total))) : nil }
    var countText: String? { countable ? "\(completed)/\(total) 本" : nil }
    var activity: String { Self.title(stage, kind) + (countText.map { " " + $0 } ?? "") }
    var title: String { Self.title(stage, kind) }
    static func title(_ stage: Stage, _ kind: Kind) -> String {
        switch stage {
        case .connecting: return "连接 iCloud Drive"
        case .readingLocal: return "读取本机书籍"
        case .writing: return "写入 iCloud Drive"
        case .finding: return "查找最新备份"
        case .downloading: return "等待 iCloud 下载"
        case .reading: return "读取备份"
        case .validating: return "校验备份"
        case .confirming: return "等待确认还原"
        case .restoring: return "还原书籍"
        case .replacing: return "替换本机书库"
        case .reloading: return "重新载入书架"
        case .done: return kind == .backup ? "备份已写入" : "还原完成"
        case .failed: return kind == .backup ? "备份失败" : "还原失败"
        case .cancelled: return "已取消"
        }
    }
    mutating func advance(_ next: Stage, completed: Int = 0, total: Int = 0, detail: String? = nil) {
        if ![.done, .failed, .cancelled].contains(next) { lastActive = next }
        stage = next; self.completed = completed; self.total = total
        if let detail { self.detail = detail }
    }
}

/// 备份文件写入后由系统上传；这里只如实反映系统报告的上传状态。
struct ICloudUploadStatus: Equatable {
    enum State: Equatable { case checking, waiting, uploading, uploaded, notUbiquitous, failed(String) }
    var url: URL
    var state: State = .checking
    var checkedAt: Date?
    /// 自动查询已停止（超时）；可手动刷新。
    var paused = false
    var text: String {
        switch state {
        case .checking: return "正在查询上传状态…"
        case .waiting: return paused ? "已写入本机 iCloud Drive 文件夹，系统尚未开始上传。可稍后刷新查看。" : "已写入本机 iCloud Drive 文件夹，等待系统开始上传…"
        case .uploading: return paused ? "系统仍在上传，可稍后刷新查看。" : "系统正在上传到 iCloud…"
        case .uploaded: return "iCloud 已确认上传完成。其他设备需等其 iCloud Drive 同步后才能看到这份备份。"
        case .notUbiquitous: return "该文件不在 iCloud 中，未上传。"
        case .failed(let reason): return "上传出错：\(reason)。系统会自动重试；请检查网络与 iCloud 存储空间。"
        }
    }
    var settled: Bool { switch state { case .uploaded, .notUbiquitous, .failed: return true; default: return false } }
}

/// 后台执行期间请求系统宽限时间，切到后台时尽量完成当前步骤。
private final class BackgroundAssertion: @unchecked Sendable {
    private let lock = NSLock()
    private var id = UIBackgroundTaskIdentifier.invalid
    @MainActor
    init(_ name: String) {
        let taskID = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.end()
        }
        lock.lock()
        id = taskID
        lock.unlock()
    }
    func end() {
        lock.lock()
        let taskID = id
        id = .invalid
        lock.unlock()
        guard taskID != .invalid else { return }
        DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(taskID) }
    }
    deinit { end() }
}

extension AppModel {
    static let downloadWaitSeconds = 120

    private func step(_ id: UUID, _ stage: ICloudTransfer.Stage, completed: Int = 0, total: Int = 0, detail: String? = nil) {
        guard var value = icloud, value.id == id, !value.finished else { return }
        value.advance(stage, completed: completed, total: total, detail: detail)
        icloud = value; activity = value.activity
    }
    /// 后台线程的计数回调按顺序回到主线程，且只更新同一次、仍在进行的操作。
    private func reporter(_ id: UUID, _ stage: ICloudTransfer.Stage, detail: String? = nil) -> ICloudProgress {
        { [weak self] completed, total in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.icloud?.id == id, self.icloud?.stage == stage else { return }
                self.step(id, stage, completed: completed, total: total, detail: detail)
            } }
        }
    }
    /// 运行一次手动 iCloud 操作。`work` 返回完成说明；返回 nil 表示停在等待确认。
    private func runICloud(_ kind: ICloudTransfer.Kind, _ first: ICloudTransfer.Stage, detail: String = "", source: ICloudTransfer.RestoreSource = .icloud, _ work: @escaping @MainActor (UUID) async throws -> String?) {
        guard !busy else { return }
        icloudTask?.cancel()
        var transfer = ICloudTransfer(kind: kind, stage: first, detail: detail)
        transfer.restoreSource = source
        icloud = transfer; busy = true; activity = transfer.activity
        let assertion = BackgroundAssertion("听页 iCloud")
        icloudTask = Task { [weak self] in
            defer { assertion.end() }
            guard let self else { return }
            defer { if self.icloud?.id == transfer.id { self.busy = false; self.activity = "" } }
            do {
                if let summary = try await work(transfer.id) { self.step(transfer.id, .done, detail: summary) }
            } catch is CancellationError {
                self.step(transfer.id, .cancelled, detail: "已取消，本机书架未更改。")
            } catch {
                self.step(transfer.id, .failed, detail: error.localizedDescription)
            }
        }
    }
    func cancelICloud() {
        guard icloud?.cancellable == true else { return }
        icloudTask?.cancel()
    }
    func dismissICloudStatus() {
        guard let value = icloud, value.finished else { return }
        icloud = nil
    }
    func retryICloud() {
        guard var value = icloud, value.stage == .failed || value.stage == .cancelled else { return }
        switch value.kind {
        case .backup: backupToICloud()
        case .restore:
            switch value.restoreSource {
            case .icloud:
                // iCloud 还原重试重新查找云端最新备份，确认后才会替换书库。
                readLatestICloudBackup()
            case .file:
                // 本地文件还原重试回到文件选择，而不是查 iCloud（那可能是另一份存档）。
                value.fileSelectionRequested = true
                icloud = value
            }
        }
    }

    /// includeHidden 只能由视图在明确提示范围并通过设备身份验证后传入 true。
    func backupToICloud(includeHidden: Bool = false) {
        runICloud(.backup, .connecting, detail: includeHidden ? "范围：整库，明确包含隐藏书。正在定位 iCloud Drive…" : "范围：仅非隐藏书。正在定位 iCloud Drive…") { [self] id in
            guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
            let captured = owner, rows = entries.filter { $0.local && (includeHidden || !$0.isHidden) }
            guard !rows.isEmpty else { throw ReaderError.message("所选范围内没有可备份的本机书籍。") }
            let store = try await Task.detached(priority: .utility) { try ICloudBackupStore.connected() }.value
            try Task.checkCancellation()
            step(id, .readingLocal, completed: 0, total: rows.count, detail: "逐本读取、校验并压缩；不会生成整库 JSON 副本。")
            let progress = reporter(id, .readingLocal)
            let url = try await Task.detached(priority: .utility) {
                try store.save(owner: captured, rows: rows, disk: disk, progress: progress)
            }.value
            watchUpload(url)
            return "已把所选范围的 \(rows.count) 本书及进度、书签逐书写入新快照。上传由系统在后台进行，见下方上传状态。"
        }
    }

    enum LibraryExportFormat: Sendable { case stream, legacyJSON }
    /// 本地整库导出与 iCloud 共用分书流式格式。默认旧 JSON 仅为既有调用源码兼容；界面显式选择 stream。
    func makeLibraryExportFile(includeHidden: Bool = false, format: LibraryExportFormat = .legacyJSON) async throws -> URL {
        try requireWritableLibrary()
        guard !busy else { throw ReaderError.message("请等待当前任务完成后再导出。") }
        guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
        let rows = entries.filter { $0.local && (includeHidden || !$0.isHidden) }
        guard !rows.isEmpty else { throw ReaderError.message("所选范围内没有可导出的本机书籍。") }
        busy = true; activity = "正在逐书生成本机导出…"; activeBookWrites += 1
        defer { busy = false; activity = ""; activeBookWrites -= 1 }
        let capturedOwner = owner
        // 保持既有临时文件清理约定（扩展名 json）；内容格式由魔数识别，不依赖扩展名。
        let destination = ExportedBook.temporaryURL(prefix: "TingyeLibrary")
        do {
            return try await Task.detached(priority: .utility) {
                if format == .stream {
                    return try ICloudBackupStore.export(owner: capturedOwner, rows: rows, disk: disk, destination: destination)
                }
                var items: [ICloudArchive.Item] = []
                for row in rows {
                    let book = try disk.read(row.id), attachment = try disk.backupAttachment(for: book)
                    items.append(.init(packet: .init(book: book, progress: row.progress), bookmarks: row.bookmarks,
                                       group: row.group, hidden: row.hidden, highlights: row.highlights,
                                       listeningProgress: row.listeningProgress, lastReadAt: row.lastReadAt,
                                       epubAttachment: attachment))
                }
                try Integrity.encoder().encode(ICloudArchive(owner: capturedOwner, books: items)).write(to: destination, options: .atomic)
                return destination
            }.value
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    func refreshUploadStatus() { if let url = backupUpload?.url { watchUpload(url) } }
    private func watchUpload(_ url: URL) {
        uploadTask?.cancel()
        backupUpload = ICloudUploadStatus(url: url)
        uploadTask = Task { [weak self] in
            for attempt in 0..<45 {
                if attempt > 0 { do { try await Task.sleep(for: .seconds(2)) } catch { return } }
                let result = await Task.detached(priority: .utility) { Result { try ICloudBackupStore(root: url).uploadState(url) } }.value
                guard let self, self.backupUpload?.url == url, !Task.isCancelled else { return }
                var status = ICloudUploadStatus(url: url, checkedAt: Date())
                switch result {
                case .success(.notUbiquitous): status.state = .notUbiquitous
                case .success(.waiting): status.state = .waiting
                case .success(.uploading): status.state = .uploading
                case .success(.uploaded): status.state = .uploaded
                case .success(.failed(let reason)): status.state = .failed(reason)
                case .failure(let error): status.state = .failed("无法查询上传状态（\(error.localizedDescription)）")
                }
                status.paused = attempt == 44 && !status.settled
                self.backupUpload = status
                if status.settled { return }
            }
        }
    }

    func readLatestICloudBackup() {
        runICloud(.restore, .connecting, detail: "正在定位你的 iCloud Drive 容器…") { [self] id in
            pendingRestore = nil
            let captured = owner
            let store = try await Task.detached(priority: .utility) { try ICloudBackupStore.connected() }.value
            try Task.checkCancellation()
            step(id, .finding, detail: "在 iCloud Drive「听页/Backups」中查找最新快照。")
            guard let (sourceOwner, url) = try await Task.detached(priority: .utility, operation: { try store.latestSnapshotAcrossOwners() }).value else {
                throw ReaderError.message("当前书架没有 iCloud 备份。如刚换设备，iCloud Drive 可能尚未同步完文件列表，请稍后重试。")
            }
            var waited = 0
            while true {
                let state = try await Task.detached(priority: .utility) { try store.downloadState(url, owner: sourceOwner, request: waited == 0) }.value
                try Task.checkCancellation()
                if state == .ready { break }
                if case .failed(let reason) = state { throw ReaderError.message("iCloud 下载备份失败：\(reason)。请检查网络后重试。") }
                if waited >= Self.downloadWaitSeconds { throw ReaderError.message("备份仍未下载完成，请保持联网后重试。") }
                if waited == 0 { step(id, .downloading, detail: "iCloud 正在下载备份，可以离开此页面。") }
                try await Task.sleep(for: .seconds(1)); waited += 1
            }
            step(id, .reading, detail: "读取轻量备份清单。")
            step(id, .validating, detail: "逐本读取并校验；新格式不会在内存保留全库书籍。")
            let validation = reporter(id, .validating)
            let pending = try await Task.detached(priority: .utility) {
                try store.prepare(url, owner: sourceOwner, progress: validation)
            }.value
            try Task.checkCancellation()
            pendingRestore = pending
            let provenance = sourceOwner == captured ? "" : "该备份来自旧账号目录，还原后归入当前书架。"
            step(id, .confirming, detail: "来源：iCloud Drive。备份有效：\(pending.createdAt.formatted()) · \(pending.bookCount) 本书。\(provenance)确认后才会改动本机书架。")
            return nil
        }
    }
    /// 新格式先复制到应用临时目录，确认期间不再依赖安全作用域；取消、失败和完成都会清理。
    func prepareRestoreFromFile(_ url: URL) {
        runICloud(.restore, .reading, detail: "正在读取所选备份的轻量清单…", source: .file(url)) { [self] id in
            pendingRestore = nil
            step(id, .validating, detail: "逐本校验；旧 JSON 使用兼容解码，大型书库建议改用新版分书导出。")
            let validation = reporter(id, .validating)
            let pending = try await Task.detached(priority: .utility) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    if try ICloudBackupStore.isStream(url) {
                        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("TingyeRestore-\(UUID().uuidString).tybackup")
                        try FileManager.default.copyItem(at: url, to: temporary)
                        do { return try ICloudBackupStore.pendingArchive(at: temporary, owner: nil, temporary: true, progress: validation) }
                        catch { try? FileManager.default.removeItem(at: temporary); throw error }
                    }
                    return try ICloudBackupStore.pendingArchive(at: url, owner: nil, progress: validation)
                } catch is DecodingError {
                    throw ReaderError.message("所选文件无法解析，可能不是听页的备份文件或已损坏，本机书架未更改。")
                } catch let error as CocoaError where error.code == .fileReadCorruptFile {
                    throw ReaderError.message("所选文件无法解析，可能不是听页的备份文件或已损坏，本机书架未更改。")
                }
            }.value
            do { try Task.checkCancellation() } catch { pending.cleanupTemporary(); throw error }
            pendingRestore = pending
            step(id, .confirming, detail: "来源：本机文件「\(url.lastPathComponent)」。备份有效：\(pending.createdAt.formatted()) · \(pending.bookCount) 本书。确认后才会改动本机书架。")
            return nil
        }
    }
    func cancelPendingRestore() {
        guard let pending = pendingRestore else { return }
        pending.cleanupTemporary(); pendingRestore = nil
        if let value = icloud, value.stage == .confirming { step(value.id, .cancelled, detail: "未还原，本机书架未更改。") }
    }
    enum RestoreProgressPolicy: Equatable { case useBackup, keepNewest }
    func restoreICloud(_ archive: ICloudArchive, progressPolicy: RestoreProgressPolicy = .useBackup) {
        restoreICloud(PendingRestore(archive: archive), progressPolicy: progressPolicy)
    }
    func restoreICloud(_ pending: PendingRestore, progressPolicy: RestoreProgressPolicy = .useBackup) {
        pendingRestore = nil
        let source = icloud?.restoreSource ?? .icloud
        if let value = icloud, value.stage == .confirming { icloud = nil }
        runICloud(.restore, .restoring, detail: "逐本读取并在临时目录暂存，成功后才替换本机书库。", source: source) { [self] id in
            defer { pending.cleanupTemporary() }
            guard let disk else { throw ReaderError.message("本机书架尚未就绪。") }
            let captured = owner
            let rows = try await beginLibraryRestore()
            var restored: [ShelfEntry]?
            defer { endLibraryRestore(restored) }
            step(id, .restoring, completed: 0, total: pending.bookCount)
            let progress = reporter(id, .restoring)
            let replacing: @Sendable () -> Void = { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.step(id, .replacing, detail: "正在替换本机书库。") } }
            }
            do {
                restored = try await Task.detached(priority: .userInitiated) {
                    try await disk.restore(pending, owner: captured, entries: rows, progress: progress, willReplace: replacing)
                }.value
            } catch { throw ReaderError.message("\(error.localizedDescription)\n还原未完成，本机书架保持原样。") }
            step(id, .reloading, detail: "重新载入书架。")
            if progressPolicy == .useBackup { sync.protectRestoredPositions(pending.bookIDs) }
            else { sync.releaseRestoredPositions(pending.bookIDs) }
            let note = sync.enabled && progressPolicy == .useBackup ? "若 iCloud 上有更新的位置，这些书会先保留备份位置，继续阅读后再同步。" : ""
            return "已还原 \(pending.bookCount) 本书的内容、进度与书签，其余书籍保留。" + note
        }
    }

}

/// 进度同步使用的键值存储接口；测试可注入内存实现。
protocol ProgressKeyValueStore: AnyObject {
    func dictionary(forKey key: String) -> [String: Any]?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
    var dictionaryRepresentation: [String: Any] { get }
    func synchronize() -> Bool
}
extension NSUbiquitousKeyValueStore: ProgressKeyValueStore {}

/// 通过 iCloud 键值存储在多台设备间同步每本书的阅读位置：只同步章节与句子位置，不含书籍正文。
/// 云端载荷是不含正文的投影：数字坐标 c/p/t、locatorVersion/revision，以及去掉 text 摘句后
/// 只剩资源路径与数字偏移的定位标识；文本锚点（quote/before/after）与摘句只留在本机。
/// 书籍 ID 在各设备导入时随机生成，因此用规范化的书名、作者与格式作为跨设备指纹（不含章数，删并章节后仍能匹配）；
/// 应用远端进度前校验章节不越界。同时读写旧版（含章数）的键，兼容已安装的旧版本。
/// 时间戳采用混合逻辑时钟：本机写入时间不早于已见过的远端时间 + 1，避免设备时钟偏差导致新操作被判为旧。
/// 状态只记录本机能确知的事实：本机提交给系统、收到系统推送的变化、本机合并结果与错误；
/// 系统不会告知何时上传完成或另一台设备何时收到。
@MainActor
final class ProgressSync: ObservableObject {
    static let enabledKey = "sync.progress"
    static let clockKey = "sync.progress.clock"
    /// 新旧键共用此前缀，变化通知与容量裁剪同时覆盖两者。
    private static let prefix = "progress."
    private static let fingerprintPrefix = "progress.v2."
    private static let identityPrefix = "progress.v3.content."
    private static let tombstonePrefix = "progress.tombstone."
    private static let limit = 900
    static let unavailableMessage = "无法访问 iCloud 键值存储（可能未登录 Apple 账号、iCloud 已关闭或签名缺少权限）。阅读位置仍保存在本机。"
    struct Summary: Equatable { var title: String; var symbol: String; var detail: String; var problem: Bool }

    @Published private(set) var accountAvailable: Bool
    @Published private(set) var lastCommit: Date?
    @Published private(set) var lastCommitCount = 0
    @Published private(set) var lastReceived: Date?
    @Published private(set) var lastReceivedCount = 0
    @Published private(set) var lastApplied = 0
    @Published private(set) var lastKept = 0
    @Published private(set) var lastChecked: Date?
    @Published private(set) var lastError: String?
    private let store: ProgressKeyValueStore
    private let defaults: UserDefaults
    private let account: () -> Bool
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    /// 收到推送后，下一次合并的结果归属于这次推送。
    private var awaitingMerge = false
    var enabled: Bool { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }

    init(store: ProgressKeyValueStore = NSUbiquitousKeyValueStore.default, defaults: UserDefaults = .standard,
         account: @escaping () -> Bool = { FileManager.default.ubiquityIdentityToken != nil }) {
        self.store = store; self.defaults = defaults; self.account = account
        accountAvailable = account()
    }
    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// 旧指纹 API 保持源码与既有测试兼容；实际同步优先使用 syncKey。
    static func key(_ entry: ShelfEntry) -> String { oldFingerprintKey(entry) }
    static func syncKey(_ entry: ShelfEntry) -> String {
        if let identity = entry.contentIdentity?.lowercased(), identity.count == 64, identity.allSatisfy(\.isHexDigit) {
            return identityPrefix + digest("content\u{1}" + identity)
        }
        return oldFingerprintKey(entry)
    }
    private static func oldFingerprintKey(_ entry: ShelfEntry) -> String {
        fingerprintPrefix + digest([entry.title, entry.author, entry.format].map(normalized).joined(separator: "\u{1}"))
    }
    private static func tombstoneKeys(_ entry: ShelfEntry) -> [String] {
        let bases = [syncKey(entry), legacyKey(entry), oldFingerprintKey(entry)]
        return Array(Set(bases.map { tombstonePrefix + $0 })).sorted()
    }
    /// build 61 及更早版本使用的键（含章数、不做规范化）。
    static func legacyKey(_ entry: ShelfEntry) -> String {
        prefix + digest([entry.title, entry.author, entry.format, String(entry.chapterCount)].joined(separator: "\u{1}"))
    }
    /// 去掉所有空白，统一大小写与全半角。
    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }))
    }
    private static func digest(_ source: String) -> String {
        SHA256.hash(data: Data(source.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
    /// 已见过的最大远端（及本机写入）时间戳，持久保存。
    private(set) var clock: Double {
        get { defaults.double(forKey: Self.clockKey) }
        set { defaults.set(newValue, forKey: Self.clockKey) }
    }
    private func observe(_ time: Double) { if time.isFinite, time > clock { clock = time } }
    /// 本机新进度的时间戳：max(当前时间, 已见远端最大时间 + 1)。
    func stamp(now: Double = ReadingProgress.now) -> Double {
        let value = max(now, clock + 1)
        clock = value
        return value
    }
    func start(onChange: @escaping @MainActor @Sendable () -> Void) {
        if observers.isEmpty {
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main) { note in
                let reason = (note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? NSNumber)?.intValue
                let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
                MainActor.assumeIsolated { [weak self] in if self?.receive(reason: reason, keys: keys) == true { onChange() } }
            })
            observers.append(center.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { [weak self] in self?.synchronize(); onChange() }
            })
        }
        sanitizeLegacyPayloads()
        synchronize()
    }
    /// 升级清理：历史版本可能把摘句（anchor / locator.text）写入云端。
    /// 逐键重写为不含正文的投影，保留数字坐标与时间戳；只移除正文，不新增位置。
    private func sanitizeLegacyPayloads() {
        for (key, raw) in store.dictionaryRepresentation where key.hasPrefix(Self.prefix) {
            guard var value = raw as? [String: Any] else { continue }
            var changed = false
            if value.removeValue(forKey: "anchor") != nil { changed = true }
            if let string = value["locator"] as? String, string.utf8.count <= Self.locatorByteLimit,
               let data = string.data(using: .utf8), let locator = try? JSONDecoder().decode(JSONValue.self, from: data),
               let stripped = Self.cloudLocator(locator), stripped != locator,
               let encoded = try? Integrity.encoder().encode(stripped), let text = String(data: encoded, encoding: .utf8) {
                value["locator"] = text; changed = true
            }
            if let time = (value["t"] as? NSNumber)?.doubleValue { observe(time) }
            if changed { store.set(value, forKey: key) }
        }
    }
    /// 处理系统推送的外部变化，返回是否需要合并。
    @discardableResult func receive(reason: Int?, keys: [String]) -> Bool {
        switch reason {
        case NSUbiquitousKeyValueStoreQuotaViolationChange:
            lastError = "iCloud 键值存储空间已满，部分阅读位置可能无法同步。"
            return false
        case NSUbiquitousKeyValueStoreAccountChange:
            accountAvailable = account(); lastError = nil
            return true
        default:
            let count = keys.filter { $0.hasPrefix(Self.prefix) }.count
            guard count > 0 else { return false }
            lastReceived = Date(); lastReceivedCount = count
            lastApplied = 0; lastKept = 0; awaitingMerge = true
            return true
        }
    }
    /// 让系统同步内存与磁盘中的键值。返回 true 只代表本机可访问键值存储，不代表已上传。
    @discardableResult func synchronize() -> Bool {
        accountAvailable = account()
        guard enabled else { return true }
        if store.synchronize() {
            if lastError == Self.unavailableMessage { lastError = nil }
            return true
        }
        lastError = Self.unavailableMessage
        return false
    }
    func refreshAccount() { accountAvailable = account() }
    /// 还原后一段时间内保留本机（备份）位置的书：id → 保护截止时间戳（毫秒），持久保存，重启后仍有效。
    static let restoreProtectedKey = "sync.progress.restoreProtected"
    static let restoreProtectionDuration: Double = 30 * 24 * 60 * 60 * 1000
    private var restoreProtected: [String: Double] {
        get { defaults.dictionary(forKey: Self.restoreProtectedKey) as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: Self.restoreProtectedKey) }
    }
    /// 还原成功后保护受影响书的备份位置；较新的云端位置不会立即覆盖，继续阅读后恢复同步。
    func protectRestoredPositions(_ ids: [String], now: Double = ReadingProgress.now) {
        var next = restoreProtected
        for id in ids { next[id] = now + Self.restoreProtectionDuration }
        restoreProtected = next
    }
    func releaseRestoredPositions(_ ids: [String]) {
        var next = restoreProtected
        for id in ids { next.removeValue(forKey: id) }
        restoreProtected = next
    }
    /// 仍在保护期内的书；顺带清理过期记录。
    func restoreProtectedIDs(now: Double = ReadingProgress.now) -> Set<String> {
        let current = restoreProtected
        let active = current.filter { $0.value > now }
        if active.count != current.count { restoreProtected = active }
        return Set(active.keys)
    }
    /// 本机较新时写入键值存储，返回是否写入（仅提交给系统，不代表已上传）。
    private var pushes = 0
    @discardableResult func push(_ entry: ShelfEntry) -> Bool {
        guard enabled, entry.local, entry.progress.updatedAt > 0 else { return false }
        let primary = Self.syncKey(entry)
        // 墓碑独立于进度键：旧客户端即使重写旧键，也无法覆盖它。主动继续阅读会产生更新的时间戳。
        let deletion = Self.tombstoneKeys(entry).compactMap { tombstone(key: $0, for: primary) }.max() ?? 0
        guard entry.progress.updatedAt > deletion else { return false }
        if let old = remote(entry), old.updatedAt >= entry.progress.updatedAt { return false }
        var value = Self.payload(entry.progress)
        store.set(value, forKey: primary)
        // 旧键也标明来源内容键；另一台设备即使只装了同名异版，也能识别出不匹配。
        if primary.hasPrefix(Self.identityPrefix) {
            value["contentKey"] = primary
            store.set(value, forKey: Self.oldFingerprintKey(entry))
        }
        store.set(value, forKey: Self.legacyKey(entry))
        observe(entry.progress.updatedAt)
        // 朗读时每句都会推送进度；清理要遍历整个键值存储，每 50 次推送做一次即可（上限 1024 键，余量充足）。
        pushes += 1
        if pushes % 50 == 1 { prune() }
        return true
    }
    func recordCommit(_ count: Int) {
        guard count > 0 else { return }
        lastCommit = Date(); lastCommitCount = count
    }
    /// 删除写入带协议版本与混合逻辑时间的独立墓碑，再清除进度；prune 永不提前清理墓碑。
    func removeProgress(_ entry: ShelfEntry, now: Double = ReadingProgress.now) {
        let time = stamp(now: now)
        let primary = Self.syncKey(entry)
        var value: [String: Any] = ["deleted": true, "v": 1, "t": time]
        if primary.hasPrefix(Self.identityPrefix) { value["contentKey"] = primary }
        for key in Self.tombstoneKeys(entry) { store.set(value, forKey: key) }
        for key in Set([primary, Self.oldFingerprintKey(entry), Self.legacyKey(entry)]) {
            if let old = store.dictionary(forKey: key), !Self.matches(old, primary) { continue }
            store.removeObject(forKey: key)
        }
    }
    private static func matches(_ value: [String: Any], _ primary: String) -> Bool {
        guard primary.hasPrefix(identityPrefix), let origin = value["contentKey"] as? String else { return true }
        return origin == primary
    }
    private func tombstone(key: String, for primary: String) -> Double? {
        guard let value = store.dictionary(forKey: key), Self.matches(value, primary), value["deleted"] as? Bool == true,
              let version = (value["v"] as? NSNumber)?.intValue, version == 1,
              let time = (value["t"] as? NSNumber)?.doubleValue, time.isFinite, time >= 0 else { return nil }
        observe(time)
        return time
    }
    /// 记录一次合并检查。没有收到推送但读到较新的远端进度时，也视为收到更新。
    func recordMerge(applied: Int, kept: Int) {
        lastChecked = Date()
        if awaitingMerge {
            awaitingMerge = false; lastApplied = applied; lastKept = kept
        } else if applied > 0 {
            lastReceived = Date(); lastReceivedCount = applied; lastApplied = applied; lastKept = kept
        }
        if lastError?.hasPrefix("合并") == true { lastError = nil }
    }
    func recordFailure(_ text: String) { lastError = text }
    /// 远端比本机更新且位置不同时返回远端进度。
    func newer(than entry: ShelfEntry) -> ReadingProgress? { newer(than: entry, allowLegacyFingerprint: true) }
    private func newer(than entry: ShelfEntry, allowLegacyFingerprint: Bool) -> ReadingProgress? {
        guard enabled, entry.local, let value = remote(entry, allowLegacyFingerprint: allowLegacyFingerprint), value.updatedAt > entry.progress.updatedAt,
              value.chapter >= 0, value.chapter < max(1, entry.chapterCount), value.position >= 0,
              Self.differs(value, entry.progress) else { return nil }
        return value
    }
    func summary(enabled: Bool) -> Summary {
        if !enabled { return Summary(title: "已关闭", symbol: Icon.syncPaused, detail: "不会提交或应用阅读位置，本机进度不受影响。之前同步到 iCloud 的位置记录会保留。", problem: false) }
        if let lastError { return Summary(title: "同步出错", symbol: Icon.cloudError, detail: lastError, problem: true) }
        if !accountAvailable { return Summary(title: "等待 iCloud", symbol: Icon.cloudDisconnected, detail: "未检测到可用的 iCloud（未登录 Apple 账号或已关闭 iCloud Drive）。阅读位置仍保存在本机，iCloud 可用后自动继续。", problem: true) }
        if lastCommit == nil && lastReceived == nil { return Summary(title: "已开启 · 等待 iCloud", symbol: Icon.cloud, detail: "本次启动尚未与其他设备交换进度。同步由系统在后台进行，到达时间取决于网络与 iCloud，不保证即时。", problem: false) }
        return Summary(title: "已开启", symbol: Icon.cloudSynced, detail: "同步由系统在后台进行，到达时间取决于网络与 iCloud，不保证即时。", problem: false)
    }
    /// 新旧两个键中较新的一条；读到的时间戳计入混合逻辑时钟。
    private func remote(_ entry: ShelfEntry, allowLegacyFingerprint: Bool = true) -> ReadingProgress? {
        let primary = Self.syncKey(entry)
        // 旧版含章数的键同样会碰撞；同名多版本时只信任内容键。
        guard allowLegacyFingerprint || primary.hasPrefix(Self.identityPrefix) else { return nil }
        let keys = allowLegacyFingerprint ? [primary, Self.legacyKey(entry), Self.oldFingerprintKey(entry)] : [primary]
        let values = Set(keys).compactMap { remote(key: $0, for: primary) }
        values.forEach { observe($0.updatedAt) }
        let deletion = Self.tombstoneKeys(entry).compactMap { tombstone(key: $0, for: primary) }.max() ?? 0
        return values.filter { $0.updatedAt > deletion }.max { a, b in
            if a.updatedAt == b.updatedAt { return a.locator == nil && b.locator != nil }
            return a.updatedAt < b.updatedAt
        }
    }
    private func remote(key: String, for primary: String) -> ReadingProgress? {
        guard let value = store.dictionary(forKey: key), Self.matches(value, primary),
              let chapter = (value["c"] as? NSNumber)?.intValue, let position = (value["p"] as? NSNumber)?.intValue,
              let time = (value["t"] as? NSNumber)?.doubleValue, time.isFinite else { return nil }
        var progress = ReadingProgress(chapter: chapter, position: position, updatedAt: time)
        if let string = value["locator"] as? String, string.utf8.count <= Self.locatorByteLimit,
           let data = string.data(using: .utf8), let raw = try? JSONDecoder().decode(JSONValue.self, from: data) {
            // 兼容旧字段：历史值可能带 text 摘句；读取时投影为不含正文的版本，不回填进可上传结构。
            progress.locator = StoredLocator.validated(Self.cloudLocator(raw))
        }
        // 旧版 anchor 字段含原文摘句：不再读回（数字坐标仍兼容），避免经合并/推送再次上传。
        if let revision = value["revision"] as? String, revision.utf8.count <= 256 { progress.publicationRevision = revision }
        progress.locatorVersion = (value["locatorVersion"] as? NSNumber)?.intValue
        return progress
    }
    /// 合并远端阅读进度。`protected` 中正在阅读的书保留本机位置，稍后再合并。
    func merge(_ entries: [ShelfEntry], protected: Set<String>) -> (entries: [ShelfEntry], applied: [String], kept: Int) {
        var next = entries, applied: [String] = [], kept = 0
        // 旧同名指纹只在书架中唯一时可信；同名多版本绝不通过旧键互相迁移。
        let fingerprintCounts = Dictionary(entries.map { Self.oldFingerprintKey($0) }.map { ($0, 1) }, uniquingKeysWith: +)
        for i in next.indices {
            let uniqueLegacy = fingerprintCounts[Self.oldFingerprintKey(next[i])] == 1
            guard let value = newer(than: next[i], allowLegacyFingerprint: uniqueLegacy) else { continue }
            if protected.contains(next[i].id) { kept += 1; continue }
            next[i].progress = value; applied.append(next[i].id)
        }
        return (next, applied, kept)
    }
    /// 本机新位置；与已保存位置相同时返回 nil，避免仅凭新时间戳覆盖其他设备的进度。
    func update(_ entry: ShelfEntry, chapter: Int, position: Int, locator: JSONValue? = nil, revision: String? = nil, now: Double = ReadingProgress.now) -> ReadingProgress? {
        let chapter = max(0, chapter), position = max(0, position)
        if entry.progress.updatedAt > 0, entry.progress.chapter == chapter, entry.progress.position == position,
           locator == nil || (entry.progress.locator == locator && entry.progress.publicationRevision == revision) { return nil }
        // 用户再次主动阅读这本书：解除还原后的本机位置保护，恢复正常同步。
        var protected = restoreProtected
        if protected.removeValue(forKey: entry.id) != nil { restoreProtected = protected }
        return ReadingProgress(chapter: chapter, position: position, updatedAt: stamp(now: now), locator: locator, locatorVersion: locator == nil ? nil : LocatorBridge.version, publicationRevision: revision)
    }
    static let locatorByteLimit = 8 * 1024
    /// 云端定位投影：去掉 text（highlight/before/after 摘句），只留资源路径与数字坐标等匹配标识。
    static func cloudLocator(_ locator: JSONValue?) -> JSONValue? {
        guard var object = locator?.object else { return nil }
        object.removeValue(forKey: "text")
        return .object(object)
    }
    static func payload(_ progress: ReadingProgress) -> [String: Any] {
        var value: [String: Any] = ["c": progress.chapter, "p": progress.position, "t": progress.updatedAt]
        func string<T: Encodable>(_ object: T, limit: Int) -> String? {
            guard let data = try? Integrity.encoder().encode(object), data.count <= limit else { return nil }
            return String(data: data, encoding: .utf8)
        }
        // 先按完整定位器校验与限长（与旧版一致），再投影为不含正文的版本上传。
        if let locator = StoredLocator.validated(progress.locator), string(locator, limit: locatorByteLimit) != nil,
           let cloud = Self.cloudLocator(locator), let encoded = string(cloud, limit: locatorByteLimit) {
            value["locator"] = encoded
            if let version = progress.locatorVersion { value["locatorVersion"] = version }
            if let revision = progress.publicationRevision, revision.utf8.count <= 256 { value["revision"] = revision }
        }
        // 文本锚点（quote/before/after 原文）只留本机，绝不写入云端。
        return value
    }
    static func differs(_ incoming: ReadingProgress, _ local: ReadingProgress) -> Bool {
        if incoming.chapter != local.chapter || incoming.position != local.position { return true }
        // 按不含正文的投影比较：远端没有摘句不算差异，避免覆盖本机的精确定位。
        if let incomingLocator = cloudLocator(incoming.locator) {
            if incomingLocator != cloudLocator(local.locator) || incoming.publicationRevision != local.publicationRevision { return true }
        }
        if let anchor = incoming.anchor, anchor != local.anchor { return true }
        return false
    }
    /// 键值存储最多 1024 个键，超出时丢弃最久未读的书。
    private func prune() {
        let values = store.dictionaryRepresentation
        var total = 0
        let rows = values.compactMap { key, value -> (String, Double, Int)? in
            let size = key.utf8.count + ((try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).count) ?? 64)
            total += size
            guard key.hasPrefix(Self.prefix), !key.hasPrefix(Self.tombstonePrefix) else { return nil }
            return (key, ((value as? [String: Any])?["t"] as? NSNumber)?.doubleValue ?? 0, size)
        }
        var count = rows.count
        for (key, _, size) in rows.sorted(by: { $0.1 < $1.1 }) {
            guard count > Self.limit || total > 768 * 1024 else { break }
            store.removeObject(forKey: key); total -= size; count -= 1
        }
    }
}

extension AppModel {
    /// 合并其他设备更新的进度，并补推本机较新的进度。正在阅读或朗读中的书不被打断。
    func pullProgress() {
        guard !restoringLibrary, sync.enabled else { return }
        var protected = Set<String>()
        if let id = selectedBook?.id { protected.insert(id) }
        // 还原后受保护的书保留本机（备份）位置，直到继续阅读或保护到期。
        protected.formUnion(sync.restoreProtectedIDs())
        let (next, applied, kept) = sync.merge(entries, protected: protected)
        if !applied.isEmpty {
            guard disk != nil else { sync.recordFailure("合并其他设备的阅读进度失败：本机书架尚未就绪。"); return }
            do { try saveCatalogTransaction(next) }
            catch { sync.recordFailure("合并其他设备的阅读进度失败：" + error.localizedDescription); return }
            entries = next
            // 听书位置独立保存；合并阅读位置不打断正在播放或暂停的声音。
        }
        sync.recordMerge(applied: applied.count, kept: kept)
        sync.recordCommit(entries.reduce(0) { $0 + (sync.push($1) ? 1 : 0) })
    }
    func refreshProgressSync() { sync.synchronize(); pullProgress() }
}

struct ICloudBackupView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(ProgressSync.enabledKey) private var syncProgress = true
    @State private var export: ExportedBook?
    @State private var importingRestore = false
    private enum BackupAction { case icloud, file }
    @State private var backupAction: BackupAction?
    @State private var authorizingBackup = false
    private var localBookCount: Int { model.entries.filter(\.local).count }
    private var hiddenBookCount: Int { model.entries.filter { $0.local && $0.isHidden }.count }
    private func beginBackup(_ action: BackupAction, includeHidden: Bool) {
        guard !authorizingBackup else { return }
        Task {
            authorizingBackup = true; defer { authorizingBackup = false }
            if includeHidden {
                // 认证取消、失败或任务取消时，在任何读取与临时文件创建之前返回。
                guard await PrivacyLock.authenticate(reason: "导出包含隐藏书的整库备份"), !Task.isCancelled else { return }
            }
            switch action {
            case .icloud: model.backupToICloud(includeHidden: includeHidden)
            case .file:
                do { export = ExportedBook(url: try await model.makeLibraryExportFile(includeHidden: includeHidden, format: .stream)) }
                catch { model.message = error.localizedDescription }
            }
        }
    }
    private var restoreSourceText: String {
        switch model.icloud?.restoreSource ?? .icloud {
        case .icloud: return "iCloud Drive"
        case .file(let url): return "本机文件「\(url.lastPathComponent)」"
        }
    }

    var body: some View {
        SettingsPage(title: "安心保管你的书", detail: "原书、进度与摘记一起备份；阅读进度可独立同步。") {
            if localBookCount == 0 {
                EmptyState(title: "还没有本机书籍可备份", detail: "先导入书籍，或从已有备份恢复。")
            }
            if model.restoringLibrary {
                EmptyState(title: "正在恢复书库", detail: "恢复完成前暂时不能修改书库，请保持应用开启。", state: .loading)
            }
            if let transfer = model.icloud {
                SettingsGroup(title: "当前操作") { ICloudTransferCard(transfer: transfer) }
            }
            SettingsGroup(title: "保存当前书库", footer: "把整库导成一个文件（与 iCloud 备份相同的归档格式），可存到「文件」或发到其他设备留存。") {
                HairlineRow(title: "本机可备份书籍", value: "\(localBookCount) 本", symbol: Icon.shelf)
                HairlineRow(showsDivider: false) {
                    TextButton("导出整库到文件") { backupAction = .file }
                    .disabled(model.busy || localBookCount == 0)
                    .accessibilityIdentifier("icloud.exportLibrary")
                }
            }
            if let upload = model.backupUpload {
                PaperCard {
                    VStack(alignment: .leading, spacing: Theme.space2) {
                        ICloudUploadRow(status: upload)
                        if !upload.settled || upload.paused {
                            Button { model.refreshUploadStatus() } label: { Label("刷新上传状态", systemImage: Icon.refresh) }
                                .buttonStyle(TextButtonStyle())
                        }
                    }
                }
            }
            SettingsGroup(title: "恢复书库", footer: "先查看备份日期与书籍数量。确认还原后，会替换对应书籍的内容、进度与书摘，其余书籍保留。从文件恢复可选择此前「导出整库到文件」保存的归档文件，同样先确认再还原。") {
                HairlineRow {
                    TextButton("查找并查看最新备份") { model.readLatestICloudBackup() }
                        .disabled(model.busy).accessibilityIdentifier("icloud.restore")
                }
                HairlineRow(showsDivider: false) {
                    TextButton("从文件恢复") { importingRestore = true }
                        .disabled(model.busy).accessibilityIdentifier("icloud.restoreFromFile")
                }
            }
            SettingsGroup(title: "自动同步") {
                HairlineRow(showsDivider: false) {
                    Toggle(isOn: $syncProgress) {
                        VStack(alignment: .leading, spacing: Theme.space1) {
                            Text("自动同步阅读进度").font(Theme.sans(16))
                            Text("只同步章节与句子位置，不含书籍正文").font(Theme.sans(13)).foregroundStyle(Theme.ink3)
                        }
                    }.tint(Theme.accent)
                }
            }
            ProgressSyncStatusRows(sync: model.sync, enabled: syncProgress)
            if syncProgress {
                SecondaryButton("立即检查进度同步") { model.refreshProgressSync() }
                    .accessibilityIdentifier("icloud.sync.check")
            }
            VStack(alignment: .leading, spacing: Theme.space2) {
                Text("手动备份包含已下载书籍、阅读进度、书签和书摘笔记，每次保存独立副本；不包含语音密钥与阅读统计。")
                Text("备份写入后由系统上传，上传完成不代表其他设备已下载。自动同步要求同一 Apple 账号，且两台设备都有相同的书籍；到达时间由系统和网络决定。")
            }.font(Theme.sans(13)).foregroundStyle(Theme.ink3)
        }
        .navigationTitle("备份与同步")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            Button("立即备份到 iCloud") { backupAction = .icloud }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.busy || localBookCount == 0)
                .accessibilityIdentifier("icloud.backup")
                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space3)
                .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity).background(Theme.bg)
        }
        .sheet(item: $export) { ShareSheet(items: [$0.url], onFinish: { $0.removeTemporaryFile() }) }
        .confirmationDialog("明确备份范围", isPresented: Binding(get: { backupAction != nil }, set: { if !$0 { backupAction = nil } }), titleVisibility: .visible) {
            Button("仅非隐藏书（\(localBookCount - hiddenBookCount) 本）") {
                if let action = backupAction { beginBackup(action, includeHidden: false) }
            }
            if hiddenBookCount > 0 {
                Button("整库含隐藏书（\(localBookCount) 本），验证身份") {
                    if let action = backupAction { beginBackup(action, includeHidden: true) }
                }
            }
            Button("取消", role: .cancel) { backupAction = nil }
        } message: {
            Text(hiddenBookCount > 0 ? "选择含隐藏书时会先验证设备身份；取消或验证失败不会读取或生成备份。普通备份不会包含 \(hiddenBookCount) 本隐藏书。" : "当前 \(localBookCount) 本均为非隐藏书。备份包含原文、进度、书签与书摘。")
        }
        .fileImporter(isPresented: $importingRestore, allowedContentTypes: [UTType.json, .data], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { model.prepareRestoreFromFile(url) }
            case .failure(let error): model.message = error.localizedDescription
            }
        }
        .onAppear { model.sync.refreshAccount() }
        .onChange(of: syncProgress) { _, on in if on { model.refreshProgressSync() } }
        .onChange(of: model.icloud?.fileSelectionRequested ?? false) { _, requested in
            // 本地文件还原失败后的重试：重新打开文件选择器，而不是查 iCloud。
            if requested {
                model.icloud?.fileSelectionRequested = false
                importingRestore = true
            }
        }
        .confirmationDialog("还原备份并替换对应书籍？", isPresented: Binding(get: { model.pendingRestore != nil }, set: { if !$0 { model.cancelPendingRestore() } }), titleVisibility: .visible) {
            Button("使用备份位置（继续阅读前不受较新云位置覆盖）", role: .destructive) {
                guard let archive = model.pendingRestore else { return }
                model.restoreICloud(archive, progressPolicy: .useBackup)
            }
            Button("保留各设备较新位置", role: .destructive) {
                guard let archive = model.pendingRestore else { return }
                model.restoreICloud(archive, progressPolicy: .keepNewest)
            }
            Button("取消，保留本机书库", role: .cancel) { model.cancelPendingRestore() }
        } message: {
            if let pending = model.pendingRestore {
                let conflict = syncProgress ? "\n请选择进度策略：「使用备份位置」会保护到继续阅读；「保留各设备较新位置」会立即按时间戳合并。" : "\n同步当前关闭，将使用备份中的位置。"
                Text("来源：\(restoreSourceText)\n备份日期：\(pending.createdAt.formatted())\n包含 \(pending.bookCount) 本书。还原将替换相同标识书籍的内容、进度、书签与书摘笔记，其余书籍保留。" + conflict)
            }
        }
    }

}

/// 阶段清单外壳：白页细线留白、电台左侧刻度、红框直角粗框、雾紫胶囊浮层。
private struct TransferStepsSkin: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.vertical, Theme.space2)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.hairline).accessibilityHidden(true) }
    }
}

/// 手动备份 / 还原的阶段清单、真实计数与操作按钮。
private struct ICloudTransferCard: View {
    @EnvironmentObject var model: AppModel
    let transfer: ICloudTransfer
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            EmptyState(title: transfer.title, detail: transfer.activity,
                       state: transfer.stage == .failed ? .error : transfer.running ? .loading : transfer.stage == .done ? .success : .empty,
                       badge: transfer.countText)
            if let fraction = transfer.fraction, transfer.running {
                ProgressLine(value: fraction, track: Theme.surface2, tint: Theme.accent, height: Theme.progressHeight).accessibilityLabel(transfer.activity)
            } else if transfer.running {
                Text("此步骤无法预估进度").font(.caption).foregroundStyle(Theme.ink3)
            }
            VStack(alignment: .leading, spacing: Theme.space2) {
                ForEach(Array(transfer.steps.enumerated()), id: \.offset) { _, stage in
                    let state = stepState(stage)
                    HStack(spacing: Theme.space2) {
                        ThemeIcon(symbol: state.symbol, size: 18).foregroundStyle(state.tint).frame(width: 18)
                        Text(ICloudTransfer.title(stage, transfer.kind)).font(.subheadline).foregroundStyle(state.pending ? Theme.ink3 : Theme.ink)
                    }.accessibilityElement(children: .combine)
                }
            }
            .modifier(TransferStepsSkin())
            if !transfer.detail.isEmpty {
                Text(transfer.detail).font(Theme.sans(14)).foregroundStyle(transfer.stage == .failed ? Theme.danger : Theme.ink3)
                    .padding(Theme.space2).background(transfer.stage == .failed ? Theme.dangerSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.radiusSmall))
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            HStack(spacing: Theme.space4) {
                if transfer.running && transfer.cancellable {
                    Button("取消本次操作") { model.cancelICloud() }.frame(minHeight: Theme.iconButtonSize)
                }
                if transfer.stage == .failed || transfer.stage == .cancelled {
                    Button("重新尝试") { model.retryICloud() }.frame(minHeight: Theme.iconButtonSize).disabled(model.busy)
                }
                if transfer.finished {
                    Button("收起状态") { model.dismissICloudStatus() }.frame(minHeight: Theme.iconButtonSize).foregroundStyle(Theme.ink2)
                }
            }
            .buttonStyle(.borderless).font(.subheadline.weight(.medium))
        }
        .padding(.vertical, Theme.space1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("icloud.transfer")
    }
    private func stepState(_ stage: ICloudTransfer.Stage) -> (symbol: String, tint: Color, pending: Bool) {
        let steps = transfer.steps
        guard let index = steps.firstIndex(of: stage) else { return (Icon.markUnread, Theme.ink3, true) }
        let current = steps.firstIndex(of: transfer.lastActive) ?? (transfer.stage == .confirming ? steps.count : 0)
        if transfer.stage == .done || transfer.stage == .confirming || index < current { return (Icon.selection(true), Theme.ink, false) }
        if index == current {
            switch transfer.stage {
            case .failed: return (Icon.stepFailed, Theme.danger, false)
            case .cancelled: return (Icon.transferCancelled, Theme.ink3, false)
            default: return (Icon.stepInProgress, Theme.clayDeep, false)
            }
        }
        return (Icon.markUnread, Theme.ink3, true)
    }
}

private struct ICloudUploadRow: View {
    let status: ICloudUploadStatus
    private var state: EmptyState.State {
        switch status.state {
        case .checking, .waiting, .uploading: return status.paused ? .empty : .loading
        case .uploaded: return .success
        case .notUbiquitous: return .empty
        case .failed: return .error
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            EmptyState(title: "上传状态", detail: status.text, state: state)
            if let checked = status.checkedAt {
                HairlineRow(showsDivider: false) {
                    Text("查询于 " + checked.formatted(date: .omitted, time: .standard))
                        .font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink3)
                }
            }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("icloud.upload")
    }
}

/// 自动同步状态：只展示本机确知的事实。
private struct ProgressSyncStatusRows: View {
    @ObservedObject var sync: ProgressSync
    let enabled: Bool
    var body: some View {
        let summary = sync.summary(enabled: enabled)
        VStack(alignment: .leading, spacing: Theme.space3) {
            HStack(alignment: .top, spacing: Theme.space3) {
                ThemeIcon(symbol: summary.symbol, size: 24).foregroundStyle(summary.problem ? Theme.danger : Theme.ink).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.space1) {
                    Text("同步状态").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                    SealBadge(text: summary.title, color: summary.problem ? Theme.danger : Theme.clayDeep,
                              background: summary.problem ? Theme.dangerSoft : Theme.claySoft)
                    Text(summary.detail).font(.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("icloud.sync.status")
            if enabled {
                DisclosureGroup("同步详情") {
                    VStack(alignment: .leading, spacing: Theme.space3) {
                        row("最近本机提交", sync.lastCommit.map { "\(time($0)) · \(sync.lastCommitCount) 本 · 已交给系统，上传时间由 iCloud 决定" } ?? "本次启动尚未提交")
                        row("最近收到更新", sync.lastReceived.map { received($0) } ?? "本次启动尚未收到其他设备的更新")
                    }
                    .padding(.top, Theme.space2).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption).tint(Theme.ink2)
            }
        }
        .paperPanel()
    }
    private func received(_ date: Date) -> String {
        var text = "\(time(date)) · \(sync.lastReceivedCount) 条变化"
        if sync.lastApplied > 0 { text += " · 已应用 \(sync.lastApplied) 本" }
        if sync.lastKept > 0 { text += " · \(sync.lastKept) 本正在阅读或朗读，保留本机位置" }
        return text
    }
    private func time(_ date: Date) -> String { date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened) }
    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.space1) {
            Text(L(title)).font(.caption).foregroundStyle(Theme.ink3)
            Text(L(value)).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
}

import Foundation
import CLibarchive

/// libarchive 3.7.7（BSD-2-Clause，Vendor/Libarchive）读取封装：
/// RAR/RAR5/7z/压缩 tar 等漫画包（CBR/CB7）与 tar.bz2 语音包解包。
/// 两遍式：先扫头建路径索引，取数据时只驻留请求页，内存与包大小无关。
final class LibarchiveReader {
    private let url: URL

    init(url: URL) throws {
        self.url = url
        _ = try listPaths() // 打开即验证格式可读，损坏给明确报错
    }

    private static func archiveError(_ a: OpaquePointer) -> String {
        if let c = archive_error_string(a) { return String(cString: c) }
        return "未知归档错误"
    }

    private func withArchive<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        guard let a = archive_read_new() else { throw ReaderError.message("无法创建归档读取器。") }
        defer { archive_read_free(a) }
        archive_read_support_format_all(a)
        archive_read_support_filter_all(a)
        guard archive_read_open_filename(a, url.path, 64 * 1024) == ARCHIVE_OK else {
            throw ReaderError.message("无法打开压缩包：\(Self.archiveError(a))")
        }
        return try body(a)
    }

    /// next_header 会跳过上一条目未读的数据；只有 EOF 才是正常结束。
    private static func nextEntry(_ a: OpaquePointer) throws -> OpaquePointer? {
        var entry: OpaquePointer?
        let status = archive_read_next_header(a, &entry)
        if status == ARCHIVE_EOF { return nil }
        guard status == ARCHIVE_OK, let entry else {
            throw ReaderError.message("读取压缩包目录失败：\(archiveError(a))")
        }
        return entry
    }

    /// 不按不可信的声明尺寸预分配；读到条目结束以检查尾部错误和实际长度。
    private static func readEntry(_ a: OpaquePointer, entry: OpaquePointer, limit: Int) throws -> Data {
        let expected = archive_entry_size_is_set(entry) != 0 ? archive_entry_size(entry) : nil
        if let expected, expected < 0 || expected > Int64(limit) {
            throw ReaderError.message("压缩包条目尺寸异常或超过安全上限。")
        }
        var data = Data()
        var chunk = Data(count: 64 * 1024)
        while true {
            let count = chunk.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                archive_read_data(a, buffer.baseAddress, buffer.count)
            }
            guard count >= 0 else { throw ReaderError.message("读取压缩包失败：\(archiveError(a))") }
            if count == 0 { break }
            guard count <= limit - data.count else { throw ReaderError.message("压缩包解压内容超过安全上限。") }
            data.append(chunk.prefix(Int(count)))
        }
        if let expected, expected != Int64(data.count) { throw ReaderError.message("压缩包条目已损坏或被截断。") }
        return data
    }

    /// 归档内普通文件路径（原始顺序）。
    func listPaths() throws -> [String] {
        try withArchive { a in
            var paths: [String] = []
            while let entry = try Self.nextEntry(a) {
                if archive_entry_filetype(entry) == mode_t(0o100000) /* AE_IFREG */, let c = archive_entry_pathname(entry) {
                    paths.append(String(cString: c))
                }
            }
            return paths
        }
    }

    /// 按路径批量取数据；缺失路径抛「压缩书籍缺少资源」（与 SafeArchive 语义对齐）。
    func data(for paths: [String]) throws -> [String: Data] {
        let wanted = Set(paths)
        return try withArchive { a in
            var out: [String: Data] = [:]
            var remaining = 512 * 1024 * 1024
            while out.count < wanted.count, let entry = try Self.nextEntry(a) {
                guard let c = archive_entry_pathname(entry) else { continue }
                let name = String(cString: c)
                guard wanted.contains(name), out[name] == nil, archive_entry_filetype(entry) == mode_t(0o100000) /* AE_IFREG */ else { continue }
                let data = try Self.readEntry(a, entry: entry, limit: min(remaining, 256 * 1024 * 1024))
                remaining -= data.count
                out[name] = data
            }
            guard out.count == wanted.count else { throw ReaderError.message("压缩书籍缺少资源") }
            return out
        }
    }

    /// 解包 tar.bz2/zip 等到目录（语音包等）。拒绝绝对路径与 `..` 防穿越；同名先到先得。
    static func extract(url: URL, to dest: URL) throws {
        guard let a = archive_read_new() else { throw ReaderError.message("无法创建归档读取器。") }
        defer { archive_read_free(a) }
        archive_read_support_format_all(a)
        archive_read_support_filter_all(a)
        guard archive_read_open_filename(a, url.path, 64 * 1024) == ARCHIVE_OK else {
            let msg = archive_error_string(a).map { String(cString: $0) } ?? "未知归档错误"
            throw ReaderError.message("无法打开压缩包：\(msg)")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var seen = Set<String>()
        while let entry = try nextEntry(a) {
            guard let c = archive_entry_pathname(entry) else { continue }
            let name = String(cString: c)
            let parts = name.split(separator: "/").map(String.init)
            guard !name.hasPrefix("/"), !parts.contains(".."), !parts.contains(where: { $0.isEmpty && name != "/" }) else { continue }
            let target = dest.appendingPathComponent(name)
            if archive_entry_filetype(entry) == mode_t(0o40000) /* AE_IFDIR */ {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            guard archive_entry_filetype(entry) == mode_t(0o100000) /* AE_IFREG */, !seen.contains(name) else { continue }
            seen.insert(name)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try readEntry(a, entry: entry, limit: 512 * 1024 * 1024)
            try data.write(to: target, options: .atomic)
        }
    }
}

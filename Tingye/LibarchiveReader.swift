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

    private func archiveError(_ a: OpaquePointer) -> String {
        if let c = archive_error_string(a) { return String(cString: c) }
        return "未知归档错误"
    }

    private func withArchive<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        guard let a = archive_read_new() else { throw ReaderError.message("无法创建归档读取器。") }
        defer { archive_read_free(a) }
        archive_read_support_format_all(a)
        archive_read_support_filter_all(a)
        guard archive_read_open_filename(a, url.path, 64 * 1024) == ARCHIVE_OK else {
            throw ReaderError.message("无法打开压缩包：\(archiveError(a))")
        }
        return try body(a)
    }

    /// 归档内普通文件路径（原始顺序）。
    func listPaths() throws -> [String] {
        try withArchive { a in
            var paths: [String] = []
            var entry: OpaquePointer?
            while archive_read_next_header(a, &entry) == ARCHIVE_OK {
                if archive_entry_filetype(entry) == mode_t(0o100000) /* AE_IFREG */, let c = archive_entry_pathname(entry) {
                    paths.append(String(cString: c))
                }
                archive_read_data_skip(a)
            }
            return paths
        }
    }

    /// 按路径批量取数据；缺失路径抛「压缩书籍缺少资源」（与 SafeArchive 语义对齐）。
    func data(for paths: [String]) throws -> [String: Data] {
        let wanted = Set(paths)
        return try withArchive { a in
            var out: [String: Data] = [:]
            var entry: OpaquePointer?
            while out.count < wanted.count, archive_read_next_header(a, &entry) == ARCHIVE_OK {
                guard let c = archive_entry_pathname(entry) else { archive_read_data_skip(a); continue }
                let name = String(cString: c)
                guard wanted.contains(name), archive_entry_filetype(entry) == mode_t(0o100000) /* AE_IFREG */ else {
                    archive_read_data_skip(a)
                    continue
                }
                let size = Int(archive_entry_size(entry))
                var data = Data(count: size)
                var total = 0
                try data.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) in
                    guard let base = buf.baseAddress else { return }
                    while total < size {
                        let n = archive_read_data(a, base.advanced(by: total), size - total)
                        if n < 0 { throw ReaderError.message("读取压缩包失败：\(archiveError(a))") }
                        if n == 0 { break }
                        total += Int(n)
                    }
                }
                out[name] = data.prefix(total)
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
        var entry: OpaquePointer?
        var seen = Set<String>()
        while archive_read_next_header(a, &entry) == ARCHIVE_OK {
            guard let c = archive_entry_pathname(entry) else { archive_read_data_skip(a); continue }
            let name = String(cString: c)
            let parts = name.split(separator: "/").map(String.init)
            guard !name.hasPrefix("/"), !parts.contains(".."), !parts.contains(where: { $0.isEmpty && name != "/" }) else {
                archive_read_data_skip(a)
                continue
            }
            let target = dest.appendingPathComponent(name)
            if archive_entry_filetype(entry) == mode_t(0o40000) /* AE_IFDIR */ {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            guard archive_entry_filetype(entry) == mode_t(0o100000) /* AE_IFREG */, !seen.contains(name) else {
                archive_read_data_skip(a)
                continue
            }
            seen.insert(name)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let size = Int(archive_entry_size(entry))
            var data = Data(count: size)
            var total = 0
            try data.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) in
                guard let base = buf.baseAddress else { return }
                while total < size {
                    let n = archive_read_data(a, base.advanced(by: total), size - total)
                    if n < 0 { throw ReaderError.message("解包失败") }
                    if n == 0 { break }
                    total += Int(n)
                }
            }
            try data.prefix(total).write(to: target)
        }
    }
}

import Foundation
import Nuke
import SwiftUI
import UIKit

/// 统一图像管线（Nuke，MIT）：漫画页降采样解码 + 内存缓存 + 邻页预取，
/// OPDS/远程书封走磁盘缓存。替换原先逐页 NSCache 与 AsyncImage（无缓存）。
enum BookImages {
    // MARK: - 漫画资源注册表（自定义 scheme：tingye-resource://<bookID>/<index>?v=<version>）

    private final class Registry: @unchecked Sendable {
        private let lock = NSLock()
        private var books: [String: Book] = [:]
        private static func key(id: String, version: String) -> String { id + "\0" + version }
        func register(_ book: Book, version: String) {
            lock.lock(); books[Self.key(id: book.id, version: version)] = book; lock.unlock()
        }
        func book(_ id: String, version: String) -> Book? {
            lock.lock(); defer { lock.unlock() }; return books[Self.key(id: id, version: version)]
        }
        func removeAll() { lock.lock(); books.removeAll(); lock.unlock() }
        func removeBook(_ id: String) {
            lock.lock(); books = books.filter { !$0.key.hasPrefix(id + "\0") }; lock.unlock()
        }
    }
    private static let registry = Registry()
    static func register(_ book: Book, version: String) { registry.register(book, version: version) }
    fileprivate static func registeredBook(_ id: String, version: String) -> Book? {
        registry.book(id, version: version)
    }
    static func unregister(bookID: String) { registry.removeBook(bookID) }

    // MARK: - 管线

    static let pipeline: ImagePipeline = {
        var config = ImagePipeline.Configuration()
        config.dataLoader = ResourceOrHTTPDataLoader()
        config.imageCache = ImageCache(costLimit: 150 * 1024 * 1024, countLimit: 240)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tingye-images", isDirectory: true)
        config.dataCache = try? DataCache(path: dir)
        config.isTaskCoalescingEnabled = true
        return ImagePipeline(configuration: config)
    }()

    private static let prefetcher = ImagePrefetcher(pipeline: pipeline, destination: .memoryCache)

    /// 漫画页请求：maxPixel 为像素上限（缩略图 180，整页为屏幕长边×scale）。
    static func comicRequest(book: Book, index: Int, version: String, maxPixel: CGFloat) -> ImageRequest {
        // 注册键必须与缓存键使用同一个版本，否则同 ID 换版会把新图写进旧版缓存。
        register(book, version: version)
        let asset = comicReference(book: book, index: index).flatMap { book.readerAsset(for: $0) }
        var url = URLComponents()
        url.scheme = "tingye-resource"; url.host = book.id; url.path = "/\(index)"
        url.queryItems = [URLQueryItem(name: "v", value: version)]
        if let asset { url.queryItems?.append(URLQueryItem(name: "asset", value: asset.sha256)) }
        var request = ImageRequest(url: url.url!)
        if asset != nil { request.options.insert(.disableDiskCache) }
        request.processors = [ImageProcessors.Resize(size: CGSize(width: maxPixel, height: maxPixel),
                                                     unit: .pixels, contentMode: .aspectFit, upscale: false)]
        request.priority = .high
        return request
    }

    static func comicPage(book: Book, index: Int, version: String, maxPixel: CGFloat) async -> UIImage? {
        return try? await pipeline.image(for: comicRequest(book: book, index: index, version: version, maxPixel: maxPixel))
    }

    fileprivate static func comicReference(book: Book, index: Int) -> String? {
        guard book.chapters.indices.contains(index) else { return nil }
        return book.chapters[index].nativeImageRefs?.first
    }

    /// 预取邻页（内存缓存），翻页不等待解码。离开阅读器时 stopPrefetch。
    static func prefetch(book: Book, around page: Int, version: String) {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen }.first
        let bounds = screen?.bounds ?? CGRect(x: 0, y: 0, width: 430, height: 932)
        let maxPixel = max(bounds.width, bounds.height) * (screen?.scale ?? 3)
        let indices = [page - 1, page + 1, page + 2].filter { book.chapters.indices.contains($0) }
        prefetcher.stopPrefetching()
        prefetcher.startPrefetching(with: indices.map {
            comicRequest(book: book, index: $0, version: version, maxPixel: maxPixel)
        })
    }

    static func stopPrefetch() {
        prefetcher.stopPrefetching()
        // 关闭阅读器后释放资源登记，也不再持有旧版 Base64 漫画。
        registry.removeAll()
    }

    /// 远程缩略图：降采样 + 磁盘缓存。
    static func thumbnail(_ url: URL, maxPixel: CGFloat) async -> UIImage? {
        var request = ImageRequest(url: url)
        request.processors = [ImageProcessors.Resize(size: CGSize(width: maxPixel, height: maxPixel),
                                                     unit: .pixels, contentMode: .aspectFill, upscale: false)]
        request.priority = .low
        return try? await pipeline.image(for: request)
    }
}

/// 自定义 scheme 走漫画资源注册表；http(s) 走 URLSession（默认行为）。
private struct ResourceOrHTTPDataLoader: DataLoading {
    func loadData(with request: URLRequest,
                  didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
                  completion: @escaping @Sendable (Error?) -> Void) -> any Cancellable {
        guard let url = request.url, url.scheme == "tingye-resource" else {
            let task = URLSession.shared.dataTask(with: request) { data, response, error in
                if let data, let response { didReceiveData(data, response) }
                completion(error)
            }
            task.resume()
            return URLSessionCancellable(task: task)
        }
        // 在创建异步任务前取得本次版本对应的 Book，之后退出页面清理注册表也不会影响在途加载。
        let host = url.host
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let version = query?.first(where: { $0.name == "v" })?.value ?? ""
        let digest = query?.first(where: { $0.name == "asset" })?.value
        let book = host.flatMap { BookImages.registeredBook($0, version: version) }
        let work = Task {
            guard let book,
                  let index = Int(url.lastPathComponent),
                  let ref = BookImages.comicReference(book: book, index: index) else {
                completion(URLError(.cannotDecodeRawData))
                return
            }
            do {
                try Task.checkCancellation()
                let asset = book.readerAsset(for: ref)
                guard asset?.sha256 == digest else { throw URLError(.cannotDecodeRawData) }
                let data: Data
                if let asset { data = try asset.verifiedData() }
                else if let inline = book.resourceData(ref) { data = inline }
                else { throw URLError(.cannotDecodeRawData) }
                try Task.checkCancellation()
                didReceiveData(data, URLResponse(url: url, mimeType: asset?.mime ?? "image/jpeg",
                                                 expectedContentLength: data.count, textEncodingName: nil))
                completion(nil)
            } catch { completion(error) }
        }
        return TaskCancellable(task: work)
    }
}

private final class URLSessionCancellable: Cancellable, @unchecked Sendable {
    private let task: URLSessionDataTask
    init(task: URLSessionDataTask) { self.task = task }
    func cancel() { task.cancel() }
}

private final class TaskCancellable: Cancellable, @unchecked Sendable {
    private let task: Task<Void, Never>
    init(task: Task<Void, Never>) { self.task = task }
    func cancel() { task.cancel() }
}

/// 带缓存的远程缩略图（替换 AsyncImage）：失败/加载中显示占位视图。
struct CachedRemoteImage<Placeholder: View>: View {
    let url: URL?
    var maxPixel: CGFloat = 132
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await BookImages.thumbnail(url, maxPixel: maxPixel)
        }
    }
}

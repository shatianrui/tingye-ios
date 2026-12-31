import XCTest
import UIKit
@testable import Tingye

/// Nuke 统一图像管线：漫画资源降采样、缓存键版本失效、预取不崩溃。
final class ImagePipelineTests: XCTestCase {
    private func makeBook(color: UIColor = .red) -> Book {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300))
        let img = renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
        let resource = "data:image/png;base64," + img.pngData()!.base64EncodedString()
        let chapter = Chapter(title: "第 1 页", text: "", extras: ["nativeImages": .array([.string("img0")])])
        var book = Book(title: "管线测试漫画", format: "CBZ", chapters: [chapter])
        book.fields["resources"] = .object(["img0": .string(resource)])
        book.fields["comic"] = .bool(true)
        return book
    }

    func testComicPageDownsamplesToPixelCap() async throws {
        let book = makeBook()
        let loaded = await BookImages.comicPage(book: book, index: 0, version: "v1", maxPixel: 100)
        let image = try XCTUnwrap(loaded)
        let cg = try XCTUnwrap(image.cgImage)
        XCTAssertLessThanOrEqual(cg.width, 100)
        XCTAssertLessThanOrEqual(cg.height, 100)
        // 同键二次加载命中缓存，仍返回同尺寸图。
        let loadedAgain = await BookImages.comicPage(book: book, index: 0, version: "v1", maxPixel: 100)
        let again = try XCTUnwrap(loadedAgain)
        XCTAssertEqual(again.cgImage?.width, cg.width)
    }


    func testOldVersionRequestCannotLoadNewlyRegisteredBook() async throws {
        let old = makeBook(color: .red)
        var replacement = makeBook(color: .blue)
        replacement.fields["id"] = .string(old.id)
        let oldRequest = BookImages.comicRequest(book: old, index: 0, version: "old", maxPixel: 100)
        _ = BookImages.comicRequest(book: replacement, index: 0, version: "new", maxPixel: 100)
        let loaded = try await BookImages.pipeline.image(for: oldRequest)
        let cg = try XCTUnwrap(loaded.cgImage)
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let unwrapped = try XCTUnwrap(context)
        unwrapped.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try XCTUnwrap(unwrapped.data?.assumingMemoryBound(to: UInt8.self))
        XCTAssertGreaterThan(bytes[0], 200, "旧版本请求必须仍读到红色旧图，而不是同 ID 新注册的蓝图")
        XCTAssertLessThan(bytes[2], 50)
        BookImages.stopPrefetch()
    }

    func testVersionParticipatesInCacheKey() {
        let book = makeBook()
        let a = BookImages.comicRequest(book: book, index: 0, version: "v1", maxPixel: 100)
        let b = BookImages.comicRequest(book: book, index: 0, version: "v2", maxPixel: 100)
        XCTAssertNotEqual(a.url, b.url)
    }

    func testMissingPageReturnsNilWithoutCrash() async {
        let book = makeBook()
        let missing = await BookImages.comicPage(book: book, index: 9, version: "v1", maxPixel: 100)
        XCTAssertNil(missing)
    }

    func testFileBackedComicReadsOnlyRequestedPageAndRejectsTamperedPage() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "comic-reader", base: base)
        var book = makeBook()
        var chapters = book.chapters
        chapters.append(Chapter(title: "第 2 页", text: "", extras: ["nativeImages": .array([.string("tingye-resource:img1")])]))
        book.fields["chapters"] = .array(chapters.map { .object($0.fields) })
        let otherPage = try XCTUnwrap(makeBook(color: .blue).resourceMap["img0"])
        book.fields["resources"] = .object(book.resourceMap.merging(["img1": otherPage]) { _, new in new })
        try disk.commitImport(disk.prepareImport(book, source: nil))
        let farPage = try disk.publicationDirectory(book.id).appendingPathComponent("pages/img1.png")
        try XCTUnwrap(book.resourceData("img0")).write(to: farPage, options: .atomic)

        let opened = try disk.readForReader(book.id)
        XCTAssertNil(opened.resourceData("img0"), "Opening must not hydrate resources into Base64")
        defer { BookImages.stopPrefetch() }
        let page = await BookImages.comicPage(book: opened, index: 0, version: "file", maxPixel: 100)
        XCTAssertLessThanOrEqual(try XCTUnwrap(page?.cgImage).width, 100)
        let tampered = await BookImages.comicPage(book: opened, index: 1, version: "file", maxPixel: 100)
        XCTAssertNil(tampered, "Valid image bytes with a different digest must not be shown")
        XCTAssertThrowsError(try disk.read(book.id), "A compatible export must still validate every page")
    }

    func testPrefetchStartsAndStops() {
        let book = makeBook()
        BookImages.prefetch(book: book, around: 0, version: "v1")
        BookImages.stopPrefetch()
    }
}

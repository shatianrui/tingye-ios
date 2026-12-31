import XCTest
import UIKit
@testable import Tingye

/// PaddleOCR：CTC 解码单测 + 本机有模型包时真识别冒烟。
final class OCRTests: XCTestCase {
    func testCTCDecodeGreedyAndBlank() {
        // keys 4 个 + blank + space = 6 类；序列选 1,1,2,0,1 → "aba"（去重、跳 blank）
        let keys = ["a", "b", "c", "d"]
        let t = 5, c = 6
        var logits = [Float](repeating: -10, count: t * c)
        let picks = [1, 1, 2, 0, 1]
        for (i, p) in picks.enumerated() { logits[i * c + p] = 10 }
        XCTAssertEqual(OCR.ctcDecode(logits, shape: [1, t, c], keys: keys), "aba")
    }

    func testRecognizeRenderedChineseIfPackPresent() async throws {
        let dir = URL(fileURLWithPath: "/tmp/ocr-pack")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: dir.appendingPathComponent("det.onnx").path),
                          "本机无 OCR 模型包，跳过真识别冒烟")
        OCR.overrideDir = dir
        defer { OCR.overrideDir = nil }
        let size = CGSize(width: 640, height: 200)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 72, weight: .regular),
                .foregroundColor: UIColor.black,
            ]
            ("听叶阅读测试" as NSString).draw(at: CGPoint(x: 40, y: 60), withAttributes: attrs)
        }
        var dumpIndex = 0
        OCR.debugDump = { cg, rect in
            if let crop = cg.cropping(to: rect) {
                if let data = UIImage(cgImage: crop).pngData() {
                    try? data.write(to: URL(fileURLWithPath: "/tmp/ocr-crop-\(dumpIndex).png"))
                }
            }
            dumpIndex += 1
        }
        defer { OCR.debugDump = nil }
        let lines = try await OCR.recognize(img)
        let joined = lines.map(\.text).joined()
        XCTAssertTrue(joined.contains("听叶"), "识别结果：\(joined)")
    }
}

private final class OCRStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var statusCode = 200
    nonisolated(unsafe) static var body = Data("not an onnx model".utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.statusCode,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

extension OCRTests {
    private func stubbedSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OCRStubProtocol.self]
        return URLSession(configuration: config)
    }

    private func withModelDirectory(_ body: (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("ocr")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        OCR.overrideDir = dir
        defer { OCR.overrideDir = nil; try? FileManager.default.removeItem(at: root) }
        try await body(dir)
    }

    func testHTTPErrorDoesNotReplaceInstalledModel() async throws {
        try await withModelDirectory { dir in
            let det = dir.appendingPathComponent("det.onnx")
            try Data("existing model".utf8).write(to: det)
            OCRStubProtocol.statusCode = 404
            OCRStubProtocol.body = Data("<html>not found</html>".utf8)
            do {
                try await OCR.download(progress: { _ in }, session: stubbedSession())
                XCTFail("HTTP 404 不能安装为模型")
            } catch { /* 预期拒绝 */ }
            XCTAssertEqual(try Data(contentsOf: det), Data("existing model".utf8))
            XCTAssertFalse(OCR.isInstalled)
        }
    }

    func testTruncatedSuccessfulResponseIsRejected() async throws {
        try await withModelDirectory { dir in
            OCRStubProtocol.statusCode = 200
            OCRStubProtocol.body = Data("truncated".utf8)
            do {
                try await OCR.download(progress: { _ in }, session: stubbedSession())
                XCTFail("截断的 200 响应不能通过校验")
            } catch { /* 预期拒绝 */ }
            XCTAssertFalse(OCR.isInstalled)
            XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("det.onnx").path))
        }
    }
}

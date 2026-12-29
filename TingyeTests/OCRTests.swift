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

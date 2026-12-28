import Foundation
import SwiftUI
import UIKit
import DTCoreText

/// 用 DTCoreText（Cocoanetics/DTCoreText，BSD-2-Clause）把 EPUB 简介等 HTML 渲染成
/// 带专业排版（断行、标点挤压、链接色）的富文本；纯文本内容不受影响。
enum RichHTMLText {
    /// 内容含 HTML 标签时返回富文本，否则返回 nil（调用方回退到纯文本）。
    static func attributedIfHTML(_ text: String, fontSize: CGFloat = 15) -> NSAttributedString? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: "<[a-zA-Z][^>]*>", options: .regularExpression) != nil,
              let data = trimmed.data(using: .utf8) else { return nil }
        let options: [String: Any] = [
            DTDefaultFontFamily: "Songti SC",
            DTDefaultFontSize: NSNumber(value: fontSize),
            DTDefaultTextColor: UIColor(Theme.ink),
            DTDefaultLinkColor: UIColor(Theme.accent),
        ]
        guard let builder = DTHTMLAttributedStringBuilder(html: data, options: options, documentAttributes: nil),
              let result = builder.generatedAttributedString(), result.length > 0 else { return nil }
        return result
    }
}

/// 优先富文本渲染、退化为纯文本的标签。
struct RichOrPlainText: View {
    let text: String
    var fontSize: CGFloat = 15
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let attr = RichHTMLText.attributedIfHTML(text, fontSize: fontSize) {
                AttributedLabel(attributedText: attr)
            } else {
                Text(text)
            }
        }
    }
}

private struct AttributedLabel: UIViewRepresentable {
    let attributedText: NSAttributedString
    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.backgroundColor = .clear
        return label
    }
    func updateUIView(_ label: UILabel, context: Context) {
        label.attributedText = attributedText
    }
}

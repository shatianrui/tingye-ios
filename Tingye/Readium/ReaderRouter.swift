import SwiftUI

/// 根入口唯一的格式判据。不以 document、资源、文件扩展名推测格式。
/// 文字类书籍（EPUB、FB2、MOBI/AZW3、TXT、DOCX、HTML、Markdown）统一由 Readium 排版；
/// PDF（原版页面与文字模式）用原生阅读器，漫画用图片阅读器。
enum ReaderRouter {
    enum Destination: Equatable { case comic, native, epub, convertLegacy }
    static func destination(for book: Book) -> Destination {
        if book.fields["comic"]?.bool == true { return .comic }
        if book.hasReaderPDF { return .native }
        if book.needsLegacyConversion { return .convertLegacy }
        return .epub
    }
}

struct RoutedReaderView: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @ViewBuilder var body: some View {
        switch ReaderRouter.destination(for: book) {
        case .comic: ComicReaderView(book: book)
        case .native: ReaderView(book: book, player: model.player)
        case .epub: ReadiumReaderView(book: book)
        case .convertLegacy: LegacyConversionView(book: book)
        }
    }
}

/// 旧版导入的 MOBI/AZW3/FB2 首次打开：用保留的原件转成统一排版，进度与标注由修书流程迁移。
/// 转换失败时，有文字快照的书照常打开；只有 KF8 原件可读的书提示失败。
private struct LegacyConversionView: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    var body: some View {
        Group {
            if failure != nil, !book.requiresMobiSource { ReadiumReaderView(book: book) }
            else if let failure {
                ContentUnavailableView {
                    Label("无法打开这本书", systemImage: "exclamationmark.triangle")
                } description: { Text(failure) } actions: {
                    Button("返回") { dismiss() }
                }
            } else {
                ProgressView("正在整理排版…").task { await convert() }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }
    private func convert() async {
        do { try await model.convertLegacyPublication(book.id) }
        catch is CancellationError {}
        catch {
            failure = error.localizedDescription
            if !book.requiresMobiSource { model.notify("无法整理原书排版，已打开文字版本。") }
        }
    }
}

extension Book {
    var hasReaderPDF: Bool { hasDecodablePDF || fields["pdf"]?.string == "tingye-file:original.pdf" }

    var needsLegacyConversion: Bool {
        needsMobiConversion || (format.uppercased() == "FB2" && epubSource != nil && fields["fb2RichText"]?.bool != true)
    }

    /// 由 Readium 排版：EPUB 优先用原件；其余文字格式由 LegacyEPUBBuilder 从文本快照重建 EPUB。
    var readsAsPublication: Bool { fields["comic"]?.bool != true && !hasReaderPDF && !requiresMobiSource }
}

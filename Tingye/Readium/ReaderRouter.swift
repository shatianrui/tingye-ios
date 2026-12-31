import SwiftUI

/// 根入口唯一的格式判据。不以 document、资源、文件扩展名推测格式。
enum ReaderRouter {
    enum Destination: Equatable { case comic, native, epub, foliate }
    static func destination(for book: Book) -> Destination {
        if book.fields["comic"]?.bool == true { return .comic }
        if book.hasDecodablePDF { return .native }
        let format = book.format.uppercased()
        if format == "EPUB" { return .epub }
        // MOBI 系保留原件时走 foliate-js（KF8/AZW3 自研解析覆盖不了）；旧书无原件回退原生。
        if ["MOBI", "AZW", "AZW3", "PRC"].contains(format) { return book.epubSource != nil || book.requiresMobiSource ? .foliate : .native }
        if format == "FB2" { return .foliate }
        return .native
    }
}

struct RoutedReaderView: View {
    let book: Book
    // 网页实验渲染器没有章句高亮接口。跟读时使用支持定位的阅读器，保持到本次退出。
    @State private var speechSession: Bool
    init(book: Book, speechSession: Bool) {
        self.book = book
        _speechSession = State(initialValue: speechSession)
    }
    @EnvironmentObject private var model: AppModel
    @AppStorage("reader.epubjs") private var epubjsExperimental = false
    @AppStorage("reader.foliate") private var foliateEnabled = true
    @ViewBuilder var body: some View {
        switch ReaderRouter.destination(for: book) {
        case .comic: ComicReaderView(book: book)
        case .native: ReaderView(book: book, player: model.player)
        case .epub: epubjsExperimental && !speechSession ? AnyView(EPUBJSReaderView(book: book)) : AnyView(ReadiumReaderView(book: book))
        case .foliate:
            if book.requiresMobiSource || (!speechSession && (book.format.uppercased() == "FB2" || foliateEnabled)) {
                FoliateReaderView(book: book)
            } else {
                ReaderView(book: book, player: model.player)
            }
        }
    }
}

import SwiftUI
import PDFKit

#if DEBUG
/// UI 回归读取 PDFKit 的真实页位置与缩放，避免仅凭 SwiftUI 状态误判正文没有移动。
private final class ReviewPDFView: PDFView {
    override var accessibilityValue: String? {
        get {
            guard UIReview.isolated, let document, let currentPage else { return super.accessibilityValue }
            let rect = convert(currentPage.bounds(for: displayBox), from: currentPage)
            let state: [String: Double] = ["page": Double(document.index(for: currentPage)), "scale": scaleFactor,
                                           "pageX": rect.minX, "pageY": rect.minY,
                                           "pageWidth": rect.width, "pageHeight": rect.height]
            guard let data = try? JSONSerialization.data(withJSONObject: state, options: .sortedKeys) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set { super.accessibilityValue = newValue }
    }
}
#endif

/// PDF 页面的内容边界（版心）：整页文字选区的并集；无文字的页（扫描图）回退裁切框。
enum PDFContentBounds {
    static func rect(for page: PDFPage) -> CGRect {
        let box = page.bounds(for: .cropBox)
        guard let selection = page.selection(for: box), let text = selection.string, !text.isEmpty else { return box }
        let rect = selection.bounds(for: page)
        guard rect.width > 10, rect.height > 10 else { return box }
        return rect.insetBy(dx: -6, dy: -6).intersection(box)
    }
}

struct PDFReader: UIViewRepresentable {
    let data: Data
    let bookID: String
    @Binding var page: Int
    /// TY-18：仅用户驱动的翻页（滚动/轻扫）回调；程序化 go(to:) 与绑定一致，不触发。
    var onPageChange: ((Int) -> Void)? = nil
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> PDFView {
#if DEBUG
        let view: PDFView = ReviewPDFView()
        if UIReview.isolated {
            view.isAccessibilityElement = true
            view.accessibilityIdentifier = "reader.pdf"
            view.accessibilityLabel = "PDF 正文"
        }
#else
        let view = PDFView()
#endif
        view.document = PDFDocument(data: data)
        // 不再 autoScales 整页适宽：整页连大白边一起塞进屏宽正是原版模式字小的主因。
        // 改为手动管理缩放：默认按内容边界适宽（裁掉白边、放大版心），见 Coordinator.applyInitialScale。
        view.autoScales = false
        view.displayMode = .singlePageContinuous; view.displayDirection = .vertical
        view.displaysPageBreaks = true; view.pageBreakMargins = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        view.backgroundColor = UIColor(Theme.bg)
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)
        context.coordinator.observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak coordinator = context.coordinator] _ in
            guard let coordinator, let current = view.currentPage, let doc = view.document else { return }
            let index = doc.index(for: current)
            if coordinator.parent.page != index {
                coordinator.parent.page = index
                coordinator.parent.onPageChange?(index)
            }
        }
        context.coordinator.scaleObserver = NotificationCenter.default.addObserver(forName: Notification.Name("PDFViewScaleChangedNotification"), object: view, queue: .main) { [weak coordinator = context.coordinator] _ in
            guard let coordinator, view.scaleFactor > 0 else { return }
            UserDefaults.standard.set(Double(view.scaleFactor), forKey: coordinator.scaleKey)
        }
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.parent = self
        view.backgroundColor = UIColor(Theme.bg)
        context.coordinator.applyInitialScale(to: view)
        if let doc = view.document, let target = doc.page(at: page), view.currentPage !== target { view.go(to: target) }
    }
    final class Coordinator: NSObject {
        var parent: PDFReader; var observer: NSObjectProtocol?; var scaleObserver: NSObjectProtocol?
        private var didApplyInitialScale = false
        init(_ parent: PDFReader) { self.parent = parent }
        var scaleKey: String { "reader.pdfScale." + parent.bookID }
        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            if let scaleObserver { NotificationCenter.default.removeObserver(scaleObserver) }
        }
        /// 首次布局完成时定初始缩放（只做一次，之后不与读者的手动缩放相争）：
        /// 有按书记忆的缩放就恢复记忆；否则按当前页内容边界适宽，并把版心左上角送到视口左上。
        func applyInitialScale(to view: PDFView) {
            guard !didApplyInitialScale, view.bounds.width > 10,
                  let document = view.document, let first = document.page(at: parent.page) else { return }
            let fit = view.scaleFactorForSizeToFit
            guard fit > 0 else { return }
            didApplyInitialScale = true
            view.minScaleFactor = fit * 0.5
            view.maxScaleFactor = fit * 6
            if let saved = UserDefaults.standard.object(forKey: scaleKey) as? Double, saved > 0 {
                view.scaleFactor = CGFloat(saved)
                return
            }
            let content = PDFContentBounds.rect(for: first)
            let pageWidth = first.bounds(for: .cropBox).width
            guard content.width > 10, pageWidth > 0 else { view.scaleFactor = fit; return }
            view.scaleFactor = fit * pageWidth / content.width
            view.go(to: PDFDestination(page: first, at: CGPoint(x: content.minX, y: content.maxY)))
        }
        /// 双击缩放：在「内容适宽」与「2.2 倍内容适宽（以点击处为中心）」之间切换；
        /// 结果经 PDFViewScaleChangedNotification 落入按书记忆。
        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PDFView, view.document != nil else { return }
            let point = gesture.location(in: view)
            guard let page = view.page(for: point, nearest: true) else { return }
            let fit = view.scaleFactorForSizeToFit
            let content = PDFContentBounds.rect(for: page)
            let pageWidth = page.bounds(for: .cropBox).width
            let contentFit = content.width > 10 && pageWidth > 0 ? fit * pageWidth / content.width : fit
            if view.scaleFactor > contentFit * 1.15 {
                view.scaleFactor = contentFit
                view.go(to: PDFDestination(page: page, at: CGPoint(x: content.minX, y: content.maxY)))
            } else {
                view.scaleFactor = min(contentFit * 2.2, fit * 6)
                view.go(to: PDFDestination(page: page, at: view.convert(point, to: page)))
            }
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - 导入（书库与书源共用）

struct FileImportRequest: Identifiable {
    let id = UUID()
    let multiple: Bool
}

/// UIKit's delegate delivers the selected copy immediately; sheet dismissal is not a URL mailbox.
@MainActor
struct LocalBookPicker: UIViewControllerRepresentable {
    var multiple = false
    let completion: ([URL]?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        makeDocumentPicker(delegate: context.coordinator)
    }
    func makeDocumentPicker(delegate: Coordinator) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        #if DEBUG
        // Open the provider directory containing the fixture on every simulator.
        if let directory = UIReview.fileImportDirectory { picker.directoryURL = directory }
        #endif
        picker.allowsMultipleSelection = multiple
        picker.delegate = delegate
        picker.view.accessibilityIdentifier = "import.documentPicker"
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    @MainActor final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let completion: ([URL]?) -> Void
        private(set) var completed = false
        init(completion: @escaping ([URL]?) -> Void) { self.completion = completion }
        func deliver(_ urls: [URL]?) {
            guard !completed else { return }
            completed = true
            completion(urls)
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { deliver(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { deliver(nil) }
    }
}

/// 最近一批导入的逐项结果。失败文件重新选择，避免复用已经失效的安全作用域 URL。
struct ImportResultsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        PaperBackground {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                    HStack {
                        Masthead(title: "导入结果", subtitle: "每个文件的状态，清楚记在这里。", titleSize: 28)
                        CircleIconButton(systemName: Icon.close, label: "关闭导入结果") { dismiss() }
                    }
                    if let report = model.importReport {
                        if report.finished {
                            EmptyState(
                                title: report.successes == 0 ? "这批文件未能导入" : "成功的书籍已加入书库",
                                detail: report.failures > 0 ? "请查看逐项原因，再重新选择需要处理的文件。成功项会保留。" : "文件已保存到本机书库，可以开始阅读了。",
                                state: report.successes == 0 ? .error : .success,
                                badge: report.failures > 0 ? "\(report.successes) 本成功，\(report.failures) 本需要处理" : "\(report.successes) 本书导入成功")
                        } else {
                            PaperCard {
                                VStack(alignment: .leading, spacing: Theme.space4) {
                                    SectionHeader(title: "正在导入书籍")
                                    HStack {
                                        Text("全部 \(report.items.count) 个文件 · 已处理 \(report.completed) 个")
                                            .font(Theme.sans(13)).foregroundStyle(Theme.ink3)
                                        Spacer(minLength: Theme.space2)
                                        Text("\(Int(Double(report.completed) / Double(max(1, report.items.count)) * 100))%")
                                            .font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink2)
                                    }
                                    ProgressLine(value: Double(report.completed) / Double(max(1, report.items.count)))
                                    if let stage = model.importStage {
                                        Text(stage).font(Theme.sans(13)).foregroundStyle(Theme.ink2)
                                    }
                                    SecondaryButton("取消导入") { model.cancelImport() }
                                        .accessibilityIdentifier("import.cancel")
                                }
                            }
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(report.items) { item in
                                HairlineRow {
                                    HStack(alignment: .top, spacing: Theme.space3) {
                                        resultIcon(item)
                                        VStack(alignment: .leading, spacing: Theme.space1) {
                                            Text(item.name).font(Theme.serif(17)).foregroundStyle(Theme.ink)
                                                .fixedSize(horizontal: false, vertical: true)
                                            resultDescription(item)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .padding(.vertical, Theme.space3)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                        if report.finished {
                            VStack(spacing: Theme.space3) {
                                SecondaryButton(report.failures > 0 ? "重新选择失败文件" : "继续导入文件") { model.requestFileImport(); dismiss() }
                                    .disabled(model.busy).accessibilityIdentifier("import.retrySelection")
                                PrimaryButton("前往书库") { model.tab = 0; dismiss() }
                            }
                        }
                    } else {
                        EmptyState(title: "暂无导入记录", detail: "导入书籍后，可以在这里查看每个文件的状态。",
                                   actionTitle: "选择文件") { model.requestFileImport(); dismiss() }
                    }
                }
                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space5)
                .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
    @ViewBuilder private func resultIcon(_ item: ImportItem) -> some View {
        switch item.state {
        case .waiting: ThemeIcon(symbol: Icon.duration).foregroundStyle(Theme.ink2)
        case .importing: ProgressView().tint(Theme.ink2)
        case .imported: ThemeIcon(symbol: Icon.markRead).foregroundStyle(Theme.ink2)
        case .failed: ThemeIcon(symbol: Icon.close).foregroundStyle(Theme.danger)
        }
    }
    @ViewBuilder private func resultDescription(_ item: ImportItem) -> some View {
        switch item.state {
        case .waiting: Text("等待导入").font(.caption).foregroundStyle(Theme.ink2)
        case .importing: Text("正在解析并保存").font(.caption).foregroundStyle(Theme.accent)
        case .imported: Text("已加入书库").font(.caption).foregroundStyle(Theme.ink2)
        case .failed(let reason): Text(reason).font(.caption).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ExportedBook: Identifiable {
    let id = UUID(); let url: URL
    /// 生成带唯一标识的临时导出路径，避免不同导出互相覆盖，也便于分享结束后安全清理。
    static func temporaryURL(prefix: String) -> URL {
        let safe = prefix.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safe)-\(UUID().uuidString).json")
    }
    /// 只删除临时目录里、由本应用生成的带标识 JSON；不触碰其它文件。
    func removeTemporaryFile() {
        let name = url.lastPathComponent
        guard url.deletingLastPathComponent() == FileManager.default.temporaryDirectory,
              url.pathExtension.lowercased() == "json",
              name.contains("-"), name.count > 20 else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onFinish: ((ExportedBook) -> Void)? = nil
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let onFinish {
            controller.completionWithItemsHandler = { _, _, _, _ in
                if let book = items.first as? ExportedBook { onFinish(book) }
                else if let url = items.first as? URL { onFinish(ExportedBook(url: url)) }
            }
        }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

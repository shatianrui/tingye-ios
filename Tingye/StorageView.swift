import SwiftUI

/// 空间整理：分项统计书库、语音缓存、封面索引与临时文件的占用，并可分别清理；附书库索引修复。
struct StorageView: View {
    @EnvironmentObject var model: AppModel
    @State private var usage: [StorageUsage.Item] = []
    @State private var scanning = false
    @State private var confirmAll = false
    @State private var confirmKind: StorageUsage.Kind?

    var body: some View {
        SettingsPage(title: "给书库留出空间", detail: "原书与摘记妥善保留，可重建的缓存单独整理。") {
            if model.libraryNeedsRecovery {
                SettingsGroup(title: "书架目录需要恢复", footer: "原书文件仍保留在设备里。可以先尝试扫描找回；若有 iCloud 或文件备份，建议到「备份与同步」还原，能一并恢复进度与书摘。") {
                    EditorialNotice(title: "书架目录无法读取", detail: "为保护数据，已暂停普通写入。找回的书默认隐藏，需验证身份后查看。", kind: .failure)
                    HairlineRow(showsDivider: false) {
                        TextButton("扫描原书并找回书籍") { Task { await model.recoverLibraryFromDisk(); rescan() } }
                            .disabled(model.busy).accessibilityIdentifier("storage.recoverLibrary")
                    }
                }
            }
            SettingsGroup(title: "总占用") {
                StatBlock(value: StorageUsage.format(usage.reduce(0) { $0 + $1.bytes }), label: "总占用", size: 34)
                if scanning {
                    EmptyState(title: "正在统计…", detail: "书库、缓存与临时文件", state: .loading)
                }
                usageBar.padding(.top, Theme.space4)
            }
            SettingsGroup(title: "分项", footer: "清理缓存不会删除书籍、进度或书摘；语音缓存清理后，云语音会在下次朗读时重新合成。") {
                ForEach(usage) { item in
                    HairlineRow(title: item.kind.title, detail: item.kind.detail, value: StorageUsage.format(item.bytes))
                }
            }
            SettingsGroup(footer: "书架上的封面、分类显示不对或书籍消失时，可以修复书库索引；书籍文件本身不会改动。") {
                HairlineRow(showsDivider: false) {
                    TextButton("修复书库索引") {
                        Task {
                            do {
                                let result = try await model.rebuildIndex()
                                if result.failed == 0 { model.notify("已重建 \(result.success) 本书的封面与分类索引。") }
                                else { model.message = "索引已重建 \(result.success) 本，\(result.failed) 本失败。原书与阅读进度未改动，请稍后重试失败项。" }
                                rescan()
                            } catch is CancellationError {
                                model.message = "索引重建已取消，原有书籍和进度未改动。"
                            } catch { model.message = error.localizedDescription }
                        }
                    }
                }
            }
            SettingsGroup(title: "清理缓存") {
                ForEach(usage.filter { $0.kind.clearable }) { item in
                    HairlineRow {
                        Button { confirmKind = item.kind } label: {
                            HStack {
                                Text(item.kind.title)
                                Spacer()
                                Text("清理").font(Theme.sans(15))
                            }.foregroundStyle(Theme.danger).frame(minHeight: Theme.iconButtonSize)
                        }
                        .disabled(item.bytes == 0)
                        .accessibilityIdentifier("storage.clear.\(item.kind.rawValue)")
                    }
                }
                HairlineRow(showsDivider: false) {
                    Button("清理全部缓存") { confirmAll = true }
                        .foregroundStyle(Theme.danger).frame(minHeight: Theme.iconButtonSize)
                        .accessibilityIdentifier("storage.clearAll")
                }
            }
        }
        .navigationTitle("空间整理").navigationBarTitleDisplayMode(.inline)
        .task { rescan() }
        .confirmationDialog("清理全部缓存？", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("清理", role: .destructive) { clearAll() }
        } message: { Text("书籍、进度和书摘会保留。") }
        .confirmationDialog("清理缓存？", isPresented: Binding(get: { confirmKind != nil }, set: { if !$0 { confirmKind = nil } }), titleVisibility: .visible) {
            Button("清理", role: .destructive) {
                if let kind = confirmKind { clear(kind) }
                confirmKind = nil
            }
            Button("取消", role: .cancel) { confirmKind = nil }
        } message: { Text("书籍、进度和书摘会保留。") }
    }

    private var usageBar: some View {
        let books = usage.filter { $0.kind == .library || $0.kind == .originals }.reduce(Int64(0)) { $0 + $1.bytes }
        let cache = usage.filter { $0.kind == .derived || $0.kind == .speech || $0.kind == .covers }.reduce(Int64(0)) { $0 + $1.bytes }
        let other = usage.filter { $0.kind == .temporary }.reduce(Int64(0)) { $0 + $1.bytes }
        let total = max(1, books + cache + other)
        let barShape = RoundedRectangle(cornerRadius: Theme.radiusSmall)
        return VStack(alignment: .leading, spacing: Theme.space3) {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    Rectangle().fill(Theme.accent).frame(width: geometry.size.width * CGFloat(books) / CGFloat(total))
                    Rectangle().fill(Theme.surface2).frame(width: geometry.size.width * CGFloat(cache) / CGFloat(total))
                    Rectangle().fill(Theme.line).frame(width: geometry.size.width * CGFloat(other) / CGFloat(total))
                }.clipShape(barShape)
            }.frame(height: Theme.progressHeight).background(Theme.line, in: barShape).accessibilityHidden(true)
            // Text names and values accompany all three segments; color is never the only key.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.space4) { usageLegend(books: books, cache: cache, other: other) }
                VStack(alignment: .leading, spacing: Theme.space2) { usageLegend(books: books, cache: cache, other: other) }
            }
        }
    }

    private func usageLegend(books: Int64, cache: Int64, other: Int64) -> some View {
        Group {
            legend("书籍 · " + StorageUsage.format(books), color: Theme.accent)
            legend("缓存 · " + StorageUsage.format(cache), color: Theme.surface2)
            legend("其他 · " + StorageUsage.format(other), color: Theme.line)
        }.font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink3)
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: Theme.space1) {
            RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(color)
                .frame(width: Theme.space2, height: Theme.space2).accessibilityHidden(true)
            Text(title)
        }
    }

    private func rescan() {
        scanning = true
        Task {
            let result = await Task.detached(priority: .utility) { StorageUsage.scan() }.value
            usage = result; scanning = false
        }
    }
    private func clear(_ kind: StorageUsage.Kind) {
        guard !model.busy, !model.restoringLibrary else {
            model.notify("请等待当前任务完成后再清理缓存。")
            return
        }
        Task {
            do {
                if kind == .derived { try await model.publicationStore().clearCache() }
                else { await Task.detached(priority: .utility) { StorageUsage.clear(kind) }.value }
                if kind == .covers { _ = try await model.rebuildIndex() }
                model.notify(kind == .derived ? "已清理当前书库的 EPUB 派生缓存。" : "已清理\(kind.title)。")
                rescan()
            } catch { model.message = error.localizedDescription }
        }
    }
    private func clearAll() {
        guard !model.busy, !model.restoringLibrary else {
            model.notify("请等待当前任务完成后再清理缓存。")
            return
        }
        Task {
            do {
                for kind in StorageUsage.Kind.allCases where kind.clearable {
                    if kind == .derived { try await model.publicationStore().clearCache() }
                    else { await Task.detached(priority: .utility) { StorageUsage.clear(kind) }.value }
                }
                let result = try await model.rebuildIndex()
                model.notify(result.failed == 0 ? "已清理全部缓存，并重建 \(result.success) 本书的索引。" : "已清理缓存；索引重建 \(result.success) 本、失败 \(result.failed) 本，可在本页重试。")
                rescan()
            } catch { model.message = error.localizedDescription }
        }
    }
}

/// 存储占用的统计与清理，不依赖界面，便于测试。
enum StorageUsage {
    enum Kind: String, CaseIterable, Sendable {
        case library, originals, derived, speech, covers, temporary
        var title: String { ["library": "书库文本与摘记", "originals": "书库原 EPUB", "derived": "EPUB 派生缓存", "speech": "语音缓存", "covers": "封面与其他缓存", "temporary": "临时文件"][rawValue]! }
        var detail: String {
            switch self {
            case .library: "书籍文本、资源、进度与书摘"
            case .originals: "书库的一部分，随备份保存的原文件"
            case .derived: "清理当前书库的可重建文件；保留正在阅读的文件与其他书库缓存"
            case .speech: "云语音合成的音频"
            case .covers: "封面缩略图、分类索引"
            case .temporary: "导入、导出与分享时的中间文件"
            }
        }
        var clearable: Bool { self != .library && self != .originals }
        var url: URL? {
            let fm = FileManager.default
            switch self {
            case .library: return LibraryDisk.defaultLibraryContainer
            case .originals: return nil
            case .derived: return fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("TingyeReadium")
            case .speech: return fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("TTSAudio")
            case .covers: return fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            case .temporary: return fm.temporaryDirectory
            }
        }
    }
    struct Item: Identifiable, Sendable { let kind: Kind; let bytes: Int64; var id: String { kind.rawValue } }

    static func scan(libraryRoot: URL? = nil, derivedRoot: URL? = nil) -> [Item] {
        let library = libraryRoot ?? Kind.library.url
        let originals: Int64
        let indexBytes: Int64
        if let libraryRoot {
            originals = size(of: libraryRoot.appendingPathComponent("Publications"))
            indexBytes = size(of: libraryRoot.appendingPathComponent("Index"))
        } else {
            let owners = (try? FileManager.default.contentsOfDirectory(at: library ?? URL(fileURLWithPath: "/nonexistent"), includingPropertiesForKeys: nil)) ?? []
            originals = owners.reduce(0) { $0 + size(of: $1.appendingPathComponent("Publications")) }
            indexBytes = owners.reduce(0) { $0 + size(of: $1.appendingPathComponent("Index")) }
        }
        let speech = size(of: Kind.speech.url)
        let allDerived = size(of: Kind.derived.url)
        return Kind.allCases.map { kind in
            let bytes: Int64
            switch kind {
            case .library: bytes = max(0, size(of: library) - originals - indexBytes)
            case .originals: bytes = originals
            case .derived: bytes = size(of: derivedRoot ?? kind.url)
            case .covers: bytes = indexBytes + max(0, size(of: kind.url) - speech - allDerived)
            default: bytes = size(of: kind.url)
            }
            return Item(kind: kind, bytes: bytes)
        }
    }
    static func size(of url: URL?) -> Int64 {
        guard let url, let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            guard let values = try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
    static func clear(_ kind: Kind) {
        guard kind.clearable, kind != .derived, let folder = kind.url else { return }
        let fm = FileManager.default
        if kind == .speech { CloudSpeech.clearDiskCache(); return }
        if kind == .covers, let library = Kind.library.url {
            for owner in (try? fm.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)) ?? [] {
                try? fm.removeItem(at: owner.appendingPathComponent("Index"))
            }
        }
        for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            // 清「封面与其他缓存」时保留语音缓存、Readium 派生缓存以及系统/WebKit 内部缓存目录。
            let name = url.lastPathComponent
            if kind == .covers && (["TTSAudio", "TingyeReadium", "Snapshots", "WebKit"].contains(name) || name.hasPrefix("com.apple.")) { continue }
            // 清「临时文件」时跳过正在进行的 EPUB/导入暂存与 UI 测试隔离目录。
            if kind == .temporary && (name.hasPrefix("tingye-epub-") || name.hasPrefix("tingye-provider-") || name.hasPrefix("ui-review-")) { continue }
            try? fm.removeItem(at: url)
        }
    }
    static func format(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

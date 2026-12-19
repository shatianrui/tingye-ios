import SwiftUI

// MARK: - 选择分组

/// 先选书，再选择现有分组或新建并立即移入；取消不保留待创建状态。
struct GroupPickerView: View {
    let count: Int
    var parentGroup: String? = nil
    let onPick: (String?) -> Void
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    private var targetPath: String {
        let clean = AppModel.normalizedGroup(name)
        guard !clean.isEmpty else { return "" }
        return (parentGroup.map { $0 + "/" } ?? "") + clean
    }
    var body: some View {
        NavigationStack {
            List {
                Masthead(title: "给书找个位置", subtitle: "已选择 \(count) 本书。选择已有分组，或新建一个。", titleSize: 28)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section {
                    PaperCard {
                        VStack(alignment: .leading, spacing: Theme.space3) {
                            TextField("分组名称，可用 / 创建多级分组", text: $name)
                            .submitLabel(.done)
                            .onSubmit(create)
                            .padding(.horizontal, Theme.space3)
                            .frame(minHeight: Theme.rowMinHeight)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusField))
                            .overlay { RoundedRectangle(cornerRadius: Theme.radiusField).strokeBorder(Theme.lineField, lineWidth: Theme.rule) }
                            Button(action: create) {
                                Label { Text(model.groupPaths.contains(targetPath) ? "移入这个分组" : "新建并移入") } icon: { ThemeIcon(symbol: Icon.folderAdd) }
                                .frame(minHeight: Theme.iconButtonSize)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(targetPath.isEmpty || count == 0)
                        }
                    }
                } header: { Text("新建分组") } footer: {
                    Text(parentGroup.map { "在「\($0)」内创建，并移入已选的 \(count) 本书。" } ?? "创建后立即移入已选的 \(count) 本书。取消不会创建空分组。")
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section("移动到已有位置") {
                    Button { pick(nil) } label: {
                        HairlineRow(title: "书库首页 · 不分组", symbol: Icon.unfiled)
                    }
                    ForEach(model.groupPaths, id: \.self) { path in
                        Button { pick(path) } label: {
                            HairlineRow(title: path, symbol: Icon.folder)
                        }
                    }
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .tint(Theme.clayDeep)
            .environment(\.defaultMinListRowHeight, Theme.rowMinHeight)
            .background(Theme.bg)
            .navigationTitle("移动 \(count) 本书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.frame(minHeight: Theme.iconButtonSize)
                }
            }
        }
    }
    private func create() {
        guard !targetPath.isEmpty, count > 0 else { return }
        pick(targetPath)
    }
    private func pick(_ path: String?) { onPick(path); dismiss() }
}

/// 书架手动排序：书籍与漫画各自保存一份顺序；不在顺序里的新书排在最前（按添加时间）。
enum ManualShelfOrder {
    static func key(_ kind: String) -> String { "shelf.manualOrder." + (kind == "comics" ? "comics" : "books") }
    static func saved(_ kind: String) -> [String] { UserDefaults.standard.stringArray(forKey: key(kind)) ?? [] }
    static func sorted(_ entries: [ShelfEntry], kind: String, order: [String]? = nil) -> [ShelfEntry] {
        let order = order ?? saved(kind)
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let fresh = entries.filter { rank[$0.id] == nil }.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        let known = entries.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
        return fresh + known
    }
    /// 移动后把当前看到的完整顺序写回（隐藏或其他分组里的书保持原相对位置，排在后面）。
    static func move(_ id: String, in visible: [ShelfEntry], kind: String, by offset: Int = 0, to target: Int? = nil) {
        var ids = visible.map(\.id)
        guard let from = ids.firstIndex(of: id) else { return }
        let destination = max(0, min(ids.count - 1, target ?? (from + offset)))
        ids.remove(at: from); ids.insert(id, at: destination)
        let rest = saved(kind).filter { !ids.contains($0) }
        UserDefaults.standard.set(ids + rest, forKey: key(kind))
    }
}

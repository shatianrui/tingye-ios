import SwiftUI
import UIKit

/// 书库：清晰的书目、柔和的封面网格与可跨分组的搜索和整理。
struct ShelfView: View {
    /// 当前所在分组；nil 为书库根目录
    var group: String? = nil
    @EnvironmentObject var model: AppModel
    @Environment(\.dynamicTypeSize) var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State var projectedID: String?
    @State private var query = ""
    @State private var filter = "全部"
    @State private var category: String?
    @State private var showingSources = false
    @State private var importHubToken = UUID()
    @State private var importResultsToken = UUID()
    @State private var showingImportResults = false
    @State private var searching = false
    @State private var showingFullText = false
    @State private var showingGroups = false
    @State private var showingViewOptions = false
    @AppStorage("shelf.recentSearches") private var savedSearches = ""
    @FocusState private var searchFocused: Bool
    @State private var editing = false
    @State private var selection: Set<String> = []
    @State private var moving = false
    @State private var moveSelection: Set<String> = []
    @State private var removalSelection: Set<String> = []
    @State private var dissolvingGroup: String?
    @State private var undoRemoval: RemovalUndo?
    @State private var renaming: String?
    @State private var renameText = ""
    @State private var removing = false
    @AppStorage("shelf.layout") private var layout: String?
    @AppStorage("shelf.kind") private var kind = "books"
    #if DEBUG
    @State private var reviewDetail: String?
    #endif

    private var isRoot: Bool { group == nil }
    private var themeLayout: Bool {
        layout == nil && Theme.direction.collectionIndex != nil && !typeSize.isAccessibilitySize
    }
    private var useList: Bool {
        if typeSize.isAccessibilitySize || editing || layout == "list" { return true }
        if layout == "grid" { return false }
        // v33 浪漫主义：四套精品主题默认一律书架网格。
        if Theme.direction.collectionIndex != nil { return false }
        return true
    }
    private var showSpines: Bool { false }
    var adaptiveRow: AnyLayout { typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.space3)) : AnyLayout(HStackLayout(spacing: Theme.space3)) }
    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var visibleKindEntries: [ShelfEntry] {
        model.visibleEntries.filter { kind == "comics" ? $0.isComic : !$0.isComic }
    }
    private var hasFilters: Bool { filter != "全部" || category != nil }
    private var removableSelection: Set<String> {
        Set(model.entries.filter { selection.contains($0.id) && !$0.sample }.map(\.id))
    }
    private var allSelectedHidden: Bool {
        !selection.isEmpty && selection.allSatisfy { id in model.entries.first { $0.id == id }?.isHidden == true }
    }
    /// 搜索和首页多选跨全部分组；日常浏览只列本层。
    private var pool: [ShelfEntry] {
        if !searchText.isEmpty || (editing && isRoot) { return visibleKindEntries }
        return isRoot ? visibleKindEntries : visibleKindEntries.filter { $0.group == group }
    }
    private var categories: [String] { Set(visibleKindEntries.map { model.category($0) }).sorted() }
    private var filtered: [ShelfEntry] { (showingGroups && isRoot && !searching && !editing ? [] : pool).filter { entry in
        (searchText.isEmpty || (entry.title + entry.author + model.category(entry) + (entry.group ?? "")).localizedCaseInsensitiveContains(searchText)) &&
        (filter == "全部" || (filter == "在读" ? entry.started && entry.finishedAt == nil : filter == "读完" ? entry.finishedAt != nil : !entry.started && entry.finishedAt == nil)) &&
        (category == nil || model.category(entry) == category)
    } }
    /// 书籍与漫画分别记忆排序（均已持久化）：漫画用 comicSortOrder，其余用 sortOrder。
    var activeSortOrder: String { kind == "comics" ? model.comicSortOrder : model.sortOrder }
    private func applySortOrder(_ value: String) {
        if kind == "comics" { model.comicSortOrder = value } else { model.sortOrder = value }
    }
    private var sorted: [ShelfEntry] {
        ShelfSorting.sorted(filtered, order: activeSortOrder, kind: kind, recency: model.readingRecency)
    }
    private var folders: [String] {
        guard !editing, searchText.isEmpty, !hasFilters, !isRoot || showingGroups else { return [] }
        return model.subgroups(of: group).filter { path in model.books(inGroup: path).contains { kind == "comics" ? $0.isComic : !$0.isComic } }
    }
    private var sortLabel: String {
        L(["title": "书名", "author": "作者", "added": "添加时间", "manual": "手动", "progress": "阅读进度"][activeSortOrder] ?? "最近阅读")
    }
    private var totalTime: String {
        let minutes = Int(model.visibleReadingSeconds.values.reduce(0, +) / 60)
        return minutes >= 60 ? "\(minutes / 60) 小时 \(minutes % 60) 分钟" : "\(minutes) 分钟"
    }
    private var title: String { group.map { String($0.split(separator: "/").last ?? "") } ?? "书库" }

    var body: some View {
        observedShelf
        #if DEBUG
        .navigationDestination(item: $reviewDetail) { id in BookDetailView(entryID: id) }
        .task {
            if ["shelf", "shelf-list", "shelf-edit"].contains(UIReview.screen) { kind = "books" }
            if ["shelf-grid", "shelf-edit"].contains(UIReview.screen) { layout = "grid" }
            if UIReview.screen == "shelf-list" { layout = "list" }
            if UIReview.screen == "shelf-edit" { editing = true }
            if UIReview.screen == "shelf-comics" { kind = "comics" }
            if (UIReview.screen ?? "").hasPrefix("sources") { showingSources = true }
            if ["detail", "chapters"].contains(UIReview.screen), reviewDetail == nil, isRoot {
                reviewDetail = (model.lastBook ?? model.entries.first(where: \.local))?.id
            }
        }
        #endif
    }

    private var shelfContent: some View {
        ScrollView {
            // Keep the major sections out of the stack's combined SwiftUI type.
            // Resolving that type during the first layout can exhaust the main
            // thread's stack on iOS 27.4.
            VStack(alignment: .leading, spacing: 0) {
                // 搜索时让出页首与类型栏，键盘上方直接呈现结果；取消后恢复完整浏览入口。
                if isRoot && !searching && !editing {
                    if Theme.direction.collectionIndex == nil {
                        AnyView(shelfHeader)
                    } else {
                        AnyView(rootShelfToolbar)
                    }
                }
                if !isRoot && !searching && !editing {
                    Masthead(title: title, subtitle: shelfSubtitle, titleSize: 28)
                        .padding(.bottom, Theme.space5)
                }
                if isRoot && !searching && !editing && !showingGroups && !hasFilters {
                    let books = sorted.filter(\.local)
                    if !books.isEmpty { AnyView(filmStage(books)).padding(.top, Theme.space3) }
                }
                if !editing {
                    if searching { AnyView(shelfSearchBar) }
                    else if !isRoot { AnyView(adaptiveRow { searchEntry; addBooksMenu }) }
                }
                if isRoot && !editing && !searching {
                    if Theme.direction.collectionIndex == nil {
                        AnyView(rootShelfToolbar).padding(.top, Theme.space4)
                    }
                } else {
                    AnyView(shelfControls).padding(.top, editing ? Theme.space4 : Theme.space2)
                }
                if editing || !searchText.isEmpty || hasFilters { AnyView(scopeNotice).padding(.top, Theme.space2) }
                shelfBooks
                if searching { AnyView(recentSearches).padding(.top, Theme.cardInset) }
                if isRoot && !editing && !searching && !showingGroups && !hasFilters, let latestHighlight {
                    AnyView(todayQuote(latestHighlight)).padding(.top, Theme.cardInset)
                }
            }
            .padding(.horizontal, Theme.inset)
            .padding(.top, isRoot ? Theme.space3 : Theme.space1)
            .padding(.bottom, Theme.space6)
            .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("shelf.content")
    }


    private var shelfBooks: AnyView {
        if sorted.isEmpty && folders.isEmpty { return AnyView(emptyState) }
        if showSpines { return AnyView(spineShelf.padding(.top, Theme.space3)) }
        if useList || editing || searching { return AnyView(bookList.padding(.top, Theme.space3)) }
        return AnyView(bookGrid.padding(.top, Theme.space2))
    }

    private var shelfNavigation: some View {
        shelfContent
        .scrollDismissesKeyboard(.interactively)
        .paperBackground()
        .navigationTitle(editing ? "整理书库" : (isRoot ? "" : title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .toolbar(isRoot && !editing ? .hidden : .visible, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if isRoot && !searching && !editing && Theme.direction.collectionIndex != nil {
                shelfHeader.padding(.horizontal, Theme.inset).padding(.vertical, 4).background(Theme.bg)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if editing { editBar }
            else if isRoot && !searching { shelfEntryBar }
        }
        .toolbar(.hidden, for: .tabBar)
        .preference(key: LibraryNavigationHiddenKey.self, value: editing || searching)
        .animation(Theme.smoothSpring, value: editing)
        .onChange(of: showingSources) { _, shown in
            if shown { model.holdFileImportPresentation(importHubToken) }
        }
        .onChange(of: showingImportResults) { _, shown in
            if shown { model.holdFileImportPresentation(importResultsToken) }
        }
        .onChange(of: model.fileImportRequested) { _, requested in
            if requested { showingSources = false; showingImportResults = false }
        }
        .sheet(isPresented: $showingSources, onDismiss: {
            model.releaseFileImportPresentation(importHubToken)
        }) { ImportHubView().environmentObject(model).tint(Theme.accent) }
        .sheet(isPresented: $showingImportResults, onDismiss: {
            model.releaseFileImportPresentation(importResultsToken)
        }) { NavigationStack { ImportResultsView() }.environmentObject(model).tint(Theme.accent) }
        // 视图选项 sheet 必须挂在稳定的浏览容器上：viewOptionsButton 位于 ViewThatFits
        // 的两个候选分支里，SE 小屏在 sheet 内改筛选/排序/布局后文案变长会触发分支切换，
        // 宿主按钮被重建会让关闭 sheet 后 shelf.viewOptions 不可点（Xcode Cloud #174）。
        .sheet(isPresented: $showingViewOptions) { viewOptionsPanel }

    }

    private var shelfWithMoveSheet: some View {
        shelfNavigation
        .sheet(isPresented: $moving, onDismiss: { moveSelection = [] }) {
            GroupPickerView(count: moveSelection.count, parentGroup: group) { path in
                let ids = moveSelection
                model.move(ids, toGroup: path)
                if ids.allSatisfy({ id in
                    guard let updated = model.entries.first(where: { $0.id == id }) else { return false }
                    return updated.group == path
                }) {
                    finishEditing()
                }
            }
            .environmentObject(model)
            .presentationDetents([.medium, .large])
        }
    }

    private var shelfWithRenameAlert: some View {
        shelfWithMoveSheet
        .alert("重命名分组", isPresented: showingRename) {
            TextField("分组名称", text: $renameText)
            Button("取消", role: .cancel) { renaming = nil }
            Button("保存") {
                if let old = renaming {
                    let parent = old.split(separator: "/").dropLast().joined(separator: "/")
                    model.renameGroup(old, to: parent.isEmpty ? renameText : parent + "/" + renameText)
                }
                renaming = nil
            }
        }
    }

    private var shelfWithBookRemoval: some View {
        shelfWithRenameAlert
        .confirmationDialog("删除 \(removalSelection.count) 本书的本机副本？", isPresented: $removing, titleVisibility: .visible, presenting: Optional(removalSelection)) { (ids: Set<String>) in
            Button("删除本机副本", role: .destructive) { removeSelectedBooks(ids) }
            Button("取消", role: .cancel) { removalSelection = [] }
        } message: { (_: Set<String>) in
            Text("已有的 iCloud 备份会保留。示例书籍不会删除；没有备份的本机文件需重新导入。")
        }
    }

    private var shelfWithGroupRemoval: some View {
        shelfWithBookRemoval
        .confirmationDialog("删除这个分组？", isPresented: showingGroupRemoval, titleVisibility: .visible, presenting: dissolvingGroup) { (path: String) in
            Button("展平并移出书籍", role: .destructive) { dissolveGroup(path, keepingChildren: false) }
            Button("保留子组结构") { dissolveGroup(path, keepingChildren: true) }
            Button("取消", role: .cancel) { dissolvingGroup = nil }
        } message: { (path: String) in
            Text("共 \(model.groupRemoval(path).originals.count) 项（含 \(model.groupRemoval(path).comics) 本漫画）、\(model.groupRemoval(path).subgroups) 个子分组。展平会全部移回上一级；保留子组会维持相对层级。隐藏书籍不受影响。")
        }
    }

    private var observedShelf: some View {
        shelfWithGroupRemoval
        .safeAreaInset(edge: .top, spacing: 0) {
            if let undoRemoval {
                HStack(spacing: Theme.space3) {
                    Text(undoRemoval.keepingChildren ? "分组已解散，子组已保留" : "分组已展平")
                        .font(.caption).foregroundStyle(Theme.ink2)
                    Spacer()
                    Button("撤销") {
                        if model.applyRemoval(undoRemoval.plan, keepingChildren: undoRemoval.keepingChildren, undo: true) {
                            self.undoRemoval = nil
                        }
                    }
                    .accessibilityIdentifier("shelf.group.undoRemoval")
                    Button { self.undoRemoval = nil } label: { ThemeIcon(symbol: Icon.close) }
                        .accessibilityLabel("关闭撤销提示")
                }
                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space2)
                .background(Theme.surface)
            }
        }
        .onChange(of: removing) { _, presented in if !presented { removalSelection = [] } }
        .onChange(of: query) { _, _ in selection = [] }
        .onChange(of: searching) { _, presented in if !presented { searchFocused = false } }
        .onChange(of: filter) { _, _ in selection = [] }
        .onChange(of: category) { _, _ in selection = [] }
        .onChange(of: kind) { _, _ in
            finishEditing()
            category = nil
            filter = "全部"
            query = ""
            searching = false
        }
        .onChange(of: sorted.map(\.id)) { _, ids in selection.formIntersection(Set(ids)) }
        .onChange(of: model.tab) { _, tab in
            if tab != 0 { finishEditing(); searching = false }
            else { consumeSearchRequest() }
        }
        .onAppear(perform: consumeSearchRequest)
        .onChange(of: model.shelfSearchRequested) { _, _ in consumeSearchRequest() }
        .onChange(of: model.hiddenUnlocked) { _, unlocked in
            if !unlocked { securePrivateSearch(clearHistory: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { securePrivateSearch(clearHistory: model.hiddenUnlocked) }
        }
    }

    private var showingRename: Binding<Bool> {
        Binding<Bool>(get: { renaming != nil }, set: { presented in
            if !presented { renaming = nil }
        })
    }

    private var showingGroupRemoval: Binding<Bool> {
        Binding<Bool>(get: { dissolvingGroup != nil }, set: { presented in
            if !presented { dissolvingGroup = nil }
        })
    }

    private var summary: String {
        var parts: [String] = []
        if !folders.isEmpty { parts.append("\(folders.count) 个分组") }
        parts.append("\(sorted.count) 本书")
        return parts.joined(separator: " · ")
    }

    private var shelfSubtitle: String {
        "\(model.visibleEntries.filter { !$0.isComic }.count) 本书 · \(model.visibleEntries.filter(\.isComic).count) 本漫画"
    }

    @ViewBuilder private var shelfHeader: some View {
        if Theme.direction.collectionIndex != nil {
            let headerLayout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            headerLayout {
                HStack(spacing: 8) {
                    ThemeBrandEmblem(theme: Theme.direction, size: 22)
                    Text("书房").font(Theme.serifBold(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                }.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Theme.space2) {
                    NavigationLink(value: StudyRoute.settings) {
                        headerAction("设置", symbol: Icon.preferences)
                    }.accessibilityLabel("设置").accessibilityIdentifier("study.openSettings")
                    NavigationLink(value: StudyRoute.me) {
                        headerAction("我的", symbol: Icon.profile)
                    }.accessibilityLabel("我的").accessibilityIdentifier("study.openProfile")
                }.buttonStyle(.plain)
            }.foregroundStyle(Theme.ink)
        } else {
            Masthead(title: "书房", subtitle: todayReadingText,
                     kicker: "\(todayDateText) · 书刊", issue: "\(model.visibleEntries.count) VOL.")
        }
    }

    private func headerAction(_ title: LocalizedStringKey, symbol: String) -> some View {
        HStack(spacing: 5) {
            ThemeIcon(symbol: symbol, size: 18)
            Text(title).font(.subheadline)
        }
        .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
        .contentShape(Rectangle())
    }

    /// v29 导入收敛：唯一的「添书」入口，直接打开 ImportHub（含文件导入、传书方式与最近导入结果）。
    private var shelfEntryBar: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.space1))
            : AnyLayout(HStackLayout(spacing: Theme.space2))
        return layout {
            searchEntry
            addBooksMenu
        }
        .frame(maxWidth: Theme.pageWidth)
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, Theme.space2)
        .frame(maxWidth: .infinity)
        .background(Theme.bg.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { RowDivider() }
    }

    private var addBooksMenu: some View {
        Button { searching = false; showingSources = true } label: {
            Label { Text("添书") } icon: {
                Image(systemName: Icon.addBook)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: Icon.add).font(.system(size: 9, weight: .bold))
                            .offset(x: 4, y: -4)
                    }
                    .accessibilityHidden(true)
            }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onClay)
                .padding(.horizontal, Theme.space4)
                .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.rowMinHeight)
                .background(Theme.primaryFill, in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
                .contentShape(Rectangle())
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("import.book")
        .accessibilityLabel("添书")
    }

    private var searchEntry: some View {
        Button(action: startSearch) {
            HStack(spacing: Theme.space2) {
                ThemeIcon(symbol: Icon.search, size: 19)
                    .foregroundStyle(Theme.ink2)
                Text(searchText.isEmpty ? (isRoot ? "搜索书库" : "搜索书名、作者或分组") : searchText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink3)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.space4)
            .frame(minHeight: Theme.rowMinHeight)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous).strokeBorder(Theme.line, lineWidth: Theme.rule) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索所有分组中的\(kind == "comics" ? "漫画" : "书籍")")
        .accessibilityIdentifier("shelf.search")
    }

    /// 书房根工具条：左侧分类切换（书籍 / 漫画 / 分组），右侧直达视图与整理，消除松散多排堆叠。
    private var rootShelfToolbar: some View {
        VStack(alignment: .leading, spacing: Theme.space1) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.space2) {
                    kindButtons.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: Theme.space1)
                    viewOptionsButton
                    organizeButton
                }
                VStack(alignment: .leading, spacing: Theme.space2) {
                    kindSelector
                    HStack(spacing: Theme.space2) {
                        Text("全部 \(sorted.count)").font(.caption).foregroundStyle(Theme.ink2)
                        Spacer(minLength: Theme.space1)
                        viewOptionsButton
                        organizeButton
                    }
                }
            }
            if hasFilters || !searchText.isEmpty {
                Text("\(!searchText.isEmpty ? "搜索结果" : "筛选结果") · \(summary)")
                    .font(.caption).foregroundStyle(Theme.ink3)
            }
        }
    }

    private var kindSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            kindButtons
        }
    }

    private var kindButtons: some View {
        HStack(spacing: Theme.space1) {
            kindButton("书籍", value: "books")
            kindButton("漫画", value: "comics")
            Button { showingGroups.toggle() } label: {
                shelfTab("分组", selected: showingGroups)
            }.buttonStyle(.plain).accessibilityAddTraits(showingGroups ? .isSelected : [])
        }
    }

    private func shelfTab(_ title: LocalizedStringKey, selected: Bool) -> some View {
        let blocks = Theme.direction.collectionIndex != nil
        return Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(blocks ? (selected ? Theme.onClay : Theme.ink) : (selected ? Theme.accent : Theme.ink2))
            .padding(.horizontal, blocks ? Theme.space3 : Theme.space1)
            .frame(minWidth: 44, minHeight: 44)
            .background {
                if blocks {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Theme.accent : Theme.surface2)
                }
            }
            .overlay(alignment: .bottom) {
                if selected && !blocks { Capsule().fill(Theme.accent).frame(height: 2).allowsHitTesting(false) }
            }
            .contentShape(Rectangle())
    }

    private func kindButton(_ title: String, value: String) -> some View {
        let selected = kind == value && !showingGroups
        let count = model.visibleEntries.filter { value == "comics" ? $0.isComic : !$0.isComic }.count
        return Button {
            Haptics.selection()
            withAnimation(Theme.pressSpring) { kind = value; category = nil; showingGroups = false }
        } label: {
            shelfTab(LocalizedStringKey(title), selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(count) 本")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var shelfControls: some View {
        if editing {
            adaptiveRow {
                VStack(alignment: .leading, spacing: Theme.space1) {
                    Text("已选择 \(selection.count) 本书").font(Theme.serif(20)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Text(summary).font(.caption).foregroundStyle(Theme.ink3)
                }
                Spacer(minLength: Theme.space2)
                Button(selection == Set(sorted.map(\.id)) && !sorted.isEmpty ? "取消全选" : "全选") {
                    selection = selection == Set(sorted.map(\.id)) ? [] : Set(sorted.map(\.id))
                }
                .font(.subheadline.weight(.medium)).frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
                .disabled(sorted.isEmpty).accessibilityIdentifier("shelf.selectAll")
            }
        } else {
            viewOptions
            if hasFilters || !searchText.isEmpty {
                Text("\(!searchText.isEmpty ? "搜索结果" : "筛选结果") · \(summary)")
                    .font(.caption).foregroundStyle(Theme.ink3).padding(.top, Theme.space1)
            }
        }
    }

    private var scopeNotice: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            if editing {
                Text(isRoot ? "可跨分组选择。选好后用下方操作整理；新建分组在「移动分组」中。" : "选择本分组的书籍后，在下方移动、隐藏或删除。")
                    .font(.caption)
                    .foregroundStyle(Theme.ink3)
            }
            if !searchText.isEmpty && !searching {
                Label { Text(kind == "comics" ? "正在搜索所有分组中的漫画" : "正在搜索所有分组中的书籍") } icon: { ThemeIcon(symbol: Icon.search) }
                    .font(.caption)
                    .foregroundStyle(Theme.ink2)
            }
            if hasFilters {
                HStack(spacing: Theme.space2) {
                    Text([filter == "全部" ? nil : filter, category].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                    Button("清除筛选") { filter = "全部"; category = nil }
                        .font(.caption.weight(.medium))
                        .frame(minHeight: Theme.iconButtonSize)
                        .accessibilityIdentifier("shelf.clearFilters.inline")
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 浏览工具各司其职：筛选改变范围，排序改变顺序，显示改变呈现方式。
    private var viewOptions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.space2) {
                Text(searching ? "找到 \(sorted.count) 本书" : "全部 \(sorted.count)").font(.caption).foregroundStyle(Theme.ink2)
                Spacer(minLength: Theme.space1)
                if !searching { viewOptionsButton; organizeButton }
            }
            VStack(alignment: .leading, spacing: Theme.space1) {
                Text(summary).font(.caption).foregroundStyle(Theme.ink2)
                if !searching { HStack(spacing: Theme.space2) { viewOptionsButton; organizeButton } }
            }
        }
    }

    private var organizeButton: some View {
        Button(action: beginEditing) {
            Label("整理", systemImage: Icon.organize)
                .font(.caption).foregroundStyle(Theme.accent)
        }.buttonStyle(.plain)
            .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize).disabled(visibleKindEntries.isEmpty)
            .accessibilityLabel("整理书库").accessibilityIdentifier("shelf.organize")
    }

    /// 视图选项面板：筛选/排序/视图三个系统菜单与隐藏书籍合并为一张 sheet，
    /// 全部签带稳定标识，UI 测试不再穿越系统菜单。
    private var viewOptionsButton: some View {
        Button { showingViewOptions = true } label: {
            headerAction(hasFilters ? "筛选中" : "筛选", symbol: Icon.settings)
                .foregroundStyle(hasFilters ? Theme.accent : Theme.ink2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("筛选、排序与显示方式")
        .accessibilityValue(hasFilters ? [filter == "全部" ? nil : filter, category].compactMap { $0 }.joined(separator: "，") : "全部状态与分类，\(sortLabel)")
        .accessibilityIdentifier("shelf.viewOptions")
    }

    /// 视图选项面板内容；presentation 挂在 shelfNavigation（稳定祖先）而非按钮本身。
    private var viewOptionsPanel: some View {
        SheetChrome(title: "书架视图", onClose: { showingViewOptions = false }) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.space5) {
                    optionGroup("阅读状态") {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Theme.space2) { filterChips }
                            VStack(alignment: .leading, spacing: Theme.space2) { filterChips }
                        }
                    }
                    optionGroup("分类") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Theme.space2) { categoryChips }
                        }
                    }
                    optionGroup("排序") {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Theme.space2) { sortChips }
                            VStack(alignment: .leading, spacing: Theme.space2) { sortChips }
                        }
                    }
                    optionGroup("显示方式") {
                        if Theme.direction.collectionIndex != nil {
                            optionChip("主题默认", selected: layout == nil, id: "shelf.layout.theme") { layout = nil }
                                .disabled(typeSize.isAccessibilitySize)
                        }
                        HStack(spacing: Theme.space2) {
                            optionChip("封面网格", selected: !themeLayout && !useList, id: "shelf.layout.grid") { layout = "grid" }
                            optionChip("书目列表", selected: !themeLayout && useList, id: "shelf.layout.list") { layout = "list" }
                        }
                        .disabled(typeSize.isAccessibilitySize)
                    }
                    optionGroup("隐藏书籍") {
                        if model.hiddenUnlocked {
                            optionChip("收起隐藏书籍", selected: false, id: "shelf.hidden") { model.hiddenUnlocked = false }
                        } else {
                            optionChip("显示隐藏书籍", selected: false, id: "shelf.hidden") { Task { await model.unlockHidden() } }
                        }
                    }
                    if hasFilters {
                        Button("清除筛选") { filter = "全部"; category = nil }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("shelf.clearFilters")
                    }
                }
                .padding(.vertical, Theme.space2)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func optionGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            Text(title).mastheadStyle()
            content()
        }
    }

    private func optionChip(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(L(title)) }
            .buttonStyle(ChipPillStyle(selected: selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(id)
    }

    @ViewBuilder private var filterChips: some View {
        optionChip("全部", selected: filter == "全部", id: "shelf.filter.all") { filter = "全部" }
        optionChip("在读", selected: filter == "在读", id: "shelf.filter.reading") { filter = "在读" }
        optionChip("待读", selected: filter == "未开卷", id: "shelf.filter.pending") { filter = "未开卷" }
        optionChip("读完", selected: filter == "读完", id: "shelf.filter.finished") { filter = "读完" }
    }

    @ViewBuilder private var categoryChips: some View {
        optionChip("全部分类", selected: category == nil, id: "shelf.category.all") { category = nil }
        ForEach(categories, id: \.self) { name in
            optionChip(name, selected: category == name, id: "shelf.category.\(name)") { category = name }
        }
    }

    @ViewBuilder private var sortChips: some View {
        optionChip("最近阅读", selected: activeSortOrder == "recent", id: "shelf.sort.recent") { applySortOrder("recent") }
        optionChip("阅读进度", selected: activeSortOrder == "progress", id: "shelf.sort.progress") { applySortOrder("progress") }
        optionChip("书名", selected: activeSortOrder == "title", id: "shelf.sort.title") { applySortOrder("title") }
        optionChip("作者", selected: activeSortOrder == "author", id: "shelf.sort.author") { applySortOrder("author") }
        optionChip("添加时间", selected: activeSortOrder == "added", id: "shelf.sort.added") { applySortOrder("added") }
        optionChip("手动排序", selected: activeSortOrder == "manual", id: "shelf.sort.manual") { applySortOrder("manual") }
    }

    // MARK: 主入口：添加、搜索、整理

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if editing {
            ToolbarItem(placement: .topBarTrailing) {
                Button("取消整理", action: finishEditing)
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: Theme.iconButtonSize)
                    .accessibilityIdentifier("shelf.finishOrganizing")
            }
        } else if !isRoot && searching {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { searching = false; showingSources = true } label: {
                    Text("添书").font(.subheadline.weight(.medium)).frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
                }
                .accessibilityIdentifier("import.book")
                .accessibilityLabel("添书")
                Button(action: beginEditing) {
                    Text("整理").font(.subheadline.weight(.medium)).frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
                }
                .disabled(visibleKindEntries.isEmpty)
                .accessibilityIdentifier("shelf.organize")
                viewOptionsButton
            }
        }
    }

    private var shelfSearchBar: some View {
        VStack(alignment: .leading, spacing: Theme.space4) {
            EditorialIntro(title: "搜索书库", detail: "在所有分组中查找书名、作者与分类", eyebrow: "查找")
            HStack(spacing: Theme.space2) {
                HStack(spacing: Theme.space2) {
                    ThemeIcon(symbol: Icon.search, size: 22)
                        .foregroundStyle(Theme.ink3)
                    TextField("书名、作者、分类或分组", text: $query)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .focused($searchFocused)
                        .onSubmit { rememberSearch(); searchFocused = false }
                        .accessibilityLabel(kind == "comics" ? "搜索所有分组中的漫画" : "搜索所有分组中的书籍")
                        .accessibilityIdentifier("shelf.search-field")
                    if !query.isEmpty {
                        Button { query = ""; searchFocused = true } label: {
                            ThemeIcon(symbol: Icon.clearText)
                                .foregroundStyle(Theme.ink3)
                                .frame(width: Theme.iconButtonSize, height: Theme.iconButtonSize)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索文字")
                    }
                }
                .padding(.leading, Theme.space4)
                .padding(.trailing, query.isEmpty ? Theme.space4 : 0)
                .frame(minHeight: Theme.rowMinHeight)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                Button("取消", action: cancelSearch)
                    .font(.subheadline)
                    .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
            }
            Text(kind == "comics" ? "搜索所有分组中的漫画" : "搜索所有分组中的书籍")
                .font(.caption)
                .foregroundStyle(Theme.ink3)
            Button { showingFullText = true } label: {
                Label("全文搜索正文", systemImage: "text.viewfinder")
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: Theme.iconButtonSize)
            }
            .accessibilityIdentifier("shelf.fulltext")
        }
        .frame(maxWidth: .infinity)
        .onAppear { searchFocused = true }
        .sheet(isPresented: $showingFullText) {
            NavigationStack { FullTextSearchView().environmentObject(model) }
        }
    }

    private func consumeSearchRequest() {
        guard isRoot, model.shelfSearchRequested else { return }
        model.shelfSearchRequested = false
        startSearch()
    }

    private func startSearch() {
        showingGroups = false
        filter = "全部"
        category = nil
        searching = true
        searchFocused = true
    }

    private func cancelSearch() {
        rememberSearch()
        searchFocused = false
        searching = false
        query = ""
    }

    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: Theme.space3) {
            if !savedSearches.isEmpty {
                HStack {
                    SectionHeader(title: "最近搜索")
                    Spacer()
                    Button("清空") { savedSearches = "" }.font(.caption).frame(minHeight: Theme.iconButtonSize)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.space2) {
                        ForEach(savedSearches.split(separator: "\n").map(String.init), id: \.self) { term in
                            Button { query = term; searchFocused = false } label: {
                                Text(term).font(.caption).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
                                    .background(Theme.surface2, in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            Text("搜索覆盖所有分组。隐藏书籍需验证后查看。")
                .font(.caption).foregroundStyle(Theme.ink2).padding(Theme.space4).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    private func rememberSearch() {
        savedSearches = ShelfSearchPrivacy.rememberedSearches(savedSearches, term: searchText, hiddenUnlocked: model.hiddenUnlocked)
    }

    // MARK: 空态

    @ViewBuilder
    private var emptyState: some View {
        if isRoot && !editing && !searching && !hasFilters && !showingGroups
            && visibleKindEntries.isEmpty && Theme.direction.collectionIndex != nil {
            EditionArtwork(theme: Theme.direction, animated: true)
                .frame(height: 156).frame(maxWidth: .infinity).padding(.top, Theme.space4)
            RomanticMottoBadge(theme: Theme.direction)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, Theme.space2)
        }
        if !searchText.isEmpty {
            EmptyState(title: "没有符合条件的书", detail: "换个关键词，或调整筛选。")
        } else if kind == "comics" && isRoot && visibleKindEntries.isEmpty {
            EmptyState(title: "还没有漫画", detail: "导入 CBZ、CBT 或图片 ZIP 压缩包，会在这里以漫画模式阅读。",
                       actionTitle: "导入漫画") { showingSources = true }
        } else if !model.visibleEntries.contains(where: { !$0.sample }) {
            EmptyState(title: L("从第一本书开始"), detail: L("支持 EPUB、TXT、PDF、MOBI、AZW3、CBZ、CBT 与听页备份，也可使用 WiFi 传书、WebDAV 或 OPDS。"),
                       actionTitle: L("导入书籍")) { showingSources = true }
        } else {
            EmptyState(title: isRoot ? "没有符合条件的书" : "这个分组是空的",
                       detail: isRoot ? "换个关键词，或调整筛选。" : "回到书库点右上角「整理」，选择书籍后通过「移动分组」移入这里。")
        }
    }

    // MARK: 网格（书阁陈列）

    // 图书详情仍有独立入口。辅助功能字号、搜索和整理走通用列表。
    private var spineShelf: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(sorted) { entry in
                    VStack(spacing: 2) {
                        readingButton(entry) {
                            EditionSpine(entry: entry, cover: model.covers[entry.id])
                        }
                        detailLink(entry)
                    }
                    .task(id: entry.id) { await model.loadCoverIfNeeded(entry.id) }
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("shelf.spines")
    }

    private var bookGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.space3, alignment: .top), GridItem(.flexible(), spacing: Theme.space3, alignment: .top)], alignment: .leading, spacing: Theme.space5) {
            ForEach(folders, id: \.self) { path in
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink { ShelfView(group: path) } label: { folderTile(path) }
                        .accessibilityIdentifier("shelf.group.\(path)")
                        .buttonStyle(PressButtonStyle())
                        .contextMenu { folderMenu(path) }
                    folderActions(path)
                }
            }
            ForEach(sorted) { entry in
                bookCell(entry) {
                    if themeLayout {
                        FlowerCard(entry: entry, cover: model.covers[entry.id])
                    } else {
                        gridTile(entry)
                    }
                }
                .task(id: entry.id) { await model.loadCoverIfNeeded(entry.id) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelf.coverGrid")
    }

    @ViewBuilder
    private func bookCell<Content: View>(_ entry: ShelfEntry, @ViewBuilder label: () -> Content) -> some View {
        if editing {
            Button { toggle(entry.id) } label: {
                HStack(spacing: Theme.space4) {
                    ThemeIcon(symbol: Icon.selection(selection.contains(entry.id)))
                        .font(.system(size: 22)).foregroundStyle(selection.contains(entry.id) ? Theme.ink : Theme.ink3)
                    label()
                }
            }
            .buttonStyle(PressButtonStyle())
            .accessibilityLabel("\(selection.contains(entry.id) ? "取消选择" : "选择")《\(entry.title)》")
            .accessibilityAddTraits(selection.contains(entry.id) ? .isSelected : [])
        } else if useList || searching {
            adaptiveRow {
                readingButton(entry, label: label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                detailLink(entry).padding(.leading, Theme.space1)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                readingButton(entry, label: label)
                InkRule().padding(.top, Theme.space2)
                detailLink(entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func readingButton<Content: View>(_ entry: ShelfEntry, @ViewBuilder label: () -> Content) -> some View {
        Button {
            Haptics.light()
            rememberSearch()
            searching = false
            model.open(entry)
        } label: { label() }
        .buttonStyle(PressButtonStyle())
        .accessibilityIdentifier("book." + entry.id)
        .accessibilityLabel("\(entry.started ? "继续阅读" : "开始阅读")《\(entry.title)》")
        .accessibilityValue([readingSummary(entry), lastReadLabel(entry)].compactMap { $0 }.joined(separator: "，"))
        .accessibilityHint("轻点翻开正文；书籍信息与管理请使用旁边的详情按钮")
        .contextMenu { menu(entry) }
    }

    private func detailLink(_ entry: ShelfEntry) -> some View {
        NavigationLink { BookDetailView(entryID: entry.id) } label: {
            HStack(spacing: Theme.space2) {
                if !useList {
                    Text(entry.local ? (entry.started ? entry.percentText : "待读") : "iCloud")
                        .font(Theme.kicker).tracking(1)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink2)
                    Spacer(minLength: 0)
                }
                ThemeIcon(symbol: "info.circle", size: 14).foregroundStyle(Theme.accent)
                Text("详情").font(.caption).foregroundStyle(Theme.accent)
            }
            .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看《\(entry.title)》详情与管理")
        .accessibilityIdentifier("book.detail." + entry.id)
    }

    private func toggle(_ id: String) {
        Haptics.selection()
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func booksInCurrentKind(_ path: String) -> [ShelfEntry] {
        model.books(inGroup: path).filter { kind == "comics" ? $0.isComic : !$0.isComic }
    }

    /// 分组预览与当前书籍 / 漫画类型保持一致。
    private func folderTile(_ path: String) -> some View {
        let books = booksInCurrentKind(path)
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(0.75, contentMode: .fit).overlay {
                GeometryReader { geo in
                    let w = (geo.size.width - Theme.space3 * 2 - Theme.space2) / 2
                    LazyVGrid(columns: [GridItem(.fixed(w), spacing: Theme.space2), GridItem(.fixed(w), spacing: Theme.space2)], spacing: Theme.space2) {
                        ForEach(books.prefix(4)) { book in
                            CoverView(title: book.title, color: book.color, image: Theme.jacket(model.covers[book.id], bookID: book.id), width: w)
                                .task(id: book.id) { await model.loadCoverIfNeeded(book.id) }
                        }
                    }
                    .padding(Theme.space3)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
            }
            .paperPanel(inset: 0)
            .padding(.bottom, Theme.space3)
            HStack(spacing: Theme.space1) {
                ThemeIcon(symbol: Icon.folder, size: 12)
                    .foregroundStyle(Theme.ink2)
                Text(String(path.split(separator: "/").last ?? ""))
                    .font(Theme.serif(17))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .padding(.top, Theme.space2)
            Text("\(books.count) 本书")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.ink3)
                .padding(.top, Theme.space1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("分组 \(path)，\(books.count) 本")
    }

    @ViewBuilder
    private func folderMenu(_ path: String) -> some View {
        Button { renameText = String(path.split(separator: "/").last ?? ""); renaming = path } label: { Label { Text("重命名") } icon: { ThemeIcon(symbol: Icon.edit) } }
        Button(role: .destructive) { dissolvingGroup = path } label: { Label { Text("删除分组（保留书籍）") } icon: { ThemeIcon(symbol: Icon.folderRemove) } }
    }

    private func folderActions(_ path: String) -> some View {
        Menu { folderMenu(path) } label: {
            Label { Text("管理") } icon: { ThemeIcon(symbol: Icon.moreCircle) }
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.ink2)
                .frame(minWidth: Theme.rowMinHeight, minHeight: Theme.iconButtonSize)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("管理分组 \(path)")
    }

    private func gridTile(_ entry: ShelfEntry) -> some View {
        let activeTheme = AppThemeDirection.current
        let framed = activeTheme.collectionIndex != nil
        return VStack(alignment: .leading, spacing: 0) {
            FlexibleCover(title: entry.title, color: entry.color, author: entry.author, image: Theme.jacket(model.covers[entry.id], bookID: entry.id), index: nil)
                .shadow(color: activeTheme.isManga ? .clear : Color.black.opacity(activeTheme.collectionIndex != nil ? 0.12 : 0.04),
                        radius: activeTheme.collectionIndex != nil ? 8 : 5, x: 0, y: 3)
                .overlay(alignment: .topLeading) {
                    if entry.isHidden {
                        SealBadge(text: "已隐藏", color: Theme.ink2, background: Theme.surface)
                            .padding(Theme.space2)
                            .accessibilityLabel("已隐藏")
                    }
                }
            Text(entry.title)
                .font(Theme.display(16, relativeTo: .subheadline))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .padding(.top, Theme.space2)
            if entry.local && entry.started {
                ProgressLine(value: entry.readFraction, height: 2.5)
                    .padding(.top, Theme.space1)
                    .accessibilityHidden(true)
            }
            gridProgress(entry)
                .padding(.top, Theme.space1)
            if let lastRead = lastReadLabel(entry) {
                Text(lastRead)
                    .font(.caption2).foregroundStyle(Theme.ink2)
                    .lineLimit(1).padding(.top, Theme.space1)
            }
        }
        .padding(framed ? 8 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if framed {
                RoundedRectangle(cornerRadius: max(6, Theme.radius * 0.65), style: .continuous)
                    .fill(Theme.surface)
            }
        }
        .overlay {
            if framed {
                RoundedRectangle(cornerRadius: max(6, Theme.radius * 0.65), style: .continuous)
                    .strokeBorder(Theme.lineField, lineWidth: Theme.hairline)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    /// 列表行副行：作者 · 总章数（漫画按页计）。
    private func listSubtitle(_ entry: ShelfEntry) -> String {
        var parts = [entry.author.isEmpty ? "佚名" : entry.author]
        if entry.chapterCount > 0 { parts.append("\(entry.chapterCount) \(entry.isComic ? "页" : "章")") }
        if entry.local && entry.started { parts.append(entry.percentText) }
        return parts.joined(separator: " · ")
    }

    /// 列表与网格都以文字区分未读、在读、读完；进度线集中在正在读大卡。
    @ViewBuilder
    private func listProgress(_ entry: ShelfEntry) -> some View {
        if !entry.local {
            Text("iCloud 藏书").font(Theme.sans(13)).foregroundStyle(Theme.ink3)
        } else if entry.finishedAt != nil {
            Text("已读完").font(Theme.sans(13)).foregroundStyle(Theme.clayDeep)
        } else if !entry.started {
            Text("未读").font(Theme.sans(13)).foregroundStyle(Theme.ink3)
        } else {
            SealDot(text: "在读")
        }
    }

    private func gridProgress(_ entry: ShelfEntry) -> some View {
        VStack(alignment: .leading, spacing: Theme.space1) {
            Text(listSubtitle(entry)).font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink3)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            listProgress(entry)
        }
    }

    /// 阅读位置与最近时间来自阅读记录；播放、暂停和跳句不会改变这里的展示。
    private func readingSummary(_ entry: ShelfEntry) -> String {
        guard entry.local else { return "iCloud 藏书" }
        if entry.finishedAt != nil { return "已读完 · 全书进度 \(entry.percentText)" }
        guard entry.started else { return "待读" }
        let unit = entry.isComic ? "页" : "章"
        let chapter = min(max(1, entry.progress.chapter + 1), max(1, entry.chapterCount))
        return "已读 \(entry.percentText) · 第 \(chapter) / \(max(1, entry.chapterCount)) \(unit)"
    }

    private func lastReadLabel(_ entry: ShelfEntry) -> String? {
        let timestamp = model.readingRecency(for: entry)
        guard timestamp.isFinite, timestamp > 0 else { return nil }
        let date = Date(timeIntervalSince1970: timestamp / 1_000)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return L("今天读过") }
        if calendar.isDateInYesterday(date) { return L("昨天读过") }
        let format: Date.FormatStyle = calendar.isDate(date, equalTo: Date(), toGranularity: .year)
            ? .dateTime.month().day() : .dateTime.year().month().day()
        return L("上次阅读") + " · " + date.formatted(format.locale(Locale.app))
    }

    // MARK: 列表（书目长卷）

    @ViewBuilder private func listMark(_ entry: ShelfEntry, number: Int) -> some View {
        if Theme.direction.collectionIndex != nil, let cover = model.covers[entry.id] {
            CoverView(title: entry.title, color: entry.color, image: cover, width: 48)
        } else if Theme.direction.collectionIndex != nil {
            // v33 浪漫主义：统一花饰 + 衬线斜体编号，不再按主题分叉。
            ZStack {
                EditionBloom(index: entry.editionIndex).frame(width: 40, height: 40)
                Text(String(format: "%02d", number)).font(Theme.serif(13).italic())
                    .foregroundStyle(Theme.ink).offset(y: 1)
            }.frame(width: 44, height: 48).accessibilityHidden(true)
        } else {
            CoverView(title: entry.title, color: entry.color, author: entry.author,
                      image: Theme.jacket(model.covers[entry.id], bookID: entry.id), width: 60)
        }
    }

    private var bookList: some View {
        LazyVStack(spacing: 0) {
            ForEach(folders, id: \.self) { path in
                HStack(spacing: 0) {
                    NavigationLink { ShelfView(group: path) } label: {
                        HStack(spacing: Theme.space4) {
                            ThemeIcon(symbol: Icon.folderFill)
                                .font(.system(size: 22))
                                .foregroundStyle(Theme.ink)
                                .frame(width: Theme.iconButtonSize)
                            VStack(alignment: .leading, spacing: Theme.space1) {
                                Text(String(path.split(separator: "/").last ?? ""))
                                    .font(Theme.serif(17))
                                    .foregroundStyle(Theme.ink)
                                Text("\(booksInCurrentKind(path).count) 本书")
                                    .font(.caption)
                                    .foregroundStyle(Theme.ink3)
                            }
                            Spacer(minLength: Theme.space2)
                        }
                        .frame(minHeight: Theme.rowMinHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressButtonStyle())
                    .accessibilityIdentifier("shelf.group.\(path)")
                    .contextMenu { folderMenu(path) }
                    folderActions(path).padding(.trailing, Theme.space3)
                }
                RowDivider()
            }
            ForEach(Array(sorted.enumerated()), id: \.element.id) { index, row in
                HairlineRow {
                    bookCell(row) {
                        HStack(spacing: Theme.space4) {
                            if !typeSize.isAccessibilitySize || Theme.direction.collectionIndex == nil {
                                listMark(row, number: index + 1)
                            }
                            VStack(alignment: .leading, spacing: Theme.space1) {
                                Text(row.title)
                                .font(Theme.display(17, relativeTo: .headline))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                Text(listSubtitle(row))
                                .font(Theme.sans(13)).monospacedDigit()
                                .foregroundStyle(Theme.ink3)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                                if editing {
                                    Text(selection.contains(row.id) ? "已选择" : "未选择")
                                    .font(.caption).foregroundStyle(Theme.accent)
                                    .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    listProgress(row)
                                }
                                if !editing, let lastRead = lastReadLabel(row) {
                                    Text(lastRead)
                                    .font(.caption2).foregroundStyle(Theme.ink2)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, Theme.space4)
                        .frame(minHeight: Theme.rowMinHeight)
                        .contentShape(Rectangle())
                    }
                    .task(id: row.id) { await model.loadCoverIfNeeded(row.id) }
                }
            }
        }
        .padding(.vertical, Theme.space1)
        .padding(.horizontal, Theme.direction.collectionIndex != nil ? Theme.space3 : 0)
        .background(Theme.direction.collectionIndex != nil ? Theme.surface : Color.clear,
                    in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    @ViewBuilder
    private func menu(_ entry: ShelfEntry) -> some View {
        Button { model.open(entry) } label: {
            Label { Text(entry.started ? "继续阅读" : "开始阅读") } icon: { ThemeIcon(symbol: Icon.read) }
        }
        if activeSortOrder == "manual" {
            Section("手动排序") {
                Button { ManualShelfOrder.move(entry.id, in: sorted, kind: kind, by: -1); model.objectWillChange.send() } label: { Label { Text("前移一位") } icon: { ThemeIcon(symbol: "arrow.up") } }
                Button { ManualShelfOrder.move(entry.id, in: sorted, kind: kind, by: 1); model.objectWillChange.send() } label: { Label { Text("后移一位") } icon: { ThemeIcon(symbol: "arrow.down") } }
                Button { ManualShelfOrder.move(entry.id, in: sorted, kind: kind, to: 0); model.objectWillChange.send() } label: { Label { Text("移到最前") } icon: { ThemeIcon(symbol: "arrow.up.to.line") } }
                Button { ManualShelfOrder.move(entry.id, in: sorted, kind: kind, to: .max); model.objectWillChange.send() } label: { Label { Text("移到最后") } icon: { ThemeIcon(symbol: "arrow.down.to.line") } }
            }
        }
        if !entry.isComic {
            Button {
                if model.player.book?.id == entry.id { model.showingPlayer = true }
                else { model.listen(entry.id) }
            } label: {
                Label { Text(model.player.book?.id == entry.id ? "打开播放器" : "听书") } icon: { ThemeIcon(symbol: Icon.listen) }
            }
        }
        Divider()
        Button { model.setFinished([entry.id], entry.finishedAt == nil) } label: {
            Label { Text(entry.finishedAt == nil ? "标为读完" : "取消读完") } icon: { ThemeIcon(symbol: Icon.markRead) }
        }
        .accessibilityIdentifier("book.finished." + entry.id)
        Button { moveSelection = [entry.id]; moving = true } label: { Label { Text("移动分组 / 新建分组") } icon: { ThemeIcon(symbol: Icon.folder) } }
        Button { model.setHidden([entry.id], !entry.isHidden) } label: {
            Label { Text(entry.isHidden ? "取消隐藏" : "隐藏") } icon: { ThemeIcon(symbol: Icon.visibilityAction(currentlyVisible: !entry.isHidden)) }
        }
    }

    // MARK: 多选操作

    private var editBar: some View {
        VStack(spacing: Theme.space2) {
            HStack {
                Text("已选择 \(selection.count) 本")
                    .font(Theme.sans(15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.updatesFrequently)
                Spacer()
                if !selection.isEmpty && removableSelection.isEmpty {
                    Text("示例书籍可分组或隐藏")
                        .font(.caption2)
                        .foregroundStyle(Theme.ink3)
                }
            }
            .padding(.horizontal, Theme.space3)
            HStack(spacing: Theme.space2) {
                editButton("移动分组", Icon.folder, disabled: selection.isEmpty) {
                    moveSelection = selection
                    moving = true
                }.accessibilityIdentifier("shelf.move")
                editButton(allSelectedHidden ? "取消隐藏" : "隐藏", Icon.visibilityAction(currentlyVisible: !allSelectedHidden), disabled: selection.isEmpty, action: hideSelectedBooks)
                    .accessibilityIdentifier("shelf.hide")
                editButton("删除", Icon.delete, destructive: true, disabled: removableSelection.isEmpty) {
                    removalSelection = removableSelection
                    removing = true
                }.accessibilityIdentifier("shelf.delete")
            }
        }
        .padding(Theme.space3)
        .floatingPanel(cornerRadius: Theme.radius)
        .padding(.horizontal, Theme.space4)
        .padding(.bottom, Theme.space2)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func editButton(_ title: String, _ icon: String, destructive: Bool = false, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Theme.space1) {
                ThemeIcon(symbol: icon).font(.system(size: 18))
                Text(L(title)).font(.caption.weight(.medium)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(destructive ? Theme.danger : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: Theme.rowMinHeight)
            .background(destructive ? Theme.dangerSoft : Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? Theme.disabledOpacity : 1)
    }

    private func beginEditing() {
        Haptics.selection()
        searching = false
        selection = []
        moveSelection = []
        removalSelection = []
        editing = true
    }

    private func finishEditing() {
        selection = []
        moveSelection = []
        removalSelection = []
        moving = false
        removing = false
        editing = false
    }

    private func hideSelectedBooks() {
        let ids = selection
        let hiding = !allSelectedHidden
        model.setHidden(ids, hiding)
        if ids.allSatisfy({ id in model.entries.first { $0.id == id }?.isHidden == hiding }) {
            finishEditing()
            if hiding && !model.hiddenUnlocked {
                model.notify("已隐藏 \(ids.count) 本书。可在书架「更多」或设置中验证身份后显示。")
            }
        }
    }

    private func securePrivateSearch(clearHistory: Bool) {
        query = ""
        searching = false
        searchFocused = false
        selection = []
        if clearHistory { savedSearches = "" }
    }

    private func dissolveGroup(_ path: String, keepingChildren: Bool) {
        let plan = model.groupRemoval(path)
        if model.applyRemoval(plan, keepingChildren: keepingChildren) {
            undoRemoval = RemovalUndo(plan: plan, keepingChildren: keepingChildren)
        }
        dissolvingGroup = nil
    }

    private func removeSelectedBooks(_ ids: Set<String>) {
        var failures: [String] = []
        var failedIDs: Set<String> = []
        for id in ids {
            let title = model.entries.first { $0.id == id }?.title ?? "书籍"
            do { try model.removeLocal(id) }
            catch { failures.append("《\(title)》：\(error.localizedDescription)"); failedIDs.insert(id) }
        }
        removalSelection = []
        if failures.isEmpty { finishEditing() }
        else {
            selection = failedIDs.intersection(Set(model.entries.map(\.id)))
            model.message = "部分书籍未能删除：\n" + failures.joined(separator: "\n")
        }
    }

}


/// 书架排序与主题解耦：日报主题只改变呈现，只有显式选择 progress 才按进度排列。
enum ShelfSorting {
    static func sorted(_ entries: [ShelfEntry], order: String, kind: String,
                       recency: (ShelfEntry) -> Double) -> [ShelfEntry] {
        switch order {
        case "title": entries.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "author": entries.sorted { $0.author.localizedStandardCompare($1.author) == .orderedAscending }
        case "added": entries.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        case "manual": ManualShelfOrder.sorted(entries, kind: kind)
        case "progress": entries.sorted {
            if $0.readFraction != $1.readFraction { return $0.readFraction > $1.readFraction }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        default: entries.sorted { recency($0) > recency($1) }
        }
    }
}

enum ShelfSearchPrivacy {
    static func rememberedSearches(_ saved: String, term rawTerm: String, hiddenUnlocked: Bool) -> String {
        let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        // 解锁私密书后，整次搜索会话都按私密处理，避免公开词与私密结果关联后落盘。
        guard !term.isEmpty, !hiddenUnlocked else { return saved }
        let previous = saved.split(separator: "\n").map(String.init).filter { $0 != term }
        return ([term] + previous).prefix(6).joined(separator: "\n")
    }
}

private struct RemovalUndo {
    let plan: AppModel.GroupRemoval
    let keepingChildren: Bool
}

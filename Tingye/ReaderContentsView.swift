import SwiftUI
import UIKit

// MARK: - 目录

/// 全文检索保留同章内每一次命中，使用 UTF-16 坐标与正文定位保持一致。
enum ReaderSearch {
    struct Match: Identifiable, Sendable {
        var id: String { "\(index):\(offset)" }
        let index: Int
        let snippet: String
        let offset: Int
    }
    /// Recover the exact body hit range. A title-only result has no body range to decorate.
    static func hitRange(in chapter: Chapter, query: String, offset: Int) -> NSRange? {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines), text = chapter.text as NSString
        guard !keyword.isEmpty, offset >= 0, offset < text.length else { return nil }
        let range = text.range(of: keyword, options: [.caseInsensitive, .anchored], range: NSRange(location: offset, length: text.length - offset))
        return range.location == offset && range.length > 0 ? range : nil
    }
    static func matches(in chapters: [Chapter], query: String, limit: Int = 200) -> [Match] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, limit > 0 else { return [] }
        var results: [Match] = []
        for (index, chapter) in chapters.enumerated() {
            if Task.isCancelled { return [] }
            let text = chapter.text as NSString
            var cursor = 0, matchedBody = false
            while cursor < text.length {
                if Task.isCancelled { return [] }
                let range = text.range(of: keyword, options: .caseInsensitive, range: NSRange(location: cursor, length: text.length - cursor))
                guard range.location != NSNotFound, range.length > 0 else { break }
                matchedBody = true
                let start = max(0, range.location - 24), end = min(text.length, NSMaxRange(range) + 64)
                let context = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
                let snippet = (context.location > 0 ? "…" : "") + text.substring(with: context) + (NSMaxRange(context) < text.length ? "…" : "")
                results.append(Match(index: index, snippet: snippet, offset: range.location))
                if results.count >= limit { return results }
                cursor = NSMaxRange(range)
            }
            if !matchedBody, chapter.title.localizedCaseInsensitiveContains(keyword) {
                results.append(Match(index: index, snippet: String(chapter.text.prefix(80)), offset: 0))
                if results.count >= limit { return results }
            }
        }
        return results
    }
}

struct ContentsView: View {
    let book: Book
    let chapters: [Chapter]
    let currentChapter: Int
    /// 正在朗读的章（朗读这本书时），目录里标出声波
    var listeningChapter: Int? = nil
    let bookmarks: [Bookmark]
    var initialMode: Int = 0
    var startsSearching: Bool = false
    var onTarget: ((LocatorTarget) -> Void)? = nil
    let jump: (Int, Int) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    @State private var hits: [ReaderSearch.Match]? = nil
    @State private var selectedMode: Int?
    @State private var searchPresented = false
    @State private var bookmarkToRemove: Bookmark?
    @EnvironmentObject var model: AppModel
    private var mode: Int { selectedMode ?? initialMode }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var noteCount: Int { model.entries.first { $0.id == book.id }?.notes.count ?? 0 }
    private var isPageDirectory: Bool { book.isPDF && initialMode == 0 && !startsSearching }
    private var directoryDetail: String {
        if isPageDirectory { return String(localized: "共 \(chapters.count) 页 · 阅读到第 \(currentChapter + 1) 页") }
        return String(localized: "共 \(chapters.count) 章 · 阅读到第 \(currentChapter + 1) 章")
    }
    var body: some View {
        ScrollViewReader { proxy in
            List {
                if !trimmedQuery.isEmpty {
                    if let hits {
                        if !hits.isEmpty {
                            Text(hits.count >= 200 ? "显示前 200 处匹配，可输入更完整的词句缩小范围。" : "找到 \(hits.count) 处匹配")
                                .font(.caption).foregroundStyle(Theme.ink2)
                                .accessibilityIdentifier("reader.searchResultCount")
                                .listRowBackground(Color.clear)
                        }
                        ForEach(hits) { hit in
                            if chapters.indices.contains(hit.index) {
                                chapterRow(index: hit.index, chapter: chapters[hit.index], snippet: hit.snippet, matchOffset: hit.offset)
                            }
                        }
                        if hits.isEmpty {
                            ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
                        }
                    } else {
                        EditorialNotice(title: "正在搜索原文…", kind: .working)
                            .accessibilityIdentifier("reader.searchLoading")
                    }
                } else {
                    EditorialIntro(title: book.title, detail: directoryDetail,
                                   eyebrow: isPageDirectory ? "页面目录" : "目录与摘记")
                    SegmentedBar(options: [0, 1, 3, 2], selection: mode, title: { value in
                        switch value {
                        case 1: return "书签 \(bookmarks.count)"
                        case 3: return "笔记 \(noteCount)"
                        case 2: return "插图"
                        default: return isPageDirectory ? "全部页面" : "章节"
                        }
                    }, onSelect: { selectedMode = $0 })
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: Theme.space1, leading: 0, bottom: Theme.space3, trailing: 0))
                    if mode == 0 {
                        ForEach(Array(chapters.enumerated()), id: \.offset) { index, chapter in
                            chapterRow(index: index, chapter: chapter, snippet: nil, matchOffset: nil)
                        }
                    } else if mode == 3 {
                        NotesList(entryID: book.id, chapterTitle: { chapters.indices.contains($0) ? chapters[$0].title : "第 \($0 + 1) 章" }) { note in openTarget(.init(note)) }
                    } else if mode == 1 {
                        if bookmarks.isEmpty { Text("在阅读页顶部轻点书签图标，为当前页留下记号。").font(.subheadline).foregroundStyle(Theme.ink2).listRowBackground(Color.clear) }
                        ForEach(bookmarks.sorted { ($0.chapter, $0.position) < ($1.chapter, $1.position) }) { bookmark in
                            // 构建 142：跳转用锚点解析后的目标；下方移除仍用存储原坐标匹配切换。
                            HStack(spacing: 10) {
                                Button { openTarget(.init(bookmark)) } label: {
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(chapters.indices.contains(bookmark.chapter) ? chapters[bookmark.chapter].title : "第 \(bookmark.chapter + 1) 章")
                                            .font(.body).foregroundStyle(Theme.ink)
                                        Text(bookmark.excerpt).font(.caption).lineLimit(3).foregroundStyle(Theme.ink2)
                                        Label("回到此处", systemImage: Icon.jumpHere)
                                            .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("打开书签，\(bookmark.excerpt)")
                                Menu {
                                    Button { openTarget(.init(bookmark)) } label: { Label("回到此处", systemImage: Icon.read) }
                                    Button(role: .destructive) { bookmarkToRemove = bookmark } label: { Label("移除书签", systemImage: Icon.removeBookmark) }
                                } label: {
                                    Image(systemName: Icon.more).frame(width: 44, height: 44).contentShape(Rectangle())
                                }
                                .accessibilityLabel("书签的更多操作")
                            }
                            .padding(.vertical, 6).listRowBackground(Theme.surface)
                        }
                    } else {
                        let refs = imageRefs
                        if refs.isEmpty { Text("本章没有可显示的插图。").font(.subheadline).foregroundStyle(Theme.ink2).listRowBackground(Color.clear) }
                        ForEach(Array(refs.enumerated()), id: \.offset) { _, ref in IllustrationRow(book: book, ref: ref) }
                    }
                }
            }
            .editorialList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isPageDirectory ? Text("页面目录") : Text("目录与摘记"))
            .navigationBarTitleDisplayMode(.inline)
            // 半高弹层里默认搜索抽屉没有有效点击区域。书内搜索改成展开的导航栏抽屉，并只用全高弹层。
            .searchable(text: $query, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索章节与全文")
            .task(id: query) {
                let keyword = trimmedQuery
                guard !keyword.isEmpty else { hits = nil; return }
                selectedMode = 0
                hits = nil
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                let snapshot = UncheckedBox(value: chapters)
                let searchTask = Task.detached(priority: .userInitiated) { ReaderSearch.matches(in: snapshot.value, query: keyword) }
                let results = await withTaskCancellationHandler { await searchTask.value } onCancel: { searchTask.cancel() }
                if !Task.isCancelled { hits = results }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("移除这枚书签？", isPresented: Binding(get: { bookmarkToRemove != nil }, set: { if !$0 { bookmarkToRemove = nil } }), titleVisibility: .visible, presenting: bookmarkToRemove) { bookmark in
                Button("移除书签", role: .destructive) {
                    model.removeBookmark(book.id, id: bookmark.id)
                    bookmarkToRemove = nil
                }
                Button("取消", role: .cancel) { bookmarkToRemove = nil }
            } message: { _ in Text("正文与阅读进度会保留。") }
            .onAppear {
                if initialMode == 0 { proxy.scrollTo("chapter:\(currentChapter)", anchor: .center) }
                searchPresented = startsSearching
            }
        }
    }
    private func chapterRow(index: Int, chapter: Chapter, snippet: String?, matchOffset: Int?) -> some View {
        Button { open(index, chapter, matchOffset: matchOffset) } label: {
            HStack(spacing: 12) {
                Text(String(format: "%02d", index + 1)).font(.caption.weight(index == currentChapter ? .semibold : .regular)).monospacedDigit().foregroundStyle(index == currentChapter ? Theme.accent : Theme.ink3).frame(minWidth: 26, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text(chapter.title).font(Theme.serif(17)).foregroundStyle(index == currentChapter ? Theme.accent : Theme.ink)
                    if let snippet, !snippet.isEmpty { Text(snippet).font(.caption).lineLimit(2).foregroundStyle(Theme.ink2) }
                }
                Spacer()
                if index == listeningChapter { Image(systemName: Icon.listening).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent).accessibilityLabel("正在朗读") }
                if index == currentChapter {
                    SealDot(text: "在读")
                }
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(index == currentChapter ? Theme.accentSoft : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .id(matchOffset.map { "\(index):\($0)" } ?? "chapter:\(index)")
    }
    private func open(_ index: Int, _ chapter: Chapter, matchOffset: Int?) {
        guard let matchOffset else { openTarget(.init(chapter: index, position: 0)); return }
        let sentences = Sentence.split(chapter.text)
        let position = Sentence.index(at: matchOffset, in: sentences)
        // TY-17：统一按字符复核精确命中范围；标题命中无正文范围，不做词级装饰。
        let range = ReaderSearch.hitRange(in: chapter, query: query, offset: matchOffset)
        openTarget(.init(chapter: index, position: position, textRange: range, anchor: Locator.anchor(in: sentences, at: position)))
    }
    private func openTarget(_ target: LocatorTarget) {
        if let onTarget { onTarget(target); return }
        let resolved = LocatorBridge.textTarget(target, in: book).0
        jump(resolved.chapter, resolved.position)
    }
    /// 只取引用；图片由每一行在后台按需解码，多图章节打开目录不再卡顿。
    private var imageRefs: [String] {
        guard chapters.indices.contains(currentChapter) else { return [] }
        let chapter = chapters[currentChapter]
        return chapter.nativeImageRefs ?? HTMLText.imageSources(chapter.documentHTML ?? "")
    }
}

/// 绘制与触摸使用同一段行程，两端各留出半个滑块。
struct ReaderScrubScale {
    let width: CGFloat
    let count: Int
    let reversed: Bool
    static let diameter: CGFloat = 18
    private var span: CGFloat { max(1, width - Self.diameter) }
    private var maximum: Double { Double(max(1, count - 1)) }

    func center(for index: Double) -> CGFloat {
        let fraction = min(1, max(0, index / maximum))
        return Self.diameter / 2 + span * CGFloat(reversed ? 1 - fraction : fraction)
    }

    func index(at x: CGFloat) -> Double {
        let fraction = min(1, max(0, (x - Self.diameter / 2) / span))
        return Double(reversed ? 1 - fraction : fraction) * maximum
    }
}

/// 阅读定位：箭头与滑杆都只改变阅读位置。触摸松手提交，辅助功能直接调整即时提交。
struct ChapterScrubber: View {
    let chapter: Int
    let count: Int
    let isPDF: Bool
    var reversed = false
    let onStep: (Int) -> Void
    let onCommit: (Int) -> Void
    @State private var dragging = false
    @State private var draft: Double = 0
    @State private var originChapter = 0
    @State private var invalidated = false
    private var unit: String { isPDF ? "页" : "章" }
    private var leadingStep: Int { reversed ? 1 : -1 }
    private var shown: Int { max(0, min(count - 1, Int((dragging ? draft : Double(chapter)).rounded()))) }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.space2) {
                step(leadingStep).fixedSize(horizontal: true, vertical: false)
                scrubTrack.frame(minWidth: 74)
                step(-leadingStep).fixedSize(horizontal: true, vertical: false)
            }
            VStack(spacing: 0) {
                scrubTrack
                HStack { step(leadingStep); Spacer(minLength: 8); step(-leadingStep) }
            }
        }
        .buttonStyle(.plain)
        .onChange(of: chapter) { _, _ in if dragging { invalidated = true } }
    }

    private func step(_ delta: Int) -> some View {
        let previous = delta < 0
        let title = (previous ? "上一" : "下一") + unit
        let leading = delta == leadingStep
        let enabled = (0..<count).contains(chapter + delta)
        return Button { onStep(delta) } label: {
            HStack(spacing: 4) {
                if leading { ThemeIcon(symbol: Icon.back, size: 11) }
                Text(L(title)).font(.caption.weight(.medium))
                if !leading { ThemeIcon(symbol: Icon.disclosure, size: 11) }
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChapterStepButtonStyle(normal: Theme.ink2))
        .disabled(!enabled).opacity(enabled ? 1 : 0.35)
        .accessibilityIdentifier(previous ? "reader.previousChapter" : "reader.nextChapter")
    }

    /// 滑杆按章序定位，拖动仅预览，松手后才跳转。
    private var scrubTrack: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let scale = ReaderScrubScale(width: width, count: count, reversed: reversed)
            let knobCenter = scale.center(for: dragging ? draft : Double(chapter))
            let filled = reversed ? width - knobCenter : knobCenter
            ZStack(alignment: .leading) {
                ProgressLine(value: width > 0 ? Double(filled / width) : 0, track: Theme.controlTrack, height: 3)
                    .scaleEffect(x: reversed ? -1 : 1, y: 1)
                    .accessibilityHidden(true)
                Circle().fill(Theme.accent)
                    .frame(width: 10, height: 10)
                    .frame(width: ReaderScrubScale.diameter)
                    .scaleEffect(dragging ? 1.16 : 1)
                    .offset(x: knobCenter - ReaderScrubScale.diameter / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if dragging && !invalidated {
                    Text("第 \(shown + 1) \(unit)")
                        .font(.caption2.bold().monospacedDigit())
                        .foregroundStyle(Theme.onClay)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                        .offset(y: -9)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !dragging {
                            originChapter = chapter; draft = Double(chapter); invalidated = false; dragging = true
                        }
                        draft = scale.index(at: gesture.location.x)
                    }
                    .onEnded { _ in
                        let target = shown
                        dragging = false
                        if !invalidated && chapter == originChapter && target != chapter { onCommit(target) }
                    },
                including: count > 1 ? .all : .none
            )
        }
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPDF ? "页码进度" : "章节进度")
        .accessibilityValue("第 \(shown + 1) \(unit)，共 \(count) \(unit)")
        .accessibilityIdentifier("reader.chapter-progress")
        .accessibilityAdjustableAction { direction in
            // TY-20：与触摸拖动同一守卫——首末章边界只播报，不提交钳制值，避免把本章重置到第 0 句。
            let target = direction == .increment ? chapter + 1 : chapter - 1
            guard (0..<count).contains(target), target != chapter else {
                UIAccessibility.post(notification: .announcement, argument: target < 0 ? "已经是第一\(unit)" : "已经是最后一\(unit)")
                return
            }
            onCommit(target)
        }
    }


}

/// 上一章/下一章按钮：常态用传入的墨色，按下时整体转主题强调色（前景由样式统一施加，
/// 标签内部不再单独着色，否则显式色会压过样式）。
private struct ChapterStepButtonStyle: ButtonStyle {
    let normal: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Theme.accent : normal)
    }
}

/// 目录「插图」中的一行：滚动到时才在后台解码，并缩成列表宽度的缩略图，避免整章原图同时进内存。
private struct IllustrationRow: View {
    let book: Book
    let ref: String
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(Rectangle()) }
            else { Rectangle().fill(Theme.surface2).aspectRatio(16 / 10, contentMode: .fit) }
        }
        .accessibilityLabel("本章插图")
        .task(id: ref) {
            let book = book, ref = ref
            image = await Task.detached(priority: .userInitiated) {
                book.resourceData(ref).flatMap(UIImage.init(data:))?.preparingThumbnail(of: CGSize(width: 900, height: 1400))
            }.value
        }
    }
}

struct UncheckedBox<T>: @unchecked Sendable { let value: T }

import SwiftUI
import AVKit
import CoreSpotlight

/// v29「书房」根结构：单一导航（StudyRootView），书库为根页面。
/// 旧三页签 RootView 与编译期回退开关已于构建 133 清理；历史与回退说明见 Design/v29-study/DESIGN.md。

@main
struct TingyeApp: App {
    @StateObject private var model: AppModel = {
        #if DEBUG
        if UIReview.isolated {
            do { return try UIReview.makeFixture()! }
            catch { fatalError("UI fixture could not be created: \(error)") }
        }
        #endif
        return AppModel()
    }()
    init() {
        FontLibrary.registerAll()
        AppBars.apply(.current)
        // 后台预热离线词典，避免首次打开查词面板时在主线程解析整份 CSV 卡顿。
        WordDictionary.preload()
    }
    var body: some Scene {
        WindowGroup { StudyWindow().environmentObject(model) }
    }
}

private struct StudyWindow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [StudyRoute] = []
    @State private var didDriveReview = false
    @State private var appUnlocked = false
    @State private var readerImportToken = UUID()
    @State private var playerImportToken = UUID()
    @AppStorage(AppThemeDirection.storageKey) private var direction = AppThemeDirection.defaultDirection.rawValue
    @AppStorage(AnimeElementsMode.storageKey) private var animeMode = AnimeElementsMode.collection.rawValue
    @AppStorage("app.appearance") private var appearanceMode = "system"
    private var selectedTheme: AppThemeDirection { .init(storedValue: direction) }
    var body: some View {
        StudyRootView(
            path: $path,
            didDriveReview: $didDriveReview,
            appUnlocked: appUnlocked,
            readerImportToken: readerImportToken,
            playerImportToken: playerImportToken
        )
            #if DEBUG
            .modifier(UIReviewAppearance())
            #endif
            .tint(Theme.clayDeep)
            .paperBackground()
            .background(WindowAppearance(style: selectedTheme.forcesDarkAppearance ? .dark : UIUserInterfaceStyle(appearance: appearanceMode)))
            .id("\(selectedTheme.rawValue)/\(animeMode)")
            .modifier(AppLockGate(appUnlocked: $appUnlocked, onBackground: { [weak model] in
                model?.relockHiddenBooks()
                model?.notice = nil
                model?.flushPendingSaves()
            }))
            .onChange(of: scenePhase) { _, phase in
                // 启动或图标切换失败后回到前台，再核对一次当前主题的目标图标。
                if phase == .active { AppIconController.apply(selectedTheme) }
            }
            .onChange(of: selectedTheme, initial: true) { _, theme in
                AppBars.apply(theme)
                model.player.updateArtworkTheme(theme)
                AppIconController.apply(theme)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceTransparencyStatusDidChangeNotification)) { _ in
                AppBars.apply(.current)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in
                AppBars.apply(.current)
            }
            .onOpenURL {
                // 外部文件由用户明确打开，启动续读不能抢占导入界面。
                model.cancelLaunchNavigation()
                model.beginImport([$0])
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let id = SpotlightIndex.bookID(from: activity) else { return }
                TingyeIntentRouter.dispatch(.openBook(id))
            }
    }
}

#if DEBUG
/// 无头模拟器 UI 走查：以 `-uireview <场景>` 启动后直达对应界面，供截图核查。
/// 场景：now / now-listening（另一书的辅助听书）/ shelf / shelf-list / shelf-edit / sources[-wifi|-webdav]（经书库导入面板）/ stats / profile / detail / chapters / appearance / backup /
/// reader[-nochrome|-contents|-preferences|-voice|-listen] / player[-chapters|-voice] / miniplayer。
enum UIReview {
    static var isolated: Bool { ProcessInfo.processInfo.arguments.contains("-ui-fixture") }
    static var resumeEPUBFixture: UUID? {
        let args = ProcessInfo.processInfo.arguments
        guard isolated, let index = args.firstIndex(of: "-ui-resume-epub"), args.indices.contains(index + 1) else { return nil }
        return UUID(uuidString: args[index + 1])
    }
    static var showcase: Bool { isolated && ProcessInfo.processInfo.arguments.contains("-ui-showcase") }
    /// 网页外壳回归用的极小 MOBI（与 TingyeTests/Fixtures/sample.mobi 相同）。
    /// FB2 经 Readium 打开的回归样例：够长的正文让朗读在断言期间持续播放。
    static let readiumFB2 = """
    <?xml version="1.0" encoding="utf-8"?>
    <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
    <description><title-info><book-title>FB2 排版示例</book-title></title-info></description>
    <body><section><title><p>第一节</p></title>
    \(String(repeating: "<p>把日子放慢一点，书页里的风景便渐渐清晰。窗前的树影映在纸上，随<emphasis>微风</emphasis>轻轻移动。</p>", count: 12))
    </section><section><title><p>第二节</p></title><p>阅读让我们与远方相遇，也让平凡的片刻有了回声。</p></section></body></FictionBook>
    """
    static let sampleMOBI = Data(base64Encoded: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQk9PS01PQkkAAAAAAAAAAAACAAAAYAAAAAAAAAGAAAAAAQAAAAIAAAAAAE0AARAAAAAAAE1PQkkAAADoAAAAAAAA/ekAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABEgAAAAwAAAAAAAAAAAAAAAAAAAAA/////wAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAAAABFWFRIAAAAGgAAAAEAAABkAAAADumygei/hea1i+ivleS5puWQjQAACDxwPuesrOS4CIDnq6DmraPmCJaH44CCPC9wCD48bWJwOnBhCGdlYnJlYWsvCD48aDE+56ysCOS6jOWbnjwvCGgxPjxwPmhlCGxsbyBoZWxsBW88L3A+AKq7gw==") ?? Data()
    static var fileImportDirectory: URL? {
        guard isolated, screen == "sources-file-import" else { return nil }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }
    /// UI 回归只写临时书库，不修改用户书籍，也不连接云语音 / iCloud。
    @MainActor static func makeFixture() throws -> AppModel? {
        guard isolated else { return nil }
        if ProcessInfo.processInfo.arguments.contains("-ui-reset-preferences") {
            // 仅自动化临时书库：写入可修改的初值。启动参数域会锁住 @AppStorage，无法测试用户切换。
            UserDefaults.standard.set(AppThemeDirection.defaultDirection.rawValue, forKey: AppThemeDirection.storageKey)
            UserDefaults.standard.set("system", forKey: "reader.font")
            UserDefaults.standard.set(ReaderPaper.followTheme, forKey: ReaderPaper.storageKey)
            UserDefaults.standard.set(false, forKey: ReaderPaper.alwaysLightKey)
            UserDefaults.standard.set("list", forKey: "shelf.layout")
            UserDefaults.standard.set(0.0, forKey: GeneralSettings.extraDimKey)
            UserDefaults.standard.set(0.0, forKey: GeneralSettings.warmthKey)
            UserDefaults.standard.set(false, forKey: GeneralSettings.singleHandNextKey)
            for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("reader.pdfText.") {
                UserDefaults.standard.removeObject(forKey: key)
            }
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-ui-appearance"), args.indices.contains(i + 1),
               ["system", "light", "dark"].contains(args[i + 1]) {
                UserDefaults.standard.set(args[i + 1], forKey: "app.appearance")
            }
            if screen == "reader-comic" { ComicPreset.save("ltr", for: "ui-comic") }
        }
        let resumeFixture = resumeEPUBFixture
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ui-review-" + (resumeFixture ?? UUID()).uuidString)
        let disk = try LibraryDisk(owner: "fixture", base: root)
        let defaults = UserDefaults(suiteName: "ui-review.offline")!
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let sync = ProgressSync(defaults: defaults, account: { false })
        if resumeFixture != nil {
            if try disk.catalog().isEmpty {
                let book = originalReviewBook()
                try disk.write(book)
                try disk.saveCatalog([ShelfEntry(book: book, progress: .init(updatedAt: 100))])
            }
            let model = AppModel(disk: disk, progressSync: sync)
            // 复现启动期间书库暂时繁忙。临时状态结束后应能继续首次打开，而不是永久停在书架。
            model.run("正在准备书库") { try await Task.sleep(for: .seconds(3)) }
            return model
        }
        let text = (1...12).map { "第\($0)句，" + String(repeating: "安静读书，", count: 22) + "这一段结束。" }.joined()
        let first = Book(id: "ui-long", title: "一本用来检查长标题和阅读体验的书", author: "测试作者", format: "TXT", chapters: [.init(title: "第一章：长句与听书进度", text: text), .init(title: "第二章", text: text)])
        let second = Book(id: "ui-recent", title: "最近在读", format: "TXT", chapters: [.init(title: "正文", text: "另一段阅读。")])
        let books: [Book]
        if screen?.hasPrefix("reader-original") == true { books = [originalReviewBook()] }
        else if screen == "reader-pdf" || screen == "reader-pdf-scan" { books = [pdfReviewBook(scanned: screen == "reader-pdf-scan")] }
        else if screen == "reader-comic" { books = [comicReviewBook()] }
        else { books = showcase ? showcaseBooks() : [first, second] }
        guard !books.isEmpty else { throw ReaderError.message("预览示例未加载。") }
        for book in books { try disk.write(book) }
        let rows = books.enumerated().map { index, book in
            var row = ShelfEntry(book: book, progress: .init(chapter: 0, position: showcase ? (index == 0 ? 4 : 1) : (index == 0 ? 1 : 0), updatedAt: Double(books.count - index) * 100))
            row.lastActivity = .reading
            if screen == "shelf-group", index == 0 { row.group = "测试分组" }
            if screen == "now-listening" {
                // 隔离回归：最近读过第一本，之后只听了第二本，首页续读仍应属于第一本。
                let readAt = ReadingProgress.now - (book.id == "ui-long" ? 60_000 : 86_400_000)
                row.progress = .init(chapter: book.id == "ui-long" ? 1 : 0, position: 0, updatedAt: readAt)
                row.lastReadAt = readAt
                if book.id == "ui-recent" {
                    row.lastActivity = .listening
                    row.hasListened = true
                    row.listeningProgress = .init(chapter: 0, position: 0, updatedAt: ReadingProgress.now)
                }
            }
            return row
        }
        try disk.saveCatalog(rows)
        let model = AppModel(disk: disk, progressSync: sync)
        if let documents = fileImportDirectory {
            // Files publishes this folder as the app's local documents location.
            try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            try Data("从系统文件选择器导入成功。第二句。".utf8)
                .write(to: documents.appendingPathComponent("听页导入回归.txt"), options: .atomic)
        }
        if showcase {
            // 仅用于截图的演示记录；正常书库与发布构建不会生成这些数据。
            for offset in 0..<7 {
                let end = Calendar.current.date(byAdding: .day, value: -offset, to: Date())!
                let seconds = Double([18, 26, 12, 22, 0, 31, 16][offset] * 60)
                model.readingSeconds[AppModel.dayKey(end)] = seconds
                if seconds > 0 {
                    model.sessions.append(.init(bookID: books[0].id, title: books[0].title, start: end.addingTimeInterval(-seconds), end: end, seconds: seconds, listening: offset % 3 == 1))
                }
            }
        }
        return model
    }

    /// 图文和 PDF 使用独立样本，确保截图及交互测试确实覆盖原文渲染器。
    @MainActor private static func originalReviewBook() -> Book {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 240)).image { ctx in
            UIColor(hex: 0xDFE7E0).setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 240))
            UIColor(hex: 0xF9E4AC).setFill(); UIBezierPath(ovalIn: CGRect(x: 440, y: 35, width: 80, height: 80)).fill()
            UIColor(hex: 0x6A8E7A).setFill()
            let hills = UIBezierPath(); hills.move(to: CGPoint(x: 0, y: 190))
            hills.addCurve(to: CGPoint(x: 600, y: 150), controlPoint1: CGPoint(x: 180, y: 50), controlPoint2: CGPoint(x: 350, y: 260))
            hills.addLine(to: CGPoint(x: 600, y: 240)); hills.addLine(to: CGPoint(x: 0, y: 240)); hills.close(); hills.fill()
        }
        let paragraph = "把日子放慢一点，书页里的风景便渐渐清晰。窗前的树影映在纸上，随微风轻轻移动。阅读让我们与远方相遇，也让平凡的片刻有了回声。"
        let html = "<h2>第一章 · 纸上的风景</h2><p>\(paragraph)</p><figure><img src='tingye-resource:r0'><figcaption>午后，山色与树影。</figcaption></figure><blockquote>留一点安静，给正在读的这一页。</blockquote><table><tr><th>时间</th><th>阅读札记</th></tr><tr><td>清晨</td><td>读几页，迎接一天。</td></tr><tr><td>傍晚</td><td>听一章，慢慢回家。</td></tr></table>" + String(repeating: "<p>\(paragraph)</p>", count: 12)
        let css = "h2{font-size:1.35em;margin:0 0 1em}figure{margin:1em 0}figcaption{font-size:.72em;text-align:center;margin-top:.5em}blockquote{margin:1em 0;padding:.6em 1em;border-left:2px solid #8da7ff}td,th{border:1px solid #aab4c3}"
        let chapters = [Chapter(title: "第一章 · 纸上的风景", text: HTMLText.chapter(html, title: "第一章 · 纸上的风景").text, extras: ["document": .object(["html": .string(html), "css": .string(css)])]), Chapter(title: "第二章 · 安静的回声", text: paragraph, extras: ["document": .object(["html": .string("<h2>第二章 · 安静的回声</h2><p>\(paragraph)</p>"), "css": .string(css)])])]
        return Book(id: "ui-original", title: "纸上的风景", author: "听页 · 原文排版示例", format: "EPUB", chapters: chapters, extras: ["resources": .object(["r0": .string("data:image/png;base64," + (image.pngData()?.base64EncodedString() ?? ""))])])
    }

    @MainActor private static func pdfReviewBook(scanned: Bool) -> Book {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { context in
            for index in 1...2 {
                context.beginPage()
                UIColor(hex: 0xF6F0E4).setFill(); context.cgContext.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
                if scanned { continue }
                ("纸上的风景" as NSString).draw(at: CGPoint(x: 36, y: 48), withAttributes: [.font: UIFont(name: Theme.serifName, size: 28) ?? UIFont.systemFont(ofSize: 28), .foregroundColor: UIColor(hex: 0x17233A)])
                (String(repeating: "把日子放慢一点，书页里的风景便渐渐清晰。\n\n", count: 9) as NSString).draw(in: CGRect(x: 36, y: 110, width: 328, height: 400), withAttributes: [.font: UIFont.systemFont(ofSize: 16), .foregroundColor: UIColor(hex: 0x17233A)])
                ("PDF 原版页面 · \(index)" as NSString).draw(at: CGPoint(x: 36, y: 556), withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor(hex: 0x647084)])
            }
        }
        let chapters = (1...2).map {
            Chapter(title: "第 \($0) 页", text: scanned ? "" : "把日子放慢一点，书页里的风景便渐渐清晰。")
        }
        return Book(id: "ui-pdf", title: "纸上的风景 · 原版", format: "PDF", chapters: chapters, extras: ["pdf": .string(data.base64EncodedString())])
    }

    @MainActor private static func comicReviewBook() -> Book {
        var resources: [String: JSONValue] = [:]
        let chapters = (1...2).map { index in
            let key = "p\(index)"
            let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 460)).image { context in
                (index == 1 ? UIColor.systemIndigo : UIColor.systemTeal).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 300, height: 460))
            }
            resources[key] = .string("data:image/png;base64," + (image.pngData()?.base64EncodedString() ?? ""))
            return Chapter(title: "第 \(index) 页", text: "", extras: ["nativeImages": .array([.string("tingye-resource:" + key)])])
        }
        return Book(id: "ui-comic", title: "纸上的漫画", format: "CBZ", chapters: chapters,
                    extras: ["resources": .object(resources), "comic": .bool(true)])
    }
    /// 使用项目已有的公版节选与本地绘制的示意书封；不从网络取图，也不改写 Samples。
    @MainActor private static func showcaseBooks() -> [Book] {
        Samples.books.enumerated().map { index, source in
            var book = source
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 344))
            let image = renderer.image { context in
                let palettes: [(UInt32, UInt32, UInt32)] = [(0x233D36, 0x547467, 0x86A693), (0xE9DFC4, 0xB5A175, 0x8D825F), (0xDCE6EF, 0x859BB2, 0x536E8A)]
                let palette = palettes[index % palettes.count]
                UIColor(hex: palette.0).setFill(); context.fill(CGRect(x: 0, y: 0, width: 240, height: 344))
                UIColor(hex: index == 0 ? 0xEAD9A6 : 0xFCF7E9).setFill()
                UIBezierPath(ovalIn: CGRect(x: 139, y: 133, width: 63, height: 63)).fill()
                for layer in 0..<2 {
                    UIColor(hex: layer == 0 ? palette.1 : palette.2).setFill()
                    let y = CGFloat(225 + layer * 38)
                    let path = UIBezierPath()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addCurve(to: CGPoint(x: 240, y: y - 8), controlPoint1: CGPoint(x: 90, y: y - 70), controlPoint2: CGPoint(x: 150, y: y + 58))
                    path.addLine(to: CGPoint(x: 240, y: 344)); path.addLine(to: CGPoint(x: 0, y: 344)); path.close(); path.fill()
                }
                let foreground = UIColor(hex: index == 0 ? 0xFCF7E9 : 0x17233A)
                (book.title as NSString).draw(in: CGRect(x: 28, y: 36, width: 190, height: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 31, weight: .medium), .foregroundColor: foreground, .kern: 4])
                (book.author as NSString).draw(at: CGPoint(x: 30, y: 91), withAttributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: foreground])
                ("听页 · 示例节选" as NSString).draw(at: CGPoint(x: 27, y: 315), withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.white])
            }
            if let data = image.pngData() { book.fields["cover"] = .string("data:image/png;base64," + data.base64EncodedString()) }
            return book
        }
    }

    static let screen: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-uireview"), args.count > i + 1 else { return nil }
        return args[i + 1]
    }()
    /// `-uireview-chapter N`：打开书籍后直接跳到第 N 章（0 起）。
    static let chapter: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-uireview-chapter"), args.count > i + 1 else { return nil }
        return Int(args[i + 1])
    }()
}
#endif

/// 外观页及其返回路径由窗口持有，主题重建时不丢失。
enum StudyRoute: Hashable { case me, settings, appearance }

/// v29「书房」根视图：单一 NavigationStack，书库（ShelfView 本体）为根页面，
/// 阅读器经 fullScreenCover 打开，启动时按通用设置决定是否续读。
/// 「我的」的统计、书摘与设置经书库页顶部工具栏入口进入 StatsView(ji: true)，不丢任何内容。
struct StudyRootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigationHidden = false
    @Binding var path: [StudyRoute]
    @Binding var didDriveReview: Bool
    let appUnlocked: Bool
    let readerImportToken: UUID
    let playerImportToken: UUID
    private var readyForLaunchNavigation: Bool {
        scenePhase == .active && appUnlocked && !model.busy && !model.restoringLibrary
    }

    init(
        path: Binding<[StudyRoute]>,
        didDriveReview: Binding<Bool>,
        appUnlocked: Bool,
        readerImportToken: UUID,
        playerImportToken: UUID
    ) {
        _path = path
        _didDriveReview = didDriveReview
        self.appUnlocked = appUnlocked
        self.readerImportToken = readerImportToken
        self.playerImportToken = playerImportToken
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack(path: $path) {
                ShelfView()
                    .navigationDestination(for: StudyRoute.self) { route in
                        switch route {
                        case .me:
                            StatsView(ji: true, onBack: { path = [] }, openSettings: { path.append(.settings) })
                        case .settings:
                            SettingsDirectoryView()
                                .toolbar(.visible, for: .navigationBar)
                        case .appearance:
                            AppearanceView().toolbar(.visible, for: .navigationBar)
                        }
                    }
                    // ShelfView 在根目录隐藏系统导航栏，故入口放在页面顶部安全区工具栏：
                    // 图标按钮 push 到「我的」（统计 / 书摘 / 设置目录均在 StatsView 内可达）。
                    .safeAreaInset(edge: .top, spacing: 0) {
                        let activeTheme = AppThemeDirection.current
                        if activeTheme.collectionIndex == nil {
                            HStack(spacing: Theme.space2) {
                                HStack(spacing: 7) {
                                    ThemeBrandEmblem(theme: activeTheme)
                                    Text(activeTheme.brandEyebrow)
                                        .font(Theme.masthead).tracking(Theme.mastheadTracking)
                                        .foregroundStyle(Theme.ink2)
                                        .lineLimit(1)
                                }
                                .accessibilityHidden(true)
                                Spacer(minLength: 4)
                                NavigationLink(value: StudyRoute.settings) {
                                    Label("设置", systemImage: Icon.preferences)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.ink)
                                        .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressButtonStyle(scale: 0.92))
                                .accessibilityLabel("设置")
                                .accessibilityIdentifier("study.openSettings")
                                NavigationLink(value: StudyRoute.me) {
                                    let pillShape = RoundedRectangle(cornerRadius: Theme.radiusPill, style: .continuous)
                                    Label("我的", systemImage: Icon.profile)
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .padding(.horizontal, Theme.space3)
                                        .frame(minHeight: 36)
                                        .background(Theme.surface, in: pillShape)
                                        .overlay { pillShape.strokeBorder(Theme.lineField, lineWidth: Theme.rule) }
                                        .frame(minHeight: Theme.iconButtonSize)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressButtonStyle(scale: 0.92))
                                .accessibilityLabel("我的")
                                .accessibilityIdentifier("study.openProfile")
                            }
                            .padding(.horizontal, Theme.inset)
                            .padding(.vertical, 2)
                            .background(Theme.bg)
                        }
                    }
            }
            .background(Theme.bg)
            // 迷你播放器与现行一致挂在根结构下方；ShelfView 整理 / 搜索时经
            // LibraryNavigationHiddenKey 隐藏，与旧底栏的隐藏行为一致。
            if !navigationHidden {
                MiniPlayer(player: model.player)
            }
        }
        .disabled(model.restoringLibrary)
        .paperBackground()
        .overlay {
            if Theme.animeEnabled && appUnlocked && path.isEmpty && model.selectedBook == nil && !model.showingPlayer {
                Group {
                    let current = AppThemeDirection.current
                    if current == .soundField {
                        FirefliesView()
                    } else if current.collectionIndex != nil {
                        RosePetalsView()
                    } else {
                        SakuraPetalsView()
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .onPreferenceChange(LibraryNavigationHiddenKey.self) { navigationHidden = $0 }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshProgressSync()
                ReadingReminder.refresh(model: model)
            } else {
                model.flushPendingSaves()
                if phase == .background {
                    ReadingReminder.refresh(model: model)
                }
            }
        }
        .onChange(of: readyForLaunchNavigation, initial: true) { _, ready in
            if ready { handleLaunchNavigation() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .tingyePendingIntent)) { _ in
            handleLaunchNavigation()
        }
        .onChange(of: path) { _, value in
            // 待办到达时若正在详情页，先保留；返回根页面后继续执行，不能永久留在队列里。
            if value.isEmpty { handleLaunchNavigation() }
        }
        .task(id: scenePhase) {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                model.recordUsageTick(seconds: 5, appActive: scenePhase == .active)
            }
        }
        #if DEBUG
        .task {
            if UIReview.screen != nil, !didDriveReview {
                // 等导航栈就绪后再编程式到达走查场景（旧页签根同样等待 350ms）。
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                didDriveReview = true
                driveUIReview()
            }
        }
        #endif
        .onChange(of: model.selectedBook?.id) { _, id in
            if id != nil { model.holdFileImportPresentation(readerImportToken) }
        }
        .onChange(of: model.showingPlayer) { _, shown in
            if shown { model.holdFileImportPresentation(playerImportToken) }
        }
        .onChange(of: model.fileImportRequested) { _, requested in
            guard requested else { return }
            model.cancelLaunchNavigation()
            // Close outer reading/listening surfaces as well; their onDismiss releases the gate.
            model.selectedBook = nil
            model.showingPlayer = false
            model.presentRequestedFileImport()
        }
        .sheet(item: $model.fileImportPicker, onDismiss: { model.presentRequestedFileImport() }) { request in
            LocalBookPicker(multiple: request.multiple) { urls in
                model.completeFileImportSelection(urls)
            }
        }
        .fullScreenCover(item: $model.selectedBook, onDismiss: {
            model.releaseFileImportPresentation(readerImportToken)
        }) { book in
            NavigationStack {
                RoutedReaderView(book: book)
            }
                .environmentObject(model)
                .tint(Theme.clayDeep)
        }
        // 横屏 iPhone 上 sheet 会变成高大于宽的侧卡，播放器改为全屏封面，宽才能大于高。
        .fullScreenCover(isPresented: $model.showingPlayer, onDismiss: {
            model.releaseFileImportPresentation(playerImportToken)
        }) {
            PlayerView(player: model.player)
                .environmentObject(model)
        }
        .alert("操作未完成", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("关闭", role: .cancel) { model.message = nil }
        } message: { Text(L(model.message ?? "")) }
        .feedbackOverlay()
        .respectReducedMotion()
    }

    /// 启动导航的唯一入口：场景就绪（前台 + 已解锁 + 书库不忙）后调用，具体动作由 AppModel 幂等执行一次。
    @MainActor private func handleLaunchNavigation() {
        guard readyForLaunchNavigation, path.isEmpty else { return }
        model.attemptLaunchNavigation()
    }

    #if DEBUG
    /// UI 走查到达路径（替代旧页签根的同名驱动）：原先靠切页签的场景改走新结构——
    /// now = 根页面打开专注书；stats / profile / settings / privacy / appearance / backup = 编程式推「我的」页
    /// （子场景由 StatsView 自身的走查路由继续处理）；shelf 系场景根页面即书库，ShelfView 自行处理。
    private func driveUIReview() {
        guard let screen = UIReview.screen else { return }
        if screen == "now" {
            // 走查允许打开示例书，即使尚无阅读记录。
            let focus = model.lastReadingBook
                ?? model.visibleEntries.first { $0.local && !$0.isComic }
                ?? model.visibleEntries.first { $0.local }
            if let focus, !focus.isComic { model.open(focus) }
            return
        }
        if screen == "now-listening", UIReview.isolated {
            if let entry = model.entries.first(where: { $0.id == "ui-recent" }) {
                model.run("正在准备辅助听书") {
                    try preparePausedReviewPlayer(entry, showPlayer: false)
                }
            }
            return
        }
        if screen == "import-results", UIReview.isolated {
            model.run("正在导入书籍") {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                let good = folder.appendingPathComponent("成功示例.txt"), bad = folder.appendingPathComponent("失败示例.json")
                try Data("导入成功的文字。".utf8).write(to: good)
                try Data("broken".utf8).write(to: bad)
                try await model.importWithFeedback([good, bad])
            }
            return
        }
        if screen.hasPrefix("shelf") || screen == "detail" || screen == "chapters" || screen.hasPrefix("sources") { return }
        if screen.hasPrefix("stats") || ["profile", "settings", "privacy", "appearance", "backup"].contains(screen) {
            switch screen {
            case "appearance": path = [.me, .appearance]
            case "settings": path = [.me, .settings]
            default: path = [.me]
            }
            return
        }
        if screen == "comic", let comic = model.entries.first(where: \.isComic) { model.open(comic); return }
        guard let entry = model.lastBook ?? model.entries.first(where: \.local) else { return }
        if screen == "reader-original" {
            let target = model.entries.first { $0.format.uppercased() == "EPUB" } ?? entry
            if let chapter = UIReview.chapter { model.saveProgress(target.id, chapter: chapter, position: 0) }
            model.open(target)
        } else if screen == "reader-original-listen" || screen == "reader-listen" {
            let target = screen == "reader-listen" ? entry : model.entries.first { $0.format.uppercased() == "EPUB" } ?? entry
            model.run("正在打开") { [model] in
                let book = try model.book(target.id)
                model.selectedBook = book
                model.startListening(book, showPlayer: false)
            }
        } else if screen == "reader-mobi" || screen == "reader-fb2", UIReview.isolated {
            // reader-mobi / reader-fb2：导入 MOBI、FB2 样书，转成 HTML 章节后由 Readium 排版，与 EPUB 同一阅读界面。
            model.run("正在打开") { [model] in
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                let url = folder.appendingPathComponent(screen == "reader-fb2" ? "FB2 排版示例.fb2" : "MOBI 排版示例.mobi")
                try (screen == "reader-fb2" ? Data(UIReview.readiumFB2.utf8) : UIReview.sampleMOBI).write(to: url)
                let imported = try await BookImporter.read(url)
                try await model.add(imported.book, source: imported.source)
                guard let row = model.entries.first(where: { $0.id == imported.book.id }) else { return }
                model.open(row)
            }
        } else if screen.hasPrefix("reader") {
            model.open(entry)
        } else if screen == "miniplayer" {
            model.run("正在打开") { [model] in model.startListening(try model.book(entry.id), showPlayer: false) }
        } else if screen.hasPrefix("player") {
            model.run("正在打开") {
                if UIReview.isolated { try preparePausedReviewPlayer(entry, showPlayer: true) }
                else { model.startListening(try model.book(entry.id)) }
            }
        }
    }

    private func preparePausedReviewPlayer(_ entry: ShelfEntry, showPlayer: Bool) throws {
        let book = try model.book(entry.id)
        let stored = entry.listeningProgress ?? entry.progress
        let target = LocatorBridge.textTarget(.init(stored), in: book).0
        model.recordActivity(.listening, for: book.id)
        model.player.preparePausedForUIReview(book: book, chapter: target.chapter, position: target.position)
        model.showingPlayer = showPlayer
    }
    #endif
}

#if DEBUG
private struct UIReviewAppearance: ViewModifier {
    func body(content: Content) -> some View {
        content
            .transaction {
                if ProcessInfo.processInfo.arguments.contains("-ui-reduce-motion") { $0.animation = nil; $0.disablesAnimations = true }
            }
    }
}
#endif

/// 主题与 SpringBoard 图标的唯一同步入口。纯映射可在单元测试中检查，不触发系统图标切换。
@MainActor enum AppIconController {
    static func iconName(for theme: AppThemeDirection) -> String? {
        switch theme {
        case .paperEdit: "AppIcon-PaperEdit"
        case .distantPeaks: "AppIcon-DistantPeaks"
        case .swissGrid: "AppIcon-SwissGrid"
        case .soundField: "AppIcon-SoundField"
        case .parisLove: "AppIcon-ParisLove"
        case .leftBankCafe: "AppIcon-LeftBankCafe"
        case .seineNight: "AppIcon-SeineNight"
        case .provenceHoliday: "AppIcon-ProvenceHoliday"
        case .mangaShonen: "AppIcon-MangaShonen"
        case .mangaShojo: "AppIcon-MangaShojo"
        case .mangaNoir: "AppIcon-MangaNoir"
        case .mangaPop: "AppIcon-MangaPop"
        default: nil
        }
    }

    private static var queuedTheme: AppThemeDirection?
    private static var worker: Task<Void, Never>?

    static func apply(_ theme: AppThemeDirection) {
        queuedTheme = theme
        #if DEBUG
        // UI 走查只验证主题和映射，不让测试设备真的跳转到 SpringBoard 图标切换流程。
        if UIReview.isolated { queuedTheme = nil; return }
        #endif
        #if targetEnvironment(macCatalyst)
        queuedTheme = nil // Catalyst 没有可安全切换的 iOS alternate icon 生命周期。
        #else
        guard worker == nil else { return } // 快速连续切换时只保留最后一套，且串行等待系统完成。
        worker = Task { @MainActor in
            defer { worker = nil }
            while let requested = queuedTheme {
                queuedTheme = nil
                let target = iconName(for: requested)
                let application = UIApplication.shared
                guard application.supportsAlternateIcons else { continue }
                guard application.alternateIconName != target else { continue }
                do {
                    try await application.setAlternateIconName(target)
                } catch {
                    // 已完成但过期的请求不报错、不重试；队列中的最新主题会在下一步校正图标。
                    if queuedTheme == nil {
                        NSLog("Alternate app icon update failed for %@: %@", requested.rawValue, error.localizedDescription)
                    }
                }
            }
        }
        #endif
    }
}

@MainActor private enum AppBars {
    static func apply(_ direction: AppThemeDirection) {
        let palette = ThemePalette.palette(for: direction)
        let navigation = UINavigationBarAppearance()
        let toolbar = UIToolbarAppearance()
        let tab = UITabBarAppearance()
        for bar: UIBarAppearance in [navigation, toolbar, tab] {
            bar.configureWithOpaqueBackground()
            bar.backgroundColor = UIColor(palette.bg)
            bar.shadowColor = .clear
        }
        navigation.shadowImage = nil
        toolbar.shadowImage = nil
        tab.shadowImage = nil
        func titleFont(_ size: CGFloat, style: UIFont.TextStyle) -> UIFont {
            let base = UIFont(name: Theme.serifName, size: size) ?? .systemFont(ofSize: size)
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
        }
        navigation.titleTextAttributes = [.foregroundColor: UIColor(palette.ink), .font: titleFont(17, style: .headline)]
        navigation.largeTitleTextAttributes = [.foregroundColor: UIColor(palette.ink), .font: titleFont(34, style: .largeTitle)]
        for layout in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            layout.normal.iconColor = UIColor(palette.ink3)
            layout.normal.titleTextAttributes = [.foregroundColor: UIColor(palette.ink3)]
            layout.selected.iconColor = UIColor(palette.accent)
            layout.selected.titleTextAttributes = [.foregroundColor: UIColor(palette.accent)]
        }
        func update(_ bar: UINavigationBar) {
            bar.standardAppearance = navigation; bar.scrollEdgeAppearance = navigation
            bar.compactAppearance = navigation; bar.compactScrollEdgeAppearance = navigation
            bar.tintColor = UIColor(palette.accent)
        }
        func updateToolbar(_ bar: UIToolbar) {
            bar.standardAppearance = toolbar; bar.scrollEdgeAppearance = toolbar
            bar.compactAppearance = toolbar; bar.compactScrollEdgeAppearance = toolbar
            bar.tintColor = UIColor(palette.accent)
        }
        func updateTab(_ bar: UITabBar) {
            bar.standardAppearance = tab; bar.scrollEdgeAppearance = tab
            bar.tintColor = UIColor(palette.accent)
        }
        update(UINavigationBar.appearance()); updateToolbar(UIToolbar.appearance()); updateTab(UITabBar.appearance())
        // appearance 代理只负责新实例；直接刷新窗口中的栏，不替换导航栈。
        func refresh(_ view: UIView) {
            switch view {
            case let bar as UINavigationBar: update(bar)
            case let bar as UIToolbar: updateToolbar(bar)
            case let bar as UITabBar: updateTab(bar)
            default: view.subviews.forEach(refresh)
            }
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach(refresh)
        }
    }
}

/// 直接设定窗口外观。SwiftUI 的 preferredColorScheme 从 .dark 改回 nil 后不会恢复系统外观，深色纸切回浅色纸会停在深色。
struct WindowAppearance: UIViewRepresentable {
    let style: UIUserInterfaceStyle
    /// 视图离开窗口时恢复的外观，如阅读页关闭后回到 App 外观；nil 表示不恢复。
    var restore: UIUserInterfaceStyle? = nil
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.restore = restore; view.style = style }
    final class Probe: UIView {
        var restore: UIUserInterfaceStyle?
        var style = UIUserInterfaceStyle.unspecified { didSet { if style != oldValue { apply() } } }
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; isHidden = true }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil, let restore { window?.overrideUserInterfaceStyle = restore }
        }
        private func apply() { window?.overrideUserInterfaceStyle = style }
    }
}

extension UIUserInterfaceStyle {
    init(appearance: String) { self = appearance == "dark" ? .dark : appearance == "light" ? .light : .unspecified }
}

// MARK: - 迷你播放器（底部导航上方）

/// 迷你播放器以中性样式保留「展开」与「播放 / 暂停」；跳句、设置和结束统一在完整听书页。
struct MiniPlayer: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var player: SpeechPlayer
    @Environment(\.dynamicTypeSize) private var typeSize
    private var layout: AnyLayout { typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4)) }
    private var residentEntry: ShelfEntry? {
        guard AppThemeDirection.current == .soundField, player.book == nil else { return nil }
        return model.visibleEntries.filter { $0.hasListened == true && $0.local && !$0.isComic }
            .max { ($0.listeningProgress?.updatedAt ?? 0) < ($1.listeningProgress?.updatedAt ?? 0) }
    }

    var body: some View {
        if let entry = residentEntry {
            restingDock(entry)
        } else if let book = player.book {
            let privateContent = MiniPlayerPrivacy.isPrivate(entry: model.entries.first { $0.id == book.id }, hiddenUnlocked: model.hiddenUnlocked)
            let activeTheme = AppThemeDirection.current
            let stage = activeTheme == .soundField
            // 版藏主题的迷你播放器统一为胶囊，颜色与描边继续服从当前主题。
            let floating = activeTheme.collectionIndex != nil
            let circularPlay = floating
            let dockRadius: CGFloat = floating ? 26 : 0
            let dockInk = floating ? Theme.onClay : Theme.ink
            let dockAccent = floating ? Theme.onClay : Theme.accent
            let dockShape = RoundedRectangle(cornerRadius: dockRadius, style: .continuous)
            VStack(spacing: 0) {
                layout {
                    Button { if !privateContent { model.showingPlayer = true } } label: {
                        HStack(spacing: 12) {
                            if privateContent {
                                ThemeIcon(symbol: Icon.hiddenBadge, size: 20).foregroundStyle(dockInk)
                                    .frame(width: 30, height: 30)
                            } else if activeTheme.collectionIndex != nil {
                                ThemeSpectrumGlyph(active: player.playing && !player.buffering, color: dockAccent, secondary: dockInk)
                                    .scaleEffect(1.35).frame(width: 30)
                            } else {
                                BookCoverView(title: book.title, color: book.color, image: model.covers[book.id], width: 26)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(MiniPlayerPrivacy.title(book.title, isPrivate: privateContent))
                                    .font(Theme.display(16, relativeTo: .subheadline))
                                    .foregroundStyle(dockInk)
                                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                                HStack(spacing: 6) {
                                    Text(subtitle(isPrivate: privateContent))
                                        .font(activeTheme.collectionIndex != nil ? .caption2.monospacedDigit() : .caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(floating ? Theme.onClay : Theme.ink2)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            ThemeIcon(symbol: Icon.expandUp, size: 16).foregroundStyle(floating ? Theme.onClay : Theme.ink3)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(privateContent ? "私密书籍，\(subtitle(isPrivate: true))" : "展开听书页：\(book.title)，\(subtitle(isPrivate: false))")
                    .accessibilityValue(player.progress.formatted(.percent.precision(.fractionLength(0))))
                    .accessibilityIdentifier("miniPlayer.open")

                    if !privateContent, let entry = model.entries.first(where: { $0.id == book.id }) {
                        let returnRadius: CGFloat = circularPlay ? 17 : min(10, Theme.buttonRadius)
                        Button {
                            Haptics.light()
                            model.open(entry, target: .init(chapter: player.chapter, position: player.position), followsSpeech: true)
                        } label: {
                            ThemeIcon(symbol: Icon.read, size: 15)
                                .foregroundStyle(Theme.ink)
                                .frame(width: 34, height: 34)
                                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: returnRadius, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: returnRadius, style: .continuous).strokeBorder(Theme.lineField, lineWidth: Theme.hairline) }
                                .contentShape(Rectangle())
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressButtonStyle(scale: 0.88))
                        .accessibilityLabel("回到朗读处：第 \(player.chapter + 1) 章")
                        .accessibilityIdentifier("miniPlayer.returnToSpeech")
                    }

                    let playRadius: CGFloat = circularPlay ? 18 : min(10, Theme.buttonRadius)
                    Button { Haptics.light(); player.toggle() } label: {
                        Group {
                            if player.buffering {
                                ProgressView().controlSize(.small).tint(floating ? Theme.accent : Theme.onClay)
                            } else {
                                ThemeIcon(symbol: Icon.playback(player.playing), size: 15, weight: .semibold)
                            }
                        }
                        .foregroundStyle(floating ? Theme.accent : Theme.onClay)
                        .frame(width: 36, height: 36)
                        .background(dockAccent, in: RoundedRectangle(cornerRadius: playRadius, style: .continuous))
                        .contentShape(Rectangle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressButtonStyle(scale: 0.88))
                    .accessibilityLabel(player.playing ? "暂停朗读" : "继续朗读")
                    .accessibilityIdentifier("miniPlayer.toggle")
                }
                .padding(.leading, floating ? 14 : Theme.inset - 4)
                .padding(.trailing, floating ? 8 : Theme.inset - 8)
                .padding(.vertical, 4)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical, floating ? 6 : Theme.space2)
            .background {
                if floating {
                    dockShape.fill(Theme.accent)
                        .shadow(color: Color.black.opacity(0.10), radius: 14, x: 0, y: 6)
                } else if stage {
                    Theme.bg
                } else {
                    Theme.surface
                }
            }
            .overlay(alignment: .top) {
                if !floating {
                    Rectangle().fill(Theme.line)
                        .frame(height: Theme.hairline)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                ProgressBar(value: player.progress, track: floating ? dockInk.opacity(0.25) : Theme.surface2, tint: dockAccent, height: 2.5)
                    .padding(.horizontal, floating ? 22 : Theme.space4)
                    .padding(.bottom, floating ? 2 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, floating ? Theme.insetCompact : 0)
            .padding(.bottom, floating ? 6 : 0)
            .padding(.top, floating ? 4 : 0)
        }
    }
    private func restingDock(_ entry: ShelfEntry) -> some View {
        HStack(spacing: 12) {
            ThemeSpectrumGlyph(active: false, color: Theme.accent, secondary: Theme.ink2)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(Theme.display(16, relativeTo: .subheadline)).foregroundStyle(Theme.ink).lineLimit(1)
                Text("上次听到这里").font(.caption2.monospacedDigit()).foregroundStyle(Theme.ink2)
            }
            Spacer(minLength: 0)
            Button {
                Haptics.light()
                model.listen(entry.id)
            } label: {
                ThemeIcon(symbol: Icon.playback(false), size: 15, weight: .semibold)
                    .foregroundStyle(Theme.onClay)
                    .frame(width: 36, height: 36)
                    .background(Theme.accent, in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("继续听《\(entry.title)》")
            .accessibilityIdentifier("miniPlayer.resumeLast")
        }
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .background(Theme.bg)
        .overlay(alignment: .top) { Rectangle().fill(Theme.accent).frame(height: 2).accessibilityHidden(true) }
    }

    private func subtitle(isPrivate: Bool) -> String {
        if isPrivate { return "\(player.playing ? "正在听" : "已暂停") · 私密内容" }
        if player.error != nil { return "朗读出错 · 轻点打开重试" }
        if player.buffering { return "正在合成语音…" }
        return "\(player.playing ? "正在听" : "已暂停") · \(player.chapterTitle.isEmpty ? "第 \(player.chapter + 1) 章" : player.chapterTitle)"
    }
}

/// 不阻断操作的成功反馈；导入失败在逐项结果页处理，删除/覆盖仍保留原确认流程。
private struct FeedbackOverlay: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @State private var showingResults = false
    @State private var importResultsToken = UUID()
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if let notice = model.notice {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: Theme.space2) {
                        Text(L(notice.text)).font(.subheadline).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Theme.space3)
                        Button { model.notice = nil } label: {
                            ThemeIcon(symbol: Icon.close).frame(width: 44, height: 44)
                        }.accessibilityLabel("关闭提示")
                    }
                    if notice.importResults {
                        Button("查看逐项结果") { model.notice = nil; showingResults = true }
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                            .accessibilityIdentifier("import.results")
                    }
                }
                .padding(.horizontal, Theme.space4)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
                .background(Theme.surface)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.clay).frame(width: 4).accessibilityHidden(true) }
                .overlay(alignment: .bottom) { RowDivider() }
            } else if model.busy {
                EmptyState(title: model.activity, detail: "", state: .loading)
                    .background(Theme.bg)
            }
        }
        .onChange(of: showingResults) { _, shown in
            if shown { model.holdFileImportPresentation(importResultsToken) }
        }
        .onChange(of: model.fileImportRequested) { _, requested in
            if requested { showingResults = false }
        }
        .sheet(isPresented: $showingResults, onDismiss: {
            model.releaseFileImportPresentation(importResultsToken)
        }) {
            NavigationStack { ImportResultsView() }.environmentObject(model).tint(Theme.clayDeep)
        }
    }
}
/// 阅读 / 听书页保持屏幕常亮：引用计数，阅读页上叠放听书页时不会提前恢复休眠。
@MainActor enum ScreenAwake {
    private(set) static var holders = 0
    static func hold(_ hold: Bool) {
        holders = max(0, holders + (hold ? 1 : -1))
        UIApplication.shared.isIdleTimerDisabled = holders > 0
    }
}

/// 页面出现时按「通用设置 › 保持屏幕常亮」偏好禁用休眠，消失时恢复；偏好改动即时生效。
private struct KeepAwakeModifier: ViewModifier {
    @AppStorage(GeneralSettings.keepAwakeKey) private var keepAwake = true
    @State private var holding = false
    func body(content: Content) -> some View {
        content
            .onAppear { apply() }
            .onDisappear { if holding { ScreenAwake.hold(false); holding = false } }
            .onChange(of: keepAwake) { apply() }
    }
    private func apply() {
        guard keepAwake != holding else { return }
        ScreenAwake.hold(keepAwake); holding = keepAwake
    }
}

extension View {
    func feedbackOverlay() -> some View { modifier(FeedbackOverlay()) }
    /// 阅读 / 听书页面保持屏幕常亮（可在通用设置关闭）。
    func keepScreenAwake() -> some View { modifier(KeepAwakeModifier()) }
}

/// 系统 AirPlay 路由选择按钮。
/// 内层按钮的系统标签会随语言变成 AirPlay 或「隔空播放」，测试和旁白都认固定标识。
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = RoutePickerView()
        view.activeTintColor = UIColor(Theme.clayDeep)
        view.tintColor = UIColor(Theme.ink)
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        (uiView as? RoutePickerView)?.markRouteButton()
    }
}

private final class RoutePickerView: AVRoutePickerView {
    override func layoutSubviews() {
        super.layoutSubviews()
        markRouteButton()
    }
    func markRouteButton() {
        markControls(in: self)
    }
    private func markControls(in view: UIView) {
        for child in view.subviews {
            if let control = child as? UIControl, control.accessibilityIdentifier != "voice.audioOutput" {
                control.accessibilityIdentifier = "voice.audioOutput"
            }
            markControls(in: child)
        }
    }
}
struct LibraryNavigationHiddenKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}


enum MiniPlayerPrivacy {
    /// 找不到目录项时也按私密处理，避免删除 / 重载目录的间隙闪出书名。
    static func isPrivate(entry: ShelfEntry?, hiddenUnlocked: Bool) -> Bool {
        !hiddenUnlocked && entry?.isHidden != false
    }
    static func title(_ title: String, isPrivate: Bool) -> String { isPrivate ? "私密书籍" : title }
}

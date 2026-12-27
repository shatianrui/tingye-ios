import SwiftUI
import Network
import UniformTypeIdentifiers

// MARK: - 书源（参照 PureLibro：WiFi 传书、WebDAV、OPDS、文件 App / 网盘 / SMB）

/// 已保存的远程书库。密码不在这里，存在钥匙串（键 `source.<id>`）。
struct RemoteSource: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case webdav, opds, smb }
    var id = UUID().uuidString
    var kind: Kind
    var name: String
    var url: String
    var username: String = ""
    var baseURL: URL? { URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)) }
    /// 基本认证头（WebDAV 与需要登录的 OPDS 共用）
    func authorization() throws -> String? {
        guard !username.isEmpty else { return nil }
        let password = try SourceStore.password(for: id)
        return "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }

    static func isValidAddress(_ raw: String, kind: Kind) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.user == nil, url.password == nil else { return false }
        if kind == .smb { return SMBAccess.target(trimmed) != nil }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host() != nil
    }
}

/// 书源密码仅用于配置的源站；书目链接和 HTTP 重定向都不能扩大认证范围。
final class SourceHTTPClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let baseURL: URL?
    private let authorization: String?

    init(baseURL: URL?, authorization: String?) {
        self.baseURL = baseURL; self.authorization = authorization
    }

    convenience init(source: RemoteSource) throws {
        let header = try source.authorization()
        self.init(baseURL: source.baseURL, authorization: header)
    }

    func authorized(_ request: URLRequest) -> URLRequest {
        var result = request
        result.setValue(Self.sameOrigin(baseURL, request.url) ? authorization : nil, forHTTPHeaderField: "Authorization")
        return result
    }

    private static func sameOrigin(_ lhs: URL?, _ rhs: URL?) -> Bool {
        guard let lhs, let rhs, let scheme = lhs.scheme?.lowercased(), ["http", "https"].contains(scheme),
              scheme == rhs.scheme?.lowercased(), let host = lhs.host?.lowercased(), host == rhs.host?.lowercased() else { return false }
        let defaultPort = scheme == "https" ? 443 : 80
        return (lhs.port ?? defaultPort) == (rhs.port ?? defaultPort)
    }

    private func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let session = session(); defer { session.invalidateAndCancel() }
        return try await session.data(for: authorized(request))
    }

    func download(for request: URLRequest) async throws -> (URL, URLResponse) {
        let session = session(); defer { session.invalidateAndCancel() }
        return try await session.download(for: authorized(request))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(authorized(request))
    }
}

enum SourceStore {
    private static let key = "sources.list"
    static func load() -> [RemoteSource] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([RemoteSource].self, from: data)) ?? []
    }
    static func password(for id: String, read: (String) throws -> Data? = { try Keychain.data($0) }) throws -> String {
        guard let data = try read("source." + id) else { return "" }
        guard let password = String(data: data, encoding: .utf8) else { throw ReaderError.message("无法读取书源密码。") }
        return password
    }
    /// nil 表示未修改，空串才删除。凭据更新失败时不提交新地址或移除连接。
    static func save(_ list: [RemoteSource], password: String?, for id: String,
                     write: (Data, String) throws -> Void = { try Keychain.save($0, key: $1) },
                     remove: (String) throws -> Void = { try Keychain.remove($0) }) throws {
        let data = try JSONEncoder().encode(list)
        if let password {
            if password.isEmpty { try remove("source." + id) }
            else { try write(Data(password.utf8), "source." + id) }
        }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct SourcesView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var sources = SourceStore.load()
    @State private var editing: RemoteSource?
    @State private var removing: RemoteSource?
    @State private var removalFailed = false
    @State private var wifi = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.space4) {
                if Theme.direction.collectionIndex != nil {
                    EditionIntro(title: "把书带到身边", detail: "从文件、电脑或远程书库，找到下一本想读的书。")
                } else {
                    Masthead(title: "把书带到身边", subtitle: "从文件、电脑或远程书库，找到下一本想读的书。", kicker: "添书", titleSize: 28)
                }
                PaperCard {
                    VStack(alignment: .leading, spacing: Theme.space3) {
                        SourceActionRow(icon: Icon.folder, title: "从文件导入", subtitle: "本机、iCloud 云盘或已连接的网盘", isCard: false)
                        // 文件选择器不在本 sheet 内呈现：同宿主还叠着编辑 sheet、移除确认框与
                        // 反馈 sheet 时，fileImporter 在 sheet 内的回调会被吞（点「打开」无反应、
                        // 选择器不关闭）。登记请求后关闭面板，onDismiss 释放占用，再由 StudyRootView 消费。
                        let importLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(spacing: Theme.space2))
                            : AnyLayout(HStackLayout(spacing: Theme.space2))
                        importLayout {
                            Button {
                                model.requestFileImport()
                                dismiss()
                            } label: {
                                Label("单本", systemImage: Icon.importSingle)
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityLabel("选择文件")
                            .accessibilityIdentifier("sources.importFile")
                            Button {
                                model.requestFileImport(multiple: true)
                                dismiss()
                            } label: {
                                Label("批量", systemImage: Icon.importMultiple)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityLabel("批量导入文件")
                            .accessibilityIdentifier("sources.importBatch")
                        }
                        .disabled(model.busy)
                        Text("普通导入选择一本即开始；多本书请使用批量导入。")
                        .font(.footnote).foregroundStyle(Theme.ink2)
                    }
                }
                NavigationLink(value: "wifi-transfer") {
                    SourceActionRow(icon: Icon.wifi, title: "从电脑传书", subtitle: "同一 WiFi 下，用浏览器发送文件")
                }
                .buttonStyle(.plain)
                sourceSectionTitle(sources.isEmpty ? "连接远程书库" : "远程书库 · \(sources.count) 个连接")
                VStack(spacing: Theme.space3) {
                    ForEach(sources) { source in
                        PaperCard {
                            HStack(spacing: 0) {
                                NavigationLink {
                                    switch source.kind {
                                        case .webdav: WebDAVBrowser(source: source, path: "")
                                        case .smb: SMBBrowser(source: source, share: nil, path: "")
                                        case .opds: OPDSBrowser(source: source, url: source.baseURL, title: source.name)
                                    }
                                } label: {
                                    SourceActionRow(icon: source.kind == .opds ? Icon.catalog : Icon.server,
                                                title: source.name, subtitle: source.baseURL?.host() ?? source.url, isCard: false)
                                }
                                Menu {
                                    Button { editing = source } label: { Label { Text("编辑连接") } icon: { ThemeIcon(symbol: Icon.edit) } }
                                    Button(role: .destructive) { removing = source } label: { Label { Text("移除连接") } icon: { ThemeIcon(symbol: Icon.delete) } }
                                } label: {
                                    ThemeIcon(symbol: Icon.more, size: 20).foregroundStyle(Theme.ink2)
                                    .frame(width: Theme.iconButtonSize, height: Theme.iconButtonSize).contentShape(Rectangle())
                                }
                                .accessibilityLabel("管理书库：\(source.name)")
                                .padding(.trailing, Theme.space1)
                            }
                        }
                        .contextMenu {
                            Button { editing = source } label: { Label { Text("编辑连接") } icon: { ThemeIcon(symbol: Icon.edit) } }
                            Button(role: .destructive) { removing = source } label: { Label { Text("移除连接") } icon: { ThemeIcon(symbol: Icon.delete) } }
                        }
                    }
                    PaperCard {
                        VStack(spacing: Theme.space3) {
                            Button { editing = RemoteSource(kind: .webdav, name: "", url: "https://") } label: {
                                SourceActionRow(icon: Icon.cloud, title: "WebDAV", subtitle: "坚果云、群晖、Nextcloud 等文件服务器", isCard: false)
                            }
                            RowDivider()
                            Button { editing = RemoteSource(kind: .smb, name: "", url: "smb://") } label: {
                                SourceActionRow(icon: Icon.server, title: "SMB", subtitle: "局域网 NAS、电脑共享文件夹", isCard: false)
                            }
                            .accessibilityIdentifier("sources.addSMB")
                            RowDivider()
                            Button { editing = RemoteSource(kind: .opds, name: "", url: "https://") } label: {
                                SourceActionRow(icon: Icon.read, title: "OPDS", subtitle: "Calibre-Web、Talebook 等书目服务", isCard: false)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                Text("支持 EPUB、TXT、MOBI、AZW3、PDF、DOCX、Markdown、CBZ、CBT 等格式。")
                    .font(.caption).foregroundStyle(Theme.ink2)
                if let report = model.importReport {
                    NavigationLink { ImportResultsView() } label: {
                        SourceActionRow(icon: Icon.importFile, title: "最近导入结果", subtitle: report.summary)
                    }.buttonStyle(.plain)
                }
                if !sources.isEmpty {
                    Text("连接只保存在这台设备。移除连接不会删除服务器文件或已导入的书籍。")
                        .font(.caption).foregroundStyle(Theme.ink2)
                }
            }
            .padding(.horizontal, Theme.inset).padding(.top, Theme.space3).padding(.bottom, Theme.space6)
            .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .paperBackground()
        .navigationDestination(for: String.self) { route in
            if route == "wifi-transfer" { WiFiTransferView() }
        }
        .navigationDestination(isPresented: $wifi) { WiFiTransferView() }
        #if DEBUG
        .task {
            if UIReview.screen == "sources-wifi" { wifi = true }
            if UIReview.screen == "sources-webdav" { editing = RemoteSource(kind: .webdav, name: "", url: "https://") }
        }
        #endif
        .sheet(item: $editing) { source in
            SourceEditor(source: source) { saved, password in
                var list = sources
                if let i = list.firstIndex(where: { $0.id == saved.id }) { list[i] = saved } else { list.append(saved) }
                try SourceStore.save(list, password: password, for: saved.id)
                sources = list
            }
        }
        .alert("未能移除连接", isPresented: $removalFailed) {
            Button("知道了", role: .cancel) {}
        } message: { Text("无法删除钥匙串中的密码，连接已保留。请解锁设备后重试。") }
        .confirmationDialog("移除书库连接？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("移除连接", role: .destructive) {
                if let source = removing { remove(source) }
                removing = nil
            }
            Button("取消", role: .cancel) { removing = nil }
        } message: { Text("将移除「\(removing?.name ?? "")」的地址和本机登录凭据。服务器文件及已导入书籍会保留。") }
    }
    private func sourceSectionTitle(_ title: String) -> some View {
        SectionHeader(title: title)
    }

    private func remove(_ source: RemoteSource) {
        let list = sources.filter { $0.id != source.id }
        do {
            try SourceStore.save(list, password: "", for: source.id)
            sources = list
        } catch { removalFailed = true }
    }
}

/// 导入面板：书库页头「＋」打开，本机文件、电脑传书与远程书库收进同一个 sheet。
struct ImportHubView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SourcesView()
                .navigationTitle("添加书籍")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }.font(Theme.sans(15, weight: .medium))
                }
            }
        }
        .tint(Theme.accent)
        .feedbackOverlay()
        .respectReducedMotion()
    }
}

private struct SourceActionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var isCard = true
    var disclosure = true
    var body: some View {
        if isCard { PaperCard { content } }
        else { content }
    }
    private var content: some View {
        HStack(spacing: Theme.space4) {
            ThemeIcon(symbol: icon).foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: Theme.space1) {
                Text(L(title)).font(Theme.display(20)).foregroundStyle(Theme.ink)
                Text(L(subtitle)).font(Theme.sans(13)).foregroundStyle(Theme.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if disclosure { ThemeIcon(symbol: Icon.disclosure, size: 13).foregroundStyle(Theme.ink4) }
        }
        .frame(minHeight: Theme.rowMinHeight).contentShape(Rectangle())
    }
}

private struct SourceEditor: View {
    @State var source: RemoteSource
    let onSave: (RemoteSource, String?) throws -> Void
    @Environment(\.dismiss) var dismiss
    @State private var password = ""
    @State private var originalPassword: String?
    @State private var readFailed = false
    @State private var saveFailed = false
    private var validAddress: Bool {
        RemoteSource.isValidAddress(source.url, kind: source.kind)
    }
    private var hasEmbeddedCredentials: Bool {
        guard let url = source.baseURL else { return false }
        return url.user != nil || url.password != nil
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.space4) {
                    Masthead(title: "连接自己的书库", subtitle: source.kind == .opds ? "保存书目地址，浏览分类并下载书籍。" : "保存服务器地址，连接后选择文件夹。", titleSize: 28)
                    PaperCard {
                        VStack(alignment: .leading, spacing: Theme.space4) {
                            fieldSection("书库信息")
                            field("名称") { TextField("为书库取一个名字", text: $source.name) }
                            field(source.kind == .opds ? "书目地址" : "服务器地址") {
                                TextField(source.kind == .smb ? "smb://192.168.1.10" : "https://", text: $source.url)
                                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            }
                            if !validAddress && source.url.count > 8 {
                                EditorialNotice(
                                    title: "请检查服务器地址",
                                    detail: hasEmbeddedCredentials
                                        ? "请勿把用户名或密码写在地址中，改填在下方访问凭据里（仅存钥匙串）。"
                                        : (source.kind == .smb ? "使用 smb:// 加 NAS 或电脑地址。" : "使用完整的 http:// 或 https:// 地址。"),
                                    kind: .failure
                                )
                            }
                        }
                    }
                    PaperCard {
                        VStack(alignment: .leading, spacing: Theme.space4) {
                            fieldSection("访问凭据 · 选填")
                            field("用户名") {
                                TextField("选填", text: $source.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            }
                            field("密码 / 应用密码") { SecureField("选填", text: $password).disabled(originalPassword == nil) }
                            if readFailed {
                                EditorialNotice(title: "无法读取书源密码", detail: "请解锁设备后重试。原密码未更改。", kind: .failure)
                                Button("重新读取密码") { loadPassword() }
                            }
                        }
                    }
                    Text(source.kind == .smb ? "填写 smb:// 加 NAS 或电脑的局域网地址，共享文件夹在连接后选择。不填用户名则以访客登录。" : source.kind == .webdav ? "填写完整的 http:// 或 https:// 地址。坚果云请使用第三方应用管理中生成的应用密码。" : "填写完整的 http:// 或 https:// 书目地址。多数 OPDS 服务无需登录，开启登录的书库请填写账号。")
                        .font(.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Theme.inset).padding(.top, Theme.space3).padding(.bottom, Theme.space5)
                .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity)
            }
            .background(Theme.bg)
            .navigationTitle(["webdav": "连接 WebDAV", "smb": "连接 SMB", "opds": "连接 OPDS"][source.kind.rawValue] ?? "连接书库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar(.visible, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: Theme.space3) {
                    Button("取消") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                    Button("保存连接") {
                        if source.name.trimmingCharacters(in: .whitespaces).isEmpty { source.name = SMBAccess.target(source.url)?.host ?? source.baseURL?.host() ?? source.kind.rawValue.uppercased() }
                        guard let originalPassword else { return }
                        do {
                            try onSave(source, password.utf8.elementsEqual(originalPassword.utf8) ? nil : password)
                            dismiss()
                        } catch { saveFailed = true }
                    }
                    .buttonStyle(PrimaryButtonStyle()).disabled(!validAddress || originalPassword == nil)
                }
                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space3)
                .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity).background(Theme.bg)
            }
            .onAppear { if originalPassword == nil { loadPassword() } }
            .alert("未能保存连接", isPresented: $saveFailed) {
                Button("知道了", role: .cancel) {}
            } message: { Text("请解锁设备后重试。已保留填写内容，原连接未更改。") }
        }
    }
    private func loadPassword() {
        do {
            password = try SourceStore.password(for: source.id)
            originalPassword = password
            readFailed = false
        } catch { readFailed = true }
    }
    private func fieldSection(_ title: String) -> some View {
        SectionHeader(title: title)
    }
    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            Text(L(title)).font(Theme.sans(13)).foregroundStyle(Theme.ink3)
            content().font(Theme.sans(16)).foregroundStyle(Theme.ink)
                .padding(.horizontal, Theme.space3).frame(minHeight: Theme.rowMinHeight)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusField))
                .overlay { RoundedRectangle(cornerRadius: Theme.radiusField).strokeBorder(Theme.lineField, lineWidth: Theme.rule) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 远程下载后导入

extension AppModel {
    /// 下载一个远程文件到临时目录并导入书库
    func importRemote(_ url: URL, name: String, source: RemoteSource) {
        run("正在下载《\((name as NSString).deletingPathExtension)》") { [self] in
            var request = URLRequest(url: url)
            request.timeoutInterval = 120
            let (temp, response) = try await SourceHTTPClient(source: source).download(for: request)
            defer { try? FileManager.default.removeItem(at: temp) }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw ReaderError.message("下载失败（HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)）。")
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("remote-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            var fileName = (name as NSString).lastPathComponent
            if (fileName as NSString).pathExtension.isEmpty, let suggested = response.suggestedFilename {
                let cleaned = (suggested as NSString).lastPathComponent
                if !cleaned.isEmpty { fileName = cleaned }
            }
            let target = folder.appendingPathComponent(fileName)
            try FileManager.default.moveItem(at: temp, to: target)
            try await importWithFeedback([target])
        }
    }
}

// MARK: - WebDAV

struct WebDAVBrowser: View {
    let source: RemoteSource
    let path: String
    @EnvironmentObject var model: AppModel
    @State private var items: [WebDAVItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    private var shown: [WebDAVItem] { query.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        List {
            Masthead(title: "远程文件", subtitle: "浏览文件夹，选择书籍后下载到本机。", titleSize: 28)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section {
                VStack(alignment: .leading, spacing: Theme.space2) {
                    Text(loading ? "WebDAV · 正在连接" : error == nil ? "WebDAV · 已连接" : "WebDAV · 连接失败")
                        .font(.caption).foregroundStyle(Theme.ink2)
                    Text(path.isEmpty ? source.name : path.removingPercentEncoding ?? path)
                        .font(.subheadline).foregroundStyle(Theme.ink)
                        .lineLimit(2)
                }.padding(.vertical, Theme.space1)
            }
            .listRowBackground(Theme.surface2)
            if let error {
                Section {
                    EditorialNotice(title: "连接暂时未完成", detail: error, kind: .failure)
                    Button("重新加载") { Task { await load() } }.disabled(loading)
                }
            }
            ForEach(shown) { item in
                if item.isFolder {
                    NavigationLink { WebDAVBrowser(source: source, path: item.path) } label: { row(item) }
                } else {
                    Button { download(item) } label: { row(item) }
                        .disabled(!ImportableFile.accepts(item.name) || model.busy)
                }
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .overlay {
            if loading { EmptyState(title: "远程文件", detail: "浏览文件夹，选择书籍后下载到本机。", state: .loading) }
            else if error == nil && shown.isEmpty {
                EmptyState(title: query.isEmpty ? "空文件夹" : "未找到匹配文件", detail: "")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .tint(Theme.clayDeep)
        .environment(\.defaultMinListRowHeight, Theme.rowMinHeight)
        .background(Theme.bg)
        .navigationTitle(path.isEmpty ? source.name : (path as NSString).lastPathComponent.removingPercentEncoding ?? path)
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .searchable(text: $query, prompt: "在当前文件夹中搜索")
        .refreshable { await load() }
        .task { await load() }
    }
    private func row(_ item: WebDAVItem) -> some View {
        let importable = ImportableFile.accepts(item.name)
        return HairlineRow(title: item.name,
            detail: item.isFolder ? "文件夹" : item.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) },
            value: item.isFolder ? nil : (importable ? "导入" : "不支持此格式"),
            symbol: item.isFolder ? Icon.folder : Icon.document)
            .modifier(RemoteRowSkin())
    }
    private func load() async {
        loading = true; defer { loading = false }
        do { items = try await WebDAV.list(source, path: path); error = nil }
        catch { self.error = error.localizedDescription }
    }
    private func download(_ item: WebDAVItem) {
        guard let url = WebDAV.url(source, path: item.path) else { return }
        model.importRemote(url, name: item.name, source: source)
    }
}

struct WebDAVItem: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    let name: String
    let isFolder: Bool
    let size: Int?
}

enum WebDAV {
    static func url(_ source: RemoteSource, path: String) -> URL? {
        guard let base = source.baseURL else { return nil }
        if path.isEmpty { return base }
        if path.hasPrefix("/") { var c = URLComponents(url: base, resolvingAgainstBaseURL: false); c?.percentEncodedPath = path; return c?.url }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    /// PROPFIND Depth: 1，按「文件夹在前、名称排序」返回下一级条目
    static func list(_ source: RemoteSource, path: String) async throws -> [WebDAVItem] {
        guard let url = url(source, path: path) else { throw ReaderError.message("WebDAV 地址无效。") }
        var request = URLRequest(url: url)
        request.httpMethod = "PROPFIND"
        request.timeoutInterval = 30
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:displayname/><d:getcontentlength/><d:resourcetype/></d:prop></d:propfind>"#.utf8)
        let (data, response) = try await SourceHTTPClient(source: source).data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw ReaderError.message("用户名或密码不正确（401）。") }
        guard status == 207 || (200..<300).contains(status) else { throw ReaderError.message("WebDAV 请求失败（HTTP \(status)）。") }
        let selfPath = url.path(percentEncoded: true)
        let parsed = MultiStatusParser.parse(data)
        return parsed.compactMap { item -> WebDAVItem? in
            let href = URL(string: item.href, relativeTo: url)?.path(percentEncoded: true) ?? item.href
            guard href.trimmingCharacters(in: CharacterSet(charactersIn: "/")) != selfPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) else { return nil }
            let raw = (href as NSString).lastPathComponent
            let name = item.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? raw.removingPercentEncoding ?? raw
            guard !name.hasPrefix(".") else { return nil }
            return WebDAVItem(path: href, name: name, isFolder: item.collection, size: item.length)
        }
        .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    private final class MultiStatusParser: NSObject, XMLParserDelegate {
        struct Item { var href = ""; var displayName: String?; var length: Int?; var collection = false }
        private var items: [Item] = []
        private var current: Item?
        private var text = ""
        static func parse(_ data: Data) -> [Item] {
            let handler = MultiStatusParser()
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = true
            parser.delegate = handler
            parser.parse()
            return handler.items
        }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            if name == "response" { current = Item() }
            if name == "collection" { current?.collection = true }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "href": current?.href = value
            case "displayname": current?.displayName = value
            case "getcontentlength": current?.length = Int(value)
            case "response": if let current { items.append(current) }; current = nil
            default: break
            }
        }
    }
}

// MARK: - OPDS

struct OPDSBrowser: View {
    let source: RemoteSource
    let url: URL?
    let title: String
    @EnvironmentObject var model: AppModel
    @State private var feed: OPDSFeed?
    @State private var loading = true
    @State private var error: String?
    @State private var searchText = ""
    @State private var remoteSearchTemplate: String?
    @State private var showingSearchResults = false
    @State private var loadedURL: URL?
    @State private var lastAttemptURL: URL?
    @State private var lastAttemptWasSearch = false
    var body: some View {
        List {
            Masthead(title: "发现下一本书", subtitle: "浏览远程分类，或在当前书目中搜索。", titleSize: 28)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if let error {
                Section {
                    EditorialNotice(title: "连接暂时未完成", detail: error, kind: .failure)
                    Button("重试此请求") { Task { await load(lastAttemptURL ?? url, searchResults: lastAttemptWasSearch) } }.disabled(loading)
                }
            }
            if showingSearchResults {
                Button("返回全部书目") { searchText = ""; Task { await load(url) } }
                    .disabled(loading)
            }
            if let feed {
                if !loading && feed.entries.isEmpty {
                    EditorialNotice(title: "这里还没有书目", detail: "可以返回分类，或下拉重新加载。")
                } else if !loading && remoteSearchTemplate == nil && !searchText.isEmpty && !feed.entries.contains(where: { ($0.title + $0.author).localizedCaseInsensitiveContains(searchText) }) {
                    EmptyState(title: "这里还没有书目", detail: "可以返回分类，或下拉重新加载。")
                }
                ForEach(feed.entries.filter { searchText.isEmpty || remoteSearchTemplate != nil || ($0.title + $0.author).localizedCaseInsensitiveContains(searchText) }) { entry in
                    if let acquisition = entry.acquisition {
                        Button { model.importRemote(acquisition.url, name: entry.title + "." + acquisition.fileExtension, source: source) } label: { bookRow(entry, acquisition) }
                            .buttonStyle(.plain)
                            .disabled(model.busy)
                    } else if let next = entry.navigation {
                        NavigationLink { OPDSBrowser(source: source, url: next, title: entry.title) } label: {
                            HairlineRow {
                                SourceActionRow(icon: Icon.folder, title: entry.title,
                                                subtitle: entry.summary.isEmpty ? "浏览书目" : entry.summary, isCard: false, disclosure: false)
                            }
                            .modifier(RemoteRowSkin())
                        }
                    }
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                if let next = feed.next {
                    NavigationLink { OPDSBrowser(source: source, url: next, title: title) } label: { Label { Text("下一页") } icon: { ThemeIcon(symbol: Icon.nextDirection) }.foregroundStyle(Theme.accent) }
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
        }
        .overlay {
            if loading { EmptyState(title: "正在读取书目…", detail: "浏览远程分类，或在当前书目中搜索。", state: .loading) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .tint(Theme.clayDeep)
        .environment(\.defaultMinListRowHeight, Theme.rowMinHeight)
        .background(Theme.bg)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .searchable(text: $searchText, prompt: remoteSearchTemplate == nil ? "筛选当前书目" : "搜索远程书目")
        .onSubmit(of: .search) {
            guard let template = remoteSearchTemplate, !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let encoded = searchText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?#"))),
                  let target = URL(string: template.replacingOccurrences(of: "{searchTerms}", with: encoded), relativeTo: url)?.absoluteURL else { return }
            Task { await load(target, searchResults: true) }
        }
        .refreshable { await load(loadedURL ?? url, searchResults: showingSearchResults) }
        .task { await load(url) }
    }
    private func bookRow(_ entry: OPDSEntry, _ acquisition: OPDSEntry.Link) -> some View {
        HairlineRow {
            HStack(spacing: Theme.space4) {
                // 缩略书封沿用 44×63pt 排版尺寸，不用于间距或圆角。
                AsyncImage(url: entry.thumbnail) { image in image.resizable().scaledToFill() } placeholder: { CoverView(title: entry.title, color: "gray", width: 44) }
                .frame(width: 44, height: 63)
                .clipShape(RoundedRectangle(cornerRadius: Theme.coverRadius(44), style: .continuous))
                VStack(alignment: .leading, spacing: Theme.space2) {
                    Text(entry.title).font(Theme.display(17, relativeTo: .headline)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !entry.author.isEmpty { Text(entry.author).font(.caption).foregroundStyle(Theme.ink3).lineLimit(1) }
                    SealBadge(text: acquisition.fileExtension.uppercased())
                }
                Spacer()
                Label { Text("导入") } icon: { ThemeIcon(symbol: Icon.downloadFile) }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
            }
            .padding(.vertical, Theme.space2)
            .contentShape(Rectangle())
        }
        .modifier(RemoteRowSkin())
    }
    private func load(_ target: URL?, searchResults: Bool = false) async {
        guard let target else { error = "OPDS 地址无效。"; loading = false; return }
        lastAttemptURL = target
        lastAttemptWasSearch = searchResults
        loading = true; defer { loading = false }
        do {
            var request = URLRequest(url: target)
            request.timeoutInterval = 30
            let client = try SourceHTTPClient(source: source)
            let (data, response) = try await client.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { throw ReaderError.message("需要登录，请在书源里填写用户名和密码（401）。") }
            guard (200..<300).contains(status) else { throw ReaderError.message("OPDS 请求失败（HTTP \(status)）。") }
            var parsed = OPDSFeed.parse(data, base: response.url ?? target)
            // OpenSearch 描述文件：再取一次得到真正的搜索模板
            if parsed.searchTemplate == nil, let description = parsed.searchDescription {
                let r = URLRequest(url: description)
                if let (d, _) = try? await client.data(for: r), let xml = String(data: d, encoding: .utf8),
                   let range = xml.range(of: #"template="([^"]+)""#, options: .regularExpression) {
                    parsed.searchTemplate = String(xml[range]).replacingOccurrences(of: "template=\"", with: "").replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "&amp;", with: "&")
                }
            }
            if !searchResults { remoteSearchTemplate = parsed.searchTemplate }
            feed = parsed
            loadedURL = target
            showingSearchResults = searchResults
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct OPDSEntry: Identifiable, Sendable {
    struct Link: Sendable { let url: URL; let type: String; let rel: String
        var fileExtension: String {
            let map = ["application/epub+zip": "epub", "application/pdf": "pdf", "text/plain": "txt", "application/x-mobipocket-ebook": "mobi",
                       "application/vnd.amazon.ebook": "azw3", "application/x-mobi8-ebook": "azw3", "application/vnd.comicbook+zip": "cbz", "application/x-cbz": "cbz",
                       "application/vnd.comicbook+tar": "cbt", "application/x-cbt": "cbt", "application/vnd.comicbook+rar": "cbr", "application/x-cbr": "cbr", "application/x-cb7": "cb7", "application/zip": "zip"]
            if let ext = map[type.components(separatedBy: ";").first ?? type] { return ext }
            let ext = url.pathExtension.lowercased()
            return ext.isEmpty ? "epub" : ext
        }
    }
    let id = UUID()
    var title = ""
    var author = ""
    var summary = ""
    var links: [Link] = []
    /// 优先 EPUB，其次其他可导入格式
    var acquisition: Link? {
        let candidates = links.filter { $0.rel.contains("acquisition") && ImportableFile.formats[$0.fileExtension.lowercased()].map { $0.rejection == nil } == true }
        return candidates.first { $0.fileExtension == "epub" } ?? candidates.first
    }
    var navigation: URL? { links.first { $0.type.contains("atom+xml") || $0.type.contains("opds") || $0.rel == "subsection" }?.url }
    var thumbnail: URL? { (links.first { $0.rel.contains("thumbnail") } ?? links.first { $0.rel.contains("image") })?.url }
}

struct OPDSFeed: Sendable {
    var entries: [OPDSEntry] = []
    var next: URL?
    var searchTemplate: String?
    var searchDescription: URL?

    static func parse(_ data: Data, base: URL) -> OPDSFeed {
        let handler = Parser(base: base)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = handler
        parser.parse()
        return handler.feed
    }

    private final class Parser: NSObject, XMLParserDelegate {
        let base: URL
        var feed = OPDSFeed()
        var entry: OPDSEntry?
        var inAuthor = false
        var text = ""
        init(base: URL) { self.base = base }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            switch name {
            case "entry": entry = OPDSEntry()
            case "author": inAuthor = true
            case "link":
                guard let href = attributes["href"], let url = URL(string: href, relativeTo: base)?.absoluteURL else { return }
                let rel = attributes["rel"] ?? "", type = attributes["type"] ?? ""
                if entry != nil { entry?.links.append(OPDSEntry.Link(url: url, type: type, rel: rel)) }
                else if rel == "next" { feed.next = url }
                else if rel == "search" {
                    if type.contains("atom") && href.contains("{searchTerms}") { feed.searchTemplate = href }
                    else { feed.searchDescription = url }
                }
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "title": if entry != nil && entry?.title.isEmpty == true { entry?.title = value }
            case "name": if inAuthor, let current = entry?.author { entry?.author = current.isEmpty ? value : current + "、" + value }
            case "author": inAuthor = false
            case "summary", "content": if entry != nil && entry?.summary.isEmpty == true { entry?.summary = value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression) }
            case "entry": if let entry { feed.entries.append(entry) }; entry = nil
            default: break
            }
        }
    }
}

// MARK: - WiFi 传书

struct WiFiTransferView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var server = WiFiTransferServer()
    @State private var copiedAddress = false
    @State private var holdingAwake = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.space4) {
                if Theme.direction.collectionIndex != nil {
                    EditionIntro(title: "从电脑传书", detail: "手机与电脑连接同一 WiFi，保持此页开启。")
                } else {
                    Masthead(title: "从电脑传书", subtitle: "手机与电脑连接同一 WiFi，保持此页开启。", kicker: "无线传输", titleSize: 28)
                }
                PaperCard {
                    VStack(alignment: .leading, spacing: Theme.space4) {
                        ThemeIcon(symbol: Icon.wifi, size: 40).foregroundStyle(Theme.ink2)
                        Text(server.address == nil ? "连接同一 WiFi" : "等待电脑连接")
                        .font(Theme.display(20)).foregroundStyle(Theme.ink)
                        if let address = server.address {
                            Text("在电脑浏览器打开").font(.caption).foregroundStyle(Theme.ink2)
                            Text(address).font(.subheadline.weight(.medium)).monospacedDigit()
                            .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Theme.space3).padding(.vertical, Theme.space2)
                            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radiusField))
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.radiusField)
                                    .strokeBorder(Theme.lineField, lineWidth: Theme.hairline)
                            }
                            Text("完整链接包含本次传书凭证")
                            .font(.caption).foregroundStyle(Theme.ink2)
                            Button {
                                UIPasteboard.general.setItems(
                                    [[UIPasteboard.typeAutomatic: address]],
                                    options: [.expirationDate: Date().addingTimeInterval(300)]
                                )
                                copiedAddress = true
                                Haptics.light()
                            } label: { Text(copiedAddress ? "地址已复制" : "复制完整地址") }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityHint("复制后可发送到准备传书的设备")
                        } else if let error = server.error {
                            EditorialNotice(title: "传书服务未能启动", detail: error, kind: .failure)
                            Button("重新连接") { copiedAddress = false; server.stop(); server.start() }
                            .buttonStyle(SecondaryButtonStyle())
                        } else {
                            ProgressView("正在启动传书服务…").font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                HStack(spacing: Theme.space3) {
                    ThemeIcon(symbol: Icon.downloadFile, size: 24).foregroundStyle(Theme.ink).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.space1) {
                        Text("本次接收").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                        Text("文件会自动加入书架").font(.caption).foregroundStyle(Theme.ink2)
                    }
                    Spacer(minLength: Theme.space2)
                    Text("\(server.received.filter { $0.hasPrefix("✓") }.count) 本")
                        .font(.caption).foregroundStyle(Theme.accent).monospacedDigit()
                }
                .padding(.vertical, Theme.space3)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Theme.line)
                        .frame(height: Theme.hairline)
                        .accessibilityHidden(true)
                }
                if let activeStatus = server.activeStatus {
                    PaperCard {
                        HStack { ProgressView(); Text(activeStatus).font(Theme.sans(13)); Spacer() }
                        SecondaryButton("取消当前传书") { server.cancelActiveUpload() }
                            .accessibilityIdentifier("wifi.cancel")
                    }
                }
                if server.received.isEmpty {
                    Text("还没有收到文件。\n从电脑选择文件，接收后会自动加入书库。")
                        .font(.caption).foregroundStyle(Theme.ink2)
                        .padding(.vertical, Theme.space4).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: Theme.space2) {
                        ForEach(Array(server.received.reversed().enumerated()), id: \.offset) { _, line in
                            HairlineRow {
                                Text(line).font(Theme.sans(13))
                                .foregroundStyle(line.hasPrefix("✗") ? Theme.danger : Theme.ink2)
                                .padding(.vertical, Theme.space3).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                Text("传书时请停留在此页，屏幕会保持常亮。离开后服务立即关闭；单个文件上限 512 MB。")
                    .font(.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.inset).padding(.top, Theme.space3).padding(.bottom, Theme.space5)
            .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity)
        }
        .navigationTitle("从电脑传书")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Theme.space3) {
                Button("返回书库") { finishTransfer(goToShelf: true) }.buttonStyle(PrimaryButtonStyle())
                Button("结束传书") { finishTransfer(goToShelf: false) }.buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space3)
            .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity).background(Theme.bg)
        }
        .background(Theme.bg)
        .onAppear {
            if !holdingAwake { ScreenAwake.hold(true); holdingAwake = true }
            server.onCancel = { model.cancelImport() }
            server.onFile = { url, updateStage in
                // AppModel 已区分解析和保存；观察它的公开阶段并同步给本页与网页。
                let observer = Task { @MainActor in
                    while !Task.isCancelled {
                        if model.importStage?.hasPrefix("正在保存") == true { updateStage(.saving) }
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    }
                }
                defer { observer.cancel() }
                do {
                    try await model.importFiles([url])
                    return "✓ " + url.lastPathComponent
                } catch {
                    return "✗ " + url.lastPathComponent + "：" + error.localizedDescription
                }
            }
            server.start()
        }
        .onDisappear {
            if holdingAwake { ScreenAwake.hold(false); holdingAwake = false }
            server.stop()
        }
    }

    private func finishTransfer(goToShelf: Bool) {
        server.stop()
        dismiss()
        if goToShelf { model.tab = 0 }
    }
}

enum WiFiTransferPhase: String, Codable, Sendable {
    case receiving, parsing, saving, cancelling, completed, failed, cancelled
    var active: Bool { switch self { case .receiving, .parsing, .saving, .cancelling: true; default: false } }
    var title: String {
        switch self {
        case .receiving: "正在传输"; case .parsing: "正在解析"; case .saving: "正在入库"
        case .cancelling: "正在取消"; case .completed: "已加入书架"; case .failed: "失败"; case .cancelled: "已取消"
        }
    }
}
struct WiFiTransferJob: Codable, Equatable, Sendable {
    let id: String, name: String
    var phase: WiFiTransferPhase
    var message: String?
    var importing = false
}
enum WiFiTransferBegin: Sendable {
    case started, existing(WiFiTransferJob), busy
}
/// 会话内的幂等记录：同一标识在解析/入库中只返回状态，不再次调用导入。
struct WiFiTransferJobStore {
    private(set) var jobs: [String: WiFiTransferJob] = [:]
    mutating func begin(id: String, name: String) -> WiFiTransferBegin {
        if let job = jobs[id], job.phase.active || job.phase == .completed { return .existing(job) }
        jobs[id] = WiFiTransferJob(id: id, name: name, phase: .receiving, message: nil)
        return .started
    }
    mutating func update(id: String, phase: WiFiTransferPhase) {
        guard var job = jobs[id], job.phase.active else { return }
        if phase == .parsing || phase == .saving { job.importing = true }
        job.phase = phase; jobs[id] = job
    }
    mutating func finish(id: String, message: String, succeeded: Bool) {
        guard var job = jobs[id] else { return }
        if job.phase == .cancelling, !succeeded { job.phase = .cancelled }
        else { job.phase = succeeded ? .completed : .failed }
        job.importing = false
        job.message = message; jobs[id] = job
    }
    mutating func cancel(id: String) {
        guard var job = jobs[id], job.phase.active else { return }
        job.phase = .cancelling; jobs[id] = job
    }
    mutating func disconnected(id: String) {
        guard var job = jobs[id], !job.importing, job.phase == .receiving || job.phase == .cancelling else { return }
        job.phase = job.phase == .cancelling ? .cancelled : .failed
        job.message = job.phase == .cancelled ? "已取消" : "连接中断，请重试"; jobs[id] = job
    }
    mutating func removeAll() { jobs.removeAll() }
}

/// 极简 HTTP 服务：口令路径下提供上传页、上传、状态查询与取消；请求体流式写入临时文件。
/// 口令每次开启随机生成并显示在地址里，同一局域网里不知道地址的人无法上传或查询任务。
@MainActor
final class WiFiTransferServer: ObservableObject {
    @Published private(set) var address: String?
    @Published private(set) var running = false
    @Published private(set) var error: String?
    @Published private(set) var received: [String] = []
    @Published private(set) var activeStatus: String?
    var onFile: ((URL, @escaping (WiFiTransferPhase) -> Void) async -> String)?
    var onCancel: (() -> Void)?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tingye.wifi-transfer")
    private var activeConnections: [ObjectIdentifier: TransferConnection] = [:]
    private var activeUpload: ObjectIdentifier?
    private var connectionJobs: [ObjectIdentifier: String] = [:]
    private var jobs = WiFiTransferJobStore()
    private var expectedHost: String?
    private var usingFallbackPort = false
    private var failedAuthAttempts = 0
    private var authLockedUntil: Date?
    private static let maxConcurrentConnections = 4
    private static let maxAuthFailures = 10
    /// 本次服务的访问口令（去掉易混淆字符，便于手输）。
    private(set) var token = ""

    nonisolated static func makeToken(length: Int = 6) -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return String((0..<length).map { _ in alphabet.randomElement()! })
    }

    func start() {
        guard listener == nil else { return }
        error = nil
        usingFallbackPort = false
        failedAuthAttempts = 0
        authLockedUntil = nil
        token = Self.makeToken()
        jobs.removeAll(); activeStatus = nil
        startListener(port: NWEndpoint.Port(rawValue: 8080) ?? .any)
    }

    private func startListener(port: NWEndpoint.Port) {
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let next = try NWListener(using: parameters, on: port)
            next.stateUpdateHandler = { [weak self, weak next] state in
                Task { @MainActor in
                    guard let self, let next, self.listener === next else { return }
                    self.update(state)
                }
            }
            next.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            next.start(queue: queue)
            self.listener = next
        } catch {
            if !usingFallbackPort {
                usingFallbackPort = true
                startListener(port: .any)
            } else {
                self.error = "无法启动传书服务：" + error.localizedDescription
            }
        }
    }

    func stop() {
        if activeUpload != nil { onCancel?() }
        listener?.cancel(); listener = nil
        for session in activeConnections.values { session.cancel() }
        activeConnections.removeAll()
        activeUpload = nil
        expectedHost = nil
        usingFallbackPort = false
        failedAuthAttempts = 0
        authLockedUntil = nil
        running = false
        address = nil
    }

    private func update(_ state: NWListener.State) {
        switch state {
        case .ready:
            running = true
            guard let ip = Self.wifiAddress() else {
                error = "没有连接 WiFi。请连接 WiFi 后重新进入此页。"
                address = nil
                expectedHost = nil
                return
            }
            let port = listener?.port?.rawValue ?? 8080
            expectedHost = "\(ip):\(port)"
            address = "http://\(ip):\(port)/\(token)"
        case .failed(let failure):
            if !usingFallbackPort, case .posix(.EADDRINUSE) = failure {
                // 8080 被占用时 NWListener 在异步回调报告 EADDRINUSE，自动回退为系统分配端口。
                listener?.cancel(); listener = nil
                usingFallbackPort = true
                startListener(port: .any)
                return
            }
            running = false
            error = "传书服务已停止：" + failure.localizedDescription
        default: break
        }
    }

    private func accept(_ connection: NWConnection) {
        guard running, activeConnections.count < Self.maxConcurrentConnections else {
            connection.cancel()
            return
        }
        let session = TransferConnection(
            connection: connection,
            queue: queue,
            token: token,
            expectedHost: expectedHost,
            checkAuthAllowed: { [weak self] in
                guard let self, self.running else { return false }
                if let until = self.authLockedUntil {
                    if Date() < until { return false }
                    self.authLockedUntil = nil
                    self.failedAuthAttempts = 0
                }
                return true
            },
            recordAuthFailure: { [weak self] in
                guard let self else { return }
                self.failedAuthAttempts += 1
                if self.failedAuthAttempts >= Self.maxAuthFailures {
                    self.authLockedUntil = Date().addingTimeInterval(30)
                }
            },
            beginUpload: { [weak self] id, transferID, name in
                guard let self, self.running else { return .busy }
                if let job = self.jobs.jobs[transferID], job.phase.active || job.phase == .completed { return .existing(job) }
                guard self.activeUpload == nil else { return .busy }
                self.activeUpload = id; self.connectionJobs[id] = transferID
                let result = self.jobs.begin(id: transferID, name: name)
                self.refreshStatus(); return result
            },
            endUpload: { [weak self] id in
                guard let self, self.activeUpload == id else { return }
                let importing = self.connectionJobs[id].flatMap { self.jobs.jobs[$0] }?.importing == true
                if !importing { self.activeUpload = nil }
            },
            onClose: { [weak self] id in
                self?.activeConnections[id] = nil
                if let transferID = self?.connectionJobs[id] { self?.jobs.disconnected(id: transferID) }
                let importing = self?.connectionJobs[id].flatMap { self?.jobs.jobs[$0] }?.importing == true
                if self?.activeUpload == id, !importing { self?.activeUpload = nil }
                self?.refreshStatus()
            },
            status: { [weak self] transferID in self?.jobs.jobs[transferID] },
            cancelUpload: { [weak self] transferID in self?.cancelUpload(transferID) },
            onFile: { [weak self] url, transferID in
                guard let self, self.running else { return "✗ 传书服务已关闭" }
                self.jobs.update(id: transferID, phase: .parsing); self.refreshStatus()
                let line = await self.onFile?(url, { [weak self] phase in
                    self?.jobs.update(id: transferID, phase: phase); self?.refreshStatus()
                }) ?? ""
                self.jobs.finish(id: transferID, message: line, succeeded: line.hasPrefix("✓"))
                self.received.append(line); self.refreshStatus()
                return line
            }
        )
        activeConnections[ObjectIdentifier(session)] = session
        session.start()
    }

    private func refreshStatus() {
        guard let activeUpload, let id = connectionJobs[activeUpload], let job = jobs.jobs[id] else { activeStatus = nil; return }
        activeStatus = job.name + "：" + job.phase.title
    }
    private func cancelUpload(_ id: String) -> WiFiTransferJob? {
        jobs.cancel(id: id)
        if let activeUpload, connectionJobs[activeUpload] == id {
            onCancel?(); activeConnections[activeUpload]?.cancel()
        }
        refreshStatus(); return jobs.jobs[id]
    }
    func cancelActiveUpload() {
        guard let activeUpload, let id = connectionJobs[activeUpload] else { return }
        _ = cancelUpload(id)
    }

    /// 局域网 IPv4 地址：优先取 en0（WiFi），热点或有线网卡连接时回退到 en* / bridge*
    nonisolated static func wifiAddress() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        var primary: String?
        var fallback: String?
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = item.pointee
            guard let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            guard name == "en0" || name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            guard !ip.isEmpty, !ip.hasPrefix("127."), !ip.hasPrefix("169.254.") else { continue }
            if name == "en0" { primary = ip }
            else if fallback == nil { fallback = ip }
        }
        return primary ?? fallback
    }
}

enum TransferRoute: Equatable {
    case page, upload, status, cancel, forbidden

    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    /// 按去掉查询串与末尾斜杠后的路径分流；口令不符一律拒绝。
    static func resolve(_ path: String, token: String) -> TransferRoute {
        let bare = String(path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        let trimmed = bare.hasSuffix("/") && bare.count > 1 ? String(bare.dropLast()) : bare
        guard !token.isEmpty else { return .forbidden }
        if constantTimeEqual(trimmed, "/" + token) { return .page }
        if constantTimeEqual(trimmed, "/" + token + "/upload") { return .upload }
        if constantTimeEqual(trimmed, "/" + token + "/status") { return .status }
        if constantTimeEqual(trimmed, "/" + token + "/cancel") { return .cancel }
        return .forbidden
    }

    /// 校验 Host 与 Origin 头，阻断 DNS 重绑定和跨站简单 POST；上传请求必须携带非空 X-File-Name。
    static func validateHeaders(_ headers: [String: String], expectedHost: String?, isUpload: Bool) -> Int? {
        if let expected = expectedHost?.lowercased(), !expected.isEmpty {
            if let host = headers["host"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !host.isEmpty, host != expected {
                return 403
            }
            if let origin = headers["origin"]?.trimmingCharacters(in: .whitespacesAndNewlines), !origin.isEmpty {
                guard let url = URL(string: origin),
                      let scheme = url.scheme?.lowercased(), scheme == "http",
                      let host = url.host?.lowercased() else { return 403 }
                let port = url.port ?? 80
                if "\(host):\(port)" != expected { return 403 }
            }
        }
        if isUpload {
            guard let raw = headers["x-file-name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return 400
            }
        }
        return nil
    }
}

/// 一个 HTTP 连接：读请求头，GET 返回页面，POST 把请求体流式写入临时文件后交给书库导入。
private final class TransferConnection: @unchecked Sendable {
    let connection: NWConnection
    let queue: DispatchQueue
    let token: String
    let expectedHost: String?
    let checkAuthAllowed: @MainActor () -> Bool
    let recordAuthFailure: @MainActor () -> Void
    let beginUpload: @MainActor (ObjectIdentifier, String, String) -> WiFiTransferBegin
    let endUpload: @MainActor (ObjectIdentifier) -> Void
    let onClose: @MainActor (ObjectIdentifier) -> Void
    let status: @MainActor (String) -> WiFiTransferJob?
    let cancelUpload: @MainActor (String) -> WiFiTransferJob?
    let onFile: @MainActor (URL, String) async -> String
    private var header = Data()
    private var file: FileHandle?
    private var fileURL: URL?
    private var remaining = 0
    private var retain: TransferConnection?
    private var timeoutWorkItem: DispatchWorkItem?
    private var closed = false
    private var ownsUploadSlot = false
    private var transferID = ""

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        token: String,
        expectedHost: String?,
        checkAuthAllowed: @escaping @MainActor () -> Bool,
        recordAuthFailure: @escaping @MainActor () -> Void,
        beginUpload: @escaping @MainActor (ObjectIdentifier, String, String) -> WiFiTransferBegin,
        endUpload: @escaping @MainActor (ObjectIdentifier) -> Void,
        onClose: @escaping @MainActor (ObjectIdentifier) -> Void,
        status: @escaping @MainActor (String) -> WiFiTransferJob?,
        cancelUpload: @escaping @MainActor (String) -> WiFiTransferJob?,
        onFile: @escaping @MainActor (URL, String) async -> String
    ) {
        self.connection = connection
        self.queue = queue
        self.token = token
        self.expectedHost = expectedHost
        self.checkAuthAllowed = checkAuthAllowed
        self.recordAuthFailure = recordAuthFailure
        self.beginUpload = beginUpload
        self.endUpload = endUpload
        self.onClose = onClose
        self.status = status
        self.cancelUpload = cancelUpload
        self.onFile = onFile
    }

    func start() {
        retain = self
        connection.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.finish() }
            if case .cancelled = state { self?.cleanupAfterCancel() }
        }
        connection.start(queue: queue)
        resetTimeout(seconds: 15)
        receiveHeader()
    }

    func cancel() {
        queue.async { [weak self] in self?.finish() }
    }

    private static let maxUploadBytes = 512 * 1024 * 1024

    private func resetTimeout(seconds: Double) {
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.finish() }
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        timeoutWorkItem?.cancel(); timeoutWorkItem = nil
        try? file?.close(); file = nil
        if let url = fileURL {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            fileURL = nil
        }
        let id = ObjectIdentifier(self)
        let releaseSlot = ownsUploadSlot
        ownsUploadSlot = false
        Task { @MainActor in
            if releaseSlot { self.endUpload(id) }
            self.onClose(id)
        }
        connection.cancel()
    }

    private func cleanupAfterCancel() {
        timeoutWorkItem?.cancel(); timeoutWorkItem = nil
        if !closed {
            closed = true
            let id = ObjectIdentifier(self)
            let releaseSlot = ownsUploadSlot
            ownsUploadSlot = false
            Task { @MainActor in
                if releaseSlot { self.endUpload(id) }
                self.onClose(id)
            }
        }
        retain = nil
    }

    private func receiveHeader() {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            guard let self, !self.closed else { return }
            if let data { self.header.append(data) }
            if let end = self.header.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: self.header[..<end.lowerBound], as: UTF8.self)
                let body = self.header[end.upperBound...]
                self.route(head, body: Data(body))
            } else if complete || error != nil || self.header.count > 64 * 1024 {
                self.finish()
            } else {
                self.resetTimeout(seconds: 15)
                self.receiveHeader()
            }
        }
    }

    private func route(_ head: String, body: Data) {
        guard !closed else { return }
        let lines = head.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        let method = parts.first.map(String.init) ?? "", path = parts.count > 1 ? String(parts[1]) : "/"
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let route = TransferRoute.resolve(path, token: token)
        if let badStatus = TransferRoute.validateHeaders(headers, expectedHost: expectedHost, isUpload: method == "POST" && route == .upload) {
            respond(badStatus, type: "text/plain; charset=utf-8", body: Data((badStatus == 400 ? "缺少文件名" : "请求来源无效").utf8))
            return
        }
        if route == .forbidden {
            Task { @MainActor in
                let allowed = self.checkAuthAllowed()
                self.recordAuthFailure()
                self.queue.async {
                    if !allowed {
                        self.respond(429, type: "text/plain; charset=utf-8", body: Data("尝试次数过多，请稍后再试。".utf8))
                    } else {
                        self.respond(403, type: "text/plain; charset=utf-8", body: Data("地址不完整。请在浏览器中输入手机传书页上显示的完整地址（含末尾口令）。".utf8))
                    }
                }
            }
            return
        }
        if method == "GET", route == .status {
            guard let id = Self.queryValue("id", in: path), UUID(uuidString: id) != nil else {
                respond(400, type: "text/plain; charset=utf-8", body: Data("任务标识无效".utf8)); return
            }
            Task { @MainActor in
                guard self.checkAuthAllowed() else {
                    self.queue.async { self.respond(429, type: "text/plain; charset=utf-8", body: Data("尝试次数过多，请稍后再试。".utf8)) }; return
                }
                let job = self.status(id)
                self.queue.async {
                    if let job { self.respondJSON(200, job: job) }
                    else { self.respond(404, type: "text/plain; charset=utf-8", body: Data("任务不存在".utf8)) }
                }
            }
        } else if method == "POST", route == .cancel {
            guard let id = headers["x-transfer-id"], UUID(uuidString: id) != nil else {
                respond(400, type: "text/plain; charset=utf-8", body: Data("任务标识无效".utf8)); return
            }
            Task { @MainActor in
                guard self.checkAuthAllowed() else {
                    self.queue.async { self.respond(429, type: "text/plain; charset=utf-8", body: Data("尝试次数过多，请稍后再试。".utf8)) }; return
                }
                let job = self.cancelUpload(id)
                self.queue.async {
                    if let job { self.respondJSON(200, job: job) }
                    else { self.respond(404, type: "text/plain; charset=utf-8", body: Data("任务不存在".utf8)) }
                }
            }
        } else if method == "GET", route == .page {
            Task { @MainActor in
                guard self.checkAuthAllowed() else {
                    self.queue.async { self.respond(429, type: "text/plain; charset=utf-8", body: Data("尝试次数过多，请稍后再试。".utf8)) }
                    return
                }
                let body = Data(Self.page.utf8)
                self.queue.async { self.respond(200, type: "text/html; charset=utf-8", body: body) }
            }
        } else if method == "POST", route == .upload {
            let length = Int(headers["content-length"] ?? "") ?? 0
            let rawName = headers["x-file-name"].flatMap { $0.removingPercentEncoding } ?? ""
            let name = (rawName as NSString).lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else { respond(400, type: "text/plain; charset=utf-8", body: Data("文件名无效".utf8)); return }
            guard length > 0 else { respond(422, type: "text/plain; charset=utf-8", body: Data("文件为空".utf8)); return }
            guard length <= Self.maxUploadBytes else { respond(413, type: "text/plain; charset=utf-8", body: Data("文件超过 512 MB 上传上限".utf8)); return }
            guard ImportableFile.accepts(name) else { respond(415, type: "text/plain; charset=utf-8", body: Data("不支持的格式：\(name)".utf8)); return }
            let id = ObjectIdentifier(self)
            let transferID = headers["x-transfer-id"]?.lowercased() ?? UUID().uuidString.lowercased()
            guard UUID(uuidString: transferID) != nil else { respond(400, type: "text/plain; charset=utf-8", body: Data("任务标识无效".utf8)); return }
            Task { @MainActor in
                guard self.checkAuthAllowed() else {
                    self.queue.async { self.respond(429, type: "text/plain; charset=utf-8", body: Data("尝试次数过多，请稍后再试。".utf8)) }
                    return
                }
                switch self.beginUpload(id, transferID, name) {
                case .existing(let job):
                    self.queue.async { self.respondJSON(202, job: job) }
                case .busy:
                    self.queue.async { self.respond(429, type: "text/plain; charset=utf-8", body: Data("已有文件正在传输，请等待当前文件完成。".utf8)) }
                case .started:
                    self.queue.async {
                        guard !self.closed else { Task { @MainActor in self.endUpload(id) }; return }
                        self.transferID = transferID; self.ownsUploadSlot = true
                        self.beginFileWrite(name: name, length: length, initialBody: body)
                    }
                }
            }
        } else {
            respond(404, type: "text/plain", body: Data("Not Found".utf8))
        }
    }

    private func beginFileWrite(name: String, length: Int, initialBody: Data) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wifi-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                throw ReaderError.message("无法创建临时文件")
            }
            file = try FileHandle(forWritingTo: url)
            fileURL = url
            remaining = length
            resetTimeout(seconds: 30)
            write(initialBody)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            respond(500, type: "text/plain; charset=utf-8", body: Data("写入临时文件失败".utf8))
        }
    }

    private func write(_ data: Data) {
        guard !closed else { return }
        let chunk = data.prefix(remaining)
        if !chunk.isEmpty {
            do {
                guard let handle = file else { throw ReaderError.message("文件句柄无效") }
                try handle.write(contentsOf: chunk)
                remaining -= chunk.count
            } catch {
                respond(500, type: "text/plain; charset=utf-8", body: Data("写入上传数据失败".utf8))
                return
            }
        }
        if remaining <= 0 {
            do {
                try file?.close(); file = nil
            } catch {
                respond(500, type: "text/plain; charset=utf-8", body: Data("关闭上传文件失败".utf8))
                return
            }
            guard let url = fileURL else { return }
            fileURL = nil
            timeoutWorkItem?.cancel(); timeoutWorkItem = nil
            let id = ObjectIdentifier(self)
            Task { @MainActor in
                let line = await self.onFile(url, self.transferID)
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                self.endUpload(id)
                let ok = line.hasPrefix("✓")
                self.queue.async {
                    self.ownsUploadSlot = false
                    self.respond(ok ? 200 : 422, type: "text/plain; charset=utf-8", body: Data(line.utf8))
                }
            }
            return
        }
        resetTimeout(seconds: 30)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024 * 1024) { [weak self] data, _, complete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty { self.write(data) }
            else if complete || error != nil { self.finish() }
            else { self.write(Data()) }
        }
    }

    private static func queryValue(_ name: String, in path: String) -> String? {
        guard let query = path.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
        for pair in query.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0] == name { return parts[1].removingPercentEncoding }
        }
        return nil
    }
    private func respondJSON(_ status: Int, job: WiFiTransferJob) {
        let data = (try? JSONEncoder().encode(job)) ?? Data("{}".utf8)
        respond(status, type: "application/json; charset=utf-8", body: data)
    }
    private func respond(_ status: Int, type: String, body: Data) {
        guard !closed else { return }
        if status >= 400 {
            try? file?.close(); file = nil
            if let url = fileURL {
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                fileURL = nil
            }
        }
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 413: "Payload Too Large", 415: "Unsupported Media Type", 422: "Unprocessable", 429: "Too Many Requests", 500: "Internal Server Error"][status] ?? "OK"
        var head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        if status == 200 && type.hasPrefix("text/html") { head = head.replacingOccurrences(of: "Cache-Control: no-store", with: "Cache-Control: no-cache") }
        resetTimeout(seconds: 10)
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { [weak self] _ in self?.finish() })
    }

    @MainActor static var page: String {
        let activeTheme = AppThemeDirection.current
        let headFont = "\"Noto Serif SC\",\"Songti SC\",\"STSong\",serif"
        let headWeight = 400
        let barRadius = 99
        let colors: [(String, Color)] = [
            ("button", Theme.primaryFill), ("on-button", Theme.primaryForeground),
            ("bg", Theme.bg), ("card", Theme.surface), ("ink", Theme.ink), ("ink3", Theme.ink3),
            ("accent", Theme.accent), ("on-accent", Theme.onClay), ("marker", Theme.marker),
            ("soft", Theme.accentSoft), ("danger", Theme.danger), ("line", Theme.line),
            ("accent-2", activeTheme.isFrenchStickerbook ? activeTheme.stickerSecondary : Theme.accent),
            ("accent-3", activeTheme.isFrenchStickerbook ? activeTheme.stickerTertiary : Theme.accentSoft),
            ("sky", activeTheme.isFrenchStickerbook ? activeTheme.stickerSky : Theme.hero),
            ("sticker-ink", activeTheme.stickerInk),
            ("hero", activeTheme.isFrenchStickerbook ? activeTheme.stickerSky : (activeTheme == .swissGrid ? Theme.accent : Theme.hero)),
            ("hero-ink", activeTheme.isFrenchStickerbook ? Theme.ink : (activeTheme == .swissGrid ? Theme.onClay : Theme.heroInk))
        ]
        func variables(_ style: UIUserInterfaceStyle) -> String {
            let traits = UITraitCollection(userInterfaceStyle: style)
            return colors.map { name, color in "--\(name):\(UIColor(color).resolvedColor(with: traits).cssHex)" }.joined(separator: ";")
        }
        let appearance = UserDefaults.standard.string(forKey: "app.appearance")
        let schemeCSS: String
        switch appearance {
        case "light": schemeCSS = ":root{color-scheme:light;\(variables(.light))}"
        case "dark": schemeCSS = ":root{color-scheme:dark;\(variables(.dark))}"
        default: schemeCSS = ":root{color-scheme:light dark;\(variables(.light))}@media(prefers-color-scheme:dark){:root{\(variables(.dark))}}"
        }
        let layoutCSS: String = switch activeTheme {
        case .parisLove, .leftBankCafe, .seineNight, .provenceHoliday:
            // 与手机端一致的法式漫画贴纸：彩色场景头、模切边框、网点和硬边错位色块。
            """
            body{padding:52px 40px;background-image:radial-gradient(circle,var(--soft) 1.4px,transparent 1.6px);background-size:22px 22px}
            header{background:var(--sky);color:var(--hero-ink);border:1.5px solid var(--ink);box-shadow:5px 5px 0 var(--accent-2);position:relative;overflow:hidden}
            header::after{content:"\(activeTheme.motto)";display:inline-block;margin-top:16px;padding:4px 9px;background:var(--accent-3);color:var(--sticker-ink);border:1px solid var(--ink);border-radius:6px;transform:rotate(-2deg);font:600 13px \(headFont)}
            .eyebrow{display:inline-flex;background:var(--soft);border:1px solid currentColor;border-radius:99px;padding:5px 9px}
            .eyebrow::before{content:"✦";width:auto;height:auto;background:transparent;color:var(--accent-2);border-radius:0}
            #drop,#list li{background:var(--card);border:1.4px solid var(--ink);box-shadow:4px 4px 0 var(--soft)}
            #drop{background-image:radial-gradient(circle,var(--accent-2) 1px,transparent 1.3px);background-size:18px 18px}
            button{border:1.2px solid var(--ink);box-shadow:2px 2px 0 var(--ink)}
            .bar{border:1px solid var(--ink);background:var(--card)}.bar i{background:repeating-linear-gradient(135deg,var(--accent) 0 8px,var(--accent-2) 8px 12px)}
            """
        case .paperEdit, .distantPeaks, .swissGrid, .soundField:
            // 法式浪漫主义：宋体眉题 + 金色菱形饰块、发丝线卡片、柔和圆角。
            """
            body{padding:52px 40px}
            header{background:transparent;color:var(--ink);border-radius:0;padding:0 0 24px;border-bottom:1px solid var(--line)}
            .eyebrow{font-family:\(headFont);letter-spacing:.16em}
            .eyebrow::before{width:8px;height:8px;background:var(--accent);transform:rotate(45deg);border-radius:1px}
            #drop,#list li{background:var(--card);border:1px solid var(--line);border-radius:14px;box-shadow:0 6px 18px rgba(0,0,0,.05)}
            """
        default:
            """
            header,#drop,#list li{border:1px solid var(--line)}
            .eyebrow::before{width:7px;height:7px;border-radius:2px}
            """
        }
        return """
    <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>听页 · WiFi 传书</title>
    <style>
    \(schemeCSS)
    *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:16px "Noto Sans SC",-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;padding:48px}
    main{max-width:1000px;margin:0 auto}
    header{background:var(--hero);color:var(--hero-ink);border-radius:\(Theme.heroRadius)px;padding:28px;margin-bottom:24px}header .eyebrow,header .intro{color:inherit}
    .eyebrow{color:var(--accent);font-size:12px;font-weight:700;letter-spacing:.14em;margin:0 0 14px;display:flex;align-items:center;gap:8px}
    .eyebrow::before{content:"";width:8px;height:8px;background:var(--marker);display:inline-block}
    h1{font:\(headWeight) clamp(30px,4vw,46px)/1.35 \(headFont);margin:0 0 14px}
    p{color:var(--ink3);margin:0;line-height:1.7}.intro{margin-bottom:4px}
    .steps{padding:0 0 0 22px;margin:0 0 28px;color:var(--ink3)}.steps li{display:list-item;background:none;border:0;min-height:0;padding:4px 0;margin:0;font-size:15px}.steps li::before{display:none}
    #drop{background:var(--card);border:1px solid var(--line);border-radius:\(Theme.radius)px;padding:40px 24px;text-align:center;transition:.2s}
    #drop.over{border-color:var(--accent);background:var(--soft)}
    h2{font:\(headWeight) 26px/1.5 \(headFont);margin:0 0 12px}.formats{font-size:12px;letter-spacing:.05em}
    button{min-height:48px;background:var(--button);color:var(--on-button);border:1px solid var(--button);border-radius:\(Theme.buttonRadius)px;padding:12px 24px;font-family:inherit;font-size:15px;font-weight:600;line-height:1.4;cursor:pointer}
    button:focus-visible,#drop:focus-visible{outline:3px solid var(--accent);outline-offset:4px}
    button:disabled{opacity:.45;cursor:default}#choose{min-width:240px;margin-top:18px}
    button.secondary{background:var(--card);color:var(--ink);border:1px solid var(--line);margin:0;min-height:44px}
    .queue-title{font:\(headWeight) 20px/1.4 \(headFont);border-bottom:1px solid var(--line);padding-bottom:12px;margin:28px 0 18px}
    ul{list-style:none;padding:0;margin:0}
    #list li{background:var(--card);border:1px solid var(--line);border-radius:\(Theme.radius)px;padding:16px;margin-bottom:14px;display:flex;align-items:center;gap:24px;min-height:64px;font-size:15px}
    li>div{min-width:0;overflow-wrap:anywhere}li>div:first-of-type{display:grid;grid-template-columns:minmax(0,1.5fr) minmax(100px,1fr);align-items:center;gap:24px}
    .result{flex-basis:18%;max-width:34%;text-align:right;font-size:12px;color:var(--accent)}.result span{display:block;overflow-wrap:anywhere}.result button{margin-top:8px;padding:6px 12px}
    #clear{margin-top:16px}.footnote{font-size:12px;margin-top:24px}
    .ok{color:var(--accent);font-weight:600}.err{color:var(--danger)}.bar{height:4px;background:var(--line);border-radius:\(barRadius)px;overflow:hidden}.bar i{display:block;height:100%;background:var(--accent);width:0}
    \(layoutCSS)
    @media(prefers-contrast:more){:root{--line:var(--ink3)}#drop,#list li{border-width:2px}button:focus-visible{outline-width:4px}}
    @media(prefers-reduced-motion:reduce){*{transition:none!important;scroll-behavior:auto!important}}
    @media(prefers-reduced-transparency:reduce){header,#drop,#list li{background:var(--card);backdrop-filter:none}}
    @media(max-width:600px){body{padding:28px 20px}h1{font-size:28px}#drop{padding:28px 16px}#choose{min-width:0;width:100%}#list li{gap:12px;padding:16px 12px}li>div:first-of-type{display:block}.bar{margin-top:10px}.result{flex-basis:30%;max-width:45%}.steps li{padding-right:8px}}
    </style></head><body><main>
    <header><div class="eyebrow">\(activeTheme.brandEyebrow) · 无线传书</div><h1>把想读的书，带到身边。</h1><p class="intro">从电脑选书，回到手机开始阅读。</p></header>
    <ol class="steps" aria-label="传书步骤"><li>手机与电脑连接同一 WiFi</li><li>选择文件，或拖入下方区域</li><li>等待“已加入书架”，再离开手机传书页</li></ol>
    <div id="drop"><h2>拖动书籍到这里</h2><p class="formats">EPUB · TXT · PDF · MOBI · AZW3 · CBZ · CBT · ZIP</p><button type="button" id="choose">选择文件并发送</button><input id="pick" type="file" multiple hidden></div>
    <h3 class="queue-title">传输队列</h3><ul id="list" aria-live="polite" aria-label="传书进度"></ul><button type="button" id="clear" class="secondary" hidden>清除已完成记录</button><p class="footnote">失败文件可单独重试 · 清除记录只移除已完成项<br>也支持 DOCX、Markdown、HTML 和听页备份。单个文件上限 512 MB。</p></main>
    <script>
    const drop=document.getElementById('drop'),list=document.getElementById('list'),pick=document.getElementById('pick'),clear=document.getElementById('clear');
    const queue=[],idleLimit=30000;let active=false;
    const base=location.pathname.replace(/\\/$/,''),pause=ms=>new Promise(r=>setTimeout(r,ms));
    const uuid=()=>crypto.randomUUID?crypto.randomUUID():'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g,c=>{const r=Math.random()*16|0;return(c==='x'?r:(r&3|8)).toString(16)});
    document.getElementById('choose').onclick=()=>pick.click();
    drop.ondragover=e=>{e.preventDefault();drop.classList.add('over')};drop.ondragleave=()=>drop.classList.remove('over');
    drop.ondrop=e=>{e.preventDefault();drop.classList.remove('over');send([...e.dataTransfer.files])};pick.onchange=()=>{send([...pick.files]);pick.value=''};
    clear.onclick=()=>{list.querySelectorAll('li[data-done="true"]').forEach(li=>li.remove());clear.hidden=true};
    function send(files){for(const f of files){const li=document.createElement('li');li.innerHTML='<div style="flex:1"><div></div><div class="bar"><i></i></div></div><div class="result"><span>等待传输</span><button class="secondary retry" type="button" hidden>重试</button><button class="secondary cancel" type="button">取消</button></div>';li.querySelector('div div').textContent=f.name;list.append(li);const item={f,li,id:uuid(),xhr:null,timer:null,settled:false,cancelled:false,watching:false,resolve:null};li.querySelector('.retry').onclick=()=>retryItem(item);li.querySelector('.cancel').onclick=()=>cancelItem(item);queue.push(item)}drain()}
    function retryItem(item){if(!item.settled)return;item.cancelled=false;item.li.dataset.done='false';item.li.querySelector('.retry').hidden=true;item.li.querySelector('.cancel').hidden=false;item.li.querySelector('span').textContent='正在查询上次结果';queue.push(item);drain()}
    async function cancelItem(item){if(item.settled)return;item.cancelled=true;item.xhr?.abort();fail(item,'已取消');try{await fetch(base+'/cancel',{method:'POST',headers:{'X-Transfer-ID':item.id},cache:'no-store'})}catch{}}
    async function drain(){if(active)return;active=true;while(queue.length){const item=queue.shift();if(!item.cancelled)await up(item)}active=false}
    function touch(item){clearTimeout(item.timer);item.timer=setTimeout(()=>{if(!item.settled){item.xhr?.abort();fail(item,'30 秒无传输或状态响应，请重试')}},idleLimit)}
    function settle(item){if(item.settled)return false;item.settled=true;clearTimeout(item.timer);item.li.querySelector('.cancel').hidden=true;const done=item.resolve;item.resolve=null;done?.();return true}
    function succeed(item){if(!settle(item))return;item.li.dataset.done='true';const status=item.li.querySelector('span');status.textContent='已加入书架';status.className='ok';clear.hidden=false}
    function fail(item,message){if(!settle(item))return;item.li.dataset.done='true';const status=item.li.querySelector('span');status.textContent=message;status.className='err';item.li.querySelector('.retry').hidden=false;clear.hidden=false}
    async function query(item){const r=await fetch(base+'/status?id='+encodeURIComponent(item.id),{cache:'no-store'});if(r.status===404)return null;if(!r.ok)throw Error('status');return r.json()}
    function showJob(item,job){const labels={receiving:'正在传输',parsing:'正在解析',saving:'正在入库',cancelling:'正在取消'};if(labels[job.phase])item.li.querySelector('span').textContent=labels[job.phase]}
    async function watch(item){if(item.watching||item.settled)return;item.watching=true;try{while(!item.settled&&!item.cancelled){try{const job=await query(item);touch(item);if(!job){fail(item,'未找到上传任务，请重试');return}showJob(item,job);if(job.phase==='completed'){succeed(item);return}if(job.phase==='failed'||job.phase==='cancelled'){fail(item,job.message||'传输未完成，请重试');return}}catch{fail(item,'状态查询中断，请重试');return}await pause(1500)}}finally{item.watching=false}}
    async function up(item){item.settled=false;item.resolve=null;item.li.querySelector('.cancel').hidden=false;item.li.querySelector('.retry').hidden=true;try{const old=await query(item);if(old){showJob(item,old);if(old.phase==='completed'){succeed(item);return}if(['receiving','parsing','saving','cancelling'].includes(old.phase)){await watch(item);return}}else{item.li.querySelector('span').textContent='传输中'}}catch{fail(item,'无法确认上次结果，未重复提交');return}await post(item)}
    function post(item){return new Promise(resolve=>{item.resolve=resolve;const x=new XMLHttpRequest();item.xhr=x;const status=item.li.querySelector('span');status.textContent='传输中';status.className='';item.li.querySelector('i').style.width='0%';x.open('POST',base+'/upload');x.timeout=0;x.setRequestHeader('X-File-Name',encodeURIComponent(item.f.name));x.setRequestHeader('X-Transfer-ID',item.id);touch(item);
    x.upload.onprogress=e=>{touch(item);if(e.lengthComputable){item.li.querySelector('i').style.width=(e.loaded/e.total*100)+'%';if(e.loaded===e.total){status.textContent='正在解析';watch(item)}}};
    x.onload=()=>{touch(item);if(x.status===200){succeed(item)}else if(x.status===202){watch(item)}else{try{const job=JSON.parse(x.responseText);if(job.phase){showJob(item,job);watch(item);return}}catch{}fail(item,x.responseText||'传输失败')}};
    x.onerror=()=>{if(item.settled)return;query(item).then(job=>{if(job){showJob(item,job);watch(item)}else fail(item,'连接中断，请重试')}).catch(()=>fail(item,'连接中断，请重试'))};x.send(item.f)})}
    </script></body></html>
    """
    }
}

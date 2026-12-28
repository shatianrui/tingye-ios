import Foundation

/// OPDS 2.0（JSON）解析，映射到现有的 OPDSFeed / OPDSEntry。
///
/// 解析模型参考自 veganstraightedge/OPDS.swift（MIT License，
/// https://github.com/veganstraightedge/OPDS.swift），为兼容 iOS 17 部署目标而收窄后内嵌于此，
/// 仅保留 Atom 之外的 JSON（OPDS 2.0）读取路径，许可证与署名保留在文件头。
enum OPDS2 {
    /// 输入看起来是 JSON（首个非空白字符为 { 或 [）时按 OPDS 2.0 解析，否则返回 nil 走 OPDS 1.x Atom 路径。
    static func parseIfJSON(_ data: Data, base: URL) -> OPDSFeed? {
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let first = text.first, first == "{" || first == "[" else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var root: [String: Any]
        if let dict = obj as? [String: Any] { root = dict }
        else if let arr = obj as? [[String: Any]] {
            // 纯数组：视为 publications 列表
            root = ["publications": arr]
        } else { return nil }
        return parseRoot(root, base: base)
    }

    private static func parseRoot(_ root: [String: Any], base: URL) -> OPDSFeed {
        var feed = OPDSFeed()
        // 顶层 links：next / search
        if let links = root["links"] as? [[String: Any]] {
            for link in links {
                guard let href = link["href"] as? String,
                      let url = URL(string: href, relativeTo: base)?.absoluteURL else { continue }
                let rel = (link["rel"] as? String) ?? ""
                let type = (link["type"] as? String) ?? ""
                if rel == "next" { feed.next = url }
                if rel == "search", let template = link["template"] as? String {
                    feed.searchTemplate = template
                }
            }
        }
        // navigation：子目录
        if let nav = root["navigation"] as? [[String: Any]] {
            for item in nav {
                guard let href = item["href"] as? String,
                      let url = URL(string: href, relativeTo: base)?.absoluteURL else { continue }
                var entry = OPDSEntry()
                entry.title = (item["title"] as? String) ?? "未命名"
                let type = (item["type"] as? String) ?? "application/opds+json"
                entry.links = [OPDSEntry.Link(url: url, type: type, rel: "subsection")]
                feed.entries.append(entry)
            }
        }
        // publications：书籍
        if let pubs = root["publications"] as? [[String: Any]] {
            for pub in pubs {
                feed.entries.append(parsePublication(pub, base: base))
            }
        }
        return feed
    }

    private static func parsePublication(_ pub: [String: Any], base: URL) -> OPDSEntry {
        var entry = OPDSEntry()
        if let meta = pub["metadata"] as? [String: Any] {
            entry.title = (meta["title"] as? String) ?? "未命名"
            if let authors = meta["author"] as? [[String: Any]] {
                entry.author = authors.compactMap { $0["name"] as? String }.joined(separator: "、")
            } else if let author = meta["author"] as? String {
                entry.author = author
            }
            if let desc = (meta["description"] as? String) ?? (meta["summary"] as? String) {
                entry.summary = desc.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            }
        }
        if let links = pub["links"] as? [[String: Any]] {
            for link in links {
                guard let href = link["href"] as? String,
                      let url = URL(string: href, relativeTo: base)?.absoluteURL else { continue }
                let rel = (link["rel"] as? String) ?? ""
                let type = (link["type"] as? String) ?? ""
                entry.links.append(OPDSEntry.Link(url: url, type: type, rel: rel))
            }
        }
        // OPDS 2.0 常把图片放 images[] 而非 links
        if let images = pub["images"] as? [[String: Any]] {
            for image in images {
                guard let href = image["href"] as? String,
                      let url = URL(string: href, relativeTo: base)?.absoluteURL else { continue }
                entry.links.append(OPDSEntry.Link(url: url, type: (image["type"] as? String) ?? "image/jpeg", rel: "http://opds-spec.org/image/thumbnail"))
            }
        }
        return entry
    }
}

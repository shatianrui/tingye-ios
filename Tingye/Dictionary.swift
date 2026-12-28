import Foundation
import SwiftUI

/// 离线英汉词典（ECDICT 子集，MIT）。
///
/// 数据：`Resources/ecdict-mini.csv`（ECDICT 按词频取前 3 万词条的子集，许可证见 ECDICT-NOTICE.txt）。
/// 首次访问时解析为内存字典；30k 词条的全量加载约百毫秒量级，无需 SQLite。
enum WordDictionary {
    struct Entry: Equatable, Sendable {
        let word: String
        let phonetic: String
        let translation: String
        let pos: String
    }

    private static let lock = NSLock()
    private static var table: [String: Entry]?
    private static var sortedKeys: [String] = []

    /// 解析一行 CSV（RFC 4180：双引号包裹、引号内逗号与换行、双引号转义）。纯函数，便于测试。
    static func parseLine(_ line: inout String) -> [String] {
        var fields: [String] = [], field = "", inQuotes = false, i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if inQuotes {
                if c == "\"" {
                    let next = line.index(after: i)
                    if next < line.endIndex && line[next] == "\"" { field.append("\""); i = next }
                    else { inQuotes = false }
                    i = line.index(after: i)
                } else { field.append(c); i = line.index(after: i) }
            } else if c == "\"" {
                inQuotes = true; i = line.index(after: i)
            } else if c == "," {
                fields.append(field); field = ""; i = line.index(after: i)
            } else { field.append(c); i = line.index(after: i) }
        }
        fields.append(field)
        return fields
    }

    /// 解析整个 CSV 文本（多行字段允许引号内换行）。返回词条表。
    static func parse(_ text: String) -> [String: Entry] {
        var result: [String: Entry] = [:]
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var i = 0
        // 跳过表头
        if i < lines.count, lines[i].hasPrefix("word,") { i += 1 }
        var buf = ""
        while i < lines.count {
            buf += lines[i]
            // 引号未闭合则继续拼接下一行
            let openQuotes = buf.reduce(0) { $0 + ($1 == "\"" ? 1 : 0) }
            i += 1
            if openQuotes % 2 == 1, i < lines.count { buf += "\n"; continue }
            var line = buf
            let f = parseLine(&line)
            buf = ""
            guard f.count >= 4, !f[0].isEmpty else { continue }
            let entry = Entry(word: f[0], phonetic: f[1], translation: f[2].trimmingCharacters(in: .whitespacesAndNewlines), pos: f[3])
            result[entry.word.lowercased()] = entry
        }
        return result
    }

    private static func ensureLoaded() {
        lock.lock(); defer { lock.unlock() }
        if let table { return }
        guard let url = Bundle.main.url(forResource: "ecdict-mini", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            table = [:]; sortedKeys = []; return
        }
        let parsed = parse(text)
        table = parsed
        sortedKeys = parsed.keys.sorted()
    }

    /// 精确查词（大小写不敏感）；未命中返回 nil。
    static func lookup(_ word: String) -> Entry? {
        ensureLoaded()
        return table?[word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    /// 前缀联想，最多 `limit` 条。
    static func suggest(_ prefix: String, limit: Int = 8) -> [Entry] {
        ensureLoaded()
        let p = prefix.lowercased()
        guard !p.isEmpty, let table else { return [] }
        var out: [Entry] = []
        for key in sortedKeys where key.hasPrefix(p) {
            if let e = table[key] { out.append(e) }
            if out.count >= limit { break }
        }
        return out
    }

    static var entryCount: Int { ensureLoaded(); return table?.count ?? 0 }
}

// MARK: - 查词面板

struct DictionarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var result: WordDictionary.Entry?
    @State private var suggestions: [WordDictionary.Entry] = []
    @State private var searched = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.space4) {
                HStack(spacing: Theme.space2) {
                    TextField("输入英文单词", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("dictionary.query")
                        .onSubmit { search() }
                    Button("查词") { search() }
                        .buttonStyle(PrimaryButtonStyle(height: 40))
                        .accessibilityIdentifier("dictionary.search")
                }
                if let result {
                    PaperCard {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(result.word).font(Theme.display(24))
                                if !result.phonetic.isEmpty {
                                    Text("/\(result.phonetic)/").font(.subheadline).foregroundStyle(Theme.ink3)
                                }
                                if !result.pos.isEmpty {
                                    Text(result.pos).font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.accentSoft, in: Capsule())
                                }
                                Spacer()
                            }
                            Text(result.translation).font(.body).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if searched {
                    Text("词典未收录「\(query.trimmingCharacters(in: .whitespaces))」。内置词典为 ECDICT 高频 3 万词条子集（MIT）。")
                        .font(.footnote).foregroundStyle(Theme.ink3)
                }
                if !suggestions.isEmpty {
                    Text("联想词").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink3)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestions, id: \.word) { e in
                                Button { query = e.word; search() } label: {
                                    Text(e.word).font(.subheadline)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Theme.surface2, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(Theme.inset)
            .background(Theme.bg)
            .navigationTitle("查词典")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("dictionary.done")
                }
            }
        }
        .onChange(of: query) { _, q in
            if q.trimmingCharacters(in: .whitespaces).isEmpty { result = nil; suggestions = []; searched = false }
            else { suggestions = WordDictionary.suggest(q, limit: 8) }
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searched = true
        result = WordDictionary.lookup(q)
        if result == nil { suggestions = WordDictionary.suggest(q, limit: 8) }
    }
}

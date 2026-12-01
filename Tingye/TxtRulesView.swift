import SwiftUI

/// TXT 分章规则：自定义正则、章节最大字数、预览命中的标题。
/// 只影响之后导入或在书籍详情里「重新分章」的 TXT，不会改动其他书籍。
struct TxtRulesView: View {
    @AppStorage(TxtChapterRules.activeKey) private var active = ""
    @AppStorage(TxtChapterRules.maxLengthKey) private var maxLength = TxtChapterRules.defaultMaxLength
    @State private var rules = TxtChapterRules.rules
    @State private var draft = ""
    @State private var sample = "序\n第一章 山水\n春风又绿江南岸。\n第二章 归人\n明月何时照我还。"

    private var draftRegex: NSRegularExpression? { TxtChapterRules.compile(draft) }
    private var previewTitles: [String] {
        let regex = draftRegex ?? TxtChapterRules.compile(active)
        return BookImporter.splitText(sample, title: "示例", rule: regex, maxLength: maxLength).map(\.title)
    }

    var body: some View {
        List {
            Masthead(title: "让章节各就其位", subtitle: "先用一段原文预览，再将规则用于导入或重新分章。", titleSize: 28)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section {
                PaperCard {
                    HairlineRow(showsDivider: false) {
                        Stepper(value: $maxLength, in: 5_000...200_000, step: 5_000) {
                            Text("章节最大字数 \(maxLength)").monospacedDigit()
                        }.accessibilityIdentifier("txt.maxLength")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.space2) {
                            ForEach([10_000, 30_000, 50_000], id: \.self) { value in
                                Chip(title: "\(value)", selected: maxLength == value) { maxLength = value }
                            }
                        }
                    }
                }
            } header: { sectionHeader("TXT 分章") } footer: { sectionFooter("超过这个字数的章节会在段落处继续切分，避免整本书只有一章。") }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section {
                ruleRow(name: "内置规则", pattern: "", selected: active.isEmpty)
                ForEach(rules, id: \.self) { pattern in
                    ruleRow(name: pattern, pattern: pattern, selected: active == pattern)
                        .swipeActions { Button("删除", role: .destructive) { remove(pattern) } }
                }
            } header: { sectionHeader("使用中的规则") } footer: { sectionFooter("轻点选用。内置规则识别「第X章 / 回 / 卷」「Chapter N」与 Markdown 标题。") }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section {
                PaperCard {
                    VStack(alignment: .leading, spacing: Theme.space3) {
                        TextField("例如：^\\s*第.{1,9}章.*$", text: $draft, axis: .vertical)
                            .font(.system(.body, design: .monospaced))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(Theme.space3)
                            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radiusField))
                            .overlay { RoundedRectangle(cornerRadius: Theme.radiusField).strokeBorder(Theme.lineField, lineWidth: Theme.hairline) }
                            .accessibilityIdentifier("txt.draft")
                        if !draft.isEmpty && draftRegex == nil {
                            SealBadge(text: "正则表达式无效。", color: Theme.danger, background: Theme.dangerSoft)
                        }
                        HairlineRow {
                            HStack {
                                TextButton("加入并使用") { add(draft, use: true) }
                                Spacer()
                                TextButton("仅加入") { add(draft, use: false) }
                            }.disabled(draftRegex == nil)
                        }
                        HairlineRow(showsDivider: false) {
                            Menu("从预设加入") {
                                ForEach(TxtChapterRules.presets, id: \.pattern) { preset in
                                    Button(preset.name) { add(preset.pattern, use: false) }
                                }
                            }.foregroundStyle(Theme.clayDeep)
                        }
                    }
                }
            } header: { sectionHeader("添加规则") } footer: { sectionFooter("每行开头匹配到的文字作为章节标题。错误的规则可能导致章节错乱，可随时换回内置规则。") }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section {
                PaperCard {
                    VStack(alignment: .leading, spacing: 0) {
                        HairlineRow {
                            TextField("粘贴一段原文试试", text: $sample, axis: .vertical).lineLimit(3...8)
                        }
                        ForEach(Array(previewTitles.enumerated()), id: \.offset) { index, title in
                            HairlineRow {
                                HStack(spacing: Theme.space3) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(Theme.sans(15, weight: (AppThemeDirection.current == .warmPaper || AppThemeDirection.current == .pineSoot) ? .regular : .bold))
                                        .foregroundStyle(Theme.ink3).monospacedDigit()
                                    Text(title).font(Theme.serif(17)).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            } header: { sectionHeader("预览（\(previewTitles.count) 章）") }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .tint(Theme.clayDeep).foregroundStyle(Theme.ink)
        .editorialList().paperBackground()
        .navigationTitle("TXT 分章规则").navigationBarTitleDisplayMode(.inline)
    }

    /// 区块眉题：白页宋体细线、电台粗字刻度、红框直角粗墨线、雾紫胶囊字。
    private func sectionHeader(_ title: String) -> some View {
        let direction = AppThemeDirection.current
        return VStack(alignment: .leading, spacing: Theme.space1) {
            HStack(spacing: Theme.space2) {
                if direction == .nightInkGold {
                    Rectangle().fill(Theme.accent).frame(width: Theme.ruleHeavy, height: Theme.space4)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(direction == .warmPaper ? Theme.serif(15, relativeTo: .subheadline)
                          : Theme.sans(13, weight: direction == .systemClear ? .semibold : .heavy))
                    .tracking(direction == .editorial ? 1.5 : 0)
                    .foregroundStyle(direction == .warmPaper ? Theme.ink2 : Theme.ink)
            }
            if direction == .editorial {
                Rectangle().fill(Theme.ink).frame(height: Theme.rule).accessibilityHidden(true)
            } else if direction == .warmPaper {
                Rectangle().fill(Theme.line).frame(height: Theme.hairline).accessibilityHidden(true)
            }
        }
        .textCase(nil)
    }

    private func sectionFooter(_ text: String) -> some View {
        Text(text).font(Theme.sans(13)).foregroundStyle(Theme.ink3).textCase(nil)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func ruleRow(name: String, pattern: String, selected: Bool) -> some View {
        Button { active = pattern } label: {
            PaperCard {
                HairlineRow(showsDivider: false) {
                    HStack {
                        Text(name).font(pattern.isEmpty ? .body : .system(.footnote, design: .monospaced))
                            .foregroundStyle(Theme.ink).lineLimit(2)
                        Spacer()
                        if selected { ThemeIcon(symbol: Icon.checkmark, size: 18).foregroundStyle(Theme.clayDeep) }
                    }
                    .frame(minHeight: Theme.iconButtonSize).contentShape(Rectangle())
                }
            }
            .overlay(alignment: .leading) {
                if selected, AppThemeDirection.current == .nightInkGold || AppThemeDirection.current == .oledCyan {
                    Rectangle().fill(Theme.accent).frame(width: Theme.ruleHeavy).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func add(_ pattern: String, use: Bool) {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TxtChapterRules.compile(trimmed) != nil else { return }
        if !rules.contains(trimmed) { rules.append(trimmed); TxtChapterRules.rules = rules }
        if use { active = trimmed }
        draft = ""
    }
    private func remove(_ pattern: String) {
        rules.removeAll { $0 == pattern }; TxtChapterRules.rules = rules
        if active == pattern { active = "" }
    }
}

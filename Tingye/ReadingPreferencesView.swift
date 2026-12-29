import SwiftUI
import UIKit

enum ReaderComfortPreset: String, CaseIterable, Identifiable {
    case balanced, airy, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .balanced: "标准均衡"
        case .airy: "舒朗长读"
        case .large: "护眼大字"
        }
    }
    var metrics: (size: Double, lineSpacing: Double, paragraphSpacing: Double, margin: Double) {
        switch self {
        case .balanced: (19, 12, 16, 26)
        case .airy: (20, 16, 22, 30)
        case .large: (23, 18, 24, 24)
        }
    }
}

/// Only unset typography choices inherit from the edition. A saved choice, including “system”
/// or an explicit indent, keeps the same meaning when changing the interface or the paper.
struct ReaderLayoutSettings: DynamicProperty {
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0
    @AppStorage(AppThemeDirection.storageKey) private var theme = AppThemeDirection.defaultDirection.rawValue
    @AppStorage("app.appearance") private var appearance = "system"
    @AppStorage("reader.fontSize") var size = 19.0
    @AppStorage("reader.font") var fontOverride: String?
    @AppStorage("reader.lineSpacing") var lineSpacingOverride: Double?
    @AppStorage("reader.paragraphSpacing") var paragraphSpacingOverride: Double?
    @AppStorage("reader.margin") var marginOverride: Double?
    @AppStorage("reader.indent") var indentOverride: Bool?
    @AppStorage(ReaderPaper.storageKey) var paper = ReaderPaper.followTheme
    @AppStorage(ReaderPaper.alwaysLightKey) var alwaysLight = false
    @AppStorage("reader.scrolling") var scrolling = false
    @AppStorage("reader.justified") var justified = true
    @AppStorage("reader.letterSpacing") var letterSpacing = 0.0
    @AppStorage("reader.convert") var convert = "none"
    @AppStorage(GeneralSettings.extraDimKey) var extraDim = 0.0
    @AppStorage(GeneralSettings.warmthKey) var warmth = 0.0
    @AppStorage(GeneralSettings.singleHandNextKey) var singleHandNext = false

    func apply(_ preset: ReaderComfortPreset) {
        let m = preset.metrics
        size = m.size
        lineSpacingOverride = m.lineSpacing
        paragraphSpacingOverride = m.paragraphSpacing
        marginOverride = m.margin
    }

    func matches(_ preset: ReaderComfortPreset, allowsEdition: Bool = true) -> Bool {
        let v = values(allowsEdition: allowsEdition)
        let m = preset.metrics
        return abs(size - m.size) < 0.1
            && abs(v.lineSpacing - m.lineSpacing) < 0.1
            && abs(v.paragraphSpacing - m.paragraphSpacing) < 0.1
            && abs(v.margin - m.margin) < 0.1
    }

    var direction: AppThemeDirection { .init(storedValue: theme) }
    var darkAppearance: Bool {
        direction.forcesDarkAppearance || appearance == "dark" || (appearance == "system" && colorScheme == .dark)
    }
    var palette: ReaderPaper.Palette {
        ReaderPaper(storedValue: paper).resolve(darkAppearance: darkAppearance, alwaysLight: alwaysLight)
    }

    func values(allowsEdition: Bool = true) -> ReaderPreferences {
        var prefs = ReaderPreferences()
        if allowsEdition {
            switch direction {
            case .paperEdit:
                prefs.font = "serif"; prefs.lineSpacing = 13; prefs.paragraphSpacing = 19; prefs.margin = 23
            case .distantPeaks:
                prefs.font = "serif"; prefs.lineSpacing = 14; prefs.paragraphSpacing = 20; prefs.margin = 27
            case .soundField:
                prefs.font = "serif"; prefs.lineSpacing = 12; prefs.paragraphSpacing = 17; prefs.margin = 22
            case .swissGrid:
                prefs.font = "serif"; prefs.lineSpacing = 13; prefs.paragraphSpacing = 18; prefs.margin = 21
            case .parisLove:
                prefs.font = "serif"; prefs.lineSpacing = 13; prefs.paragraphSpacing = 19; prefs.margin = 23
            case .leftBankCafe:
                prefs.font = "serif"; prefs.lineSpacing = 12; prefs.paragraphSpacing = 18; prefs.margin = 24
            case .seineNight:
                prefs.font = "serif"; prefs.lineSpacing = 13; prefs.paragraphSpacing = 18; prefs.margin = 23
            case .provenceHoliday:
                prefs.font = "serif"; prefs.lineSpacing = 14; prefs.paragraphSpacing = 20; prefs.margin = 25
            default: break
            }
        }
        prefs.fontSize = size
        prefs.font = fontOverride ?? prefs.font
        prefs.lineSpacing = lineSpacingOverride ?? prefs.lineSpacing
        prefs.paragraphSpacing = paragraphSpacingOverride ?? prefs.paragraphSpacing
        prefs.margin = marginOverride ?? prefs.margin
        prefs.indent = indentOverride ?? prefs.indent
        prefs.paper = paper
        prefs.scrolling = scrolling
        prefs.justified = justified
        prefs.letterSpacing = letterSpacing
        prefs.convert = convert
        prefs.resolvedPaper = palette
        return prefs
    }

    func rendered(allowsEdition: Bool = true) -> ReaderPreferences {
        var prefs = values(allowsEdition: allowsEdition)
        prefs.fontSize *= textScale
        prefs.lineSpacing *= textScale
        prefs.paragraphSpacing *= textScale
        prefs.letterSpacing *= textScale
        return prefs
    }

    func reset() {
        size = 19
        fontOverride = nil
        lineSpacingOverride = nil
        paragraphSpacingOverride = nil
        marginOverride = nil
        indentOverride = nil
        paper = ReaderPaper.followTheme
        scrolling = false
        justified = true
        letterSpacing = 0
        convert = "none"
        extraDim = 0
        warmth = 0
    }
}

// MARK: - 字样与排版

/// 字样：第一屏放常用项（字号、字体、纸色、翻页方式），其余收进「更多排版」。
/// 在阅读页以半高 sheet 打开，正文实时预览；从设置进入时显示示例文字。
struct ReadingPreferencesView: View {
    var showsPreview = true
    /// EPUB 等宿主可传入说明文字；随滚动内容展示，避免再叠一层底部 safeAreaInset 挡住纸色格。
    var footerNote: String? = nil
    var allowsEdition = true
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var layout = ReaderLayoutSettings()
    @AppStorage("reader.pageTurn") private var pageTurn = "slide"
    private var values: ReaderPreferences { layout.values(allowsEdition: allowsEdition) }

    var body: some View {
        VStack(spacing: 0) {
            settingsScroll
            Button("完成") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(height: 50))
                .padding(.horizontal, Theme.space5)
                .padding(.vertical, Theme.space3)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .tint(Theme.accent)
        .navigationTitle("阅读排版").navigationBarTitleDisplayMode(.inline)
    }

    private var settingsScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.space4) {
                EditorialIntro(title: "让这一页更舒服", detail: "设置即时应用。排版与纸色始终由你的阅读偏好决定。", eyebrow: "阅读排版")
                if showsPreview {
                    let prefs = layout.rendered(allowsEdition: allowsEdition)
                    ReaderTypographyPreview(preferences: prefs)
                        .padding(.horizontal, prefs.margin)
                        .padding(.vertical, Theme.cardInset)
                        .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
                        .background(prefs.background, in: RoundedRectangle(cornerRadius: Theme.heroRadius))
                        .accessibilityLabel("排版预览")
                }

                PaperCard {
                    VStack(spacing: Theme.space2) {
                    HStack(spacing: Theme.space2) {
                        Text("字号").font(.body.weight(.medium))
                        stepButton("A−", label: "减小字号") { layout.size = max(14, layout.size - 1) }
                        Spacer(minLength: 0)
                        Text("\(Int(layout.size))").font(.body.weight(.medium)).monospacedDigit()
                        stepButton("A+", label: "增大字号") { layout.size = min(34, layout.size + 1) }
                    }
                    ReaderPreferenceSlider(value: layout.$size, in: 14...34, step: 1)
                        .accessibilityLabel("字号").accessibilityValue("\(Int(layout.size))")
                    let presetLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: Theme.space2))
                        : AnyLayout(HStackLayout(spacing: Theme.space2))
                    presetLayout {
                        ForEach(ReaderComfortPreset.allCases) { preset in
                            Chip(title: preset.title, selected: layout.matches(preset, allowsEdition: allowsEdition)) {
                                Haptics.selection()
                                layout.apply(preset)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("reader.preset.\(preset.rawValue)")
                        }
                    }
                    .padding(.top, Theme.space1)
                    }
                }

                PaperCard {
                    VStack(spacing: Theme.space2) {
                        HStack {
                            Text("行距").font(Theme.sans(15))
                            Spacer()
                            Text("\(Int(values.lineSpacing))").font(Theme.sans(13)).monospacedDigit().foregroundStyle(Theme.ink3)
                        }
                        ReaderPreferenceSlider(value: Binding(get: { values.lineSpacing }, set: { layout.lineSpacingOverride = $0 }), in: 2...28, step: 1).accessibilityLabel("行距")
                    }
                }

                PaperCard {
                VStack(alignment: .leading, spacing: Theme.space2) {
                    HStack {
                        Text("字体").font(.caption).foregroundStyle(Theme.ink3)
                        Spacer()
                        NavigationLink { MyFontsView() } label: {
                            Text(values.font.hasPrefix("custom:") ? (FontLibrary.fonts.first { "custom:" + $0.postScript == values.font }?.name ?? "我的字体") : "我的字体")
                                .font(.caption).lineLimit(2).frame(minHeight: 44)
                        }
                    }
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: Theme.space2) { fontChoices }
                    } else {
                        Grid(horizontalSpacing: Theme.space2, verticalSpacing: Theme.space2) {
                            GridRow {
                                fontChip("serif", "思源宋体")
                                fontChip("kai", "霞鹜文楷")
                                fontChip("hansans", "思源黑体")
                            }
                            GridRow {
                                fontChip("xixihei", "霞鹜新晰黑")
                                fontChip("system", "系统字体")
                                if allowsEdition && layout.direction.collectionIndex != nil {
                                    editionFontChip
                                } else {
                                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                                }
                            }
                        }
                    }
                }

                }
                PaperCard {
                VStack(alignment: .leading, spacing: Theme.space2) {
                    Text("纸色").font(.caption).foregroundStyle(Theme.ink3)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.space3), count: dynamicTypeSize.isAccessibilitySize ? 2 : 4), spacing: Theme.space3) {
                        ForEach(ReaderPaper.choices(selected: layout.paper)) { item in
                            let selected = layout.paper != ReaderPaper.followTheme && ReaderPaper(storedValue: layout.paper) == item
                            Button { Haptics.selection(); layout.paper = item.rawValue } label: {
                                VStack(spacing: Theme.space2) {
                                    RoundedRectangle(cornerRadius: Theme.radiusField)
                                        .fill(item.swatch)
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .overlay {
                                            RoundedRectangle(cornerRadius: Theme.radiusField)
                                                .strokeBorder(selected ? Theme.ink : Theme.line, lineWidth: selected ? 2 : 1)
                                        }
                                        .overlay {
                                            if selected {
                                                ThemeIcon(symbol: Icon.checkmark, size: 18)
                                                    .foregroundStyle(ReaderPreferences(paper: item.rawValue).foreground)
                                            }
                                        }
                                    Text(L(item.name)).font(.caption2).foregroundStyle(Theme.ink3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L(item.name))
                            .accessibilityIdentifier("reader.paper.\(item.rawValue)")
                            // 条件式 addTraits 在纸色切换后有时不撤销/不刷新；先显式移除再按需加回，保证 isSelected 与存储同步。
                            .accessibilityRemoveTraits(.isSelected)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    Button("跟随主题") { layout.paper = ReaderPaper.followTheme }
                        .buttonStyle(ChipPillStyle(selected: layout.paper == ReaderPaper.followTheme))
                        .accessibilityRemoveTraits(.isSelected)
                        .accessibilityAddTraits(layout.paper == ReaderPaper.followTheme ? .isSelected : [])
                        .accessibilityIdentifier("reader.paper.theme")
                }

                }
                PaperCard {
                Toggle(isOn: layout.$alwaysLight) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("浅纸常亮").font(.body.weight(.medium))
                        Text("深色外观下，纸色也保持日间值")
                            .font(.caption).foregroundStyle(Theme.ink3)
                    }
                }
                }

                SegmentedBar(options: [false, true], selection: layout.scrolling,
                             title: { $0 ? "上下滚动" : "左右翻页" }, onSelect: { layout.scrolling = $0 })
                    .accessibilityLabel("翻页方式")

                if !layout.scrolling {
                    SegmentedBar(options: ["slide", "fade", "blur", "none"], selection: pageTurn,
                                 title: { ["slide": "滑动", "fade": "淡入", "blur": "模糊", "none": "无"][$0] ?? $0 },
                                 onSelect: { pageTurn = $0 })
                        .accessibilityLabel("翻页动画")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                NavigationLink { MoreTypographyView(allowsEdition: allowsEdition) } label: {
                    HStack(spacing: Theme.space3) {
                        ThemeIcon(symbol: Icon.moreTypography, size: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("更多排版").font(.body.weight(.medium))
                            Text("行距、段距、页边距与简繁转换")
                                .font(.caption).foregroundStyle(Theme.ink3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ThemeIcon(symbol: Icon.disclosure, size: 18)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(Theme.space4)
                    .frame(minHeight: 64)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.heroRadius))
                }
                .buttonStyle(.plain)

                if let footerNote {
                    Text(footerNote)
                        .font(.footnote).foregroundStyle(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Theme.space5).padding(.top, Theme.space2).padding(.bottom, Theme.cardInset)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("reader.typographyScroll")
    }

    @ViewBuilder private var fontChoices: some View {
        fontChip("serif", "思源宋体")
        fontChip("kai", "霞鹜文楷")
        fontChip("hansans", "思源黑体")
        fontChip("xixihei", "霞鹜新晰黑")
        fontChip("system", "系统字体")
        if allowsEdition && layout.direction.collectionIndex != nil {
            editionFontChip
        }
    }

    private var editionFontChip: some View {
        Chip(title: "主题字体", selected: layout.fontOverride == nil) {
            Haptics.selection(); layout.fontOverride = nil
        }
        .frame(maxWidth: .infinity)
    }

    private func fontChip(_ key: String, _ title: String) -> some View {
        Chip(title: title, selected: values.font == key && (layout.direction.collectionIndex == nil || !allowsEdition || layout.fontOverride != nil)) {
            Haptics.selection(); layout.fontOverride = key
        }
            .frame(maxWidth: .infinity)
    }

    private func stepButton(_ text: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.body.weight(.medium))
                .foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct ReaderTypographyPreview: UIViewRepresentable {
    let preferences: ReaderPreferences

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let sample = Chapter(title: "", text: String(localized: "清晨，湖面还没有醒来。\n让光缓缓移过纸面。"))
        label.attributedText = NativeTypesetter.attributed(sample, preferences: preferences)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return CGSize(width: width, height: uiView.sizeThatFits(.init(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

/// 原生 Slider 仍接收输入；ProgressLine 只绘制轨道，滑块周围留出原生命中位置。
struct ReaderPreferenceSlider: View {
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step: Double = 1
    init(value: Binding<Double>, in bounds: ClosedRange<Double>, step: Double = 1) {
        _value = value; self.bounds = bounds; self.step = step
    }
    var body: some View {
        Slider(value: $value, in: bounds, step: step)
            .tint(Theme.ink2)
            .overlay {
                GeometryReader { geometry in
                    let fraction = min(1, max(0, (value - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)))
                    let thumb = Theme.space6
                    let center = thumb / 2 + (geometry.size.width - thumb) * fraction
                    ProgressLine(value: fraction, tint: Theme.ink2)
                        .mask {
                            HStack(spacing: 0) {
                                Rectangle().frame(width: max(0, center - thumb / 2))
                                Color.clear.frame(width: thumb)
                                Rectangle()
                            }
                        }
                        .frame(maxHeight: .infinity)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}

/// 不常用的排版项：行距、段距、边距、缩进、对齐、双页、恢复默认。
private struct MoreTypographyView: View {
    @AppStorage("reader.epubjs") private var epubjsExperimental = false
    @AppStorage("reader.foliate") private var foliateEnabled = true
    var allowsEdition = true
    private var layout = ReaderLayoutSettings()
    @AppStorage("reader.doublePage") private var doublePage = true
    private var values: ReaderPreferences { layout.values(allowsEdition: allowsEdition) }

    var body: some View {
        Form {
            EditorialIntro(title: "细调阅读的节奏", detail: "字与字、段与段之间，留出适合自己的距离。")
            Section("实验功能") {
                Toggle("网页渲染 EPUB（epub.js）", isOn: $epubjsExperimental)
                    .accessibilityIdentifier("prefs.epubjs")
                Text("用 WKWebView + 本地 epub.js 渲染可重排 EPUB，与默认 Readium 渲染并存；仅本地文件，不联网。进度与默认阅读器共用。")
                    .font(.caption2).foregroundStyle(Theme.ink3)
                Toggle("网页渲染 MOBI/FB2（foliate-js）", isOn: $foliateEnabled)
                    .accessibilityIdentifier("prefs.foliate")
                Text("Foliate 同款渲染器接管 MOBI/AZW3/FB2（含 KF8）；关闭后 MOBI 回退自研解析。FB2 始终由 foliate-js 渲染。")
                    .font(.caption2).foregroundStyle(Theme.ink3)
            }
            Section("护眼与握持") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("护眼暗度")
                        Spacer()
                        Text("\(Int((layout.extraDim * 100).rounded()))%").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    ReaderPreferenceSlider(value: layout.$extraDim, in: 0...0.6, step: 0.05)
                        .accessibilityLabel("护眼暗度")
                        .accessibilityIdentifier("reader.extraDim")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("暖光滤镜")
                        Spacer()
                        Text("\(Int((layout.warmth * 100).rounded()))%").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    ReaderPreferenceSlider(value: layout.$warmth, in: 0...0.5, step: 0.05)
                        .accessibilityLabel("暖光滤镜")
                        .accessibilityIdentifier("reader.warmth")
                }
                Toggle("单手轻点翻下一页", isOn: layout.$singleHandNext)
                    .accessibilityIdentifier("reader.singleHandNext")
            }
            Section("版式") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("字间距")
                        Spacer()
                        Text(layout.letterSpacing.formatted(.number.precision(.fractionLength(0...1)))).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
                    }
                    ReaderPreferenceSlider(value: layout.$letterSpacing, in: -1...6, step: 0.5).accessibilityLabel("字间距")
                }
                adjustment("行距", value: Binding(get: { values.lineSpacing }, set: { layout.lineSpacingOverride = $0 }), range: 2...28)
                adjustment("段落间距", value: Binding(get: { values.paragraphSpacing }, set: { layout.paragraphSpacingOverride = $0 }), range: 0...36)
                adjustment("页边距", value: Binding(get: { values.margin }, set: { layout.marginOverride = $0 }), range: 16...52)
                Toggle("首行两字缩进", isOn: Binding(get: { values.indent }, set: { layout.indentOverride = $0 }))
                Toggle("两端对齐", isOn: layout.$justified)
            }
            if !layout.scrolling {
                Section {
                    Toggle(isOn: $doublePage) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("宽屏自动双页")
                            Text("iPad 或横屏时并排显示两页").font(.caption).foregroundStyle(Theme.ink3)
                        }
                    }
                }
            }
            Section {
                SegmentedBar(options: ["none", "s2t", "t2s"], selection: layout.convert,
                             title: { ["none": "原文", "s2t": "简→繁", "t2s": "繁→简"][$0] ?? $0 },
                             onSelect: { layout.convert = $0 }).accessibilityLabel("简繁")
            } header: { Text("简繁转换") } footer: { Text("只改变显示，不修改书籍文件；朗读仍按原文。") }
            Section {
                Button("恢复护眼默认排版") {
                    layout.reset()
                    doublePage = true
                }
                .frame(maxWidth: .infinity)
            }
        }
        .editorialList()
        .background(Theme.bg)
        .navigationTitle("更多排版").navigationBarTitleDisplayMode(.inline)
    }
    private func adjustment(_ name: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int(value.wrappedValue))").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink3)
            }
            ReaderPreferenceSlider(value: value, in: range, step: 1).accessibilityLabel(name)
        }
    }
}

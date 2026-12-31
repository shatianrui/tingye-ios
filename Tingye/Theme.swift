import SwiftUI
import UIKit
import CoreImage

enum AppThemeDirection: String, CaseIterable, Identifiable {
    case terracotta, moss, press, night
    // Persisted IDs stay stable so saved themes and reader papers still resolve.
    case paperEdit, distantPeaks, swissGrid, soundField
    // 法式漫画贴纸：独立全彩插画与对应的应用图标，仍属于精品主题。
    case parisLove, leftBankCafe, seineNight, provenceHoliday
    // 漫画分区：四款连环画主题，全软件启用网点 / 分格 / 速度线 / 拟声词装饰。
    case mangaShonen, mangaShojo, mangaNoir, mangaPop
    var id: String { rawValue }
    var directionTitle: String {
        switch self {
        case .terracotta: "宣纸朱印"
        case .moss: "竹影青瓷"
        case .press: "墨白"
        case .night: "夜读灯"
        case .paperEdit: "吉维尼睡莲"
        case .distantPeaks: "香榭香氛"
        case .swissGrid: "蔚蓝海岸"
        case .soundField: "歌剧魅影"
        case .parisLove: "蒙马特画室"
        case .leftBankCafe: "晨间面包坊"
        case .seineNight: "国庆烟火"
        case .provenceHoliday: "诺曼底海风"
        case .mangaShonen: "机甲出击"
        case .mangaShojo: "魔法少女"
        case .mangaNoir: "赛博霓虹"
        case .mangaPop: "四格日常"
        }
    }
    /// 漫画主题：界面整体换成漫画分镜语言（粗墨线面板、网点、拟声词）。
    var isManga: Bool { Self.manga.contains(self) }
    /// 法式漫画贴纸使用完整的彩色插画、硬边贴纸与多彩装饰，不归入黑白漫画分区。
    var isFrenchStickerbook: Bool { Self.frenchStickerbook.contains(self) }

    static let storageKey = "app.uiDirection"
    static let defaultDirection: Self = .terracotta

    // Read old selections without rewriting defaults or independently chosen reader papers.
    init(storedValue: String?) {
        switch storedValue {
        case "warmPaper", "editorial": self = .terracotta
        case "teaSmoke": self = .moss
        case "systemClear", "moonWhite": self = .press
        case "nightInkGold", "pineSoot", "oledCyan": self = .night
        case "letterpress", "sakura", "terracottaSteps", "orbit": self = .paperEdit
        case "mintGallery", "glass", "pineWorkshop", "porcelain": self = .distantPeaks
        case "deepSpaceRadio", "pixel", "beeswaxRoom", "manga": self = .soundField
        case "cyanotype", "witch", "grapeGallery", "film": self = .swissGrid
        default: self = storedValue.flatMap(Self.init(rawValue:)) ?? Self.defaultDirection
        }
    }

    static var current: Self { Self(storedValue: UserDefaults.standard.string(forKey: storageKey)) }
    var forcesDarkAppearance: Bool { self == .night || self == .soundField || self == .seineNight || self == .mangaNoir }
    static let essentials: [Self] = [.terracotta, .moss, .press, .night]
    /// 八款精品主题：保留既有四款的 ID 和顺序，再追加四款法式漫画贴纸。
    static let collection: [Self] = [.paperEdit, .distantPeaks, .swissGrid, .soundField, .parisLove, .leftBankCafe, .seineNight, .provenceHoliday]
    static let frenchStickerbook: [Self] = [.parisLove, .leftBankCafe, .seineNight, .provenceHoliday]
    static let manga: [Self] = [.mangaShonen, .mangaShojo, .mangaNoir, .mangaPop]
    /// 精品 + 漫画两组「版藏」主题共用编号：精品为 NO.01–NO.08，漫画为 NO.09–NO.12。
    var collectionIndex: Int? { (Self.collection + Self.manga).firstIndex(of: self).map { $0 + 1 } }
    /// 版藏编号的罗马数字（Ⅰ–Ⅻ），用于外观选择器与扉页。
    var collectionNumeral: String {
        guard let idx = collectionIndex else { return "" }
        return ["Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ", "Ⅵ", "Ⅶ", "Ⅷ", "Ⅸ", "Ⅹ", "Ⅺ", "Ⅻ"][min(idx, 12) - 1]
    }
    var collectionTag: String {
        switch self {
        case .terracotta: "Rice Paper · Seal"
        case .moss: "Bamboo · Celadon"
        case .press: "Monochrome Ink"
        case .night: "Reading Lamp"
        case .paperEdit: "Giverny"
        case .distantPeaks: "Parfumerie"
        case .swissGrid: "Côte d’Azur"
        case .soundField: "Opéra Garnier"
        case .parisLove: "Atelier Montmartre"
        case .leftBankCafe: "Boulangerie"
        case .seineNight: "Feu du 14 Juillet"
        case .provenceHoliday: "Brise de Normandie"
        case .mangaShonen: "Mecha Launch"
        case .mangaShojo: "Magical Girl"
        case .mangaNoir: "Cyber Neon"
        case .mangaPop: "Yonkoma Days"
        }
    }
    var collectionDescription: String {
        switch self {
        case .terracotta: "生宣米白 · 朱砂印泥 · 竖排书香"
        case .moss: "青瓷釉色 · 竹影婆娑 · 清晨窗纱"
        case .press: "冷灰纸面 · 浓墨正文 · 极简无彩"
        case .night: "深海墨蓝 · 琥珀台灯 · 护眼夜读（强制深色）"
        case .paperEdit: "莫奈睡莲 · 池水青绿 · 紫藤花廊"
        case .distantPeaks: "琥珀香水瓶 · 玫瑰金 · 丝绒缎带"
        case .swissGrid: "地中海蓝 · 柠檬黄 · 条纹遮阳伞"
        case .soundField: "丝绒绯红 · 香槟水晶灯 · 金色包厢（强制深色）"
        case .parisLove: "贝雷帽红 × 钴蓝 · 调色盘与画笔"
        case .leftBankCafe: "麦穗金 × 草莓红 · 法棍与可颂"
        case .seineNight: "铁塔夜空 × 三色烟火 · 节日焰光（强制深色）"
        case .provenceHoliday: "海魂衫藏青 × 灯塔红 · 沙滩明信片"
        case .mangaShonen: "钢铁灰 · 警示橙 · 推进器尾焰"
        case .mangaShojo: "薰衣草紫 · 薄荷星杖 · 变身光环"
        case .mangaNoir: "漆黑雨夜 · 青色霓虹 · 故障信号（强制深色）"
        case .mangaPop: "薄荷奶绿 · 番茄红 · 四格分镜"
        }
    }
    var brandEyebrow: String { collectionIndex == nil ? "TINGYE · LIBRARY" : L("听页") }
    var previewColorScheme: ColorScheme { forcesDarkAppearance ? .dark : .light }
    /// 漫画主题的拟声词装饰，出现在栏目标题与空状态旁。
    var sfxWord: String {
        switch self {
        case .mangaShonen: "ガシャン!"
        case .mangaShojo: "キラリン♪"
        case .mangaNoir: "ザザッ…"
        case .mangaPop: "ほっこり"
        default: ""
        }
    }
    /// 浪漫主义主题的法文 motto，像拟声词一样点缀栏目标题、空状态与章题。
    var motto: String {
        switch self {
        case .paperEdit: "Impression"
        case .distantPeaks: "Eau de rêve"
        case .swissGrid: "Soleil bleu"
        case .soundField: "Encore"
        case .parisLove: "Peindre la vie"
        case .leftBankCafe: "Bon appétit"
        case .seineNight: "Vive la fête"
        case .provenceHoliday: "Le large"
        default: ""
        }
    }
    /// 额外的贴纸色只用于插画和装饰，文字仍使用通过 WCAG 的 palette.accent。
    var stickerSecondary: Color {
        switch self {
        case .parisLove: .dynamicLight(0x2F5FA8, 0x8FB2EE)
        case .leftBankCafe: .dynamicLight(0xD9475B, 0xF28C9A)
        case .seineNight: Color(hex: 0xFF6B8B)
        case .provenceHoliday: .dynamicLight(0xD9473F, 0xF2908A)
        default: ThemePalette.palette(for: self).accent
        }
    }
    var stickerTertiary: Color {
        switch self {
        case .parisLove: Color(hex: 0xF2C14E)
        case .leftBankCafe: Color(hex: 0xE8B04B)
        case .seineNight: Color(hex: 0x6BC8FF)
        case .provenceHoliday: Color(hex: 0xF2C978)
        default: ThemePalette.palette(for: self).accentSoft
        }
    }
    var stickerSky: Color {
        switch self {
        case .parisLove: .dynamicLight(0xF6D9C6, 0x5A3A48)
        case .leftBankCafe: .dynamicLight(0xF8DFB9, 0x4F3B28)
        case .seineNight: Color(hex: 0x1C2560)
        case .provenceHoliday: .dynamicLight(0xBFE0F2, 0x2A4660)
        default: ThemePalette.palette(for: self).surface2
        }
    }
    var stickerInk: Color {
        switch self {
        case .parisLove: Color(hex: 0x2F2430)
        case .leftBankCafe: Color(hex: 0x3A2A1A)
        case .seineNight: Color(hex: 0xFFF3E4)
        case .provenceHoliday: Color(hex: 0x17263D)
        default: ThemePalette.palette(for: self).ink
        }
    }
    var stickerLabelInk: Color {
        self == .seineNight ? ThemePalette.palette(for: self).bg : stickerInk
    }
    var artworkName: String { "Edition-" + rawValue }
    var plateColor: Color {
        switch self {
        case .soundField: Color(hex: 0x12090D)
        case .swissGrid: ThemePalette.palette(for: self).accentSoft
        default: ThemePalette.palette(for: self).bg
        }
    }
    var plateInk: Color { ThemePalette.palette(for: self).ink }
}

struct ThemeBrandEmblem: View {
    let theme: AppThemeDirection
    var size: CGFloat = 11
    var tint: Color? = nil

    var body: some View {
        Group {
            switch theme {
            case .paperEdit, .distantPeaks, .soundField, .swissGrid:
                // 法式浪漫主义：四枚花饰徽章，颜色与主题主色一致。
                EditionBloom(index: (theme.collectionIndex ?? 1) - 1,
                             color: theme.collectionIndex == nil ? nil : ThemePalette.palette(for: theme).accent).frame(width: size, height: size)
            case .parisLove, .leftBankCafe, .seineNight, .provenceHoliday:
                FrenchStickerGlyph(theme: theme, size: size)
            case .mangaShonen, .mangaShojo, .mangaNoir, .mangaPop:
                MangaSpeechGlyph(size: size)
            default:
                Rectangle().frame(width: 7, height: 7)
            }
        }
        .foregroundStyle(tint ?? ThemePalette.palette(for: theme).accent)
        .accessibilityHidden(true)
    }
}

/// 法式漫画贴纸徽章：奶白模切边、第二主题色底与一枚小图案。
struct FrenchStickerGlyph: View {
    let theme: AppThemeDirection
    var size: CGFloat = 11
    private var symbol: String {
        switch theme {
        case .parisLove: "paintpalette.fill"
        case .leftBankCafe: "birthday.cake.fill"
        case .seineNight: "party.popper.fill"
        case .provenceHoliday: "sailboat.fill"
        default: Icon.sparkle
        }
    }
    var body: some View {
        ZStack {
            Circle().fill(ThemePalette.palette(for: theme).ink)
                .frame(width: size, height: size)
            Circle().fill(theme.stickerTertiary)
                .frame(width: max(1, size - 2), height: max(1, size - 2))
            Image(systemName: symbol)
                .font(.system(size: size * 0.54, weight: .bold))
                .foregroundStyle(theme.stickerLabelInk)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ThemeSpectrumGlyph: View {
    var active: Bool = true
    var color: Color = Theme.accent
    var secondary: Color = Theme.ink2
    private let heights: [CGFloat] = [5, 11, 7, 12, 6]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<heights.count, id: \.self) { index in
                Capsule()
                    .fill(index == 1 || index == 3 ? color : secondary.opacity(0.85))
                    .frame(width: 2, height: active ? heights[index] : 4)
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// Ink and flowers are interface decorations, never written to the book or its cover.
struct EditionBloom: View {
    let index: Int
    var color: Color? = nil
    static let colors: [UInt32] = [0x8E3A4C, 0xA8842C, 0x2E4E8F, 0xE8C26A, 0xC43743, 0x46765C]
    var body: some View {
        let petal = color ?? Color(hex: Self.colors[index % Self.colors.count])
        ZStack {
            // 外层十二瓣 + 内层八瓣 + 金环，浪漫主义花饰。
            ForEach(0..<12, id: \.self) { n in
                Capsule().fill(petal.opacity(n.isMultiple(of: 2) ? 1 : 0.8))
                    .scaleEffect(x: 0.24, y: 0.52, anchor: .top)
                    .rotationEffect(.degrees(Double(n * 30 + index * 12)))
            }
            ForEach(0..<8, id: \.self) { n in
                Capsule().fill(petal)
                    .scaleEffect(x: 0.2, y: 0.36, anchor: .top)
                    .rotationEffect(.degrees(Double(n * 45 + 22 + index * 12)))
            }
            Circle().stroke(petal, lineWidth: 1.2).scaleEffect(0.92)
            Circle().fill(Color(hex: 0xFFBD43)).scaleEffect(0.3)
            Circle().fill(Color(hex: 0x713623)).scaleEffect(0.13)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// 浪漫主义分隔线：发丝线 — 花饰 — 发丝线，居中对称。
struct FleuronDivider: View {
    var body: some View {
        HStack(spacing: Theme.space2) {
            InkRule(height: Theme.hairline, color: Theme.lineField)
            EditionBloom(index: (Theme.direction.collectionIndex ?? 1) - 1,
                             color: Theme.direction.collectionIndex == nil ? nil : ThemePalette.palette(for: Theme.direction).accent)
                .frame(width: 12, height: 12)
            InkRule(height: Theme.hairline, color: Theme.lineField)
        }
        .accessibilityHidden(true)
    }
}

/// 四角 L 形卷草 ornament，贴着画框内缘。
struct CornerOrnaments: View {
    var inset: CGFloat = 6
    var length: CGFloat = 16
    var color: Color = Theme.accent
    var body: some View {
        GeometryReader { geo in
            let c = color.opacity(0.55)
            Path { p in
                let w = geo.size.width, h = geo.size.height, i = inset, l = length
                p.move(to: CGPoint(x: i, y: i + l)); p.addLine(to: CGPoint(x: i, y: i)); p.addLine(to: CGPoint(x: i + l, y: i))
                p.move(to: CGPoint(x: w - i - l, y: i)); p.addLine(to: CGPoint(x: w - i, y: i)); p.addLine(to: CGPoint(x: w - i, y: i + l))
                p.move(to: CGPoint(x: i, y: h - i - l)); p.addLine(to: CGPoint(x: i, y: h - i)); p.addLine(to: CGPoint(x: i + l, y: h - i))
                p.move(to: CGPoint(x: w - i - l, y: h - i)); p.addLine(to: CGPoint(x: w - i, y: h - i)); p.addLine(to: CGPoint(x: w - i, y: h - i - l))
            }
            .stroke(c, lineWidth: 1.2)
        }
        .accessibilityHidden(true)
    }
}

/// 浪漫主义暗纹：菱形点阵（暗花缎面），Canvas 绘制，零图片资源。
struct RomanticDamaskField: View {
    var color: Color = Theme.accent.opacity(0.05)
    var spacing: CGFloat = 26
    var body: some View {
        Canvas { context, size in
            var y = spacing / 2
            var row = 0
            while y < size.height {
                var x = spacing / 2 + (row.isMultiple(of: 2) ? 0 : spacing / 2)
                while x < size.width {
                    let r: CGFloat = 1.6
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: x, y: y - r))
                    diamond.addLine(to: CGPoint(x: x + r, y: y))
                    diamond.addLine(to: CGPoint(x: x, y: y + r))
                    diamond.addLine(to: CGPoint(x: x - r, y: y))
                    diamond.closeSubpath()
                    context.fill(diamond, with: .color(color))
                    x += spacing
                }
                y += spacing
                row += 1
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 精品主题的整页氛围：暗纹底 + 中心微亮晕影 + 双花饰水印 + 四角卷草。
struct RomanticBackdrop: View {
    var body: some View {
        ZStack {
            RomanticDamaskField()
                .ignoresSafeArea()
            RadialGradient(colors: [Theme.surface.opacity(0.5), .clear],
                           center: .center, startRadius: 40, endRadius: 560)
            .ignoresSafeArea()
            EditionBloom(index: (Theme.direction.collectionIndex ?? 1) - 1,
                             color: Theme.direction.collectionIndex == nil ? nil : ThemePalette.palette(for: Theme.direction).accent)
                .frame(width: 460, height: 460)
                .opacity(0.08)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .offset(x: 60, y: 70)
            EditionBloom(index: (Theme.direction.collectionIndex ?? 1) - 1,
                             color: Theme.direction.collectionIndex == nil ? nil : ThemePalette.palette(for: Theme.direction).accent)
                .frame(width: 190, height: 190)
                .opacity(0.07)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .offset(x: -40, y: -30)
            GeometryReader { geo in
                let c = Theme.accent.opacity(0.22)
                Path { p in
                    let m = 26.0, l = 64.0
                    p.move(to: CGPoint(x: m, y: m + l)); p.addQuadCurve(to: CGPoint(x: m, y: m), control: CGPoint(x: m, y: m)); p.addLine(to: CGPoint(x: m + l, y: m))
                    p.move(to: CGPoint(x: geo.size.width - m - l, y: m)); p.addLine(to: CGPoint(x: geo.size.width - m, y: m)); p.addLine(to: CGPoint(x: geo.size.width - m, y: m + l))
                    p.move(to: CGPoint(x: m, y: geo.size.height - m - l)); p.addLine(to: CGPoint(x: m, y: geo.size.height - m)); p.addLine(to: CGPoint(x: m + l, y: geo.size.height - m))
                    p.move(to: CGPoint(x: geo.size.width - m - l, y: geo.size.height - m)); p.addLine(to: CGPoint(x: geo.size.width - m, y: geo.size.height - m)); p.addLine(to: CGPoint(x: geo.size.width - m, y: geo.size.height - m - l))
                }
                .stroke(c, lineWidth: 2)
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 法式贴纸书的整页底纹：双色网点、漫画星光与淡淡的大号场景徽章。
struct FrenchStickerbookBackdrop: View {
    var body: some View {
        let theme = Theme.direction
        ZStack {
            ScreentoneView(color: theme.stickerSecondary.opacity(0.10), spacing: 19)
                .ignoresSafeArea()
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                ThemeBrandEmblem(theme: theme, size: side * 0.55)
                    .opacity(0.07)
                    .rotationEffect(.degrees(-8))
                    .position(x: geo.size.width * 0.87, y: geo.size.height * 0.78)
                Text(theme.motto)
                    .font(Theme.serif(max(28, side * 0.085)).italic())
                    .foregroundStyle(theme.stickerSecondary)
                    .opacity(0.08)
                    .rotationEffect(.degrees(-7))
                    .position(x: geo.size.width * 0.48, y: min(160, geo.size.height * 0.22))
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct EditionArtwork: View {
    let theme: AppThemeDirection
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if animated && !reduceMotion && phase == .active {
                illustration.phaseAnimator([false, true]) { content, lifted in
                    content
                        .offset(y: lifted && (theme == .paperEdit || theme == .parisLove) ? -4 : 0)
                        .rotationEffect(.degrees(lifted && (theme == .swissGrid || theme == .leftBankCafe) ? 1.6 : 0), anchor: .bottom)
                        .scaleEffect(lifted && (theme == .distantPeaks || theme == .provenceHoliday) ? 1.025 : 1)
                        .brightness(lifted && (theme == .soundField || theme == .seineNight) ? 0.045 : 0)
                } animation: { _ in .easeInOut(duration: 3.6) }
            } else {
                illustration
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var illustration: some View {
        let art = Image(theme.artworkName).resizable().scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        // 漫画与法式贴纸插画的色块一直画到画布边缘；整图清晰显示，不使用径向渐隐 mask。
        if theme.isManga || theme.isFrenchStickerbook { return AnyView(art) }
        return AnyView(art.mask {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                RadialGradient(colors: [.black, .clear], center: .center,
                               startRadius: side * 0.44, endRadius: side * 0.68)
            }
        })
    }
}

struct CollectionThemeBanner: View {
    let theme: AppThemeDirection
    var body: some View {
        let radius = ThemeMetrics.metrics(for: theme).radius
        EditionArtwork(theme: theme)
            .frame(height: 84).frame(maxWidth: .infinity)
            .background(theme.plateColor)
            .overlay(alignment: .bottomLeading) {
                if theme.isFrenchStickerbook {
                    Text(theme.motto)
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.stickerLabelInk)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(theme.stickerTertiary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(ThemePalette.palette(for: theme).ink, lineWidth: 0.8) }
                        .rotationEffect(.degrees(-3))
                        .padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                if theme.isFrenchStickerbook {
                    FrenchStickerGlyph(theme: theme, size: 24).rotationEffect(.degrees(8)).padding(7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius * 0.6, style: .continuous))
            .overlay {
                if theme.isFrenchStickerbook {
                    RoundedRectangle(cornerRadius: radius * 0.6, style: .continuous)
                        .strokeBorder(ThemePalette.palette(for: theme).ink, lineWidth: 1.2)
                }
            }
            .accessibilityHidden(true)
    }
}

struct EditionIntro: View {
    let title: String
    let detail: String?
    private var theme: AppThemeDirection { Theme.direction }
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            VStack(alignment: .leading, spacing: 6) {
                Text(L(title)).font(Theme.display(25, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                if let detail { Text(L(detail)).font(.footnote).fixedSize(horizontal: false, vertical: true) }
            }
            .foregroundStyle(theme.plateInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            EditionArtwork(theme: theme).frame(width: 104, height: 104)
        }
        .padding(theme == .paperEdit ? 0 : 10)
        .background(theme.plateColor, in: RoundedRectangle(cornerRadius: Theme.heroRadius, style: .continuous))
        .overlay {
            let frame = RoundedRectangle(cornerRadius: Theme.heroRadius, style: .continuous)
            frame.strokeBorder(theme.plateInk.opacity(0.28), lineWidth: Theme.hairline)
            frame.inset(by: 3).strokeBorder(theme.plateInk.opacity(0.18), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}

struct ThemePalette {
    let bg, surface, surface2, surfaceSunken, ink, ink2, ink3, ink4, line, lineField, controlTrack: Color
    let accent, accentSoft, clay, onClay, danger, dangerSoft: Color

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    private init(bg: Color, surface: Color, surface2: Color, surfaceSunken: Color,
                 ink: Color, ink2: Color, ink3: Color, line: Color,
                 accent: Color, accentSoft: Color, onAccent: Color, alwaysDark: Bool = false) {
        self.bg = bg; self.surface = surface; self.surface2 = surface2; self.surfaceSunken = surfaceSunken
        self.ink = ink; self.ink2 = ink2; self.ink3 = ink3; ink4 = ink3; self.line = line
        // 功能性进度轨道：用已达文本对比度的 ink3，确保对 bg/surface/surface2 ≥3:1；装饰线仍用 line。
        self.controlTrack = ink3
        let baseInk = UIColor(ink)
        self.lineField = Color(UIColor { traits in
            baseInk.resolvedColor(with: traits).withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.16 : 0.14)
        })
        self.accent = accent; self.accentSoft = accentSoft; clay = accent; onClay = onAccent
        danger = Self.pair(alwaysDark ? 0xF4A6A3 : 0x9E2A2B, 0xF4A6A3)
        dangerSoft = Self.pair(alwaysDark ? 0x472D35 : 0xF9EAE8, 0x472D35)
    }

    private static let terracotta = Self(
        bg: pair(0xF7F2E7, 0x221B18), surface: pair(0xFDFAF2, 0x2D2420),
        surface2: pair(0xEFE6D4, 0x3A2E29), surfaceSunken: pair(0xE8DEC9, 0x18120F),
        ink: pair(0x2A2320, 0xF5EADD), ink2: pair(0x4E433C, 0xDCCBBE), ink3: pair(0x675A50, 0xBFA999),
        line: pair(0xD8CCB6, 0x4E3D35), accent: pair(0xA3301F, 0xF59E89),
        accentSoft: pair(0xF6E0D6, 0x4A2A22), onAccent: pair(0xFFF8EE, 0x2E120C))

    private static let moss = Self(
        bg: pair(0xECF3EE, 0x17241F), surface: pair(0xF6FAF6, 0x1F2F29),
        surface2: pair(0xDCEAE2, 0x293D35), surfaceSunken: pair(0xD4E3DA, 0x101A16),
        ink: pair(0x1B2E27, 0xE4F2EA), ink2: pair(0x365248, 0xC3DACD), ink3: pair(0x496358, 0xA2BFB1),
        line: pair(0xB5CDC0, 0x3A5448), accent: pair(0x1F6B57, 0x8FD6BE),
        accentSoft: pair(0xD6EBE2, 0x24443A), onAccent: pair(0xF4FBF7, 0x0E241D))

    private static let press = Self(
        bg: pair(0xF4F4F2, 0x1A1B1D), surface: pair(0xFFFFFF, 0x232427),
        surface2: pair(0xE7E8E6, 0x2E3034), surfaceSunken: pair(0xDDDEDC, 0x121315),
        ink: pair(0x17181A, 0xF0F0EE), ink2: pair(0x3B3D41, 0xD0D1D3), ink3: pair(0x55585D, 0xA9ACB1),
        line: pair(0xC4C6C8, 0x45484D), accent: pair(0x1E2530, 0xE4E7EC),
        accentSoft: pair(0xE3E6EA, 0x383D45), onAccent: pair(0xFFFFFF, 0x1A1D22))

    private static let night = Self(
        bg: Color(UIColor(hex: 0x14202A)), surface: Color(UIColor(hex: 0x1B2A36)),
        surface2: Color(UIColor(hex: 0x233543)), surfaceSunken: Color(UIColor(hex: 0x0D161D)),
        ink: Color(UIColor(hex: 0xF3E8D4)), ink2: Color(UIColor(hex: 0xD3CCBE)), ink3: Color(UIColor(hex: 0xADA898)),
        line: Color(UIColor(hex: 0x354757)), accent: Color(UIColor(hex: 0xF2B65E)),
        accentSoft: Color(UIColor(hex: 0x33382F)), onAccent: Color(UIColor(hex: 0x2A1C08)), alwaysDark: true)

    // 法式浪漫主义 · 波尔多：象牙纸 + 酒红主色，夜间为深茄皮纸。
    private static let paperEdit = Self(
        bg: pair(0xF1F4EE, 0x172221), surface: pair(0xFAFBF6, 0x1F2D2C),
        surface2: pair(0xE2EBE3, 0x293A39), surfaceSunken: pair(0xDCE5DC, 0x101818),
        ink: pair(0x1F2D2B, 0xE9F2EC), ink2: pair(0x41524F, 0xC9D8D2), ink3: pair(0x566663, 0xA6B9B3),
        line: pair(0xC2D2C8, 0x3B5150), accent: pair(0x24675F, 0x93D3C7),
        accentSoft: pair(0xE3E2F1, 0x33344D), onAccent: pair(0xF6FBF8, 0x0E2522))

    // 法式浪漫主义 · 凡尔赛：奶油纸 + 古董金，夜间为暖调墨纸。
    private static let distantPeaks = Self(
        bg: pair(0xFAF1EB, 0x1F1716), surface: pair(0xFFFAF6, 0x2A201E),
        surface2: pair(0xF3E2D8, 0x372A27), surfaceSunken: pair(0xEEDDD2, 0x151010),
        ink: pair(0x2C1E1B, 0xF6E9E2), ink2: pair(0x57423C, 0xDCC5BC), ink3: pair(0x6E5750, 0xBCA299),
        line: pair(0xE0CCC0, 0x4C3A35), accent: pair(0x94452F, 0xF2AC8E),
        accentSoft: pair(0xF6E1D6, 0x472E26), onAccent: pair(0xFFF8F3, 0x2E140C))

    // 法式浪漫主义 · 午夜巴黎：深紫黑纸 + 烛金，始终深色。
    private static let soundField = Self(
        bg: Color(UIColor(hex: 0x1A0F14)), surface: Color(UIColor(hex: 0x26161D)),
        surface2: Color(UIColor(hex: 0x341E27)), surfaceSunken: Color(UIColor(hex: 0x10090C)),
        ink: Color(UIColor(hex: 0xF7EADF)), ink2: Color(UIColor(hex: 0xD8C2BC)), ink3: Color(UIColor(hex: 0xB49C97)),
        line: Color(UIColor(hex: 0x4D2F38)), accent: Color(UIColor(hex: 0xF0C987)),
        accentSoft: Color(UIColor(hex: 0x4A1E2A)), onAccent: Color(UIColor(hex: 0x2B1A06)), alwaysDark: true)

    // 法式浪漫主义 · 塞纳河：冷纸白 + 河蓝，夜间为墨蓝河岸。
    private static let swissGrid = Self(
        bg: pair(0xF3F8FB, 0x0F1B26), surface: pair(0xFFFFFF, 0x162533),
        surface2: pair(0xE1EEF6, 0x1E3142), surfaceSunken: pair(0xEAF2F8, 0x09121A),
        ink: pair(0x132433, 0xE8F3FA), ink2: pair(0x39506A, 0xC1D5E4), ink3: pair(0x4D637A, 0x9CB4C8),
        line: pair(0xC1D6E6, 0x2E4559), accent: pair(0x0B5A8C, 0x8CCBF2),
        accentSoft: pair(0xFFF2C2, 0x2E3A1E), onAccent: pair(0xF6FBFF, 0x082033))

    // MARK: - 法式漫画贴纸（亮色插画 + 可读性更高的深色文字主色）

    private static let parisLove = Self(
        bg: pair(0xFBF3E9, 0x231A22), surface: pair(0xFFFAF3, 0x2F222C),
        surface2: pair(0xF5E3D6, 0x3D2C38), surfaceSunken: pair(0xF1E2D2, 0x181117),
        ink: pair(0x2F2430, 0xFBEFE6), ink2: pair(0x594853, 0xE1CDD3), ink3: pair(0x6B5863, 0xC3AAB4),
        line: pair(0xE2A99A, 0x6A4A58), accent: pair(0xB0322E, 0xFF9C8F),
        accentSoft: pair(0xFBDCD4, 0x50292A), onAccent: pair(0xFFFAF3, 0x35100E))

    private static let leftBankCafe = Self(
        bg: pair(0xFBF4E3, 0x241C14), surface: pair(0xFFFBF0, 0x30261B),
        surface2: pair(0xF4E4C2, 0x3E3122), surfaceSunken: pair(0xEFE3C8, 0x18120C),
        ink: pair(0x3A2A1A, 0xFAEEDB), ink2: pair(0x5E4A35, 0xDFCCB2), ink3: pair(0x6E5840, 0xC4AD8C),
        line: pair(0xD9B97E, 0x5E4A30), accent: pair(0x8A4B12, 0xF2B872),
        accentSoft: pair(0xF6E2BF, 0x4A361E), onAccent: pair(0xFFFBF0, 0x2E1A06))

    private static let seineNight = Self(
        bg: Color(UIColor(hex: 0x0E1433)), surface: Color(UIColor(hex: 0x1A2250)),
        surface2: Color(UIColor(hex: 0x252E63)), surfaceSunken: Color(UIColor(hex: 0x080C24)),
        ink: Color(UIColor(hex: 0xFFF3E4)), ink2: Color(UIColor(hex: 0xD6D2EE)), ink3: Color(UIColor(hex: 0xB9B4DA)),
        line: Color(UIColor(hex: 0x4C5591)), accent: Color(UIColor(hex: 0xFFB86B)),
        accentSoft: Color(UIColor(hex: 0x3E3360)), onAccent: Color(UIColor(hex: 0x2E1A05)), alwaysDark: true)

    private static let provenceHoliday = Self(
        bg: pair(0xF2F6F8, 0x121C2A), surface: pair(0xFFFFFF, 0x1A2638),
        surface2: pair(0xDCE9F2, 0x233249), surfaceSunken: pair(0xE6EEF3, 0x0B121C),
        ink: pair(0x17263D, 0xECF2F8), ink2: pair(0x3A4C66, 0xC6D3E2), ink3: pair(0x4C5E78, 0xA3B4C8),
        line: pair(0x9DB6CF, 0x3A4E6A), accent: pair(0x1F3F7A, 0x9DB9F0),
        accentSoft: pair(0xDCE6F7, 0x26365A), onAccent: pair(0xF7FAFF, 0x0D1A33))

    // MARK: - 漫画主题（白纸黑墨 + 主色网点）

    private static let mangaShonen = Self(
        bg: pair(0xF1F2F0, 0x16181A), surface: pair(0xFFFFFF, 0x202326),
        surface2: pair(0xE2E4E1, 0x2B2F33), surfaceSunken: pair(0xD8DAD7, 0x0E1011),
        ink: pair(0x15181B, 0xF1F3F2), ink2: pair(0x3E4348, 0xCCD1D4), ink3: pair(0x575D63, 0xA3AAB0),
        line: pair(0xBFC3C6, 0x3E444A), accent: pair(0xB34700, 0xFF9447),
        accentSoft: pair(0xFDEDE0, 0x4A2A14), onAccent: pair(0xFFFFFF, 0x1F0D00))

    private static let mangaShojo = Self(
        bg: pair(0xF8F4FF, 0x1B1526), surface: pair(0xFFFFFF, 0x251D33),
        surface2: pair(0xECE3FB, 0x322742), surfaceSunken: pair(0xE4D9F7, 0x120D1A),
        ink: pair(0x261A38, 0xF4EEFF), ink2: pair(0x52436A, 0xD8CCEE), ink3: pair(0x67587F, 0xB6A8CF),
        line: pair(0xD8C8F0, 0x463A5C), accent: pair(0x6E35B8, 0xCDA8FF),
        accentSoft: pair(0xD8F5EC, 0x2A3F3A), onAccent: pair(0xFFFFFF, 0x200A3A))

    private static let mangaNoir = Self(
        bg: Color(UIColor(hex: 0x0B0D12)), surface: Color(UIColor(hex: 0x141820)),
        surface2: Color(UIColor(hex: 0x1C222C)), surfaceSunken: Color(UIColor(hex: 0x05070A)),
        ink: Color(UIColor(hex: 0xE9F6F7)), ink2: Color(UIColor(hex: 0xBFD3D6)), ink3: Color(UIColor(hex: 0x8FA6AA)),
        line: Color(UIColor(hex: 0x2A3542)), accent: Color(UIColor(hex: 0x3EF0DC)),
        accentSoft: Color(UIColor(hex: 0x102C2E)), onAccent: Color(UIColor(hex: 0x04201D)), alwaysDark: true)

    private static let mangaPop = Self(
        bg: pair(0xEAF6E6, 0x141C16), surface: pair(0xFBFFF8, 0x1C261F),
        surface2: pair(0xD6EDCF, 0x26332A), surfaceSunken: pair(0xDDEED6, 0x0C120E),
        ink: pair(0x17241A, 0xECF7EC), ink2: pair(0x3A4D3E, 0xC8DCC9), ink3: pair(0x4D6151, 0xA3BCA6),
        line: pair(0x17241A, 0x3A4D3E), accent: pair(0xC2331F, 0xFF8A75),
        accentSoft: pair(0xFFE9E3, 0x4A2219), onAccent: pair(0xFFFFFF, 0x2A0A04))

    static func palette(for direction: AppThemeDirection) -> Self {
        switch direction {
        case .terracotta: terracotta
        case .moss: moss
        case .press: press
        case .night: night
        case .paperEdit: paperEdit
        case .distantPeaks: distantPeaks
        case .soundField: soundField
        case .swissGrid: swissGrid
        case .parisLove: parisLove
        case .leftBankCafe: leftBankCafe
        case .seineNight: seineNight
        case .provenceHoliday: provenceHoliday
        case .mangaShonen: mangaShonen
        case .mangaShojo: mangaShojo
        case .mangaNoir: mangaNoir
        case .mangaPop: mangaPop
        }
    }
}

struct ThemeMetrics {
    let radius, heroRadius, buttonRadius, radiusField, radiusSmall, radiusPill, buttonRadiusSmall: CGFloat
    let coverMin, coverMax, coverWidthMultiplier, inset, insetCompact, cardInset, sectionSpacing: CGFloat
    let hairline, rule, ruleMedium, ruleHeavy, progressHeight, mastheadTracking: CGFloat
    let space1: CGFloat = 4, space2: CGFloat = 8, space3: CGFloat = 12, space4: CGFloat = 16
    let space5: CGFloat = 24, space6: CGFloat = 32, space7: CGFloat = 48
    let rowMinHeight: CGFloat = 52, pageWidth: CGFloat = 720, buttonHeight: CGFloat = 50
    let iconButtonSize: CGFloat = 44, sealDotSize: CGFloat = 6
    let pressedOpacity: CGFloat = 0.88, disabledOpacity: CGFloat = 0.4

    private static let terracotta = build(for: .terracotta)
    private static let moss = build(for: .moss)
    private static let press = build(for: .press)
    private static let night = build(for: .night)
    private static let paperEdit = build(for: .paperEdit)
    private static let distantPeaks = build(for: .distantPeaks)
    private static let soundField = build(for: .soundField)
    private static let swissGrid = build(for: .swissGrid)
    private static let parisLove = build(for: .parisLove)
    private static let leftBankCafe = build(for: .leftBankCafe)
    private static let seineNight = build(for: .seineNight)
    private static let provenceHoliday = build(for: .provenceHoliday)
    private static let mangaShonen = build(for: .mangaShonen)
    private static let mangaShojo = build(for: .mangaShojo)
    private static let mangaNoir = build(for: .mangaNoir)
    private static let mangaPop = build(for: .mangaPop)

    static func metrics(for direction: AppThemeDirection) -> Self {
        switch direction {
        case .terracotta: terracotta
        case .moss: moss
        case .press: press
        case .night: night
        case .paperEdit: paperEdit
        case .distantPeaks: distantPeaks
        case .soundField: soundField
        case .swissGrid: swissGrid
        case .parisLove: parisLove
        case .leftBankCafe: leftBankCafe
        case .seineNight: seineNight
        case .provenceHoliday: provenceHoliday
        case .mangaShonen: mangaShonen
        case .mangaShojo: mangaShojo
        case .mangaNoir: mangaNoir
        case .mangaPop: mangaPop
        }
    }

    private static func build(for direction: AppThemeDirection) -> Self {
        let radius: CGFloat = switch direction {
        case .terracotta: 12
        case .moss: 16
        case .press: 8
        case .night: 14
        case .paperEdit: 18
        case .distantPeaks: 20
        case .swissGrid: 12
        case .soundField: 22
        case .parisLove: 20
        case .leftBankCafe: 10
        case .seineNight: 26
        case .provenceHoliday: 22
        case .mangaShonen: 3
        case .mangaShojo: 14
        case .mangaNoir: 2
        case .mangaPop: 6
        }
        // 既有法式精品使用胶囊按钮；新增贴纸主题在下方保留各自按钮轮廓。
        let pill = direction.collectionIndex != nil
        let buttonRadius: CGFloat = switch direction {
        case .parisLove: 10
        case .leftBankCafe: 4
        case .seineNight: 28
        case .provenceHoliday: 14
        default: pill ? 28 : radius * 0.65
        }
        let inset: CGFloat = direction == .swissGrid ? 19 : (direction.isFrenchStickerbook ? 20 : (direction.collectionIndex == nil ? 26 : 22))
        return Self(
            radius: radius, heroRadius: radius,
            buttonRadius: buttonRadius, radiusField: buttonRadius,
            radiusSmall: max(4, radius * 0.45), radiusPill: direction.isFrenchStickerbook ? buttonRadius : (pill ? 28 : buttonRadius), buttonRadiusSmall: direction.collectionIndex == nil ? radius * 0.5 : buttonRadius,
            coverMin: min(2, radius), coverMax: direction.collectionIndex == nil ? 4 : min(8, radius * 0.5), coverWidthMultiplier: 0.04,
            inset: inset, insetCompact: min(inset, 20),
            cardInset: direction.collectionIndex == nil ? 22 : 16, sectionSpacing: direction.collectionIndex == nil ? 32 : 22, hairline: 0.5, rule: 0.75, ruleMedium: 1.5,
            ruleHeavy: direction.isManga ? 3.5 : (direction == .press ? 2.5 : 3),
            progressHeight: direction == .paperEdit ? 3 : (direction.isFrenchStickerbook ? 5 : 4),
            mastheadTracking: direction.collectionIndex == nil ? 1.6 : 1.35)
    }
}

enum Theme {
    private static var palette: ThemePalette { .palette(for: AppThemeDirection.current) }
    private static var metrics: ThemeMetrics { .metrics(for: AppThemeDirection.current) }
    static var bg: Color { palette.bg }
    static var surface: Color { palette.surface }
    static var surface2: Color { palette.surface2 }
    static var surfaceSunken: Color { palette.surfaceSunken }
    static var ink: Color { palette.ink }
    static var ink2: Color { palette.ink2 }
    static var ink3: Color { palette.ink3 }
    static var ink4: Color { palette.ink4 }
    static var line: Color { palette.line }
    static var controlTrack: Color { palette.controlTrack }
    static var lineField: Color { palette.lineField }
    static var accent: Color { palette.accent }
    static var accentSoft: Color { palette.accentSoft }
    static var clay: Color { palette.clay }
    static var onClay: Color { palette.onClay }
    static var danger: Color { palette.danger }
    static var dangerSoft: Color { palette.dangerSoft }

    static var clayDeep: Color { accent }
    static var claySoft: Color { accentSoft }
    static var focus: Color { clay }
    static var rulePaint: Color { ink }
    static var cardEdge: Color { line }
    static var onInk: Color { bg }
    static var onAccent: Color { bg }
    static var link: Color { accent }
    static var marker: Color { clay }
    static var onMarker: Color { onClay }
    static var readingHighlight: Color { accentSoft }
    /// 跟读（朗读高亮提示）颜色：始终取自当前主题主色，随主题自动切换。
    static var speechHighlight: UIColor {
        UIColor { traits in
            UIColor(palette.accent).resolvedColor(with: traits)
                .withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.5 : 0.32)
        }
    }
    /// 漫画主题的跟读附加装饰（动漫元素）：高亮底上再加一道主题色下划线；非漫画主题为 nil。
    static var speechHighlightUnderline: UIColor? {
        AppThemeDirection.current.isManga ? UIColor(palette.accent) : nil
    }
    static var hero: Color { surface }
    static var heroInk: Color { ink }
    static var forest: Color { accent }
    static var onForest: Color { onAccent }
    static var wash: Color { accentSoft }
    static var warm: Color { surface2 }
    static var onWarm: Color { ink2 }
    static var gold: Color { onWarm }
    static var goldSoft: Color { warm }
    static var jade: Color { accent }
    static var jadeSoft: Color { accentSoft }
    static var indigo: Color { accent }
    static var indigoSoft: Color { accentSoft }
    static var ochre: Color { gold }
    static var plum: Color { accent }
    static var amberOnDark: Color { clay }

    static var auroraGradient: LinearGradient { LinearGradient(colors: [accent, accent], startPoint: .top, endPoint: .bottom) }
    static var accentGradient: LinearGradient { auroraGradient }
    static var heroGradient: LinearGradient { LinearGradient(colors: [hero, hero], startPoint: .top, endPoint: .bottom) }
    static var heroButtonInk: Color { ink }

    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space5: CGFloat = 24
    static let space6: CGFloat = 32
    static let space7: CGFloat = 48
    static var inset: CGFloat { metrics.inset }
    static var insetCompact: CGFloat { metrics.insetCompact }
    static var cardInset: CGFloat { metrics.cardInset }
    static let rowMinHeight: CGFloat = 52
    static var sectionSpacing: CGFloat { metrics.sectionSpacing }
    static let pageWidth: CGFloat = 720
    static var radius: CGFloat { metrics.radius }
    static var heroRadius: CGFloat { metrics.heroRadius }
    static var buttonRadius: CGFloat { metrics.buttonRadius }
    static var radiusField: CGFloat { metrics.radiusField }
    static var radiusSmall: CGFloat { metrics.radiusSmall }
    static var radiusPill: CGFloat { metrics.radiusPill }
    static var buttonRadiusSmall: CGFloat { metrics.buttonRadiusSmall }
    static func coverRadius(_ width: CGFloat) -> CGFloat {
        let m = metrics
        return min(m.coverMax, max(m.coverMin, width * m.coverWidthMultiplier))
    }
    static let buttonHeight: CGFloat = 50
    static let iconButtonSize: CGFloat = 44
    static let hairline: CGFloat = 0.5
    static var progressHeight: CGFloat { metrics.progressHeight }
    static let sealDotSize: CGFloat = 6
    static var mastheadTracking: CGFloat { metrics.mastheadTracking }
    static let pressedOpacity: Double = 0.88
    static let disabledOpacity: Double = 0.4
    static var ruleHeavy: CGFloat { metrics.ruleHeavy }
    static let ruleMedium: CGFloat = 1.5
    static let rule: CGFloat = 0.75

    // MARK: - 动效

    static let pressSpring = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let pressAnimation = Animation.easeOut(duration: 0.2)
    static let smoothSpring = pressSpring

    // MARK: - 字体：界面使用系统字体；宋体用于书名、摘句与正文偏好

    static let serifName = "NotoSerifCJKsc-Regular"
    static func serif(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(serifName, size: size, relativeTo: style)
    }
    /// v29：宋体只有 Regular，取消合成字重；保留签名兼容调用点，与 serif 相同。
    static func serifSemibold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        serif(size, relativeTo: style)
    }
    /// v29：同 serifSemibold，不再合成粗体；层级靠字号、留白与发丝线建立。
    static func serifBold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        serif(size, relativeTo: style)
    }
    /// 界面字体：系统字体（真实字重、与 SF Symbols 基线对齐）。固定字号，不再随 relativeTo 缩放。
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    /// Font 不承载 tracking；配合 .mastheadStyle() 应用完整眉题样式。
    static var masthead: Font {
        switch direction {
        case .paperEdit, .distantPeaks, .swissGrid, .soundField, .parisLove, .leftBankCafe, .seineNight, .provenceHoliday:
            serif(12, relativeTo: .caption)
        case .mangaShonen, .mangaNoir, .mangaPop: .system(.caption, design: .monospaced).weight(.bold)
        case .mangaShojo: .system(.caption).weight(.heavy)
        default: serif(12, relativeTo: .caption)
        }
    }
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        switch direction {
        case .paperEdit, .distantPeaks, .swissGrid, .soundField, .parisLove, .leftBankCafe, .seineNight, .provenceHoliday:
            return serif(size, relativeTo: style)   // 浪漫主义：衬线大标题
        case .mangaShonen, .mangaNoir, .mangaPop:
            return .system(style).weight(.black)   // 漫画标题用最粗黑体
        case .mangaShojo:
            return .system(style).weight(.heavy)
        default:
            return serif(size, relativeTo: style)
        }
    }
    static var primaryFill: Color { clay }
    static var primaryForeground: Color { onClay }
    static var kicker: Font { masthead }
    static func headline(_ size: CGFloat) -> Font { display(size, relativeTo: .title) }

    // MARK: - 无图书籍的低饱和封面（真实书封始终优先）

    static func jacket(_ original: UIImage?, bookID: String) -> UIImage? {
        if let original { return original }
        guard direction.collectionIndex != nil else { return nil }
        switch bookID {
        case "sample-guxiang", "sample-chuntian", "sample-stray":
            return UIImage(named: "Cover-" + bookID)
        default: return nil
        }
    }

    static func coverColor(_ color: String) -> Color { Color(uiColor: coverUIColor(color)) }
    /// 无图书封随主题着色，保留同一本书的颜色分组。
    static func coverUIColor(_ color: String) -> UIColor {
        let tones: (red: UInt32, gold: UInt32, neutral: UInt32) = switch AppThemeDirection.current {
        case .terracotta: (0xDFA18B, 0xEBDCB8, 0xD8CCB6)
        case .moss: (0xBDD7CA, 0xDAE6BD, 0xB5CDC0)
        case .press: (0xA8AFBA, 0xCCCED1, 0xE7E8E6)
        case .night: (0xC59778, 0xF2B65E, 0x839EB5)
        case .paperEdit: (0xA9CCC0, 0xD6DAAA, 0xC0B2DC)
        case .distantPeaks: (0xE2A390, 0xE6BC88, 0xDDC9BD)
        case .soundField: (0xAA4B5A, 0xF0C987, 0x8A6370)
        case .swissGrid: (0x8CCBF2, 0xF4C83E, 0xC1D6E6)
        case .parisLove: (0xEF9B8C, 0xF2C14E, 0x8FB2EE)
        case .leftBankCafe: (0xF28C9A, 0xE8B04B, 0xDBC3A4)
        case .seineNight: (0xFF6B8B, 0xFFB86B, 0x6BC8FF)
        case .provenceHoliday: (0xF2908A, 0xF2C978, 0x9DB9F0)
        case .mangaShonen: (0xFF9447, 0xEDBC7B, 0xBFC3C6)
        case .mangaShojo: (0xCDA8FF, 0xF5D6A2, 0xADE8D6)
        case .mangaNoir: (0xFF4FA3, 0x3EF0DC, 0x546479)
        case .mangaPop: (0xFF8A75, 0xF5C542, 0xB7DBAA)
        }
        switch color {
        case "red", "vermilion": return UIColor(hex: tones.red)
        case "gold", "cream": return UIColor(hex: tones.gold)
        default: return UIColor(hex: tones.neutral)
        }
    }
    static func coverForeground(_ color: String) -> Color {
        let background = coverUIColor(color)
        let ink = UIColor(hex: 0x232340)
        if ink.contrastRatio(with: background) >= 4.5 {
            return Color(uiColor: ink)
        }
        return background.contrastRatio(with: .black) >= 4.5 ? .black : .white
    }

    /// 纯色色块（保留渐变签名，便于沿用调用处）。
    static func coverGradient(_ color: String) -> LinearGradient {
        LinearGradient(colors: [coverColor(color), coverColor(color)], startPoint: .top, endPoint: .bottom)
    }
    static func coverGradient(_ base: UIColor, depth: CGFloat = 1) -> LinearGradient {
        let c = Color(uiColor: base.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
        return LinearGradient(colors: [c, c], startPoint: .top, endPoint: .bottom)
    }

    // MARK: - 画布和控件边缘

    static var direction: AppThemeDirection { AppThemeDirection.current }

    static var pageBackground: Color { bg }

    static var chromeStrokeColor: Color { direction.isFrenchStickerbook ? ink : lineField }
    static var chromeStrokeWidth: CGFloat { direction.isFrenchStickerbook ? 1.2 : hairline }

}

// MARK: - 画布与内容表面

extension View {
    /// 完整眉题样式：字号与字距必须一起应用。
    func mastheadStyle(color: Color = Theme.ink3) -> some View {
        font(Theme.masthead).tracking(Theme.mastheadTracking).foregroundStyle(color)
    }
    /// 自定义系统字号也跟随 Dynamic Type；不要用固定字号再缩小文字来掩盖溢出。
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular, width: Font.Width = .standard, relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, width: width, style: style))
    }
    func respectReducedMotion() -> some View { modifier(ReducedMotionPolicy()) }
    func glassSurface(in shape: AnyShape, interactive: Bool = false) -> some View {
        modifier(GlassSkin(interactive: interactive, shape: shape))
    }

    @ViewBuilder func glassCard(cornerRadius: CGFloat = Theme.radius, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch Theme.direction {
        case .paperEdit, .distantPeaks, .soundField, .swissGrid:
            // 法式浪漫主义：鎏金双线画框——外发丝线 + 内主色细线。
            self.background(Theme.surface, in: shape)
                .overlay { shape.strokeBorder(Theme.lineField, lineWidth: Theme.hairline).allowsHitTesting(false) }
                .overlay {
                    shape.inset(by: 3)
                        .strokeBorder(Theme.accent.opacity(0.4), lineWidth: 0.5)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .overlay { CornerOrnaments(inset: 6, length: 16).allowsHitTesting(false) }
        case .parisLove, .leftBankCafe, .seineNight, .provenceHoliday:
            // 法式漫画贴纸：白色模切边、彩色错位底与一枚角标，不让阴影污染文字。
            self.background {
                ZStack {
                    shape.fill(Theme.direction.stickerSecondary.opacity(0.34)).offset(x: 4, y: 4)
                    ZStack(alignment: .bottomTrailing) {
                        shape.fill(Theme.surface)
                        MangaHalftoneCorner()
                    }
                    .clipShape(shape)
                }
                .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(Theme.ink, lineWidth: 1.4).allowsHitTesting(false) }
            .overlay(alignment: .topTrailing) {
                FrenchStickerGlyph(theme: Theme.direction, size: 22)
                    .rotationEffect(.degrees(7)).padding(7).allowsHitTesting(false)
            }
        case .mangaShonen, .mangaShojo, .mangaNoir, .mangaPop:
            // 漫画分格：粗墨线面板 + 错位实心墨影 + 右下角网点。
            // 错位实心影与网点角都放在背景层：不可对整个容器挂 .shadow(radius: 0)，
            // 否则 SwiftUI 会把硬影透传到每个子文字、图标、按钮和边框上导致重影模糊。
            self.background {
                ZStack {
                    shape.fill(Theme.ink.opacity(0.9)).offset(x: 4, y: 4)
                    ZStack(alignment: .bottomTrailing) {
                        shape.fill(Theme.surface)
                        MangaHalftoneCorner().allowsHitTesting(false)
                    }
                    .clipShape(shape)
                }
                .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(Theme.ink, lineWidth: Theme.ruleHeavy).allowsHitTesting(false) }
        default:
            self.overlay(alignment: .top) { InkRule(height: Theme.hairline) }
        }
    }

    /// 瑞士分栏：上方发丝线，内容直接落在纸面上。
    func columnRule(_ height: CGFloat = 1) -> some View {
        self.overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: height).accessibilityHidden(true) }
    }

    /// 默认纸面无柔影；保留调用点兼容。
    func softCardShadow() -> some View { modifier(SoftCardShadow()) }

    func floatingPanel(cornerRadius: CGFloat = Theme.radius) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if Theme.direction.isFrenchStickerbook {
            return AnyView(self.background {
                ZStack {
                    shape.fill(Theme.direction.stickerTertiary.opacity(0.65)).offset(x: 5, y: 5)
                    shape.fill(Theme.surface)
                }
                .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(Theme.ink, lineWidth: 1.5).allowsHitTesting(false) })
        }
        if Theme.direction.isManga {
            // 漫画浮层：粗墨线 + 错位实心影，影画在背景形状层避免子内容重影。
            return AnyView(self.background {
                ZStack {
                    shape.fill(Theme.ink.opacity(0.9)).offset(x: 5, y: 5)
                    shape.fill(Theme.surface)
                }
                .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(Theme.ink, lineWidth: Theme.ruleHeavy).allowsHitTesting(false) })
        }
        return AnyView(self.background {
            ThemeSurface(shape: AnyShape(shape))
                .modifier(FloatingPanelShadow())
                .allowsHitTesting(false)
        }
        .overlay { shape.strokeBorder(Theme.cardEdge, lineWidth: Theme.rule).allowsHitTesting(false) })
    }

    func glassSurface(in shape: Capsule, interactive: Bool = false) -> some View {
        glassSurface(in: AnyShape(shape), interactive: interactive)
    }
    func glassSurface(in shape: RoundedRectangle, interactive: Bool = false) -> some View {
        glassSurface(in: AnyShape(shape), interactive: interactive)
    }
    func glassSurface(in shape: Rectangle, interactive: Bool = false) -> some View {
        glassSurface(in: AnyShape(shape), interactive: interactive)
    }
    func glassSurface(in shape: Circle, interactive: Bool = false) -> some View {
        glassSurface(in: AnyShape(shape), interactive: interactive)
    }

    /// v29 书房：已删除两层亚像素叠印的假粗体（糊字、读屏重复朗读）。保留为空操作，兼容既有调用点。
    func serifEmbolden(_ size: CGFloat) -> some View { self }
    /// 系统字体已有真实字重，特粗档不再叠印加粗，保持大标题干净。
    func serifHeavy(_ size: CGFloat) -> some View { self }

    func paperBackground() -> some View {
        self.background {
            Theme.pageBackground.ignoresSafeArea()
            // 法式贴纸有独立的多色底纹；既有精品仍保留花饰与卷草。
            if Theme.direction.isFrenchStickerbook {
                FrenchStickerbookBackdrop()
            } else if Theme.direction.collectionIndex != nil {
                RomanticBackdrop()
            }
            // 漫画主题：整页铺极淡网点，右上角一枚巨型拟声词水印，漫画随处可见。
            if Theme.direction.isManga {
                MangaHalftoneField()
                MangaBackdropSfx()
            }
        }
    }

    /// 跟读：淡陶土底与陶土竖条共同标记当前句，不只依赖颜色。
    func markerHighlight() -> some View {
        self
            .foregroundStyle(Theme.ink)
            .padding(.leading, 20).padding(.trailing, 16)
            .padding(.vertical, 16)
            .background(Theme.readingHighlight)
            .overlay(alignment: .leading) {
                Rectangle().fill(Theme.clay)
                    .frame(width: 4)
                    .accessibilityHidden(true)
            }
    }
}

private struct ScaledSystemFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let width: Font.Width
    init(size: CGFloat, weight: Font.Weight, width: Font.Width, style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight; self.width = width
    }
    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight).width(width)) }
}
private struct ReducedMotionPolicy: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.transaction { if reduceMotion { $0.animation = nil; $0.disablesAnimations = true } }
    }
}

// MARK: - 本地化

/// 运行时文字的本地化查找：组件收到的是普通字符串（标题、说明、提示、错误），
/// 用它在 Localizable.xcstrings 里查译文；找不到时原样返回中文。
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

extension Locale {
    /// 与界面语言一致的区域格式（日期、星期），而不是固定的 zh_CN。
    static var app: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "zh-Hans") }
}

// MARK: - Color 扩展

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255)/255, green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255, opacity: 1)
    }
    static func dynamicLight(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            let color = UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
                return color
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
    }
    var relativeLuminance: Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func linear(_ v: CGFloat) -> Double { v <= 0.04045 ? Double(v / 12.92) : pow(Double((v + 0.055) / 1.055), 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    func contrastRatio(with other: UIColor) -> Double {
        let a = relativeLuminance, b = other.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    /// 自带封面图的平均色不可预测，详情页白字的底色必须保证对比度。
    var backgroundForWhiteText: UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        var result = UIColor(red: r, green: g, blue: b, alpha: 1)
        while result.contrastRatio(with: .white) < 4.5 {
            r *= 0.9; g *= 0.9; b *= 0.9
            result = UIColor(red: r, green: g, blue: b, alpha: 1)
        }
        return result
    }
    /// HSB 微调：封面平均色 → 更饱和的渐变两端。
    func adjusted(brightness: CGFloat, saturation: CGFloat) -> UIColor {
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alpha: CGFloat = 0
        guard getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha) else { return self }
        return UIColor(hue: hue, saturation: min(1, max(0.08, sat * saturation)), brightness: min(1, max(0, bri + brightness)), alpha: alpha)
    }
}

extension UIImage {
    private static let averageColorContext = CIContext(options: [.workingColorSpace: kCFNull as Any])

    /// 自带封面图的平均色：让渐变底与真实封面同色系。
    var averageColor: UIColor? {
        guard let input = CIImage(image: self) else { return nil }
        let extent = CIVector(x: input.extent.minX, y: input.extent.minY, z: input.extent.width, w: input.extent.height)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: input, kCIInputExtentKey: extent]),
              let output = filter.outputImage else { return nil }
        var rgba = [UInt8](repeating: 0, count: 4)
        Self.averageColorContext.render(output, toBitmap: &rgba, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return UIColor(red: CGFloat(rgba[0]) / 255, green: CGFloat(rgba[1]) / 255, blue: CGFloat(rgba[2]) / 255, alpha: 1)
    }
}

// MARK: - 图标（SF Symbol 命名集中）

/// 全 App 同一功能只用一个 SF Symbol，界面里不直接写符号名。
/// 状态型图标反映「当前状态」（如书签已加、书籍已隐藏、应用锁已开）；
/// 动作触发型图标反映「点击后执行的动作」（如日夜切换、播放/暂停、试听/停止）。
enum Icon {
    // 功能入口与方向性操作在书房、正文和听书中使用相同的图标。
    static let preferences    = "gearshape"
    static let addBook        = "book.closed"
    static let importSingle   = "doc.badge.plus"
    static let importMultiple = "plus.square.on.square"
    static let labeledContents = "list.bullet.rectangle"
    static let excerpt        = "note.text"
    static let previousLine   = "arrow.left.to.line"
    static let nextLine       = "arrow.right.to.line"
    // 页签与导航
    static let today          = "sun.max"
    static let now            = "house"
    static let organize       = "checklist"
    static let shelf          = "books.vertical"
    static let discover       = "arrow.down.to.line"
    static let stats          = "chart.bar.xaxis"
    static let settings       = "slider.horizontal.3"
    static let profile        = "person.crop.circle"
    static let back           = "chevron.left"
    static let close          = "xmark"
    static let collapse       = "chevron.down"
    static let expandUp       = "chevron.up"
    static let disclosure     = "chevron.right"
    static let more           = "ellipsis"
    static let moreCircle     = "ellipsis.circle"
    static let openExternal   = "arrow.up.right"
    static let jumpHere       = "arrow.turn.down.right"

    // 阅读与排版
    static let read           = "book"
    static let emptyBook      = "book.closed"
    static let comics         = "photo.stack"
    static let contents       = "list.bullet"
    static let typography     = "textformat.size"
    static let moreTypography = "slider.horizontal.3"
    static let fonts          = "character"
    static let addFont        = "plus.circle.fill"
    static let original       = "photo.on.rectangle"
    static let illustration   = "photo"
    static let readingDirection = "book.pages"
    static let nextDirection  = "arrow.right"
    static let prevDirection  = "arrow.left"
    static let downDirection  = "arrow.down"
    static func bookmark(_ marked: Bool) -> String { marked ? "bookmark.fill" : "bookmark" }
    static let removeBookmark = "bookmark.slash"
    static func dayNight(isDark: Bool) -> String { isDark ? "sun.max" : "moon" }
    static let nightBadge     = "moon.fill"
    static let appearance     = "circle.lefthalf.filled"
    static let parisLove      = "heart.fill"
    static let cafe           = "cup.and.saucer.fill"
    static let starryNight    = "moon.stars.fill"
    static let lavender       = "leaf.fill"
    static let sparkle        = "sparkles"
    static let help           = "questionmark.circle"
    static let autoTurn       = "timer"

    // 标注与笔记
    static let highlight      = "highlighter"
    static let underlineStyle = "underline"
    static let wavyStyle      = "scribble"
    static let note           = "square.and.pencil"
    static let noteStat       = "pencil.line"
    static let edit           = "pencil"
    static let copy           = "doc.on.doc"
    static let quote          = "quote.opening"
    static let extendRange    = "arrow.left.and.right"
    static let extendBack     = "chevron.left.to.line"
    static let extendForward  = "chevron.right.to.line"

    // 听书与音频
    static let listen         = "headphones"
    static let listening      = "waveform"
    static let voice          = "waveform"
    static let speaker        = "speaker.wave.2"
    static let sleepTimer     = "timer"
    static let rate           = "gauge.with.dots.needle.50percent"
    static func playback(_ playing: Bool) -> String { playing ? "pause.fill" : "play.fill" }
    static func previewPlayback(_ previewing: Bool) -> String { previewing ? "stop.fill" : "play.fill" }
    static let stopListening  = "stop.circle"
    static let previousSentence = "backward.fill"
    static let nextSentence   = "forward.fill"
    static let previousChapter = "backward.end.fill"
    static let nextChapter    = "forward.end.fill"
    static let airplay        = "airplayaudio"

    // 书架、文件与书源
    static let search         = "magnifyingglass"
    static let clearText      = "xmark.circle.fill"
    static let add            = "plus"
    static let importFile     = "doc.badge.plus"
    static let downloadFile   = "arrow.down.to.line"
    static let share          = "square.and.arrow.up"
    static let folder         = "folder"
    static let folderFill     = "folder.fill"
    static let folderAdd      = "folder.badge.plus"
    static let folderRemove   = "folder.badge.minus"
    static let unfiled        = "tray"
    static let document       = "doc"
    static let wifi           = "wifi"
    static let server         = "externaldrive"
    static let catalog        = "books.vertical"
    static let grid           = "square.grid.2x2"
    static let list           = "list.bullet"
    static let filter         = "line.3.horizontal.decrease"
    static let sort           = "arrow.up.arrow.down"
    static let sortRecent     = "clock"
    static let sortTitle      = "textformat"
    static let sortAuthor     = "person"
    static let sortAdded      = "calendar"

    // 隐私与安全
    static func lock(_ locked: Bool = false) -> String { locked ? "lock.fill" : "lock" }
    static let hiddenBadge    = "eye.slash.fill"
    static func hiddenBook(_ hidden: Bool) -> String { hidden ? "eye.slash" : "eye" }
    static func visibilityAction(currentlyVisible: Bool) -> String { currentlyVisible ? "eye.slash" : "eye" }

    // 云端、同步与状态
    static let cloud          = "icloud"
    static let cloudSynced    = "checkmark.icloud"
    static let cloudDisconnected = "icloud.slash"
    static let cloudError     = "exclamationmark.icloud"
    static let syncPaused     = "pause.circle"
    static let refresh        = "arrow.clockwise"
    static let repair         = "wand.and.stars"
    static let delete         = "trash"
    static let checkmark      = "checkmark"
    static let markRead       = "checkmark.circle"
    static let markUnread     = "circle"
    static let stepInProgress = "circle.dotted.circle"
    static let stepFailed     = "exclamationmark.circle.fill"
    static let transferFailed = "exclamationmark.triangle.fill"
    static let transferCancelled = "xmark.circle"
    static func selection(_ selected: Bool) -> String { selected ? "checkmark.circle.fill" : "circle" }
    static let warning        = "exclamationmark.circle"
    static let info           = "info.circle"
    static let duration       = "clock"

    // 关于与说明
    static let version        = "info.circle"
    static let license        = "doc.text"
    static let privacy        = "hand.raised"
}

struct SoftCardShadow: ViewModifier {
    func body(content: Content) -> some View {
        switch Theme.direction {
        case .distantPeaks:
            content.shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 5)
        default:
            content
        }
    }
}

private struct FloatingPanelShadow: ViewModifier {
    func body(content: Content) -> some View {
        switch Theme.direction {
        case .soundField:
            content.shadow(color: Color.black.opacity(0.34), radius: 18, x: 0, y: 8)
        case .seineNight:
            content.shadow(color: Theme.direction.stickerTertiary.opacity(0.16), radius: 18, x: 0, y: 8)
        case .distantPeaks:
            content.shadow(color: Theme.ink.opacity(0.10), radius: 16, x: 0, y: 6)
        default:
            content.shadow(color: Theme.ink.opacity(0.06), radius: 8, x: 0, y: 3)
        }
    }
}

// MARK: - 状态标签组件

struct SealBadge: View {
    let text: String
    var color: Color = Theme.accent
    var background: Color? = nil
    var filled: Bool = false
    var body: some View {
        HStack(spacing: Theme.space1) {
            if filled { Image(systemName: Icon.checkmark).accessibilityHidden(true) }
            Text(L(text))
        }
        .font(Theme.sans(11, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, Theme.space2)
        .padding(.vertical, Theme.space1)
        .background(background ?? Theme.accentSoft, in: RoundedRectangle(cornerRadius: Theme.radiusPill, style: .continuous))
    }
}

// MARK: - 按钮（clay 实底主块 + onClay 高对比字；红框直角粗框、雾紫胶囊）

/// 主按钮采用与界面外观对应的高对比实底。
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = Theme.buttonHeight
    var fill: Color = Theme.primaryFill
    var foreground: Color = Theme.primaryForeground
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
        configuration.label
            .font(Theme.direction.collectionIndex == nil ? Theme.sans(15, weight: .semibold) : .subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(foreground)
            .background {
                if Theme.direction.isFrenchStickerbook && fill == Theme.primaryFill {
                    ZStack {
                        shape.fill(Theme.ink).offset(x: 2, y: 2)
                        shape.fill(fill)
                    }
                } else if Theme.direction.collectionIndex != nil && fill == Theme.primaryFill {
                    // 精品主题主按钮：主色渐变 + 内缘金线，更有仪式感。
                    LinearGradient(colors: [fill, fill.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                        .clipShape(shape)
                } else {
                    shape.fill(fill)
                }
            }
            .overlay {
                if Theme.direction.isFrenchStickerbook {
                    shape.strokeBorder(Theme.ink, lineWidth: 1.2)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if Theme.direction == .distantPeaks {
                    shape.strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                if Theme.direction.collectionIndex != nil {
                    // 精品主题主按钮内缘一道金线，呼应鎏金画框。
                    shape.inset(by: 2)
                        .strokeBorder(foreground.opacity(0.45), lineWidth: 0.75)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = Theme.buttonHeight
    var emphasized = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
        let baseFill: Color = Theme.surface
        configuration.label
            .font(Theme.direction.collectionIndex == nil ? Theme.sans(15, weight: .medium) : .subheadline.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(emphasized ? Theme.accent : Theme.ink)
            .background(emphasized ? Theme.accentSoft : baseFill, in: shape)
            .overlay {
                shape.strokeBorder(Theme.direction.isFrenchStickerbook ? Theme.ink : (emphasized ? Theme.clay : Theme.lineField),
                                   lineWidth: Theme.direction.isFrenchStickerbook ? 1.2 : Theme.rule)
            }
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

struct GlassSkin: ViewModifier {
    var interactive = false
    var shape: AnyShape = AnyShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    func body(content: Content) -> some View {
        content.background { ThemeSurface(shape: shape) }
    }
}

private struct ThemeSurface: View {
    let shape: AnyShape
    var body: some View { shape.fill(Theme.surface) }
}

/// 筛选签：选中态 clay 实底 + onClay 字，勾号提供形状状态通道。
struct ChipPillStyle: ButtonStyle {
    var selected: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusPill, style: .continuous)
        HStack(spacing: Theme.space1) {
            if selected { Image(systemName: Icon.checkmark).font(.system(size: 12, weight: .bold)).accessibilityHidden(true) }
            configuration.label
        }
        .font(Theme.direction.collectionIndex == nil ? Theme.sans(14, weight: selected ? .semibold : .regular)
              : .subheadline.weight(selected ? .semibold : .regular))
        .foregroundStyle(selected ? Theme.onClay : Theme.ink)
        .padding(.horizontal, Theme.space3)
        .frame(minHeight: Theme.iconButtonSize)
        .background(selected ? Theme.clay : Theme.surface, in: shape)
        .overlay { shape.strokeBorder(selected ? Theme.accent : Theme.line, lineWidth: Theme.rule) }
        .contentShape(shape)
        .modifier(PressFeedback(pressed: configuration.isPressed))
        .opacity(isEnabled ? 1 : Theme.disabledOpacity)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 无底无描边图标按钮，命中区至少 44pt。
struct CircleIconButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = Theme.iconButtonSize
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ThemeIcon(symbol: systemName, size: 20)
                .frame(width: size, height: size)
                .foregroundStyle(Theme.ink2)
                .frame(minWidth: Theme.iconButtonSize, minHeight: Theme.iconButtonSize)
                .contentShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(PressButtonStyle(scale: 0.92))
        .accessibilityLabel(label)
    }
}

/// 听书按钮内容：正在听这本书时换成跳动的声波和「正在听」，点了打开播放器而不是重新开始。
struct ListenLabel: View {
    let bookID: String
    @ObservedObject var player: SpeechPlayer
    var title = true
    private var on: Bool { player.book?.id == bookID && player.playing }
    var body: some View {
        HStack(spacing: Theme.space2) {
            Image(systemName: on ? Icon.listening : Icon.playback(false))
            if title { Text(on ? "正在听" : "听书") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(on ? "打开播放器" : "开始听书")
    }
}

/// scale 参数仅保留源码兼容；v31 按压只改变透明度。
struct PressButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressFeedback(pressed: configuration.isPressed))
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

private struct PressFeedback: ViewModifier {
    let pressed: Bool
    func body(content: Content) -> some View {
        content.opacity(pressed ? Theme.pressedOpacity : 1)
            .animation(Theme.pressAnimation, value: pressed)
            .respectReducedMotion()
    }
}

/// 触感反馈集中入口
enum Haptics {
    static func soft() {
        guard GeneralSettings.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.62)
    }
    static func light() {
        guard GeneralSettings.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.78)
    }
    static func selection() {
        guard GeneralSettings.hapticsEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

// MARK: - 卡片、线与区块标题

/// 内容容器：白页无卡细线 / 深蓝实底面板 / 红框直角粗框硬影 / 雾紫半透浮层；内边距随方向。
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.cardInset
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard().softCardShadow()
    }
}

/// 设置项图标：墨色线性图标，陶土留给编号与眉题。
struct SettingsIcon: View {
    let systemName: String
    let color: Color
    var body: some View {
        ThemeIcon(symbol: systemName, size: 22, weight: .medium)
            .foregroundStyle(color)
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }
}

/// 设置行：单色图标 + 标题 + 可选副标题 / 值
struct SettingsRow: View {
    var icon: String? = nil
    var color: Color = Theme.ink
    let title: String
    var value: String? = nil
    var subtitle: String? = nil
    var destructive = false
    var body: some View {
        HStack(spacing: Theme.space3) {
            if let icon {
                SettingsIcon(systemName: icon, color: destructive ? Theme.danger : color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L(title)).font(.subheadline.weight(.medium)).foregroundStyle(destructive ? Theme.danger : Theme.ink)
                if let subtitle { Text(L(subtitle)).font(.subheadline).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: Theme.space2)
            if let value { Text(L(value)).font(.subheadline).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(minHeight: Theme.rowMinHeight)
        .contentShape(Rectangle())
    }
}

/// 行间发丝线
struct RowDivider: View {
    var inset: CGFloat = 0
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: Theme.hairline).padding(.leading, inset)
    }
}

struct InkRule: View {
    var height: CGFloat = Theme.rule
    var color: Color = Theme.line
    var body: some View {
        Rectangle().fill(color).frame(height: height)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// 栏目标题：方向签名（细线 / 刻度 / 红杠 / 浮层）+ 标题字 + 可选编号与徽章。
struct SectionTitle: View {
    let text: String
    var badge: String? = nil
    var number: String? = nil
    var rule = true
    init(text: String, badge: String? = nil, number: String? = nil, rule: Bool = true) {
        self.text = text; self.badge = badge; self.number = number; self.rule = rule
    }
    init(title: String, badge: String? = nil, number: String? = nil, rule: Bool = true) {
        self.text = title; self.badge = badge; self.number = number; self.rule = rule
    }
    var body: some View {
        ThemeSignature(rule: rule) { heading }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
    }
    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.space2) {
            if let number {
                Text(number).mastheadStyle(color: Theme.accent)
            }
            Text(L(text)).font(Theme.headline(20)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let badge { SealBadge(text: badge) }
            Spacer(minLength: 0)
        }
    }
}

/// 标题内容与操作保持一致，只改变排版；装饰不参与朗读及命中测试。
struct ThemeSignature<Content: View>: View {
    var rule = true
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            content
            if rule {
                switch Theme.direction {
                case .paperEdit, .distantPeaks, .soundField, .swissGrid:
                    // 栏目标题下：居中花饰分隔线，浪漫主义落款。
                    FleuronDivider()
                case .parisLove, .leftBankCafe, .seineNight, .provenceHoliday:
                    HStack(spacing: Theme.space2) {
                        FrenchStickerGlyph(theme: Theme.direction, size: 16)
                        MangaSpeedTicks()
                        InkRule(height: 1.5, color: Theme.accent)
                        Text(Theme.direction.motto)
                            .font(.caption.italic()).foregroundStyle(Theme.accent)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityHidden(true)
                case .mangaShonen, .mangaShojo, .mangaNoir, .mangaPop:
                    // 漫画栏目标题下加一条粗墨线 + 速度线簇。
                    HStack(spacing: Theme.space2) {
                        MangaSpeedTicks()
                        InkRule(height: Theme.ruleHeavy, color: Theme.ink)
                    }.accessibilityHidden(true)
                default:
                    InkRule(height: Theme.hairline, color: Theme.lineField)
                }
            }
        }.padding(.vertical, Theme.space2)
    }
}

/// 放映厅场次标题。
struct PageMasthead: View {
    let title: String
    var subtitle: String? = nil
    var rule = true
    /// 报头左右眉题，如 `TINGYE / LIBRARY` / `8 BOOKS`。
    var kicker: String? = nil
    var issue: String? = nil
    var titleSize: CGFloat = 34
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        ThemeSignature(rule: rule) { heading }
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            if kicker != nil || issue != nil || actionTitle != nil {
                HStack {
                    if let kicker {
                        HStack(spacing: 6) {
                            if Theme.direction.collectionIndex != nil {
                                Rectangle().fill(Theme.accent.opacity(0.6)).frame(width: 22, height: 0.5).accessibilityHidden(true)
                            }
                            ThemeBrandEmblem(theme: Theme.direction, size: 9)
                            Text(L(kicker).localUppercased).foregroundStyle(Theme.accent)
                            if Theme.direction.collectionIndex != nil {
                                Rectangle().fill(Theme.accent.opacity(0.6)).frame(width: 22, height: 0.5).accessibilityHidden(true)
                            }
                        }
                    }
                    Spacer()
                    if let issue { Text(L(issue).localUppercased).foregroundStyle(Theme.ink2) }
                    if let actionTitle, let action { TextButton(actionTitle, action: action) }
                }
                .mastheadStyle()
            }
            Text(L(title))
                .font(Theme.headline(titleSize))
                .lineSpacing(titleSize * 0.16)
                .minimumScaleFactor(min(1, 24 / titleSize))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: Theme.iconButtonSize, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let subtitle, !subtitle.isEmpty {
                Text(L(subtitle))
                    .font(Theme.sans(13))
                    .foregroundStyle(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ProgressBar: View {
    var value: Double
    var track: Color = Theme.surface2
    var tint: Color = Theme.accent
    var height: CGFloat = Theme.progressHeight
    var body: some View {
        let corner = height / 2
        GeometryReader { geo in
            let clamped = value.isFinite ? max(0, min(1, value)) : 0
            let filled = clamped * geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: corner).fill(track)
                RoundedRectangle(cornerRadius: corner).fill(tint).frame(width: filled)
                if Theme.direction.isFrenchStickerbook && filled > 0 {
                    FrenchStickerGlyph(theme: Theme.direction, size: height + 8)
                        .position(x: min(filled, geo.size.width - (height + 8) / 2), y: height / 2)
                } else if Theme.direction.collectionIndex != nil && filled > 0 {
                    // 既有精品主题：进度末端一枚菱形金珠。
                    Rectangle()
                        .fill(tint)
                        .frame(width: height + 3, height: height + 3)
                        .rotationEffect(.degrees(45))
                        .position(x: min(filled, geo.size.width - (height + 3) / 2), y: height / 2)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("进度")
        .accessibilityValue("\(Int(((value.isFinite ? max(0, min(1, value)) : 0) * 100).rounded()))%")
    }

}

// MARK: - 书籍封面

/// 真实书封完整显示；占位封使用暖中性纸面与宋体 Regular。
struct BookCoverView: View {
    let title: String
    var color = "ink"
    var author = ""
    var image: UIImage? = nil
    var width: CGFloat = 98
    /// 书架网格中的 mono 序号（01、02…），nil 不显示。
    var index: Int? = nil
    init(title: String, color: String = "ink", author: String = "", data: Data? = nil, image: UIImage? = nil, width: CGFloat = 98, index: Int? = nil) {
        self.title = title; self.color = color; self.author = author; self.width = width
        self.image = image ?? data.flatMap(UIImage.init(data:))
        self.index = index
    }
    var body: some View {
        let fg = Theme.coverForeground(color)
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().background(Theme.surface2)
                    .transition(.opacity)
            } else if width < 52 {
                tinyPlaceholder(fg)
            } else {
                switch Theme.direction {
                case .paperEdit: collagePlaceholder(fg)
                case .distantPeaks: blockPlaceholder(fg)
                case .swissGrid: indexPlaceholder(fg)
                case .soundField: wavePlaceholder
                case .parisLove, .leftBankCafe, .seineNight, .provenceHoliday: frenchStickerPlaceholder(fg)
                case .mangaShonen, .mangaShojo, .mangaNoir, .mangaPop: mangaPlaceholder(fg)
                default: slipPlaceholder(fg)
                }
            }
        }
        .animation(Theme.pressAnimation, value: image != nil)
        .respectReducedMotion()
        // 封面是固定比例的书籍图像；可缩放的完整书名由外部标题及无障碍标签提供。
        .dynamicTypeSize(.medium)
        .frame(width: width, height: width / 0.75)
        .overlay(alignment: .leading) {
            if width >= 44 {
                LinearGradient(colors: [Color.black.opacity(0.14), Color.white.opacity(0.16), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: max(3, width * 0.06))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.coverRadius(width), style: .continuous))
        .overlay {
            let cr = Theme.coverRadius(width)
            ZStack {
                RoundedRectangle(cornerRadius: cr, style: .continuous)
                    .strokeBorder((Theme.direction.isManga || Theme.direction.isFrenchStickerbook) ? Theme.ink : Theme.lineField,
                                  lineWidth: Theme.direction.isManga ? Theme.ruleHeavy : (Theme.direction.isFrenchStickerbook ? 1.2 : 0.5))
                if Theme.direction.collectionIndex != nil {
                    // 精品主题：占位封面内嵌一道金线，像精装封面的烫金框。
                    RoundedRectangle(cornerRadius: max(0, cr - 3), style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.55), lineWidth: 0.75)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        // 漫画主题：书封是一格分镜，错位实心墨影画在背景形状层，避免 .shadow(radius: 0) 透传到封面标题与边框产生重影。
        .background {
            if Theme.direction.isFrenchStickerbook {
                let coverShape = RoundedRectangle(cornerRadius: Theme.coverRadius(width), style: .continuous)
                coverShape.fill(Theme.direction.stickerTertiary.opacity(0.7)).offset(x: 3, y: 3)
                    .allowsHitTesting(false).accessibilityHidden(true)
            } else if Theme.direction.isManga {
                let coverShape = RoundedRectangle(cornerRadius: Theme.coverRadius(width), style: .continuous)
                ZStack {
                    coverShape.fill(Theme.ink.opacity(0.9)).offset(x: 3, y: 3)
                    coverShape.fill(Theme.surface2)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("《\(title)》封面")
    }

    /// 法式贴纸占位封面：真书封仍在上方提前返回；这里只装饰没有封面的书。
    private func frenchStickerPlaceholder(_ fg: Color) -> some View {
        let theme = Theme.direction
        return ZStack(alignment: .topLeading) {
            Theme.coverColor(color)
            theme.stickerSky.opacity(0.48)
                .clipShape(RoundedRectangle(cornerRadius: max(3, width * 0.08)))
                .frame(width: width * 0.72, height: width * 0.35)
                .rotationEffect(.degrees(-5))
                .offset(x: width * 0.2, y: width * 0.1)
            VStack(alignment: .leading, spacing: max(3, width * 0.04)) {
                HStack {
                    FrenchStickerGlyph(theme: theme, size: max(16, width * 0.2))
                    Spacer()
                    Text("ÉDITION")
                        .font(.system(size: max(6, width * 0.06), weight: .bold, design: .monospaced))
                        .foregroundStyle(fg)
                        .padding(3)
                        .background(theme.stickerTertiary, in: RoundedRectangle(cornerRadius: 3))
                        .rotationEffect(.degrees(6))
                }
                Spacer(minLength: 0)
                Text(L(title))
                    .font(Theme.serif(min(22, max(11, width * 0.14))))
                    .foregroundStyle(fg).lineLimit(3).minimumScaleFactor(0.7)
                if width >= 72 && !author.isEmpty {
                    Text(author).font(.system(size: max(8, width * 0.07)))
                        .foregroundStyle(fg).lineLimit(1)
                }
                Text(theme.motto).font(.system(size: max(7, width * 0.065), weight: .semibold, design: .rounded))
                    .foregroundStyle(fg).lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(width * 0.08)
            MangaHalftoneCorner()
        }
        .frame(width: width, height: width / 0.75)
    }

    /// 漫画占位封面：主题色底 + 网点角 + 拟声词小泡 + 黑体书名，像一格迷你漫画。
    private func mangaPlaceholder(_ fg: Color) -> some View {
        ZStack(alignment: .topTrailing) {
            Theme.coverColor(color)
            VStack(alignment: .leading, spacing: 4) {
                MangaSpeechBubble(text: Theme.direction.sfxWord.isEmpty ? "!" : Theme.direction.sfxWord, filled: true)
                    .scaleEffect(max(0.6, width / 150))
                Text(L(title))
                    .font(.system(size: max(9, width * 0.13), weight: .black, design: .rounded))
                    .foregroundStyle(fg)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, width * 0.08).padding(.vertical, width * 0.1)
            .frame(width: width, height: width / 0.75, alignment: .topLeading)
            MangaHalftoneCorner()
        }
    }

    private func tinyPlaceholder(_ fg: Color) -> some View {
        ZStack(alignment: .leading) {
            Theme.coverColor(color)
            Text(L(title))
                .font(Theme.serifBold(max(8, width * 0.17))).serifEmbolden(max(8, width * 0.17))
                .foregroundStyle(fg)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
                .frame(width: width, height: width / 0.75, alignment: .center)
        }
    }
    private func collagePlaceholder(_ fg: Color) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color(hex: 0xF6EEE0)
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0xEAD9A4))
                .frame(width: width * 0.42, height: width * 0.28)
                .rotationEffect(.degrees(-8))
                .offset(x: width * 0.46, y: -width * 0.55)
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xE9A3AE))
                .frame(width: width * 0.7, height: width * 0.18)
                .offset(x: width * 0.08, y: -width * 0.22)
            VStack(alignment: .leading, spacing: 4) {
                Text(L(title)).font(Theme.serif(min(22, max(11, width * 0.14)))).foregroundStyle(fg)
                    .lineLimit(3).minimumScaleFactor(0.7)
                if !author.isEmpty { Text(author).font(.system(size: max(8, width * 0.07))).foregroundStyle(fg.opacity(0.75)).lineLimit(1) }
            }
            .padding(width * 0.08)
        }
        .accessibilityHidden(true)
    }

    private func blockPlaceholder(_ fg: Color) -> some View {
        let blocks: [UInt32] = [0xF0E6C4, 0xEAD9B8, 0xF2E3C9, 0xEADFC2, 0xE5D9C5]
        let fill = blocks[abs(title.hashValue) % blocks.count]
        return ZStack(alignment: .topLeading) {
            Color(hex: fill)
            Rectangle().fill(Color(hex: 0x7A5510)).frame(height: max(4, width * 0.06))
            VStack(alignment: .leading, spacing: 6) {
                Spacer()
                Text(L(title)).font(.system(size: min(20, max(11, width * 0.13)), weight: .bold)).foregroundStyle(fg)
                    .lineLimit(3).minimumScaleFactor(0.7)
            }
            .padding(width * 0.08)
        }
    }

    private func indexPlaceholder(_ fg: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Color(hex: 0x1D4FA3)).frame(height: max(6, width * 0.08))
            VStack(alignment: .leading, spacing: 6) {
                Text(L(title)).font(.system(size: min(18, max(11, width * 0.12)), weight: .light)).foregroundStyle(fg)
                    .lineLimit(3).minimumScaleFactor(0.7)
                ForEach(0..<3, id: \.self) { _ in
                    Rectangle().fill(Color(hex: 0xD5DEE8)).frame(height: 1)
                }
            }
            .padding(width * 0.08)
            Spacer(minLength: 0)
        }
        .background(Color(hex: 0xF5F8FC))
    }

    private var wavePlaceholder: some View {
        ZStack {
            Color(hex: 0x131022)
            HStack(alignment: .center, spacing: max(2, width * 0.03)) {
                ForEach(0..<7, id: \.self) { index in
                    Capsule().fill(Color(hex: 0xEFC96E))
                        .frame(width: max(3, width * 0.045), height: width * [0.22, 0.48, 0.32, 0.62, 0.28, 0.5, 0.18][index])
                }
            }
            VStack {
                Spacer()
                Text(L(title)).font(.system(size: min(14, max(9, width * 0.1)), weight: .semibold))
                    .foregroundStyle(Color.white).lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.horizontal, 6).padding(.bottom, 8)
            }
        }
    }

    private func slipPlaceholder(_ fg: Color) -> some View {
        let titleSize = min(24, max(11, width * 0.14))
        return ZStack(alignment: .leading) {
            Theme.coverGradient(color)
            VStack(spacing: 0) {
                Spacer()
                Rectangle().fill(fg.opacity(0.55))
                    .frame(height: Theme.hairline)
                    .padding(.horizontal, width * 0.08)
                    .padding(.bottom, width * 0.36)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(L(title))
                    .font(Theme.serifBold(titleSize)).foregroundStyle(fg).serifEmbolden(titleSize)
                    .lineLimit(width < 72 ? 2 : 3).minimumScaleFactor(0.72).multilineTextAlignment(.leading)
                if width >= 72 && !author.isEmpty {
                    Text(author).font(.system(size: max(8, width * 0.075)))
                        .foregroundStyle(fg).lineLimit(1)
                        .padding(.top, max(3, width * 0.04))
                }
            }
            .padding(.horizontal, max(5, width * 0.08))
            .frame(width: width, height: width / 0.75 * 0.68, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            if let index {
                Text(String(format: "%02d", index))
                    .font(Theme.sans(max(8, width * 0.075), weight: .semibold)).monospacedDigit()
                    .foregroundStyle(fg)
                    .padding(.leading, width * 0.08)
                    .frame(height: width / 0.75 * 0.32)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(width: width, height: width / 0.75)
    }
}

struct FlexibleCover: View {
    let title: String
    var color = "ink"
    var author = ""
    var image: UIImage?
    var index: Int? = nil
    var body: some View {
        Color.clear.aspectRatio(0.75, contentMode: .fit).overlay {
            GeometryReader { geo in BookCoverView(title: title, color: color, author: author, image: image, width: geo.size.width, index: index) }
        }
    }
}

/// 封面色块底：自带封面图时取平均色，否则用封面色板。用于详情与播放器的整块色头。
struct CoverBackdrop: View {
    let color: String
    var image: UIImage?
    var depth: CGFloat = 1
    @State private var average: UIColor?
    var body: some View {
        Group {
            if image != nil {
                Color(uiColor: (average ?? Theme.coverUIColor(color)).backgroundForWhiteText)
            } else { Theme.coverGradient(color) }
        }
        .task(id: image.map(ObjectIdentifier.init)) {
            guard let image else { average = nil; return }
            let box = UncheckedImage(image: image)
            average = await Task.detached(priority: .utility) { box.image.averageColor }.value
        }
    }
    private struct UncheckedImage: @unchecked Sendable { let image: UIImage }
}

struct NoticeView: View {
    let text: String
    var body: some View {
        Label(text, systemImage: Icon.warning).font(.footnote).foregroundStyle(Theme.danger)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.danger).frame(width: 3) }
    }
}

enum Samples {
    static let books: [Book] = {
        guard let url = Bundle.main.url(forResource: "samples", withExtension: "json"), let data = try? Data(contentsOf: url), let books = try? JSONDecoder().decode([Book].self, from: data) else { return [] }
        return books
    }()
}

// MARK: - v6 共享组件

/// 可选顶部区域与内容共用唯一纸面入口，不承担导航或滚动行为。
struct PaperBackground<Header: View, Content: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .paperBackground()
    }
}

extension PaperBackground where Header == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.header = EmptyView()
        self.content = content()
    }
}

typealias Masthead = PageMasthead
typealias PaperCard<Content: View> = Card<Content>
typealias ProgressLine = ProgressBar
typealias CoverView = BookCoverView

struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        ThemeSignature { heading }
    }
    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.space2) {
            Text(L(title)).font(Theme.headline(20))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.space2)
            if let actionTitle, let action { TextButton(actionTitle, action: action) }
        }
    }
}

/// 通用无卡壳行；内容可用 HStack 组合图文，也可用现有 EditorialRow。
struct HairlineRow<Content: View>: View {
    var showsDivider = true
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, minHeight: Theme.rowMinHeight, alignment: .leading)
            if showsDivider { RowDivider().accessibilityHidden(true) }
        }
    }
}

extension HairlineRow where Content == EditorialRow {
    init(title: String, detail: String? = nil, value: String? = nil,
         symbol: String? = nil, disclosure: Bool = false, showsDivider: Bool = true) {
        self.showsDivider = showsDivider
        self.content = EditorialRow(title: title, detail: detail, value: value,
                                    symbol: symbol, disclosure: disclosure)
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(L(title)) }.buttonStyle(PrimaryButtonStyle())
    }
}

/// 调用方负责每屏至多一处陶土按钮；组件不修改动作或决定业务状态。
struct ClayButton: View {
    let title: String
    let action: () -> Void
    private var symbol: String? = nil
    private var loading = false
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    init(systemName: String, label: String, loading: Bool = false, action: @escaping () -> Void) {
        title = label; self.action = action; symbol = systemName; self.loading = loading
    }
    private var playShape: AnyShape { AnyShape(Circle()) }
    private var playSize: CGSize {
        let side: CGFloat = Theme.direction.collectionIndex == nil ? 72 : 66
        return CGSize(width: side, height: side)
    }
    var body: some View {
        if let symbol {
            Button(action: action) {
                ZStack {
                    playShape.fill(Theme.clay)
                    if loading { ProgressView().tint(Theme.onClay) }
                    else { ThemeIcon(symbol: symbol, size: 26, weight: .semibold).foregroundStyle(Theme.onClay) }
                }
                .frame(width: playSize.width, height: playSize.height)
                .shadow(color: Theme.direction == .distantPeaks ? Theme.clay.opacity(0.28) : .clear, radius: 10, x: 0, y: 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressButtonStyle()).accessibilityLabel(L(title))
        } else {
            Button(action: action) { Text(L(title)) }
                .buttonStyle(PrimaryButtonStyle(fill: Theme.clay, foreground: Theme.onClay))
        }
    }
}

struct SecondaryButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(L(title)) }.buttonStyle(SecondaryButtonStyle())
    }
}

struct TextButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.sans(15)).foregroundStyle(Theme.accent)
            .frame(minHeight: Theme.iconButtonSize)
            .contentShape(Rectangle())
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

struct TextButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(L(title)) }.buttonStyle(TextButtonStyle())
    }
}

struct Chip: View {
    let title: String
    var selected = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(L(title)) }.buttonStyle(ChipPillStyle(selected: selected))
    }
}

/// 只将点击交给调用方；不内置选择、路由或持久化策略。
struct SegmentedBar<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let onSelect: (Option) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.space1))
            : AnyLayout(HStackLayout(spacing: Theme.space1))
        layout {
            ForEach(options, id: \.self) { option in
                Button { onSelect(option) } label: {
                    HStack(spacing: Theme.space1) {
                        if option == selection {
                            Image(systemName: Icon.checkmark).accessibilityHidden(true)
                        }
                        Text(L(title(option))).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(Theme.sans(13)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.space2)
                    .frame(maxWidth: .infinity, minHeight: Theme.iconButtonSize)
                    .background(option == selection ? Theme.surface : .clear,
                                in: RoundedRectangle(cornerRadius: Theme.radiusSmall))
                    .overlay {
                        if option == selection {
                            RoundedRectangle(cornerRadius: Theme.radiusSmall)
                                .strokeBorder(Theme.line, lineWidth: Theme.rule)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressButtonStyle())
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
        .padding(Theme.space1)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.radiusField))
    }
}

struct SealDot: View {
    let text: String
    var body: some View {
        HStack(spacing: Theme.space1) {
            Circle().fill(Theme.clay).frame(width: Theme.sealDotSize, height: Theme.sealDotSize)
                .accessibilityHidden(true)
            Text(L(text)).font(Theme.sans(11)).foregroundStyle(Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SheetTopShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight],
                          cornerRadii: CGSize(width: Theme.heroRadius, height: Theme.heroRadius)).cgPath)
    }
}

struct SheetChrome<Content: View>: View {
    let title: String
    var closeLabel = "关闭"
    let onClose: () -> Void
    var showsHeader = true
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: Theme.space4) {
            Capsule().fill(Theme.line).frame(width: Theme.space6, height: Theme.space1).accessibilityHidden(true)
            if showsHeader { HStack(spacing: Theme.space3) {
                Text(L(title)).font(Theme.headline(20)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.space2)
                CircleIconButton(systemName: Icon.close, label: L(closeLabel), action: onClose)
                    .accessibilityIdentifier("sheet.close")
            } }
            content
        }
        .padding(Theme.cardInset)
        .overlay { SheetTopShape().stroke(Theme.chromeStrokeColor, lineWidth: Theme.chromeStrokeWidth).allowsHitTesting(false) }
        .clipShape(SheetTopShape())
        .background {
            SheetTopShape().fill(Theme.surface)
                .modifier(FloatingPanelShadow())
                .allowsHitTesting(false)
        }
    }
}

/// 空态、加载、错误沿用同一标题/说明语言；所有文案与重试动作由调用方传入。
struct EmptyState: View {
    enum State: Equatable { case empty, loading, error, success }
    let title: String
    let detail: String
    var state: State = .empty
    var badge: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: Theme.space4) {
            if state == .empty && action != nil && Theme.direction.collectionIndex != nil {
                CollectionThemeBanner(theme: Theme.direction).frame(maxWidth: 182)
            }
            if state == .loading { ProgressView().tint(Theme.ink2) }
            if let badge {
                SealBadge(text: badge, color: state == .error ? Theme.danger : Theme.accent,
                          background: state == .error ? Theme.dangerSoft : Theme.accentSoft)
            }
            if state == .error {
                Image(systemName: Icon.warning).foregroundStyle(Theme.danger).accessibilityHidden(true)
            }
            Text(L(title)).font(Theme.headline(22)).foregroundStyle(Theme.ink)
                .padding(state == .error ? Theme.space2 : 0)
                .background(state == .error ? Theme.dangerSoft : .clear,
                            in: RoundedRectangle(cornerRadius: Theme.radiusSmall))
                .accessibilityAddTraits(.isHeader)
            Text(L(detail)).font(Theme.sans(14)).foregroundStyle(Theme.ink3)
            if let actionTitle, let action { PrimaryButton(actionTitle, action: action) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(Theme.cardInset)
    }
}

struct StatBlock: View {
    let value: String
    let label: String
    var size: CGFloat = 30
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            Text(value).font(Theme.display(size)).monospacedDigit().foregroundStyle(Theme.ink)
            Text(L(label)).mastheadStyle()
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 阅读偏好

enum ReaderPaper: String, CaseIterable, Identifiable {
    case terracotta, moss, press, night
    case letterpress, beeswaxRoom, cyanotype, grapeGallery
    case pineWorkshop, terracottaSteps, mintGallery, deepSpaceRadio

    case paperEdit, distantPeaks, soundField, swissGrid
    case parisLove, leftBankCafe, seineNight, provenceHoliday

    // 漫画分区主题同样可以作为阅读纸面（跟随主题时与界面配色一致）。
    case mangaShonen, mangaShojo, mangaNoir, mangaPop

    // An explicitly selected retired paper keeps its exact colors until the user changes it.
    static func choices(selected: String) -> [Self] {
        var items = AppThemeDirection.allCases.compactMap { Self(rawValue: $0.rawValue) }
        if let old = Self(rawValue: selected), !items.contains(old) { items.append(old) }
        return items
    }

    static let storageKey = "reader.paper"
    static let alwaysLightKey = "study.paperAlwaysLight"
    static let followTheme = "theme"

    init(storedValue: String) {
        switch storedValue {
        case "paper", "ancient", "white": self = .terracotta
        case "mist", "sky": self = .moss
        case "eink": self = .press
        case "blue": self = .night
        case Self.followTheme: self = Self(rawValue: AppThemeDirection.current.rawValue) ?? .terracotta
        default:
            self = Self(rawValue: storedValue) ?? Self(rawValue: AppThemeDirection(storedValue: storedValue).rawValue) ?? .terracotta
        }
    }

    var id: String { rawValue }

    var name: String { AppThemeDirection(rawValue: rawValue)?.directionTitle ?? "原选纸色" }

    struct Palette: Equatable {
        let background: UInt32
        let foreground: UInt32
        let secondary: UInt32
        let highlight: UInt32
        let accent: UInt32
        let isDark: Bool
    }

    /// 固定深色纸没有浅色版本；独立选择的其他纸色仍可使用浅色设置。
    var dark: Bool { AppThemeDirection(rawValue: rawValue)?.forcesDarkAppearance == true }

    /// 原生正文和 Readium 使用相同的纸面、文字与跟读颜色。
    func resolve(darkAppearance: Bool, alwaysLight: Bool) -> Palette {
        let isDark = dark || (darkAppearance && !alwaysLight)
        let values: (background: UInt32, foreground: UInt32, secondary: UInt32, highlight: UInt32, accent: UInt32) =
            switch (self, isDark) {
            case (.terracotta, false): (0xF7F2E7, 0x2A2320, 0x4E433C, 0xF6E0D6, 0xA3301F)
            case (.terracotta, true): (0x221B18, 0xF5EADD, 0xDCCBBE, 0x4A2A22, 0xF59E89)
            case (.moss, false): (0xECF3EE, 0x1B2E27, 0x365248, 0xD6EBE2, 0x1F6B57)
            case (.moss, true): (0x17241F, 0xE4F2EA, 0xC3DACD, 0x24443A, 0x8FD6BE)
            case (.press, false): (0xF4F4F2, 0x17181A, 0x3B3D41, 0xE3E6EA, 0x1E2530)
            case (.press, true): (0x1A1B1D, 0xF0F0EE, 0xD0D1D3, 0x383D45, 0xE4E7EC)
            case (.night, _): (0x14202A, 0xF3E8D4, 0xD3CCBE, 0x33382F, 0xF2B65E)
            case (.letterpress, false): (0xF6F1E7, 0x1E1916, 0x584D44, 0xEBE3D3, 0xA63120)
            case (.letterpress, true): (0x1B1613, 0xFAF0E2, 0xD6C0A8, 0x332A24, 0xF49B7A)
            case (.beeswaxRoom, false): (0xFBF3E4, 0x2F2115, 0x644729, 0xF0E1C6, 0x804D19)
            case (.beeswaxRoom, true): (0x14100C, 0xF7EAD3, 0xC9B090, 0x2C231B, 0xE8AE5E)
            case (.cyanotype, false): (0xF0F5FC, 0x112F5E, 0x3B5680, 0xDDE9FA, 0x16428A)
            case (.cyanotype, true): (0x0F1A2E, 0xE8F1FF, 0xB6CCE8, 0x21365A, 0x97C4FF)
            case (.terracottaSteps, false): (0xFAF9F5, 0x141413, 0x57524A, 0xEDE8DC, 0xA94528)
            case (.terracottaSteps, true): (0x181715, 0xF5F2EA, 0xC8C1B5, 0x2F2C27, 0xEE9B7D)
            case (.mintGallery, false): (0xEEF8F3, 0x163026, 0x406053, 0xDFF1E8, 0x1B6B51)
            case (.mintGallery, true): (0x111F1A, 0xE9F7F0, 0xB4D2C3, 0x243D33, 0x8EE0BE)
            case (.grapeGallery, false): (0xFAF4F7, 0x36182A, 0x66455A, 0xF0E1EB, 0x6E264E)
            case (.grapeGallery, true): (0x1D1321, 0xF8E8F4, 0xD6B8D0, 0x392640, 0xF0A9DC)
            case (.pineWorkshop, false): (0xEDF5EF, 0x193328, 0x3D5B4E, 0xDCECE0, 0x225D43)
            case (.pineWorkshop, true): (0x0F1D18, 0xEBF4EE, 0xB2CEBF, 0x20392F, 0x7AD1A6)
            case (.deepSpaceRadio, false): (0xF5EFFA, 0x2F1D45, 0x594370, 0xE6DAFA, 0x5E3484)
            case (.deepSpaceRadio, true): (0x0B0914, 0xF3EEFF, 0xBEB3D8, 0x211B36, 0xC29BFF)
            case (.paperEdit, false): (0xF1F4EE, 0x1F2D2B, 0x41524F, 0xE3E2F1, 0x24675F)
            case (.paperEdit, true): (0x172221, 0xE9F2EC, 0xC9D8D2, 0x33344D, 0x93D3C7)
            case (.distantPeaks, false): (0xFAF1EB, 0x2C1E1B, 0x57423C, 0xF6E1D6, 0x94452F)
            case (.distantPeaks, true): (0x1F1716, 0xF6E9E2, 0xDCC5BC, 0x472E26, 0xF2AC8E)
            case (.soundField, _): (0x1A0F14, 0xF7EADF, 0xD8C2BC, 0x4A1E2A, 0xF0C987)
            case (.swissGrid, false): (0xF3F8FB, 0x132433, 0x39506A, 0xFFF2C2, 0x0B5A8C)
            case (.swissGrid, true): (0x0F1B26, 0xE8F3FA, 0xC1D5E4, 0x2E3A1E, 0x8CCBF2)
            case (.parisLove, false): (0xFBF3E9, 0x2F2430, 0x594853, 0xFBDCD4, 0xB0322E)
            case (.parisLove, true): (0x231A22, 0xFBEFE6, 0xE1CDD3, 0x50292A, 0xFF9C8F)
            case (.leftBankCafe, false): (0xFBF4E3, 0x3A2A1A, 0x5E4A35, 0xF6E2BF, 0x8A4B12)
            case (.leftBankCafe, true): (0x241C14, 0xFAEEDB, 0xDFCCB2, 0x4A361E, 0xF2B872)
            case (.seineNight, _): (0x0E1433, 0xFFF3E4, 0xD6D2EE, 0x3E3360, 0xFFB86B)
            case (.provenceHoliday, false): (0xF2F6F8, 0x17263D, 0x3A4C66, 0xDCE6F7, 0x1F3F7A)
            case (.provenceHoliday, true): (0x121C2A, 0xECF2F8, 0xC6D3E2, 0x26365A, 0x9DB9F0)
            case (.mangaShonen, false): (0xF1F2F0, 0x15181B, 0x3E4348, 0xFDEDE0, 0xB34700)
            case (.mangaShonen, true): (0x16181A, 0xF1F3F2, 0xCCD1D4, 0x4A2A14, 0xFF9447)
            case (.mangaShojo, false): (0xF8F4FF, 0x261A38, 0x52436A, 0xD8F5EC, 0x6E35B8)
            case (.mangaShojo, true): (0x1B1526, 0xF4EEFF, 0xD8CCEE, 0x2A3F3A, 0xCDA8FF)
            case (.mangaNoir, _): (0x0B0D12, 0xE9F6F7, 0xBFD3D6, 0x102C2E, 0x3EF0DC)
            case (.mangaPop, false): (0xEAF6E6, 0x17241A, 0x3A4D3E, 0xFFE9E3, 0xC2331F)
            case (.mangaPop, true): (0x141C16, 0xECF7EC, 0xC8DCC9, 0x4A2219, 0xFF8A75)
            }
        return Palette(background: values.background, foreground: values.foreground, secondary: values.secondary,
                       highlight: values.highlight, accent: values.accent, isDark: isDark)
    }

    func uiColor(_ key: KeyPath<Palette, UInt32>) -> UIColor {
        UIColor { traits in
            let palette = resolve(darkAppearance: traits.userInterfaceStyle == .dark,
                                  alwaysLight: UserDefaults.standard.bool(forKey: Self.alwaysLightKey))
            return UIColor(hex: palette[keyPath: key])
        }
    }

    func color(_ key: KeyPath<Palette, UInt32>) -> Color {
        Color(uiColor: uiColor(key))
    }

    var swatch: Color { color(\.background) }

}

struct ReaderPreferences: Equatable {
    var fontSize: Double = 19
    var lineSpacing: Double = 11
    var font = "system"
    var paper = ReaderPaper.followTheme
    var scrolling = false
    var paragraphSpacing: Double = 15
    var margin: Double = 24
    var indent = true
    var justified = true
    /// 字间距（pt）
    var letterSpacing: Double = 0
    /// 简繁转换：none / s2t（简→繁）/ t2s（繁→简）
    var convert = "none"
    var resolvedPaper: ReaderPaper.Palette? = nil
    var kind: ReaderPaper { ReaderPaper(storedValue: paper) }
    var background: Color { paperColor(\.background) }
    var foreground: Color { paperColor(\.foreground) }
    var secondary: Color { paperColor(\.secondary) }
    var accent: Color { paperColor(\.accent) }
    var highlight: UIColor { paperUIColor(\.highlight) }

    private func paperColor(_ key: KeyPath<ReaderPaper.Palette, UInt32>) -> Color {
        Color(uiColor: paperUIColor(key))
    }

    private func paperUIColor(_ key: KeyPath<ReaderPaper.Palette, UInt32>) -> UIColor {
        if let resolvedPaper { return UIColor(hex: resolvedPaper[keyPath: key]) }
        return kind.uiColor(key)
    }
    /// serif 思源宋体 / kai 霞鹜文楷 / hansans 思源黑体 / xixihei 霞鹜新晰黑 / system 系统字体 / custom:<PostScript 名> 导入的字体
    var uiFont: UIFont {
        if font == "system" { return .systemFont(ofSize: fontSize) }
        if font.hasPrefix("custom:") { return UIFont(name: String(font.dropFirst(7)), size: fontSize) ?? .systemFont(ofSize: fontSize) }
        return UIFont(name: ReaderPreferences.bundledFonts[font] ?? Theme.serifName, size: fontSize) ?? .systemFont(ofSize: fontSize)
    }
    /// 内置阅读字体键 → PostScript 名；字体文件随包携带，在 Info.plist 的 UIAppFonts 注册。
    static let bundledFonts: [String: String] = [
        "serif": "NotoSerifCJKsc-Regular",
        "kai": "LXGWWenKaiLite-Regular",
        "hansans": "NotoSansCJKsc-Regular",
        "xixihei": "LXGWNeoXiHei",
    ]
}

extension String {
    /// 眉题大写：ASCII 直接大写，中文原样（避免整串被 .uppercase 处理出意外）
    var localUppercased: String { self.map { $0.isASCII ? Character($0.uppercased()) : $0 }.reduce(into: "") { $0.append($1) } }
}

/// 既有 Icon 枚举提供符号映射，ThemeIcon 统一渲染 regular SF Symbols。
struct ThemeIcon: View {
    let symbol: String
    var size: CGFloat = 20
    var weight: Font.Weight = .regular
    var body: some View {
        Image(systemName: symbol)
            .font(Theme.sans(size, weight: weight))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}


// MARK: - Editorial interface components (never applied to publication DOM or text layout)

/// Shared introduction inside the scroll content: large text can scroll out of the way.
struct EditorialIntro: View {
    let title: String
    var detail: String? = nil
    var eyebrow: String? = nil
    var body: some View {
        Group {
            if Theme.direction.collectionIndex != nil && eyebrow == nil {
                EditionIntro(title: title, detail: detail)
            } else { ThemeSignature { heading } }
        }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            if let eyebrow {
                HStack(spacing: 6) {
                    ThemeBrandEmblem(theme: Theme.direction, size: 9)
                    Text(L(eyebrow).localUppercased).mastheadStyle(color: Theme.accent).foregroundStyle(Theme.accent)
                }
            }
            Text(L(title)).font(Theme.headline(28)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let detail {
                Text(L(detail)).font(Theme.sans(13)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An adaptive navigation/action row; content stays readable rather than truncating values.
struct EditorialRow: View {
    let title: String
    var detail: String? = nil
    var value: String? = nil
    var symbol: String? = nil
    var disclosure = true
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        HStack(alignment: .center, spacing: Theme.space3) {
            if let symbol {
                ThemeIcon(symbol: symbol, size: 20).foregroundStyle(Theme.ink2)
                    .frame(width: 28).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Theme.space1) {
                Text(L(title)).font(Theme.sans(16)).foregroundStyle(Theme.ink)
                if let detail { Text(L(detail)).font(Theme.sans(13)).foregroundStyle(Theme.ink2) }
                if typeSize.isAccessibilitySize, let value {
                    Text(L(value)).font(Theme.sans(13)).foregroundStyle(Theme.accent)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize, let value {
                Text(L(value)).font(Theme.sans(13)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.trailing)
            }
            if disclosure { ThemeIcon(symbol: Icon.disclosure, size: 13).foregroundStyle(Theme.ink4) }
        }
        .padding(.vertical, Theme.space2).frame(minHeight: Theme.rowMinHeight).contentShape(Rectangle())
    }
}

struct PaperPanel: ViewModifier {
    var inset: CGFloat = Theme.cardInset
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content.padding(inset).frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
            .overlay {
                if contrast == .increased { RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.ink3, lineWidth: Theme.ruleMedium) }
            }
            .softCardShadow()
    }
}

/// Status is conveyed with symbol + title + explanation, never color alone.
struct EditorialNotice: View {
    enum Kind: Equatable { case information, working, success, failure }
    let title: String
    var detail: String? = nil
    var kind: Kind = .information
    private var symbol: String {
        switch kind { case .information: "info.circle"; case .working: "clock"; case .success: "checkmark.circle"; case .failure: "exclamationmark.triangle" }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if kind == .working { ProgressView().padding(.top, 2) }
            else { Image(systemName: symbol).foregroundStyle(kind == .failure ? Theme.danger : Theme.accent).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 6) {
                Text(L(title)).font(.subheadline.weight(.semibold))
                if let detail { Text(L(detail)).font(.subheadline).foregroundStyle(Theme.ink2).textSelection(.enabled) }
            }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Theme.ink).modifier(PaperPanel())
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func paperPanel(inset: CGFloat = Theme.cardInset) -> some View { modifier(PaperPanel(inset: inset)) }
    /// Consistent native list rhythm used by deeper settings and source browsers.
    func editorialList() -> some View {
        self.listStyle(.insetGrouped).listSectionSpacing(22)
            .scrollContentBackground(.hidden).background(Theme.bg).tint(Theme.accent)
            .environment(\.defaultMinListRowHeight, 52)
    }
}

/// 全局护眼滤镜：通过安全透明度叠加柔和暖光与暗度降低夜间刺眼感，
/// 不使用 multiply 混合模式以兼容 WKWebView / PDFView 等原生图层。
struct ReadingEyeComfortOverlay: View {
    @AppStorage(GeneralSettings.extraDimKey) private var extraDim = 0.0
    @AppStorage(GeneralSettings.warmthKey) private var warmth = 0.0

    var body: some View {
        ZStack {
            if warmth > 0.001 {
                Color(red: 1.0, green: 0.68, blue: 0.28)
                    .opacity(min(0.5, max(0, warmth)) * 0.22)
            }
            if extraDim > 0.001 {
                Color.black
                    .opacity(min(0.6, max(0, extraDim)))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum ReaderComfortEstimator {
    /// 按中文舒适阅读速率（约 360 字/分钟）估算本章剩余阅读时长；无内容时返回 nil。
    static func remainingText(characters: Int, charsPerMinute: Int = 360) -> String? {
        guard characters > 0 else { return nil }
        let minutes = Int(ceil(Double(characters) / Double(max(60, charsPerMinute))))
        if minutes <= 1 { return L("即将读完") }
        if minutes >= 60 {
            let h = minutes / 60, m = minutes % 60
            return m == 0 ? String(format: L("约剩 %d 小时"), h) : String(format: L("约剩 %d 小时 %d 分"), h, m)
        }
        return String(format: L("约剩 %d 分钟"), minutes)
    }
}

// MARK: - v32「狐听物语」动漫元素层（默认仅精品主题启用，设置中可切换）

enum AnimeElementsMode: String, CaseIterable, Identifiable {
    case off, collection, on
    var id: String { rawValue }
    static let storageKey = "app.animeElements"
    static var current: AnimeElementsMode {
        AnimeElementsMode(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .collection
    }
    var title: String {
        switch self {
        case .off: L("关闭")
        case .collection: L("仅精品主题")
        case .on: L("始终开启")
        }
    }
    var detail: String {
        switch self {
        case .off: L("不显示小听吉祥物与动漫装饰")
        case .collection: L("樱花、萤火虫与小听只在精品主题中出现")
        case .on: L("全部主题都显示动漫元素")
        }
    }
}

extension Theme {
    /// 动漫元素总开关。装饰只作用于 App 自有界面，不注入阅读正文。
    static var animeEnabled: Bool {
        switch AnimeElementsMode.current {
        case .on: true
        case .collection: direction.collectionIndex != nil
        case .off: false
        }
    }
    static var animeSakura: Color { Color.dynamicLight(0xD67BA0, 0xF0B8D0) }
    static var animeMatcha: Color { Color.dynamicLight(0x7A9E7E, 0xA8C8A0) }
    static var animeAi: Color { Color.dynamicLight(0x5B7DB1, 0x8FA8D8) }
    static var animeYuhake: Color { Color.dynamicLight(0xE8956D, 0xF0B088) }
    static var animeKin: Color { Color.dynamicLight(0xC9A227, 0xE8C85A) }
}

enum KitsuneExpression {
    case idle, read, listen, cheer, think, celebrate
}

/// 三角形：狐耳与对话框尾巴。
struct AnimeTriangleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// 顶部半圆弧：耳机头梁与开心眼（^ ^）。
struct AnimeArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.maxY),
                 radius: rect.width / 2,
                 startAngle: .degrees(180), endAngle: .degrees(360), clockwise: true)
        return p
    }
}

/// 小听：戴耳机的 Q 版狐狸吉祥物。纯矢量绘制，无图片资源，任意尺寸清晰。
struct KitsuneMascot: View {
    var expression: KitsuneExpression = .idle
    var size: CGFloat = 64
    var animate: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cream = Color(hex: 0xF5EDE0)

    var body: some View {
        let canon: CGFloat = 80
        let content = drawing
            .frame(width: canon, height: canon)
            .scaleEffect(size / canon)
        Group {
            if animate && !reduceMotion {
                content.phaseAnimator([false, true]) { view, lifted in
                    view.scaleEffect(lifted ? 1.03 : 1.0)
                } animation: { _ in .easeInOut(duration: 1.8) }
            } else {
                content
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var drawing: some View {
        ZStack {
            AnimeTriangleShape()
                .fill(cream)
                .frame(width: 24, height: 26)
                .overlay { AnimeTriangleShape().fill(Theme.clay).frame(width: 11, height: 12).offset(y: 6) }
                .rotationEffect(.degrees(-14))
                .offset(x: -21, y: -25)
            AnimeTriangleShape()
                .fill(cream)
                .frame(width: 24, height: 26)
                .overlay { AnimeTriangleShape().fill(Theme.clay).frame(width: 11, height: 12).offset(y: 6) }
                .rotationEffect(.degrees(14))
                .offset(x: 21, y: -25)
            Ellipse()
                .fill(cream)
                .frame(width: 58, height: 50)
                .offset(y: 7)
            AnimeArcShape()
                .stroke(Theme.animeAi, lineWidth: 5)
                .frame(width: 66, height: 33)
                .offset(y: -8)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Theme.animeAi)
                .frame(width: 10, height: 17)
                .offset(x: -33, y: 6)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Theme.animeAi)
                .frame(width: 10, height: 17)
                .offset(x: 33, y: 6)
            eyes
            Ellipse()
                .fill(Theme.animeSakura.opacity(0.75))
                .frame(width: 9, height: 5)
                .offset(x: -17, y: 15)
            Ellipse()
                .fill(Theme.animeSakura.opacity(0.75))
                .frame(width: 9, height: 5)
                .offset(x: 17, y: 15)
            Ellipse()
                .fill(Theme.clayDeep)
                .frame(width: 6, height: 4.5)
                .offset(y: 14)
        }
    }

    @ViewBuilder private var eyes: some View {
        switch expression {
        case .listen, .cheer, .celebrate:
            HStack(spacing: 15) {
                AnimeArcShape()
                    .stroke(Theme.ink, lineWidth: 2.2)
                    .frame(width: 9, height: 5)
                AnimeArcShape()
                    .stroke(Theme.ink, lineWidth: 2.2)
                    .frame(width: 9, height: 5)
            }
            .offset(y: 5)
        default:
            HStack(spacing: 15) {
                Ellipse().fill(Theme.ink).frame(width: 5.5, height: 6.5)
                Ellipse().fill(Theme.ink).frame(width: 5.5, height: 6.5)
            }
            .offset(y: 5)
        }
    }
}

/// 网点纹理（半调圆点），精品主题卡片底纹。
struct ScreentoneView: View {
    var color: Color = Theme.ink.opacity(0.08)
    var spacing: CGFloat = 9
    var body: some View {
        Canvas { context, size in
            var y = spacing / 2
            while y < size.height {
                var x = spacing / 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: .color(color))
                    x += spacing
                }
                y += spacing
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 樱花花瓣环境层：日间缓慢飘落；减少动态效果时静止。
struct SakuraPetalsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let columns: [Double] = [0.08, 0.22, 0.37, 0.52, 0.66, 0.80, 0.93]
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { timeline in
                let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                ForEach(0..<columns.count, id: \.self) { i in
                    let duration = 7.0 + Double(i) * 1.3
                    let progress = (t + Double(i) * 1.7).truncatingRemainder(dividingBy: duration) / duration
                    let y = progress * (Double(geo.size.height) + 60) - 30
                    let x = Double(geo.size.width) * columns[i] + sin((t + Double(i)) * 0.8) * 18
                    Ellipse()
                        .fill(Theme.animeSakura.opacity(0.55))
                        .frame(width: 11, height: 8)
                        .rotationEffect(.degrees(t * 40 + Double(i) * 55))
                        .position(x: CGFloat(x), y: CGFloat(y))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 萤火虫环境层：深色精品主题（夜听）下游走发光；减少动态效果时静止。
struct FirefliesView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let seeds: [Double] = [0.15, 0.32, 0.50, 0.68, 0.85]
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { timeline in
                let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                ForEach(0..<seeds.count, id: \.self) { i in
                    let phase = t * 0.35 + Double(i) * 1.9
                    let x = Double(geo.size.width) * seeds[i] + sin(phase) * 26
                    let y = Double(geo.size.height) * (0.25 + 0.13 * Double(i)) + cos(phase * 0.8) * 30
                    let glow = 0.45 + 0.35 * sin(phase * 1.6)
                    Circle()
                        .fill(Theme.animeKin.opacity(max(0.15, glow)))
                        .frame(width: 5, height: 5)
                        .shadow(color: Theme.animeKin.opacity(0.7), radius: 6)
                        .position(x: CGFloat(x), y: CGFloat(y))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 玫瑰花瓣环境层：浪漫主义主题下缓慢飘落；减少动态效果时静止。
struct RosePetalsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let columns: [Double] = [0.06, 0.19, 0.33, 0.47, 0.61, 0.75, 0.88, 0.97]
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { timeline in
                let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                ForEach(0..<columns.count, id: \.self) { i in
                    let duration = 9.0 + Double(i) * 1.1
                    let progress = (t + Double(i) * 2.3).truncatingRemainder(dividingBy: duration) / duration
                    let y = progress * (Double(geo.size.height) + 80) - 40
                    let x = Double(geo.size.width) * columns[i] + sin((t + Double(i)) * 0.7) * 22
                    let petal = Capsule()
                        .fill(Theme.accent.opacity(0.34))
                        .frame(width: 12, height: 7)
                        .rotationEffect(.degrees(t * 30 + Double(i) * 47))
                    petal.position(x: CGFloat(x), y: CGFloat(y))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 浪漫主义编号签：罗马数字 + 花饰，对应漫画主题的分镜编号「第01話」。
struct RomanticNumeralBadge: View {
    let numeral: String
    var body: some View {
        HStack(spacing: 4) {
            if Theme.direction.isFrenchStickerbook {
                FrenchStickerGlyph(theme: Theme.direction, size: 12)
            } else {
                EditionBloom(index: (Theme.direction.collectionIndex ?? 1) - 1,
                             color: Theme.direction.collectionIndex == nil ? nil : ThemePalette.palette(for: Theme.direction).accent).frame(width: 9, height: 9)
            }
            Text(numeral).font(Theme.serif(11).italic()).foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.6), lineWidth: 0.75)
        }
        .accessibilityHidden(true)
    }
}

/// 浪漫主义 motto 徽章：衬线斜体法文词 + 花饰，对应漫画主题的拟声词气泡。
struct RomanticMottoBadge: View {
    let theme: AppThemeDirection
    var body: some View {
        HStack(spacing: 5) {
            if theme.isFrenchStickerbook {
                FrenchStickerGlyph(theme: theme, size: 14)
            } else {
                EditionBloom(index: (theme.collectionIndex ?? 1) - 1,
                             color: theme.collectionIndex == nil ? nil : ThemePalette.palette(for: theme).accent).frame(width: 11, height: 11)
            }
            Text(theme.motto)
                .font(Theme.serif(12).italic())
                .foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.5), lineWidth: 0.75)
        }
        .rotationEffect(.degrees(-2))
        .accessibilityHidden(true)
    }
}

/// 漫画对话框：小听 + 圆角气泡与尾巴，用于功能提示。
struct MascotSpeechBubble: View {
    let text: String
    var expression: KitsuneExpression = .idle
    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            KitsuneMascot(expression: expression, size: 46)
            Text(L(text))
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.ink, lineWidth: 1.5)
                }
                .overlay(alignment: .bottomLeading) {
                    AnimeTriangleShape()
                        .fill(Theme.surface)
                        .frame(width: 12, height: 10)
                        .rotationEffect(.degrees(-38))
                        .offset(x: 20, y: 8)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 拟声词：手写体弹字，用于庆祝与操作反馈。
struct OnomatopoeiaText: View {
    let text: String
    var color: Color = Theme.clayDeep
    var size: CGFloat = 22
    var body: some View {
        Text(L(text))
            .font(Theme.serifBold(size))
            .foregroundStyle(color)
            .rotationEffect(.degrees(-8))
            .shadow(color: color.opacity(0.18), radius: 1, x: 2, y: 2)
            .accessibilityHidden(true)
    }
}

/// 分镜编号签：精品主题区块角标（如「第01話」）。
struct PanelTalkBadge: View {
    let number: Int
    var body: some View {
        Text(String(format: L("第%02d話"), number))
            .font(.system(size: 10, weight: .semibold, design: .serif))
            .foregroundStyle(Theme.clayDeep)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.bg)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Theme.clay, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - 漫画装饰（仅漫画主题启用，不参与命中测试与朗读）

/// 漫画对话框小徽标：白底粗墨线圆泡 + 主色「!」。
struct MangaSpeechGlyph: View {
    var size: CGFloat = 11
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(Theme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                        .strokeBorder(Theme.ink, lineWidth: max(1.2, size * 0.14))
                    //对话框尾巴
                    Path { p in
                        p.move(to: CGPoint(x: size * 0.28, y: size * 0.86))
                        p.addLine(to: CGPoint(x: size * 0.16, y: size * 1.12))
                        p.addLine(to: CGPoint(x: size * 0.52, y: size * 0.9))
                        p.closeSubpath()
                    }
                    .fill(Theme.surface)
                    .overlay {
                        Path { p in
                            p.move(to: CGPoint(x: size * 0.28, y: size * 0.86))
                            p.addLine(to: CGPoint(x: size * 0.16, y: size * 1.12))
                            p.addLine(to: CGPoint(x: size * 0.52, y: size * 0.9))
                            p.closeSubpath()
                        }
                        .stroke(Theme.ink, lineWidth: max(1.2, size * 0.14))
                    }
                }
            Text("!")
                .font(.system(size: size * 0.62, weight: .black))
                .foregroundStyle(Theme.accent)
        }
        .frame(width: size, height: size * 1.12)
        .accessibilityHidden(true)
    }
}

/// 整页极淡网点（halftone），漫画主题的根背景纹理。
struct MangaHalftoneField: View {
    var dot: Color? = nil
    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 16
            let dotColor = dot ?? Theme.ink
            Canvas { ctx, size in
                let r = 1.15
                var y = spacing / 2
                while y < size.height + spacing {
                    var x = spacing / 2
                    while x < size.width + spacing {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(dotColor))
                        x += spacing
                    }
                    y += spacing
                }
            }
            .opacity(0.05)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 卡片右下角的网点角（分格内衬）。
struct MangaHalftoneCorner: View {
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            Canvas { ctx, size in
                let spacing: CGFloat = 9
                let r = 1.5
                var y = size.height - spacing / 2
                var row = 0
                while y > size.height - side * 0.42 {
                    var x = size.width - spacing / 2 - CGFloat(row % 2) * spacing / 2
                    while x > size.width - side * 0.42 {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Theme.accent))
                        x -= spacing
                    }
                    y -= spacing
                    row += 1
                }
            }
            .opacity(0.35)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 栏目标题旁的速度线簇（放射短线）。
struct MangaSpeedTicks: View {
    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let cx = size.width / 2, cy = size.height / 2
                for angle in stride(from: -70.0, through: 70.0, by: 14.0) {
                    let rad = angle * .pi / 180
                    let inner = size.height * 0.28, outer = size.height * 0.95
                    var p = Path()
                    p.move(to: CGPoint(x: cx + cos(rad) * inner, y: cy + sin(rad) * inner * 0.35))
                    p.addLine(to: CGPoint(x: cx + cos(rad) * outer, y: cy + sin(rad) * outer * 0.35))
                    ctx.stroke(p, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
        }
        .frame(width: 26, height: 14)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 根背景右上角的巨型拟声词水印，如「ドンッ!」「キラッ☆」。
struct MangaBackdropSfx: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            let word = Theme.direction.sfxWord
            Text(word)
                .font(.system(size: min(geo.size.width, geo.size.height) * 0.16, weight: .black, design: .rounded))
                .foregroundStyle(Theme.ink)
                .opacity(0.045)
                .rotationEffect(.degrees(-8))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 90)
                .padding(.trailing, -12)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 漫画拟声词对话框：白泡 + 粗墨线 + 尾巴 + 黑体拟声词，可贴在任意标题旁。
struct MangaSpeechBubble: View {
    let text: String
    var filled: Bool = false
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Text(text)
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(filled ? Theme.onClay : Theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(filled ? Theme.accent : Theme.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.ink, lineWidth: 2.5)
                )
            // 尾巴
            Path { p in
                p.move(to: CGPoint(x: 10, y: 24))
                p.addLine(to: CGPoint(x: 4, y: 33))
                p.addLine(to: CGPoint(x: 20, y: 25))
                p.closeSubpath()
            }
            .fill(filled ? Theme.accent : Theme.surface)
            .overlay(
                Path { p in
                    p.move(to: CGPoint(x: 10, y: 24))
                    p.addLine(to: CGPoint(x: 4, y: 33))
                    p.addLine(to: CGPoint(x: 20, y: 25))
                    p.closeSubpath()
                }
                .stroke(Theme.ink, lineWidth: 2.5)
            )
        }
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 漫画分格卡片修饰：粗墨线面板 + 错位实心墨影（影画在背景形状层，避免透传到子内容导致重影）。
func mangaPanel<Content: View>(_ content: Content, cornerRadius: CGFloat = Theme.radius) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    return content
        .background {
            ZStack {
                shape.fill(Theme.ink.opacity(0.9)).offset(x: 4, y: 4)
                shape.fill(Theme.surface)
            }
            .allowsHitTesting(false)
        }
        .overlay { shape.strokeBorder(Theme.ink, lineWidth: Theme.ruleHeavy).allowsHitTesting(false) }
}

import SwiftUI
import UIKit
import CoreImage

enum AppThemeDirection: String, CaseIterable, Identifiable {
    case ink, grid, aurora, journal
    var id: String { rawValue }

    var directionTitle: String {
        switch self {
        case .ink: "墨池"
        case .grid: "坐标纸"
        case .aurora: "极光仪表"
        case .journal: "暖陶手账"
        }
    }

    /// 一句设计意图：直接显示在方向预览卡上。
    var intent: String {
        switch self {
        case .ink: "一页宣纸：字是墨，控件是印，靠留白与发丝线分区。"
        case .grid: "一张网格报表：粗线、编号与硬阴影，零装饰。"
        case .aurora: "夜间驾驶舱：发光描边与等宽读数，一眼可读。"
        case .journal: "一本手账：奶油纸、胶带与圆润贴纸，楷体标题。"
        }
    }

    /// 纸面与结构速览，预览卡副标题。
    var summary: String {
        switch self {
        case .ink: "宣纸 · 宋体 · 直角 · 发丝线"
        case .grid: "白纸 · 粗黑体 · 零圆角 · 硬阴影"
        case .aurora: "深色 · 圆体 · 胶囊 · 发光描边"
        case .journal: "奶油纸 · 楷体 · 大圆角 · 柔影"
        }
    }

    static let storageKey = "app.uiDirection"
    static let defaultDirection: Self = .ink

    /// 旧方向与更早的偏好键迁移表：用户已选的外观不会丢。
    private static let legacy: [String: Self] = [
        "terracotta": .journal, "sakura": .journal, "warmPaper": .journal, "editorial": .journal,
        "moss": .ink, "teaSmoke": .ink,
        "press": .grid, "manga": .grid, "systemClear": .grid, "moonWhite": .grid,
        "night": .aurora, "witch": .aurora, "orbit": .aurora,
        "nightInkGold": .aurora, "pineSoot": .aurora, "oledCyan": .aurora,
    ]

    init(storedValue: String?) {
        guard let storedValue else { self = Self.defaultDirection; return }
        if let mapped = Self.legacy[storedValue] { self = mapped; return }
        self = Self(rawValue: storedValue) ?? Self.defaultDirection
    }

    static var current: Self { Self(storedValue: UserDefaults.standard.string(forKey: storageKey)) }

    /// 极光仪表只在夜间成立，强制深色；其余三套同时提供深浅两版。
    var forcesDarkAppearance: Bool { self == .aurora }

    /// 四套方向都用矢量空态插画，不再依赖位图资源。
    var emptyArt: ThemeEmptyArt {
        switch self {
        case .ink: .inkWash
        case .grid: .gridBlocks
        case .aurora: .orbitRings
        case .journal: .tapeSticker
        }
    }
}

/// 空态插画风格：四套方向各一种，全部用矢量图形绘制，颜色跟主题走。
enum ThemeEmptyArt { case inkWash, gridBlocks, orbitRings, tapeSticker }

/// 方向空态插画：四套方向各画各的，尺寸自适应，不参与朗读与命中测试。
struct ThemeEmptyArtView: View {
    var art: ThemeEmptyArt = AppThemeDirection.current.emptyArt
    var size: CGFloat = 120

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width, h = canvasSize.height
            let unit = min(w, h)
            switch art {
            case .inkWash:
                // 一笔淡墨圆环 + 落笔的墨点
                var ring = Path()
                ring.addArc(center: CGPoint(x: w / 2, y: h / 2), radius: unit * 0.34,
                            startAngle: .degrees(-70), endAngle: .degrees(250), clockwise: false)
                context.stroke(ring, with: .color(Theme.ink3), style: StrokeStyle(lineWidth: unit * 0.03, lineCap: .round))
                var dot = Path()
                dot.addEllipse(in: CGRect(x: w / 2 - unit * 0.06, y: h / 2 - unit * 0.06, width: unit * 0.12, height: unit * 0.12))
                context.fill(dot, with: .color(Theme.accent))
                var wash = Path()
                wash.addEllipse(in: CGRect(x: w / 2 - unit * 0.2, y: h / 2 + unit * 0.1, width: unit * 0.4, height: unit * 0.12))
                context.fill(wash, with: .color(Theme.ink4.opacity(0.18)))
            case .gridBlocks:
                // 网格坐标 + 实心方块
                var grid = Path()
                let step = unit / 4
                for index in 0...4 {
                    let x = CGFloat(index) * step
                    grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: h))
                    grid.move(to: CGPoint(x: 0, y: x)); grid.addLine(to: CGPoint(x: w, y: x))
                }
                context.stroke(grid, with: .color(Theme.line.opacity(0.35)), style: StrokeStyle(lineWidth: 1))
                var block = Path()
                block.addRect(CGRect(x: step, y: step, width: step * 2, height: step * 2))
                context.fill(block, with: .color(Theme.ink))
                var accent = Path()
                accent.addRect(CGRect(x: step * 2.2, y: step * 2.2, width: step * 1.4, height: step * 1.4))
                context.fill(accent, with: .color(Theme.accent))
            case .orbitRings:
                // 仪表轨道 + 发光节点
                for (index, scale) in [CGFloat(0.44), CGFloat(0.3), CGFloat(0.16)].enumerated() {
                    var ring = Path()
                    ring.addEllipse(in: CGRect(x: w / 2 - unit * scale, y: h / 2 - unit * scale,
                                               width: unit * scale * 2, height: unit * scale * 2))
                    context.stroke(ring, with: .color(Theme.accent.opacity(0.3 + Double(index) * 0.2)),
                                   style: StrokeStyle(lineWidth: unit * 0.015))
                }
                var node = Path()
                node.addEllipse(in: CGRect(x: w / 2 + unit * 0.3, y: h / 2 - unit * 0.34, width: unit * 0.1, height: unit * 0.1))
                context.fill(node, with: .color(Theme.accent))
                var core = Path()
                core.addEllipse(in: CGRect(x: w / 2 - unit * 0.06, y: h / 2 - unit * 0.06, width: unit * 0.12, height: unit * 0.12))
                context.fill(core, with: .color(Theme.ink))
            case .tapeSticker:
                // 胶带贴纸 + 手账圆角卡
                var card = Path(roundedRect: CGRect(x: unit * 0.14, y: unit * 0.2, width: unit * 0.72, height: unit * 0.6),
                                cornerRadius: unit * 0.12)
                context.fill(card, with: .color(Theme.surface2))
                context.stroke(card, with: .color(Theme.line), style: StrokeStyle(lineWidth: unit * 0.015))
                var tape = Path(roundedRect: CGRect(x: unit * 0.34, y: unit * 0.1, width: unit * 0.32, height: unit * 0.14),
                                cornerRadius: unit * 0.02)
                context.fill(tape, with: .color(Theme.accent.opacity(0.85)))
                var line = Path()
                line.move(to: CGPoint(x: unit * 0.26, y: unit * 0.42)); line.addLine(to: CGPoint(x: unit * 0.74, y: unit * 0.42))
                line.move(to: CGPoint(x: unit * 0.26, y: unit * 0.56)); line.addLine(to: CGPoint(x: unit * 0.6, y: unit * 0.56))
                context.stroke(line, with: .color(Theme.ink3), style: StrokeStyle(lineWidth: unit * 0.02, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct ThemePalette {
    let bg, surface, surface2, surfaceSunken, ink, ink2, ink3, ink4, line: Color
    let accent, accentSoft, clay, onClay, danger, dangerSoft: Color
    var lineField: Color {
        let base = UIColor(ink)
        return Color(UIColor { traits in
            base.resolvedColor(with: traits).withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.16 : 0.14)
        })
    }

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    private init(bg: Color, surface: Color, surface2: Color, surfaceSunken: Color,
                 ink: Color, ink2: Color, ink3: Color, line: Color,
                 accent: Color, accentSoft: Color, onAccent: Color, alwaysDark: Bool = false) {
        self.bg = bg; self.surface = surface; self.surface2 = surface2; self.surfaceSunken = surfaceSunken
        self.ink = ink; self.ink2 = ink2; self.ink3 = ink3; ink4 = ink3; self.line = line
        self.accent = accent; self.accentSoft = accentSoft; clay = accent; onClay = onAccent
        danger = Self.pair(alwaysDark ? 0xF4A6A3 : 0x9E2A2B, 0xF4A6A3)
        dangerSoft = Self.pair(alwaysDark ? 0x472D35 : 0xF9EAE8, 0x472D35)
    }

    /// 墨池：宣纸白、墨色线、朱砂印。
    private static let ink = Self(
        bg: pair(0xF7F4EC, 0x171614), surface: pair(0xFCFBF6, 0x1E1D1A),
        surface2: pair(0xEDEAE0, 0x2A2824), surfaceSunken: pair(0xE9E5DA, 0x100F0E),
        ink: pair(0x1B1A17, 0xF2EFE6), ink2: pair(0x45423B, 0xD0CBBF), ink3: pair(0x6B675E, 0xA9A498),
        line: pair(0xC9C4B4, 0x4A473F), accent: pair(0xB23A2E, 0xE87B6B),
        accentSoft: pair(0xF3E4DF, 0x3B2622), onAccent: pair(0xFFF8F2, 0x2A1512))

    /// 坐标纸：白纸、墨线、蓝晒强调色。
    private static let grid = Self(
        bg: pair(0xF4F4F1, 0x0E0E0D), surface: pair(0xFFFFFF, 0x171716),
        surface2: pair(0xE7E7E2, 0x232321), surfaceSunken: pair(0xDCDCD6, 0x070707),
        ink: pair(0x111111, 0xF5F5F0), ink2: pair(0x333333, 0xD2D2CB), ink3: pair(0x55554F, 0xA8A8A0),
        line: pair(0x111111, 0x5A5A55), accent: pair(0x0B4BD6, 0x7FA8FF),
        accentSoft: pair(0xDCE5FB, 0x1E2A44), onAccent: pair(0xFFFFFF, 0x0A1428))

    /// 极光仪表：夜间驾驶舱，薄荷青发光。
    private static let aurora = Self(
        bg: Color(hex: 0x0B1220), surface: Color(hex: 0x111B2E), surface2: Color(hex: 0x18263E), surfaceSunken: Color(hex: 0x070C16),
        ink: Color(hex: 0xEAF6FF), ink2: Color(hex: 0xC4DBEE), ink3: Color(hex: 0x9FB9CF), line: Color(hex: 0x2C4160),
        accent: Color(hex: 0x4FE3C1), accentSoft: Color(hex: 0x143A3A), onAccent: Color(hex: 0x04231F), alwaysDark: true)

    /// 暖陶手账：奶油纸、杏色卡、砖红贴纸。
    private static let journal = Self(
        bg: pair(0xFFF7EC, 0x221A16), surface: pair(0xFFFCF6, 0x2B211C),
        surface2: pair(0xF9EDDD, 0x382B24), surfaceSunken: pair(0xF2E4D0, 0x18120F),
        ink: pair(0x3A2A22, 0xFBEDE0), ink2: pair(0x5E4A40, 0xE0CBBB), ink3: pair(0x7C665A, 0xC3AC9B),
        line: pair(0xE2CDB6, 0x5A463B), accent: pair(0xA53E28, 0xF0A184),
        accentSoft: pair(0xFBE9E1, 0x4A2F26), onAccent: pair(0xFFF9F3, 0x2A1711))

    static func palette(for direction: AppThemeDirection) -> Self {
        switch direction {
        case .ink: ink
        case .grid: grid
        case .aurora: aurora
        case .journal: journal
        }
    }
}

// MARK: - 方向结构：卡片、按钮、字族、播放器、导航

/// 卡片与表面处理：发丝线 / 粗框硬阴影 / 发光玻璃 / 柔和填充。
enum ThemeCardStyle { case hairline, gridBlock, glowGlass, softFill }
/// 按钮处理：直角 / 方块硬阴影 / 发光胶囊 / 圆润胶囊。
enum ThemeButtonShape { case square, block, capsule, pill }
/// 标题字族：宋体 / 粗黑体 / 圆体 / 楷体。
enum ThemeDisplayFont { case serif, sansHeavy, rounded, kai }
/// 播放器布局：居中封面 / 左封右信息 / 沉浸封面 / 卡片堆叠。
enum ThemePlayerLayout { case centered, split, immersive, stacked }
/// 导航与工具栏：透明 / 粗线 / 发光 / 柔影。
enum ThemeChromeStyle { case transparent, ruled, glow, soft }

struct ThemeMetrics {
    let radius, heroRadius, buttonRadius, radiusField, radiusSmall, radiusPill, buttonRadiusSmall: CGFloat
    let coverMin, coverMax, coverWidthMultiplier, inset, insetCompact, cardInset, sectionSpacing: CGFloat
    let hairline, rule, ruleMedium, ruleHeavy, progressHeight, mastheadTracking: CGFloat
    let space1: CGFloat = 4, space2: CGFloat = 8, space3: CGFloat = 12, space4: CGFloat = 16
    let space5: CGFloat = 24, space6: CGFloat = 32, space7: CGFloat = 48
    let rowMinHeight: CGFloat = 52, pageWidth: CGFloat = 720, buttonHeight: CGFloat = 50
    let iconButtonSize: CGFloat = 44, sealDotSize: CGFloat = 6
    let pressedOpacity: CGFloat = 0.88, disabledOpacity: CGFloat = 0.4
    /// 播放键直径：播放器的间隔、按钮与命中区三处共用同一个值，播放键才能保持居中。
    let playKeySize: CGFloat = 72

    let card: ThemeCardStyle
    let button: ThemeButtonShape
    let display: ThemeDisplayFont
    let player: ThemePlayerLayout
    let chrome: ThemeChromeStyle
    /// 坐标纸方向的硬阴影偏移。
    let hardShadow: CGFloat
    /// 手账方向的柔影半径。
    let softShadow: CGFloat
    /// 极光方向的发光半径。
    let glow: CGFloat
    /// 跟读高亮的左侧标记宽度。
    let markerWidth: CGFloat
    /// 阅读页版心内边距（只影响版心留白，不改用户字号与行距偏好）。
    let pageInset: CGFloat

    init(radius: CGFloat, heroRadius: CGFloat, buttonRadius: CGFloat, radiusField: CGFloat,
         radiusSmall: CGFloat, radiusPill: CGFloat, buttonRadiusSmall: CGFloat,
         coverMin: CGFloat, coverMax: CGFloat, coverWidthMultiplier: CGFloat,
         inset: CGFloat, insetCompact: CGFloat, cardInset: CGFloat, sectionSpacing: CGFloat,
         hairline: CGFloat, rule: CGFloat, ruleMedium: CGFloat, ruleHeavy: CGFloat,
         progressHeight: CGFloat, mastheadTracking: CGFloat,
         card: ThemeCardStyle, button: ThemeButtonShape, display: ThemeDisplayFont,
         player: ThemePlayerLayout, chrome: ThemeChromeStyle,
         hardShadow: CGFloat, softShadow: CGFloat, glow: CGFloat,
         markerWidth: CGFloat, pageInset: CGFloat) {
        self.radius = radius; self.heroRadius = heroRadius; self.buttonRadius = buttonRadius
        self.radiusField = radiusField; self.radiusSmall = radiusSmall; self.radiusPill = radiusPill
        self.buttonRadiusSmall = buttonRadiusSmall
        self.coverMin = coverMin; self.coverMax = coverMax; self.coverWidthMultiplier = coverWidthMultiplier
        self.inset = inset; self.insetCompact = insetCompact; self.cardInset = cardInset
        self.sectionSpacing = sectionSpacing
        self.hairline = hairline; self.rule = rule; self.ruleMedium = ruleMedium; self.ruleHeavy = ruleHeavy
        self.progressHeight = progressHeight; self.mastheadTracking = mastheadTracking
        self.card = card; self.button = button; self.display = display
        self.player = player; self.chrome = chrome
        self.hardShadow = hardShadow; self.softShadow = softShadow; self.glow = glow
        self.markerWidth = markerWidth; self.pageInset = pageInset
    }

    static func metrics(for direction: AppThemeDirection) -> Self {
        switch direction {
        case .ink:
            // 墨池：直角、发丝线、宽留白。
            return Self(radius: 2, heroRadius: 2, buttonRadius: 2, radiusField: 2, radiusSmall: 1,
                        radiusPill: 2, buttonRadiusSmall: 1,
                        coverMin: 0, coverMax: 1, coverWidthMultiplier: 0.01,
                        inset: 28, insetCompact: 22, cardInset: 24, sectionSpacing: 40,
                        hairline: 0.5, rule: 0.75, ruleMedium: 1.5, ruleHeavy: 3,
                        progressHeight: 2, mastheadTracking: 3.2,
                        card: .hairline, button: .square, display: .serif, player: .centered, chrome: .transparent,
                        hardShadow: 0, softShadow: 0, glow: 0, markerWidth: 4, pageInset: 30)
        case .grid:
            // 坐标纸：零圆角、粗线、硬阴影、紧凑间距。
            return Self(radius: 0, heroRadius: 0, buttonRadius: 0, radiusField: 0, radiusSmall: 0,
                        radiusPill: 0, buttonRadiusSmall: 0,
                        coverMin: 0, coverMax: 0, coverWidthMultiplier: 0,
                        inset: 20, insetCompact: 16, cardInset: 18, sectionSpacing: 28,
                        hairline: 1, rule: 1, ruleMedium: 2, ruleHeavy: 3,
                        progressHeight: 6, mastheadTracking: 2.4,
                        card: .gridBlock, button: .block, display: .sansHeavy, player: .split, chrome: .ruled,
                        hardShadow: 4, softShadow: 0, glow: 0, markerWidth: 3, pageInset: 24)
        case .aurora:
            // 极光仪表：大圆角、胶囊、发光描边。
            return Self(radius: 22, heroRadius: 28, buttonRadius: 26, radiusField: 18, radiusSmall: 14,
                        radiusPill: 26, buttonRadiusSmall: 18,
                        coverMin: 6, coverMax: 14, coverWidthMultiplier: 0.06,
                        inset: 24, insetCompact: 18, cardInset: 20, sectionSpacing: 32,
                        hairline: 0.5, rule: 1, ruleMedium: 1.5, ruleHeavy: 2,
                        progressHeight: 4, mastheadTracking: 2.0,
                        card: .glowGlass, button: .capsule, display: .rounded, player: .immersive, chrome: .glow,
                        hardShadow: 0, softShadow: 0, glow: 14, markerWidth: 3, pageInset: 26)
        case .journal:
            // 暖陶手账：大圆角、柔和填充、柔影。
            return Self(radius: 20, heroRadius: 26, buttonRadius: 20, radiusField: 16, radiusSmall: 12,
                        radiusPill: 20, buttonRadiusSmall: 14,
                        coverMin: 4, coverMax: 10, coverWidthMultiplier: 0.05,
                        inset: 24, insetCompact: 18, cardInset: 20, sectionSpacing: 30,
                        hairline: 0.5, rule: 1, ruleMedium: 1.5, ruleHeavy: 2.5,
                        progressHeight: 6, mastheadTracking: 1.2,
                        card: .softFill, button: .pill, display: .kai, player: .stacked, chrome: .soft,
                        hardShadow: 0, softShadow: 12, glow: 0, markerWidth: 5, pageInset: 26)
        }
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

    static var space1: CGFloat { metrics.space1 }
    static var space2: CGFloat { metrics.space2 }
    static var space3: CGFloat { metrics.space3 }
    static var space4: CGFloat { metrics.space4 }
    static var space5: CGFloat { metrics.space5 }
    static var space6: CGFloat { metrics.space6 }
    static var space7: CGFloat { metrics.space7 }
    static var inset: CGFloat { metrics.inset }
    static var insetCompact: CGFloat { metrics.insetCompact }
    static var cardInset: CGFloat { metrics.cardInset }
    static var rowMinHeight: CGFloat { metrics.rowMinHeight }
    static var sectionSpacing: CGFloat { metrics.sectionSpacing }
    static var pageWidth: CGFloat { metrics.pageWidth }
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
    static var buttonHeight: CGFloat { metrics.buttonHeight }
    static var iconButtonSize: CGFloat { metrics.iconButtonSize }
    static var hairline: CGFloat { metrics.hairline }
    static var progressHeight: CGFloat { metrics.progressHeight }
    static var sealDotSize: CGFloat { metrics.sealDotSize }
    static var mastheadTracking: CGFloat { metrics.mastheadTracking }
    static var pressedOpacity: Double { Double(metrics.pressedOpacity) }
    static var disabledOpacity: Double { Double(metrics.disabledOpacity) }
    static var ruleHeavy: CGFloat { metrics.ruleHeavy }
    static var ruleMedium: CGFloat { metrics.ruleMedium }
    static var rule: CGFloat { metrics.rule }

    // MARK: - 方向结构

    static var cardStyle: ThemeCardStyle { metrics.card }
    static var buttonShape: ThemeButtonShape { metrics.button }
    static var displayFont: ThemeDisplayFont { metrics.display }
    static var playerLayout: ThemePlayerLayout { metrics.player }
    static var chromeStyle: ThemeChromeStyle { metrics.chrome }
    static var hardShadow: CGFloat { metrics.hardShadow }
    static var softShadow: CGFloat { metrics.softShadow }
    static var glow: CGFloat { metrics.glow }
    static var markerWidth: CGFloat { metrics.markerWidth }
    static var pageInset: CGFloat { metrics.pageInset }
    static var playKeySize: CGFloat { metrics.playKeySize }
    /// 播放键形状随方向走；直径固定，播放器里的居中关系才不会变。
    static var playKeyShape: AnyShape {
        switch metrics.button {
        case .square: return AnyShape(RoundedRectangle(cornerRadius: metrics.buttonRadius, style: .continuous))
        case .block: return AnyShape(RoundedRectangle(cornerRadius: 0, style: .continuous))
        case .capsule: return AnyShape(Circle())
        case .pill: return AnyShape(RoundedRectangle(cornerRadius: metrics.radius, style: .continuous))
        }
    }

    /// 系统文本样式的方向化等价物：保留 Dynamic Type 缩放，字族与字重随方向走。
    static func text(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        switch AppThemeDirection.current {
        case .aurora: return .system(style, design: .rounded, weight: weight)
        case .ink, .grid, .journal: return .system(style, design: .default, weight: weight)
        }
    }

    // MARK: - 动效

    static let pressSpring = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let pressAnimation = Animation.easeOut(duration: 0.2)
    static let smoothSpring = pressSpring

    // MARK: - 字体：界面使用系统字体；宋体用于书名、摘句与正文偏好

    static let serifName = "NotoSerifCJKsc-Regular"
    static let kaiName = "LXGWWenKaiLite-Regular"
    /// 宋体只用于内容（书名、摘句、正文偏好），不随界面方向改。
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
    /// 极光仪表改用圆体，其余三套保持标准系统体，靠标题字族与字距区分。
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch AppThemeDirection.current {
        case .aurora: return .system(size: size, weight: weight, design: .rounded)
        case .ink, .grid, .journal: return .system(size: size, weight: weight)
        }
    }
    /// Font 不承载 tracking；配合 .mastheadStyle() 应用完整眉题样式。
    static var masthead: Font {
        switch AppThemeDirection.current {
        case .ink: return .custom(serifName, size: 12, relativeTo: .caption)
        case .journal: return .custom(kaiName, size: 12, relativeTo: .caption)
        case .grid: return .system(size: scaled(11, .caption), weight: .bold)
        case .aurora: return .system(size: scaled(11, .caption), weight: .semibold, design: .rounded)
        }
    }
    /// 标题字族随方向走：墨池宋体、坐标纸粗黑体、极光圆体、手账楷体。
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        switch AppThemeDirection.current {
        case .ink: return .custom(serifName, size: size, relativeTo: style)
        case .journal: return .custom(kaiName, size: size, relativeTo: style)
        case .grid: return .system(size: scaled(size, style), weight: .heavy)
        case .aurora: return .system(size: scaled(size, style), weight: .semibold, design: .rounded)
        }
    }
    /// 系统字族没有 relativeTo：按同一文本样式换算，保持 Dynamic Type 缩放。
    private static func scaled(_ size: CGFloat, _ style: Font.TextStyle) -> CGFloat {
        UIFontMetrics(forTextStyle: style.uiTextStyle).scaledValue(for: size)
    }
    static var kicker: Font { masthead }
    static func headline(_ size: CGFloat) -> Font { display(size, relativeTo: .title) }

    // MARK: - 无图书籍的低饱和封面（真实书封始终优先）

    static func coverColor(_ color: String) -> Color { Color(uiColor: coverUIColor(color)) }
    /// 无图书封随主题着色，保留同一本书的颜色分组。
    static func coverUIColor(_ color: String) -> UIColor {
        let tones: (red: UInt32, gold: UInt32, neutral: UInt32) = switch AppThemeDirection.current {
        case .ink: (0xD9A79C, 0xDDD2B4, 0xC6C2B4)
        case .grid: (0xD6D6D0, 0xE4E2D8, 0xCFCFC8)
        case .aurora: (0xD98CA8, 0x9BE8D2, 0x8FB8D6)
        case .journal: (0xE8B49C, 0xEDD8A8, 0xD8C9B8)
        }
        switch color {
        case "red", "vermilion": return UIColor(hex: tones.red)
        case "gold", "cream": return UIColor(hex: tones.gold)
        default: return UIColor(hex: tones.neutral)
        }
    }
    static func coverForeground(_ color: String) -> Color { Color(hex: 0x232340) }

    /// 纯色色块（保留渐变签名，便于沿用调用处）。
    static func coverGradient(_ color: String) -> LinearGradient {
        LinearGradient(colors: [coverColor(color), coverColor(color)], startPoint: .top, endPoint: .bottom)
    }
    static func coverGradient(_ base: UIColor, depth: CGFloat = 1) -> LinearGradient {
        let c = Color(uiColor: base.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
        return LinearGradient(colors: [c, c], startPoint: .top, endPoint: .bottom)
    }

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
        // 卡片表面随方向走：墨池只留一道发丝线，坐标纸粗框硬阴影，极光发光玻璃，手账柔和填充。
        modifier(ThemeSurface(cornerRadius: cornerRadius))
    }

    /// 瑞士分栏：上方发丝线，内容直接落在纸面上。
    func columnRule(_ height: CGFloat = 1) -> some View {
        self.overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: height).accessibilityHidden(true) }
    }

    /// 默认纸面无柔影；保留调用点兼容。
    func softCardShadow() -> some View { modifier(SoftCardShadow()) }

    func floatingPanel(cornerRadius: CGFloat = Theme.radius) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self.glassSurface(in: shape)
            .modifier(ThemePanelEdge(shape: AnyShape(shape)))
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
        self.background { Theme.bg.ignoresSafeArea() }
    }

    /// 跟读：底色与竖条共同标记当前句，不只依赖颜色；竖条宽度与外框随方向走。
    func markerHighlight() -> some View {
        self
            .foregroundStyle(Theme.ink)
            .padding(.leading, 20).padding(.trailing, 16)
            .padding(.vertical, 16)
            .background(Theme.readingHighlight)
            .overlay(alignment: .leading) {
                Rectangle().fill(Theme.clay)
                    .frame(width: Theme.markerWidth)
                    .accessibilityHidden(true)
            }
            .modifier(ThemeMarkerSkin())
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

private extension Font.TextStyle {
    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .body: return .body
        case .callout: return .callout
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        @unknown default: return .body
        }
    }
}

// MARK: - 方向表面、按钮与标记

/// 卡片表面：发丝线 / 粗框硬阴影 / 发光玻璃 / 柔和填充。
struct ThemeSurface: ViewModifier {
    var cornerRadius: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        switch Theme.cardStyle {
        case .hairline:
            content.overlay(alignment: .top) { InkRule(height: Theme.hairline) }
        case .gridBlock:
            content
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.ink, lineWidth: Theme.ruleMedium)
                }
                .background(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Theme.ink)
                        .offset(x: Theme.hardShadow, y: Theme.hardShadow)
                }
        case .glowGlass:
            content
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.45), lineWidth: Theme.rule)
                }
                .shadow(color: Theme.accent.opacity(0.22), radius: Theme.glow, x: 0, y: 0)
        case .softFill:
            content
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.line, lineWidth: Theme.rule)
                }
                .shadow(color: Color.black.opacity(0.08), radius: Theme.softShadow, x: 0, y: 4)
        }
    }
}

/// 浮层描边与投影：弹层、菜单、面板共用，随方向走。
struct ThemePanelEdge: ViewModifier {
    var shape: AnyShape
    @ViewBuilder func body(content: Content) -> some View {
        switch Theme.cardStyle {
        case .hairline:
            content.overlay { shape.stroke(Theme.line, lineWidth: Theme.hairline) }
        case .gridBlock:
            content.overlay { shape.stroke(Theme.ink, lineWidth: Theme.ruleMedium) }
        case .glowGlass:
            content.overlay { shape.stroke(Theme.accent.opacity(0.45), lineWidth: Theme.rule) }
                .shadow(color: Theme.accent.opacity(0.25), radius: Theme.glow, x: 0, y: 0)
        case .softFill:
            content.overlay { shape.stroke(Theme.line, lineWidth: Theme.rule) }
                .shadow(color: Color.black.opacity(0.10), radius: Theme.softShadow, x: 0, y: 4)
        }
    }
}

/// 按钮皮肤：直角无装饰 / 方块硬阴影 / 发光胶囊 / 圆润柔影。
struct ThemeButtonSkin: ViewModifier {
    var filled: Bool
    var cornerRadius: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        switch Theme.buttonShape {
        case .square:
            content
        case .block:
            content
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.ink, lineWidth: Theme.ruleMedium)
                }
                .background(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Theme.ink)
                        .offset(x: Theme.hardShadow, y: Theme.hardShadow)
                }
        case .capsule:
            content.shadow(color: Theme.accent.opacity(filled ? 0.45 : 0), radius: Theme.glow, x: 0, y: 0)
        case .pill:
            content.shadow(color: Color.black.opacity(filled ? 0.12 : 0), radius: Theme.softShadow * 0.5, x: 0, y: 3)
        }
    }
}

/// 进度条皮肤：坐标纸加粗框，极光与手账收圆角并带光晕/柔影。
struct ThemeProgressSkin: ViewModifier {
    var height: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        switch Theme.cardStyle {
        case .hairline:
            content
        case .gridBlock:
            content.overlay { Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.rule) }
        case .glowGlass:
            content.clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
                .shadow(color: Theme.accent.opacity(0.35), radius: Theme.glow * 0.4, x: 0, y: 0)
        case .softFill:
            content.clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
        }
    }
}

/// 封面描边：坐标纸墨线粗框、极光发光描边、手账细线、墨池不描边。
struct ThemeCoverEdge: ViewModifier {
    var cornerRadius: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        switch Theme.cardStyle {
        case .hairline:
            content
        case .gridBlock:
            content.overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.ink, lineWidth: Theme.ruleMedium)
            }
        case .glowGlass:
            content.overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.55), lineWidth: Theme.rule)
            }
        case .softFill:
            content.overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: Theme.rule)
            }
        }
    }
}

/// 跟读高亮皮肤：坐标纸加墨框，极光加发光下划线，手账收圆角。
struct ThemeMarkerSkin: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        switch Theme.cardStyle {
        case .hairline:
            content
        case .gridBlock:
            content.overlay { Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.ruleMedium) }
        case .glowGlass:
            content.overlay(alignment: .bottom) {
                Rectangle().fill(Theme.accent).frame(height: Theme.ruleMedium).accessibilityHidden(true)
            }
        case .softFill:
            content.clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
        }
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
    /// 自带封面图的平均色：让渐变底与真实封面同色系。
    var averageColor: UIColor? {
        guard let input = CIImage(image: self) else { return nil }
        let extent = CIVector(x: input.extent.minX, y: input.extent.minY, z: input.extent.width, w: input.extent.height)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: input, kCIInputExtentKey: extent]),
              let output = filter.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: kCFNull as Any]).render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

// MARK: - 图标（SF Symbol 命名集中）

/// 全 App 同一功能只用一个 SF Symbol，界面里不直接写符号名。
/// 状态型图标反映「当前状态」（如书签已加、书籍已隐藏、应用锁已开）；
/// 动作触发型图标反映「点击后执行的动作」（如日夜切换、播放/暂停、试听/停止）。
enum Icon {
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
    func body(content: Content) -> some View { content }
}

private struct FloatingPanelShadow: ViewModifier {
    func body(content: Content) -> some View { content }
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
        .overlay {
            if Theme.cardStyle == .gridBlock {
                RoundedRectangle(cornerRadius: Theme.radiusPill, style: .continuous)
                    .strokeBorder(Theme.ink, lineWidth: Theme.rule)
            }
        }
    }
}

// MARK: - 按钮（主块实底 + 高对比字；形状与阴影随方向走）

/// 主按钮采用与界面外观对应的高对比实底。
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = Theme.buttonHeight
    var fill: Color = Theme.clay
    var foreground: Color = Theme.onClay
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.sans(15, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(foreground)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            .modifier(ThemeButtonSkin(filled: true, cornerRadius: Theme.buttonRadius))
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .contentShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = Theme.buttonHeight
    var emphasized = false
    private var strokeColor: Color {
        switch Theme.buttonShape {
        case .block: return Theme.ink
        case .capsule: return Theme.accent.opacity(0.6)
        case .square, .pill: return emphasized ? Theme.clay : Theme.line
        }
    }
    private var strokeWidth: CGFloat { Theme.buttonShape == .block ? Theme.ruleMedium : Theme.rule }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.sans(15, weight: .medium))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(emphasized ? Theme.accent : Theme.ink)
            .background(emphasized ? Theme.accentSoft : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: strokeWidth)
            }
            .modifier(ThemeButtonSkin(filled: false, cornerRadius: Theme.buttonRadius))
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .contentShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

struct GlassSkin: ViewModifier {
    var interactive = false
    var shape: AnyShape = AnyShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    func body(content: Content) -> some View {
        // 手账方向的浮层用柔和填充色，其余方向用表面色。
        content.background(Theme.cardStyle == .softFill ? Theme.surface2 : Theme.surface, in: shape)
    }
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
        .font(Theme.sans(14, weight: selected ? .semibold : .regular))
        .foregroundStyle(selected ? Theme.onClay : Theme.ink)
        .padding(.horizontal, Theme.space3)
        .frame(minHeight: Theme.iconButtonSize)
        .background(selected ? Theme.clay : Theme.surface, in: shape)
        .overlay { shape.strokeBorder(selected ? Theme.accent : Theme.line, lineWidth: Theme.rule) }
        .modifier(ThemeButtonSkin(filled: selected, cornerRadius: Theme.radiusPill))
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
    static func light() { if GeneralSettings.hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func selection() { if GeneralSettings.hapticsEnabled { UISelectionFeedbackGenerator().selectionChanged() } }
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

/// 历史线条组件现在只绘制中性分隔线。
struct InkRule: View {
    var height: CGFloat = Theme.rule
    var color: Color = Theme.line
    var body: some View { Rectangle().fill(color).frame(height: height).accessibilityHidden(true) }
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
            if rule { InkRule(height: Theme.hairline) }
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
                            Rectangle().fill(Theme.clay).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text(L(kicker).localUppercased).foregroundStyle(Theme.accent)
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
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(track)
                Rectangle().fill(tint).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: height)
        .modifier(ThemeProgressSkin(height: height))
        .accessibilityElement()
        .accessibilityLabel("进度")
        .accessibilityValue("\(Int((value * 100).rounded()))%")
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
                slipPlaceholder(fg)
            }
        }
        .animation(Theme.pressAnimation, value: image != nil)
        .respectReducedMotion()
        // 封面是固定比例的书籍图像；可缩放的完整书名由外部标题及无障碍标签提供。
        .dynamicTypeSize(.medium)
        .frame(width: width, height: width / 0.75)
        .clipShape(RoundedRectangle(cornerRadius: Theme.coverRadius(width), style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("《\(title)》封面")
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
    var body: some View {
        if let symbol {
            Button(action: action) {
                ZStack {
                    Theme.playKeyShape.fill(Theme.clay)
                    if loading { ProgressView().tint(Theme.onClay) }
                    else { ThemeIcon(symbol: symbol, size: 28).foregroundStyle(Theme.onClay) }
                }
                .frame(width: Theme.playKeySize, height: Theme.playKeySize)
                .contentShape(Theme.playKeyShape)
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
        .glassSurface(in: AnyShape(SheetTopShape()))
        .modifier(ThemePanelEdge(shape: AnyShape(SheetTopShape())))
        .clipShape(SheetTopShape())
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
            if state == .empty || state == .error { ThemeEmptyArtView(size: 88) }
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
    case ink, grid, aurora, journal

    static let storageKey = "reader.paper"
    static let alwaysLightKey = "study.paperAlwaysLight"
    static let followTheme = "theme"

    /// 旧纸色与更早的偏好键迁移表：用户已选的纸色不会丢。
    private static let legacy: [String: Self] = [
        "terracotta": .journal, "sakura": .journal, "paper": .journal, "ancient": .journal, "white": .journal,
        "moss": .ink, "mist": .ink, "sky": .ink,
        "press": .grid, "manga": .grid, "eink": .grid,
        "night": .aurora, "witch": .aurora, "orbit": .aurora, "blue": .aurora,
    ]

    init(storedValue: String) {
        if let mapped = Self.legacy[storedValue] { self = mapped; return }
        self = Self(rawValue: storedValue) ?? Self(rawValue: AppThemeDirection.current.rawValue) ?? .ink
    }

    var id: String { rawValue }

    var name: String { AppThemeDirection(storedValue: rawValue).directionTitle }

    struct Palette: Equatable {
        let background: UInt32
        let foreground: UInt32
        let secondary: UInt32
        let highlight: UInt32
        let accent: UInt32
        let isDark: Bool
    }

    var dark: Bool { AppThemeDirection(rawValue: rawValue)?.forcesDarkAppearance == true }

    /// 原生正文和 Readium 使用相同的纸面、文字与跟读颜色。
    func resolve(darkAppearance: Bool, alwaysLight: Bool) -> Palette {
        let isDark = dark || (darkAppearance && !alwaysLight)
        let values: (background: UInt32, foreground: UInt32, secondary: UInt32, highlight: UInt32, accent: UInt32) =
            switch (self, isDark) {
            case (.ink, false): (0xF8F5ED, 0x1B1A17, 0x5F5B52, 0xEDE7DA, 0xB23A2E)
            case (.ink, true): (0x191816, 0xEFEBE1, 0xB3AE9F, 0x33302A, 0xE87B6B)
            case (.grid, false): (0xFFFFFF, 0x111111, 0x55554F, 0xE7E7E2, 0x0B4BD6)
            case (.grid, true): (0x121211, 0xF5F5F0, 0xB5B5AD, 0x2A2A28, 0x7FA8FF)
            case (.aurora, _): (0x0B1220, 0xEAF6FF, 0x9FB9CF, 0x18263E, 0x4FE3C1)
            case (.journal, false): (0xFFF9F0, 0x3A2A22, 0x6E594E, 0xFBE9E1, 0xA53E28)
            case (.journal, true): (0x241B17, 0xFBEDE0, 0xC3AC9B, 0x4A2F26, 0xF0A184)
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
        ThemeSignature { heading }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: Theme.space2) {
            if let eyebrow {
                HStack(spacing: 6) {
                    Rectangle().fill(Theme.clay).frame(width: 7, height: 7).accessibilityHidden(true)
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

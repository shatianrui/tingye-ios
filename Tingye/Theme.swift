import SwiftUI
import UIKit
import CoreImage

enum AppThemeDirection: String, CaseIterable, Identifiable {
    case terracotta, moss, press, night
    case letterpress, beeswaxRoom, cyanotype, grapeGallery
    case pineWorkshop, terracottaSteps, mintGallery, deepSpaceRadio
    var id: String { rawValue }
    var directionTitle: String {
        switch self {
        case .terracotta: "赤陶书刊"
        case .moss: "苔庭"
        case .press: "铅字"
        case .night: "夜航"
        case .letterpress: "活字刊"
        case .beeswaxRoom: "琥珀书房"
        case .cyanotype: "蓝晒典藏"
        case .terracottaSteps: "暖陶辑"
        case .mintGallery: "晨雾琉璃"
        case .grapeGallery: "暮色画廊"
        case .pineWorkshop: "青松茶室"
        case .deepSpaceRadio: "星轨电台"
        }
    }

    static let storageKey = "app.uiDirection"
    static let defaultDirection: Self = .terracotta

    init(storedValue: String?) {
        switch storedValue {
        case "warmPaper", "editorial": self = .terracotta
        case "teaSmoke": self = .moss
        case "systemClear", "moonWhite": self = .press
        case "nightInkGold", "pineSoot", "oledCyan": self = .night
        case "sakura": self = .letterpress
        case "manga": self = .beeswaxRoom
        case "witch": self = .cyanotype
        case "film": self = .grapeGallery
        case "porcelain": self = .pineWorkshop
        case "orbit": self = .terracottaSteps
        case "glass": self = .mintGallery
        case "pixel": self = .deepSpaceRadio
        default: self = storedValue.flatMap(Self.init(rawValue:)) ?? Self.defaultDirection
        }
    }

    static var current: Self { Self(storedValue: UserDefaults.standard.string(forKey: storageKey)) }

    var forcesDarkAppearance: Bool { self == .night }

    static let essentials: [Self] = [.terracotta, .moss, .press, .night]
    static let collection: [Self] = [.letterpress, .beeswaxRoom, .cyanotype, .grapeGallery, .pineWorkshop, .terracottaSteps, .mintGallery, .deepSpaceRadio]

    var collectionIndex: Int? { Self.collection.firstIndex(of: self).map { $0 + 1 } }
    var collectionTag: String {
        switch self {
        case .letterpress: "Letterpress Atelier"
        case .beeswaxRoom: "Amber Study"
        case .cyanotype: "Cyanotype Herbarium"
        case .terracottaSteps: "Anthropic Editorial"
        case .mintGallery: "Frosted Celadon Glass"
        case .grapeGallery: "Velvet Salon"
        case .pineWorkshop: "Kyoto Pine Pavilion"
        case .deepSpaceRadio: "Midnight Observatory"
        default: ""
        }
    }
    var collectionDescription: String {
        switch self {
        case .letterpress: "棉纸报头 · 朱砂印章"
        case .beeswaxRoom: "暖烛柔光 · 拉丝金匣"
        case .cyanotype: "普鲁士蓝 · 标本索引"
        case .terracottaSteps: "暖燕麦纸 · 克制陶土"
        case .mintGallery: "晨雾磨砂 · 液态琉璃"
        case .grapeGallery: "珠光粉瓷 · 丝绒深紫"
        case .pineWorkshop: "深松漆面 · 青瓷禅意"
        case .deepSpaceRadio: "OLED 星轨 · 紫金声学"
        default: ""
        }
    }
    var brandEyebrow: String {
        switch self {
        case .letterpress: "TINGYE · 活字刊 NO.01"
        case .beeswaxRoom: "TINGYE · 琥珀书房"
        case .cyanotype: "TINGYE · CYANOTYPE 03"
        case .grapeGallery: "TINGYE · 暮色画廊"
        case .pineWorkshop: "TINGYE · 青松茶室"
        case .terracottaSteps: "TINGYE · 暖陶辑"
        case .mintGallery: "TINGYE · 晨雾琉璃"
        case .deepSpaceRadio: "TINGYE · FM 08"
        default: "TINGYE · LIBRARY"
        }
    }

    var previewColorScheme: ColorScheme {
        [.beeswaxRoom, .pineWorkshop, .deepSpaceRadio].contains(self) ? .dark : .light
    }
}

struct ThemeBrandEmblem: View {
    let theme: AppThemeDirection
    var size: CGFloat = 11

    @ViewBuilder var body: some View {
        let palette = ThemePalette.palette(for: theme)
        Group {
            switch theme {
            case .letterpress:
                Rectangle().fill(palette.accent).frame(width: size * 0.72, height: size * 0.72)
            case .beeswaxRoom:
                Rectangle().fill(palette.accent)
                    .frame(width: size * 0.68, height: size * 0.68)
                    .rotationEffect(.degrees(45))
                    .shadow(color: palette.accent.opacity(0.45), radius: 3)
            case .cyanotype:
                ZStack {
                    RoundedRectangle(cornerRadius: 2).fill(palette.accent)
                    RoundedRectangle(cornerRadius: 1).strokeBorder(palette.onClay, lineWidth: 1).padding(2.5)
                }
                .frame(width: size * 1.15, height: size * 1.15)
            case .grapeGallery:
                Image(systemName: "diamond.fill")
                    .font(.system(size: size * 0.9, weight: .semibold))
                    .foregroundStyle(palette.accent)
            case .pineWorkshop:
                Image(systemName: "leaf")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(palette.accent)
            case .terracottaSteps:
                Image(systemName: "sparkle")
                    .font(.system(size: size * 1.05, weight: .semibold))
                    .foregroundStyle(palette.accent)
            case .mintGallery:
                ZStack {
                    Circle().fill(palette.accentSoft)
                    Image(systemName: "drop.fill")
                        .font(.system(size: size * 0.62, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                .frame(width: size * 1.35, height: size * 1.35)
            case .deepSpaceRadio:
                ZStack {
                    Circle().strokeBorder(palette.accent.opacity(0.55), lineWidth: 1)
                    Circle().fill(palette.accent).frame(width: size * 0.48, height: size * 0.48)
                }
                .frame(width: size * 1.25, height: size * 1.25)
            default:
                Rectangle().fill(palette.accent).frame(width: 7, height: 7)
            }
        }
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

struct CyanotypeRegistrationMarks: View {
    var color: Color = Theme.line
    var inset: CGFloat = 5

    var body: some View {
        Canvas { context, size in
            let arm: CGFloat = 3.5
            let points = [
                CGPoint(x: inset, y: inset),
                CGPoint(x: size.width - inset, y: inset),
                CGPoint(x: inset, y: size.height - inset),
                CGPoint(x: size.width - inset, y: size.height - inset)
            ]
            var path = Path()
            for pt in points {
                path.move(to: CGPoint(x: pt.x - arm, y: pt.y))
                path.addLine(to: CGPoint(x: pt.x + arm, y: pt.y))
                path.move(to: CGPoint(x: pt.x, y: pt.y - arm))
                path.addLine(to: CGPoint(x: pt.x, y: pt.y + arm))
            }
            context.stroke(path, with: .color(color.opacity(0.65)), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct CollectionThemeBanner: View {
    let theme: AppThemeDirection

    var body: some View {
        let palette = ThemePalette.palette(for: theme)
        let metrics = ThemeMetrics.metrics(for: theme)
        let innerRadius = max(3, min(14, metrics.heroRadius * 0.72))
        let cover = RoundedRectangle(cornerRadius: min(4, max(2, metrics.radius * 0.25)), style: .continuous)
            .fill(theme == .cyanotype ? palette.surface : palette.accent)
            .frame(width: 28, height: 39)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill((theme == .cyanotype ? palette.accent : palette.onClay).opacity(0.55))
                    .frame(width: 1.5)
                    .padding(.vertical, 3)
            }
            .overlay {
                if theme == .cyanotype {
                    RoundedRectangle(cornerRadius: 2).strokeBorder(palette.accent, lineWidth: 1.5).padding(3)
                }
            }
        let ctaFill: Color = [.letterpress, .terracottaSteps, .deepSpaceRadio].contains(theme) ? palette.ink : palette.accent
        let lines = VStack(alignment: theme == .beeswaxRoom ? .center : .leading, spacing: 4) {
            Capsule().fill(theme == .cyanotype ? palette.onClay : palette.ink).frame(width: 36, height: 5)
            Capsule().fill((theme == .cyanotype ? palette.onClay : palette.ink2).opacity(0.75)).frame(width: 24, height: 3)
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: metrics.buttonRadius > 16 ? 99 : 2)
                    .fill(theme == .cyanotype ? palette.onClay : ctaFill)
                    .frame(width: 24, height: 7)
                RoundedRectangle(cornerRadius: metrics.buttonRadius > 16 ? 99 : 2)
                    .fill((theme == .cyanotype ? palette.onClay : palette.accent).opacity(0.28))
                    .frame(width: 14, height: 7)
            }
        }
        return ZStack {
            RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                .fill(theme == .cyanotype ? palette.accent : palette.bg)
            if theme == .beeswaxRoom {
                RadialGradient(colors: [palette.accent.opacity(0.32), .clear], center: .center, startRadius: 4, endRadius: 44)
                    .clipShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
            } else if theme == .mintGallery {
                LinearGradient(colors: [Color.white.opacity(0.65), palette.accentSoft.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
            } else if theme == .deepSpaceRadio {
                RadialGradient(colors: [palette.accent.opacity(0.26), .clear], center: .topTrailing, startRadius: 2, endRadius: 56)
                    .clipShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
            }
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    ThemeBrandEmblem(theme: theme, size: 7)
                    Capsule().fill((theme == .cyanotype ? palette.onClay : palette.ink3).opacity(0.45)).frame(width: 26, height: 2.5)
                    Spacer(minLength: 0)
                    Circle().fill((theme == .cyanotype ? palette.onClay : palette.accent).opacity(0.75)).frame(width: 5, height: 5)
                }
                if theme == .letterpress {
                    VStack(spacing: 1.5) {
                        Rectangle().fill(palette.line.opacity(0.7)).frame(height: 0.5)
                        Rectangle().fill(palette.line.opacity(0.7)).frame(height: 0.5)
                    }
                }
                HStack(spacing: 8) {
                    if [.letterpress, .cyanotype, .terracottaSteps, .mintGallery, .pineWorkshop].contains(theme) { cover }
                    lines
                    if theme != .beeswaxRoom { Spacer(minLength: 0) }
                    if [.grapeGallery, .deepSpaceRadio].contains(theme) {
                        cover.rotationEffect(.degrees(theme == .grapeGallery ? 6 : 0))
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: theme == .beeswaxRoom ? .center : .leading)
                .background(
                    (theme == .cyanotype ? palette.onClay.opacity(0.12) : palette.surface),
                    in: RoundedRectangle(cornerRadius: max(3, innerRadius - 3), style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: max(3, innerRadius - 3), style: .continuous)
                        .strokeBorder((theme == .cyanotype ? palette.onClay.opacity(0.32) : palette.line.opacity(0.45)), lineWidth: 0.75)
                }
            }
            .padding(7)
        }
        .frame(maxWidth: .infinity, minHeight: 86)
        .overlay {
            if theme == .cyanotype {
                CyanotypeRegistrationMarks(color: palette.onClay, inset: 4)
            } else if theme == .deepSpaceRadio {
                HStack {
                    Spacer()
                    ThemeSpectrumGlyph(active: true, color: palette.accent, secondary: palette.ink2)
                }
                .padding(.horizontal, 10).padding(.bottom, 6)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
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

    private static let terracotta = Self(
        bg: pair(0xF5F2EA, 0x271C19), surface: pair(0xFBF8F0, 0x33231F),
        surface2: pair(0xEBE5D8, 0x412C26), surfaceSunken: pair(0xE3DCD0, 0x1F1715),
        ink: pair(0x27231E, 0xF6E7D6), ink2: pair(0x474139, 0xDDC3B2), ink3: pair(0x645B4F, 0xC7A795),
        line: pair(0xD3CABC, 0x5B4037), accent: pair(0x813B30, 0xF3AA8E),
        accentSoft: pair(0xEFE2D8, 0x503329), onAccent: pair(0xFFF8F0, 0x301C16))

    private static let moss = Self(
        bg: pair(0xEDF2E8, 0x202C24), surface: pair(0xF3F5E9, 0x28372D),
        surface2: pair(0xDCE7D7, 0x32473A), surfaceSunken: pair(0xD5DFD0, 0x17221B),
        ink: pair(0x23362C, 0xE7F2E6), ink2: pair(0x3F5647, 0xC9DACB), ink3: pair(0x4F6555, 0xB5C9B8),
        line: pair(0xBBCBB8, 0x4B6553), accent: pair(0x345A45, 0xABD5B2),
        accentSoft: pair(0xDBE7D7, 0x374E3E), onAccent: pair(0xF6FAEF, 0x1A2A20))

    private static let press = Self(
        bg: pair(0xF6F5EF, 0x22211F), surface: pair(0xFFFEF8, 0x2B2A26),
        surface2: pair(0xEAE8DE, 0x383732), surfaceSunken: pair(0xDCDAD4, 0x191917),
        ink: pair(0x20201F, 0xF1EEE6), ink2: pair(0x403F3A, 0xD6D2C7), ink3: pair(0x56544E, 0xBBB8AD),
        line: pair(0xAAA69A, 0x5C594F), accent: pair(0x2B2925, 0xE7DDC2),
        accentSoft: pair(0xEAE8DE, 0x454236), onAccent: pair(0xFFFEF8, 0x25241F))

    private static let night = Self(
        bg: Color(UIColor(hex: 0x1E2B38)), surface: Color(UIColor(hex: 0x243343)),
        surface2: Color(UIColor(hex: 0x293B4C)), surfaceSunken: Color(UIColor(hex: 0x16212C)),
        ink: Color(UIColor(hex: 0xF4E9D6)), ink2: Color(UIColor(hex: 0xD9D9D4)), ink3: Color(UIColor(hex: 0xC0C5C9)),
        line: Color(UIColor(hex: 0x485666)), accent: Color(UIColor(hex: 0xECC681)),
        accentSoft: Color(UIColor(hex: 0x3A4450)), onAccent: Color(UIColor(hex: 0x2E2620)), alwaysDark: true)

    private static let letterpress = Self(
        bg: pair(0xF6F1E7, 0x1B1613), surface: pair(0xFCF9F2, 0x261F1B),
        surface2: pair(0xEBE3D3, 0x332A24), surfaceSunken: pair(0xF6F1E7, 0x1B1613),
        ink: pair(0x1E1916, 0xFAF0E2), ink2: pair(0x584D44, 0xD6C0A8), ink3: pair(0x584D44, 0xD6C0A8),
        line: pair(0x7E7263, 0x917E6D), accent: pair(0xA63120, 0xF49B7A),
        accentSoft: pair(0xEBE3D3, 0x332A24), onAccent: pair(0xFFF8F0, 0x29120B))

    private static let beeswaxRoom = Self(
        bg: pair(0xFBF3E4, 0x14100C), surface: pair(0xFFF9EE, 0x211A14),
        surface2: pair(0xF0E1C6, 0x2C231B), surfaceSunken: pair(0xFBF3E4, 0x14100C),
        ink: pair(0x2F2115, 0xF7EAD3), ink2: pair(0x644729, 0xC9B090), ink3: pair(0x644729, 0xC9B090),
        line: pair(0x826E54, 0x8F7A60), accent: pair(0x804D19, 0xE8AE5E),
        accentSoft: pair(0xF0E1C6, 0x2C231B), onAccent: pair(0xFFF8EB, 0x1F140B))

    private static let cyanotype = Self(
        bg: pair(0xF0F5FC, 0x0F1A2E), surface: pair(0xFAFCFF, 0x172744),
        surface2: pair(0xDDE9FA, 0x21365A), surfaceSunken: pair(0xF0F5FC, 0x0F1A2E),
        ink: pair(0x112F5E, 0xE8F1FF), ink2: pair(0x3B5680, 0xB6CCE8), ink3: pair(0x3B5680, 0xB6CCE8),
        line: pair(0x5E7BA6, 0x7894BC), accent: pair(0x16428A, 0x97C4FF),
        accentSoft: pair(0xDDE9FA, 0x21365A), onAccent: pair(0xFAFCFF, 0x0E2140))

    private static let terracottaSteps = Self(
        bg: pair(0xFAF9F5, 0x181715), surface: pair(0xFFFFFF, 0x23211E),
        surface2: pair(0xEDE8DC, 0x2F2C27), surfaceSunken: pair(0xFAF9F5, 0x181715),
        ink: pair(0x141413, 0xF5F2EA), ink2: pair(0x57524A, 0xC8C1B5), ink3: pair(0x57524A, 0xC8C1B5),
        line: pair(0x7E786E, 0x8E877C), accent: pair(0xA94528, 0xEE9B7D),
        accentSoft: pair(0xEDE8DC, 0x2F2C27), onAccent: pair(0xFFFDF9, 0x2B140C))

    private static let mintGallery = Self(
        bg: pair(0xEEF8F3, 0x111F1A), surface: pair(0xFFFFFF, 0x1B2F27),
        surface2: pair(0xDFF1E8, 0x243D33), surfaceSunken: pair(0xEEF8F3, 0x111F1A),
        ink: pair(0x163026, 0xE9F7F0), ink2: pair(0x406053, 0xB4D2C3), ink3: pair(0x406053, 0xB4D2C3),
        line: pair(0x648476, 0x7C9B8D), accent: pair(0x1B6B51, 0x8EE0BE),
        accentSoft: pair(0xDFF1E8, 0x243D33), onAccent: pair(0xF6FFF9, 0x0E261D))

    private static let grapeGallery = Self(
        bg: pair(0xFAF4F7, 0x1D1321), surface: pair(0xFFFFFF, 0x2B1C31),
        surface2: pair(0xF0E1EB, 0x392640), surfaceSunken: pair(0xFAF4F7, 0x1D1321),
        ink: pair(0x36182A, 0xF8E8F4), ink2: pair(0x66455A, 0xD6B8D0), ink3: pair(0x66455A, 0xD6B8D0),
        line: pair(0x84677A, 0x987D96), accent: pair(0x6E264E, 0xF0A9DC),
        accentSoft: pair(0xF0E1EB, 0x392640), onAccent: pair(0xFFF7FB, 0x2D1428))

    private static let pineWorkshop = Self(
        bg: pair(0xEDF5EF, 0x0F1D18), surface: pair(0xF7FBF8, 0x172B23),
        surface2: pair(0xDCECE0, 0x20392F), surfaceSunken: pair(0xEDF5EF, 0x0F1D18),
        ink: pair(0x193328, 0xEBF4EE), ink2: pair(0x3D5B4E, 0xB2CEBF), ink3: pair(0x3D5B4E, 0xB2CEBF),
        line: pair(0x648173, 0x79988A), accent: pair(0x225D43, 0x7AD1A6),
        accentSoft: pair(0xDCECE0, 0x20392F), onAccent: pair(0xF5FFF8, 0x0D1C16))

    private static let deepSpaceRadio = Self(
        bg: pair(0xF5EFFA, 0x0B0914), surface: pair(0xFDFBFF, 0x161224),
        surface2: pair(0xE6DAFA, 0x211B36), surfaceSunken: pair(0xF5EFFA, 0x0B0914),
        ink: pair(0x2F1D45, 0xF3EEFF), ink2: pair(0x594370, 0xBEB3D8), ink3: pair(0x594370, 0xBEB3D8),
        line: pair(0x796492, 0x8478A2), accent: pair(0x5E3484, 0xC29BFF),
        accentSoft: pair(0xE6DAFA, 0x211B36), onAccent: pair(0xFAF5FF, 0x140C26))

    static func palette(for direction: AppThemeDirection) -> Self {
        switch direction {
        case .terracotta: terracotta
        case .moss: moss
        case .press: press
        case .night: night
        case .letterpress: letterpress
        case .beeswaxRoom: beeswaxRoom
        case .cyanotype: cyanotype
        case .terracottaSteps: terracottaSteps
        case .mintGallery: mintGallery
        case .grapeGallery: grapeGallery
        case .pineWorkshop: pineWorkshop
        case .deepSpaceRadio: deepSpaceRadio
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

    static func metrics(for direction: AppThemeDirection) -> Self {
        let radius: CGFloat = switch direction {
        case .terracotta: 12
        case .moss: 21
        case .press: 2
        case .night: 16
        case .letterpress: 4
        case .beeswaxRoom: 20
        case .cyanotype: 6
        case .terracottaSteps: 14
        case .mintGallery: 24
        case .grapeGallery: 22
        case .pineWorkshop: 16
        case .deepSpaceRadio: 20
        }
        let pill = [.beeswaxRoom, .mintGallery, .grapeGallery, .deepSpaceRadio].contains(direction)
        let buttonRadius: CGFloat = switch direction {
        case .letterpress: 4
        case .cyanotype: 6
        case .terracottaSteps: 12
        case .pineWorkshop: 14
        case .beeswaxRoom, .mintGallery, .grapeGallery, .deepSpaceRadio: 28
        default: radius * 0.65
        }
        let inset: CGFloat = switch direction {
        case .letterpress, .mintGallery, .terracottaSteps: 22
        case .beeswaxRoom, .deepSpaceRadio: 24
        case .cyanotype, .pineWorkshop: 20
        case .grapeGallery: 22
        default: 26
        }
        return Self(
            radius: radius, heroRadius: radius,
            buttonRadius: buttonRadius, radiusField: buttonRadius,
            radiusSmall: max(4, radius * 0.45), radiusPill: pill ? 28 : buttonRadius, buttonRadiusSmall: direction.collectionIndex == nil ? radius * 0.5 : buttonRadius,
            coverMin: min(2, radius), coverMax: direction.collectionIndex == nil ? 4 : min(8, radius * 0.5), coverWidthMultiplier: 0.04,
            inset: inset, insetCompact: min(inset, 20),
            cardInset: direction.collectionIndex == nil ? 22 : 18, sectionSpacing: 32, hairline: 0.5, rule: 0.75, ruleMedium: 1.5,
            ruleHeavy: direction == .press || direction == .letterpress ? 2.5 : 3,
            progressHeight: [.letterpress, .cyanotype].contains(direction) ? 2.5 : 4,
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
        case .cyanotype, .deepSpaceRadio: .system(.caption, design: .monospaced).weight(.semibold)
        case .terracottaSteps, .letterpress: .system(.caption, design: .default).weight(.semibold)
        case .mintGallery, .grapeGallery: .system(.caption, design: .rounded).weight(.semibold)
        default: direction.collectionIndex == nil ? serif(12, relativeTo: .caption) : .system(.caption, design: .default).weight(.semibold)
        }
    }
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        switch direction {
        case .mintGallery: .system(style, design: .rounded).weight(.semibold)
        default: serif(size, relativeTo: style)
        }
    }
    static var primaryFill: Color {
        [.letterpress, .terracottaSteps, .deepSpaceRadio].contains(direction) ? ink : clay
    }
    static var primaryForeground: Color {
        [.letterpress, .terracottaSteps, .deepSpaceRadio].contains(direction) ? onInk : onClay
    }
    static var kicker: Font { masthead }
    static func headline(_ size: CGFloat) -> Font { display(size, relativeTo: .title) }

    // MARK: - 无图书籍的低饱和封面（真实书封始终优先）

    static func coverColor(_ color: String) -> Color { Color(uiColor: coverUIColor(color)) }
    /// 无图书封随主题着色，保留同一本书的颜色分组。
    static func coverUIColor(_ color: String) -> UIColor {
        let tones: (red: UInt32, gold: UInt32, neutral: UInt32) = switch AppThemeDirection.current {
        case .terracotta: (0xE4A378, 0xE7CA9C, 0xB8C3BE)
        case .moss: (0xD8B8A3, 0xDCD1AD, 0xB9C89B)
        case .press: (0xD8C8BF, 0xDCCCA5, 0xE6E1D2)
        case .night: (0xD0A18E, 0xEFC483, 0xA9BECE)
        case .letterpress: (0xE9D7C2, 0xF1E6D2, 0xF6F1E7)
        case .beeswaxRoom: (0xE8CFA8, 0xF0DFC2, 0xFBF3E4)
        case .cyanotype: (0xC9DDF8, 0xD8E7FC, 0xF0F5FC)
        case .terracottaSteps: (0xEBD4C4, 0xF0E6D8, 0xFAF9F5)
        case .mintGallery: (0xCDE9DC, 0xDFF1E8, 0xEEF8F3)
        case .grapeGallery: (0xE9D2E2, 0xF0E1EB, 0xFAF4F7)
        case .pineWorkshop: (0xC9E2D2, 0xDCECE0, 0xEDF5EF)
        case .deepSpaceRadio: (0xDFD0F5, 0xE6DAFA, 0xF5EFFA)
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

    // MARK: - 画布和控件边缘

    static var direction: AppThemeDirection { AppThemeDirection.current }

    static var pageBackground: Color { bg }

    static var chromeStrokeColor: Color {
        switch direction {
        case .cyanotype: line
        case .terracottaSteps, .letterpress: lineField
        default: lineField
        }
    }
    static var chromeStrokeWidth: CGFloat {
        switch direction {
        case .cyanotype, .terracottaSteps: 1
        default: hairline
        }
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
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if Theme.direction.collectionIndex != nil {
            self
                .background {
                    ZStack {
                        shape.fill(Theme.surface)
                        if Theme.direction == .mintGallery {
                            shape.fill(
                                LinearGradient(colors: [Color.white.opacity(0.45), Theme.accentSoft.opacity(0.16), .clear],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                        } else if Theme.direction == .beeswaxRoom || Theme.direction == .deepSpaceRadio {
                            shape.fill(
                                LinearGradient(colors: [Theme.accent.opacity(0.08), .clear],
                                               startPoint: .top, endPoint: .center)
                            )
                        }
                    }
                }
                .overlay {
                    let borderColor: Color = switch Theme.direction {
                    case .mintGallery: Theme.lineField
                    case .terracottaSteps, .letterpress, .grapeGallery: Theme.lineField
                    case .beeswaxRoom, .deepSpaceRadio, .pineWorkshop: Theme.line.opacity(0.55)
                    case .cyanotype: Theme.line.opacity(0.75)
                    default: Theme.line
                    }
                    shape.strokeBorder(borderColor, lineWidth: Theme.direction == .cyanotype || Theme.direction == .terracottaSteps ? 1 : Theme.rule)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .overlay(alignment: .top) {
                    if Theme.direction == .mintGallery {
                        shape.strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.82), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 1
                        )
                        .allowsHitTesting(false).accessibilityHidden(true)
                    } else if Theme.direction == .beeswaxRoom || Theme.direction == .deepSpaceRadio {
                        shape.strokeBorder(
                            LinearGradient(colors: [Theme.accent.opacity(0.32), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        } else {
            // 默认纸面：无卡壳，内容直接落在纸面上，只留一道发丝细线。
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
        self.glassSurface(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.cardEdge, lineWidth: Theme.rule) }
            .modifier(FloatingPanelShadow())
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
        self.background { Theme.pageBackground.ignoresSafeArea() }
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
        var deepSpaceRadio = [UInt8](repeating: 0, count: 4)
        Self.averageColorContext.render(output, toBitmap: &deepSpaceRadio, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return UIColor(red: CGFloat(deepSpaceRadio[0]) / 255, green: CGFloat(deepSpaceRadio[1]) / 255, blue: CGFloat(deepSpaceRadio[2]) / 255, alpha: 1)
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
    func body(content: Content) -> some View {
        switch Theme.direction {
        case .grapeGallery, .mintGallery:
            content.shadow(color: Theme.ink.opacity(0.07), radius: 14, x: 0, y: 6)
        case .beeswaxRoom, .deepSpaceRadio:
            content.shadow(color: Color.black.opacity(0.24), radius: 14, x: 0, y: 6)
        case .terracottaSteps, .pineWorkshop:
            content.shadow(color: Theme.ink.opacity(0.045), radius: 7, x: 0, y: 2)
        default:
            content
        }
    }
}

private struct FloatingPanelShadow: ViewModifier {
    func body(content: Content) -> some View {
        switch Theme.direction {
        case .beeswaxRoom, .deepSpaceRadio, .pineWorkshop:
            content.shadow(color: Color.black.opacity(0.34), radius: 18, x: 0, y: 8)
        case .grapeGallery, .mintGallery, .terracottaSteps:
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
            .background(fill, in: shape)
            .overlay {
                if Theme.direction == .mintGallery || Theme.direction == .beeswaxRoom {
                    shape.strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.75
                    )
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
        let baseFill: Color = Theme.direction == .terracottaSteps ? Theme.surface2 : Theme.surface
        configuration.label
            .font(Theme.direction.collectionIndex == nil ? Theme.sans(15, weight: .medium) : .subheadline.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.space4).padding(.vertical, Theme.space3)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(emphasized ? Theme.accent : Theme.ink)
            .background(emphasized ? Theme.accentSoft : baseFill, in: shape)
            .overlay {
                shape.strokeBorder(emphasized ? Theme.clay : Theme.lineField, lineWidth: Theme.direction == .cyanotype ? 1 : Theme.rule)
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
                case .letterpress:
                    VStack(spacing: 2) {
                        InkRule(height: Theme.hairline, color: Theme.line)
                        InkRule(height: Theme.hairline, color: Theme.line)
                    }
                case .pineWorkshop:
                    HStack(spacing: 8) {
                        InkRule(height: Theme.hairline, color: Theme.lineField)
                        Rectangle().fill(Theme.accent).frame(width: 5, height: 5).rotationEffect(.degrees(45))
                        InkRule(height: Theme.hairline, color: Theme.lineField)
                    }
                    .accessibilityHidden(true)
                case .cyanotype:
                    HStack(spacing: 0) {
                        Rectangle().fill(Theme.accent).frame(width: 1, height: 5)
                        InkRule(height: Theme.hairline, color: Theme.line)
                        Rectangle().fill(Theme.accent).frame(width: 1, height: 5)
                    }
                    .accessibilityHidden(true)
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
                            ThemeBrandEmblem(theme: Theme.direction, size: 9)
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
        let rounded = ![.letterpress, .cyanotype].contains(Theme.direction)
        let corner = rounded ? height / 2 : 0
        GeometryReader { geo in
            let clamped = value.isFinite ? max(0, min(1, value)) : 0
            let filled = clamped * geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: corner).fill(track)
                RoundedRectangle(cornerRadius: corner).fill(tint).frame(width: filled)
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
                slipPlaceholder(fg)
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
            RoundedRectangle(cornerRadius: Theme.coverRadius(width), style: .continuous)
                .strokeBorder(Theme.lineField, lineWidth: 0.5)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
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
    private var playShape: AnyShape {
        switch Theme.direction {
        case .letterpress: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        case .cyanotype: AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .terracottaSteps: AnyShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        case .pineWorkshop: AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        default: AnyShape(Circle())
        }
    }
    private var playSize: CGSize {
        switch Theme.direction {
        case .letterpress, .cyanotype, .terracottaSteps: CGSize(width: 64, height: 54)
        case .pineWorkshop: CGSize(width: 68, height: 56)
        default: CGSize(width: 72, height: 72)
        }
    }
    var body: some View {
        if let symbol {
            Button(action: action) {
                ZStack {
                    if Theme.direction == .deepSpaceRadio {
                        Circle().strokeBorder(Theme.clay.opacity(0.35), lineWidth: 1.5)
                            .frame(width: playSize.width + 10, height: playSize.height + 10)
                            .accessibilityHidden(true)
                    } else if Theme.direction == .beeswaxRoom {
                        Circle().fill(Theme.clay.opacity(0.22)).blur(radius: 8)
                            .frame(width: playSize.width + 8, height: playSize.height + 8)
                            .accessibilityHidden(true)
                    }
                    playShape.fill(Theme.clay)
                    if Theme.direction == .cyanotype {
                        playShape.stroke(Theme.onClay.opacity(0.35), lineWidth: 1).padding(3)
                    } else if Theme.direction == .mintGallery {
                        playShape.stroke(
                            LinearGradient(colors: [Color.white.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                    }
                    if loading { ProgressView().tint(Theme.onClay) }
                    else { ThemeIcon(symbol: symbol, size: 26, weight: .semibold).foregroundStyle(Theme.onClay) }
                }
                .frame(width: playSize.width, height: playSize.height)
                .shadow(color: [.beeswaxRoom, .grapeGallery, .mintGallery, .deepSpaceRadio].contains(Theme.direction) ? Theme.clay.opacity(0.28) : .clear, radius: 10, x: 0, y: 4)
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
        .glassSurface(in: AnyShape(SheetTopShape()))
        .overlay { SheetTopShape().stroke(Theme.chromeStrokeColor, lineWidth: Theme.chromeStrokeWidth).allowsHitTesting(false) }
        .clipShape(SheetTopShape())
        .modifier(FloatingPanelShadow())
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

    var name: String { AppThemeDirection(rawValue: rawValue)?.directionTitle ?? rawValue }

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
            case (.terracotta, false): (0xFBF8F0, 0x27231E, 0x645B4F, 0xEFE2D8, 0x813B30)
            case (.terracotta, true): (0x2E211C, 0xF6E7D6, 0xC7A795, 0x503329, 0xF3AA8E)
            case (.moss, false): (0xF3F5E9, 0x23362C, 0x4F6555, 0xDBE7D7, 0x345A45)
            case (.moss, true): (0x243128, 0xE7F2E6, 0xB5C9B8, 0x374E3E, 0xABD5B2)
            case (.press, false): (0xFFFEF8, 0x20201F, 0x56544E, 0xEAE8DE, 0x2B2925)
            case (.press, true): (0x262521, 0xF1EEE6, 0xBBB8AD, 0x454236, 0xE7DDC2)
            case (.night, _): (0x1C2936, 0xF4E9D6, 0xC0C5C9, 0x3A4450, 0xECC681)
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

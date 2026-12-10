import SwiftUI
import UIKit
import CoreImage

enum AppThemeDirection: String, CaseIterable, Identifiable {
    case terracotta, moss, press, night
    case sakura, manga, witch, orbit
    case glass, film, porcelain, pixel
    var id: String { rawValue }
    var directionTitle: String {
        switch self {
        case .terracotta: "赤陶书刊"
        case .moss: "苔庭"
        case .press: "铅字"
        case .night: "夜航"
        case .sakura: "花信"
        case .manga: "墨格"
        case .witch: "秘银夜书"
        case .orbit: "远星观测"
        case .glass: "极光棱镜"
        case .film: "赤灯暗房"
        case .porcelain: "雨过天青"
        case .pixel: "墨绿掌机"
        }
    }

    static let storageKey = "app.uiDirection"
    static let defaultDirection: Self = .terracotta

    init(storedValue: String?) {
        switch storedValue {
        case "teaSmoke": self = .moss
        case "systemClear", "moonWhite": self = .press
        case "nightInkGold", "pineSoot", "oledCyan": self = .night
        default: self = storedValue.flatMap(Self.init(rawValue:)) ?? Self.defaultDirection
        }
    }

    static var current: Self { Self(storedValue: UserDefaults.standard.string(forKey: storageKey)) }

    var forcesDarkAppearance: Bool { self == .night || self == .witch || self == .orbit || self == .film }

    static let essentials: [Self] = [.terracotta, .moss, .press, .night]
    static let collection: [Self] = [.sakura, .manga, .witch, .orbit, .glass, .film, .porcelain, .pixel]

    var collectionIndex: Int? { Self.collection.firstIndex(of: self).map { $0 + 1 } }
    var collectionTag: String {
        switch self {
        case .sakura: "PETAL LETTER"
        case .manga: "INK PANELS"
        case .witch: "SILVER GRIMOIRE"
        case .orbit: "DEEP ORBIT"
        case .glass: "AURORA PRISM"
        case .film: "REDLIGHT"
        case .porcelain: "RAIN GLAZE"
        case .pixel: "POCKET LCD"
        default: ""
        }
    }
    var collectionDescription: String {
        switch self {
        case .sakura: "淡珊瑚色 · 花瓣与信笺"
        case .manga: "米白与朱砂 · 漫画分格"
        case .witch: "葡萄紫与旧金 · 月相与拱券"
        case .orbit: "墨蓝与冷青 · 星轨刻度"
        case .glass: "冰白与青紫 · 柔光折射"
        case .film: "炭黑与铜金 · 胶片留白"
        case .porcelain: "青白与钴蓝 · 釉纹留白"
        case .pixel: "柔和橄榄绿 · 点阵与实体边框"
        default: ""
        }
    }

    var illustration: String? {
        switch self {
        case .sakura, .manga, .witch, .orbit: "ThemeArt-\(rawValue)"
        default: nil
        }
    }
}

// Theme motifs are drawn locally with a bounded number of vector primitives.
// No network or decoding on the reading/scrolling path.
struct CollectionArtwork: View {
    let theme: AppThemeDirection
    var strength: Double = 1

    var body: some View {
        let palette = ThemePalette.palette(for: theme)
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let w = size.width, h = size.height
            let u = min(w, h)
            let a = palette.accent
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
                Path(CGRect(x: x * w, y: y * h, width: width * w, height: height * h))
            }
            func ellipse(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
                let r = radius * u
                return Path(ellipseIn: CGRect(x: x * w - r, y: y * h - r, width: 2 * r, height: 2 * r))
            }
            func line(_ points: [CGPoint], _ opacity: Double, width: CGFloat = 1) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(a.opacity(opacity)), lineWidth: width)
            }
            func fill(_ path: Path, _ opacity: Double) { context.fill(path, with: .color(a.opacity(opacity))) }
            func outline(_ path: Path, _ opacity: Double, width: CGFloat = 1) {
                context.stroke(path, with: .color(a.opacity(opacity)), lineWidth: width)
            }

            switch theme {
            case .sakura:
                // Five petals emerge from each branch tip, not scattered confetti.
                line([p(0.42, 1), p(0.64, 0.65), p(0.78, 0.24), p(1, 0.06)], 0.56)
                line([p(0.64, 0.65), p(0.87, 0.62), p(1, 0.34)], 0.40)
                let centers: [(CGFloat, CGFloat)] = [(0.65, 0.63), (0.80, 0.26), (0.92, 0.61), (0.92, 0.15)]
                for (x, y) in centers {
                    for index in 0..<5 {
                        let angle = Double(index) * 2 * Double.pi / 5
                        let offsetX = CGFloat(cos(angle)) * u * 0.063 / w
                        let offsetY = CGFloat(sin(angle)) * u * 0.063 / h
                        fill(ellipse(x + offsetX, y + offsetY, 0.057), 0.33)
                    }
                    fill(ellipse(x, y, 0.017), 0.76)
                }
            case .manga:
                outline(rect(0.49, 0.12, 0.46, 0.76), 0.74, width: 2)
                outline(rect(0.55, 0.19, 0.34, 0.31), 0.65)
                outline(rect(0.55, 0.57, 0.13, 0.24), 0.55)
                fill(rect(0.72, 0.57, 0.17, 0.24), 0.65)
                for index in 0..<8 {
                    let x = 0.55 + CGFloat(index) * 0.045
                    line([p(x, 0.51), p(min(0.89, x + 0.10), 0.20)], 0.35)
                }
            case .witch:
                for index in 0..<3 {
                    let inset = CGFloat(index) * 0.044
                    var arch = Path()
                    arch.move(to: p(0.52 + inset, 1))
                    arch.addLine(to: p(0.52 + inset, 0.53))
                    arch.addQuadCurve(to: p(0.72, 0.05 + inset * 3), control: p(0.52 + inset, 0.31))
                    arch.addQuadCurve(to: p(0.92 - inset, 0.53), control: p(0.92 - inset, 0.31))
                    arch.addLine(to: p(0.92 - inset, 1))
                    outline(arch, 0.64 - Double(index) * 0.13)
                }
                outline(ellipse(0.72, 0.47, 0.115), 0.90)
                fill(ellipse(0.75, 0.45, 0.025), 0.65)
                line([p(0.72, 0.65), p(0.72, 0.83)], 0.68)
            case .orbit:
                for index in 0..<4 {
                    let radius = CGFloat(index + 1) * 0.13
                    outline(ellipse(0.77, 0.47, radius), index == 2 ? 0.72 : 0.33)
                }
                line([p(0.50, 0.47), p(0.99, 0.47)], 0.35)
                line([p(0.77, 0.04), p(0.77, 0.91)], 0.35)
                let centers: [(CGFloat, CGFloat)] = [(0.77, 0.47), (0.90, 0.36), (0.62, 0.67), (0.83, 0.13)]
                for (x, y) in centers {
                    fill(ellipse(x, y, 0.022), 0.92)
                }
            case .glass:
                for index in 0..<5 {
                    let shift = CGFloat(index) * 0.065
                    var pane = Path()
                    pane.addLines([p(0.45 + shift, 0.89), p(0.69 + shift, 0.11),
                                   p(0.78 + shift, 0.11), p(0.54 + shift, 0.89)])
                    pane.closeSubpath()
                    let refracted = index.isMultiple(of: 2) ? a : Color(hex: 0x5DADBE)
                    context.fill(pane, with: .linearGradient(
                        Gradient(colors: [refracted.opacity(0.08), refracted.opacity(0.55), .clear]),
                        startPoint: p(0.55, 0.15), endPoint: p(1, 0.95)))
                    outline(pane, 0.41)
                }
            case .film:
                let gate = rect(0.48, 0.19, 0.46, 0.62)
                context.fill(gate, with: .linearGradient(
                    Gradient(colors: [.clear, a.opacity(0.22), .clear]),
                    startPoint: p(0.55, 0.2), endPoint: p(0.94, 0.81)))
                outline(gate, 0.68)
                for i in 0..<9 {
                    let x = 0.49 + 0.052 * CGFloat(i)
                    fill(rect(x, 0.08, 0.029, 0.055), 0.76)
                    fill(rect(x, 0.87, 0.029, 0.055), 0.76)
                }
                line([p(0.69, 0.50), p(0.73, 0.50)], 0.76)
                line([p(0.71, 0.43), p(0.71, 0.57)], 0.76)
            case .porcelain:
                let centers: [(CGFloat, CGFloat)] = [(0.65, 0.62), (0.75, 0.78), (0.85, 0.62), (0.95, 0.78), (0.86, 0.35)]
                for (x, y) in centers {
                    for index in 1...3 {
                        let r = CGFloat(index) * u * 0.056
                        var arc = Path()
                        arc.addArc(center: p(x, y), radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                        outline(arc, 0.68 - Double(index) * 0.12)
                    }
                }
                line([p(0.50, 0.81), p(0.99, 0.81)], 0.39)
            case .pixel:
                for row in 0..<7 {
                    for col in 0..<11 {
                        let threshold = max(0, 3 - abs(3 - row)) + col
                        if (row * 7 + col * 3) % 11 < threshold {
                            fill(rect(0.48 + CGFloat(col) * 0.044, 0.16 + CGFloat(row) * 0.105, 0.027, 0.063),
                                 col > 7 ? 0.75 : 0.39)
                        }
                    }
                }
            default:
                break
            }
        }
        .opacity(strength)
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct CollectionThemeBanner: View {
    let theme: AppThemeDirection
    var compact = false

    var body: some View {
        let palette = ThemePalette.palette(for: theme)
        let metrics = ThemeMetrics.metrics(for: theme)
        let shape = RoundedRectangle(cornerRadius: metrics.radius, style: .continuous)
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                if let index = theme.collectionIndex {
                    Text(String(format: "ED. %02d", index))
                        .font(.caption2.monospaced().weight(.semibold))
                }
                Text(theme.collectionTag)
                    .font(.caption.monospaced().weight(.bold)).tracking(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, 6)
            .background {
                LinearGradient(colors: [palette.surface, palette.surface.opacity(0.94), palette.surface.opacity(0)],
                               startPoint: .leading, endPoint: .trailing).padding(.horizontal, -6)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(palette.accent)
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 9 : 12)
        .frame(minHeight: compact ? 48 : 64)
        .background {
            palette.surface.overlay { CollectionArtwork(theme: theme) }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(palette.line, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct ThemeIllustration: View {
    let asset: String

    var body: some View {
        GeometryReader { geometry in
            Image(asset)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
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

    private static let sakura = Self(
        bg: pair(0xFFF8F5, 0x291C26), surface: pair(0xFFFAF8, 0x332630),
        surface2: pair(0xF4E3E3, 0x3C303A), surfaceSunken: pair(0xEEE5E4, 0x20161E),
        ink: pair(0x462533, 0xFAE7EF), ink2: pair(0x5F3D4B, 0xE6CAD8), ink3: pair(0x74505F, 0xD6B3C5),
        line: pair(0xD4C4C6, 0x644F5C), accent: pair(0x9C3755, 0xF4B0C8),
        accentSoft: pair(0xF4DCE6, 0x56334A), onAccent: pair(0xFFF8F5, 0x291C26))

    private static let manga = Self(
        bg: pair(0xFAF7EF, 0x23201E), surface: pair(0xFCFAF4, 0x2D2A28),
        surface2: pair(0xEFE1D9, 0x373432), surfaceSunken: pair(0xE7E4DC, 0x1B1917),
        ink: pair(0x24211D, 0xFAECE3), ink2: pair(0x463E37, 0xE0CFC5), ink3: pair(0x62564C, 0xCAB8AD),
        line: pair(0xCBC5BC, 0x5C544F), accent: pair(0x962F26, 0xFFAB9C),
        accentSoft: pair(0xF3DFD9, 0x482E2A), onAccent: pair(0xFAF7EF, 0x23201E))

    private static let witch = Self(
        bg: pair(0x241A32, 0x241A32), surface: pair(0x2E243B, 0x2E243B),
        surface2: pair(0x382F44, 0x382F44), surfaceSunken: pair(0x1C1427, 0x1C1427),
        ink: pair(0xF6E8D5, 0xF6E8D5), ink2: pair(0xDFCED7, 0xDFCED7), ink3: pair(0xCCB9D8, 0xCCB9D8),
        line: pair(0x584B65, 0x5D506A), accent: pair(0xEAC988, 0xEAC988),
        accentSoft: pair(0x49344D, 0x49344D), onAccent: pair(0x241A32, 0x241A32), alwaysDark: true)

    private static let orbit = Self(
        bg: pair(0x142133, 0x142133), surface: pair(0x1F2B3C, 0x1F2B3C),
        surface2: pair(0x293545, 0x293545), surfaceSunken: pair(0x101A28, 0x101A28),
        ink: pair(0xE6F4F8, 0xE6F4F8), ink2: pair(0xC6DAE4, 0xC6DAE4), ink3: pair(0xABC5D4, 0xABC5D4),
        line: pair(0x435465, 0x47596A), accent: pair(0x84E0DF, 0x84E0DF),
        accentSoft: pair(0x233A4B, 0x233A4B), onAccent: pair(0x142133, 0x142133), alwaysDark: true)

    private static let glass = Self(
        bg: pair(0xF5F8FD, 0x1A1E2E), surface: pair(0xF8FAFE, 0x242837),
        surface2: pair(0xE2E4F3, 0x2F3241), surfaceSunken: pair(0xE2E5EB, 0x141724),
        ink: pair(0x202539, 0xEDF0FC), ink2: pair(0x3E445B, 0xCDD4E8), ink3: pair(0x575D77, 0xB3BED8),
        line: pair(0xC4C8D3, 0x4E5468), accent: pair(0x4742A4, 0xB9B9FB),
        accentSoft: pair(0xE3E4F9, 0x343555), onAccent: pair(0xF5F8FD, 0x1A1E2E))

    private static let film = Self(
        bg: pair(0x1C1715, 0x1C1715), surface: pair(0x262120, 0x262120),
        surface2: pair(0x302C2A, 0x302C2A), surfaceSunken: pair(0x161210, 0x161210),
        ink: pair(0xF3E7D7, 0xF3E7D7), ink2: pair(0xD4C3B3, 0xD4C3B3), ink3: pair(0xBAA596, 0xBAA596),
        line: pair(0x4D433D, 0x524741), accent: pair(0xF3AC79, 0xF3AC79),
        accentSoft: pair(0x412B22, 0x412B22), onAccent: pair(0x1C1715, 0x1C1715), alwaysDark: true)

    private static let porcelain = Self(
        bg: pair(0xF5FAFD, 0x142838), surface: pair(0xF8FCFE, 0x1F3241),
        surface2: pair(0xDEE8F0, 0x293B4A), surfaceSunken: pair(0xE1E7EC, 0x101F2C),
        ink: pair(0x152B41, 0xE8F4FB), ink2: pair(0x324960, 0xC0D5E6), ink3: pair(0x4A6279, 0xA0BCD5),
        line: pair(0xC0CBD4, 0x445A6D), accent: pair(0x235389, 0x91BBEE),
        accentSoft: pair(0xDEEBF6, 0x223E56), onAccent: pair(0xF5FAFD, 0x142838))

    private static let pixel = Self(
        bg: pair(0xE6EDD1, 0x1B2918), surface: pair(0xEEF3E0, 0x253322),
        surface2: pair(0xD2DCBE, 0x303C2D), surfaceSunken: pair(0xD5DDC1, 0x152013),
        ink: pair(0x26391F, 0xE4EDC7), ink2: pair(0x384A32, 0xC5D3AB), ink3: pair(0x475742, 0xACBD94),
        line: pair(0xB5BEA5, 0x4C5B42), accent: pair(0x344E25, 0xC6DA9A),
        accentSoft: pair(0xD9E5C2, 0x394B2E), onAccent: pair(0xE6EDD1, 0x1B2918))

    static func palette(for direction: AppThemeDirection) -> Self {
        switch direction {
        case .terracotta: terracotta
        case .moss: moss
        case .press: press
        case .night: night
        case .sakura: sakura
        case .manga: manga
        case .witch: witch
        case .orbit: orbit
        case .glass: glass
        case .film: film
        case .porcelain: porcelain
        case .pixel: pixel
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
        case .sakura: 19
        case .manga: 1
        case .witch: 14
        case .orbit: 7
        case .glass: 24
        case .film: 2
        case .porcelain: 6
        case .pixel: 0
        }
        // 琉光玻璃的按钮、筛选签与输入框走胶囊：超大圆角由 RoundedRectangle 自动夹到半高。
        let capsule: CGFloat = direction == .glass ? 999 : 0
        let coverMax: CGFloat = switch direction {
        case .glass: 10
        case .film: 1
        case .porcelain: 3
        case .pixel: 0
        default: 4
        }
        return Self(
            radius: radius, heroRadius: radius,
            buttonRadius: capsule > 0 ? capsule : radius * 0.65,
            radiusField: capsule > 0 ? capsule : radius * 0.65,
            radiusSmall: capsule > 0 ? capsule : radius * 0.5,
            radiusPill: capsule > 0 ? capsule : radius,
            buttonRadiusSmall: capsule > 0 ? capsule : radius * 0.5,
            coverMin: direction == .pixel ? 0 : 2, coverMax: coverMax, coverWidthMultiplier: 0.03,
            inset: 26, insetCompact: 20,
            cardInset: 22, sectionSpacing: 36, hairline: 0.5, rule: 0.75, ruleMedium: 1.5,
            ruleHeavy: direction == .press || direction == .manga || direction == .pixel ? 3 : 2.5,
            progressHeight: direction == .pixel ? 7 : (direction == .orbit ? 3 : 2),
            mastheadTracking: direction.collectionIndex == nil ? 1.6 : (direction == .manga ? 0.9 : 2.2))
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
        // 暗房胶卷：数字与拉丁字符走等宽，中文仍由系统字体回退。
        switch direction {
        case .film, .pixel, .orbit: .system(size: size, weight: weight, design: .monospaced)
        case .glass, .sakura: .system(size: size, weight: weight, design: .rounded)
        default: .system(size: size, weight: weight)
        }
    }
    /// Font 不承载 tracking；配合 .mastheadStyle() 应用完整眉题样式。
    static var masthead: Font {
        direction.collectionIndex == nil ? serif(12, relativeTo: .caption)
            : .system(.caption, design: .monospaced).weight(.semibold)
    }
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        switch direction {
        case .manga: .system(style, design: .default).weight(.black)
        case .pixel, .orbit: .system(style, design: .monospaced).weight(.semibold)
        case .glass: .system(style, design: .rounded).weight(.semibold)
        default: serif(size, relativeTo: style)
        }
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
        case .sakura: (0xE9B5CB, 0xF0D7AF, 0xBCD5D2)
        case .manga: (0xD9B5BB, 0xE8DDBD, 0xD9D6CF)
        case .witch: (0xD2AABB, 0xEBC782, 0xC0ACD3)
        case .orbit: (0xE8B5CD, 0xEDD296, 0x9BDDDD)
        case .glass: (0xF2B8A6, 0xF3DDA9, 0xC6CCEC)
        case .film: (0xE8B79A, 0xEFC483, 0xB9C3C9)
        case .porcelain: (0xE8C4C0, 0xEFE3C2, 0xC9D9F0)
        case .pixel: (0xA6C416, 0xB4D01E, 0x9BBC0F)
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

    // MARK: - 四套新方向的共享入口

    static var direction: AppThemeDirection { AppThemeDirection.current }

    /// 页面底：琉光玻璃是一层彩色雾面渐变，其余方向是纯色纸面。
    @ViewBuilder static var pageBackground: some View {
        if direction.collectionIndex != nil {
            Theme.bg.overlay(alignment: .topTrailing) {
                CollectionArtwork(theme: direction, strength: 0.20)
                    .frame(height: 290)
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            }
        } else { Theme.bg }
    }

    /// 面板描边：像素掌机 2pt 墨线、青花瓷谱 1.5pt 钴蓝线，其余方向发丝线。
    static var chromeStrokeColor: Color {
        if direction == .pixel { return ink }
        if direction == .porcelain { return accent }
        return line
    }
    static var chromeStrokeWidth: CGFloat {
        if direction == .pixel { return 2 }
        if direction == .porcelain { return 1.5 }
        return hairline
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
        if AppThemeDirection.current == .glass {
            // 琉光玻璃：系统材质做底，描一道镜面高光线。
            self.glassSurface(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.line, lineWidth: Theme.rule)
                }
        } else if AppThemeDirection.current == .porcelain {
            self.overlay { PorcelainFrame(cornerRadius: cornerRadius) }
        } else if AppThemeDirection.current == .pixel {
            self.overlay { PixelFrame(cornerRadius: cornerRadius) }
        } else if Theme.direction.collectionIndex != nil {
            self.background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Theme.line, lineWidth: Theme.rule)
                        .allowsHitTesting(false).accessibilityHidden(true)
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
    }
}

// MARK: - 按钮（clay 实底主块 + onClay 高对比字；红框直角粗框、雾紫胶囊）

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
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .contentShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
            .opacity(isEnabled ? 1 : Theme.disabledOpacity)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = Theme.buttonHeight
    var emphasized = false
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
                    .strokeBorder(emphasized ? Theme.clay : Theme.line, lineWidth: Theme.rule)
            }
            .modifier(PressFeedback(pressed: configuration.isPressed))
            .contentShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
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

/// 表面填充：琉光玻璃用系统材质，其余方向用不透明纸面。
private struct ThemeSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let shape: AnyShape
    @ViewBuilder var body: some View {
        shape.fill(Theme.surface)
            .overlay {
                if AppThemeDirection.current == .glass && !reduceTransparency {
                    shape.fill(Material.ultraThinMaterial).opacity(0.36).allowsHitTesting(false)
                }
            }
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

/// 历史线条组件现在只绘制中性分隔线；青花瓷谱改为外粗内细的双线。
struct InkRule: View {
    var height: CGFloat = Theme.rule
    var color: Color = Theme.line
    var body: some View {
        if AppThemeDirection.current == .porcelain {
            VStack(spacing: 2) {
                Rectangle().fill(Theme.accent).frame(height: 1.5)
                Rectangle().fill(Theme.accent.opacity(0.4)).frame(height: 1)
            }
            .accessibilityHidden(true)
        } else {
            Rectangle().fill(color).frame(height: height).accessibilityHidden(true)
        }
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
            if rule { ThemeDividerRule() }
        }.padding(.vertical, Theme.space2)
    }
}

/// 栏目标题下的分隔：青花瓷谱用「线 ◆ 线」，其余方向是发丝线。
private struct ThemeDividerRule: View {
    var body: some View {
        if let index = Theme.direction.collectionIndex {
            CollectionThemeRail(theme: Theme.direction, index: index)
        } else {
            InkRule(height: Theme.hairline)
        }
    }
}

private struct CollectionThemeRail: View {
    let theme: AppThemeDirection
    let index: Int
    var body: some View {
        let palette = ThemePalette.palette(for: theme)
        HStack(spacing: 7) {
            Text(String(format: "%02d", index))
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.accent)
            CollectionArtwork(theme: theme, strength: 0.8)
                .frame(width: 38, height: 9)
            Rectangle().fill(palette.line).frame(height: 1)
        }.accessibilityHidden(true).allowsHitTesting(false)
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
            let clamped = value.isFinite ? max(0, min(1, value)) : 0
            let filled = clamped * geo.size.width
            ZStack(alignment: .leading) {
                if AppThemeDirection.current == .pixel {
                    pixelSegments(count: max(1, Int(geo.size.width / 8)), color: track)
                } else {
                    Rectangle().fill(track)
                }
                if AppThemeDirection.current == .pixel {
                    pixelSegments(count: Int(filled / 8), color: tint)
                } else {
                    Rectangle().fill(tint).frame(width: filled)
                }
                if AppThemeDirection.current == .porcelain {
                    Rectangle().fill(tint)
                        .frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45))
                        .offset(x: max(2, min(geo.size.width - 10, filled - 4)))
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("进度")
        .accessibilityValue("\(Int(((value.isFinite ? max(0, min(1, value)) : 0) * 100).rounded()))%")
    }

    /// 像素掌机：进度条是一格一格的方块。
    private func pixelSegments(count: Int, color: Color) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { _ in
                Rectangle().fill(color).frame(width: 6, height: height)
            }
        }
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
            ThemeCoverArt()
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
    /// 播放键：像素掌机与暗房胶卷用直角方块，其余方向是圆键。
    private var playShape: AnyShape {
        let direction = AppThemeDirection.current
        return direction == .pixel || direction == .film
            ? AnyShape(RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            : AnyShape(Circle())
    }
    var body: some View {
        if let symbol {
            Button(action: action) {
                ZStack {
                    playShape.fill(Theme.clay)
                    if loading { ProgressView().tint(Theme.onClay) }
                    else { ThemeIcon(symbol: symbol, size: 28).foregroundStyle(Theme.onClay) }
                }
                .frame(width: Theme.space7 + Theme.space5, height: Theme.space7 + Theme.space5)
                .contentShape(playShape)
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
            if let index = Theme.direction.collectionIndex {
                CollectionThemeRail(theme: Theme.direction, index: index)
            }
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
    case sakura, manga, witch, orbit
    case glass, film, porcelain, pixel

    static let storageKey = "reader.paper"
    static let alwaysLightKey = "study.paperAlwaysLight"
    static let followTheme = "theme"

    init(storedValue: String) {
        switch storedValue {
        case "paper", "ancient", "white": self = .terracotta
        case "mist", "sky": self = .moss
        case "eink": self = .press
        case "blue": self = .night
        default: self = Self(rawValue: storedValue) ?? Self(rawValue: AppThemeDirection.current.rawValue) ?? .terracotta
        }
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
            case (.terracotta, false): (0xFBF8F0, 0x27231E, 0x645B4F, 0xEFE2D8, 0x813B30)
            case (.terracotta, true): (0x2E211C, 0xF6E7D6, 0xC7A795, 0x503329, 0xF3AA8E)
            case (.moss, false): (0xF3F5E9, 0x23362C, 0x4F6555, 0xDBE7D7, 0x345A45)
            case (.moss, true): (0x243128, 0xE7F2E6, 0xB5C9B8, 0x374E3E, 0xABD5B2)
            case (.press, false): (0xFFFEF8, 0x20201F, 0x56544E, 0xEAE8DE, 0x2B2925)
            case (.press, true): (0x262521, 0xF1EEE6, 0xBBB8AD, 0x454236, 0xE7DDC2)
            case (.night, _): (0x1C2936, 0xF4E9D6, 0xC0C5C9, 0x3A4450, 0xECC681)
            case (.sakura, false): (0xFFF8F5, 0x462533, 0x74505F, 0xF4DCE6, 0x9C3755)
            case (.sakura, true): (0x291C26, 0xFAE7EF, 0xD6B3C5, 0x56334A, 0xF4B0C8)
            case (.manga, false): (0xFAF7EF, 0x24211D, 0x62564C, 0xF3DFD9, 0x962F26)
            case (.manga, true): (0x23201E, 0xFAECE3, 0xCAB8AD, 0x482E2A, 0xFFAB9C)
            case (.witch, _): (0x241A32, 0xF6E8D5, 0xCCB9D8, 0x49344D, 0xEAC988)
            case (.orbit, _): (0x142133, 0xE6F4F8, 0xABC5D4, 0x233A4B, 0x84E0DF)
            case (.glass, false): (0xF5F8FD, 0x202539, 0x575D77, 0xE3E4F9, 0x4742A4)
            case (.glass, true): (0x1A1E2E, 0xEDF0FC, 0xB3BED8, 0x343555, 0xB9B9FB)
            case (.film, _): (0x1C1715, 0xF3E7D7, 0xBAA596, 0x412B22, 0xF3AC79)
            case (.porcelain, false): (0xF5FAFD, 0x152B41, 0x4A6279, 0xDEEBF6, 0x235389)
            case (.porcelain, true): (0x142838, 0xE8F4FB, 0xA0BCD5, 0x223E56, 0x91BBEE)
            case (.pixel, false): (0xE6EDD1, 0x26391F, 0x475742, 0xD9E5C2, 0x344E25)
            case (.pixel, true): (0x1B2918, 0xE4EDC7, 0xACBD94, 0x394B2E, 0xC6DA9A)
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

// MARK: - 四套新方向的纹样与底纹

/// 青花瓷谱：外粗内细的双线框。
private struct PorcelainFrame: View {
    var cornerRadius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Theme.accent, lineWidth: 1.5)
            .overlay {
                RoundedRectangle(cornerRadius: max(0, cornerRadius - 4), style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.4), lineWidth: 1)
                    .padding(4)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 像素掌机：2pt 墨线加内侧亮边，读起来像液晶屏上的窗口。
private struct PixelFrame: View {
    var cornerRadius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Theme.ink, lineWidth: 2)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.surface2, lineWidth: 2)
                    .padding(2)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 占位封面的方向纹样：胶卷漏光、青花线描、像素抖动。真实书封不叠加。
private struct ThemeCoverArt: View {
    var body: some View {
        if Theme.direction.collectionIndex != nil {
            CollectionArtwork(theme: Theme.direction, strength: 0.26)
        }
    }
}

struct FilmSprocketRail: View {
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<24, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Theme.ink.opacity(0.28))
                    .frame(width: 7, height: 5)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}

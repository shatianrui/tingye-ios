import SwiftUI
import UIKit

struct ReaderEditionHeading: View {
    let title: String
    let detail: String
    let direction: AppThemeDirection
    let ink: Color
    let secondary: Color
    let accent: Color
    var compact = false
    var titleIdentifier: String? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    private var centered: Bool { direction == .distantPeaks }
    private var font: Font {
        let style: Font.TextStyle = compact ? .headline : .title2
        return Theme.serif(compact ? 17 : (direction.collectionIndex == nil ? 23 : 26), relativeTo: style)
    }

    var body: some View {
        HStack(spacing: 8) {
            if compact && !typeSize.isAccessibilitySize && direction.collectionIndex != nil {
                ThemeBrandEmblem(theme: direction, size: 16, tint: accent)
            }
            VStack(alignment: centered ? .center : .leading, spacing: compact ? Theme.space1 : Theme.space2) {
                if !compact { subtitle }
                if !title.isEmpty {
                    if let titleIdentifier { heading.accessibilityIdentifier(titleIdentifier) }
                    else { heading }
                }
                if compact { subtitle }
            }
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            if !compact && direction.collectionIndex != nil && !typeSize.isAccessibilitySize {
                EditionArtwork(theme: direction)
                    .frame(width: 68, height: 68)
            }
        }
        .padding(.bottom, !compact && direction.collectionIndex != nil ? 9 : 0)
        .overlay(alignment: .bottom) {
            if !compact && direction.collectionIndex != nil {
                Rectangle().fill(ink.opacity(0.18)).frame(height: 1).accessibilityHidden(true)
            }
        }
    }

    private var heading: some View {
        Text(title)
            .font(font)
            .tracking(!compact && direction == .distantPeaks ? 2 : 0)
            .foregroundStyle(ink)
            .multilineTextAlignment(centered ? .center : .leading)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }

    private var subtitle: some View {
        Text(detail)
            .font(direction == .soundField ? .caption.monospaced() : .caption)
            .foregroundStyle(secondary)
            .lineLimit(1)
    }
}

/// 阅读状态小字：沉浸阅读时系统状态栏隐藏，这里在页面底部常驻当前时间与电量。
/// 时间由 TimelineView 每 30 秒刷新一帧（不逐秒重绘）；电量走系统变更通知（以 5% 步进），
/// 另在每次时间刷新时顺带重读一次，双保险且都不是轮询热路径。
struct ReaderStatusLine: View {
    let foreground: Color
    @State private var batteryLevel: Float = UIDevice.current.batteryLevel
    @State private var batteryState: UIDevice.BatteryState = UIDevice.current.batteryState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 5) {
                Text(Self.timeText(context.date))
                if batteryLevel >= 0 {
                    Text("·").accessibilityHidden(true)
                    Image(systemName: Self.batterySymbol(level: batteryLevel)).accessibilityHidden(true)
                    Text("\(Int((batteryLevel * 100).rounded()))%")
                    if batteryState == .charging || batteryState == .full { Text("充电中") }
                }
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(foreground)
            .accessibilityElement(children: .combine)
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            batteryLevel = UIDevice.current.batteryLevel
            batteryState = UIDevice.current.batteryState
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            batteryLevel = UIDevice.current.batteryLevel
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            batteryState = UIDevice.current.batteryState
            batteryLevel = UIDevice.current.batteryLevel
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func timeText(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
    private static func batterySymbol(level: Float) -> String {
        switch level {
        case 0.95...: return "battery.100"
        case 0.65...: return "battery.75"
        case 0.40...: return "battery.50"
        case 0.15...: return "battery.25"
        default: return "battery.0"
        }
    }
}

extension View {
    /// 实心的工具层压在正文之上，材质与边线沿用当前典藏主题（TXT / EPUB / 漫画共用）。
    func readingControlSurface(illustrated spansWidth: Bool = false) -> some View {
        let activeTheme = Theme.direction
        let shape = RoundedRectangle(cornerRadius: spansWidth ? 0 : Theme.radius, style: .continuous)
        return self.padding(.horizontal, Theme.space3).padding(.vertical, Theme.space2)
            .background(activeTheme == .paperEdit ? Theme.bg : Theme.surface, in: shape)
            .overlay {
                if !spansWidth && activeTheme.collectionIndex != nil {
                    shape.strokeBorder(Theme.chromeStrokeColor, lineWidth: Theme.chromeStrokeWidth)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                if spansWidth {
                    Rectangle().fill(Theme.chromeStrokeColor).frame(height: Theme.chromeStrokeWidth)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .shadow(color: spansWidth || activeTheme == .swissGrid ? .clear : Color.black.opacity(0.08), radius: 12, x: 0, y: 4)
    }

    func readerToolTile(selected: Bool, prominent: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(14, Theme.buttonRadius), style: .continuous)
        return self.background {
            if selected || prominent { shape.fill(Theme.accentSoft) }
        }
        .overlay {
            if selected {
                shape.strokeBorder(Theme.accent, lineWidth: Theme.ruleMedium)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

private extension View {
    /// 阅读工具采用实体圆角表面，深浅取决于正文纸色，而非系统材质。
    func readerPaperPanel(paper: Color, ink: Color) -> some View {
        self.background(paper, in: RoundedRectangle(cornerRadius: Theme.heroRadius, style: .continuous))
    }
}

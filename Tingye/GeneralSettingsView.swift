import SwiftUI
import UserNotifications

/// 通用设置的存储键，集中在一处，避免散落的字符串拼错。
enum GeneralSettings {
    static let resumeOnLaunchKey = "launch.resume"
    static let hapticsKey = "haptics.enabled"
    static let goalNoticeKey = "goal.notice"
    static let hideHomeIndicatorKey = "reader.hideHomeIndicator"
    static let keepAwakeKey = "reader.keepAwake"
    static let extraDimKey = "reader.extraDim"
    static let warmthKey = "reader.warmth"
    static let singleHandNextKey = "reader.singleHandNext"
    static var hapticsEnabled: Bool { UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true }
    static var goalNoticeEnabled: Bool { UserDefaults.standard.object(forKey: goalNoticeKey) as? Bool ?? true }

    /// 今天的累计时长刚跨过目标时提示一次（App 内提示；在后台听书时发本地通知）。
    @MainActor static func celebrateIfGoalReached(before: Double, after: Double, model: AppModel) {
        guard goalNoticeEnabled else { return }
        let goal = Double((UserDefaults.standard.object(forKey: "goal.dailyMinutes") as? Int ?? 30) * 60)
        guard before < goal, after >= goal else { return }
        let text = String(format: L("今日 %lld 分钟阅读目标已达成。"), Int(goal / 60))
        if UIApplication.shared.applicationState == .active {
            model.notify(text)
        } else {
            let content = UNMutableNotificationContent()
            content.title = L("目标达成"); content.body = text; content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "tingye.goal." + AppModel.dayKey(Date()), content: content, trigger: nil))
        }
        // 达标后撤掉今天剩下的每日提醒。
        ReadingReminder.refresh(model: model)
    }
}

/// 通用设置：启动续读、达标提示、震动反馈、阅读时隐藏 Home 指示条。
struct GeneralSettingsView: View {
    @AppStorage(GeneralSettings.hapticsKey) private var haptics = true
    @AppStorage(GeneralSettings.goalNoticeKey) private var goalNotice = true
    @AppStorage(GeneralSettings.hideHomeIndicatorKey) private var hideHomeIndicator = true
    @AppStorage(GeneralSettings.keepAwakeKey) private var keepAwake = true
    @AppStorage(GeneralSettings.singleHandNextKey) private var singleHandNext = false
    @AppStorage(ComicPreset.defaultKey) private var comicMode = "ltr"

    private var currentLanguage: String {
        let code = Bundle.main.preferredLocalizations.first ?? "zh-Hans"
        return ["zh-Hans": "简体中文", "zh-Hant": "繁體中文", "en": "English", "ja": "日本語"][code] ?? code
    }

    var body: some View {
        SettingsPage(title: "通用设置", detail: "语言、漫画方向与设备交互，只影响这台设备。") {
            SettingsGroup(title: "语言与漫画", footer: "支持简体中文、繁體中文、English、日本語；漫画方向用于未单独设置过的漫画。") {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: { HairlineRow(title: "语言", value: currentLanguage, disclosure: true) }
                .accessibilityIdentifier("general.language")
                VStack(alignment: .leading, spacing: Theme.space2) {
                    Text("默认漫画阅读方式").font(Theme.sans(15))
                    SegmentedBar(options: ComicPreset.modes.map(\.value), selection: comicMode,
                                 title: { value in ComicPreset.modes.first { $0.value == value }?.label ?? value },
                                 onSelect: { comicMode = $0 })
                        .accessibilityIdentifier("general.comicMode")
                }
                .padding(.top, Theme.space3)
            }
            SettingsGroup(title: "交互与显示", footer: "单手翻页开启后，分页阅读轻点左右边缘均翻向下一页（右滑仍可回上一页）；屏幕常亮仅在阅读与听书页生效。") {
                HairlineRow { Toggle("达成每日目标时提示", isOn: $goalNotice).accessibilityIdentifier("general.goalNotice") }
                HairlineRow { Toggle("震动反馈", isOn: $haptics).accessibilityIdentifier("general.haptics") }
                HairlineRow { Toggle("阅读时自动隐藏 Home 指示条", isOn: $hideHomeIndicator).accessibilityIdentifier("general.hideHomeIndicator") }
                HairlineRow { Toggle("单手轻点翻下一页", isOn: $singleHandNext).accessibilityIdentifier("general.singleHandNext") }
                HairlineRow(showsDivider: false) { Toggle("阅读与听书时保持屏幕常亮", isOn: $keepAwake).accessibilityIdentifier("general.keepAwake") }
            }
        }
        .navigationTitle("通用设置").navigationBarTitleDisplayMode(.inline)
    }
}

/// D 单元设置构图：仅组合 A 单元的 Masthead / PaperCard / HairlineRow。
struct SettingsPage<Content: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                if Theme.direction.collectionIndex != nil {
                    EditionIntro(title: title, detail: detail)
                } else {
                    Masthead(title: title, subtitle: detail, titleSize: 28)
                }
                content
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, Theme.space5)
            .frame(maxWidth: Theme.pageWidth).frame(maxWidth: .infinity)
        }
        .paperBackground().foregroundStyle(Theme.ink).tint(Theme.accent)
        .toolbarBackground(Theme.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.space3) {
            if let title { SectionHeader(title: title) }
            if Theme.direction.collectionIndex != nil {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, Theme.direction == .paperEdit ? 0 : Theme.space3)
                    .padding(.vertical, Theme.space2)
                    .glassCard()
            } else {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, Theme.space1)
                    .padding(.vertical, Theme.space2)
            }
            if let footer {
                Text(L(footer)).font(Theme.sans(13)).foregroundStyle(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.space1)
            }
        }
        .buttonStyle(.plain)
    }
}

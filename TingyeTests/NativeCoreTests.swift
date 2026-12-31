import XCTest
import SwiftUI
import AVFoundation
import CoreText
import CoreSpotlight
import Combine
@testable import Tingye

final class NativeCoreTests: XCTestCase {
    @MainActor private func withDirectionDefaults(_ body: (UserDefaults, String) -> Void) {
        let defaults = UserDefaults.standard, key = AppThemeDirection.storageKey
        let previous = defaults.object(forKey: key)
        defer {
            if let previous { defaults.set(previous, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }
        body(defaults, key)
    }

    @MainActor private func forEachThemeTrait(_ check: (AppThemeDirection, UITraitCollection) -> Void) {
        withDirectionDefaults { defaults, key in
            for direction in AppThemeDirection.allCases {
                defaults.set(direction.rawValue, forKey: key)
                for style in [UIUserInterfaceStyle.light, .dark] {
                    for contrast in [UIAccessibilityContrast.normal, .high] {
                        check(direction, UITraitCollection(traitsFrom: [UITraitCollection(userInterfaceStyle: style),
                            UITraitCollection(accessibilityContrast: contrast)]))
                    }
                }
            }
        }
    }

    @MainActor private func assertColor(_ actual: Color, _ expected: UIColor, _ traits: UITraitCollection, _ message: String) {
        func components(_ color: UIColor) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a), message)
            return [r, g, b, a]
        }
        for (a, e) in zip(components(UIColor(actual)), components(expected)) {
            XCTAssertEqual(a, e, accuracy: 0.0001, "\(message), \(traits)")
        }
    }

    @MainActor func testThemePalettesResolveToSpecifiedColors() {
        forEachThemeTrait { direction, traits in
            let dark = traits.userInterfaceStyle == .dark
            let expected: (background: UInt32, accent: UInt32) = switch direction {
            case .terracotta: dark ? (0x221B18, 0xF59E89) : (0xF7F2E7, 0xA3301F)
            case .moss: dark ? (0x17241F, 0x8FD6BE) : (0xECF3EE, 0x1F6B57)
            case .press: dark ? (0x1A1B1D, 0xE4E7EC) : (0xF4F4F2, 0x1E2530)
            case .night: (0x14202A, 0xF2B65E)
            case .paperEdit: dark ? (0x172221, 0x93D3C7) : (0xF1F4EE, 0x24675F)
            case .distantPeaks: dark ? (0x1F1716, 0xF2AC8E) : (0xFAF1EB, 0x94452F)
            case .soundField: (0x1A0F14, 0xF0C987)
            case .swissGrid: dark ? (0x0F1B26, 0x8CCBF2) : (0xF3F8FB, 0x0B5A8C)
            case .parisLove: dark ? (0x231A22, 0xFF9C8F) : (0xFBF3E9, 0xB0322E)
            case .leftBankCafe: dark ? (0x241C14, 0xF2B872) : (0xFBF4E3, 0x8A4B12)
            case .seineNight: (0x0E1433, 0xFFB86B)
            case .provenceHoliday: dark ? (0x121C2A, 0x9DB9F0) : (0xF2F6F8, 0x1F3F7A)
            case .mangaShonen: dark ? (0x16181A, 0xFF9447) : (0xF1F2F0, 0xB34700)
            case .mangaShojo: dark ? (0x1B1526, 0xCDA8FF) : (0xF8F4FF, 0x6E35B8)
            case .mangaNoir: (0x0B0D12, 0x3EF0DC)
            case .mangaPop: dark ? (0x141C16, 0xFF8A75) : (0xEAF6E6, 0xC2331F)
            }
            assertColor(Theme.bg, UIColor(hex: expected.background), traits, "background")
            assertColor(Theme.accent, UIColor(hex: expected.accent), traits, "accent")
            let palette = ThemePalette.palette(for: direction)
            let colors: [String: UIColor] = [
                "bg": UIColor(palette.bg), "surface": UIColor(palette.surface), "surface2": UIColor(palette.surface2),
                "ink": UIColor(palette.ink), "ink2": UIColor(palette.ink2), "line": UIColor(palette.line),
                "accent": UIColor(palette.accent), "accentSoft": UIColor(palette.accentSoft),
                "clay": UIColor(palette.clay), "onClay": UIColor(palette.onClay)
            ]
            let aliases: [(String, Color, String)] = [("focus", Theme.focus, "clay"), ("marker", Theme.marker, "clay"),
                ("onMarker", Theme.onMarker, "onClay"), ("onInk", Theme.onInk, "bg"), ("clayDeep", Theme.clayDeep, "accent"),
                ("claySoft", Theme.claySoft, "accentSoft"), ("rulePaint", Theme.rulePaint, "ink"), ("cardEdge", Theme.cardEdge, "line"),
                ("onAccent", Theme.onAccent, "bg"), ("link", Theme.link, "accent"), ("readingHighlight", Theme.readingHighlight, "accentSoft"),
                ("hero", Theme.hero, "surface"), ("heroInk", Theme.heroInk, "ink"), ("heroButtonInk", Theme.heroButtonInk, "ink"),
                ("forest", Theme.forest, "accent"), ("onForest", Theme.onForest, "bg"), ("wash", Theme.wash, "accentSoft"),
                ("warm", Theme.warm, "surface2"), ("onWarm", Theme.onWarm, "ink2"), ("gold", Theme.gold, "ink2"),
                ("goldSoft", Theme.goldSoft, "surface2"), ("jade", Theme.jade, "accent"), ("jadeSoft", Theme.jadeSoft, "accentSoft"),
                ("indigo", Theme.indigo, "accent"), ("indigoSoft", Theme.indigoSoft, "accentSoft"), ("ochre", Theme.ochre, "ink2"),
                ("plum", Theme.plum, "accent"), ("amberOnDark", Theme.amberOnDark, "clay")]
            for (name, color, source) in aliases { assertColor(color, colors[source]!, traits, "\(direction).\(name)") }
            assertColor(Theme.lineField, colors["ink"]!.resolvedColor(with: traits).withAlphaComponent(dark ? 0.16 : 0.14), traits, "\(direction).lineField")
        }
    }

    @MainActor func testPersistedDirectionUpdatesLiveColorsAndMetrics() {
        withDirectionDefaults { defaults, key in
            XCTAssertEqual(key, "app.uiDirection")
            defaults.removeObject(forKey: key)
            XCTAssertEqual(AppThemeDirection.current, .terracotta)
            XCTAssertEqual(AppThemeDirection.essentials, [.terracotta, .moss, .press, .night])
            XCTAssertEqual(AppThemeDirection.allCases.count, 16)
            XCTAssertEqual(AppThemeDirection.collection.count, 8)
            XCTAssertEqual(AppThemeDirection.manga.count, 4)
            XCTAssertEqual(AppThemeDirection.collection, [.paperEdit, .distantPeaks, .swissGrid, .soundField, .parisLove, .leftBankCafe, .seineNight, .provenceHoliday])
            XCTAssertEqual(AppThemeDirection.essentials + AppThemeDirection.collection + AppThemeDirection.manga, AppThemeDirection.allCases)
            XCTAssertEqual(AppThemeDirection.collection.compactMap(\.collectionIndex), Array(1...8))
            XCTAssertEqual(AppThemeDirection.manga.compactMap(\.collectionIndex), Array(9...12))
            XCTAssertEqual(Set(AppThemeDirection.collection.map(\.collectionTag)).count, 8)
            XCTAssertEqual((AppThemeDirection.collection + AppThemeDirection.manga).map(\.collectionNumeral),
                           ["Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ", "Ⅵ", "Ⅶ", "Ⅷ", "Ⅸ", "Ⅹ", "Ⅺ", "Ⅻ"])
            XCTAssertTrue(AppThemeDirection.essentials.allSatisfy { $0.collectionIndex == nil })
            XCTAssertEqual(AppThemeDirection.frenchStickerbook, [.parisLove, .leftBankCafe, .seineNight, .provenceHoliday])
            XCTAssertTrue(AppThemeDirection.frenchStickerbook.allSatisfy { $0.isFrenchStickerbook && !$0.isManga })
            XCTAssertEqual(AppThemeDirection.allCases.filter(\.forcesDarkAppearance), [.night, .soundField, .seineNight, .mangaNoir])
            let legacy: [String: AppThemeDirection] = [
                "warmPaper": .terracotta, "editorial": .terracotta, "teaSmoke": .moss,
                "systemClear": .press, "moonWhite": .press, "nightInkGold": .night,
                "pineSoot": .night, "oledCyan": .night, "unknown": .terracotta,
                "terracotta": .terracotta, "moss": .moss, "press": .press, "night": .night,
                "letterpress": .paperEdit, "terracottaSteps": .paperEdit, "sakura": .paperEdit, "orbit": .paperEdit,
                "mintGallery": .distantPeaks, "pineWorkshop": .distantPeaks, "glass": .distantPeaks, "porcelain": .distantPeaks,
                "deepSpaceRadio": .soundField, "beeswaxRoom": .soundField, "pixel": .soundField, "manga": .soundField,
                "cyanotype": .swissGrid, "grapeGallery": .swissGrid, "witch": .swissGrid, "film": .swissGrid
            ]
            for (raw, theme) in legacy {
                defaults.set(raw, forKey: key)
                XCTAssertEqual(AppThemeDirection.current, theme, raw)
            }
            let radii: [CGFloat] = [12, 16, 8, 14, 18, 20, 12, 22, 20, 10, 26, 22, 3, 14, 2, 6]
            XCTAssertEqual(radii.count, AppThemeDirection.allCases.count, "防止 zip 截断遗漏新增主题")
            for (theme, radius) in zip(AppThemeDirection.allCases, radii) {
                defaults.set(theme.rawValue, forKey: key)
                XCTAssertEqual(AppThemeDirection.current, theme)
                XCTAssertEqual(Theme.radius, radius)
                XCTAssertEqual(ReaderPreferences().kind.rawValue, theme.rawValue)
                XCTAssertEqual(ReaderPreferences(paper: theme.rawValue).kind.rawValue, theme.rawValue)
                XCTAssertEqual(ReaderPreferences(paper: "ancient").kind, .terracotta)
            }
        }
    }

    @MainActor func testFocusTextContrastInBothAppearances() {
        forEachThemeTrait { direction, traits in
            let pairs: [(Color, Color)] = [(Theme.ink, Theme.bg), (Theme.ink2, Theme.bg), (Theme.ink3, Theme.bg),
                (Theme.accent, Theme.bg), (Theme.onClay, Theme.clay), (Theme.ink, Theme.readingHighlight), (Theme.ink3, Theme.surface2),
                (Theme.accent, Theme.accentSoft), (Theme.onInk, Theme.ink), (Theme.ink2, Theme.surface), (Theme.ink3, Theme.surface),
                (Theme.heroInk, Theme.hero), (Theme.ink2, Theme.hero), (Theme.accent, Theme.hero), (Theme.onMarker, Theme.marker)]
            for (text, background) in pairs {
                let fg = UIColor(text).resolvedColor(with: traits), bg = UIColor(background).resolvedColor(with: traits)
                // 按实际背景合成前景色后再计算 WCAG 对比度。
                func rgba(_ color: UIColor) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a))
                    return (r, g, b, a)
                }
                let (r, g, b, a) = rgba(fg), (br, bgGreen, bb, ba) = rgba(bg)
                XCTAssertEqual(ba, 1, accuracy: 0.0001)
                let visible = UIColor(red: r*a + br*(1-a), green: g*a + bgGreen*(1-a), blue: b*a + bb*(1-a), alpha: 1)
                XCTAssertGreaterThanOrEqual(visible.contrastRatio(with: bg), 4.5, "\(direction), \(traits): \(fg) / \(bg)")
            }
        }
    }

    func testSMBAddressParsing() {
        XCTAssertEqual(SMBAccess.target("smb://192.168.1.10"), .init(host: "192.168.1.10", port: 445))
        XCTAssertEqual(SMBAccess.target("nas.local:1445"), .init(host: "nas.local", port: 1445))
        XCTAssertEqual(SMBAccess.target(" smb://NAS/Books "), .init(host: "NAS", port: 445))
        XCTAssertNil(SMBAccess.target("https://nas.local"))
        XCTAssertNil(SMBAccess.target("smb://"))
    }

    func testWiFiTransferRequiresToken() {
        let token = WiFiTransferServer.makeToken()
        XCTAssertEqual(token.count, 6)
        XCTAssertFalse(token.contains { "0o1il".contains($0) })
        XCTAssertEqual(TransferRoute.resolve("/\(token)", token: token), .page)
        XCTAssertEqual(TransferRoute.resolve("/\(token)/?from=qr", token: token), .page)
        XCTAssertEqual(TransferRoute.resolve("/\(token)/upload", token: token), .upload)
        XCTAssertEqual(TransferRoute.resolve("/", token: token), .forbidden)
        XCTAssertEqual(TransferRoute.resolve("/upload", token: token), .forbidden)
        XCTAssertEqual(TransferRoute.resolve("/wrong1/upload", token: token), .forbidden)
        XCTAssertEqual(TransferRoute.resolve("/", token: ""), .forbidden)
    }

    func testManualShelfOrderPutsNewBooksFirstAndMovesWithinVisible() {
        func entry(_ id: String, added: Double) -> ShelfEntry {
            var e = ShelfEntry(book: Book(id: id, title: id, format: "TXT", chapters: [Chapter(title: "一", text: "文")]))
            e.addedAt = added; return e
        }
        let rows = [entry("a", added: 1), entry("b", added: 2), entry("c", added: 3), entry("new", added: 9)]
        XCTAssertEqual(ManualShelfOrder.sorted(rows, kind: "books", order: ["c", "a", "b"]).map(\.id), ["new", "c", "a", "b"])
    }

    func testStorageSizeCountsNestedFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("storage-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a/b"), withIntermediateDirectories: true)
        try Data(count: 10_000).write(to: folder.appendingPathComponent("a/b/x.bin"))
        try Data(count: 5_000).write(to: folder.appendingPathComponent("y.bin"))
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertGreaterThanOrEqual(StorageUsage.size(of: folder), 15_000)
        XCTAssertEqual(StorageUsage.size(of: folder.appendingPathComponent("missing")), 0)
        XCTAssertFalse(StorageUsage.Kind.library.clearable, "书库不能在空间整理里一键清掉")
    }

    func testCustomTTSEndpointAcceptsHttpsAndLocalHttpOnly() {
        XCTAssertEqual(CloudSpeech.customSpeechEndpoint("https://api.example.com/v1/")?.absoluteString, "https://api.example.com/v1/audio/speech")
        XCTAssertEqual(CloudSpeech.customSpeechEndpoint("https://api.example.com/v1/audio/speech")?.absoluteString, "https://api.example.com/v1/audio/speech")
        XCTAssertNotNil(CloudSpeech.customSpeechEndpoint("http://192.168.1.20:8000/v1"))
        XCTAssertNotNil(CloudSpeech.customSpeechEndpoint("http://localhost:8880/v1"))
        XCTAssertNotNil(CloudSpeech.customSpeechEndpoint("http://172.20.0.5/v1"))
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("http://api.example.com/v1"), "公网明文 http 会泄露密钥")
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("http://172.40.0.5/v1"))
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("http://10.attacker.com/v1"))
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("http://192.168.evil.com/v1"))
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("ftp://x/v1"))
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("  "))
        let options = VoiceOptions.sanitized(provider: "custom", model: "", voice: "")
        XCTAssertEqual(options.model, "tts-1"); XCTAssertEqual(options.voice, "alloy")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "custom", model: "kokoro", voice: "zf_xiaobei").voice, "zf_xiaobei")
    }

    func testTxtCustomRuleAndMaxLengthSplitting() throws {
        let text = "【楔子】\n开篇。\n【其一】\n春。\n【其二】\n" + String(repeating: "很长的一段话。\n", count: 400)
        // 内置规则不认识【】标题：整本一章，但超长部分被切开。
        let builtIn = BookImporter.splitText(text, title: "书", maxLength: 1000)
        XCTAssertGreaterThan(builtIn.count, 1)
        XCTAssertTrue(builtIn.allSatisfy { $0.text.count <= 1000 })
        // 自定义规则按【】分章，最后一章超长再切。
        let rule = try XCTUnwrap(TxtChapterRules.compile(#"^\s*【.{1,40}】\s*$"#))
        let custom = BookImporter.splitText(text, title: "书", rule: rule, maxLength: 1000)
        XCTAssertEqual(Array(custom.prefix(3).map(\.title)), ["【楔子】", "【其一】", "【其二】（1）"])
        XCTAssertEqual(custom.filter { $0.title.hasPrefix("【其二】") }.map(\.text).joined(separator: "\n").count,
                       String(repeating: "很长的一段话。\n", count: 400).trimmingCharacters(in: .whitespacesAndNewlines).count)
        XCTAssertNil(TxtChapterRules.compile("第(章"), "非法正则不应编译通过")
        XCTAssertNil(TxtChapterRules.compile("   "))
    }

    func testReadingReminderSkipsTodayWhenGoalMetOrTimePassed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 9))!
        let night = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 22))!
        let at21 = 21 * 60
        // 早上、未达标：从今天 21:00 起排 7 天。
        var dates = ReadingReminder.plannedDates(now: morning, minutes: at21, todayMet: false, calendar: calendar)
        XCTAssertEqual(dates.count, 7)
        XCTAssertEqual(calendar.component(.day, from: dates[0]), 22)
        XCTAssertEqual(calendar.component(.hour, from: dates[0]), 21)
        // 今天已读够：今天不提醒，仍排满 7 天。
        dates = ReadingReminder.plannedDates(now: morning, minutes: at21, todayMet: true, calendar: calendar)
        XCTAssertEqual(dates.count, 7)
        XCTAssertEqual(calendar.component(.day, from: dates[0]), 23)
        // 今天时刻已过：从明天开始。
        dates = ReadingReminder.plannedDates(now: night, minutes: at21, todayMet: false, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: dates[0]), 23)
        XCTAssertEqual(calendar.component(.day, from: dates[6]), 29)
    }

    @MainActor func testQuoteShareCardRendersFixedWidthImage() throws {
        let card = QuoteShareCard(text: "真正重要的东西，用眼睛是看不见的。", title: "小王子", author: "圣埃克苏佩里", chapter: "第二十一章")
        let image = try XCTUnwrap(card.render())
        XCTAssertEqual(image.size.width, 900, accuracy: 1)
        XCTAssertGreaterThanOrEqual(image.size.height, 1125)
        XCTAssertEqual(image.scale, 2)
        // 超长摘句向下延展，不截断。
        let long = try XCTUnwrap(QuoteShareCard(text: String(repeating: "很长的一句话，", count: 120), title: "长").render())
        XCTAssertGreaterThan(long.size.height, image.size.height)
    }

    @MainActor func testReadingStreakCountsConsecutiveDaysAndKeepsTodayOpen() {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 9))!
        func key(_ offset: Int) -> String { AppModel.dayKey(calendar.date(byAdding: .day, value: offset, to: today)!) }
        // 昨天、前天连续；今天未读：当前连续 2 天，不归零。
        var seconds = [key(-1): 600.0, key(-2): 120, key(-4): 900, key(-5): 900, key(-6): 900, key(-7): 30]
        var streak = AppModel.readingStreak(seconds, today: today, calendar: calendar)
        XCTAssertEqual(streak.current, 2)
        XCTAssertEqual(streak.longest, 3, "不足一分钟的那天不计入")
        // 今天读满一分钟后连续变 3 天。
        seconds[key(0)] = 60
        streak = AppModel.readingStreak(seconds, today: today, calendar: calendar)
        XCTAssertEqual(streak.current, 3)
        XCTAssertEqual(streak.longest, 3)
        // 断档两天：当前为 0，最长保留。
        streak = AppModel.readingStreak([key(-3): 300, key(-4): 300], today: today, calendar: calendar)
        XCTAssertEqual(streak.current, 0)
        XCTAssertEqual(streak.longest, 2)
        XCTAssertEqual(AppModel.readingStreak([:], today: today, calendar: calendar).longest, 0)
    }

    @MainActor func testFocusReadingPapersHaveReadableTextInBothAppearances() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for paper in ReaderPaper.allCases {
                let prefs = ReaderPreferences(paper: paper.rawValue)
                let background = UIColor(prefs.background).resolvedColor(with: traits)
                for text in [prefs.foreground, prefs.secondary, prefs.accent] {
                    XCTAssertGreaterThanOrEqual(UIColor(text).resolvedColor(with: traits).contrastRatio(with: background), 4.5, paper.rawValue)
                }
            }
        }
    }

    func testCoverlessEditionUsesSavedReadingExcerptAndWholeGraphemes() throws {
        for format in ["TXT", "EPUB"] {
            let book = Book(id: "import-1", title: "风 👩🏻‍🚀和一本书", format: format,
                            chapters: [Chapter(title: "渡口", text: "风吹来。船到了。")])
            var entry = ShelfEntry(book: book)
            XCTAssertNil(entry.editionExcerpt)
            XCTAssertEqual(entry.spineTitle(limit: 4), "风\n👩🏻‍🚀\n和\n…")
            XCTAssertEqual(entry.spineTitle(limit: 6), "风\n👩🏻‍🚀\n和\n一\n本\n书")
            XCTAssertTrue((0..<6).contains(entry.editionIndex))
            entry.intro = " 内容简介 "
            XCTAssertEqual(entry.editionExcerpt, "内容简介")
            entry.progress.position = 1
            entry.progress.anchor = TextAnchor(quote: "船到了。")
            entry.listeningProgress = ReadingProgress(position: 0, anchor: TextAnchor(quote: "风吹来。"))
            let restored = try JSONDecoder().decode(ShelfEntry.self, from: JSONEncoder().encode(entry))
            XCTAssertEqual(restored.editionExcerpt, "船到了。")
            XCTAssertEqual(restored.editionIndex, entry.editionIndex)
            XCTAssertEqual(restored.progress, entry.progress)
            XCTAssertEqual(restored.listeningProgress, entry.listeningProgress)
        }
    }

    @MainActor func testAllThemesKeepLegacyPapersAndBundleTheirArt() {
        let current = ReaderPaper.choices(selected: ReaderPaper.followTheme)
        XCTAssertEqual(AppThemeDirection.allCases.count, 16)
        XCTAssertEqual(current.count, 16)
        XCTAssertEqual(current.map(\.rawValue), AppThemeDirection.allCases.map(\.rawValue))
        for old in ReaderPaper.allCases where !current.contains(old) {
            XCTAssertEqual(ReaderPaper.choices(selected: old.rawValue), current + [old])
            XCTAssertEqual(ReaderPreferences(paper: old.rawValue).kind, old)
        }
        XCTAssertEqual(AppThemeDirection.collection.map(\.directionTitle),
                       ["吉维尼睡莲", "香榭香氛", "蔚蓝海岸", "歌剧魅影", "蒙马特画室", "晨间面包坊", "国庆烟火", "诺曼底海风"])
        XCTAssertEqual(AppThemeDirection.allCases.map(\.directionTitle),
                       ["宣纸朱印", "竹影青瓷", "墨白", "夜读灯", "吉维尼睡莲", "香榭香氛", "蔚蓝海岸", "歌剧魅影",
                        "蒙马特画室", "晨间面包坊", "国庆烟火", "诺曼底海风", "机甲出击", "魔法少女", "赛博霓虹", "四格日常"])
        for theme in AppThemeDirection.allCases {
            XCTAssertNotNil(UIImage(named: theme.artworkName), theme.rawValue)
        }
        XCTAssertEqual(AppThemeDirection.seineNight.previewColorScheme, .dark)
        withDirectionDefaults { defaults, key in
            defaults.set(AppThemeDirection.paperEdit.rawValue, forKey: key)
            let original = UIImage()
            for id in ["sample-guxiang", "sample-chuntian", "sample-stray"] {
                XCTAssertNotNil(Theme.jacket(nil, bookID: id))
                XCTAssertTrue(Theme.jacket(original, bookID: id) === original)
            }
            XCTAssertNil(Theme.jacket(nil, bookID: "imported-book"))
        }
    }

    @MainActor func testFollowingFixedDarkThemeDoesNotReplaceIndependentReaderPaper() {
        withDirectionDefaults { defaults, key in
            let manual = ReaderPreferences(paper: "moss")
            let light = manual.kind.resolve(darkAppearance: false, alwaysLight: true)
            for theme in [AppThemeDirection.soundField, .seineNight, .mangaNoir] {
                defaults.set(theme.rawValue, forKey: key)
                let following = ReaderPreferences().kind
                XCTAssertEqual(following.rawValue, theme.rawValue)
                XCTAssertTrue(following.resolve(darkAppearance: true, alwaysLight: true).isDark)
                XCTAssertEqual(manual.kind, .moss)
                XCTAssertEqual(manual.kind.resolve(darkAppearance: true, alwaysLight: true), light)
            }
        }
    }

    @MainActor func testCollectionAndMangaThemesExposeUniqueBundledAlternateIconsWithoutSwitchingThem() {
        let expected: [AppThemeDirection: String] = [
            .paperEdit: "AppIcon-PaperEdit", .distantPeaks: "AppIcon-DistantPeaks",
            .swissGrid: "AppIcon-SwissGrid", .soundField: "AppIcon-SoundField",
            .parisLove: "AppIcon-ParisLove", .leftBankCafe: "AppIcon-LeftBankCafe",
            .seineNight: "AppIcon-SeineNight", .provenceHoliday: "AppIcon-ProvenceHoliday",
            .mangaShonen: "AppIcon-MangaShonen", .mangaShojo: "AppIcon-MangaShojo",
            .mangaNoir: "AppIcon-MangaNoir", .mangaPop: "AppIcon-MangaPop"
        ]
        for theme in AppThemeDirection.allCases {
            XCTAssertEqual(AppIconController.iconName(for: theme), expected[theme], theme.rawValue)
        }
        let names = AppThemeDirection.allCases.compactMap { AppIconController.iconName(for: $0) }
        XCTAssertEqual(names.count, 12)
        XCTAssertEqual(Set(names).count, 12, "每套精品/漫画主题必须对应不同图标，四套基础主题恢复默认图标")
        #if !targetEnvironment(macCatalyst)
        var bundled = Set<String>()
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            guard let icons = Bundle.main.object(forInfoDictionaryKey: key) as? [String: Any],
                  let alternates = icons["CFBundleAlternateIcons"] as? [String: Any] else { continue }
            bundled.formUnion(alternates.keys)
        }
        for name in names {
            XCTAssertTrue(bundled.contains(name), "生成的应用包缺少 alternate icon：\(name)")
        }
        #endif
    }

    @MainActor func testSpeechHighlightFollowsThemeAccentAndMangaThemesAddUnderline() {
        forEachThemeTrait { direction, traits in
            let highlight = Theme.speechHighlight.resolvedColor(with: traits)
            let accent = UIColor(Theme.accent).resolvedColor(with: traits)
            var hr = CGFloat(0), hg = CGFloat(0), hb = CGFloat(0), ha = CGFloat(0)
            var ar = CGFloat(0), ag = CGFloat(0), ab = CGFloat(0), aa = CGFloat(0)
            highlight.getRed(&hr, green: &hg, blue: &hb, alpha: &ha)
            accent.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
            XCTAssertEqual(hr, ar, accuracy: 0.02, "\(direction.rawValue) 跟读高亮应取主题主色的色相")
            XCTAssertEqual(hg, ag, accuracy: 0.02, "\(direction.rawValue) 跟读高亮应取主题主色的色相")
            XCTAssertEqual(hb, ab, accuracy: 0.02, "\(direction.rawValue) 跟读高亮应取主题主色的色相")
            XCTAssertGreaterThan(ha, 0.2, "\(direction.rawValue) 跟读高亮必须可见")
            XCTAssertEqual(Theme.speechHighlightUnderline != nil, direction.isManga, "\(direction.rawValue) 漫画主题才有下划线装饰")
        }
    }

    @MainActor func testCollectionPaperMatchesAppTokensAndResolvesIndependently() {
        forEachThemeTrait { direction, traits in
            guard direction.collectionIndex != nil else { return }
            let darkAppearance = traits.userInterfaceStyle == .dark
            let preferences = ReaderPreferences(font: "kai", margin: 31, letterSpacing: 0.75)
            let paper = preferences.kind
            let matchingAppearance = paper.resolve(darkAppearance: darkAppearance, alwaysLight: false)
            assertColor(Theme.bg, UIColor(hex: matchingAppearance.background), traits, "\(direction) reader background")
            assertColor(Theme.ink, UIColor(hex: matchingAppearance.foreground), traits, "\(direction) reader foreground")
            assertColor(Theme.ink2, UIColor(hex: matchingAppearance.secondary), traits, "\(direction) reader secondary")
            assertColor(Theme.accent, UIColor(hex: matchingAppearance.accent), traits, "\(direction) reader accent")
            assertColor(Theme.readingHighlight, UIColor(hex: matchingAppearance.highlight), traits, "\(direction) reader highlight")

            let alwaysLight = paper.resolve(darkAppearance: darkAppearance, alwaysLight: true)
            XCTAssertEqual(alwaysLight, paper.resolve(darkAppearance: false, alwaysLight: false))
            var resolved = preferences
            resolved.resolvedPaper = alwaysLight
            assertColor(resolved.background, UIColor(hex: alwaysLight.background), traits, "\(direction) native reader background")
            assertColor(resolved.foreground, UIColor(hex: alwaysLight.foreground), traits, "\(direction) native reader foreground")
            XCTAssertEqual(resolved.font, "kai")
            XCTAssertEqual(resolved.margin, 31)
            XCTAssertEqual(resolved.letterSpacing, 0.75)
        }
    }

    func testFocusDefaultFontDoesNotReplaceExplicitReaderChoices() {
        XCTAssertEqual(ReaderPreferences().font, "system")
        let saved = ReaderPreferences(font: "serif", paper: "ancient")
        XCTAssertEqual(saved.font, "serif")
        XCTAssertEqual(saved.kind, .terracotta)
        XCTAssertEqual(ReaderPreferences(font: "custom:MyFont").font, "custom:MyFont")
    }

    /// 内置阅读字体必须随包注册：字体文件缺失或 PostScript 名写错都会在这里暴露。
    func testBundledReaderFontsAreRegistered() {
        for (key, name) in ReaderPreferences.bundledFonts {
            XCTAssertNotNil(UIFont(name: name, size: 17), "\(key) 的内置字体不可用：\(name)")
            XCTAssertNotNil(ReaderPreferences(font: key).uiFont)
        }
    }

    @MainActor func testEveryCoverAndImageBackdropHasReadableSmallText() {
        withDirectionDefaults { defaults, key in
            for direction in AppThemeDirection.allCases {
                defaults.set(direction.rawValue, forKey: key)
                for style in [UIUserInterfaceStyle.light, .dark] {
                    let traits = UITraitCollection(userInterfaceStyle: style)
                    for name in ["green", "red", "vermilion", "purple", "blue", "ink", "gold", "cream", "unknown"] {
                        let foreground = UIColor(Theme.coverForeground(name)).resolvedColor(with: traits)
                        XCTAssertGreaterThanOrEqual(foreground.contrastRatio(with: Theme.coverUIColor(name).resolvedColor(with: traits)), 4.5, "\(direction.rawValue) / \(name)")
                    }
                }
            }
        }
        for color in [UIColor.white, .yellow, .green, .red, .black, UIColor(hex: 0xFAF0E8)] {
            XCTAssertGreaterThanOrEqual(color.backgroundForWhiteText.contrastRatio(with: .white), 4.5)
        }
    }

    func testResumeActionTitlesAndPriorityFollowActualUse() {
        let fresh = ResumeActions(started: false, lastActivity: .reading, hasListened: false, playing: false)
        XCTAssertEqual(fresh.readingTitle, "开始阅读"); XCTAssertEqual(fresh.listeningTitle, "开始听书")
        XCTAssertFalse(fresh.prefersListening)
        let read = ResumeActions(started: true, lastActivity: .reading, hasListened: false, playing: false)
        XCTAssertEqual(read.readingTitle, "继续阅读"); XCTAssertEqual(read.listeningTitle, "听这本书")
        let heard = ResumeActions(started: true, lastActivity: .listening, hasListened: true, playing: false)
        XCTAssertFalse(heard.prefersListening); XCTAssertEqual(heard.listeningTitle, "继续听")
        XCTAssertEqual(heard.readingTitle, "继续阅读")
        let playing = ResumeActions(started: true, lastActivity: .reading, hasListened: true, playing: true)
        XCTAssertFalse(playing.prefersListening); XCTAssertEqual(playing.listeningTitle, "暂停朗读")
        let onlyHeard = ResumeActions(started: false, lastActivity: .listening, hasListened: true, playing: true)
        XCTAssertEqual(onlyHeard.readingTitle, "开始阅读", "听过不代表已打开正文")
        XCTAssertFalse(onlyHeard.prefersListening, "正在听也不能替换阅读主操作")
    }

    func testOldCatalogDefaultsToReadingAndKeepsOptionalActivity() throws {
        let book = Book(id: "activity-test", title: "行为", format: "TXT", chapters: [.init(title: "正文", text: "一。二。")])
        var row = ShelfEntry(book: book)
        let old = try JSONDecoder().decode(ShelfEntry.self, from: Integrity.encoder().encode(row))
        XCTAssertNil(old.lastActivity); XCTAssertNil(old.hasListened)
        XCTAssertNil(old.listeningProgress); XCTAssertNil(old.lastReadAt)
        row.lastActivity = .listening; row.hasListened = true
        row.listeningProgress = .init(chapter: 0, position: 1, updatedAt: 200)
        row.lastReadAt = 100
        let restored = try JSONDecoder().decode(ShelfEntry.self, from: Integrity.encoder().encode(row))
        XCTAssertEqual(restored.lastActivity, .listening); XCTAssertEqual(restored.hasListened, true)
        XCTAssertEqual(restored.listeningProgress, row.listeningProgress)
        XCTAssertEqual(restored.lastReadAt, row.lastReadAt)
    }

    func testRemainingListeningTimeIsExplicitlyEstimatedAndRateAware() {
        XCTAssertEqual(SpeechEstimate.remainingLabel(characters: 270, rate: 1), "本章约剩 1 分钟")
        XCTAssertEqual(SpeechEstimate.remainingLabel(characters: 540, rate: 1), "本章约剩 2 分钟")
        XCTAssertEqual(SpeechEstimate.remainingLabel(characters: 540, rate: 2), "本章约剩 1 分钟")
        XCTAssertEqual(SpeechEstimate.remainingLabel(characters: 1, rate: 1), "本章约剩不到 1 分钟")
        XCTAssertEqual(SpeechEstimate.remainingLabel(characters: 0, rate: 1), "本章暂无剩余文字")
        XCTAssertEqual(SpeechEstimate.remainingLabel(characters: 270, rate: .nan), "本章约剩 1 分钟")
    }

    @MainActor func testLastActivityPersistsWithoutChangingReadingPosition() async throws {
        try await withDesignModel { model, disk, _ in
            let book = Book(id: "mode", title: "方式", format: "TXT", chapters: [.init(title: "正文", text: "一。二。")])
            try await model.add(book)
            let original = try XCTUnwrap(model.entries.first).progress
            model.recordActivity(.listening, for: book.id)
            XCTAssertFalse(model.resumeActions(for: model.entries[0]).prefersListening)
            XCTAssertEqual(model.resumeActions(for: model.entries[0]).readingTitle, "开始阅读")
            XCTAssertNil(model.entries[0].lastReadAt)
            model.open(model.entries[0])
            XCTAssertFalse(model.resumeActions(for: model.entries[0]).prefersListening)
            XCTAssertEqual(model.resumeActions(for: model.entries[0]).listeningTitle, "继续听")
            model.flushPendingSaves()
            let saved = try XCTUnwrap(disk.catalog().first)
            XCTAssertEqual(saved.lastActivity, .reading); XCTAssertEqual(saved.hasListened, true)
            XCTAssertNotNil(saved.lastReadAt)
            XCTAssertEqual(saved.progress, original)
        }
    }

    @MainActor func testListeningCallbacksDoNotOverwriteReadingProgressOrICloud() async throws {
        let store = MemoryKeyValueStore()
        try await withDesignModel(syncStore: store) { model, disk, _ in
            let book = self.readingFirstBook("separate-sync")
            try await model.add(book)
            model.recordActivity(.reading, for: book.id)
            model.saveProgress(book.id, chapter: 1, position: 2)
            let before = try XCTUnwrap(model.entries.first)
            let synced = try JSONSerialization.data(withJSONObject: store.values, options: .sortedKeys)
            model.player.onProgress?(book.id, 0, 1)
            let after = try XCTUnwrap(model.entries.first)
            XCTAssertEqual(after.progress, before.progress, "声音回调不能覆盖正在阅读的位置或时间戳")
            XCTAssertEqual(after.lastReadAt, before.lastReadAt)
            XCTAssertEqual(after.listeningProgress?.chapter, 0)
            XCTAssertEqual(after.listeningProgress?.position, 1)
            XCTAssertEqual(model.readingRecency(for: after), model.readingRecency(for: before))
            XCTAssertEqual(try JSONSerialization.data(withJSONObject: store.values, options: .sortedKeys), synced,
                           "听书进度不能写入跨设备阅读位置")
            model.flushPendingSaves()
            let persisted = try XCTUnwrap(disk.catalog().first)
            XCTAssertEqual(persisted.progress, before.progress)
            XCTAssertEqual(persisted.listeningProgress, after.listeningProgress)
        }
    }

    @MainActor func testIndependentReadingAndListeningPositionsSurviveReload() async throws {
        try await withSystemVoice {
            try await self.withDesignModel { model, disk, _ in
                let book = self.readingFirstBook("separate-reload")
                try await model.add(book)
                model.recordActivity(.reading, for: book.id)
                model.saveProgress(book.id, chapter: 1, position: 2)
                model.saveListeningProgress(book.id, chapter: 0, position: 1)
                model.flushPendingSaves()
                let saved = try XCTUnwrap(disk.catalog().first)
                let suite = "tests.reading-reload." + UUID().uuidString
                let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
                defaults.set(false, forKey: ProgressSync.enabledKey)
                defer { defaults.removePersistentDomain(forName: suite) }
                let reopened = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
                defer { reopened.player.stop(); reopened.flushPendingSaves() }
                let loaded = try await reopened.loadBook(book.id)
                reopened.startListening(loaded, showPlayer: false)
                reopened.player.pause()
                XCTAssertEqual(reopened.player.chapter, 0)
                XCTAssertEqual(reopened.player.position, 1, "重新启动听书应恢复独立的听书位置")
                reopened.open(try XCTUnwrap(reopened.entries.first))
                XCTAssertEqual(reopened.selectedBook?.id, book.id)
                XCTAssertEqual(reopened.entries.first?.progress, saved.progress,
                               "重新打开正文必须仍能恢复第2章的阅读位置")
                XCTAssertEqual(reopened.player.chapter, 0, "打开正文不能拖动声音位置")
                XCTAssertEqual(reopened.player.position, 1)
                XCTAssertFalse(reopened.showingPlayer)
            }
        }
    }

    @MainActor func testLegacyListeningFallsBackOnceThenKeepsItsOwnPosition() async throws {
        try await withSystemVoice {
            try await self.withDesignModel { model, _, _ in
                let book = self.readingFirstBook("legacy-listening")
                try await model.add(book, progress: .init(chapter: 1, position: 1, updatedAt: 100))
                XCTAssertNil(model.entries.first?.listeningProgress)
                model.startListening(book, showPlayer: false)
                model.player.pause()
                XCTAssertEqual(model.player.chapter, 1)
                XCTAssertEqual(model.player.position, 1, "旧书库没有听书字段时从原有阅读位置开始")
                XCTAssertEqual(model.entries.first?.listeningProgress?.position, 1)
                model.saveProgress(book.id, chapter: 0, position: 2)
                let reading = try XCTUnwrap(model.entries.first).progress
                model.player.stop()
                model.startListening(book, showPlayer: false)
                model.player.pause()
                XCTAssertEqual(model.player.chapter, 1)
                XCTAssertEqual(model.player.position, 1, "有独立听书进度后，阅读推进不能改变续听位置")
                XCTAssertEqual(model.entries.first?.progress, reading)
            }
        }
    }

    @MainActor func testExplicitListeningChapterLeavesReadingResumeUntouched() async throws {
        try await withSystemVoice {
            try await self.withDesignModel { model, _, _ in
                let book = self.readingFirstBook("explicit-listening")
                try await model.add(book, progress: .init(chapter: 1, position: 2, updatedAt: 100))
                model.startListening(book, showPlayer: false)
                model.player.pause()
                let reading = try XCTUnwrap(model.entries.first).progress
                model.listen(book.id, chapter: 0, position: 1, showPlayer: false)
                model.player.pause()
                XCTAssertEqual(model.player.chapter, 0)
                XCTAssertEqual(model.player.position, 1)
                XCTAssertEqual(model.entries.first?.progress, reading,
                               "听此章/从这句听只能定位声音，不能改写阅读断点")
                XCTAssertEqual(model.entries.first?.listeningProgress?.chapter, 0)
                XCTAssertEqual(model.entries.first?.listeningProgress?.position, 1)
                XCTAssertFalse(model.showingPlayer, "辅助听书不应自动打开全屏播放器")
            }
        }
    }

    @MainActor func testListeningOnlyBookDoesNotReplaceRecentReading() async throws {
        try await withDesignModel { model, _, _ in
            let readingBook = self.readingFirstBook("reading-recent")
            let listeningBook = self.readingFirstBook("listening-only")
            try await model.add(readingBook)
            try await model.add(listeningBook)
            model.open(try XCTUnwrap(model.entries.first { $0.id == readingBook.id }))
            model.saveProgress(readingBook.id, chapter: 1, position: 1)
            model.recordActivity(.listening, for: listeningBook.id)
            model.saveListeningProgress(listeningBook.id, chapter: 1, position: 2)
            let heard = try XCTUnwrap(model.entries.first { $0.id == listeningBook.id })
            XCTAssertFalse(heard.started, "只听过的书不能标成已读")
            XCTAssertNil(heard.lastReadAt)
            XCTAssertEqual(model.readingRecency(for: heard), 0)
            XCTAssertEqual(model.resumeActions(for: heard).readingTitle, "开始阅读")
            XCTAssertEqual(model.resumeActions(for: heard).listeningTitle, "继续听")
            XCTAssertEqual(model.lastReadingBook?.id, readingBook.id,
                           "最近阅读与启动续读不能被新的听书回调抢走")
        }
    }

    @MainActor func testLastListenableBookExcludesComicsAndLockedHiddenBooks() async throws {
        try await withDesignModel { model, _, _ in
            let visible = ShelfEntry(book: self.readingFirstBook("visible"), progress: .init(updatedAt: 10))
            var hidden = ShelfEntry(book: self.readingFirstBook("hidden"), progress: .init(updatedAt: 20))
            hidden.hidden = true
            var comic = ShelfEntry(book: self.readingFirstBook("comic"), progress: .init(updatedAt: 30))
            comic.format = "CBZ"
            model.entries = [hidden, comic]
            XCTAssertNil(model.lastListenableBook)
            model.entries.append(visible)
            XCTAssertEqual(model.lastListenableBook?.id, visible.id)
            model.hiddenUnlocked = true
            XCTAssertEqual(model.lastListenableBook?.id, hidden.id)
        }
    }

    @MainActor func testPreviouslyOpenBookCanBeEvictedAfterItCloses() async throws {
        try await withDesignModel { model, _, _ in
            let reading = self.readingFirstBook("pinned")
            try await model.add(reading)
            model.open(try XCTUnwrap(model.entries.first))
            for index in 0..<4 { try await model.add(self.readingFirstBook("other-\(index)")) }
            XCTAssertNotNil(model.locatorAnchor(bookID: reading.id, chapter: 0, position: 0), "阅读中的书仍要生成定位锚点")
            model.selectedBook = nil
            try await model.add(self.readingFirstBook("another"))
            XCTAssertNil(model.locatorAnchor(bookID: reading.id, chapter: 0, position: 0), "关闭后应允许淘汰最早缓存的书")
            let reloaded = try await model.loadBook(reading.id)
            XCTAssertEqual(reloaded, reading)
        }
    }

    @MainActor func testRemoteReadingMergePreservesIndependentListeningPosition() throws {
        let store = MemoryKeyValueStore()
        let suite = "tests.reading-merge." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: ProgressSync.enabledKey)
        let sync = ProgressSync(store: store, defaults: defaults, account: { true })
        let book = readingFirstBook("separate-merge")
        var local = ShelfEntry(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 100))
        local.listeningProgress = .init(chapter: 1, position: 2, updatedAt: 300)
        local.lastReadAt = 150
        store.values[ProgressSync.key(local)] = ["c": 1, "p": 0, "t": 200.0]
        let merged = sync.merge([local], protected: [])
        XCTAssertEqual(merged.applied, [book.id])
        let result = try XCTUnwrap(merged.entries.first)
        XCTAssertEqual(result.progress, ReadingProgress(chapter: 1, position: 0, updatedAt: 200))
        XCTAssertEqual(result.listeningProgress, local.listeningProgress)
        XCTAssertEqual(result.lastReadAt, local.lastReadAt)
    }

    @MainActor func testRemoteReadingUpdatesDoNotStopPausedOrPlayingAudio() async throws {
        try await withSystemVoice {
            let store = MemoryKeyValueStore()
            try await self.withDesignModel(syncStore: store) { model, _, _ in
                let book = self.readingFirstBook("audio-survives-reading-sync")
                try await model.add(book, progress: .init(chapter: 1, position: 2, updatedAt: 100))
                model.startListening(book, showPlayer: false, from: .init(chapter: 0, position: 1))
                model.player.pause()
                let row = try XCTUnwrap(model.entries.first)
                let savedListening = row.listeningProgress
                store.values[ProgressSync.key(row)] = ["c": 0, "p": 2, "t": 200.0]
                model.pullProgress()
                XCTAssertEqual(model.entries.first?.progress, ReadingProgress(chapter: 0, position: 2, updatedAt: 200))
                XCTAssertEqual(model.entries.first?.listeningProgress, savedListening)
                XCTAssertEqual(model.player.book?.id, book.id, "同步阅读不能结束已暂停的独立听书会话")
                XCTAssertFalse(model.player.playing)
                XCTAssertEqual(model.player.chapter, 0)
                XCTAssertEqual(model.player.position, 1)
                model.player.resume()
                XCTAssertTrue(model.player.playing)
                store.values[ProgressSync.key(row)] = ["c": 1, "p": 0, "t": 300.0]
                model.pullProgress()
                XCTAssertEqual(model.entries.first?.progress, ReadingProgress(chapter: 1, position: 0, updatedAt: 300),
                               "只在听书时，远端阅读更新仍应合并")
                XCTAssertTrue(model.player.playing, "阅读同步不能中断正在播放的辅助声音")
                XCTAssertEqual(model.player.chapter, 0)
                XCTAssertEqual(model.player.position, 1)
                model.player.pause()
            }
        }
    }

    @MainActor func testUsageTickPrioritizesForegroundReadingAndCountsBackgroundAudioOnce() async throws {
        try await withSystemVoice {
            try await self.withDesignModel { model, _, _ in
                let audioBook = self.readingFirstBook("usage-audio-a")
                let readingBook = self.readingFirstBook("usage-reading-b")
                try await model.add(audioBook)
                try await model.add(readingBook)
                model.startListening(audioBook, showPlayer: false)
                XCTAssertTrue(model.player.playing)
                XCTAssertFalse(model.player.buffering)
                model.setReadingSurface(readingBook.id, visible: true)

                model.recordUsageTick(seconds: 5, appActive: true)
                XCTAssertEqual(model.readingSeconds.values.reduce(0, +), 5, accuracy: 0.001,
                               "听 A 同时读 B 的一个 tick 只能计一次时长")
                XCTAssertEqual(model.sessions.count, 1)
                XCTAssertEqual(model.sessions.first?.bookID, readingBook.id)
                XCTAssertEqual(model.sessions.first?.listening, false)
                XCTAssertEqual(model.sessions.first?.seconds, 5)

                model.recordUsageTick(seconds: 5, appActive: false)
                XCTAssertEqual(model.readingSeconds.values.reduce(0, +), 10, accuracy: 0.001)
                XCTAssertEqual(model.sessions.count, 2)
                XCTAssertEqual(model.sessions.last?.bookID, audioBook.id,
                               "进入后台后应记录仍在播放的 A，不再累计不可见的正文 B")
                XCTAssertEqual(model.sessions.last?.listening, true)
                XCTAssertEqual(model.sessions.last?.seconds, 5)
                XCTAssertEqual(model.sessions.map(\.seconds).reduce(0, +), 10, accuracy: 0.001)

                model.player.pause()
                let before = model.sessions
                model.recordUsageTick(seconds: 5, appActive: false)
                XCTAssertEqual(model.readingSeconds.values.reduce(0, +), 10, accuracy: 0.001)
                XCTAssertEqual(model.sessions, before, "后台暂停后不能继续计听书或残留阅读时长")
            }
        }
    }

    @MainActor func testUsageTickCountsPureReadingOnlyWhileItsSurfaceIsVisible() async throws {
        try await withDesignModel { model, _, _ in
            let book = self.readingFirstBook("usage-reading-only")
            try await model.add(book)
            XCTAssertNil(model.player.book)
            model.setReadingSurface(book.id, visible: true)
            model.recordUsageTick(seconds: 5, appActive: true)
            XCTAssertEqual(model.readingSeconds.values.reduce(0, +), 5, accuracy: 0.001)
            XCTAssertEqual(model.sessions.count, 1)
            XCTAssertEqual(model.sessions.first?.bookID, book.id)
            XCTAssertEqual(model.sessions.first?.listening, false)
            XCTAssertEqual(model.sessions.first?.seconds, 5)

            let before = model.sessions
            model.recordUsageTick(seconds: 5, appActive: false)
            XCTAssertEqual(model.sessions, before, "没有声音时进入后台不能计阅读")
            model.setReadingSurface(book.id, visible: false)
            XCTAssertNil(model.visibleReadingBookID)
            model.recordUsageTick(seconds: 5, appActive: true)
            XCTAssertEqual(model.readingSeconds.values.reduce(0, +), 5, accuracy: 0.001)
            XCTAssertEqual(model.sessions, before, "离开正文后首页或播放器停留不能计为阅读")
        }
    }

    func testReaderSearchReturnsRepeatedMatchesWithDistinctLocations() {
        let chapters = [Chapter(title: "第一章", text: "晨光。晨光。"), Chapter(title: "第二章", text: "晨光。")]
        let matches = ReaderSearch.matches(in: chapters, query: "晨光")
        XCTAssertEqual(matches.map(\.index), [0, 0, 1], "同章重复文字应各有一个可跳转的结果")
        XCTAssertEqual(matches.map(\.offset), [0, 3, 0])
        XCTAssertEqual(Set(matches.map(\.id)).count, 3)
        XCTAssertTrue(matches.allSatisfy { $0.snippet.contains("晨光") })
    }

    func testReaderSearchUsesUTF16OffsetsAfterEmoji() {
        let text = "📖 夜风。📖 夜风。"
        let matches = ReaderSearch.matches(in: [Chapter(title: "夜读", text: text)], query: "夜风")
        XCTAssertEqual(matches.map(\.offset), [3, 9], "正文定位使用 UTF-16，不能按 Swift Character 数定位")
        for match in matches {
            XCTAssertEqual((text as NSString).substring(with: NSRange(location: match.offset, length: 2)), "夜风")
            XCTAssertTrue(match.snippet.contains("📖"), "摘要截取不能破坏组合字符")
        }
    }

    func testReaderSearchHandlesTitleOnlyWhitespaceAndResultLimits() async throws {
        let chapters = [Chapter(title: "A Quiet Chapter", text: "只有正文。"), Chapter(title: "另一章", text: String(repeating: "阅读。", count: 240))]
        let title = ReaderSearch.matches(in: chapters, query: " quiet ")
        XCTAssertEqual(title.count, 1)
        XCTAssertEqual(title.first?.index, 0)
        XCTAssertEqual(title.first?.offset, 0, "仅章名命中时跳到该章开头")
        XCTAssertEqual(title.first?.snippet, "只有正文。")
        XCTAssertTrue(ReaderSearch.matches(in: chapters, query: " \n\t ").isEmpty)
        XCTAssertTrue(ReaderSearch.matches(in: chapters, query: "不存在的文字").isEmpty)
        XCTAssertTrue(ReaderSearch.matches(in: chapters, query: "阅读", limit: 0).isEmpty)
        XCTAssertEqual(ReaderSearch.matches(in: chapters, query: "阅读", limit: 2).map(\.offset), [0, 3])
        XCTAssertEqual(ReaderSearch.matches(in: chapters, query: "阅读").count, 200,
                       "长书中大量命中应限制结果量，不阻塞阅读界面")
    }

    private func readingFirstBook(_ id: String) -> Book {
        let text = (1...4).map { "第\($0)句，" + String(repeating: "安静地阅读，", count: 20) + "这一段结束。" }.joined()
        return Book(id: id, title: id, format: "TXT", chapters: [.init(title: "第一章", text: text), .init(title: "第二章", text: text)])
    }

    @MainActor private func withSystemVoice(_ action: () async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let keys = ["voice.provider", "voice.rate", "voice.roles"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defaults.set("system", forKey: "voice.provider")
        defaults.set(1.0, forKey: "voice.rate")
        defaults.set(false, forKey: "voice.roles")
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        try await action()
    }

    @MainActor func testPartialImportsHavePerFileResultsAndDoNotShowSuccessAlerts() async throws {
        try await withDesignModel { model, _, base in
            let good = base.appendingPathComponent("好书.txt"), bad = base.appendingPathComponent("损坏.json")
            try Data("可以读这本书。下一句。".utf8).write(to: good)
            try Data("broken".utf8).write(to: bad)
            try await model.importWithFeedback([good, bad])
            let report = try XCTUnwrap(model.importReport)
            XCTAssertTrue(report.finished); XCTAssertEqual(report.successes, 1); XCTAssertEqual(report.failures, 1)
            XCTAssertEqual(report.completed, 2); XCTAssertEqual(report.items.map(\.name), ["好书.txt", "损坏.json"])
            if case .failed(let reason) = report.items[1].state { XCTAssertTrue(reason.contains("损坏")) }
            else { XCTFail("失败文件必须保留可读的原因") }
            XCTAssertEqual(model.entries.count, 1); XCTAssertNil(model.message)
            XCTAssertEqual(model.notice?.importResults, true)
            XCTAssertTrue(model.notice?.text.contains("1 个失败") == true)
            try await model.importWithFeedback([good])
            XCTAssertEqual(model.importReport?.successes, 1); XCTAssertEqual(model.importReport?.failures, 0)
            XCTAssertNil(model.message)
        }
    }

    @MainActor func testReimportKeepsHiddenGroupAndActivityWhileUpdatingBookAndReadingPosition() async throws {
        try await withDesignModel { model, disk, base in
            let original = self.readingFirstBook("reimport")
            try await model.add(original)
            model.updateEntries([original.id]) { entry in
                entry.hidden = true
                entry.group = "科幻/收藏"
                entry.addedAt = 10
                entry.lastReadAt = 20
                entry.lastActivity = .listening
                entry.hasListened = true
            }
            var replacement = original
            replacement.fields["title"] = .string("更新后的书")
            let progress = ReadingProgress(chapter: 1, position: 1, updatedAt: 30)
            let url = base.appendingPathComponent("替换备份.json")
            try Integrity.encoder().encode(BackupPacket(book: replacement, progress: progress)).write(to: url)
            try await model.importFiles([url])

            XCTAssertTrue(model.visibleEntries.isEmpty, "重导入不应公开隐藏书")
            let saved = try XCTUnwrap(disk.catalog().first)
            XCTAssertEqual(saved.title, replacement.title)
            XCTAssertEqual(saved.group, "科幻/收藏")
            XCTAssertTrue(saved.isHidden)
            XCTAssertEqual(saved.addedAt, 10)
            XCTAssertEqual(saved.lastReadAt, 20)
            XCTAssertEqual(saved.lastActivity, .listening)
            XCTAssertEqual(saved.hasListened, true)
            XCTAssertEqual(saved.progress.chapter, progress.chapter)
            XCTAssertEqual(saved.progress.position, progress.position)
        }
    }

    @MainActor func testFailedImportPreservesPendingReadingPositionForNextSave() async throws {
        try await withDesignModel { model, disk, base in
            let book = self.readingFirstBook("kept")
            try await model.add(book)
            let catalog = disk.root.appendingPathComponent("catalog.json")
            let savedCatalog = base.appendingPathComponent("saved-catalog.json")
            let fm = FileManager.default
            try fm.moveItem(at: catalog, to: savedCatalog)
            try fm.createDirectory(at: catalog, withIntermediateDirectories: false)
            model.saveProgress(book.id, chapter: 1, position: 1)
            do {
                try await model.add(self.readingFirstBook("failed-import"))
                XCTFail("目录不可写时应拒绝提交导入")
            } catch {
                XCTAssertEqual(model.entries.map(\.id), [book.id])
            }

            try fm.removeItem(at: catalog)
            try fm.moveItem(at: savedCatalog, to: catalog)
            model.flushPendingSaves()
            let saved = try XCTUnwrap(disk.catalog().first)
            XCTAssertEqual(saved.progress.chapter, 1)
            XCTAssertEqual(saved.progress.position, 1)
        }
    }

    @MainActor private func withDesignModel(syncStore: MemoryKeyValueStore? = nil, _ action: (AppModel, LibraryDisk, URL) async throws -> Void) async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.design." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        defaults.set(syncStore != nil, forKey: ProgressSync.enabledKey)
        let disk = try LibraryDisk(owner: "design-test", base: base)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: syncStore ?? MemoryKeyValueStore(), defaults: defaults, account: { syncStore != nil }))
        do { try await action(model, disk, base) }
        catch { _ = try? await model.beginLibraryRestore(); throw error }
        _ = try await model.beginLibraryRestore()
    }

    func testSpokenAudioSessionActivatesAndReactivatesAfterDeactivation() throws {
        let session = AVAudioSession.sharedInstance()
        defer { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        try SpeechAudioSession.activate()
        XCTAssertEqual(session.category, .playback)
        XCTAssertEqual(session.mode, .spokenAudio)
        try session.setActive(false, options: .notifyOthersOnDeactivation)
        try session.setCategory(.ambient, mode: .default)
        try SpeechAudioSession.activate()
        XCTAssertEqual(session.category, .playback)
        XCTAssertEqual(session.mode, .spokenAudio)
    }

    func testSentenceIndicesRemainCompatibleWithExistingClient() {
        let text = "我回来了。\n风，轻轻地吹！“还好吗？”\nHello world.\n最后一句"
        let parts = Sentence.split(text)
        XCTAssertEqual(parts.map(\.text), ["我回来了。", "风，轻轻地吹！", "“还好吗？”", "Hello world.", "最后一句"])
        for part in parts { XCTAssertEqual((text as NSString).substring(with: part.range), part.text) }
        XCTAssertEqual(Sentence.index(at: parts[3].range.location, in: parts), 3)
        let long = Sentence.split(String(repeating: "你", count: 401) + "。")
        XCTAssertTrue(long.allSatisfy { $0.text.count <= 181 })
        XCTAssertEqual(long.map(\.text).joined(), String(repeating: "你", count: 401) + "。")
    }
    func testGLMWithoutTimestampsGetsEstimatedPerCharacterTimingInsideSpeech() {
        // 0.5 s 静音 + 2 s 发声 + 1 s 尾部静音，16 kHz 单声道 16 位 PCM。
        let rate = 16000
        var samples = [Int16](repeating: 0, count: rate / 2)
        samples += (0..<rate * 2).map { Int16(8000 * sin(Double($0) * 0.2)) }
        samples += [Int16](repeating: 0, count: rate)
        var wav = Data("RIFF".utf8)
        func put(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        func put16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        put(UInt32(36 + samples.count * 2)); wav.append(contentsOf: Array("WAVEfmt ".utf8))
        put(16); put16(1); put16(1); put(UInt32(rate)); put(UInt32(rate * 2)); put16(2); put16(16)
        wav.append(contentsOf: Array("data".utf8)); put(UInt32(samples.count * 2))
        for sample in samples { put16(UInt16(bitPattern: sample)) }
        let span = try! XCTUnwrap(CloudSpeech.speechSpan(wav: wav))
        XCTAssertEqual(span.start, 0.5, accuracy: 0.02)
        XCTAssertEqual(span.end, 2.5, accuracy: 0.02)

        let words = CloudSpeech.estimatedWords("你好，世界。", from: span.start, to: span.end)
        XCTAssertEqual(words.map(\.text), ["你", "好", "，", "世", "界", "。"])
        XCTAssertEqual(words.first!.start, span.start, accuracy: 0.001)
        XCTAssertEqual(words.last!.end, span.end, accuracy: 0.001)
        for (a, b) in zip(words, words.dropFirst()) { XCTAssertEqual(a.end, b.start, accuracy: 0.0001); XCTAssertLessThan(a.start, a.end) }
        XCTAssertTrue(CloudSpeech.estimatedWords("  \n", from: 0, to: 1).isEmpty)
        XCTAssertTrue(CloudSpeech.estimatedWords("好", from: 1, to: 1).isEmpty)
        XCTAssertNil(CloudSpeech.speechSpan(wav: Data(repeating: 0, count: 64)))
        XCTAssertEqual(CloudSpeech.speechSpan(audio: wav)!.start, 0.5, accuracy: 0.02)
    }

    func testCompressedCloudAudioSpanTrimsLeadingAndTrailingSilence() throws {
        // 0.4 s 静音 + 1.5 s 发声 + 0.8 s 静音，编码为压缩音频后仍能找回发声区间。
        let rate = 32000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let frames = AVAudioFrameCount(rate * 2.7)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            buffer.floatChannelData![0][i] = (0.4..<1.9).contains(t) ? Float(0.3 * sin(2 * .pi * 440 * t)) : 0
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("span-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000])
            try file.write(from: buffer)
        }
        let span = try XCTUnwrap(CloudSpeech.speechSpan(audio: try Data(contentsOf: url)))
        XCTAssertEqual(span.start, 0.4, accuracy: 0.06)
        XCTAssertEqual(span.end, 1.9, accuracy: 0.06)
        XCTAssertNil(CloudSpeech.speechSpan(audio: Data("not audio".utf8)))
    }

    func testTrailingPauseFollowsPunctuation() {
        XCTAssertEqual(CloudSpeech.trailingPause(after: "他走了。"), 0.28)
        XCTAssertEqual(CloudSpeech.trailingPause(after: "“你来了？”"), 0.28)
        XCTAssertEqual(CloudSpeech.trailingPause(after: "然而，"), 0.14)
        XCTAssertGreaterThan(CloudSpeech.trailingPause(after: "第一章 开端"), 0.28)
    }

    func testMiniMaxTokenPlanAndHexDecoding() {
        XCTAssertEqual(CloudSpeech.minimaxOrigins.first?.absoluteString, "https://api.minimax.cn")
        let hex = "48656c6c6f"
        XCTAssertEqual(CloudSpeech.decodeHex(hex), Data("Hello".utf8))
        XCTAssertNil(CloudSpeech.decodeHex("invalid_hex!"))
        let upperHex = "414243"
        XCTAssertEqual(CloudSpeech.decodeHex(upperHex), Data("ABC".utf8))
        XCTAssertEqual(CloudSpeech.decodeHex(""), Data())

        let s1 = VoiceOptions.sanitized(provider: "minimax", model: "speech-2.8-turbo", voice: "female-shaonv")
        XCTAssertEqual(s1.model, "speech-2.8-turbo")
        XCTAssertEqual(s1.voice, "female-shaonv")

        let s2 = VoiceOptions.sanitized(provider: "minimax", model: "glm-4", voice: "tongtong")
        XCTAssertEqual(s2.model, "speech-2.8-hd")
        XCTAssertEqual(s2.voice, "male-qn-qingse")
    }

    func testEmojiAndUTF16Ranges() {
        let text = "山⛰️与书📖。春风又绿江南岸。"
        for line in Sentence.split(text) { XCTAssertEqual((text as NSString).substring(with: line.range), line.text) }
    }
    func testHTMLStripsActiveContentAndPreservesMarks() {
        let chapter = HTMLText.chapter("<head><title>hidden</title></head><h1>山水</h1><p>春<b>风</b>&amp;&#x4E66;。</p><script>steal()</script>", title: "fallback")
        XCTAssertEqual(chapter.title, "山水")
        XCTAssertTrue(chapter.text.contains("春风&书。"))
        XCTAssertFalse(chapter.text.contains("steal"))
        XCTAssertFalse(chapter.text.contains("hidden"))
        let mark = chapter.fields["marks"]?.array?.first?.object
        XCTAssertEqual(mark?["bold"]?.bool, true)
        XCTAssertEqual((chapter.text as NSString).substring(with: NSRange(location: mark!["start"]!.int!, length: mark!["end"]!.int! - mark!["start"]!.int!)), "风")
    }
    func testChapterSplittingAndEncodedText() throws {
        let parts = BookImporter.splitText("序言\n第一章 山水\n春风。\n第二章 归人\n归来。", title: "书")
        XCTAssertEqual(parts.map(\.title), ["卷首", "第一章 山水", "第二章 归人"])
        XCTAssertEqual(parts[1].text, "春风。")
        XCTAssertEqual(try BookImporter.decode(Data([0xEF,0xBB,0xBF] + Array("听页\r\n书斋".utf8))), "听页\n书斋")
        XCTAssertEqual(try BookImporter.decode(Data([0xCC,0xFD,0xD2,0xB3])), "听页")
        XCTAssertEqual(BookImporter.markdown("---\ntitle: 古书\naliases: [书]\n---\n# 正文\n春风。"), "# 正文\n春风。")
    }
    func testLegacyCatalogKeepsProgressAndCloudRevision() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let rows: [[String: JSONValue]] = [["id": .string("old-book"), "chapter": .number(1), "position": .number(5), "updatedAt": .number(10000), "snapshotRevision": .string("revision-v2")]]
        let manifest = ["tingye.vercel.catalog.reader": String(data: try Integrity.encoder().encode(rows), encoding: .utf8)!]
        try Integrity.encoder().encode(manifest).write(to: base.appendingPathComponent("manifest.json"))
        let found = try LegacyCatalog.entries(owner: "reader", directories: [base])
        let book = Book(id: "old-book", title: "旧书", format: "TXT", chapters: [Chapter(title: "一", text: "一。"), Chapter(title: "二", text: "二。")])
        let row = LegacyCatalog.row(book: book, metadata: found["old-book"])
        XCTAssertEqual(row.progress.chapter, 1); XCTAssertEqual(row.progress.position, 5)
        XCTAssertEqual(row.snapshotRevision, "revision-v2")
        XCTAssertTrue(try LegacyCatalog.entries(owner: "another-user", directories: [base]).isEmpty)
    }
    func testEPUBPathsCannotEscapeOrLoadRemoteContent() throws {
        XCTAssertEqual(try BookImporter.resolve(base: "OEBPS/Text/a.xhtml", href: "../Images/a%20b.png"), "OEBPS/Images/a b.png")
        XCTAssertThrowsError(try BookImporter.resolve(base: "a.opf", href: "../outside"))
        XCTAssertThrowsError(try BookImporter.resolve(base: "a.opf", href: "https://example.com/a"))
        XCTAssertThrowsError(try BookImporter.resolve(base: "a.opf", href: "%2E%2E/outside"))
    }
    func testBackupRoundTripPreservesOtherClientFields() throws {
        let chapter = Chapter(title: "章", text: "一。二。", extras: ["document": .object(["html": .string("<p>一。二。</p>"), "css": .string("p{color:red}")])])
        let book = Book(id: "book-1", title: "书", format: "EPUB", chapters: [chapter], extras: ["resources": .object(["r0": .string("data:image/png;base64,AAAA")])])
        let packet = BackupPacket(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 1000))
        let data = try Integrity.encoder().encode(packet)
        let result = try JSONDecoder().decode(BackupPacket.self, from: data).validated(id: "book-1")
        XCTAssertEqual(result.book, book); XCTAssertEqual(result.progress.position, 1)
        XCTAssertEqual(Integrity.sha256(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        var wrong = packet; wrong.progress.chapter = 8
        XCTAssertThrowsError(try wrong.validated(id: "book-1"))
        XCTAssertThrowsError(try packet.validated(id: "another-book"))
    }
    func testCatalogReservedNameAndAccountIsolation() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let first = try LibraryDisk(owner: "user-a", base: base), second = try LibraryDisk(owner: "user-b", base: base)
        let book = Book(id: "catalog", title: "不冲突", format: "TXT", chapters: [Chapter(title: "正文", text: "一个句子。")])
        try first.write(book); try first.saveCatalog([ShelfEntry(book: book)])
        XCTAssertEqual(try first.read("catalog"), book)
        XCTAssertEqual(try first.catalog().count, 1)
        XCTAssertThrowsError(try second.read("catalog"))
        XCTAssertThrowsError(try first.file("../../secret"))
        XCTAssertThrowsError(try LibraryDisk(owner: "../outside", base: base))
    }
    func testSignedKeychainRoundTrip() throws {
        let key = "test-" + UUID().uuidString
        defer { try? Keychain.remove(key) }
        try Keychain.save(Data("original".utf8), key: key)
        try Keychain.save(Data("updated".utf8), key: key)
        XCTAssertEqual(try Keychain.data(key), Data("updated".utf8))
        try Keychain.remove(key); XCTAssertNil(try Keychain.data(key))
    }
    @MainActor func testPaginationCoversEveryCharacterWithoutGaps() {
        let chapter = Chapter(title: "长章", text: String(repeating: "我冒了严寒，回到相隔二千余里，别了二十余年的故乡去。📖\n", count: 100))
        let text = NativeTypesetter.attributed(chapter, preferences: .init())
        let pages = NativeTypesetter.pages(text, size: CGSize(width: 345, height: 510))
        XCTAssertGreaterThan(pages.count, 1)
        XCTAssertEqual(pages.first?.location, 0)
        XCTAssertEqual(pages.reduce(0) { $0 + $1.length }, text.length)
        for i in 1..<pages.count { XCTAssertEqual(NSMaxRange(pages[i-1]), pages[i].location) }
        XCTAssertEqual(pages.map { text.attributedSubstring(from: $0).string }.joined(), chapter.text)
    }
    /// 每页单独排版时也要完整显示：页首在段落中间不能再加首行缩进，否则页尾的字被挤掉。
    @MainActor func testEveryPageRendersAllOfItsCharacters() {
        let paragraph = String(repeating: "春眠不觉晓，处处闻啼鸟。夜来风雨声，花落知多少。", count: 40)
        let chapter = Chapter(title: "长段", text: paragraph + "\n" + paragraph)
        let size = CGSize(width: 346, height: 620)
        let text = NativeTypesetter.attributed(chapter, preferences: .init())
        let pages = NativeTypesetter.pages(text, size: size)
        XCTAssertGreaterThan(pages.count, 2)
        let path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        for (index, range) in pages.enumerated() {
            let page = NativeTypesetter.page(text, range: range)
            XCTAssertEqual(page.string, (text.string as NSString).substring(with: range))
            let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(page), CFRange(location: 0, length: 0), path, nil)
            XCTAssertEqual(CTFrameGetVisibleStringRange(frame).length, range.length, "第 \(index + 1) 页有字被挤出")
        }
    }
    func testEPUBAndDOCXImportFixtures() async throws {
        let base = try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appendingPathComponent("Fixtures"))
        let epub = try await BookImporter.read(base.appendingPathComponent("book.epub")).book
        XCTAssertEqual(epub.title, "山水书")
        XCTAssertEqual(epub.chapters.count, 2)
        XCTAssertTrue(epub.chapters[0].text.contains("春风"))
        XCTAssertTrue(epub.chapters[1].text.contains("归人"))
        let docx = try await BookImporter.read(base.appendingPathComponent("book.docx")).book
        XCTAssertTrue(docx.chapters[0].text.contains("听页原生阅读"))
    }
    @MainActor func testBundledFontAndSamples() {
        XCTAssertNotNil(UIFont(name: Theme.serifName, size: 20))
        XCTAssertEqual(Samples.books.count, 3)
        XCTAssertTrue(Samples.books.allSatisfy(\.sample))
    }
    @MainActor func testSpeechHighlightUsesUTF16AndKeepsSourceUnchanged() {
        let chapter = Chapter(title: "正文", text: "山📖。清风徐来，水波不兴。")
        let source = NativeTypesetter.attributed(chapter, preferences: .init())
        let sentences = Sentence.split(chapter.text)
        let word = (chapter.text as NSString).range(of: "水波")
        let result = SpeechHighlight.apply(to: source, sentence: sentences[1].range)
        XCTAssertEqual(result.string, source.string)
        XCTAssertNil(source.attribute(.backgroundColor, at: word.location, effectiveRange: nil))
        XCTAssertEqual(result.attribute(.backgroundColor, at: word.location, effectiveRange: nil) as? UIColor, UIColor(Theme.wash))
        for offset in sentences[1].range.location..<NSMaxRange(sentences[1].range) {
            XCTAssertEqual(result.attribute(.backgroundColor, at: offset, effectiveRange: nil) as? UIColor, UIColor(Theme.wash))
            XCTAssertEqual(result.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? UIColor, source.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? UIColor)
        }
        XCTAssertNil(result.attribute(.backgroundColor, at: 0, effectiveRange: nil))
        let invalid = SpeechHighlight.apply(to: source, sentence: NSRange(location: 9999, length: 30))
        XCTAssertEqual(invalid.string, source.string)
    }
    /// GLM 与 MiniMax 的模型、音色互不串用；已串用的旧值回到各自默认值。
    func testVoiceOptionsKeepProvidersSeparate() {
        XCTAssertEqual(VoiceOptions.sanitized(provider: "minimax", model: "glm-tts", voice: "tongtong").model, "speech-2.8-hd")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "minimax", model: "glm-tts", voice: "tongtong").voice, "male-qn-qingse")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "speech-2.8-hd", voice: "female-shaonv").model, "glm-tts")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "speech-2.8-hd", voice: "female-shaonv").voice, "tongtong")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "minimax", model: "speech-02-turbo", voice: "audiobook_female_1").model, "speech-02-turbo")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "glm-tts", voice: "xiaochen").voice, "xiaochen")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "system", model: "glm-tts", voice: "tongtong").voice, "")
    }
    /// 旧版不分服务商的设置按内容迁到各自的键，不覆盖已有的分服务商设置。
    func testLegacyVoiceSettingsMigrateToOwningProvider() throws {
        let suite = "voice-migration-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { d.removePersistentDomain(forName: suite) }
        d.set("speech-02-hd", forKey: "voice.model"); d.set("tongtong", forKey: "voice.id")
        d.set("speech-2.6-turbo", forKey: "voice.model.minimax")
        VoiceOptions.migrateLegacy(defaults: d, moveSecret: false)
        XCTAssertEqual(d.string(forKey: "voice.model.minimax"), "speech-2.6-turbo", "已有的 MiniMax 模型不被旧值覆盖")
        XCTAssertEqual(d.string(forKey: "voice.name.glm"), "tongtong", "GLM 预设音色迁到 GLM")
        XCTAssertNil(d.string(forKey: "voice.model")); XCTAssertNil(d.string(forKey: "voice.id"))
    }
    func testOriginalDocumentRetainsTablesResourcesAndBlocksActiveContent() {
        let raw = "<table><tr><td>正文</td></tr></table><img src='tingye-resource:r0' onerror='bad()'><script>bad()</script>"
        let html = OriginalDocument.html(raw, css: "table {color:red}")
        XCTAssertTrue(html.contains("<table>"))
        // 图片保留引用，由 ResourceSchemeHandler 按需提供，不再内嵌 base64。
        XCTAssertTrue(html.contains("src='tingye-resource:r0'"))
        XCTAssertTrue(html.contains("img-src data: tingye-resource:"))
        XCTAssertEqual(ResourceSchemeHandler.decode("data:image/png;base64,AAAA")?.1, "image/png")
        XCTAssertEqual(OriginalDocument.closingSelfClosedTags(#"<p>a<span class="x"/>b<br/><img src="i"/><a id='k' /></p>"#), #"<p>a<span class="x"></span>b<br/><img src="i"/><a id='k'></a></p>"#)
        XCTAssertTrue(html.contains("table {color:red}"))
        XCTAssertFalse(html.contains("onerror="))
        XCTAssertFalse(html.contains("<script>"))
        XCTAssertTrue(html.contains("script-src 'none'"))
    }
    func testEPUBRetainsOriginalHTMLAndStylesForRepair() async throws {
        let base = try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appendingPathComponent("Fixtures"))
        let book = try await BookImporter.read(base.appendingPathComponent("book.epub")).book
        XCTAssertTrue(book.chapters.allSatisfy { $0.fields["document"]?.object?["html"]?.string != nil })
        let data = try Integrity.encoder().encode(book)
        XCTAssertEqual(try JSONDecoder().decode(Book.self, from: data), book)
    }
    @MainActor func testKaiFontIsBundled() { XCTAssertNotNil(UIFont(name: "LXGWWenKaiLite-Regular", size: 21)) }

}

import WebKit

final class ProgressAndBackupTests: XCTestCase {
    func testLiveProgressSeparatesWholeBookFromCurrentChapter() {
        let counts = [2, 6, 0]
        let first = ReaderProgress(chapter: 0, count: 3, position: 1, counts: counts)
        let second = ReaderProgress(chapter: 1, count: 3, position: 0, counts: counts)
        XCTAssertEqual(first.within, 1)
        XCTAssertEqual(first.whole, 2.0 / 9)
        XCTAssertEqual(second.within, 1.0 / 6)
        XCTAssertEqual(second.whole, 3.0 / 9)
        XCTAssertEqual(second.sentence, "1 / 6 句")
        let illustration = ReaderProgress(chapter: 2, count: 3, position: 0, counts: counts)
        XCTAssertNil(illustration.within)
        XCTAssertEqual(illustration.whole, 1)
    }

    func testProgressForPagesAndMissingIndex() {
        let page = ReaderProgress(page: 1, count: 8)
        XCTAssertEqual(page.whole, 0.25)
        XCTAssertNil(page.within)
        XCTAssertEqual(page.ordinal, "2 / 8")
        XCTAssertEqual(ReaderProgress(page: 99, count: 0).whole, 0)
        let old = ReaderProgress(chapter: 1, count: 2, position: 1, counts: [99], currentCount: 4)
        XCTAssertEqual(old.within, 0.5)
        XCTAssertEqual(old.whole, 0.75)
        XCTAssertEqual(ReaderProgress.percent(0.001), "<1%")
        XCTAssertEqual(ReaderProgress.percent(0.999), ">99%")
        XCTAssertEqual(ReaderProgress.percent(1), "100%")
    }

    func testChapterSliderAndMangaDirection() {
        for reversed in [false, true] {
            let scale = ReaderScrubScale(width: 210, count: 25, reversed: reversed)
            XCTAssertEqual(scale.index(at: -10), reversed ? 24 : 0)
            XCTAssertEqual(scale.index(at: 220), reversed ? 0 : 24)
            XCTAssertEqual(scale.center(for: 0), reversed ? 201 : 9)
            for index in 0..<25 {
                let x = scale.center(for: Double(index))
                XCTAssertEqual(scale.index(at: x), Double(index), accuracy: 0.00001)
            }
        }
    }

    func testSingleChapterProgressAndOldCatalogCompatibility() throws {
        let book = Book(id: "progress", title: "四百句", format: "TXT", chapters: [Chapter(title: "正文", text: String(repeating: "一句。", count: 400))])
        var row = ShelfEntry(book: book)
        XCTAssertEqual(row.percentText, "未开卷")
        row.progress = .init(chapter: 0, position: 197, updatedAt: 1)
        XCTAssertEqual(row.readFraction, 198.0 / 400.0, accuracy: 0.00001)
        XCTAssertEqual(row.percentText, "50%")
        row.progress.position = 0
        XCTAssertLessThan(row.readFraction, 0.01)
        row.progress.position = 399
        XCTAssertEqual(row.readFraction, 1)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: Integrity.encoder().encode(row)) as? [String: Any])
        old.removeValue(forKey: "sentenceCounts")
        let decoded = try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(decoded.sentenceCounts)
        XCTAssertLessThan(decoded.readFraction, 1)
        let packet = try Integrity.encoder().encode(BackupPacket(book: book, progress: row.progress))
        XCTAssertFalse(String(decoding: packet, as: UTF8.self).contains("sentenceCounts"))
    }
    func testInterruptedRestoreRecoversPreviousLibrary() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "guest", base: base)
        let book = Book(id: "safe", title: "保留", format: "TXT", chapters: [Chapter(title: "正文", text: "原书。")])
        try disk.write(book); try disk.saveCatalog([ShelfEntry(book: book)])
        try FileManager.default.moveItem(at: disk.root, to: disk.root.appendingPathExtension("restore-backup"))
        let recovered = try LibraryDisk(owner: "guest", base: base)
        XCTAssertEqual(try recovered.read(book.id), book)
        XCTAssertEqual(try recovered.catalog().count, 1)
    }
    func testWeightedChaptersEmptyTextAndOutOfRangeProgress() {
        let book = Book(title: "混合", format: "TXT", chapters: [Chapter(title: "一", text: "一。二。"), Chapter(title: "二", text: "三。四。五。六。"), Chapter(title: "插图", text: "")])
        var row = ShelfEntry(book: book, progress: .init(chapter: 1, position: 1, updatedAt: 1))
        XCTAssertEqual(row.readFraction, 4.0 / 7.0, accuracy: 0.00001)
        row.progress = .init(chapter: 999, position: 999, updatedAt: 1)
        XCTAssertEqual(row.readFraction, 1)
        row.progress = .init(chapter: -1, position: -1, updatedAt: 1)
        XCTAssertGreaterThanOrEqual(row.readFraction, 0)
    }
    func testICloudSnapshotsRestoreResourcesProgressBookmarksAndKeepOtherBooks() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base.appendingPathComponent("cloud"))
        let disk = try LibraryDisk(owner: "guest", base: base)
        let chapter = HTMLText.chapter("<p>春<b>风</b>。归来。</p>", title: "正文")
        let book = Book(id: "restore", title: "书", format: "EPUB", chapters: [chapter], extras: ["resources": .object(["r0": .string("data:image/png;base64,AAAA")])])
        let other = Book(id: "other", title: "保留", format: "TXT", chapters: [Chapter(title: "正文", text: "另一书。")])
        try disk.write(other); try disk.saveCatalog([ShelfEntry(book: other)])
        let mark = Bookmark(chapter: 0, position: 1, excerpt: "归来。")
        let listening = ReadingProgress(chapter: 0, position: 0, updatedAt: 456)
        let archive = ICloudArchive(owner: "guest", books: [.init(packet: .init(book: book, progress: .init(chapter: 0, position: 1, updatedAt: 123)), bookmarks: [mark], listeningProgress: listening, lastReadAt: 234)])
        let first = try store.save(archive), second = try store.save(archive)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try store.snapshots(owner: "guest").count, 2)
        XCTAssertTrue(try store.snapshots(owner: "other-account").isEmpty)
        let recovered = try store.read(first, owner: "guest")
        let rows = try await disk.restore(recovered, owner: "guest", entries: disk.catalog())
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(try disk.read(book.id), book)
        XCTAssertEqual(try disk.read(other.id), other)
        let row = try XCTUnwrap(rows.first { $0.id == book.id })
        XCTAssertEqual(row.progress.position, 1)
        XCTAssertEqual(row.listeningProgress, listening, "快照还原应分别保留阅读位置与听书位置")
        XCTAssertEqual(row.lastReadAt, 234)
        XCTAssertEqual(row.hasListened, true)
        XCTAssertEqual(row.bookmarks.first?.id, mark.id)
        XCTAssertEqual(row.sentenceCounts, [2])
        XCTAssertEqual(try disk.catalog().count, 2)
        XCTAssertThrowsError(try store.read(first, owner: "other-account"))
        let before = try Data(contentsOf: disk.root.appendingPathComponent("catalog.json"))
        var invalid = recovered; invalid.books[0].packet.progress.chapter = 999
        await assertRestoreThrows(disk, invalid, owner: "guest", entries: rows)
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), before)
        var invalidListening = recovered
        invalidListening.books[0].listeningProgress?.chapter = 999
        await assertRestoreThrows(disk, invalidListening, owner: "guest", entries: rows)
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), before,
                       "听书位置无效的快照也必须在写入前拒绝，保留原书库")
        let legacy = ICloudArchive(owner: "guest", books: [.init(packet: .init(book: book, progress: row.progress), bookmarks: [mark])])
        let decodedLegacy = try JSONDecoder().decode(ICloudArchive.self, from: Integrity.encoder().encode(legacy))
        XCTAssertEqual(decodedLegacy.version, 1)
        XCTAssertNil(decodedLegacy.books.first?.listeningProgress)
        XCTAssertNil(decodedLegacy.books.first?.lastReadAt)
        XCTAssertEqual(try decodedLegacy.validated(owner: "guest").books.first?.packet.progress, row.progress)
        try Data("broken".utf8).write(to: second)
        XCTAssertThrowsError(try store.read(second, owner: "guest"))
        XCTAssertEqual(try disk.read(book.id), book)
    }

    /// 新设备以 guest 运行时，旧账号目录下的快照仍可被发现并还原进当前书库。
    func testICloudRestoreFallsBackToSnapshotsUnderOtherOwners() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base.appendingPathComponent("cloud"))
        let disk = try LibraryDisk(owner: "guest", base: base)
        let book = Book(id: "legacy", title: "旧书", format: "TXT", chapters: [Chapter(title: "正文", text: "旧账号的书。")])
        let archive = ICloudArchive(owner: "legacy-account", books: [.init(packet: .init(book: book, progress: .init(chapter: 0, position: 0, updatedAt: 123)), bookmarks: [])])
        let saved = try store.save(archive)
        XCTAssertTrue(try store.snapshots(owner: "guest").isEmpty)
        XCTAssertEqual(try store.snapshotOwners(), ["legacy-account"])
        let found = try XCTUnwrap(store.latestSnapshotAcrossOwners())
        XCTAssertEqual(found.owner, "legacy-account")
        XCTAssertEqual(found.url, saved)
        let recovered = try store.read(found.url, owner: found.owner)
        let rows = try await disk.restore(recovered, owner: "guest", entries: disk.catalog())
        XCTAssertEqual(rows.map(\.id), [book.id])
        XCTAssertEqual(try disk.read(book.id), book)
        // 目录账号与存档记录不一致时仍拒绝。
        XCTAssertThrowsError(try store.read(found.url, owner: "guest"))
    }

    /// 当前账号（guest）目录里的旧快照不能遮住其他账号目录中更新的备份。
    func testICloudLatestSnapshotPrefersNewestAcrossOwners() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base.appendingPathComponent("cloud"))
        let book = Book(id: "b", title: "书", format: "TXT", chapters: [Chapter(title: "正文", text: "内容。")])
        let item = ICloudArchive.Item(packet: .init(book: book, progress: .init(chapter: 0, position: 0, updatedAt: 1)), bookmarks: [])
        _ = try store.save(ICloudArchive(owner: "guest", createdAt: Date(timeIntervalSince1970: 1_000), books: [item]))
        let newer = try store.save(ICloudArchive(owner: "account", createdAt: Date(timeIntervalSince1970: 2_000), books: [item]))
        let found = try XCTUnwrap(store.latestSnapshotAcrossOwners())
        XCTAssertEqual(found.owner, "account")
        XCTAssertEqual(found.url, newer)
    }

    /// 删除书籍时从快照中移除该书：含其他书的快照被改写，只含该书的快照被删除。
    func testICloudRemoveBookRewritesSnapshotsAndDeletesEmptyOnes() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base.appendingPathComponent("cloud"))
        let target = Book(id: "target", title: "待删", format: "TXT", chapters: [Chapter(title: "正文", text: "要删除的书。")])
        let kept = Book(id: "kept", title: "保留", format: "TXT", chapters: [Chapter(title: "正文", text: "保留的书。")])
        let both = ICloudArchive(owner: "guest", books: [target, kept].map { .init(packet: .init(book: $0, progress: .init()), bookmarks: []) })
        let onlyTarget = ICloudArchive(owner: "legacy-account", books: [.init(packet: .init(book: target, progress: .init()), bookmarks: [])])
        let bothURL = try store.save(both), onlyURL = try store.save(onlyTarget)
        let result = try await store.removeBook("target")
        XCTAssertEqual(result.rewritten, 1)
        XCTAssertEqual(result.deleted, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: onlyURL.path))
        let remaining = try store.read(bothURL, owner: "guest")
        XCTAssertEqual(remaining.books.map { $0.packet.book.id }, ["kept"])
        XCTAssertEqual(try store.snapshots(owner: "legacy-account").count, 0)
    }

    func testICloudTransferShowsRealCountsOnlyForCountableStages() {
        var transfer = ICloudTransfer(kind: .restore, stage: .connecting)
        XCTAssertNil(transfer.fraction); XCTAssertTrue(transfer.running); XCTAssertTrue(transfer.cancellable)
        transfer.advance(.downloading, completed: 3, total: 10)
        XCTAssertNil(transfer.fraction, "下载进度不可测，不能显示百分比")
        XCTAssertEqual(transfer.activity, "等待 iCloud 下载")
        transfer.advance(.validating, completed: 2, total: 5)
        XCTAssertEqual(try XCTUnwrap(transfer.fraction), 0.4, accuracy: 0.0001)
        XCTAssertEqual(transfer.countText, "2/5 本")
        XCTAssertEqual(transfer.steps, [.connecting, .finding, .downloading, .reading, .validating])
        transfer.advance(.confirming)
        XCTAssertFalse(transfer.running); XCTAssertFalse(transfer.finished); XCTAssertFalse(transfer.cancellable)
        var apply = ICloudTransfer(kind: .restore, stage: .restoring)
        apply.advance(.restoring, completed: 0, total: 0)
        XCTAssertNil(apply.fraction)
        apply.advance(.replacing)
        XCTAssertFalse(apply.cancellable)
        apply.advance(.failed, detail: "磁盘已满")
        XCTAssertEqual(apply.lastActive, .replacing)
        XCTAssertEqual(apply.steps, [.restoring, .replacing, .reloading])
        XCTAssertTrue(apply.finished); XCTAssertEqual(apply.title, "还原失败")
        var backup = ICloudTransfer(kind: .backup, stage: .writing)
        XCTAssertNil(backup.fraction)
        backup.advance(.done)
        XCTAssertEqual(backup.title, "备份已写入")
        XCTAssertFalse(ICloudUploadStatus(url: URL(fileURLWithPath: "/a"), state: .waiting).settled)
        XCTAssertFalse(ICloudUploadStatus(url: URL(fileURLWithPath: "/a"), state: .waiting).text.contains("已确认"))
        XCTAssertTrue(ICloudUploadStatus(url: URL(fileURLWithPath: "/a"), state: .uploaded).settled)
    }

    func testICloudReadAndRestoreReportPerBookProgressAndRejectEmptyOrBrokenBackups() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base.appendingPathComponent("cloud"))
        let disk = try LibraryDisk(owner: "guest", base: base)
        let books = (0..<3).map { Book(id: "b\($0)", title: "书\($0)", format: "TXT", chapters: [Chapter(title: "一", text: "第\($0)句。")]) }
        let archive = ICloudArchive(owner: "guest", books: books.map { .init(packet: .init(book: $0, progress: .init()), bookmarks: []) })
        let url = try store.save(archive)
        XCTAssertEqual(try store.downloadState(url, owner: "guest", request: false), .ready)
        XCTAssertEqual(try store.uploadState(url), .notUbiquitous)
        let calls = ProgressCalls()
        let read = try store.read(url, owner: "guest") { calls.add($0, $1) }
        XCTAssertEqual(calls.values, [[0, 3], [1, 3], [2, 3], [3, 3]])
        let restored = ProgressCalls()
        let rows = try await disk.restore(read, owner: "guest", entries: [], progress: { restored.add($0, $1) }, willReplace: { restored.add(-1, -1) })
        XCTAssertEqual(restored.values, [[0, 3], [1, 3], [2, 3], [3, 3], [-1, -1]])
        XCTAssertEqual(rows.count, 3)

        XCTAssertThrowsError(try ICloudArchive(owner: "guest", books: []).validated(owner: "guest")) {
            XCTAssertTrue($0.localizedDescription.contains("不包含书籍"))
        }
        let before = try Data(contentsOf: disk.root.appendingPathComponent("catalog.json"))
        await assertRestoreThrows(disk, ICloudArchive(owner: "guest", books: []), owner: "guest", entries: rows)
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), before)
        try Data("{\"format\":1}".utf8).write(to: url)
        XCTAssertThrowsError(try store.read(url, owner: "guest")) { XCTAssertTrue($0.localizedDescription.contains("无法解析")) }
    }

    func testICloudSnapshotsListUndownloadedPlaceholdersAndReportDownloadState() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base)
        let directory = try store.directory(owner: "guest")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: directory.appendingPathComponent(".2000-b.json.icloud"))
        try Data().write(to: directory.appendingPathComponent("1000-a.json"))
        try Data().write(to: directory.appendingPathComponent("notes.txt"))
        let list = try store.snapshots(owner: "guest")
        XCTAssertEqual(list.map(\.lastPathComponent), ["2000-b.json", "1000-a.json"])
        XCTAssertEqual(try store.downloadState(list[0], owner: "guest", request: false), .downloading)
        XCTAssertThrowsError(try store.decode(list[0], owner: "guest")) { XCTAssertTrue($0.localizedDescription.contains("尚未从 iCloud 下载完成")) }
        XCTAssertThrowsError(try store.downloadState(directory.appendingPathComponent("3000-c.json"), owner: "guest", request: false)) {
            XCTAssertTrue($0.localizedDescription.contains("已被移除"))
        }
        XCTAssertThrowsError(try store.downloadState(base.appendingPathComponent("x.json"), owner: "guest", request: false))
        XCTAssertTrue(try ICloudBackupStore(root: base.appendingPathComponent("none")).snapshots(owner: "guest").isEmpty)
    }

    @MainActor func testProgressSyncStatusReportsOnlyLocalFacts() throws {
        let suite = "tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MemoryKeyValueStore()
        var signedIn = false
        let sync = ProgressSync(store: store, defaults: defaults, account: { signedIn })
        XCTAssertEqual(sync.summary(enabled: true).title, "等待 iCloud")
        signedIn = true; sync.refreshAccount()
        XCTAssertEqual(sync.summary(enabled: true).title, "已开启 · 等待 iCloud")
        XCTAssertTrue(sync.synchronize())

        let book = Book(id: "sync", title: "同步", format: "TXT", chapters: [Chapter(title: "一", text: "一。二。"), Chapter(title: "二", text: "三。")])
        var entry = ShelfEntry(book: book, progress: .init(chapter: 1, position: 0, updatedAt: 100))
        XCTAssertTrue(sync.push(entry))
        XCTAssertFalse(sync.push(entry), "远端已有同样新的进度时不重复提交")
        sync.recordCommit(1)
        XCTAssertEqual(sync.lastCommitCount, 1)
        let summary = sync.summary(enabled: true)
        XCTAssertEqual(summary.title, "已开启")
        for text in [summary.detail, ICloudUploadStatus(url: URL(fileURLWithPath: "/a"), state: .uploading).text] {
            XCTAssertFalse(text.contains("已上传") || text.contains("已送达") || text.contains("秒内"))
        }

        store.values[ProgressSync.key(entry)] = ["c": 0, "p": 1, "t": 200.0]
        XCTAssertTrue(sync.receive(reason: NSUbiquitousKeyValueStoreServerChange, keys: [ProgressSync.key(entry), "other"]))
        XCTAssertEqual(sync.lastReceivedCount, 1)
        XCTAssertEqual(sync.newer(than: entry), ReadingProgress(chapter: 0, position: 1, updatedAt: 200))
        sync.recordMerge(applied: 0, kept: 1)
        XCTAssertEqual(sync.lastKept, 1)
        XCTAssertFalse(sync.receive(reason: NSUbiquitousKeyValueStoreServerChange, keys: ["unrelated"]))
        entry.progress.updatedAt = 300
        XCTAssertNil(sync.newer(than: entry))

        sync.recordFailure("合并其他设备的阅读进度失败：磁盘已满")
        XCTAssertEqual(sync.summary(enabled: true).title, "同步出错")
        sync.recordMerge(applied: 0, kept: 0)
        XCTAssertNil(sync.lastError)
        XCTAssertFalse(sync.receive(reason: NSUbiquitousKeyValueStoreQuotaViolationChange, keys: []))
        XCTAssertTrue(sync.summary(enabled: true).problem)
        store.available = false
        XCTAssertFalse(sync.synchronize())
        XCTAssertEqual(sync.lastError, ProgressSync.unavailableMessage)
        store.available = true
        XCTAssertTrue(sync.synchronize())
        XCTAssertNil(sync.lastError)

        defaults.set(false, forKey: ProgressSync.enabledKey)
        XCTAssertFalse(sync.push(entry))
        XCTAssertNil(sync.newer(than: ShelfEntry(book: book)))
        XCTAssertEqual(sync.summary(enabled: false).title, "已关闭")
    }

    @MainActor private func makeSync(_ store: MemoryKeyValueStore) throws -> (ProgressSync, UserDefaults, String) {
        let suite = "tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (ProgressSync(store: store, defaults: defaults, account: { true }), defaults, suite)
    }
    private func syncBook(_ title: String = "红楼梦", author: String = "曹雪芹", chapters: Int = 3) -> Book {
        Book(id: UUID().uuidString, title: title, author: author, format: "TXT", chapters: (0..<chapters).map { Chapter(title: "\($0)", text: "一。二。三。") })
    }

    @MainActor func testClosingReaderDoesNotOverwriteNewerRemoteProgressAndAppliesItAfterwards() throws {
        let store = MemoryKeyValueStore()
        let (sync, defaults, suite) = try makeSync(store); defer { defaults.removePersistentDomain(forName: suite) }
        let book = syncBook()
        let local = ShelfEntry(book: book, progress: .init(chapter: 1, position: 0, updatedAt: 100))
        store.values[ProgressSync.key(local)] = ["c": 2, "p": 1, "t": 200.0]
        // 阅读中：远端进度被搁置。
        let reading = sync.merge([local], protected: [book.id])
        XCTAssertEqual(reading.kept, 1); XCTAssertTrue(reading.applied.isEmpty)
        XCTAssertEqual(reading.entries[0].progress, local.progress)
        // 关闭阅读页：位置未变，不产生新时间戳，也不推送。
        XCTAssertNil(sync.update(local, chapter: 1, position: 0, now: 999_999))
        XCTAssertFalse(sync.push(local))
        XCTAssertEqual((store.values[ProgressSync.key(local)] as? [String: Any])?["t"] as? Double, 200)
        // 关闭后重新合并：应用远端。
        let closed = sync.merge(reading.entries, protected: [])
        XCTAssertEqual(closed.applied, [book.id])
        XCTAssertEqual(closed.entries[0].progress, ReadingProgress(chapter: 2, position: 1, updatedAt: 200))
        // 真正移动了位置才写入。
        XCTAssertNotNil(sync.update(closed.entries[0], chapter: 2, position: 2))
        XCTAssertNotNil(sync.update(ShelfEntry(book: book), chapter: 0, position: 0), "未开卷的书首次打开需要记录")
    }

    @MainActor func testLocalWritesAfterSeeingRemoteAreNewerDespiteClockSkew() throws {
        let store = MemoryKeyValueStore()
        let (sync, defaults, suite) = try makeSync(store); defer { defaults.removePersistentDomain(forName: suite) }
        let book = syncBook()
        let local = ShelfEntry(book: book, progress: .init(chapter: 0, position: 0, updatedAt: 1_000))
        let fast = 5_000_000.0  // 另一台设备时钟快了很多
        store.values[ProgressSync.key(local)] = ["c": 1, "p": 0, "t": fast]
        let merged = sync.merge([local], protected: [])
        XCTAssertEqual(merged.entries[0].progress.updatedAt, fast)
        XCTAssertEqual(sync.clock, fast)
        let mine = try XCTUnwrap(sync.update(merged.entries[0], chapter: 1, position: 2, now: 2_000))
        XCTAssertEqual(mine.updatedAt, fast + 1)
        var moved = merged.entries[0]; moved.progress = mine
        XCTAssertTrue(sync.push(moved), "看过远端之后的本机操作必须被视为更新")
        XCTAssertEqual((store.values[ProgressSync.key(local)] as? [String: Any])?["p"] as? Int, 2)
        XCTAssertGreaterThan(sync.stamp(now: 0), mine.updatedAt, "时间戳单调递增")
        XCTAssertEqual(sync.stamp(now: 9e9), 9e9, "本机时钟更晚时直接用本机时间")
        let reloaded = ProgressSync(store: store, defaults: defaults, account: { true })
        XCTAssertGreaterThanOrEqual(reloaded.clock, 9e9, "时钟持久保存")
    }

    @MainActor func testFingerprintIgnoresChapterCountAndWhitespaceAndKeepsLegacyKeys() throws {
        let store = MemoryKeyValueStore()
        let (sync, defaults, suite) = try makeSync(store); defer { defaults.removePersistentDomain(forName: suite) }
        let a = ShelfEntry(book: syncBook("Red  Chamber", author: "Cao Xueqin", chapters: 3))
        let b = ShelfEntry(book: syncBook("red chamber", author: " CAO XUEQIN ", chapters: 5))
        let c = ShelfEntry(book: syncBook("Ｒｅｄ Chamber", author: "Cao Xueqin", chapters: 2))
        XCTAssertEqual(ProgressSync.key(a), ProgressSync.key(b))
        XCTAssertEqual(ProgressSync.key(a), ProgressSync.key(c), "全角半角视为同一书名")
        XCTAssertNotEqual(ProgressSync.key(a), ProgressSync.key(ShelfEntry(book: syncBook("Red Chamber 2", author: "Cao Xueqin"))))
        XCTAssertNotEqual(ProgressSync.key(a), ProgressSync.key(ShelfEntry(book: syncBook("Red Chamber", author: "Other"))))
        XCTAssertNotEqual(ProgressSync.key(a), ProgressSync.legacyKey(a))
        XCTAssertTrue(ProgressSync.key(a).hasPrefix("progress."))
        // 删并章节后仍匹配；越界章节不应用。
        store.values[ProgressSync.key(b)] = ["c": 4, "p": 0, "t": 50.0]
        XCTAssertNil(sync.newer(than: a), "远端章节超出本机章数时忽略")
        store.values[ProgressSync.key(b)] = ["c": 2, "p": 1, "t": 50.0]
        XCTAssertEqual(sync.newer(than: a)?.chapter, 2)
        // 旧版本写入的旧键仍可读取，并迁移到新键；推送时新旧键同时写入。
        store.values = [:]
        let old = ShelfEntry(book: syncBook(chapters: 3))
        store.values[ProgressSync.legacyKey(old)] = ["c": 1, "p": 2, "t": 80.0]
        let migrated = sync.merge([old], protected: [])
        XCTAssertEqual(migrated.entries[0].progress, ReadingProgress(chapter: 1, position: 2, updatedAt: 80))
        var mine = migrated.entries[0]
        mine.progress = try XCTUnwrap(sync.update(mine, chapter: 2, position: 0, now: 10))
        XCTAssertTrue(sync.push(mine))
        for key in [ProgressSync.key(old), ProgressSync.legacyKey(old)] {
            XCTAssertEqual((store.values[key] as? [String: Any])?["c"] as? Int, 2)
        }
        // 新键较旧、旧键较新时取较新的一条。
        store.values[ProgressSync.legacyKey(old)] = ["c": 0, "p": 0, "t": 1e12]
        XCTAssertEqual(sync.newer(than: mine)?.updatedAt, 1e12)
    }

    func testCatalystEntitlementsIncludeKeyValueStore() throws {
        let bundle = Bundle(for: Self.self)
        for resource in ["Tingye-macOS", "Tingye"] {
            let name = resource + ".entitlements"
            guard let url = bundle.url(forResource: resource, withExtension: "entitlements") else {
                XCTFail("TingyeTests 测试包缺少资源 \(name)")
                continue
            }
            let data = try Data(contentsOf: url)
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            XCTAssertEqual(plist["com.apple.developer.ubiquity-kvstore-identifier"] as? String, "$(TeamIdentifierPrefix)$(CFBundleIdentifier)", name)
        }
    }

    @MainActor func testOriginalWebViewHighlightsAcrossTagsRepeatedSentencesAndClears() async throws {
        let delegate = LoadDelegate { }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: config)
        web.navigationDelegate = delegate
        let html = "<p>春<b>风</b>📖。归来。</p><p>归来。</p><script>window.unsafe = true;</script>"
        let chapter = HTMLText.chapter(html, title: "正文")
        // 标记只加在送进 WebView 的那一份上：正文抽取仍用原文，句子切分不受影响。
        let page = "<p data-marker='highlight'>春<b>风</b>📖。归来。</p><p>归来。</p><script>window.unsafe = true;</script>"
        let ready = await loadOriginalPage(OriginalDocument.html(page, css: ""), in: web, delegate: delegate, marker: "highlight")
        guard ready else {
            let state = await originalPageState(web, delegate: delegate)
            XCTFail("原书页面未就绪：\(state)")
            return
        }
        let sentences = Sentence.split(chapter.text)
        XCTAssertEqual(sentences.count, 3)
        let first = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: chapter.text, range: sentences[0].range, follow: true, color: "#dce8e1"), in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(first as? Int, 3)
        let highlighted = try await web.evaluateJavaScript("Array.from(document.querySelectorAll('mark[data-ty-speech]')).map(m=>m.textContent).join('')", in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(highlighted as? String, "春风📖。")
        let hasSolidBackground = try await web.evaluateJavaScript("""
            Array.from(document.querySelectorAll('mark[data-ty-speech]')).every(mark => {
                const style = getComputedStyle(mark);
                return style.backgroundColor === 'rgb(220, 232, 225)' && style.backgroundImage === 'none';
            })
            """, in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(hasSolidBackground as? Bool, true)
        _ = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: chapter.text, range: sentences[2].range, follow: false, color: "#35504a"), in: nil, contentWorld: .defaultClient)
        let repeated = try await web.evaluateJavaScript("document.querySelectorAll('p')[1].querySelector('mark').textContent", in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(repeated as? String, "归来。")
        _ = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: chapter.text, range: nil, follow: false, color: "#35504a"), in: nil, contentWorld: .defaultClient)
        let remaining = try await web.evaluateJavaScript("document.querySelectorAll('mark').length", in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(remaining as? Int, 0)
        let bold = try await web.evaluateJavaScript("document.querySelector('b').textContent", in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(bold as? String, "风")
        let publicationScriptRan = try await web.evaluateJavaScript("window.unsafe === true", in: nil, contentWorld: .page)
        XCTAssertEqual(publicationScriptRan as? Bool, false)
        withExtendedLifetime(delegate) {}
    }

    /// 原书图文为横向分页：长文产生多页；跟读定位到后面页的句子时自动翻到该页。
    @MainActor func testOriginalWebViewPagingAndAutoPageTurn() async throws {
        let delegate = LoadDelegate { }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: config)
        web.navigationDelegate = delegate
        let text = (1...300).map { "这是第\($0)句用来铺满多页的话。" }.joined()
        let ready = await loadOriginalPage(OriginalDocument.html("<p data-marker='paging'>\(text)</p>", css: ""), in: web, delegate: delegate, marker: "paging")
        guard ready else {
            let state = await originalPageState(web, delegate: delegate)
            XCTFail("原书页面未就绪：\(state)")
            return
        }
        // 等排版与字体应用完成后再量宽度。
        try await Task.sleep(for: .milliseconds(300))
        let pageWidth = try await web.evaluateJavaScript("innerWidth", in: nil, contentWorld: .page) as? Int
        let pages = try await web.evaluateJavaScript("Math.ceil(document.documentElement.scrollWidth / innerWidth)", in: nil, contentWorld: .page) as? Int
        XCTAssertEqual(pageWidth, 390)
        XCTAssertGreaterThan(pages ?? 0, 1, "长文应排成多个横页")
        let sentences = Sentence.split(text)
        let marked = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: text, range: sentences.last?.range, follow: true, color: "#dce8e1"), in: nil, contentWorld: .defaultClient)
        XCTAssertGreaterThan(marked as? Int ?? 0, 0, "末句应被高亮")
        let offsetX = try await web.evaluateJavaScript("Math.round(scrollX / innerWidth)", in: nil, contentWorld: .page) as? Int
        XCTAssertGreaterThan(offsetX ?? 0, 0, "跟读末句应自动翻到后面页")
        withExtendedLifetime(delegate) {}
    }

    /// 与纯文本模式一致按字跟随：同一长句跨多页时，读到哪个字就翻到那个字所在页；不跟随时只报告页码不翻页。
    @MainActor func testOriginalWebViewFollowsSpokenCharacterWithinLongSentence() async throws {
        let delegate = LoadDelegate { }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        // 句子最长 180 字（Sentence.split 会切开更长的）：用矮视图让一个 170 字的单句横跨好几页。
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 200), configuration: config)
        web.navigationDelegate = delegate
        let text = String(repeating: "长", count: 170) + "。"
        let ready = await loadOriginalPage(OriginalDocument.html("<p data-marker='follow'>\(text)</p>", css: ""), in: web, delegate: delegate, marker: "follow")
        guard ready else {
            let state = await originalPageState(web, delegate: delegate)
            XCTFail("原书页面未就绪：\(state)")
            return
        }
        try await Task.sleep(for: .milliseconds(300))
        let sentences = Sentence.split(text)
        XCTAssertEqual(sentences.count, 1, "整段应是一个长句")
        let sentence = try XCTUnwrap(sentences.first?.range)
        _ = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: text, range: sentence, follow: true, color: "#dce8e1", spoken: 0), in: nil, contentWorld: .defaultClient)
        let start = try await web.evaluateJavaScript("Math.round(scrollX / innerWidth)", in: nil, contentWorld: .page) as? Int
        XCTAssertEqual(start, 0, "刚开始读，停在第一页")
        let late = OriginalSpeechHighlight.spokenIndex(text: text, sentence: sentence, offset: NSMaxRange(sentence) - 3)
        let quiet = try await web.evaluateJavaScript(OriginalSpeechHighlight.followScript(spoken: late, follow: false), in: nil, contentWorld: .defaultClient) as? Int ?? -1
        XCTAssertGreaterThan(quiet, 0, "读到句尾的字在后面的页")
        let unmoved = try await web.evaluateJavaScript("Math.round(scrollX / innerWidth)", in: nil, contentWorld: .page) as? Int
        XCTAssertEqual(unmoved, 0, "不跟随时不翻页")
        let page = try await web.evaluateJavaScript(OriginalSpeechHighlight.followScript(spoken: late, follow: true), in: nil, contentWorld: .defaultClient) as? Int ?? -1
        let moved = try await web.evaluateJavaScript("Math.round(scrollX / innerWidth)", in: nil, contentWorld: .page) as? Int
        XCTAssertEqual(moved, page, "跟随时翻到读到的字所在页")
        XCTAssertEqual(page, quiet)
        withExtendedLifetime(delegate) {}
    }

    /// 夜间纸色下，书籍样式写死的深色正文要改成阅读页正文色；浅色底的提示框里保留深色字。
    @MainActor func testOriginalWebViewFixesLowContrastBookColorsAtNight() async throws {
        let delegate = LoadDelegate { }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: config)
        web.navigationDelegate = delegate
        let html = #"<p class="normal" data-marker='contrast'>正文写死成深灰。</p><div class="note"><p>提示框里的字。</p></div>"#
        let css = ".normal{color:#333} .note{background:#fff8dc} .note p{color:#999}"
        let ready = await loadOriginalPage(OriginalDocument.html(html, css: css, color: "#e8e6e3", background: "transparent", paper: "#1c1b19"), in: web, delegate: delegate, marker: "contrast")
        guard ready else {
            let state = await originalPageState(web, delegate: delegate)
            XCTFail("原书页面未就绪：\(state)")
            return
        }
        _ = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: "正文写死成深灰。\n提示框里的字。", range: nil, follow: false, color: "#4a3226"), in: nil, contentWorld: .defaultClient)
        let body = try await web.evaluateJavaScript("getComputedStyle(document.querySelector('.normal')).color", in: nil, contentWorld: .page) as? String
        let note = try await web.evaluateJavaScript("getComputedStyle(document.querySelector('.note p')).color", in: nil, contentWorld: .page) as? String
        XCTAssertEqual(body, "rgb(232, 230, 227)", "深色底上的正文改用阅读页正文色")
        XCTAssertEqual(note, "rgb(20, 17, 15)", "浅色提示框里改用深色字（v2 现代书店墨色 #14110F）")
        withExtendedLifetime(delegate) {}
    }

    /// 每栏起点必须恰好落在整页边界上：书籍 CSS 改 body 边距时，翻到后面的页也不能错位。
    @MainActor func testOriginalWebViewColumnsAlignToPagesDespiteBookCSS() async throws {
        let delegate = LoadDelegate { }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: config)
        web.navigationDelegate = delegate
        let text = (1...400).map { "这是第\($0)句用来铺满多页的话。" }.joined()
        let css = "body.calibre{margin:0 5%;padding:0 12px;max-width:30em} body{margin:3em}"
        let ready = await loadOriginalPage(OriginalDocument.html("<body class=\"calibre\" data-marker='columns'><p>\(text)</p></body>", css: css), in: web, delegate: delegate, marker: "columns")
        guard ready else {
            let state = await originalPageState(web, delegate: delegate)
            XCTFail("原书页面未就绪：\(state)")
            return
        }
        try await Task.sleep(for: .milliseconds(300))
        _ = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: text, range: nil, follow: false, color: "#dce8e1"), in: nil, contentWorld: .defaultClient)
        let lefts = try await web.evaluateJavaScript("Array.from(document.querySelector('p').getClientRects()).map(r => Math.round(r.left + scrollX))", in: nil, contentWorld: .page) as? [Int] ?? []
        XCTAssertGreaterThan(lefts.count, 3, "长文应排成多个横页")
        XCTAssertEqual(lefts, lefts.indices.map { $0 * 390 }, "每页起点应为整页宽的倍数")
        let width = try await web.evaluateJavaScript("document.documentElement.scrollWidth", in: nil, contentWorld: .page) as? Int ?? 0
        XCTAssertEqual(width % 390, 0, "总宽应为整页宽的倍数")
        withExtendedLifetime(delegate) {}
    }
}

@MainActor private final class LoadDelegate: NSObject, WKNavigationDelegate {
    let complete: () -> Void
    /// 导航失败原因：CI 上进程启动受阻时，这里比一句「超时」更能说明问题。
    var failure: String?
    init(complete: @escaping () -> Void) { self.complete = complete }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { complete() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failure = error.localizedDescription }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failure = error.localizedDescription }
}

/// 载入原书页面并等它真正可用，返回是否就绪。
///
/// 不把 didFinish 当成唯一信号：CI 模拟器上，前一个语音用例收尾时 CoreAudio 会占满 I/O 线程池，
/// WebKit 的 WebContent 进程启动被拖住，导航迟迟不提交，文档始终是空的（getElementById 取不到元素）。
/// 这里改为轮询真实 DOM（本次载入的标记元素已出现），并在超时后重载一次再等。
/// 导航代理按参数传入，保证等待期间它不会被 ARC 提前释放（WKNavigationDelegate 是弱引用）。
@MainActor
private func loadOriginalPage(_ html: String, in web: WKWebView, delegate: LoadDelegate, marker: String) async -> Bool {
    // 语音用例可能还留着 CoreAudio 的 I/O 负载，它会拖慢 WebKit 进程启动：先让音频会话彻底释放。
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    for attempt in 0..<2 {
        delegate.failure = nil
        web.loadHTMLString(html, baseURL: nil)
        let deadline = Date().addingTimeInterval(attempt == 0 ? 45 : 60)
        while Date() < deadline {
            if await originalPageReady(web, marker: marker) { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
    return false
}

/// 原书页面是否已经可用：本次载入的标记元素已经出现在文档里。
@MainActor
private func originalPageReady(_ web: WKWebView, marker: String) async -> Bool {
    let script = "document.readyState + '|' + (document.querySelector(\"[data-marker='\(marker)']\") ? '1' : '0')"
    let state = (try? await web.evaluateJavaScript(script, in: nil, contentWorld: .page) as? String) ?? ""
    return state.hasSuffix("|1")
}

/// 页面当前状态，用于失败信息。
@MainActor
private func originalPageState(_ web: WKWebView, delegate: LoadDelegate) async -> String {
    let script = "document.readyState + '|' + (document.body ? document.body.innerHTML.length : -1)"
    let state = (try? await web.evaluateJavaScript(script, in: nil, contentWorld: .page) as? String) ?? "未知"
    return "readyState/正文长度=\(state)，导航失败=\(delegate.failure ?? "无")"
}

final class ExtendedReadingTests: XCTestCase {
    @MainActor func testLongScrollingDocumentRestoresPositionAfterLayoutAndResize() {
        let chapter = Chapter(title: "Long", text: (1...400).map { "第\($0)句测试。" + String(repeating: "长段落与自动换行，", count: 12) + "结束。\n" }.joined())
        let source = NativeTypesetter.attributed(chapter, preferences: .init())
        let offset = (chapter.text as NSString).range(of: "第199句测试").location
        let view = ReaderScrollTextView(usingTextLayoutManager: false)
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = source
        view.requestPosition(offset)
        // Request comes before SwiftUI supplies a nonzero frame.
        view.layoutIfNeeded()
        for width in [340.0, 290.0, 650.0] {
            view.frame = CGRect(x: 0, y: 0, width: width, height: 500)
            view.setNeedsLayout(); view.layoutIfNeeded()
            let glyph = view.layoutManager.glyphRange(forCharacterRange: NSRange(location: offset, length: 1), actualCharacterRange: nil)
            let rect = view.layoutManager.boundingRect(forGlyphRange: glyph, in: view.textContainer).offsetBy(dx: view.textContainerInset.left, dy: view.textContainerInset.top)
            XCTAssertTrue(view.bounds.intersects(rect), "Saved sentence must be visible after layout at width \(width)")
            XCTAssertGreaterThan(view.contentOffset.y, 1000)
        }
        let later = (chapter.text as NSString).range(of: "第300句测试").location
        view.requestPosition(later); view.layoutIfNeeded()
        let glyph = view.layoutManager.glyphRange(forCharacterRange: NSRange(location: later, length: 1), actualCharacterRange: nil)
        let rect = view.layoutManager.boundingRect(forGlyphRange: glyph, in: view.textContainer).offsetBy(dx: 0, dy: view.textContainerInset.top)
        XCTAssertTrue(view.bounds.intersects(rect))
    }
    @MainActor func testPDFImportRetainsPagesAndReadableText() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600))
        let data = renderer.pdfData { context in
            for index in 1...2 {
                context.beginPage()
                ("Page \(index). Read this text." as NSString).draw(at: CGPoint(x: 30, y: 30), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
        try data.write(to: url)
        let imported = try await BookImporter.read(url).book
        XCTAssertEqual(imported.chapters.count, 2)
        XCTAssertTrue(imported.chapters[1].text.contains("Page 2"))
        XCTAssertEqual(imported.pdf, data)
    }
    /// 版面提取（构建 157）：跨页重复页眉与页脚页码被剔除；双栏按栏序重排（绘制顺序故意先右后左）。
    @MainActor func testPDFImportDropsRunningHeadsAndOrdersColumns() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14)]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600))
        let data = renderer.pdfData { context in
            for page in 1...3 {
                context.beginPage()
                ("测试页眉标题" as NSString).draw(at: CGPoint(x: 30, y: 16), withAttributes: attributes)
                ("\(page)" as NSString).draw(at: CGPoint(x: 195, y: 566), withAttributes: attributes)
                if page == 1 {
                    // 先画右栏再画左栏：内容流顺序是乱的，只能靠几何分栏纠正。
                    for (index, y) in [116.0, 148.0, 180.0].enumerated() {
                        ("右栏第\(["一", "二", "三"][index])行文字" as NSString).draw(at: CGPoint(x: 250, y: y), withAttributes: attributes)
                    }
                    for (index, y) in [100.0, 132.0, 164.0].enumerated() {
                        ("左栏第\(["一", "二", "三"][index])行文字" as NSString).draw(at: CGPoint(x: 30, y: y), withAttributes: attributes)
                    }
                } else {
                    ("第\(page)页正文内容。" as NSString).draw(at: CGPoint(x: 30, y: 100), withAttributes: attributes)
                }
            }
        }
        try data.write(to: url)
        let imported = try await BookImporter.read(url).book
        XCTAssertEqual(imported.chapters.count, 3)
        for (index, chapter) in imported.chapters.enumerated() {
            XCTAssertFalse(chapter.text.contains("测试页眉标题"), "页眉应被剔除：\(chapter.text)")
            XCTAssertFalse(chapter.text.split(separator: "\n").contains("\(index + 1)"), "页脚页码应被剔除：\(chapter.text)")
        }
        let first = imported.chapters[0].text
        let leftEnd = try XCTUnwrap(first.range(of: "左栏第三行文字"))
        let rightStart = try XCTUnwrap(first.range(of: "右栏第一行文字"))
        XCTAssertTrue(leftEnd.lowerBound < rightStart.lowerBound, "双栏应先读完左栏再读右栏：\(first)")
        XCTAssertTrue(imported.chapters[1].text.contains("第2页正文内容。"))
    }
    func testMarkdownAndBackupFileImportAndInvalidJSON() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let markdown = base.appendingPathComponent("sample.md")
        try Data("# 第一章\n**正文**与[链接](https://example.com)。".utf8).write(to: markdown)
        let book = try await BookImporter.read(markdown).book
        XCTAssertTrue(book.chapters[0].text.contains("正文与链接。"))
        // Markdown 的原书图文与正文同源：两种模式的高亮与进度一致。
        let document = book.chapters[0].fields["document"]?.object
        XCTAssertTrue(document?["html"]?.string?.contains("正文与链接。") == true)
        XCTAssertEqual(OriginalDocument.fromText("一 & <二>\n\n三"), "<p>一 &amp; &lt;二&gt;</p><p>三</p>")
        let backup = base.appendingPathComponent("backup.json")
        let progress = ReadingProgress(chapter: 0, position: 0, updatedAt: 999)
        try Integrity.encoder().encode(BackupPacket(book: book, progress: progress)).write(to: backup)
        let imported = try await BookImporter.read(backup)
        XCTAssertEqual(imported.book, book); XCTAssertEqual(imported.progress, progress)
        try Data("{broken".utf8).write(to: backup)
        await assertImportThrows(backup)
    }
}

private final class ProgressCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [[Int]] = []
    func add(_ done: Int, _ total: Int) { lock.lock(); stored.append([done, total]); lock.unlock() }
    var values: [[Int]] { lock.lock(); defer { lock.unlock() }; return stored }
}

final class MemoryKeyValueStore: ProgressKeyValueStore {
    var values: [String: Any] = [:]
    var available = true
    func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
    var dictionaryRepresentation: [String: Any] { values }
    func synchronize() -> Bool { available }
}


// MARK: - 1.14 书库、书源、阅读与听书增强

import ReadiumZIPFoundation

extension NativeCoreTests {
    func testPalmDOCDecompressionHandlesLiteralsSpacesAndBackReferences() {
        // "abc" + 回溯 3 字节取 3 字节 + 「空格 + A」
        XCTAssertEqual(MobiReader.palmDOC([0x61, 0x62, 0x63, 0x80, 0x18, 0xC1]), Array("abcabc A".utf8))
        // 1…8 为原样字节段（多字节 UTF-8 走这里）
        let han = Array("书".utf8)
        XCTAssertEqual(MobiReader.palmDOC([UInt8(han.count)] + han), han)
    }

    func testMobiTrailingEntriesAreStripped() {
        // 多字节重叠 1 字节（低两位 0 → 1 字节）+ 一条 3 字节 TBS 记录（末字节 0x83）
        let record: [UInt8] = [0x41, 0x42, 0x00, 0xAA, 0xBB, 0x83]
        XCTAssertEqual(MobiReader.trailingSize(record, flags: 0b11), 4)
        XCTAssertEqual(MobiReader.trailingSize(record, flags: 0), 0)
    }

    func testMobiImportReadsTitleAuthorAndSplitsOnPageBreaks() async throws {
        func be16(_ v: Int) -> [UInt8] { [UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)] }
        func be32(_ v: Int) -> [UInt8] { [UInt8(v >> 24 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)] }
        let html = Array("<p>第一章正文。</p><mbp:pagebreak/><h1>第二回</h1><p>hello hello</p>".utf8)
        // PalmDOC 压缩：全部用 8 字节原样段编码
        var compressed: [UInt8] = []
        var i = 0
        while i < html.count { let n = min(8, html.count - i); compressed.append(UInt8(n)); compressed += html[i..<i + n]; i += n }
        let textRecord = compressed + [0x00, 0xAA, 0xBB, 0x83]
        let title = Array("测试书名".utf8), author = Array("鲁迅".utf8)
        let headerLength = 0xE8
        var r0 = [UInt8](repeating: 0, count: 16 + headerLength)
        r0.replaceSubrange(0..<2, with: be16(2))                 // PalmDOC 压缩
        r0.replaceSubrange(4..<8, with: be32(html.count))
        r0.replaceSubrange(8..<10, with: be16(1))                // 1 条正文记录
        r0.replaceSubrange(10..<12, with: be16(4096))
        r0.replaceSubrange(16..<20, with: Array("MOBI".utf8))
        r0.replaceSubrange(20..<24, with: be32(headerLength))
        r0.replaceSubrange(28..<32, with: be32(65001))           // UTF-8
        r0.replaceSubrange(0x6C..<0x70, with: be32(0xFFFF_FFFF))  // 没有图片
        r0.replaceSubrange(0x80..<0x84, with: be32(0x40))         // 有 EXTH
        r0.replaceSubrange(0xF2..<0xF4, with: be16(0b11))         // 尾部附加数据
        let exth = Array("EXTH".utf8) + be32(12 + 8 + author.count) + be32(1) + be32(100) + be32(8 + author.count) + author
        let nameOffset = r0.count + exth.count
        r0.replaceSubrange(0x54..<0x58, with: be32(nameOffset))
        r0.replaceSubrange(0x58..<0x5C, with: be32(title.count))
        r0 += exth + title + [0, 0]
        var file = [UInt8](repeating: 0, count: 78)
        file.replaceSubrange(60..<68, with: Array("BOOKMOBI".utf8))
        file.replaceSubrange(76..<78, with: be16(2))
        let first = 78 + 16 + 2
        file += be32(first) + be32(0) + be32(first + r0.count) + be32(1) + [0, 0]
        file += r0 + textRecord
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-test.mobi")
        try Data(file).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let book = try await BookImporter.read(url).book
        XCTAssertEqual(book.title, "测试书名")
        XCTAssertEqual(book.author, "鲁迅")
        XCTAssertEqual(book.format, "MOBI")
        XCTAssertEqual(book.chapters.count, 2)
        XCTAssertEqual(book.chapters[0].text.trimmingCharacters(in: .whitespacesAndNewlines), "第一章正文。")
        XCTAssertEqual(book.chapters[1].title, "第二回")
        XCTAssertTrue(book.chapters[1].text.contains("hello hello"))
    }

    func testMobiWithDRMIsRejected() async throws {
        var file = [UInt8](repeating: 0, count: 78)
        file.replaceSubrange(60..<68, with: Array("BOOKMOBI".utf8))
        file[77] = 2
        file += [0, 0, 0, 96, 0, 0, 0, 0, 0, 0, 0, 112, 0, 0, 0, 1, 0, 0]
        var r0 = [UInt8](repeating: 0, count: 16); r0[1] = 2; r0[9] = 1; r0[13] = 2   // encryption = 2
        file += r0 + [0x41]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-drm.azw")
        try Data(file).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await assertImportThrows(url) { XCTAssertTrue($0.localizedDescription.contains("DRM")) }
    }

    func testComicZipImportsImagesInNaturalOrderAsPages() async throws {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 6)).pngData { context in UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 4, height: 6)) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-comic.cbz")
        try? FileManager.default.removeItem(at: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try SafeArchive.blocking { try await Archive(url: url, accessMode: .create) }
        for name in ["10.png", "2.png", "1.png", "__MACOSX/._1.png", "readme.txt"] {
            let data = name.hasSuffix(".txt") ? Data("hi".utf8) : png
            try SafeArchive.blocking { try await archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count)) { position, size in data.subdata(in: Int(position)..<Int(position) + size) } }
        }
        let book = try await BookImporter.read(url).book
        XCTAssertEqual(book.format, "CBZ")
        XCTAssertEqual(book.fields["comic"]?.bool, true)
        XCTAssertEqual(book.chapters.map(\.title), ["第 1 页", "第 2 页", "第 3 页"])
        XCTAssertNotNil(book.coverData)
        let entry = ShelfEntry(book: book)
        XCTAssertTrue(entry.isComic)
        XCTAssertEqual(entry.chapterCount, 3)
    }

    func testChineseConversionKeepsLengthSoSentenceCoordinatesStay() {
        let simplified = "简体中文，这里是书库与阅读进度。"
        let traditional = ChineseConvert.apply(simplified, "s2t")
        XCTAssertNotEqual(traditional, simplified)
        XCTAssertEqual(traditional.utf16.count, simplified.utf16.count)
        XCTAssertTrue(traditional.contains("簡體"))
        XCTAssertEqual(ChineseConvert.apply(traditional, "t2s"), simplified)
        XCTAssertEqual(ChineseConvert.apply(simplified, "none"), simplified)
    }

    func testOPDSFeedParsesNavigationAcquisitionPagingAndSearch() {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom">
          <link rel="next" href="/opds/new?page=2" type="application/atom+xml;profile=opds-catalog"/>
          <link rel="search" href="/opds/search?q={searchTerms}" type="application/atom+xml"/>
          <entry><title>最新书籍</title><link rel="subsection" href="/opds/new" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/></entry>
          <entry><title>故乡</title><author><name>鲁迅</name></author><summary>&lt;p&gt;小说&lt;/p&gt;</summary>
            <link rel="http://opds-spec.org/acquisition" href="/get/pdf/1" type="application/pdf"/>
            <link rel="http://opds-spec.org/acquisition" href="/get/epub/1" type="application/epub+zip"/>
            <link rel="http://opds-spec.org/image/thumbnail" href="/cover/1"/></entry>
        </feed>
        """
        let feed = OPDSFeed.parse(Data(xml.utf8), base: URL(string: "http://nas.local:8083/opds")!)
        XCTAssertEqual(feed.next?.absoluteString, "http://nas.local:8083/opds/new?page=2")
        XCTAssertEqual(feed.searchTemplate, "/opds/search?q={searchTerms}")
        XCTAssertEqual(feed.entries.count, 2)
        XCTAssertNil(feed.entries[0].acquisition)
        XCTAssertEqual(feed.entries[0].navigation?.absoluteString, "http://nas.local:8083/opds/new")
        XCTAssertEqual(feed.entries[1].author, "鲁迅")
        XCTAssertEqual(feed.entries[1].summary, "小说")
        XCTAssertEqual(feed.entries[1].acquisition?.fileExtension, "epub", "多个格式时优先 EPUB")
        XCTAssertEqual(feed.entries[1].thumbnail?.absoluteString, "http://nas.local:8083/cover/1")
        XCTAssertTrue(ImportableFile.accepts("书.AZW3"))
        XCTAssertFalse(ImportableFile.accepts("封面.jpg"))
    }

    func testGroupPathsAreNormalizedAndOldCatalogsStillDecode() throws {
        XCTAssertEqual(AppModel.normalizedGroup(" 科幻 / 阿西莫夫 /"), "科幻/阿西莫夫")
        XCTAssertEqual(AppModel.normalizedGroup("//"), "")
        // 1.13 及更早的书库目录没有分组、隐藏、划线、添加时间字段
        let book = Book(title: "春", format: "TXT", chapters: [Chapter(title: "一", text: "盼望着。东风来了。")])
        var entry = ShelfEntry(book: book)
        entry.group = "散文"; entry.hidden = true
        entry.highlights = [Highlight(chapter: 0, start: 0, end: 1, text: "盼望着。东风来了。", color: "green", style: "wavy", note: "好")]
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as! [String: Any]
        let restored = try JSONDecoder().decode(ShelfEntry.self, from: JSONEncoder().encode(entry))
        XCTAssertEqual(restored.notes.first?.style, "wavy")
        XCTAssertTrue(restored.isHidden)
        for key in ["group", "hidden", "highlights", "addedAt"] { object[key] = nil }
        let old = try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.group); XCTAssertFalse(old.isHidden); XCTAssertTrue(old.notes.isEmpty)
        // 跨端备份协议不含整理字段
        let packet = try JSONSerialization.jsonObject(with: JSONEncoder().encode(BackupPacket(book: book, progress: .init()))) as! [String: Any]
        XCTAssertNil(packet["highlights"]); XCTAssertNil(packet["group"])
    }

    func testHighlightMarksMapSentencesToCharacterRangesOnEachPage() {
        let text = "第一句。第二句。第三句。"
        let sentences = Sentence.split(text)
        let range = ReaderMark.range(start: 1, end: 2, in: sentences)
        XCTAssertEqual(range.map { (text as NSString).substring(with: $0) }, "第二句。第三句。")
        XCTAssertNil(ReaderMark.range(start: 2, end: 5, in: sentences))
        // 只给落在本页的部分加标记，坐标换成页内坐标
        let page = NSAttributedString(string: (text as NSString).substring(with: NSRange(location: 4, length: 4)))
        let marked = ReaderMark.apply([ReaderMark(range: range!, color: "yellow", kind: "underline")], to: page, pageRange: NSRange(location: 4, length: 4))
        var effective = NSRange()
        XCTAssertNotNil(marked.attribute(.tyMark, at: 0, effectiveRange: &effective))
        XCTAssertEqual(effective, NSRange(location: 0, length: 4))
        XCTAssertTrue(Highlight(chapter: 0, start: 1, end: 2, text: "").contains(chapter: 0, sentence: 2))
    }

    func testGLMWavNormalizationCustomVoiceAndSpeakableText() throws {
        // 1. 纯符号/分割线不具备可朗读字符，含中英文或数字才算可朗读
        XCTAssertFalse(CloudSpeech.hasSpeakableText(""))
        XCTAssertFalse(CloudSpeech.hasSpeakableText("   \n\t "))
        XCTAssertFalse(CloudSpeech.hasSpeakableText("***"))
        XCTAssertFalse(CloudSpeech.hasSpeakableText("———"))
        XCTAssertFalse(CloudSpeech.hasSpeakableText("……"))
        XCTAssertFalse(CloudSpeech.hasSpeakableText("”"))
        XCTAssertTrue(CloudSpeech.hasSpeakableText("第一章"))
        XCTAssertTrue(CloudSpeech.hasSpeakableText("123"))
        XCTAssertTrue(CloudSpeech.hasSpeakableText("Hello!"))

        // 2. GLM 支持自定义/复刻音色，同时拦截其他服务商遗留音色
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "glm-tts", voice: "my_cloned_voice_01").voice, "my_cloned_voice_01")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "glm-tts", voice: "female-shaonv").voice, "tongtong")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "glm-tts", voice: "com.apple.voice.compact.zh-CN.Tingting").voice, "tongtong")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "glm-tts", voice: "zh-CN-XiaoxiaoNeural").voice, "tongtong")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "glm-tts", voice: "21m00Tcm4TlvDq8ikWAM").voice, "tongtong")

        // 3. WAV 校验与修复：支持 RIFF 长度少 4、流式 0xFFFFFFFF 占位长度、末尾奇数块未补齐，同时拒绝真正截断的音频
        let rate = 16000
        var samples = [Int16](repeating: 0, count: rate / 4)
        samples += (0..<rate / 2).map { Int16(8000 * sin(Double($0) * 0.2)) }
        func makeWav(riffSize: UInt32, dataSize: UInt32, trailingExtra: [UInt8] = []) -> Data {
            var wav = Data("RIFF".utf8)
            func put(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
            func put16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
            put(riffSize); wav.append(contentsOf: Array("WAVEfmt ".utf8))
            put(16); put16(1); put16(1); put(UInt32(rate)); put(UInt32(rate * 2)); put16(2); put16(16)
            wav.append(contentsOf: Array("data".utf8)); put(dataSize)
            for sample in samples { put16(UInt16(bitPattern: sample)) }
            wav.append(contentsOf: trailingExtra)
            return wav
        }
        let pcmBytes = UInt32(samples.count * 2)
        // (a) GLM 常见 RIFF 长度少算 4 字节
        let shortRiff = makeWav(riffSize: 32 + pcmBytes, dataSize: pcmBytes)
        let fixedShort = try CloudSpeech.normalizedWav(shortRiff)
        XCTAssertEqual(fixedShort.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian }, 36 + pcmBytes)
        // (b) 流式 WAV 头（RIFF 与 data 长度均为 0xFFFFFFFF）
        let streamingWav = makeWav(riffSize: 0xFFFF_FFFF, dataSize: 0xFFFF_FFFF)
        let fixedStreaming = try CloudSpeech.normalizedWav(streamingWav)
        XCTAssertEqual(fixedStreaming.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian }, 36 + pcmBytes)
        XCTAssertEqual(fixedStreaming.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 40, as: UInt32.self).littleEndian }, pcmBytes)
        XCTAssertNotNil(CloudSpeech.speechSpan(wav: streamingWav))
        // (c) 末尾附带奇数长度扩展块且未补齐 pad byte
        let oddTail: [UInt8] = Array("LIST".utf8) + [3, 0, 0, 0, 1, 2, 3]
        let oddChunkWav = makeWav(riffSize: 36 + pcmBytes + UInt32(oddTail.count), dataSize: pcmBytes, trailingExtra: oddTail)
        XCTAssertNoThrow(try CloudSpeech.normalizedWav(oddChunkWav))
        // (d) 真正截断的 WAV 仍被拒绝
        let truncatedWav = makeWav(riffSize: 36 + pcmBytes, dataSize: pcmBytes + 100)
        XCTAssertThrowsError(try CloudSpeech.normalizedWav(truncatedWav))
    }

    func testGLMBalanceErrorIsNotRetriedAsRateLimit() {
        let balance = Data(#"{"error":{"code":"1113","message":"余额不足或无可用资源包,请充值。"}}"#.utf8)
        let error = CloudSpeech.glmFailure(429, data: balance)
        XCTAssertFalse(error is APIError, "1113 不应按限流重试")
        XCTAssertTrue(error.localizedDescription.contains("glm-tts"))
        let rate = Data(#"{"error":{"code":1302,"message":"并发数过高"}}"#.utf8)
        XCTAssertEqual((CloudSpeech.glmFailure(429, data: rate) as? APIError)?.status, 429)
    }
}

extension NativeCoreTests {
    @MainActor func testHiddenReadingSessionsRequireUnlockAndReturnAfterUnhiding() {
        var hidden = ShelfEntry(book: Book(id: "hidden-book", title: "私密书", format: "TXT", chapters: [Chapter(title: "一", text: "正文。")]))
        hidden.hidden = true
        let visible = ShelfEntry(book: Book(id: "visible-book", title: "公开书", format: "TXT", chapters: [Chapter(title: "一", text: "正文。")]))
        let sessions = [hidden, visible].map { entry in
            ReadingSession(bookID: entry.id, title: entry.title, start: Date(), end: Date(), seconds: 30, listening: false)
        }
        XCTAssertEqual(AppModel.visibleSessions(sessions, entries: [hidden, visible], hiddenUnlocked: false).map(\.bookID), [visible.id])
        XCTAssertEqual(AppModel.visibleSessions(sessions, entries: [hidden, visible], hiddenUnlocked: true), sessions)
        hidden.hidden = nil
        XCTAssertEqual(AppModel.visibleSessions(sessions, entries: [hidden, visible], hiddenUnlocked: false), sessions)
    }

    @MainActor func testOriginalReaderRestoresSavesAndJumpsWithoutSpeech() async throws {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 480), configuration: config)
        let coordinator = OriginalBookView.Coordinator()
        coordinator.view = web
        defer {
            coordinator.onPositionChange = nil
            coordinator.loaded = false
            coordinator.key = "disposed"
            coordinator.view = nil
            web.stopLoading()
            web.navigationDelegate = nil
        }
        enum WaitError: Error { case timedOut(String) }
        @MainActor func waitUntil(_ description: String, timeout: Duration = .seconds(10),
                                  condition: @MainActor () async throws -> Bool) async throws {
            let clock = ContinuousClock(), deadline = clock.now.advanced(by: timeout)
            while !(try await condition()) {
                guard clock.now < deadline else {
                    XCTFail("Timed out waiting for \(description)")
                    throw WaitError.timedOut(description)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        @MainActor func page() async throws -> Int {
            let value = try await web.evaluateJavaScript("Math.round(scrollX / innerWidth)", in: nil, contentWorld: .defaultClient)
            return try XCTUnwrap(value as? Int)
        }
        coordinator.key = "chapter-0"
        coordinator.follow = false
        let text = (1...300).map { "这是第\($0)句用于验证原书阅读位置的正文。" }.joined()
        coordinator.readingScript = OriginalReadingPosition.script(text: text)
        coordinator.script = OriginalSpeechHighlight.script(text: text, range: nil, follow: false, color: "#ffff00")
        // Readiness requires the requested sentence, DOM scroll and UIKit scroll
        // to agree, including the viewport/font layout and the queued JS restore.
        @MainActor func waitForPosition(_ position: Int, height: Int) async throws {
            let offset = Sentence.split(text)[position].range.location
            try await waitUntil("sentence \(position) at height \(height)") {
                guard coordinator.loaded, coordinator.pendingPosition == nil else { return false }
                let json = try await web.evaluateJavaScript("""
                    (() => {
                      const node = document.querySelector('p').firstChild, range = document.createRange();
                      range.setStart(node, \(offset)); range.setEnd(node, \(offset + 1));
                      const rect = range.getBoundingClientRect();
                      const targetPage = Math.max(0, Math.floor((scrollX + rect.left + 1) / innerWidth));
                      return JSON.stringify({ready: document.fonts.status === 'loaded' &&
                        Math.abs(innerHeight - \(height)) < 1 && Math.abs(scrollX - targetPage * innerWidth) < 0.5 &&
                        rect.left >= -1 && rect.right <= innerWidth + 1 && rect.top >= -1 && rect.bottom <= innerHeight + 1,
                        x: scrollX});
                    })()
                    """, in: nil, contentWorld: .defaultClient) as! String
                let state = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
                return state["ready"] as? Bool == true &&
                    abs(web.scrollView.contentOffset.x - CGFloat((state["x"] as! NSNumber).doubleValue)) < 1
            }
        }
        coordinator.requestPosition(80, revision: 0)
        web.navigationDelegate = coordinator
        web.loadHTMLString(OriginalDocument.html("<p>\(text)</p>", css: ""), baseURL: nil)
        // A cold WebKit process can consume the whole position timeout on CI.
        try await waitUntil("initial WebKit navigation", timeout: .seconds(30)) { coordinator.loaded }
        try await waitForPosition(80, height: 480)
        let initialPage = try await page()
        XCTAssertGreaterThan(initialPage, 0, "没有播放声音时也应恢复到章内保存的位置")
        let marks = try await web.evaluateJavaScript("document.querySelectorAll('mark[data-ty-speech]').length", in: nil, contentWorld: .page) as? Int
        XCTAssertEqual(marks, 0, "恢复阅读位置不应制造朗读高亮")

        // 窗口缩小等真实视口变化仍需重排，并让同一句完整落在可见页内。
        web.frame.size.height = 300
        web.layoutIfNeeded()
        coordinator.viewportDidChange(web)
        try await waitForPosition(80, height: 300)
        let offset = Sentence.split(text)[80].range.location
        let resizedJSON = try await web.evaluateJavaScript("""
            (() => {
              const node = document.querySelector('p').firstChild, range = document.createRange();
              range.setStart(node, \(offset)); range.setEnd(node, \(offset + 1));
              const rect = range.getBoundingClientRect();
              return JSON.stringify({left:rect.left, right:rect.right, top:rect.top, bottom:rect.bottom, width:innerWidth, height:innerHeight, scroll:scrollX});
            })()
            """, in: nil, contentWorld: .page) as! String
        let resized = try JSONSerialization.jsonObject(with: Data(resizedJSON.utf8)) as! [String: Double]
        XCTAssertEqual(resized["height"]!, 300, accuracy: 1)
        XCTAssertGreaterThanOrEqual(resized["left"]!, -1, "缩小视口后仍应显示原阅读句的首字")
        XCTAssertLessThanOrEqual(resized["right"]!, resized["width"]! + 1)
        XCTAssertGreaterThanOrEqual(resized["top"]!, -1)
        XCTAssertLessThanOrEqual(resized["bottom"]!, resized["height"]! + 1, "正文不可藏在阅读工具下")
        let resizedPage = resized["scroll"]! / resized["width"]!
        XCTAssertEqual(resizedPage, resizedPage.rounded(), accuracy: 0.01, "重排后应停在整页边界")
        XCTAssertEqual(coordinator.readingPosition, 80)
        web.frame.size.height = 480
        web.layoutIfNeeded()
        coordinator.viewportDidChange(web)
        try await waitForPosition(80, height: 480)
        let expandedPage = try await page()
        XCTAssertEqual(expandedPage, initialPage, "收起工具后仍应回到相同阅读句所在页")

        let saved = expectation(description: "Manual page saved")
        var savedPosition = -1
        coordinator.onPositionChange = { position in savedPosition = position; saved.fulfill() }
        XCTAssertTrue(coordinator.accessibilityNextPage())
        await fulfillment(of: [saved], timeout: 5)
        XCTAssertGreaterThan(savedPosition, 80)
        try await waitUntil("manual page in DOM and UIKit") {
            let domPage = try await page()
            let nativePage = Int((web.scrollView.contentOffset.x / web.scrollView.bounds.width).rounded())
            return domPage == initialPage + 1 && nativePage == domPage
        }
        let manualPage: Int? = try await page()
        XCTAssertEqual(manualPage, initialPage + 1)

        // 翻页回写不能反过来跳到句首；书签/搜索的显式 revision 必须触发定位。
        coordinator.requestPosition(savedPosition, revision: 0)
        XCTAssertNil(coordinator.pendingPosition)
        coordinator.requestPosition(240, revision: 1)
        coordinator.restorePosition(web)
        try await waitForPosition(240, height: 480)
        let jumped = try await page()
        XCTAssertGreaterThan(jumped, initialPage + 1)
        coordinator.requestPosition(savedPosition, revision: 2)
        coordinator.restorePosition(web)
        try await waitForPosition(savedPosition, height: 480)
        let restored: Int? = try await page()
        // 跨端进度精确到句子；页首句横跨两页时，应从该句起点恢复，避免漏读。
        XCTAssertGreaterThan(restored ?? 0, 0)
        XCTAssertTrue((0...1).contains((manualPage ?? 0) - (restored ?? 0)))
        coordinator.onPositionChange = { _ in XCTFail("旧翻页回调不能覆盖新的同章书签跳转") }
        _ = coordinator.accessibilityNextPage()
        coordinator.requestPosition(260, revision: 3)
        coordinator.restorePosition(web)
        try await waitForPosition(260, height: 480)
        // A completion in the same content world drains the preceding page-read
        // and restore requests before checking the stale callback's guard.
        _ = try await web.evaluateJavaScript("0", in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(coordinator.readingPosition, 260)
        withExtendedLifetime(coordinator) {}
    }

    @MainActor func testOriginalReadingPositionSurvivesRepeatedTextAndSpeechMarkup() async throws {
        let delegate = LoadDelegate { }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 400), configuration: config)
        web.navigationDelegate = delegate
        let text = String(repeating: "重复的📖句子。\n", count: 160)
        let html = "<p data-marker='position'>重复的<b>📖句子</b>。</p>" + String(repeating: "<p>重复的<b>📖句子</b>。</p>", count: 159)
        let ready = await loadOriginalPage(OriginalDocument.html(html, css: ""), in: web, delegate: delegate, marker: "position")
        guard ready else {
            let state = await originalPageState(web, delegate: delegate)
            XCTFail("原书页面未就绪：\(state)")
            return
        }
        _ = try await web.evaluateJavaScript(OriginalReadingPosition.script(text: text), in: nil, contentWorld: .defaultClient)
        let late = try await web.evaluateJavaScript(OriginalReadingPosition.restore(120), in: nil, contentWorld: .defaultClient) as? Int ?? -1
        XCTAssertGreaterThan(late, 0)
        let before = try await web.evaluateJavaScript(OriginalReadingPosition.read(page: late), in: nil, contentWorld: .defaultClient) as? Int
        let sentences = Sentence.split(text)
        _ = try await web.evaluateJavaScript(OriginalSpeechHighlight.script(text: text, range: sentences[120].range, follow: false, color: "#ffff00"), in: nil, contentWorld: .defaultClient)
        let after = try await web.evaluateJavaScript(OriginalReadingPosition.read(page: late), in: nil, contentWorld: .defaultClient) as? Int
        XCTAssertEqual(before, after)
        XCTAssertGreaterThan(after ?? 0, 100)
        let first = try await web.evaluateJavaScript(OriginalReadingPosition.restore(0), in: nil, contentWorld: .defaultClient) as? Int
        XCTAssertEqual(first, 0)
        withExtendedLifetime(delegate) {}
    }
}
import MediaPlayer

extension NativeCoreTests {
    @MainActor func testSwitchingBooksRecalculatesLockScreenDuration() throws {
        let defaults = UserDefaults.standard
        let savedProvider = defaults.object(forKey: "voice.provider")
        let savedRate = defaults.object(forKey: "voice.rate")
        defaults.set("system", forKey: "voice.provider")
        defaults.set(1.0, forKey: "voice.rate")
        defer {
            defaults.set(savedProvider, forKey: "voice.provider")
            defaults.set(savedRate, forKey: "voice.rate")
        }
        let player = SpeechPlayer()
        defer { player.stop() }
        let first = Book(id: "audio-cache-first", title: "短章", format: "TXT", chapters: [Chapter(title: "一", text: "甲。乙。")])
        let text = String(repeating: "甲", count: 99) + "。" + String(repeating: "乙", count: 99) + "。"
        let second = Book(id: "audio-cache-second", title: "长章", format: "TXT", chapters: [Chapter(title: "一", text: text)])
        player.start(book: first, chapter: 0, position: 0)
        player.pause()
        let firstDuration = try XCTUnwrap(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyPlaybackDuration] as? Double)
        player.start(book: second, chapter: 0, position: 0)
        player.pause()
        let secondDuration = try XCTUnwrap(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyPlaybackDuration] as? Double)
        XCTAssertEqual(player.count, 2)
        XCTAssertEqual(firstDuration, 4.0 / 4.5, accuracy: 0.001)
        XCTAssertEqual(secondDuration, 200.0 / 4.5, accuracy: 0.001)
    }

    @MainActor func testCloudRequestsShareRetainedPrefetch() async throws {
        let pool = SpeechRequestPool<String>()
        let gate = AudioRequestTestGate()
        let started = expectation(description: "prefetch started")
        var calls = 0
        let first = Task { try await pool.value(for: "next sentence") {
            calls += 1; started.fulfill()
            await gate.wait()
            return "audio"
        } }
        await fulfillment(of: [started], timeout: 2)
        let second = Task { try await pool.value(for: "next sentence") { calls += 1; return "duplicate" } }
        pool.retainOnly(["next sentence"])
        try await Task.sleep(for: .milliseconds(30))
        gate.open()
        let firstResult = try await first.value, secondResult = try await second.value
        XCTAssertEqual(firstResult, "audio")
        XCTAssertEqual(secondResult, "audio")
        XCTAssertEqual(calls, 1, "Moving to a prefetched sentence must reuse the same request")
    }

    @MainActor func testCloudRequestsCancelObsoleteWorkAndBoundActualConcurrency() async throws {
        let pool = SpeechRequestPool<String>()
        let cleanup = AudioRequestTestGate()
        let started = expectation(description: "two requests started"); started.expectedFulfillmentCount = 2
        let cancelled = expectation(description: "obsolete requests cancelled"); cancelled.expectedFulfillmentCount = 2
        var active = 0, peak = 0
        var invoked: [String] = []
        func operation(_ key: String, old: Bool) async throws -> String {
            invoked.append(key); active += 1; peak = max(peak, active)
            defer { active -= 1 }
            if old {
                started.fulfill()
                do { try await Task.sleep(for: .seconds(30)) }
                catch {
                    cancelled.fulfill()
                    // The provider may take time to finish cancellation. Its slot must stay occupied.
                    await cleanup.wait()
                    throw error
                }
            }
            return key
        }
        let a = Task { try await pool.value(for: "a") { try await operation("a", old: true) } }
        let b = Task { try await pool.value(for: "b") { try await operation("b", old: true) } }
        await fulfillment(of: [started], timeout: 2)
        pool.retainOnly(["c", "d"])
        await fulfillment(of: [cancelled], timeout: 2)
        let c = Task { try await pool.value(for: "c") { try await operation("c", old: false) } }
        let d = Task { try await pool.value(for: "d") { try await operation("d", old: false) } }
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(Set(invoked), ["a", "b"], "New requests must wait until cancellation has finished")
        pool.retainOnly(["d"])
        try await Task.sleep(for: .milliseconds(30))
        cleanup.open()
        for task in [a, b, c] {
            do { _ = try await task.value; XCTFail("Obsolete work should be cancelled") }
            catch { XCTAssertTrue(error is CancellationError) }
        }
        let result = try await d.value
        XCTAssertEqual(result, "d")
        XCTAssertFalse(invoked.contains("c"), "Cancelled queued work must never call the provider")
        XCTAssertLessThanOrEqual(peak, 2)
        XCTAssertEqual(active, 0)
    }

    @MainActor func testCancelledRequestCannotRemoveItsSameKeyReplacement() async throws {
        let pool = SpeechRequestPool<String>()
        let oldGate = AudioRequestTestGate(), newGate = AudioRequestTestGate()
        let oldStarted = expectation(description: "old request started")
        let newStarted = expectation(description: "replacement request started")
        let old = Task { try await pool.value(for: "sentence") {
            oldStarted.fulfill(); await oldGate.wait(); return "old"
        } }
        await fulfillment(of: [oldStarted], timeout: 2)
        pool.retainOnly()
        let replacement = Task { try await pool.value(for: "sentence") {
            newStarted.fulfill(); await newGate.wait(); return "replacement"
        } }
        await fulfillment(of: [newStarted], timeout: 2)
        oldGate.open()
        do { _ = try await old.value; XCTFail("The old result must be discarded") }
        catch { XCTAssertTrue(error is CancellationError) }
        var duplicates = 0
        let joined = Task { try await pool.value(for: "sentence") { duplicates += 1; return "duplicate" } }
        try await Task.sleep(for: .milliseconds(30))
        newGate.open()
        let replacementResult = try await replacement.value, joinedResult = try await joined.value
        XCTAssertEqual(replacementResult, "replacement")
        XCTAssertEqual(joinedResult, "replacement")
        XCTAssertEqual(duplicates, 0)
    }
}

@MainActor private final class AudioRequestTestGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        guard !opened else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        let pending = waiters; waiters = []
        for waiter in pending { waiter.resume() }
    }
}
extension NativeCoreTests {
    @MainActor func testICloudRestoreAdoptsNewCatalogDespitePendingSave() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.restore." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let disk = try LibraryDisk(owner: "restore-test", base: base)
        let original = Book(id: "existing", title: "原书", format: "TXT", chapters: [Chapter(title: "一", text: "一。二。三。")])
        let added = Book(id: "added", title: "备份里的书", format: "TXT", chapters: [Chapter(title: "一", text: "新书。")])
        try disk.write(original); try disk.saveCatalog([ShelfEntry(book: original)])
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        model.saveProgress(original.id, chapter: 0, position: 1)
        var restored = original; restored.fields["title"] = .string("恢复后的书")
        let bookmark = Bookmark(chapter: 0, position: 2, excerpt: "三。")
        let archive = ICloudArchive(owner: "restore-test", books: [
            .init(packet: .init(book: restored, progress: .init(chapter: 0, position: 2, updatedAt: 20)), bookmarks: [bookmark]),
            .init(packet: .init(book: added, progress: .init()), bookmarks: [])
        ])
        model.restoreICloud(archive)
        await model.icloudTask?.value
        model.flushPendingSaves()
        XCTAssertEqual(model.icloud?.stage, .done)
        XCTAssertEqual(Set(model.entries.map(\.id)), ["existing", "added"])
        XCTAssertEqual(Set(try disk.catalog().map(\.id)), ["existing", "added"])
        XCTAssertEqual(model.entries.first { $0.id == original.id }?.progress.position, 2)
        XCTAssertEqual(try disk.catalog().first { $0.id == original.id }?.bookmarks.first?.id, bookmark.id)
        XCTAssertEqual(try disk.read(original.id).title, "恢复后的书")
        // 等待取消后的旧索引任务已经全部退出，再清理测试目录。
        _ = try await model.beginLibraryRestore()
    }

    @MainActor func testLibraryRestoreBlocksEditsAndPreservesOriginalOnFailure() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.restore." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let disk = try LibraryDisk(owner: "restore-test", base: base)
        let book = Book(id: "original", title: "原书", format: "TXT", chapters: [Chapter(title: "一", text: "一。二。")])
        try disk.write(book); try disk.saveCatalog([ShelfEntry(book: book)])
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        model.saveProgress(book.id, chapter: 0, position: 1)
        let rows = try await model.beginLibraryRestore()
        let expected = try Integrity.encoder().encode(rows)
        model.saveProgress(book.id, chapter: 0, position: 0)
        model.bookmark(book.id, chapter: 0, position: 0, excerpt: "一。")
        model.move([book.id], toGroup: "不应写入")
        model.flushPendingSaves()
        XCTAssertThrowsError(try model.removeLocal(book.id))
        do { try await model.add(book); XCTFail("还原期间不得导入") } catch {}
        do {
            try await model.importFiles([base.appendingPathComponent("not-opened.txt")])
            XCTFail("还原期间不得开始解析导入文件")
        } catch { XCTAssertTrue(error.localizedDescription.contains("正在还原书库")) }
        XCTAssertEqual(try Integrity.encoder().encode(model.entries), expected)
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), expected)
        model.endLibraryRestore(nil)
        let invalid = ICloudArchive(owner: "restore-test", books: [
            .init(packet: .init(book: book, progress: .init(chapter: 99, position: 0, updatedAt: 1)), bookmarks: [])
        ])
        model.restoreICloud(invalid)
        await model.icloudTask?.value
        XCTAssertEqual(model.icloud?.stage, .failed)
        XCTAssertFalse(model.restoringLibrary)
        XCTAssertEqual(try disk.read(book.id), book)
        XCTAssertEqual(try Integrity.encoder().encode(model.entries), expected)
        XCTAssertEqual(try Data(contentsOf: disk.root.appendingPathComponent("catalog.json")), expected)
        _ = try await model.beginLibraryRestore()
    }

    func testRestoreInvalidatesOnlyRestoredBookIndexes() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "guest", base: base)
        let original = Book(id: "existing", title: "原书", format: "TXT", chapters: [Chapter(title: "一", text: "原文。")])
        let kept = Book(id: "kept", title: "保留", format: "TXT", chapters: [Chapter(title: "一", text: "保留。")])
        for book in [original, kept] { try disk.write(book); disk.saveIndex(book.id, category: "旧分类", cover: Data([1, 2, 3])) }
        try disk.saveCatalog([original, kept].map { ShelfEntry(book: $0) })
        var replacement = original; replacement.fields["category"] = .string("新分类")
        let archive = ICloudArchive(owner: "guest", books: [.init(packet: .init(book: replacement, progress: .init()), bookmarks: [])])
        _ = try await disk.restore(archive, owner: "guest", entries: disk.catalog())
        XCTAssertNil(disk.cachedIndex(original.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: disk.root.appendingPathComponent("Index/existing.jpg").path))
        XCTAssertEqual(disk.cachedIndex(kept.id)?.0.category, "旧分类")
        XCTAssertEqual(disk.cachedIndex(kept.id)?.1, Data([1, 2, 3]))
        XCTAssertEqual(try disk.read(original.id).fields["category"]?.string, "新分类")
    }
}
extension NativeCoreTests {
    func testHUFFRejectsInvalidCodesWithoutTrappingAndBoundsExpansion() throws {
        let records = importFixHuffRecords()
        XCTAssertEqual(try HuffCDIC(records).unpack([0], limit: 8), Array(repeating: UInt8(65), count: 8))
        XCTAssertThrowsError(try HuffCDIC(records).unpack([0], limit: 7))
        XCTAssertEqual(try HuffCDIC(records).unpack([], limit: 0), [])

        var badHuff = Array(records[0])
        importFixPut32(31, into: &badHuff, at: 16)
        importFixPut32(1, into: &badHuff, at: 1040 + 30 * 8)
        let bad = try HuffCDIC([badHuff[...], records[1]])
        XCTAssertThrowsError(try bad.unpack([0, 0, 0, 1]))
    }

    func testHUFFRejectsOversizedOrTruncatedDictionaryMetadata() throws {
        let records = importFixHuffRecords()
        var badBits = Array(records[1])
        importFixPut32(63, into: &badBits, at: 12)
        var badCount = Array(records[1])
        importFixPut32(UInt32.max, into: &badCount, at: 8)
        importFixPut32(31, into: &badCount, at: 12)
        var badOffset = Array(records[1])
        importFixPut16(1, into: &badOffset, at: 16)
        var badLength = Array(records[1])
        importFixPut16(0x8002, into: &badLength, at: 18)
        for bad in [badBits, badCount, badOffset, badLength] {
            XCTAssertThrowsError(try HuffCDIC([records[0], bad[...]]))
        }
        XCTAssertThrowsError(try HuffCDIC([records[0]]))
        XCTAssertEqual(MobiReader.u32([UInt8](repeating: 0, count: 4), -1), 0)
        XCTAssertEqual(MobiReader.u16([UInt8](), 0), 0)
    }

    func testMobiRejectsOutOfRangeHUFFRecordCountBeforeAllocation() async throws {
        var header = [UInt8](repeating: 0, count: 132)
        importFixPut16(17480, into: &header, at: 0)
        importFixPut16(1, into: &header, at: 8)
        header.replaceSubrange(16..<20, with: Array("MOBI".utf8))
        importFixPut32(116, into: &header, at: 20)
        importFixPut32(2, into: &header, at: 0x70)
        importFixPut32(UInt32.max, into: &header, at: 0x74)
        let url = try importFixMobiFile(records: [header, [0], Array(importFixHuffRecords()[0])])
        defer { try? FileManager.default.removeItem(at: url) }
        await assertImportThrows(url)
    }

    func testMobiChapterCountDoesNotDropEnding() async throws {
        var header = [UInt8](repeating: 0, count: 16)
        importFixPut16(1, into: &header, at: 0)
        importFixPut16(1, into: &header, at: 8)
        for count in [3000, 3001] {
            let parts = Array(repeating: "body", count: count - 1) + ["UNIQUE_ENDING"]
            let body = Array(parts.joined(separator: "<mbp:pagebreak/>").utf8)
            let url = try importFixMobiFile(records: [header, body])
            defer { try? FileManager.default.removeItem(at: url) }
            let imported = try await BookImporter.read(url)
            XCTAssertEqual(imported.book.chapters.count, count)
            XCTAssertTrue(imported.book.chapters.last?.text.contains("UNIQUE_ENDING") == true)
        }
    }

    func testImportTXTWithFourMillionCharactersWithoutNewlines() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let text = String(repeating: "字", count: 4_000_001)
        let textURL = base.appendingPathComponent("large.txt")
        try Data(text.utf8).write(to: textURL)
        let largeText = try await BookImporter.read(textURL).book
        XCTAssertEqual(largeText.chapters.reduce(0) { $0 + $1.text.utf16.count }, 4_000_001)
    }

    func testValidateBookWith3001Chapters() throws {
        let manyChapters = Book(title: "章节很多的书", format: "TXT", chapters: (0..<3001).map { Chapter(title: "第 \($0 + 1) 章", text: "正文") })
        XCTAssertNoThrow(try manyChapters.validated())
        XCTAssertEqual(manyChapters.chapters.count, 3001)
    }

    func testImportRejectsMalformedEPUBOver100MiBWithoutSizeError() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let oversized = base.appendingPathComponent("oversized.epub")
        XCTAssertTrue(FileManager.default.createFile(atPath: oversized.path, contents: nil))
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: 100 * 1024 * 1024 + 1)
        try handle.close()
        await assertImportThrows(oversized) { error in
            XCTAssertFalse(error.localizedDescription.contains("100 MB"), "损坏文件可以报错，但不能再触发旧的文件大小上限")
        }
    }

    func testImportPaddedPDFPreservesTextAndOriginalData() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600))
        var pdf = renderer.pdfData { context in
            context.beginPage()
            ("Large PDF remains readable" as NSString).draw(at: CGPoint(x: 30, y: 30), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
        pdf.append(Data("\n%".utf8))
        pdf.append(Data(repeating: 0x20, count: 22 * 1024 * 1024))
        let pdfURL = base.appendingPathComponent("large.pdf")
        try pdf.write(to: pdfURL)
        let largePDF = try await BookImporter.read(pdfURL).book
        XCTAssertEqual(largePDF.chapters.count, 1)
        XCTAssertTrue(largePDF.chapters[0].text.contains("Large PDF remains readable"))
        XCTAssertEqual(largePDF.pdf, pdf)
    }

    func testSourceCredentialsAreLimitedToTheConfiguredOrigin() throws {
        let client = SourceHTTPClient(baseURL: URL(string: "https://library.example/opds")!, authorization: "Basic test-only")
        for address in ["https://library.example/book.epub", "https://LIBRARY.example:443/search.xml"] {
            let request = client.authorized(URLRequest(url: URL(string: address)!))
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Basic test-only")
        }
        for address in ["https://other.example/book.epub", "http://library.example/search.xml", "https://library.example:8443/opds", "file:///tmp/book.epub"] {
            var request = URLRequest(url: URL(string: address)!)
            request.setValue("Basic inherited-secret", forHTTPHeaderField: "Authorization")
            XCTAssertNil(client.authorized(request).value(forHTTPHeaderField: "Authorization"))
        }

        let xml = "<feed xmlns='http://www.w3.org/2005/Atom'><link rel='search' type='application/opensearchdescription+xml' href='https://other.example/search.xml'/></feed>"
        let feed = OPDSFeed.parse(Data(xml.utf8), base: URL(string: "https://library.example/opds")!)
        let description = try XCTUnwrap(feed.searchDescription)
        XCTAssertNil(client.authorized(URLRequest(url: description)).value(forHTTPHeaderField: "Authorization"))
    }

    func testSourceRedirectsRecheckCredentialsWithoutAnyNetworkRequest() throws {
        let origin = URL(string: "https://library.example/opds")!
        let client = SourceHTTPClient(baseURL: origin, authorization: "Basic test-only")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: origin) // Never resumed: no request or credentials leave this process.
        let response = try XCTUnwrap(HTTPURLResponse(url: origin, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil))
        for (address, expected) in [("https://other.example/book", false), ("http://library.example/book", false), ("https://library.example:8443/book", false), ("https://library.example:443/book", true)] {
            var redirected = URLRequest(url: URL(string: address)!)
            redirected.setValue("Basic inherited-secret", forHTTPHeaderField: "Authorization")
            client.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: redirected) { request in
                XCTAssertEqual(request?.value(forHTTPHeaderField: "Authorization"), expected ? "Basic test-only" : nil)
            }
        }
    }

    private func importFixHuffRecords() -> [ArraySlice<UInt8>] {
        var huff = [UInt8](repeating: 0, count: 1296)
        huff.replaceSubrange(0..<4, with: Array("HUFF".utf8))
        importFixPut32(16, into: &huff, at: 8)
        importFixPut32(1040, into: &huff, at: 12)
        for index in 0..<256 { importFixPut32(index < 128 ? 0x81 : 0x181, into: &huff, at: 16 + index * 4) }
        var cdic = [UInt8](repeating: 0, count: 21)
        cdic.replaceSubrange(0..<4, with: Array("CDIC".utf8))
        importFixPut32(1, into: &cdic, at: 8)
        importFixPut16(2, into: &cdic, at: 16)
        importFixPut16(0x8001, into: &cdic, at: 18)
        cdic[20] = 65
        return [huff[...], cdic[...]]
    }

    private func importFixMobiFile(records: [[UInt8]]) throws -> URL {
        var data = [UInt8](repeating: 0, count: 78 + records.count * 8)
        data.replaceSubrange(60..<68, with: Array("BOOKMOBI".utf8))
        importFixPut16(UInt16(records.count), into: &data, at: 76)
        var offset = data.count
        for (index, record) in records.enumerated() {
            importFixPut32(UInt32(offset), into: &data, at: 78 + index * 8)
            offset += record.count
        }
        for record in records { data += record }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("import-fix-" + UUID().uuidString + ".mobi")
        try Data(data).write(to: url)
        return url
    }

    private func importFixPut16(_ value: UInt16, into bytes: inout [UInt8], at offset: Int) {
        bytes[offset] = UInt8(truncatingIfNeeded: value >> 8)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: value)
    }

    private func importFixPut32(_ value: UInt32, into bytes: inout [UInt8], at offset: Int) {
        for index in 0..<4 { bytes[offset + index] = UInt8(truncatingIfNeeded: value >> ((3 - index) * 8)) }
    }
}

extension NativeCoreTests {
    @MainActor func testMiniMaxFinishesAudioWhenSubtitleEndsEarly() async throws {
        try await assertMiniMaxFinishesAudio(rate: 1, unmatchedEnding: false)
    }

    @MainActor func testMiniMaxFinishesUnmatchedLastWordAtDoubleRate() async throws {
        try await assertMiniMaxFinishesAudio(rate: 2, unmatchedEnding: true)
    }

    @MainActor private func assertMiniMaxFinishesAudio(rate: Double, unmatchedEnding: Bool) async throws {
        let defaults = UserDefaults.standard
        let settingKeys = ["voice.provider", "voice.rate", "voice.roles"]
        let savedSettings = settingKeys.map { defaults.object(forKey: $0) }
        defaults.set("minimax", forKey: "voice.provider")
        defaults.set(rate, forKey: "voice.rate")
        defaults.set(false, forKey: "voice.roles")
        defer {
            for (key, value) in zip(settingKeys, savedSettings) {
                if let value { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }

        let config = VoiceOptions.load()
        let unique = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let firstText = "开头\(unique)的最后数字是2026。"
        let nextText = "下一句\(unique)已经提前缓存。"
        let sentences = Sentence.split(firstText + nextText)
        XCTAssertEqual(sentences.map(\.text), [firstText, nextText])
        let firstRange = try XCTUnwrap(sentences.first?.range)
        let secondRange = try XCTUnwrap(sentences.last?.range)
        // Leave enough real playback time for a loaded CI simulator to resume the main actor
        // (4.0 s -> 2.0 s at 2x rate, >4x the 450 ms observation window) without wasting 12 s per test.
        let clipDuration = 4.0
        let wav = miniMaxTailTestWav(seconds: clipDuration)
        XCTAssertEqual(try AVAudioPlayer(data: wav).duration, clipDuration, accuracy: 0.01)

        func cacheKey(_ text: String) throws -> String {
            let body: [String: JSONValue] = [
                "provider": .string(config.provider), "model": .string(config.model),
                "voice": .string(config.voice),
                "groupId": .string(config.groupID), "input": .string(text)
            ]
            return Integrity.sha256(try Integrity.encoder().encode(body))
        }
        let firstKey = try cacheKey(firstText), nextKey = try cacheKey(nextText)
        let cacheFolder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent("TTSAudio", isDirectory: true)
        let cacheFiles = [firstKey, nextKey].map { cacheFolder.appendingPathComponent($0 + ".json") }
        defer { for url in cacheFiles { try? FileManager.default.removeItem(at: url) } }

        let firstWords: [CloudSpeech.Word] = unmatchedEnding
            ? [.init(text: "开头", start: 0, end: 0.12),
               .init(text: "二零二六", start: 0.12, end: 2.3)]
            : [.init(text: firstText, start: 0, end: 0.12)]
        CloudSpeech.storeCachedResult(.init(audio: wav, words: firstWords), forKey: firstKey)
        CloudSpeech.storeCachedResult(.init(audio: wav, words: [.init(text: nextText, start: 0, end: 2.3)]), forKey: nextKey)
        // Both unique sentences must be on disk before playback; this fixture needs no API call.
        _ = try XCTUnwrap(CloudSpeech.cachedResult(forKey: firstKey))
        _ = try XCTUnwrap(CloudSpeech.cachedResult(forKey: nextKey))

        let player = SpeechPlayer()
        defer { player.stop() }
        var followEvents: [(chapter: Int, position: Int, offset: Int?)] = []
        let subscription = player.followPublisher.sink { offset in
            followEvents.append((player.chapter, player.position, offset))
        }
        defer { subscription.cancel() }
        let book = Book(id: "tail-\(unique)", title: "句尾回归", format: "TXT",
                        chapters: [Chapter(title: "正文", text: firstText + nextText)])
        player.start(book: book, chapter: 0, position: 0)
        let started = try await miniMaxTailWait(timeout: 3) {
            player.playing && !player.buffering && player.position == 0
        }
        XCTAssertTrue(started, "本地缓存音频未开始播放：\(player.error ?? "无错误信息")")
        guard started else { return }

        // At either rate, observe after the old subtitle cutoff with ample margin before natural completion.
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(player.position, 0, "字幕提前结束或末词未匹配时，仍须播放完整音频")
        let followed = try XCTUnwrap(player.followOffset)
        XCTAssertGreaterThanOrEqual(followed, firstRange.location)
        XCTAssertLessThanOrEqual(followed, NSMaxRange(firstRange), "音频未结束前不得提前跟随到下一句；句尾结束光标仍属于当前句")
        followEvents.removeAll()

        let advanced = try await miniMaxTailWait(timeout: clipDuration / rate + 5) { player.position == 1 }
        XCTAssertTrue(advanced, "音频自然结束后应进入已缓存的下一句：\(player.error ?? "无错误信息")")
        XCTAssertEqual(player.position, 1)
        let receivedSecondSentence = try await miniMaxTailWait(timeout: 1) {
            followEvents.contains { $0.chapter == 0 && $0.position == 1 }
        }
        XCTAssertTrue(receivedSecondSentence, "进入下一句时必须发布原子跟读快照")
        XCTAssertFalse(followEvents.contains {
            $0.chapter == 0 && $0.position == 0 && $0.offset == firstRange.location
        }, "自然换句不得先回发第一句起点，造成原文跳闪")
        let secondSentenceEvents = followEvents.filter { $0.position == 1 }
        let firstSecondSentenceEvent = try XCTUnwrap(secondSentenceEvents.first)
        XCTAssertEqual(firstSecondSentenceEvent.chapter, 0)
        XCTAssertEqual(firstSecondSentenceEvent.offset, secondRange.location,
                       "下一句的首个跟读事件必须直接落在第二句起点")
        for event in secondSentenceEvents {
            XCTAssertEqual(event.chapter, 0)
            let offset = try XCTUnwrap(event.offset, "下一句跟读事件不能携带 nil 或旧句偏移")
            XCTAssertTrue(NSLocationInRange(offset, secondRange) || offset == NSMaxRange(secondRange),
                          "下一句偏移越界：chapter \(event.chapter), offset \(offset), range \(secondRange)")
        }
    }

    @MainActor private func miniMaxTailWait(timeout: TimeInterval, until predicate: () -> Bool) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        return predicate()
    }

    private func miniMaxTailTestWav(seconds: Double) -> Data {
        let sampleRate: UInt32 = 16_000
        let pcm = Data(repeating: 0, count: Int(Double(sampleRate) * seconds) * 2)
        var wav = Data("RIFF".utf8)
        func put32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        func put16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        put32(UInt32(36 + pcm.count)); wav.append(Data("WAVEfmt ".utf8))
        put32(16); put16(1); put16(1); put32(sampleRate); put32(sampleRate * 2); put16(2); put16(16)
        wav.append(Data("data".utf8)); put32(UInt32(pcm.count)); wav.append(pcm)
        return wav
    }
}


// MARK: - 阅读纸面

extension NativeCoreTests {
    @MainActor func testReaderHighlightUsesPaperAppearanceInsteadOfAppAppearance() {
        let defaults = UserDefaults.standard
        let key = ReaderPaper.alwaysLightKey
        let saved = defaults.object(forKey: key)
        defer {
            if let saved { defaults.set(saved, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }
        for alwaysLight in [false, true] {
            defaults.set(alwaysLight, forKey: key)
            for style in [UIUserInterfaceStyle.light, .dark] {
                let traits = UITraitCollection(userInterfaceStyle: style)
                for paper in ReaderPaper.allCases {
                    let preferences = ReaderPreferences(paper: paper.rawValue)
                    let palette = paper.resolve(darkAppearance: style == .dark, alwaysLight: alwaysLight)
                    let highlight = preferences.highlight.resolvedColor(with: traits)
                    XCTAssertEqual(highlight, UIColor(hex: palette.highlight), paper.rawValue)
                    XCTAssertEqual(highlight.cgColor.alpha, 1, accuracy: 0.001)
                    let foreground = UIColor(preferences.foreground).resolvedColor(with: traits)
                    XCTAssertGreaterThanOrEqual(foreground.contrastRatio(with: highlight), 4.5, paper.rawValue)
                }
            }
        }
    }

    /// 原书模式与原生模式使用同一字体键、纸色与交互蓝；原出版物的图像比例和显式颜色不被重绘。
    @MainActor func testOriginalReaderAppliesBundledSansFontsAndThemeWithoutChangingPublicationArtwork() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 90)).image { context in
            UIColor.systemTeal.setFill(); context.fill(CGRect(x: 0, y: 0, width: 160, height: 90))
        }
        let imageData = try XCTUnwrap(image.pngData())
        // 只建一个 WebView：每建一个都要拉起一个 WebContent 进程，CI 模拟器上容易撞上进程启动高峰。
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: config)
        let delegate = LoadDelegate { }
        web.navigationDelegate = delegate
        for key in ["hansans", "xixihei"] {
            // 每次载入都换一个标记：复用同一个 WebView 时要确认读到的是新文档，而不是上一次那一页。
            let marker = "reader-\(key)"
            let source = "<p id='reader-text' data-marker='\(marker)'>原书中的正文。</p><a id='reader-link' href='#chapter'>目录链接</a><a class='publication-link'>书内特定颜色</a><img id='artwork' src='data:image/png;base64,\(imageData.base64EncodedString())'><table><tr><td>原书表格</td></tr></table>"
            let ready = await loadOriginalPage(OriginalDocument.html(source, css: ".publication-link {color:rgb(80, 65, 50)}", color: "#17233A", background: "transparent", paper: "#F6F0E4", preferences: ReaderPreferences(font: key), accent: "#315BEE"), in: web, delegate: delegate, marker: marker)
            guard ready else {
                let state = await originalPageState(web, delegate: delegate)
                XCTFail("原书页面（\(key)）未就绪：\(state)")
                return
            }
            let font = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('reader-text')).fontFamily", in: nil, contentWorld: .page) as? String ?? ""
            XCTAssertTrue(font.contains(try XCTUnwrap(ReaderPreferences.bundledFonts[key])), key)
            XCTAssertFalse(font.contains("Songti"), "无衬线字体不能在原书模式退回宋体")
            let style = try await web.evaluateJavaScript("JSON.stringify({paper:document.getElementById('ty-reader-book').dataset.tyPaper, color:getComputedStyle(document.body).color, background:getComputedStyle(document.body).backgroundColor, accent:getComputedStyle(document.getElementById('reader-link')).color, publication:getComputedStyle(document.querySelector('.publication-link')).color, ratio:document.getElementById('artwork').getBoundingClientRect().width/document.getElementById('artwork').getBoundingClientRect().height, tables:document.querySelectorAll('table').length})", in: nil, contentWorld: .page) as? String
            let data = try XCTUnwrap(style?.data(using: .utf8))
            let result = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(result["paper"] as? String, "#F6F0E4")
            XCTAssertEqual(result["color"] as? String, "rgb(23, 35, 58)")
            XCTAssertEqual(result["background"] as? String, "rgba(0, 0, 0, 0)")
            XCTAssertEqual(result["accent"] as? String, "rgb(49, 91, 238)")
            XCTAssertEqual(result["publication"] as? String, "rgb(80, 65, 50)")
            XCTAssertEqual(try XCTUnwrap(result["ratio"] as? Double), 160.0 / 90.0, accuracy: 0.01)
            XCTAssertEqual(result["tables"] as? Int, 1)
        }
        withExtendedLifetime(delegate) {}
    }
}


// Import regressions: actual UIKit configuration, dismissal gate and coordinated file lifetime.
import UIKit
extension NativeCoreTests {
    @MainActor func testDocumentPickerCopiesSingleByDefaultAndBatchIsExplicit() {
        let single = LocalBookPicker { _ in }
        let controller = single.makeDocumentPicker(delegate: single.makeCoordinator())
        XCTAssertFalse(controller.allowsMultipleSelection)
        XCTAssertEqual(controller.documentPickerMode, .import)
        let batch = LocalBookPicker(multiple: true) { _ in }
        let batchController = batch.makeDocumentPicker(delegate: batch.makeCoordinator())
        XCTAssertTrue(batchController.allowsMultipleSelection)
        XCTAssertEqual(batchController.documentPickerMode, .import)
    }

    @MainActor func testPickerDelegateDeliversSelectionImmediatelyAndOnlyOnce() {
        let url = URL(fileURLWithPath: "/tmp/selection.txt")
        var deliveries: [[URL]?] = []
        let picker = LocalBookPicker { deliveries.append($0) }
        let coordinator = picker.makeCoordinator()
        let controller = picker.makeDocumentPicker(delegate: coordinator)
        coordinator.documentPicker(controller, didPickDocumentsAt: [url])
        XCTAssertEqual(deliveries.count, 1, "交付不能等待 sheet onDismiss")
        XCTAssertEqual(deliveries.first!, [url])
        coordinator.documentPicker(controller, didPickDocumentsAt: [])
        coordinator.documentPickerWasCancelled(controller)
        XCTAssertEqual(deliveries.count, 1)
    }

    @MainActor func testPickerCancelIsDistinctFromEmptyAndRejectsLateSelection() {
        var deliveries: [[URL]?] = []
        let picker = LocalBookPicker { deliveries.append($0) }
        let coordinator = picker.makeCoordinator()
        let controller = picker.makeDocumentPicker(delegate: coordinator)
        coordinator.documentPickerWasCancelled(controller)
        coordinator.documentPicker(controller, didPickDocumentsAt: [URL(fileURLWithPath: "/tmp/late.txt")])
        XCTAssertEqual(deliveries.count, 1)
        XCTAssertNil(deliveries[0])
        let empty = LocalBookPicker { deliveries.append($0) }
        empty.makeCoordinator().deliver([])
        XCTAssertEqual(deliveries.count, 2)
        XCTAssertEqual(deliveries[1], [])
    }

    @MainActor func testFileImportWaitsForAllModalDismissalsAndConsumesOneMode() async throws {
        try await withDesignModel { model, _, _ in
            let hub = UUID(), result = UUID()
            model.holdFileImportPresentation(hub)
            model.holdFileImportPresentation(result)
            model.requestFileImport(multiple: true)
            model.presentRequestedFileImport()
            XCTAssertNil(model.fileImportPicker)
            XCTAssertFalse(model.consumeFileImportRequest())
            model.releaseFileImportPresentation(result)
            XCTAssertTrue(model.fileImportRequested)
            XCTAssertNil(model.fileImportPicker, "结果 sheet 关闭时，ImportHub 仍占用呈现")
            model.releaseFileImportPresentation(hub)
            let request = try XCTUnwrap(model.fileImportPicker)
            XCTAssertTrue(request.multiple)
            XCTAssertFalse(model.fileImportRequested)
            model.releaseFileImportPresentation(hub)
            XCTAssertEqual(model.fileImportPicker?.id, request.id, "重复释放不能创建第二个选择器")
            model.completeFileImportSelection(nil)
            model.requestFileImport()
            model.presentRequestedFileImport()
            XCTAssertFalse(try XCTUnwrap(model.fileImportPicker).multiple, "批量取消后普通入口恢复单选")
            model.completeFileImportSelection(nil)
        }
    }

    @MainActor func testEmptySelectionReportsErrorButCancelDoesNotStartImport() async throws {
        try await withDesignModel { model, _, _ in
            model.completeFileImportSelection(nil)
            XCTAssertNil(model.message); XCTAssertNil(model.importReport); XCTAssertFalse(model.busy)
            model.completeFileImportSelection([])
            XCTAssertTrue(model.message?.contains("没有选中") == true)
            XCTAssertNil(model.importReport); XCTAssertFalse(model.busy)
        }
    }

    func testCoordinatedSnapshotSurvivesProviderReplacementAndRemovesPrivateCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("原始标题.txt")
        try Data("原来的文字。".utf8).write(to: source)
        let snapshot = try CoordinatedBookFile(copying: source)
        defer { snapshot.remove() }
        try Data("文件提供方已经替换了内容。".utf8).write(to: source, options: .atomic)
        let imported = try await BookImporter.read(snapshot.url)
        XCTAssertEqual(imported.book.title, "原始标题")
        XCTAssertTrue(imported.book.chapters[0].text.contains("原来的文字"))
        snapshot.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.directory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertThrowsError(try CoordinatedBookFile(copying: root.appendingPathComponent("missing.txt")))
    }

    @MainActor func testDelegateBeginsVisibleImportAndCoordinatedMissingFileKeepsSuccess() async throws {
        try await withDesignModel { model, disk, base in
            let good = base.appendingPathComponent("选择后立即响应.txt")
            try Data("真正导入并保存的文字。".utf8).write(to: good)
            let picker = LocalBookPicker { model.completeFileImportSelection($0) }
            picker.makeCoordinator().deliver([good, base.appendingPathComponent("不存在.txt")])
            XCTAssertTrue(model.busy, "delegate 当场进入 beginImport 并设置进度")
            XCTAssertEqual(model.activity, "正在导入书籍")
            for _ in 0..<200 where model.busy { try await Task.sleep(for: .milliseconds(25)) }
            XCTAssertFalse(model.busy)
            XCTAssertEqual(model.importReport?.successes, 1)
            XCTAssertEqual(model.importReport?.failures, 1)
            XCTAssertTrue(model.importReport?.finished == true)
            let row = try XCTUnwrap(model.entries.first)
            XCTAssertTrue(try disk.read(row.id).chapters[0].text.contains("真正导入"))
            XCTAssertEqual(model.notice?.importResults, true)
        }
    }

    func testSpeechCursorTurnsWhenTheCharacterEndsNotWhenTheNextWordStarts() {
        let text = "甲乙丙丁。"
        let word = [SpeechFollowCursor.Slice(range: NSRange(location: 0, length: 4), start: 0, end: 4)]
        XCTAssertEqual(SpeechFollowCursor.offset(text: text, words: word, time: 0.1), 0, "正在读「甲」时留在本页")
        XCTAssertEqual(SpeechFollowCursor.offset(text: text, words: word, time: 1), 1, "「甲」读完立刻落到「乙」")
        XCTAssertEqual(SpeechFollowCursor.offset(text: text, words: word, time: 3.5), 3)
        XCTAssertEqual(SpeechFollowCursor.offset(text: text, words: word, time: 4), 4, "词读完后句内还有标点，立刻落到标点")
        let sentence = [SpeechFollowCursor.Slice(range: NSRange(location: 0, length: 2), start: 0, end: 1)]
        XCTAssertEqual(SpeechFollowCursor.offset(text: "甲乙", words: sentence, time: 2), 1, "句末尾部静音不能跟进下一句")
        let gap = [
            SpeechFollowCursor.Slice(range: NSRange(location: 0, length: 1), start: 0, end: 0.4),
            SpeechFollowCursor.Slice(range: NSRange(location: 1, length: 1), start: 0.9, end: 1.3)
        ]
        XCTAssertEqual(SpeechFollowCursor.offset(text: "甲乙", words: gap, time: 0.2), 0)
        XCTAssertEqual(SpeechFollowCursor.offset(text: "甲乙", words: gap, time: 0.4), 1, "本页最后一个字一结束，空隙里也要翻过去")
        XCTAssertEqual(SpeechFollowCursor.offset(text: "甲乙", words: gap, time: 0.7), 1)
    }

    @MainActor func testSpeechPlayerSleepAtChapterEndStopsAtBoundaryAndAllowsManualSkip() {
        let player = SpeechPlayer()
        defer { player.stop() }
        let book = Book(id: "chapter-end-sleep", title: "睡前章节", format: "TXT", chapters: [
            Chapter(title: "第一章", text: "第一句。第二句。"),
            Chapter(title: "第二章", text: "下一章。")
        ])
        player.start(book: book, chapter: 0, position: 0)
        player.pause()

        player.setSleep(minutes: 15)
        XCTAssertNotNil(player.sleepUntil)
        XCTAssertFalse(player.sleepAtChapterEnd)
        XCTAssertTrue(player.hasActiveSleep)

        player.setSleepAtChapterEnd(true)
        XCTAssertTrue(player.sleepAtChapterEnd)
        XCTAssertNil(player.sleepUntil)
        XCTAssertNil(player.sleepMinutes)
        XCTAssertTrue(player.hasActiveSleep)

        // 越过第一章末尾时应停在第一章最后一句，不自动跨入第二章。
        player.skip(2)
        XCTAssertEqual(player.chapter, 0)
        XCTAssertEqual(player.position, 1)
        XCTAssertFalse(player.playing)
        XCTAssertFalse(player.sleepAtChapterEnd)

        // 用户主动点下一章时不受播完本章停止限制。
        player.setSleepAtChapterEnd(true)
        player.skipChapter(1)
        XCTAssertEqual(player.chapter, 1)
        XCTAssertEqual(player.position, 0)
    }

    func testReaderComfortPresetsAndRemainingTimeEstimator() {
        XCTAssertLessThan(ReaderComfortPreset.balanced.metrics.size, ReaderComfortPreset.airy.metrics.size)
        XCTAssertLessThan(ReaderComfortPreset.airy.metrics.size, ReaderComfortPreset.large.metrics.size)
        XCTAssertLessThan(ReaderComfortPreset.balanced.metrics.lineSpacing, ReaderComfortPreset.airy.metrics.lineSpacing)
        XCTAssertLessThan(ReaderComfortPreset.airy.metrics.lineSpacing, ReaderComfortPreset.large.metrics.lineSpacing)

        XCTAssertNil(ReaderComfortEstimator.remainingText(characters: 0))
        XCTAssertEqual(ReaderComfortEstimator.remainingText(characters: 120), L("即将读完"))
        XCTAssertTrue(ReaderComfortEstimator.remainingText(characters: 1440)?.contains("4") == true)
    }

    @MainActor
    func testSpeechPlayerProviderLabelIncludesCustomTTS() {
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "custom"), "自定义 TTS · 云端")
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "system"), "系统 · 离线")
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "minimax"), "MiniMax · 云端")
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "glm"), "智谱 GLM · 云端")
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "azure"), "Azure · 云端")
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "elevenlabs"), "ElevenLabs · 云端")
    }

    func testCloudSpeechBinaryDiskCacheRoundTrip() {
        let key = "test-binary-cache-\(UUID().uuidString)"
        let payload = Data(repeating: 0xAB, count: 2048)
        let original = CloudSpeech.Result(
            audio: payload,
            words: [CloudSpeech.Word(text: "听页", start: 0.1, end: 0.5)],
            spanStart: 0.1,
            spanEnd: 0.5
        )
        CloudSpeech.storeCachedResult(original, forKey: key)
        let loaded = CloudSpeech.cachedResult(forKey: key)
        XCTAssertEqual(loaded?.audio, payload)
        XCTAssertEqual(loaded?.words.count, 1)
        XCTAssertEqual(loaded?.words.first?.text, "听页")
        XCTAssertEqual(loaded?.spanStart, 0.1)
        XCTAssertEqual(loaded?.spanEnd, 0.5)
    }

    func testCloudSpeechBinaryDiskCachePrunesPairsWithoutOrphans() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-tts-prune-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let oldAudio = folder.appendingPathComponent("old-key.audio")
        let oldMeta = folder.appendingPathComponent("old-key.meta.json")
        let newAudio = folder.appendingPathComponent("new-key.audio")
        let newMeta = folder.appendingPathComponent("new-key.meta.json")

        try Data(repeating: 0x01, count: 1000).write(to: oldAudio)
        try Data("{\"words\":[]}".utf8).write(to: oldMeta)
        try Data(repeating: 0x02, count: 1000).write(to: newAudio)
        try Data("{\"words\":[]}".utf8).write(to: newMeta)

        let older = Date(timeIntervalSince1970: 1_700_000_000)
        let slightlyNewerOldMeta = Date(timeIntervalSince1970: 1_700_000_005)
        let newer = Date(timeIntervalSince1970: 1_700_001_000)
        try FileManager.default.setAttributes([.modificationDate: older], ofItemAtPath: oldAudio.path)
        try FileManager.default.setAttributes([.modificationDate: slightlyNewerOldMeta], ofItemAtPath: oldMeta.path)
        try FileManager.default.setAttributes([.modificationDate: newer], ofItemAtPath: newAudio.path)
        try FileManager.default.setAttributes([.modificationDate: newer], ofItemAtPath: newMeta.path)

        CloudSpeech.pruneDiskCache(in: folder, maxBytes: 1500)

        let remaining = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        XCTAssertEqual(remaining, Set(["new-key.audio", "new-key.meta.json"]))
    }

    func testICloudBackupCompressedRoundTripAndLegacyCompatibility() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-lzfse-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base)
        let text = String(repeating: "春天的风吹过安静的书页，留下一行细小的笔记。", count: 40)
        let book = Book(id: "book-lzfse", title: "测试压缩备份", author: "听页", format: "TXT",
                        chapters: [Chapter(title: "第一章", text: text)])
        let archive = ICloudArchive(
            owner: "guest",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            books: [ICloudArchive.Item(packet: BackupPacket(book: book, progress: .init()), bookmarks: [])]
        )
        let compressedURL = try store.save(archive)
        XCTAssertEqual(compressedURL.pathExtension, ICloudBackupStore.compressedExtension)
        let compressedSize = (try Data(contentsOf: compressedURL)).count
        let rawJSON = try Integrity.encoder().encode(archive)
        XCTAssertLessThan(compressedSize, rawJSON.count)

        let restored = try store.read(compressedURL, owner: "guest")
        XCTAssertEqual(restored.books.count, 1)
        XCTAssertEqual(restored.books.first?.packet.book.title, "测试压缩备份")

        // 同时验证旧版未压缩 .json 快照仍能被发现与正常解码
        let legacyURL = try store.directory(owner: "guest").appendingPathComponent("1699999999000-legacy.json")
        try rawJSON.write(to: legacyURL, options: .atomic)
        let list = try store.snapshots(owner: "guest")
        XCTAssertEqual(list.count, 2)
        let legacyRestored = try store.read(legacyURL, owner: "guest")
        XCTAssertEqual(legacyRestored.books.first?.packet.book.id, "book-lzfse")
    }

    func testICloudBackupCorruptCompressedFileMapsToFriendlyError() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-lzfse-corrupt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base)
        let dir = try store.directory(owner: "guest")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let corruptURL = dir.appendingPathComponent("1700000000000-corrupt.\(ICloudBackupStore.compressedExtension)")
        try Data("not-valid-lzfse-payload".utf8).write(to: corruptURL)
        XCTAssertThrowsError(try store.read(corruptURL, owner: "guest")) { error in
            XCTAssertTrue(error.localizedDescription.contains("无法解析"))
        }
    }

    func testSpotlightIndexExcludesHiddenBooksAndParsesActivity() {
        let visibleBook = Book(id: "spot-visible", title: "可见之书", author: "作者甲", format: "EPUB",
                               chapters: [Chapter(title: "一", text: "正文。")])
        var visibleEntry = ShelfEntry(book: visibleBook)
        visibleEntry.intro = "简介内容"
        let item = SpotlightIndex.item(for: visibleEntry)
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.uniqueIdentifier, SpotlightIndex.uniqueIdentifier(for: "spot-visible"))
        XCTAssertEqual(item?.attributeSet.title, "可见之书")

        var hiddenEntry = visibleEntry
        hiddenEntry.hidden = true
        XCTAssertNil(SpotlightIndex.item(for: hiddenEntry))

        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: SpotlightIndex.uniqueIdentifier(for: "spot-visible")]
        XCTAssertEqual(SpotlightIndex.bookID(from: activity), "spot-visible")
    }

    @MainActor
    func testTingyeIntentRouterQueuesAndConsumesOnce() {
        _ = TingyeIntentRouter.takePending()
        let center = NotificationCenter()
        let notified = XCTNSNotificationExpectation(name: .tingyePendingIntent, object: nil, notificationCenter: center)

        TingyeIntentRouter.dispatch(.continueListening, center: center)
        wait(for: [notified], timeout: 1.0)
        XCTAssertEqual(TingyeIntentRouter.pending, .continueListening)
        XCTAssertEqual(TingyeIntentRouter.takePending(), .continueListening)
        XCTAssertNil(TingyeIntentRouter.takePending())

        TingyeIntentRouter.dispatch(.openBook("spotlight-book"), center: center)
        XCTAssertEqual(TingyeIntentRouter.takePending(), .openBook("spotlight-book"))
        XCTAssertNil(TingyeIntentRouter.takePending())
    }

    func testLibraryDiskMigratesLegacyDocumentsContainerAndPreservesRestoreSiblings() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-migrate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let legacyBase = root.appendingPathComponent("Documents", isDirectory: true)
        let targetBase = root.appendingPathComponent("AppSupport", isDirectory: true)

        let legacyDisk = try LibraryDisk(owner: "guest", base: legacyBase)
        let book = Book(id: "migrated-book", title: "迁移测试", author: "听页", format: "TXT",
                        chapters: [Chapter(title: "一", text: "正文。")])
        try legacyDisk.write(book)
        try legacyDisk.saveCatalog([ShelfEntry(book: book)])
        let staleRestore = legacyBase.appendingPathComponent("TingyeNative/restore-stale", isDirectory: true)
        try FileManager.default.createDirectory(at: staleRestore, withIntermediateDirectories: true)

        let moved = try LibraryDisk.migrateLegacyContainerIfNeeded(
            from: legacyBase.appendingPathComponent("TingyeNative", isDirectory: true),
            to: targetBase.appendingPathComponent("TingyeNative", isDirectory: true)
        )
        XCTAssertTrue(moved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyBase.appendingPathComponent("TingyeNative").path))

        let migratedDisk = try LibraryDisk(owner: "guest", base: targetBase)
        let entries = try migratedDisk.catalog()
        XCTAssertEqual(entries.map(\.id), ["migrated-book"])
        XCTAssertEqual(try migratedDisk.read("migrated-book").title, "迁移测试")
        // restore-* 可能是合法账号书库，迁移不得按名字删除；应原样保留。
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetBase.appendingPathComponent("TingyeNative/restore-stale").path))
    }

    func testStorageUsageCountsIndexUnderCoversNotLibrary() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-storage-index-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let disk = try LibraryDisk(owner: "guest", base: base)
        let book = Book(id: "idx-book", title: "索引统计", author: "听页", format: "TXT",
                        chapters: [Chapter(title: "一", text: String(repeating: "正", count: 500))])
        try disk.write(book)
        disk.saveIndex(book.id, category: "小说", cover: Data(repeating: 0xAB, count: 64 * 1024))

        let items = StorageUsage.scan(libraryRoot: disk.root, derivedRoot: base.appendingPathComponent("derived"))
        let covers = items.first { $0.kind == .covers }?.bytes ?? 0
        let library = items.first { $0.kind == .library }?.bytes ?? 0
        XCTAssertGreaterThanOrEqual(covers, 64 * 1024)
        let indexBytes = StorageUsage.size(of: disk.root.appendingPathComponent("Index"))
        let totalLibraryDir = StorageUsage.size(of: disk.root)
        XCTAssertEqual(library, max(0, totalLibraryDir - indexBytes))
    }

    func testTransferRouteValidatesUploadHeadersAndBlocksCrossOrigin() {
        XCTAssertEqual(
            TransferRoute.validateHeaders(["host": "192.168.1.5:8080"], expectedHost: "192.168.1.5:8080", isUpload: true),
            400,
            "上传请求必须携带非空 X-File-Name"
        )
        XCTAssertEqual(
            TransferRoute.validateHeaders(["host": "evil.example:8080", "x-file-name": "a.txt"], expectedHost: "192.168.1.5:8080", isUpload: true),
            403,
            "Host 不匹配应被拒绝"
        )
        XCTAssertEqual(
            TransferRoute.validateHeaders(["host": "192.168.1.5:8080", "origin": "https://evil.example", "x-file-name": "a.txt"], expectedHost: "192.168.1.5:8080", isUpload: true),
            403,
            "跨站 Origin 应被拒绝"
        )
        XCTAssertNil(
            TransferRoute.validateHeaders(["host": "192.168.1.5:8080", "origin": "http://192.168.1.5:8080", "x-file-name": "book.epub"], expectedHost: "192.168.1.5:8080", isUpload: true)
        )
    }

    func testRemoteSourceAndCustomSpeechRejectEmbeddedCredentials() {
        XCTAssertFalse(RemoteSource.isValidAddress("https://user:pass@example.com/webdav", kind: .webdav))
        XCTAssertFalse(RemoteSource.isValidAddress("smb://user:pass@192.168.1.10", kind: .smb))
        XCTAssertTrue(RemoteSource.isValidAddress("https://example.com/webdav", kind: .webdav))
        XCTAssertNil(CloudSpeech.customSpeechEndpoint("https://user:secret@tts.example.com/v1"))
        XCTAssertNotNil(CloudSpeech.customSpeechEndpoint("https://tts.example.com/v1"))
    }

    func testReaderMarkStyleEqualityByValueAndRouterPDFCheck() {
        let a = ReaderMark.Style(color: UIColor(hex: 0xA34F36), kind: "underline")
        let b = ReaderMark.Style(color: UIColor(hex: 0xA34F36), kind: "underline")
        let c = ReaderMark.Style(color: UIColor(hex: 0xA34F36), kind: "wavy")
        XCTAssertTrue(a.isEqual(b))
        XCTAssertEqual(a.hash, b.hash)
        XCTAssertFalse(a.isEqual(c))

        var pdfBook = Book(id: "pdf-check", title: "PDF", format: "EPUB", chapters: [Chapter(title: "一", text: "")])
        pdfBook.fields["pdf"] = .string("a")
        XCTAssertFalse(pdfBook.hasDecodablePDF)
        XCTAssertEqual(ReaderRouter.destination(for: pdfBook), .epub)
        pdfBook.fields["pdf"] = .string(Data("%PDF".utf8).base64EncodedString())
        XCTAssertTrue(pdfBook.hasDecodablePDF)
        XCTAssertEqual(ReaderRouter.destination(for: pdfBook), .native)
    }

    func testCloudSpeechRejectsUnknownProvider() async {
        do {
            _ = try await CloudSpeech.synthesize("你好", provider: "unknown-provider", model: "", voice: "v1", key: "k", groupID: "")
            XCTFail("未知服务商应抛错而非静默回退")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("不支持"))
        }
    }

    func testICloudBackupDecodeArchiveSupportsUpperAndLowerTybackupExtension() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("tingye-tybackup-file-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ICloudBackupStore(root: base)
        let book = Book(id: "file-restore-1", title: "压缩还原", author: "听页", format: "TXT",
                        chapters: [Chapter(title: "一", text: "测试内容。")])
        let archive = ICloudArchive(owner: "guest", books: [ICloudArchive.Item(packet: BackupPacket(book: book, progress: .init()), bookmarks: [])])
        let saved = try store.save(archive)
        let data = try Data(contentsOf: saved)
        let upperURL = base.appendingPathComponent("Backup.TYBACKUP")
        let decoded = try ICloudBackupStore.decodeArchive(data, url: upperURL)
        XCTAssertEqual(decoded.books.first?.packet.book.id, "file-restore-1")
    }
}

// MARK: - TY-39/41/45 收尾：统计导出可见口径、临时导出清理

@MainActor extension NativeCoreTests {
    /// 导出包携带可见范围日归档；旧版无 archivedDays/sessions 的导出仍可解码。
    func testStatsExportCarriesArchivedDaysAndDecodesLegacyPayload() throws {
        let day = AppModel.dayKey(Date())
        let rows = [ArchivedReadingDay(day: day, bookID: "visible-book", listening: false, seconds: 600),
                    ArchivedReadingDay(day: day, bookID: "visible-book", listening: true, seconds: 300)]
        let payload = ReadingStatsExport(exportedAt: Date(), readingSeconds: [day: 900], entries: [], sessions: [], archivedDays: rows)
        let data = try Integrity.encoder().encode(payload)
        let decoded = try JSONDecoder().decode(ReadingStatsExport.self, from: data)
        XCTAssertEqual(decoded.archivedDays?.count, 2)
        XCTAssertEqual(decoded.archivedDays?.reduce(0) { $0 + $1.seconds }, 900)
        XCTAssertEqual(decoded.readingSeconds[day], 900)

        let legacy = Data(#"{"exportedAt":0,"readingSeconds":{"2026-01-01":60},"entries":[]}"#.utf8)
        let old = try JSONDecoder().decode(ReadingStatsExport.self, from: legacy)
        XCTAssertNil(old.archivedDays)
        XCTAssertNil(old.sessions)
    }

    /// 两处统计导出共用口径：时长、会话、日归档都只含可见书目，隐藏书不泄露标题与 ID。
    @MainActor func testStatsExportUsesVisibleScopeForSecondsSessionsAndArchives() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.stats-export." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let disk = try LibraryDisk(owner: "stats-export", base: base)
        let visible = Book(id: "visible-book", title: "公开的书", format: "TXT", chapters: [Chapter(title: "一", text: "一。二。")])
        let hidden = Book(id: "hidden-book", title: "私密的书", format: "TXT", chapters: [Chapter(title: "一", text: "三。四。")])
        try disk.write(visible); try disk.write(hidden)
        try disk.saveCatalog([ShelfEntry(book: visible), ShelfEntry(book: hidden)])
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        model.setHidden(["hidden-book"], true)
        let now = Date()
        let day = AppModel.dayKey(now)
        model.sessions = [
            ReadingSession(bookID: "visible-book", title: "公开的书", start: now, end: now.addingTimeInterval(600), seconds: 600, listening: false),
            ReadingSession(bookID: "hidden-book", title: "私密的书", start: now, end: now.addingTimeInterval(300), seconds: 300, listening: true)
        ]
        model.archivedReadingDays = [
            ArchivedReadingDay(day: day, bookID: "visible-book", listening: false, seconds: 120),
            ArchivedReadingDay(day: day, bookID: "hidden-book", listening: false, seconds: 999)
        ]
        model.hiddenUnlocked = false
        XCTAssertEqual(model.visibleSessions.map(\.bookID), ["visible-book"])
        XCTAssertEqual(model.visibleArchivedDays.map(\.bookID), ["visible-book"])
        XCTAssertEqual(model.visibleReadingSeconds[day] ?? 0, 720, accuracy: 0.001)

        let payload = ReadingStatsExport(exportedAt: now, readingSeconds: model.visibleReadingSeconds, entries: model.visibleEntries.map { .init(id: $0.id, title: $0.title, author: $0.author, chapterCount: $0.chapterCount, percent: $0.percentText, progress: $0.progress) }, sessions: model.visibleSessions, archivedDays: model.visibleArchivedDays)
        let json = String(data: try Integrity.encoder().encode(payload), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("私密的书"), "导出不得泄露隐藏书名")
        XCTAssertFalse(json.contains("hidden-book"), "导出不得泄露隐藏书 ID")

        model.hiddenUnlocked = true
        XCTAssertEqual(model.visibleSessions.count, 2, "解锁后恢复全量会话")
        _ = try await model.beginLibraryRestore()
    }

    /// 临时导出路径唯一；分享结束只清理本应用生成的带标识 JSON，不误删其它文件。
    func testExportedBookTemporaryURLIsUniqueAndCleanupOnlyTouchesOwnFile() throws {
        let a = ExportedBook.temporaryURL(prefix: "TingyeStats")
        let b = ExportedBook.temporaryURL(prefix: "TingyeStats")
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.pathExtension, "json")
        XCTAssertTrue(a.lastPathComponent.hasPrefix("TingyeStats-"))
        try Data("{}".utf8).write(to: a)
        ExportedBook(url: a).removeTemporaryFile()
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))

        let foreign = FileManager.default.temporaryDirectory.appendingPathComponent("a.json")
        try Data("{}".utf8).write(to: foreign)
        defer { try? FileManager.default.removeItem(at: foreign) }
        ExportedBook(url: foreign).removeTemporaryFile()
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path), "短名无标识文件不应被清理")
    }
}


// MARK: - 审查落地：iCloud 进度同步不得携带书籍正文（TY-06）
@MainActor extension NativeCoreTests {
    func testCloudProgressPayloadNeverCarriesBookText() throws {
        let locator = JSONValue.object([
            "href": .string("chapter-0"),
            "type": .string("text/plain"),
            "text": .object(["highlight": .string("私密正文摘句"), "before": .string("前文"), "after": .string("后文")]),
            "locations": .object(["position": .number(1)])
        ])
        // 投影只去掉正文摘句，保留匹配所需的资源路径与坐标。
        let stripped = try XCTUnwrap(ProgressSync.cloudLocator(locator))
        XCTAssertNil(stripped.object?["text"], "云端定位器不得含正文摘句")
        XCTAssertEqual(stripped.object?["href"], .string("chapter-0"))
        XCTAssertNotNil(stripped.object?["locations"])

        var progress = ReadingProgress(chapter: 0, position: 0, updatedAt: 100)
        progress.anchor = TextAnchor(quote: "私密原句", before: "前", after: "后")
        progress.locator = locator
        progress.locatorVersion = 1
        progress.publicationRevision = "rev"
        let payload = ProgressSync.payload(progress)
        XCTAssertEqual(payload["c"] as? Int, 0)
        XCTAssertEqual(payload["p"] as? Int, 0)
        XCTAssertNil(payload["anchor"], "文本锚点只留本机，绝不写入云端")
        if let encoded = payload["locator"] as? String {
            let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(encoded.utf8))
            XCTAssertNil(decoded.object?["text"], "上传的定位器不得含正文摘句")
            let serialized = String(data: try JSONSerialization.data(withJSONObject: payload), encoding: .utf8) ?? ""
            XCTAssertFalse(serialized.contains("私密正文摘句") || serialized.contains("私密原句"))
        }
    }
}



// MARK: - 审查收尾：读完、隐私、统计边界、排序与分组撤销（TY-21/39/40/42/43）
@MainActor extension NativeCoreTests {
    private func makeAuditFixture(_ books: [Book]) throws -> (model: AppModel, base: URL, defaults: UserDefaults, suite: String) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.audit." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let disk = try LibraryDisk(owner: "audit", base: base)
        for book in books { try disk.write(book) }
        try disk.saveCatalog(books.map { ShelfEntry(book: $0) })
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        return (model, base, defaults, suite)
    }

    private func auditBook(_ id: String, format: String = "TXT") -> Book {
        Book(id: id, title: id, format: format, chapters: [Chapter(title: "一", text: "正文。")])
    }

    func testFinishedStateIsExplicitReversibleAndLegacyProgressIsNotMigrated() async throws {
        let book = auditBook("single-page")
        let fixture = try makeAuditFixture([book])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        fixture.model.entries[0].progress = ReadingProgress(chapter: 0, position: 0, updatedAt: 100)
        fixture.model.entries[0].sentenceCounts = [1]
        XCTAssertEqual(fixture.model.entries[0].readFraction, 1, accuracy: 0.001)
        XCTAssertNil(fixture.model.entries[0].finishedAt, "单页或 99.5% 旧进度不得自动算读完")

        let progress = fixture.model.entries[0].progress
        fixture.model.setFinished(["single-page"], true)
        XCTAssertNotNil(fixture.model.entries[0].finishedAt)
        XCTAssertEqual(fixture.model.entries[0].progress, progress, "标记读完不得改写阅读位置")
        fixture.model.setFinished(["single-page"], false)
        XCTAssertNil(fixture.model.entries[0].finishedAt)
        XCTAssertEqual(fixture.model.entries[0].progress, progress)

        fixture.model.entries[0].finishedAt = Date(timeIntervalSince1970: 123)
        let data = try JSONEncoder().encode(fixture.model.entries[0])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["finishedAt"] = nil
        let legacy = try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(legacy.finishedAt, "旧目录缺少 finishedAt 时应保持未标记")
        _ = try await fixture.model.beginLibraryRestore()
    }

    func testPrivateSearchAndMiniPlayerNeverExposeHiddenTermsOrTitles() {
        let publicTerms = "公开词"
        XCTAssertEqual(ShelfSearchPrivacy.rememberedSearches(publicTerms, term: "私密书名", hiddenUnlocked: true), publicTerms)
        XCTAssertEqual(ShelfSearchPrivacy.rememberedSearches(publicTerms, term: " 新公开词 ", hiddenUnlocked: false), "新公开词\n公开词")
        XCTAssertEqual(ShelfSearchPrivacy.rememberedSearches(publicTerms, term: "  ", hiddenUnlocked: false), publicTerms)

        var hidden = ShelfEntry(book: auditBook("secret"))
        hidden.hidden = true
        XCTAssertTrue(MiniPlayerPrivacy.isPrivate(entry: hidden, hiddenUnlocked: false))
        XCTAssertFalse(MiniPlayerPrivacy.isPrivate(entry: hidden, hiddenUnlocked: true))
        XCTAssertTrue(MiniPlayerPrivacy.isPrivate(entry: nil, hiddenUnlocked: false), "目录缺项时也必须保守脱敏")
        XCTAssertEqual(MiniPlayerPrivacy.title(hidden.title, isPrivate: true), "私密书籍")
        XCTAssertEqual(MiniPlayerPrivacy.title(hidden.title, isPrivate: false), hidden.title)
    }

    func testRemovingBookmarkByIdentityCannotToggleOlderOrReanchoredBookmark() throws {
        let book = auditBook("annotations")
        let fixture = try makeAuditFixture([book])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        let first = Bookmark(chapter: 0, position: 0, excerpt: "甲")
        let second = Bookmark(chapter: 0, position: 0, excerpt: "乙")
        fixture.model.updateEntries([book.id]) { $0.bookmarks = [first, second] }
        fixture.model.removeBookmark(book.id, id: second.id)
        fixture.model.removeBookmark(book.id, id: second.id)
        XCTAssertEqual(fixture.model.entries.first?.bookmarks.map(\.id), [first.id])
        XCTAssertEqual(try fixture.model.disk?.catalog().first?.bookmarks.map(\.id), [first.id])
    }

    #if DEBUG
    func testRelockClosesOnlyPrivateSurfacesWithoutErasingPlayback() throws {
        let visible = auditBook("public"), hidden = auditBook("private")
        let fixture = try makeAuditFixture([visible, hidden])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        let model = fixture.model
        model.setHidden([hidden.id], true)
        model.hiddenUnlocked = true
        model.selectedBook = hidden
        model.readerJump = .init(id: hidden.id, target: .init(chapter: 0, position: 0))
        model.player.preparePausedForUIReview(book: hidden, chapter: 0, position: 0)
        model.showingPlayer = true
        model.relockHiddenBooks()
        XCTAssertFalse(model.hiddenUnlocked)
        XCTAssertNil(model.selectedBook)
        XCTAssertNil(model.readerJump)
        XCTAssertFalse(model.showingPlayer)
        XCTAssertEqual(model.player.book?.id, hidden.id)
        model.selectedBook = visible
        model.relockHiddenBooks()
        XCTAssertEqual(model.selectedBook?.id, visible.id)
        model.player.stop()
    }

    #endif

    func testHiddenHistoryDisappearsOnRelockAndHiddenDeletionErasesIt() async throws {
        let visible = auditBook("visible"), hidden = auditBook("secret")
        let fixture = try makeAuditFixture([visible, hidden])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        fixture.model.setHidden(["secret"], true)
        let now = Date()
        fixture.model.sessions = [
            ReadingSession(bookID: "visible", title: visible.title, start: now, end: now.addingTimeInterval(10), seconds: 10, listening: false),
            ReadingSession(bookID: "secret", title: "绝密标题", start: now, end: now.addingTimeInterval(10), seconds: 10, listening: false)
        ]
        fixture.model.hiddenUnlocked = true
        XCTAssertEqual(fixture.model.visibleSessions.count, 2)
        fixture.model.hiddenUnlocked = false
        XCTAssertEqual(fixture.model.visibleSessions.map(\.bookID), ["visible"])
        XCTAssertFalse(fixture.model.visibleSessions.map(\.title).contains("绝密标题"))

        fixture.model.hiddenUnlocked = true
        try fixture.model.removeLocal("secret")
        XCTAssertTrue(fixture.model.sessions.allSatisfy { $0.bookID != "secret" })
        XCTAssertTrue(fixture.model.visibleSessions.allSatisfy { $0.bookID == "visible" }, "删除后即使仍处于解锁态也不能复活隐藏历史")
        _ = try await fixture.model.beginLibraryRestore()
    }

    func testReadingIntervalExcludesExactEndAndCrossMidnightActivityIsSplit() async throws {
        let book = auditBook("midnight")
        let fixture = try makeAuditFixture([book])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        let calendar = Calendar.current
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())))
        let now = tomorrow.addingTimeInterval(10)
        let yesterdayKey = AppModel.dayKey(tomorrow.addingTimeInterval(-1))
        let todayKey = AppModel.dayKey(now)

        let day = try XCTUnwrap(calendar.dateInterval(of: .day, for: now))
        XCTAssertTrue(day.includesReading(day.start))
        XCTAssertTrue(day.includesReading(day.end.addingTimeInterval(-0.001)))
        XCTAssertFalse(day.includesReading(day.end), "次日零点不得重复计入上一日")

        fixture.model.recordActivity(seconds: 20, bookID: book.id, title: book.title, listening: false, now: now)
        XCTAssertEqual(fixture.model.readingSeconds[yesterdayKey] ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(fixture.model.readingSeconds[todayKey] ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(fixture.model.visibleReadingSeconds[yesterdayKey] ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(fixture.model.visibleReadingSeconds[todayKey] ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(fixture.model.sessions.count, 2)
        XCTAssertEqual(fixture.model.sessions[0].end, tomorrow)
        XCTAssertEqual(fixture.model.sessions[1].start, tomorrow)

        for identifier in [Calendar.Identifier.gregorian, .chinese] {
            var other = Calendar(identifier: identifier)
            other.timeZone = calendar.timeZone
            let interval = try XCTUnwrap(other.dateInterval(of: .day, for: now))
            XCTAssertTrue(interval.includesReading(interval.start))
            XCTAssertFalse(interval.includesReading(interval.end))
        }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let monthDate = try XCTUnwrap(utc.date(from: DateComponents(year: 2024, month: 1, day: 31, hour: 12)))
        let month = try XCTUnwrap(utc.dateInterval(of: .month, for: monthDate))
        XCTAssertEqual(utc.component(.month, from: month.end), 2)
        XCTAssertEqual(utc.component(.day, from: month.end), 1)
        XCTAssertFalse(month.includesReading(month.end))
        let yearDate = try XCTUnwrap(utc.date(from: DateComponents(year: 2024, month: 12, day: 31, hour: 12)))
        let year = try XCTUnwrap(utc.dateInterval(of: .year, for: yearDate))
        XCTAssertEqual(utc.component(.year, from: year.end), 2025)
        XCTAssertEqual(utc.component(.month, from: year.end), 1)
        XCTAssertEqual(utc.component(.day, from: year.end), 1)
        XCTAssertFalse(year.includesReading(year.end))

        var daylight = Calendar(identifier: .gregorian)
        daylight.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        for (monthNumber, dayNumber) in [(3, 10), (11, 3)] {
            let date = try XCTUnwrap(daylight.date(from: DateComponents(year: 2024, month: monthNumber, day: dayNumber, hour: 12)))
            let interval = try XCTUnwrap(daylight.dateInterval(of: .day, for: date))
            XCTAssertTrue(interval.includesReading(interval.start))
            XCTAssertFalse(interval.includesReading(interval.end), "夏令时切换日仍必须左闭右开")
            XCTAssertEqual(interval.end, daylight.dateInterval(of: .day, for: interval.end)?.start)
        }
        _ = try await fixture.model.beginLibraryRestore()
    }

    func testShelfProgressSortIsExplicitAndBookComicChoicesPersistSeparately() async throws {
        let old = ShelfEntry(book: auditBook("old-90"), progress: ReadingProgress(chapter: 0, position: 89, updatedAt: 100))
        let recent = ShelfEntry(book: auditBook("new-5"), progress: ReadingProgress(chapter: 0, position: 4, updatedAt: 200))
        var highProgress = old, lowProgress = recent
        highProgress.sentenceCounts = [100]; lowProgress.sentenceCounts = [100]
        let rows = [highProgress, lowProgress]
        let recency: (ShelfEntry) -> Double = { $0.progress.updatedAt }
        XCTAssertEqual(ShelfSorting.sorted(rows, order: "recent", kind: "books", recency: recency).map(\.id), ["new-5", "old-90"])
        XCTAssertEqual(ShelfSorting.sorted(rows, order: "progress", kind: "books", recency: recency).map(\.id), ["old-90", "new-5"])

        let fixture = try makeAuditFixture([])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        let defaults = UserDefaults.standard
        let oldBooks = defaults.object(forKey: "shelf.sort.books"), oldComics = defaults.object(forKey: "shelf.sort.comics")
        defer {
            if let oldBooks { defaults.set(oldBooks, forKey: "shelf.sort.books") } else { defaults.removeObject(forKey: "shelf.sort.books") }
            if let oldComics { defaults.set(oldComics, forKey: "shelf.sort.comics") } else { defaults.removeObject(forKey: "shelf.sort.comics") }
        }
        fixture.model.sortOrder = "progress"
        fixture.model.comicSortOrder = "title"
        XCTAssertEqual(defaults.string(forKey: "shelf.sort.books"), "progress")
        XCTAssertEqual(defaults.string(forKey: "shelf.sort.comics"), "title")
        fixture.model.sortOrder = "recent"
        fixture.model.comicSortOrder = "progress"
        XCTAssertEqual(defaults.string(forKey: "shelf.sort.books"), "recent")
        XCTAssertEqual(defaults.string(forKey: "shelf.sort.comics"), "progress")
        _ = try await fixture.model.beginLibraryRestore()
    }

    func testGroupRemovalFlattenOrKeepChildrenAndUndoPreserveHiddenBooks() async throws {
        let direct = auditBook("direct"), nested = auditBook("nested"), comic = auditBook("comic", format: "CBZ"), hidden = auditBook("hidden")
        let fixture = try makeAuditFixture([direct, nested, comic, hidden])
        defer { try? FileManager.default.removeItem(at: fixture.base); fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        fixture.model.updateEntries(["direct"]) { $0.group = "A/B" }
        fixture.model.updateEntries(["nested"]) { $0.group = "A/B/C/D" }
        fixture.model.updateEntries(["comic"]) { $0.group = "A/B/C" }
        fixture.model.updateEntries(["hidden"]) { $0.group = "A/B/H"; $0.hidden = true }

        let plan = fixture.model.groupRemoval("A/B")
        XCTAssertEqual(plan.originals.count, 3)
        XCTAssertEqual(plan.comics, 1)
        XCTAssertEqual(plan.subgroups, 2)
        XCTAssertTrue(fixture.model.applyRemoval(plan, keepingChildren: true))
        XCTAssertEqual(fixture.model.entries.first { $0.id == "direct" }?.group, "A")
        XCTAssertEqual(fixture.model.entries.first { $0.id == "nested" }?.group, "A/C/D")
        XCTAssertEqual(fixture.model.entries.first { $0.id == "comic" }?.group, "A/C")
        XCTAssertEqual(fixture.model.entries.first { $0.id == "hidden" }?.group, "A/B/H")
        XCTAssertTrue(fixture.model.entries.first { $0.id == "hidden" }?.isHidden == true)
        XCTAssertTrue(fixture.model.applyRemoval(plan, keepingChildren: true, undo: true))
        XCTAssertEqual(fixture.model.entries.first { $0.id == "nested" }?.group, "A/B/C/D")
        XCTAssertEqual(fixture.model.entries.first { $0.id == "hidden" }?.group, "A/B/H")

        XCTAssertTrue(fixture.model.applyRemoval(plan, keepingChildren: false))
        for id in ["direct", "nested", "comic"] {
            XCTAssertEqual(fixture.model.entries.first { $0.id == id }?.group, "A")
        }
        XCTAssertEqual(fixture.model.entries.first { $0.id == "hidden" }?.group, "A/B/H")
        XCTAssertTrue(fixture.model.applyRemoval(plan, keepingChildren: false, undo: true))
        for (id, group) in plan.originals {
            XCTAssertEqual(fixture.model.entries.first { $0.id == id }?.group, group)
        }
        _ = try await fixture.model.beginLibraryRestore()
    }
}

extension NativeCoreTests {
    func testOpenRouterShowsAffordableMandarinSpeechAndPinsPricedRoutes() throws {
        func row(_ id: String, languages: [String], voices: [String], format: String = "mp3") -> JSONValue {
            .object([
                "id": .string(id), "name": .string(id),
                "endpoints": .array([.object([
                    "provider_slug": .string("test/us"),
                    "input_modalities": .array([.object(["type": .string("text")])]),
                    "output_modalities": .array([.object([
                        "type": .string("speech"), "languages": .array(languages.map(JSONValue.string)),
                        "supported_parameters": .object([
                            "voice": .object(["values": .array(voices.map(JSONValue.string))]),
                            "response_format": .object(["values": .array([.string(format)])]),
                        ]),
                    ])]),
                ])]),
            ])
        }
        func price(_ id: String, prompt: String = "0.000001", completion: String = "0") -> JSONValue {
            .object(["id": .string(id), "pricing": .object(["prompt": .string(prompt), "completion": .string(completion)])])
        }

        let cheap = "provider/mandarin", expensive = "provider/premium", english = "provider/english"
        let gemini = "google/gemini-3.8-flash-lite-tts"
        let qwen = OpenRouterSpeech.recommendedModel
        let unknown = "provider/unknown"
        let models = OpenRouterSpeech.models(speech: [
            row(cheap, languages: ["zh-CN"], voices: ["en-US-A", "zh-CN-B"]),
            row(expensive, languages: ["zh"], voices: ["premium"]),
            row(english, languages: ["en"], voices: ["english"]),
            row(gemini, languages: [], voices: ["Kore"], format: "wav"),
            row(qwen, languages: [], voices: ["longanlingxin_v3.1", "longanhuan_v3.1"]),
            row(unknown, languages: [], voices: ["voice"]),
        ], prices: [price(cheap), price(expensive, prompt: "0.00008"), price(english),
                    price(gemini, completion: "0.000006"), price(qwen, completion: "0.000002"), price(unknown)])
        XCTAssertEqual(models.map(\.id), [qwen, cheap, gemini])
        XCTAssertEqual(models[0].defaultVoice, "longanhuan_v3.1")
        let model = try XCTUnwrap(models.first { $0.id == cheap })
        XCTAssertEqual(model.voices, ["zh-CN-B"])

        let approved = OpenRouterSpeech.approvedRoutes([
            .object(["tag": .string("test/us"), "pricing": .object(["prompt": .string("0.000001"), "completion": .string("0")])]),
            .object(["tag": .string("test/premium"), "pricing": .object(["prompt": .string("0.00008"), "completion": .string("0")])]),
        ], model: model, voice: model.defaultVoice)
        XCTAssertEqual(approved.map(\.slug), ["test/us"])
        let request = try OpenRouterSpeech.request("你好。", model: model, voice: model.defaultVoice, routes: approved, key: "test-key")
        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/audio/speech")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        let body = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(request.httpBody)).object
        XCTAssertEqual(body?["input"], .string("你好。"))
        XCTAssertEqual(body?["voice"], .string("zh-CN-B"))
        XCTAssertEqual(body?["response_format"], .string("mp3"))
        XCTAssertEqual(body?["provider"]?.object?["only"], .array([.string("test/us")]))
        XCTAssertThrowsError(try OpenRouterSpeech.request("你好。", model: model, voice: "", routes: [], key: "test-key"))
    }

    @MainActor
    func testGeminiProviderLabelAndVoiceCatalog() {
        XCTAssertEqual(VoiceOptions.providerName("gemini"), "Google Gemini")
        XCTAssertEqual(SpeechPlayer.providerLabel(for: "gemini"), "Gemini · 云端")
        XCTAssertEqual(VoiceOptions.defaultModel("gemini"), "gemini-3.8-flash-tts")
        XCTAssertEqual(VoiceOptions.defaultVoice("gemini"), "Kore")
        XCTAssertEqual(GeminiVoices.all.count, 30)
        XCTAssertEqual(GeminiVoices.prebuiltIDs.count, 30)
        XCTAssertTrue(GeminiVoices.prebuiltIDs.contains("Kore"))
        XCTAssertTrue(GeminiVoices.prebuiltIDs.contains("Sulafat"))
    }

    func testGeminiVoiceOptionsSanitizationAndModelCache() {
        let normalized = VoiceOptions.sanitized(provider: "gemini", model: "models/gemini-3.8-flash-lite-tts", voice: "Puck")
        XCTAssertEqual(normalized.model, "gemini-3.8-flash-lite-tts")
        XCTAssertEqual(normalized.voice, "Puck")

        let customModel = VoiceOptions.sanitized(provider: "gemini", model: "gemini-4-flash-tts", voice: "voice_custom_narrator")
        XCTAssertEqual(customModel.model, "gemini-4-flash-tts")
        XCTAssertEqual(customModel.voice, "voice_custom_narrator")

        let leaked = VoiceOptions.sanitized(provider: "gemini", model: "speech-2.8-hd", voice: "tongtong")
        XCTAssertEqual(leaked.model, "gemini-3.8-flash-tts")
        XCTAssertEqual(leaked.voice, "Kore")

        XCTAssertEqual(VoiceOptions.sanitized(provider: "glm", model: "gemini-3.8-flash-tts", voice: "Kore").voice, "tongtong")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "minimax", model: "gemini-3.8-flash-tts", voice: "Kore").model, "speech-2.8-hd")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "minimax", model: "gemini-3.8-flash-tts", voice: "Kore").voice, "male-qn-qingse")
        XCTAssertEqual(VoiceOptions.sanitized(provider: "elevenlabs", model: "gemini-3.8-flash-tts", voice: "Kore").voice, "21m00Tcm4TlvDq8ikWAM")

        let suite = "tingye.test.gemini.cache.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let cached = [
            CloudSpeech.GeminiModel(id: "gemini-3.8-flash-tts", displayName: "Gemini 3.8 Flash TTS", isTTS: true),
            CloudSpeech.GeminiModel(id: "gemini-4-neon", displayName: "Gemini Neon", isTTS: false),
        ]
        VoiceOptions.saveCachedGeminiModels(cached, defaults: defaults)
        XCTAssertEqual(VoiceOptions.cachedGeminiModels(defaults: defaults), cached)
    }

    func testGeminiModelNormalizationAndRequestPayloads() {
        XCTAssertEqual(CloudSpeech.geminiNormalizedModelID("models/gemini-2.5-flash-preview-tts"), "gemini-2.5-flash-preview-tts")
        XCTAssertEqual(CloudSpeech.geminiNormalizedModelID("  gemini-3.8-flash-tts  "), "gemini-3.8-flash-tts")
        XCTAssertNil(CloudSpeech.geminiNormalizedModelID(""))
        XCTAssertNil(CloudSpeech.geminiNormalizedModelID("../evil"))
        XCTAssertNil(CloudSpeech.geminiNormalizedModelID("gemini-3.8-flash-tts?key=abc"))

        XCTAssertFalse(CloudSpeech.geminiUsesInteractionsAPI(model: "gemini-3.8-flash-tts", voice: "Kore"))
        XCTAssertFalse(CloudSpeech.geminiUsesInteractionsAPI(model: "gemini-2.5-flash-preview-tts", voice: "voice_123"))
        XCTAssertTrue(CloudSpeech.geminiUsesInteractionsAPI(model: "gemini-3.8-flash-tts", voice: "voice_123"))
        XCTAssertTrue(CloudSpeech.geminiUsesInteractionsAPI(model: "gemini-3.8-flash-lite-tts", voice: "voicekey_abc"))

        let genBody = CloudSpeech.geminiRequestBody(text: "你好世界", model: "gemini-2.5-flash-preview-tts", voice: "Kore", useInteractions: false)
        XCTAssertEqual(genBody["generationConfig"]?.object?["responseModalities"]?.array?.first?.string, "AUDIO")
        XCTAssertEqual(
            genBody["generationConfig"]?.object?["speechConfig"]?.object?["voiceConfig"]?.object?["prebuiltVoiceConfig"]?.object?["voiceName"]?.string,
            "Kore"
        )

        let intBody = CloudSpeech.geminiRequestBody(text: "你好世界", model: "gemini-3.8-flash-tts", voice: "voice_123", useInteractions: true)
        XCTAssertEqual(intBody["model"]?.string, "gemini-3.8-flash-tts")
        XCTAssertEqual(intBody["generation_config"]?.object?["speech_config"]?.array?.first?.object?["voice"]?.string, "voice_123")
    }

    func testGeminiAudioExtractionAndPCMWavWrapping() throws {
        let pcmParams = CloudSpeech.geminiAudioParameters(from: "audio/L16;codec=pcm;rate=24000")
        XCTAssertTrue(pcmParams.isPCM)
        XCTAssertEqual(pcmParams.sampleRate, 24000)
        XCTAssertEqual(pcmParams.channels, 1)

        let wavParams = CloudSpeech.geminiAudioParameters(from: "audio/wav")
        XCTAssertFalse(wavParams.isPCM)

        // Generate 0.2s of audible 16-bit PCM samples at 24 kHz so speechSpan(wav:) can also verify it.
        let sampleCount = 4800
        var pcm = Data(capacity: sampleCount * 2)
        for i in 0..<sampleCount {
            var sample: Int16 = (i >= 1200 && i < 3600) ? 12000 : 0
            withUnsafeBytes(of: &sample) { pcm.append(contentsOf: $0) }
        }
        let wrapped = try CloudSpeech.wrapPCMAsWav(pcm, sampleRate: 24000, channels: 1)
        XCTAssertEqual(wrapped.count, 44 + pcm.count)
        XCTAssertEqual(try CloudSpeech.normalizedWav(wrapped, providerLabel: "Gemini"), wrapped)
        let span = try XCTUnwrap(CloudSpeech.speechSpan(wav: wrapped))
        XCTAssertGreaterThan(span.end, span.start)

        // Raw PCM from generateContent should be wrapped once into a valid WAV.
        let pcmResponse: [String: Tingye.JSONValue] = [
            "candidates": .array([
                .object([
                    "content": .object([
                        "parts": .array([
                            .object([
                                "inlineData": .object([
                                    "mimeType": .string("audio/L16;codec=pcm;rate=24000"),
                                    "data": .string(pcm.base64EncodedString())
                                ])
                            ])
                        ])
                    ])
                ])
            ])
        ]
        let decodedPCM = try CloudSpeech.geminiAudioData(from: pcmResponse)
        XCTAssertEqual(decodedPCM, wrapped)

        // Native WAV from Gemini 3.8 unary response must NOT be double-wrapped.
        let wavResponse: [String: Tingye.JSONValue] = [
            "candidates": .array([
                .object([
                    "content": .object([
                        "parts": .array([
                            .object([
                                "inlineData": .object([
                                    "mimeType": .string("audio/wav"),
                                    "data": .string(wrapped.base64EncodedString())
                                ])
                            ])
                        ])
                    ])
                ])
            ])
        ]
        let decodedWAV = try CloudSpeech.geminiAudioData(from: wavResponse)
        XCTAssertEqual(decodedWAV, wrapped)

        // Interactions response format (steps[].content[].data) should also decode cleanly.
        let interactionsResponse: [String: Tingye.JSONValue] = [
            "steps": .array([
                .object([
                    "type": .string("model_output"),
                    "content": .array([
                        .object([
                            "type": .string("audio"),
                            "mime_type": .string("audio/wav"),
                            "data": .string(wrapped.base64EncodedString())
                        ])
                    ])
                ])
            ])
        ]
        let decodedInteractions = try CloudSpeech.geminiAudioData(from: interactionsResponse)
        XCTAssertEqual(decodedInteractions, wrapped)
    }

    func testGeminiModelsVoicesParsingAndFailureClassification() {
        let modelsJSON = Data("""
        {
          "models": [
            {
              "name": "models/gemini-3.8-flash-tts",
              "displayName": "Gemini 3.8 Flash TTS",
              "description": "Flagship text-to-speech model",
              "supportedGenerationMethods": ["generateContent", "countTokens"]
            },
            {
              "name": "models/gemini-4-neon",
              "displayName": "Gemini Neon",
              "description": "General multimodal model",
              "supportedGenerationMethods": ["generateContent"]
            },
            {
              "name": "models/gemini-embedding-001",
              "displayName": "Gemini Embedding",
              "supportedGenerationMethods": ["embedContent"]
            },
            {
              "name": "models/gemini-live-1",
              "displayName": "Gemini Live 1",
              "supportedGenerationMethods": ["bidiGenerateContent"]
            }
          ],
          "nextPageToken": "page-2"
        }
        """.utf8)
        let parsedModels = CloudSpeech.parseGeminiModels(from: modelsJSON)
        XCTAssertEqual(parsedModels.nextPageToken, "page-2")
        XCTAssertEqual(parsedModels.models.map(\.id), ["gemini-3.8-flash-tts", "gemini-4-neon"])
        XCTAssertEqual(parsedModels.models.first?.isTTS, true)
        XCTAssertEqual(parsedModels.models.last?.isTTS, false)

        let voicesJSON = Data("""
        {
          "voices": [
            {"id": "voice_custom_01", "display_name": "深夜播音", "type": "prompted", "language_code": "zh-CN"},
            {"id": "Kore", "display_name": "Kore", "type": "prebuilt"},
            {"id": "ext_narrator_zh", "display_name": "Warm Narrator", "type": "prebuilt", "language_code": "zh-CN"}
          ]
        }
        """.utf8)
        let parsedVoices = CloudSpeech.parseGeminiVoices(from: voicesJSON)
        XCTAssertEqual(parsedVoices.first?.value, "voice_custom_01")
        XCTAssertEqual(parsedVoices.first?.label, "深夜播音 · 自定义")
        XCTAssertTrue(parsedVoices.contains(where: { $0.value == "Kore" && $0.label == "Kore · 坚定" }))
        XCTAssertTrue(parsedVoices.contains(where: { $0.value == "ext_narrator_zh" && $0.label == "Warm Narrator · zh-CN" }))

        let rateLimit = CloudSpeech.geminiFailure(429, data: Data(#"{"error":{"code":429,"status":"RESOURCE_EXHAUSTED","message":"Quota exceeded"}}"#.utf8))
        XCTAssertEqual((rateLimit as? APIError)?.status, 429)
        XCTAssertEqual((rateLimit as? APIError)?.code, "TTS_RATE_LIMIT")

        let badKey = CloudSpeech.geminiFailure(400, data: Data(#"{"error":{"code":400,"status":"INVALID_ARGUMENT","message":"API key not valid."}}"#.utf8))
        XCTAssertTrue(badKey.localizedDescription.contains("API Key"))

        let unsupportedModality = CloudSpeech.geminiFailure(400, data: Data(#"{"error":{"code":400,"status":"INVALID_ARGUMENT","message":"Model does not support the requested response modalities: audio"}}"#.utf8))
        XCTAssertTrue(unsupportedModality.localizedDescription.contains("AUDIO"))
    }

    @MainActor
    func testEPUBNavigationQueueSerializesAndCoalescesOverlappingRequests() async {
        let queue = EPUBNavigationQueue<String>(retryDelays: [.milliseconds(10)])
        var inFlight = 0
        var maxInFlight = 0
        var executed: [String] = []
        var succeeded: [String] = []
        var failed: [String] = []
        var firstGate: CheckedContinuation<Bool, Never>?
        var finalDone: CheckedContinuation<Void, Never>?

        let perform: @MainActor (String) async -> Bool = { target in
            inFlight += 1
            maxInFlight = max(maxInFlight, inFlight)
            executed.append(target)
            defer { inFlight -= 1 }
            if target == "first" {
                return await withCheckedContinuation { continuation in
                    firstGate = continuation
                }
            }
            return true
        }
        let onSuccess: @MainActor (EPUBNavigationQueue<String>.Entry) -> Void = { entry in
            succeeded.append(entry.target)
            if entry.target == "third" { finalDone?.resume(); finalDone = nil }
        }
        let onFailure: @MainActor (EPUBNavigationQueue<String>.Entry) -> Void = { entry in
            failed.append(entry.target)
        }

        let firstID = UUID()
        queue.enqueue(.init(id: firstID, target: "first", silentOnFailure: true), perform: perform, onSuccess: onSuccess, onFailure: onFailure)
        // Same ID must be deduplicated (SwiftUI updateUIViewController re-renders).
        queue.enqueue(.init(id: firstID, target: "first", silentOnFailure: true), perform: perform, onSuccess: onSuccess, onFailure: onFailure)
        while firstGate == nil { await Task.yield() }

        // Overlapping requests arrive while Readium is still jumping on "first".
        queue.enqueue(.init(id: UUID(), target: "second", silentOnFailure: true), perform: perform, onSuccess: onSuccess, onFailure: onFailure)
        queue.enqueue(.init(id: UUID(), target: "third", silentOnFailure: true), perform: perform, onSuccess: onSuccess, onFailure: onFailure)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            finalDone = continuation
            firstGate?.resume(returning: true)
            firstGate = nil
        }

        XCTAssertEqual(maxInFlight, 1, "Readium go(to:) 不得并发重入")
        XCTAssertEqual(executed, ["first", "third"], "中间被覆盖的请求应直接合并到最新目标")
        XCTAssertEqual(succeeded, ["third"])
        XCTAssertTrue(failed.isEmpty)
    }

    @MainActor
    func testEPUBNavigationQueueRetriesTransientBusyStateAndReportsExhaustedFailure() async {
        let queue = EPUBNavigationQueue<String>(retryDelays: [.milliseconds(5), .milliseconds(5)])
        var attempts = 0
        var retrySucceeded = false
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.enqueue(
                .init(id: UUID(), target: "recover", silentOnFailure: true),
                perform: { _ in
                    attempts += 1
                    return attempts >= 3
                },
                onSuccess: { _ in
                    retrySucceeded = true
                    done.resume()
                },
                onFailure: { _ in
                    done.resume()
                }
            )
        }
        XCTAssertTrue(retrySucceeded)
        XCTAssertEqual(attempts, 3)

        let failID = UUID()
        var failureEntry: EPUBNavigationQueue<String>.Entry?
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.enqueue(
                .init(id: failID, target: "broken", silentOnFailure: false),
                perform: { _ in false },
                onSuccess: { _ in done.resume() },
                onFailure: { entry in
                    failureEntry = entry
                    done.resume()
                }
            )
        }
        XCTAssertEqual(failureEntry?.id, failID)
        XCTAssertEqual(failureEntry?.silentOnFailure, false)
    }
}



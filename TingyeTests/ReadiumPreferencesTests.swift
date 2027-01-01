import XCTest
import ReadiumNavigator
import ReadiumShared
@testable import Tingye

final class ReadiumPreferencesTests: XCTestCase {
    private func mapped(_ prefs: ReaderPreferences = .init(), dark: Bool = false,
                        alwaysLight: Bool = false, doublePage: Bool = true,
                        width: Double = 390, fixed: Bool = false,
                        fontLineHeight: Double = 23) -> EPUBPreferences {
        ReadiumPreferencesBridge.preferences(
            prefs, darkAppearance: dark, alwaysLight: alwaysLight,
            doublePage: doublePage, viewportWidth: width, fixedLayout: fixed,
            fontFamily: "-apple-system", fontLineHeight: fontLineHeight)
    }

    func testEveryPaperResolvesExactDayNightAndAlwaysLightColors() {
        // 独立的期望值依次为背景、正文、页码、跟读底色、强调色。
        let night: [UInt32] = [0x14202A, 0xF3E8D4, 0xD3CCBE, 0x33382F, 0xF2B65E]
        let cases: [(ReaderPaper, [UInt32], [UInt32])] = [
            (.terracotta, [0xF7F2E7, 0x2A2320, 0x4E433C, 0xF6E0D6, 0xA3301F], [0x221B18, 0xF5EADD, 0xDCCBBE, 0x4A2A22, 0xF59E89]),
            (.moss, [0xECF3EE, 0x1B2E27, 0x365248, 0xD6EBE2, 0x1F6B57], [0x17241F, 0xE4F2EA, 0xC3DACD, 0x24443A, 0x8FD6BE]),
            (.press, [0xF4F4F2, 0x17181A, 0x3B3D41, 0xE3E6EA, 0x1E2530], [0x1A1B1D, 0xF0F0EE, 0xD0D1D3, 0x383D45, 0xE4E7EC]),
            (.night, night, night),
            (.letterpress, [0xF6F1E7, 0x1E1916, 0x584D44, 0xEBE3D3, 0xA63120], [0x1B1613, 0xFAF0E2, 0xD6C0A8, 0x332A24, 0xF49B7A]),
            (.beeswaxRoom, [0xFBF3E4, 0x2F2115, 0x644729, 0xF0E1C6, 0x804D19], [0x14100C, 0xF7EAD3, 0xC9B090, 0x2C231B, 0xE8AE5E]),
            (.cyanotype, [0xF0F5FC, 0x112F5E, 0x3B5680, 0xDDE9FA, 0x16428A], [0x0F1A2E, 0xE8F1FF, 0xB6CCE8, 0x21365A, 0x97C4FF]),
            (.grapeGallery, [0xFAF4F7, 0x36182A, 0x66455A, 0xF0E1EB, 0x6E264E], [0x1D1321, 0xF8E8F4, 0xD6B8D0, 0x392640, 0xF0A9DC]),
            (.pineWorkshop, [0xEDF5EF, 0x193328, 0x3D5B4E, 0xDCECE0, 0x225D43], [0x0F1D18, 0xEBF4EE, 0xB2CEBF, 0x20392F, 0x7AD1A6]),
            (.terracottaSteps, [0xFAF9F5, 0x141413, 0x57524A, 0xEDE8DC, 0xA94528], [0x181715, 0xF5F2EA, 0xC8C1B5, 0x2F2C27, 0xEE9B7D]),
            (.mintGallery, [0xEEF8F3, 0x163026, 0x406053, 0xDFF1E8, 0x1B6B51], [0x111F1A, 0xE9F7F0, 0xB4D2C3, 0x243D33, 0x8EE0BE]),
            (.deepSpaceRadio, [0xF5EFFA, 0x2F1D45, 0x594370, 0xE6DAFA, 0x5E3484], [0x0B0914, 0xF3EEFF, 0xBEB3D8, 0x211B36, 0xC29BFF]),
            (.paperEdit, [0xF1F4EE, 0x1F2D2B, 0x41524F, 0xE3E2F1, 0x24675F], [0x172221, 0xE9F2EC, 0xC9D8D2, 0x33344D, 0x93D3C7]),
            (.distantPeaks, [0xFAF1EB, 0x2C1E1B, 0x57423C, 0xF6E1D6, 0x94452F], [0x1F1716, 0xF6E9E2, 0xDCC5BC, 0x472E26, 0xF2AC8E]),
            (.soundField, [0x1A0F14, 0xF7EADF, 0xD8C2BC, 0x4A1E2A, 0xF0C987], [0x1A0F14, 0xF7EADF, 0xD8C2BC, 0x4A1E2A, 0xF0C987]),
            (.swissGrid, [0xF3F8FB, 0x132433, 0x39506A, 0xFFF2C2, 0x0B5A8C], [0x0F1B26, 0xE8F3FA, 0xC1D5E4, 0x2E3A1E, 0x8CCBF2]),
            (.parisLove, [0xFBF3E9, 0x2F2430, 0x594853, 0xFBDCD4, 0xB0322E], [0x231A22, 0xFBEFE6, 0xE1CDD3, 0x50292A, 0xFF9C8F]),
            (.leftBankCafe, [0xFBF4E3, 0x3A2A1A, 0x5E4A35, 0xF6E2BF, 0x8A4B12], [0x241C14, 0xFAEEDB, 0xDFCCB2, 0x4A361E, 0xF2B872]),
            (.seineNight, [0x0E1433, 0xFFF3E4, 0xD6D2EE, 0x3E3360, 0xFFB86B], [0x0E1433, 0xFFF3E4, 0xD6D2EE, 0x3E3360, 0xFFB86B]),
            (.provenceHoliday, [0xF2F6F8, 0x17263D, 0x3A4C66, 0xDCE6F7, 0x1F3F7A], [0x121C2A, 0xECF2F8, 0xC6D3E2, 0x26365A, 0x9DB9F0]),
            (.mangaShonen, [0xF1F2F0, 0x15181B, 0x3E4348, 0xFDEDE0, 0xB34700], [0x16181A, 0xF1F3F2, 0xCCD1D4, 0x4A2A14, 0xFF9447]),
            (.mangaShojo, [0xF8F4FF, 0x261A38, 0x52436A, 0xD8F5EC, 0x6E35B8], [0x1B1526, 0xF4EEFF, 0xD8CCEE, 0x2A3F3A, 0xCDA8FF]),
            (.mangaNoir, [0x0B0D12, 0xE9F6F7, 0xBFD3D6, 0x102C2E, 0x3EF0DC], [0x0B0D12, 0xE9F6F7, 0xBFD3D6, 0x102C2E, 0x3EF0DC]),
            (.mangaPop, [0xEAF6E6, 0x17241A, 0x3A4D3E, 0xFFE9E3, 0xC2331F], [0x141C16, 0xECF7EC, 0xC8DCC9, 0x4A2219, 0xFF8A75])
        ]
        XCTAssertEqual(cases.count, ReaderPaper.allCases.count, "纸色用例不能因 zip / 手抄列表截断而遗漏")
        XCTAssertEqual(cases.map { $0.0 }, ReaderPaper.allCases)
        let fixedDark: Set<ReaderPaper> = [.night, .soundField, .seineNight, .mangaNoir]
        for (paper, day, night) in cases {
            for dark in [false, true] {
                for alwaysLight in [false, true] {
                    let expected = dark && !alwaysLight ? night : day
                    let palette = paper.resolve(darkAppearance: dark, alwaysLight: alwaysLight)
                    XCTAssertEqual([palette.background, palette.foreground, palette.secondary, palette.highlight, palette.accent],
                                   expected, paper.rawValue)
                    let isDark = fixedDark.contains(paper) || (dark && !alwaysLight)
                    XCTAssertEqual(palette.isDark, isDark, paper.rawValue)
                    let bridge = mapped(.init(paper: paper.rawValue), dark: dark, alwaysLight: alwaysLight)
                    XCTAssertEqual(bridge.backgroundColor?.rawValue, Int(expected[0]))
                    XCTAssertEqual(bridge.textColor?.rawValue, Int(expected[1]))
                    XCTAssertEqual(bridge.theme, isDark ? .dark : .light)
                    let fixed = mapped(.init(paper: paper.rawValue), dark: dark, alwaysLight: alwaysLight, fixed: true)
                    XCTAssertEqual(fixed.backgroundColor?.rawValue, Int(expected[0]))
                    XCTAssertNil(fixed.textColor)
                }
            }
        }
        let legacy: [String: ReaderPaper] = [
            "paper": .terracotta, "ancient": .terracotta, "white": .terracotta,
            "mist": .moss, "sky": .moss, "eink": .press, "blue": .night, "night": .night
        ]
        for (raw, paper) in legacy {
            XCTAssertEqual(ReaderPreferences(paper: raw).kind, paper, raw)
        }
    }

    func testFontSizeAndNativeLineBoxBecomeReadiumRatios() throws {
        XCTAssertEqual(ReadiumPreferencesBridge.fontScale(16), 1, accuracy: 0.000001)
        XCTAssertEqual(try XCTUnwrap(mapped().fontSize), 1.1875, accuracy: 0.000001)
        XCTAssertEqual(try XCTUnwrap(mapped().lineHeight), 34.0 / 19.0, accuracy: 0.000001)
        let larger = mapped(.init(fontSize: 34, lineSpacing: 28), fontLineHeight: 41)
        XCTAssertEqual(try XCTUnwrap(larger.fontSize), 2.125, accuracy: 0.000001)
        XCTAssertEqual(try XCTUnwrap(larger.lineHeight), 69.0 / 34.0, accuracy: 0.000001)
        XCTAssertEqual(ReadiumPreferencesBridge.lineHeight(fontSize: 19, lineSpacing: 0, fontLineHeight: 10), 1)
    }

    func testParagraphMarginIndentAlignmentAndLetterSpacingUnits() throws {
        let prefs = ReaderPreferences(fontSize: 20, paragraphSpacing: 30, margin: 48,
                                      indent: false, justified: false, letterSpacing: 2)
        let result = mapped(prefs)
        XCTAssertEqual(result.pageMargins, 2)
        XCTAssertEqual(result.paragraphSpacing, 1.5)
        XCTAssertEqual(result.paragraphIndent, 0)
        XCTAssertEqual(result.textAlign, .start)
        XCTAssertEqual(try XCTUnwrap(result.letterSpacing), 0.2, accuracy: 0.000001)
        XCTAssertEqual(result.publisherStyles, false)
        XCTAssertEqual(result.fontFamily?.rawValue, "-apple-system")
        XCTAssertEqual(mapped().paragraphIndent, 2)
        XCTAssertEqual(mapped().textAlign, .justify)
        // Toolkit 3.11.1 不支持负 letterSpacing；不改 AppStorage 中的原负值。
        XCTAssertEqual(mapped(.init(letterSpacing: -1)).letterSpacing, 0)
    }

    func testScrollingAndTwoColumnsRespectWidthModePaperAndSwitch() {
        XCTAssertEqual(mapped(width: 650).columnCount, .one)
        XCTAssertEqual(mapped(width: 651).columnCount, .two)
        XCTAssertEqual(mapped(doublePage: false, width: 1024).columnCount, .one)
        XCTAssertEqual(mapped(.init(paper: "eink"), width: 1024).columnCount, .one)
        let scrolling = mapped(.init(scrolling: true), width: 1024)
        XCTAssertEqual(scrolling.scroll, true)
        XCTAssertEqual(scrolling.columnCount, .one)
        XCTAssertEqual(mapped(width: 1024).scroll, false)
    }

    func testFixedLayoutOnlyReceivesCanvasAndSpread() {
        let result = mapped(width: 1024, fixed: true)
        XCTAssertEqual(result.spread, .always)
        XCTAssertNotNil(result.backgroundColor)
        XCTAssertNil(result.fontSize)
        XCTAssertNil(result.fontFamily)
        XCTAssertNil(result.lineHeight)
        XCTAssertNil(result.pageMargins)
        XCTAssertNil(result.paragraphIndent)
        XCTAssertNil(result.paragraphSpacing)
        XCTAssertNil(result.letterSpacing)
        XCTAssertNil(result.publisherStyles)
        XCTAssertNil(result.scroll)
        XCTAssertNil(result.columnCount)
        XCTAssertNil(result.textColor)
        XCTAssertNil(result.theme)
        XCTAssertEqual(mapped(width: 390, fixed: true).spread, .never)
        XCTAssertEqual(mapped(.init(scrolling: true), width: 1024, fixed: true).spread, .never)
    }

    func testRouterUsesComicThenDecodablePDFThenEPUBThenNative() {
        var book = Book(title: "路由", author: "测试", format: "ePuB", chapters: [.init(title: "正文", text: "测试。")])
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        book.fields["pdf"] = .string("a")
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        book.fields["pdf"] = .number(1)
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
        book.fields["pdf"] = .string(Data("%PDF".utf8).base64EncodedString())
        XCTAssertEqual(ReaderRouter.destination(for: book), .native)
        book.fields["comic"] = .bool(true)
        XCTAssertEqual(ReaderRouter.destination(for: book), .comic)
        book.fields["pdf"] = nil
        XCTAssertEqual(ReaderRouter.destination(for: book), .comic)
        book.fields["format"] = .string("TXT")
        XCTAssertEqual(ReaderRouter.destination(for: book), .comic)
    }

    func testRouterDoesNotGuessFromDocumentsResourcesOrComicFormat() {
        var book = Book(title: "原生", author: "测试", format: "TXT", chapters: [
            .init(title: "正文", text: "测试。", extras: ["document": .object(["html": .string("<p>测试</p>")])])
        ], extras: ["resources": .object(["r0": .string("image")])])
        for format in ["TXT", "MOBI", "PDF", "Markdown", "HTML", "DOCX", "CBZ", ""] {
            book.fields["format"] = .string(format)
            // 只有 comic 标记与可解码的 PDF 原件决定特殊阅读器；格式名（含 CBZ、PDF）不参与猜测。
            XCTAssertEqual(ReaderRouter.destination(for: book), .epub, format)
        }
        book.fields["format"] = nil
        XCTAssertEqual(ReaderRouter.destination(for: book), .epub)
    }

    func testOriginalMapPrefersNormalizedPathAndOnlyUsesUniqueTitleFallback() {
        let book = Book(title: "映射", author: "测试", format: "EPUB", chapters: [
            .init(title: "同名", text: "一。", extras: ["document": .object(["path": .string("OPS/目录/./c1.xhtml")])]),
            .init(title: "唯一", text: "二。"),
            .init(title: "同名", text: "三。"),
            .init(title: "缺失", text: "四。")
        ])
        let hrefs = ["OPS/extra.xhtml", "OPS/%E7%9B%AE%E5%BD%95/c1.xhtml", "OPS/c2.xhtml", "OPS/c3.xhtml"]
        let map = PublicationMap(book: book, readingOrder: hrefs,
                                 titles: [hrefs[0]: "同名", hrefs[1]: "同名", hrefs[2]: "唯一", hrefs[3]: "同名"], revision: "test")
        XCTAssertEqual(map.href(for: 0), hrefs[1])
        XCTAssertEqual(map.href(for: 1), hrefs[2])
        XCTAssertNil(map.href(for: 2))
        XCTAssertNil(map.href(for: 3))
        XCTAssertEqual(map.chapter(for: "OPS/目录/c1.xhtml#fragment"), 0)
        XCTAssertNil(PublicationMap.normalized("../outside.xhtml"))
    }

    func testApproximateProgressUsesSentenceRatioAndClampsBoundaries() {
        XCTAssertEqual(EPUBApproximateProgress.progression(position: 25, sentenceCount: 100), 0.25)
        XCTAssertEqual(EPUBApproximateProgress.position(progression: 0.25, sentenceCount: 100), 25)
        XCTAssertEqual(EPUBApproximateProgress.position(progression: 1, sentenceCount: 100), 99)
        XCTAssertEqual(EPUBApproximateProgress.position(progression: -1, sentenceCount: 100), 0)
        XCTAssertEqual(EPUBApproximateProgress.position(progression: .nan, sentenceCount: 100), 0)
        XCTAssertEqual(EPUBApproximateProgress.position(progression: .infinity, sentenceCount: 0), 0)
        XCTAssertEqual(EPUBApproximateProgress.progression(position: 10, sentenceCount: 0), 0)
    }

    func testMissingFontFileFallsBackWithoutChangingTheFontKey() {
        let missing = CustomFont(file: UUID().uuidString + ".ttf", postScript: "MissingFace", name: "缺失字体")
        let files = ReadiumFontProvider.files(custom: [missing])
        XCTAssertFalse(files.contains { $0.key == "custom:MissingFace" })
        XCTAssertEqual(ReadiumFontProvider.family(for: "custom:MissingFace", files: files), ReadiumFontProvider.system)
        XCTAssertEqual(ReadiumFontProvider.family(for: "kai", files: []), ReadiumFontProvider.system)
        XCTAssertEqual(ReadiumFontProvider.family(for: "system", files: files), ReadiumFontProvider.system)
    }

    func testCollectionFontFaceFragmentSurvivesWebViewServingURLRewrite() throws {
        let file = ReadiumFontProvider.FontFile(key: "custom:FaceOne", url: URL(fileURLWithPath: "/tmp/test.ttc"), postScript: "FaceOne")
        let declaration = try XCTUnwrap(ReadiumFontProvider.declarations(files: [file]).first)
        let served = try XCTUnwrap(AnyURL(string: "readium://assets/fonts/test.ttc")?.absoluteURL)
        // Toolkit 4.0 起 inject 改用 servedFiles 字典
        let source = try XCTUnwrap(FileURL(url: URL(fileURLWithPath: "/tmp/test.ttc")))
        let html = try declaration.inject(in: "<html><head></head><body>字体</body></html>", servedFiles: [source: served])
        XCTAssertTrue(html.contains("test.ttc#FaceOne"))
        XCTAssertTrue(html.contains("FaceOne"))
        XCTAssertFalse(html.contains("file:///tmp"))
    }

    @MainActor func testCancelledSessionCanRetryAndRepeatedOpenReusesPublicationAndPin() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("readium-session-" + UUID().uuidString)
        let disk = try LibraryDisk(owner: "session", base: base)
        let store = PublicationStore(disk: disk, cacheBase: base.appendingPathComponent("cache"))
        let session = ReadiumReaderSession()
        defer { session.close(); try? FileManager.default.removeItem(at: base) }
        let book = Book(title: "会话", format: "EPUB", chapters: [.init(title: "正文", text: "一。二。三。")])
        let cancelled = Task { @MainActor in
            await session.open(book: book, store: store, progress: .init(), counts: [3])
        }
        cancelled.cancel()
        await cancelled.value
        XCTAssertNil(session.publication)
        XCTAssertNotNil(session.error)
        XCTAssertFalse(session.loading)
        await session.open(book: book, store: store, progress: .init(chapter: 0, position: 1), counts: [3])
        let first = try XCTUnwrap(session.publication)
        XCTAssertNil(session.error)
        await session.open(book: book, store: store, progress: .init(), counts: [3])
        XCTAssertTrue(session.publication === first)
        let root = await store.cacheRoot
        let pins = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(".Sessions"), includingPropertiesForKeys: nil)
        XCTAssertEqual(pins.count, 1)
        session.close()
        XCTAssertNil(session.publication)
        XCTAssertNil(session.map)
    }
}

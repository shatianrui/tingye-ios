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
        let night: [UInt32] = [0x1C2936, 0xF4E9D6, 0xC0C5C9, 0x3A4450, 0xECC681]
        let cases: [(ReaderPaper, [UInt32], [UInt32])] = [
            (.terracotta, [0xFBF8F0, 0x27231E, 0x645B4F, 0xEFE2D8, 0x813B30], [0x2E211C, 0xF6E7D6, 0xC7A795, 0x503329, 0xF3AA8E]),
            (.moss, [0xF3F5E9, 0x23362C, 0x4F6555, 0xDBE7D7, 0x345A45], [0x243128, 0xE7F2E6, 0xB5C9B8, 0x374E3E, 0xABD5B2]),
            (.press, [0xFFFEF8, 0x20201F, 0x56544E, 0xEAE8DE, 0x2B2925], [0x262521, 0xF1EEE6, 0xBBB8AD, 0x454236, 0xE7DDC2]),
            (.night, night, night),
            (.letterpress, [0xF6F1E7, 0x1E1916, 0x584D44, 0xEBE3D3, 0xA63120], [0x1B1613, 0xFAF0E2, 0xD6C0A8, 0x332A24, 0xF49B7A]),
            (.beeswaxRoom, [0xFBF3E4, 0x2F2115, 0x644729, 0xF0E1C6, 0x804D19], [0x14100C, 0xF7EAD3, 0xC9B090, 0x2C231B, 0xE8AE5E]),
            (.cyanotype, [0xF0F5FC, 0x112F5E, 0x3B5680, 0xDDE9FA, 0x16428A], [0x0F1A2E, 0xE8F1FF, 0xB6CCE8, 0x21365A, 0x97C4FF]),
            (.grapeGallery, [0xFAF4F7, 0x36182A, 0x66455A, 0xF0E1EB, 0x6E264E], [0x1D1321, 0xF8E8F4, 0xD6B8D0, 0x392640, 0xF0A9DC]),
            (.pineWorkshop, [0xEDF5EF, 0x193328, 0x3D5B4E, 0xDCECE0, 0x225D43], [0x0F1D18, 0xEBF4EE, 0xB2CEBF, 0x20392F, 0x7AD1A6]),
            (.terracottaSteps, [0xFAF9F5, 0x141413, 0x57524A, 0xEDE8DC, 0xA94528], [0x181715, 0xF5F2EA, 0xC8C1B5, 0x2F2C27, 0xEE9B7D]),
            (.mintGallery, [0xEEF8F3, 0x163026, 0x406053, 0xDFF1E8, 0x1B6B51], [0x111F1A, 0xE9F7F0, 0xB4D2C3, 0x243D33, 0x8EE0BE]),
            (.deepSpaceRadio, [0xF5EFFA, 0x2F1D45, 0x594370, 0xE6DAFA, 0x5E3484], [0x0B0914, 0xF3EEFF, 0xBEB3D8, 0x211B36, 0xC29BFF]),
            (.paperEdit, [0xF6EEE0, 0x2E1F26, 0x5D4A52, 0xF2DFD8, 0x701F30], [0x211722, 0xF3E6DC, 0xD8C2C9, 0x473039, 0xEFA3B2]),
            (.distantPeaks, [0xFAF4E6, 0x262117, 0x575040, 0xF0E5C0, 0x7A5510], [0x1C1815, 0xF2ECDC, 0xD8CFB8, 0x3C3524, 0xE8C96F]),
            (.soundField, [0x131022, 0xF5EDDF, 0xCFC3AC, 0x332A48, 0xEFC96E], [0x131022, 0xF5EDDF, 0xCFC3AC, 0x332A48, 0xEFC96E]),
            (.swissGrid, [0xF5F8FC, 0x1A2434, 0x42526A, 0xDFE9F8, 0x1D4FA3], [0x111827, 0xEAF1FA, 0xC4D0E2, 0x1F2C4E, 0xA9C6F2]),
            (.parisLove, [0xFFF0EA, 0x4A2740, 0x6E4459, 0xFFD6E0, 0xA12C55], [0x2C1A2C, 0xFFF0E8, 0xF0CBD8, 0x57304B, 0xFF9EB9]),
            (.leftBankCafe, [0xF5F0DB, 0x33443C, 0x4C6050, 0xDFE9B4, 0x2F6B4A], [0x1C2A25, 0xF6F0D9, 0xCDDDBF, 0x2F4A38, 0x93D6AC]),
            (.seineNight, [0x151A3E, 0xFFF0D1, 0xD8C9ED, 0x524578, 0xFFCB5C], [0x151A3E, 0xFFF0D1, 0xD8C9ED, 0x524578, 0xFFCB5C]),
            (.provenceHoliday, [0xF6EFDD, 0x483253, 0x654C6F, 0xE6D0F5, 0x7442A8], [0x261B33, 0xFBF0E3, 0xE0CDE8, 0x523866, 0xC9A0F0]),
            (.mangaShonen, [0xFFF8EA, 0x1A1512, 0x4A423A, 0xFCE9E4, 0xC42517], [0x1A1512, 0xFFF3E0, 0xE8D5BC, 0x4A1F1A, 0xFF6B52]),
            (.mangaShojo, [0xFFF5F9, 0x2B1622, 0x5C3A4A, 0xFDE3EE, 0xC22556], [0x1E1419, 0xFFEFF5, 0xE8C3D2, 0x472033, 0xFF8FBB]),
            (.mangaNoir, [0x0F0F16, 0xF2F0E9, 0xC9C6BC, 0x2E2A18, 0xFFC93C], [0x0F0F16, 0xF2F0E9, 0xC9C6BC, 0x2E2A18, 0xFFC93C]),
            (.mangaPop, [0xFFDF4E, 0x141414, 0x3D3D3D, 0xD9EAFC, 0x0F53A8], [0x191919, 0xFFF3C4, 0xE8DCA8, 0x12315A, 0x74C0FC])
        ]
        XCTAssertEqual(cases.count, ReaderPaper.allCases.count, "纸色用例不能因 zip / 手抄列表截断而遗漏")
        XCTAssertEqual(cases.map { $0.0 }, ReaderPaper.allCases)
        for (paper, day, night) in cases {
            for dark in [false, true] {
                for alwaysLight in [false, true] {
                    let expected = dark && !alwaysLight ? night : day
                    let palette = paper.resolve(darkAppearance: dark, alwaysLight: alwaysLight)
                    XCTAssertEqual([palette.background, palette.foreground, palette.secondary, palette.highlight, palette.accent],
                                   expected, paper.rawValue)
                    let isDark = paper == .night || (dark && !alwaysLight)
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
            XCTAssertEqual(ReaderRouter.destination(for: book), .native, format)
        }
        book.fields["format"] = nil
        XCTAssertEqual(ReaderRouter.destination(for: book), .native)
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

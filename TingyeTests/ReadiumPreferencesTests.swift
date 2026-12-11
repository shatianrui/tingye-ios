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
            (.letterpress, [0xF6F0E4, 0x2C231E, 0x64564C, 0xEADBC4, 0x9A3829], [0x231B17, 0xFFF1DE, 0xDBBF9F, 0x402E24, 0xF3A077]),
            (.beeswaxRoom, [0xFBF2E1, 0x392A1B, 0x76512F, 0xEFDBBA, 0x81501C], [0x261E18, 0xF8E8C8, 0xD1B690, 0x493529, 0xF2BF78]),
            (.cyanotype, [0xEAF2FF, 0x17376A, 0x465F86, 0xCDDEF8, 0x2353A1], [0x142039, 0xE1EEFF, 0xB6CAE7, 0x243D63, 0xA0C8FF]),
            (.grapeGallery, [0xFBF2F8, 0x402235, 0x6B4B62, 0xE8CEE2, 0x743358], [0x261A2B, 0xF7E5F5, 0xD4B5D2, 0x4A3451, 0xF0AFE0]),
            (.pineWorkshop, [0xE9F4EB, 0x1E372D, 0x456257, 0xCEE5D5, 0x286047], [0x162924, 0xE1F2E8, 0xB1C9BB, 0x284B40, 0x9AE3B7]),
            (.terracottaSteps, [0xFFF0DB, 0x542B24, 0x795048, 0xF5CCB2, 0x922C22], [0x2B1A19, 0xFDE8D4, 0xE5BCAF, 0x4D302A, 0xFFAA8E]),
            (.mintGallery, [0xF5FBF0, 0x233B2B, 0x4E6554, 0xE4F2D9, 0x385C32], [0x1D2A22, 0xE9F5E2, 0xB9D0B5, 0x334934, 0xBAE6A3]),
            (.deepSpaceRadio, [0xF4EDF9, 0x3B244E, 0x6A517E, 0xDFCEEC, 0x673C87], [0x1C162A, 0xF1E8FF, 0xC4B0DC, 0x3A2A50, 0xE6A8FF])
        ]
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
        let html = try declaration.inject(in: "<html><head></head><body>字体</body></html>") { _ in served }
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

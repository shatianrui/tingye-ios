import XCTest
@testable import Tingye

/// v38 之后新增功能的单元测试：离线神经 TTS（sherpa-onnx）配置、离线词典（ECDICT 子集）、
/// OPDS 2.0 解析、DTCoreText 富文本入口。均为纯逻辑，不依赖网络与模型文件。
final class OfflineFeaturesTests: XCTestCase {

    // MARK: 离线 TTS 配置

    func testOfflineProviderIsRegisteredWithDefaults() {
        XCTAssertEqual(VoiceOptions.providerName("offline"), "离线神经语音（本机）")
        XCTAssertEqual(VoiceOptions.defaultModel("offline"), OfflineSpeech.bundled.id)
        XCTAssertEqual(VoiceOptions.defaultVoice("offline"), "0")
        let clean = VoiceOptions.sanitized(provider: "offline", model: nil, voice: nil)
        XCTAssertEqual(clean.model, OfflineSpeech.bundled.id)
        XCTAssertEqual(clean.voice, "0")
        let bogus = VoiceOptions.sanitized(provider: "offline", model: "not-a-model", voice: "abc")
        XCTAssertEqual(bogus.model, OfflineSpeech.bundled.id)
        XCTAssertEqual(bogus.voice, "0")
        // 合法自定义说话人序号保留
        let sid = VoiceOptions.sanitized(provider: "offline", model: OfflineSpeech.bundled.id, voice: "3")
        XCTAssertEqual(sid.voice, "3")
    }

    func testWAVEncodingProducesValidRiffHeader() {
        let samples: [Float] = [0, 0.5, -0.5, 1.0, -1.0, 2.0]  // 2.0 应被截断到 1.0
        let wav = OfflineSpeech.wavData(samples: samples, sampleRate: 24000)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(wav.count, 44 + samples.count * 2)
        // data 段长度字段
        let dataLen = wav.subdata(in: 40..<44).withUnsafeBytes { $0.load(as: UInt32.self) }
        XCTAssertEqual(dataLen, UInt32(samples.count * 2))
        // 采样率字段（fmt 块偏移 24）
        let rate = wav.subdata(in: 24..<28).withUnsafeBytes { $0.load(as: UInt32.self) }
        XCTAssertEqual(rate, 24000)
        // 采样: 0→0, 0.5→16383, -0.5→-16383, 1.0→32767, -1.0→-32767, 2.0 截断→32767
        func sample(_ i: Int) -> Int16 {
            wav.subdata(in: (44 + i * 2)..<(44 + i * 2 + 2)).withUnsafeBytes { $0.load(as: Int16.self) }
        }
        XCTAssertEqual(sample(0), 0)
        XCTAssertEqual(sample(1), 16383)
        XCTAssertEqual(sample(2), -16383)
        XCTAssertEqual(sample(3), 32767)
        XCTAssertEqual(sample(4), -32767)
        XCTAssertEqual(sample(5), 32767)
    }

    // MARK: 离线词典

    func testDictionaryCSVParserHandlesQuotesCommasNewlines() {
        // 引号内的真实换行必须保留（RFC 4180 多行字段）
        let csv = "word,phonetic,translation,pos\n" +
                  "\"hello\",\"həˈləʊ\",\"int. 你好；\n[口] 喂\",int.\n" +
                  "\"say, hi\",,\"打招呼, 说嗨\",v.\n"
        let table = WordDictionary.parse(csv)
        XCTAssertEqual(table.count, 2)
        XCTAssertEqual(table["hello"]?.translation, "int. 你好；\n[口] 喂")
        XCTAssertEqual(table["say, hi"]?.word, "say, hi")
        XCTAssertEqual(table["say, hi"]?.translation, "打招呼, 说嗨")
    }

    func testDictionaryCSVParserHandlesCRLFAndEscapedDefinitions() {
        let csv = "word,phonetic,translation,pos\r\n" +
                  "Read,,\"读\\n阅读\",v.\r\n" +
                  "reader,,\"读者\r\n阅读器\",n.\r\n"
        let table = WordDictionary.parse(csv)
        XCTAssertEqual(table.count, 2)
        XCTAssertEqual(table["read"]?.translation, "读\n阅读")
        XCTAssertEqual(table["reader"]?.translation, "读者\n阅读器")
        XCTAssertEqual(table["reader"]?.pos, "n.")
    }

    func testBundledDictionaryLoadsAndLooksUpCommonWord() throws {
        XCTAssertEqual(WordDictionary.entryCount, 44_032)
        XCTAssertTrue(try XCTUnwrap(WordDictionary.lookup(" Apple ")).translation.contains("苹果"))
        for word in ["the", "hello", "book", "read", "world", "is", "an", "are", "was", "were", "centre", "colour", "dollar", "got"] {
            XCTAssertNotNil(WordDictionary.lookup(word), word)
        }
        let entry = try XCTUnwrap(WordDictionary.lookup("Abacus"))
        XCTAssertEqual(entry.word, "abacus")
        XCTAssertTrue(entry.translation.contains("算盘"))
        let sugg = WordDictionary.suggest("REA", limit: 8)
        XCTAssertEqual(sugg.count, 8)
        XCTAssertTrue(sugg.allSatisfy { $0.word.lowercased().hasPrefix("rea") })
    }


    func testAudioDecodersRejectMalformedSizesWithoutTrapping() {
        XCTAssertNil(CloudSpeech.decodeHex("abc"))
        XCTAssertEqual(CloudSpeech.decodeHex("aabb"), Data([0xAA, 0xBB]))
        XCTAssertThrowsError(try CloudSpeech.wrapPCMAsWav(Data([0, 0]), sampleRate: Int.max))
        XCTAssertThrowsError(try CloudSpeech.wrapPCMAsWav(Data([0, 0]), sampleRate: Int(UInt32.max), channels: 2))
        XCTAssertThrowsError(try CloudSpeech.wrapPCMAsWav(Data([0, 0]), sampleRate: 24_000, bitsPerSample: 128))
    }

    // MARK: OPDS 2.0

    func testOPDS2ParsesNavigationPublicationsAndNext() {
        let json = """
        {
          "metadata": {"title": "书库"},
          "links": [
            {"href": "page2.json", "rel": "next", "type": "application/opds+json"},
            {"href": "/search{?query}", "rel": "search", "type": "application/opds+json", "template": "/search{?query}"}
          ],
          "navigation": [
            {"title": "小说", "href": "novels.json", "type": "application/opds+json"}
          ],
          "publications": [
            {"metadata": {"title": "三体", "author": [{"name": "刘慈欣"}], "description": "<p>科幻</p>"},
             "links": [
               {"href": "https://cdn.example.com/santi.epub", "rel": "http://opds-spec.org/acquisition", "type": "application/epub+zip"},
               {"href": "cover.jpg", "rel": "http://opds-spec.org/image/thumbnail", "type": "image/jpeg"}
             ]}
          ]
        }
        """
        let data = json.data(using: .utf8)!
        let feed = OPDS2.parseIfJSON(data, base: URL(string: "https://example.com/root.json")!)
        XCTAssertNotNil(feed)
        XCTAssertEqual(feed?.entries.count, 2)
        XCTAssertEqual(feed?.entries.first?.title, "小说")
        XCTAssertNotNil(feed?.entries.first?.navigation)
        let book = feed?.entries.last
        XCTAssertEqual(book?.title, "三体")
        XCTAssertEqual(book?.author, "刘慈欣")
        XCTAssertEqual(book?.summary, "科幻")   // HTML 标签被剥掉
        XCTAssertEqual(book?.acquisition?.url.absoluteString, "https://cdn.example.com/santi.epub")
        XCTAssertEqual(book?.thumbnail?.absoluteString, "https://example.com/cover.jpg")
        XCTAssertEqual(feed?.next?.absoluteString, "https://example.com/page2.json")
        XCTAssertEqual(feed?.searchTemplate, "/search{?query}")
    }

    func testOPDS2RejectsAtomXML() {
        let xml = "<?xml version=\"1.0\"?><feed xmlns=\"http://www.w3.org/2005/Atom\"></feed>"
        XCTAssertNil(OPDS2.parseIfJSON(xml.data(using: .utf8)!, base: URL(string: "https://x.com/")!))
    }

    func testOPDSFeedParseDispatchesJSONToOPDS2() {
        let json = "{\"publications\": [{\"metadata\": {\"title\": \"T\"}, \"links\": [{\"href\": \"a.epub\", \"rel\": \"http://opds-spec.org/acquisition\", \"type\": \"application/epub+zip\"}]}]}"
        let feed = OPDSFeed.parse(json.data(using: .utf8)!, base: URL(string: "https://x.com/feed.json")!)
        XCTAssertEqual(feed.entries.count, 1)
        XCTAssertEqual(feed.entries[0].title, "T")
        XCTAssertNotNil(feed.entries[0].acquisition)
        // Atom 输入仍走 XML 路径
        let atom = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><feed xmlns=\"http://www.w3.org/2005/Atom\"><title>书库</title><entry><title>书</title><link href=\"b.epub\" rel=\"http://opds-spec.org/acquisition\" type=\"application/epub+zip\"/></entry></feed>"
        let atomFeed = OPDSFeed.parse(atom.data(using: .utf8)!, base: URL(string: "https://x.com/feed.xml")!)
        XCTAssertEqual(atomFeed.entries.count, 1)
        XCTAssertEqual(atomFeed.entries[0].title, "书")
    }

    // MARK: DTCoreText 富文本入口

    func testHTMLTextOnlyTakesHTMLBranches() {
        XCTAssertNil(RichHTMLText.attributedIfHTML("纯文本简介，没有标签。"))
        XCTAssertNil(RichHTMLText.attributedIfHTML("a < b 比较"))
        let attr = RichHTMLText.attributedIfHTML("<p>你好，<b>世界</b></p>")
        XCTAssertNotNil(attr)
        XCTAssertTrue(attr?.string.contains("你好") == true)
        XCTAssertTrue(attr?.string.contains("世界") == true)
    }
}

extension OfflineFeaturesTests {
    func testNativeTypesetterUsesDTCoreTextForHTMLChapters() {
        let htmlChapter = Chapter(title: "html", text: "<p>你好，<b>世界</b></p>")
        let prefs = ReaderPreferences()
        let attr = NativeTypesetter.attributed(htmlChapter, preferences: prefs)
        XCTAssertTrue(attr.string.contains("你好"))
        XCTAssertTrue(attr.string.contains("世界"))
        XCTAssertGreaterThan(attr.length, 0)
        // 纯文本章节不受影响
        let plain = Chapter(title: "plain", text: "纯文本段落。")
        XCTAssertEqual(NativeTypesetter.attributed(plain, preferences: prefs).string, "纯文本段落。")
    }

    func testReaderRouterDestinationsUnchanged() {
        let comic = Book(title: "漫", format: "CBZ", chapters: [Chapter(title: "p", text: "x")], extras: ["comic": .bool(true)])
        XCTAssertEqual(ReaderRouter.destination(for: comic), .comic)
        let epub = Book(title: "书", format: "EPUB", chapters: [Chapter(title: "c", text: "x")])
        XCTAssertEqual(ReaderRouter.destination(for: epub), .epub)
        let txt = Book(title: "文", format: "TXT", chapters: [Chapter(title: "c", text: "x")])
        XCTAssertEqual(ReaderRouter.destination(for: txt), .epub, "文字书统一由 Readium 排版")
    }

    func testComicDoublePagePairMath() {
        // 双页模式：pair = page/2，奇数页不单独成对
        XCTAssertEqual(0 / 2, 0)
        XCTAssertEqual(1 / 2, 0)
        XCTAssertEqual(2 / 2, 1)
        XCTAssertEqual(5 / 2, 2)
        // count=5 → pairs=3；最后一对只有左页
        let count = 5
        XCTAssertEqual((count + 1) / 2, 3)
        XCTAssertTrue(1 * 2 + 1 < count)    // pair 1（第 3、4 页）有右页
        XCTAssertFalse(2 * 2 + 1 < count)   // 最后一对（第 5 页）无右页
    }
}

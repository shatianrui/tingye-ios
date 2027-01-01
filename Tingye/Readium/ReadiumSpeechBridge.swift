import Foundation
import ReadiumShared
import ReadiumNavigator

/// Shared sentence contract for EPUB reader → audio and player → reader.
/// Audio continues to consume Book.text; only the visual location is translated.
@MainActor
enum ReadiumSpeechBridge {
    static func sentence(book: Book, chapter: Int, position: Int) -> LocatorTarget {
        LocatorTarget(chapter: chapter, position: position,
                      anchor: Locator.anchor(in: book.chapters.indices.contains(chapter) ? Sentence.split(book.chapters[chapter].text) : [], at: position))
    }
    static func start(visible original: JSONValue?, chapter: Int, position: Int, bridge: LocatorBridge) async throws -> ReadingProgress {
        var target = sentence(book: bridge.book, chapter: chapter, position: position)
        if let locator = StoredLocator.readium(original) {
            do {
                let result = try await bridge.reverse(locator, chapterHint: chapter)
                // Narration reads the local text snapshot. An exact DOM range is
                // only required for precise highlights, not for starting audio.
                if result.status != .unresolved {
                    target = sentence(book: bridge.book, chapter: result.target.chapter, position: result.target.position)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // The reader's last mapped text position is still usable.
                try Task.checkCancellation()
            }
        }
        try Task.checkCancellation()
        return ReadingProgress(chapter: target.chapter, position: target.position, anchor: target.anchor)
    }
    static func playback(chapter: Int, position: Int, bridge: LocatorBridge, mode: String) async throws -> (LocatorResult, ReadiumShared.Locator, Decoration?) {
        let result = try await bridge.resolve(sentence(book: bridge.book, chapter: chapter, position: position))
        guard let location = try await bridge.displayLocator(result.locator, mode: mode) else {
            throw ReaderError.message("朗读位置无法映射到 EPUB。")
        }
        let exact = result.precise ? try await bridge.displayLocator(result.locator, mode: mode, requireRange: true) : nil
        // 跟读高亮提示色随界面主题变化（漫画主题在原生阅读器里另加主题色下划线）。
        let decoration = exact.map { Decoration(id: "speech-current", locator: $0, style: .highlight(tint: Theme.speechHighlight)) }
        return (result, location, decoration)
    }
    /// Locator for the character currently being followed, so the visible page can move
    /// before the sentence ends.
    static func pageLocator(chapter: Int, offset: Int, bridge: LocatorBridge, mode: String) async throws -> (original: JSONValue?, display: ReadiumShared.Locator)? {
        guard bridge.book.chapters.indices.contains(chapter) else { return nil }
        let text = bridge.book.chapters[chapter].text as NSString
        guard offset >= 0, text.length > 0 else { return nil }
        // 朗读光标可停在句尾（章末即全文长度）；夹到最后一个字，否则会退回章首定位器。
        let offset = min(offset, text.length - 1)
        let rest = text.substring(from: offset)
        let length = rest.first.map { (String($0) as NSString).length } ?? 1
        let sentences = Sentence.split(bridge.book.chapters[chapter].text)
        let target = LocatorTarget(chapter: chapter, position: Sentence.index(at: offset, in: sentences),
                                   textRange: NSRange(location: offset, length: max(1, length)))
        let result = try await bridge.resolve(target)
        if let exact = try await bridge.displayLocator(result.locator, mode: mode, requireRange: true) {
            return (result.locator, exact)
        }
        // 无精确 DOM 范围时按正文字符偏移估算页内比例；绝不能用 resolve 的
        // progression 0 回退（章节首页），否则跟读翻页会先跳到章首再跳回当前页。
        if !result.precise, let approximate = try await bridge.approximateDisplayLocator(chapter: chapter, offset: offset, fallback: result.locator) {
            return (result.locator, approximate)
        }
        guard let display = try await bridge.displayLocator(result.locator, mode: mode) else { return nil }
        return (result.locator, display)
    }
}

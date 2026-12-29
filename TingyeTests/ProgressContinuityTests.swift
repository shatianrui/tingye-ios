import XCTest
@testable import Tingye

/// 阅读/听书进度连续性：显示与恢复取新者；听书回调仍保持独立轻量。
final class ProgressContinuityTests: XCTestCase {
    private func entry(_ progress: ReadingProgress, listening: ReadingProgress?) -> ShelfEntry {
        var e = ShelfEntry(book: Book(title: "t", format: "TXT", chapters: [
            Chapter(title: "一", text: "甲。乙。丙。"), Chapter(title: "二", text: "丁。戊。己。"),
        ]), progress: progress)
        e.listeningProgress = listening
        return e
    }

    func testDisplayProgressPrefersNewerListening() {
        let visual = ReadingProgress(chapter: 0, position: 1, updatedAt: 100)
        let heard = ReadingProgress(chapter: 1, position: 2, updatedAt: 200)
        let e = entry(visual, listening: heard)
        XCTAssertEqual(e.displayProgress, heard)
    }

    func testDisplayProgressKeepsNewerVisual() {
        let visual = ReadingProgress(chapter: 1, position: 0, updatedAt: 300)
        let heard = ReadingProgress(chapter: 0, position: 1, updatedAt: 200)
        XCTAssertEqual(entry(visual, listening: heard).displayProgress, visual)
        XCTAssertEqual(entry(visual, listening: nil).displayProgress, visual)
    }

    func testPercentFollowsListeningForStartedBook() {
        let visual = ReadingProgress(chapter: 0, position: 0, updatedAt: 100)
        let heard = ReadingProgress(chapter: 1, position: 2, updatedAt: 200)
        let e = entry(visual, listening: heard)
        XCTAssertTrue(e.started)
        XCTAssertEqual(e.readFraction, ReaderProgress(chapter: 1, count: 2, position: 2, counts: [3, 3]).whole)
    }

    @MainActor
    func testListeningAheadSurvivesReloadAndBecomesVisualOnOpen() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tests.continuity." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: base); defaults.removePersistentDomain(forName: suite) }
        let disk = try LibraryDisk(owner: "continuity-test", base: base)
        let model = AppModel(disk: disk, progressSync: ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false }))
        do {
            let book = Book(id: "continuity", title: "continuity", format: "TXT", chapters: [
                Chapter(title: "第一章", text: "甲。乙。丙。"), Chapter(title: "第二章", text: "丁。戊。己。"),
            ])
            try await model.add(book)
            model.saveProgress(book.id, chapter: 0, position: 0)
            model.saveListeningProgress(book.id, chapter: 1, position: 2)
            let row = try XCTUnwrap(model.entries.first)
            XCTAssertEqual(row.displayProgress.chapter, 1)
            XCTAssertEqual(row.displayProgress.position, 2)
            // 回调不写跨设备阅读位置（独立性保留）
            XCTAssertEqual(row.progress.chapter, 0)
            model.flushPendingSaves()
            let saved = try XCTUnwrap(disk.catalog().first)
            XCTAssertEqual(saved.displayProgress.chapter, 1)
        } catch { _ = try? await model.beginLibraryRestore(); throw error }
        _ = try await model.beginLibraryRestore()
    }
}

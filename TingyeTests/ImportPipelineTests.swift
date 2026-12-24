import XCTest
@testable import Tingye

@MainActor
final class ImportPipelineTests: XCTestCase {
    func testSingleSelectionImportsTXTAndPersistsBook() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = try LibraryDisk(owner: "import-test", base: root)
        let suite = "ImportPipelineTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ProgressSync.enabledKey)
        let sync = ProgressSync(store: MemoryKeyValueStore(), defaults: defaults, account: { false })
        let model = AppModel(disk: disk, progressSync: sync)

        let url = root.appendingPathComponent("听页导入回归.txt")
        let sample = "从系统文件选择器导入成功。第二句。"
        try Data(sample.utf8).write(to: url, options: .atomic)

        model.requestFileImport()
        model.presentRequestedFileImport()
        XCTAssertFalse(try XCTUnwrap(model.fileImportPicker).multiple)
        // 模型管理安全作用域和协调副本，测试只提交原始 URL 并保留文件直到导入结束。
        model.completeFileImportSelection([url])
        XCTAssertNil(model.fileImportPicker)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        while model.busy && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertFalse(model.busy, "单选导入应在限时内完成")
        XCTAssertNil(model.message)
        XCTAssertEqual(model.notice?.importResults, true, "完成导入后应提供逐项结果入口")
        let report = try XCTUnwrap(model.importReport)
        XCTAssertTrue(report.finished)
        XCTAssertEqual(report.items.map(\.name), [url.lastPathComponent])
        let item = try XCTUnwrap(report.items.first)
        guard case .imported(let bookID) = item.state else {
            return XCTFail("\(item.name) 应已加入书库，实际状态为 \(item.state)")
        }

        let title = url.deletingPathExtension().lastPathComponent
        XCTAssertEqual(model.entries.first(where: { $0.id == bookID })?.title, title)
        XCTAssertEqual(try disk.catalog().first(where: { $0.id == bookID })?.title, title)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try disk.file(bookID).path))
        let saved = try disk.read(bookID)
        XCTAssertEqual(saved.title, title)
        XCTAssertEqual(saved.chapters.map(\.text).joined(separator: "\n"), sample)
    }
}

// MARK: - TY-25/26/28 收尾回归：云语音重试策略、坏缓存淘汰顺序、调速发布

extension ImportPipelineTests {
    /// 模拟 503→成功与 401：前者有限重试后恢复，后者不重试；计费不确定的网关错误不盲目重试。
    @MainActor func testCloudSpeechSynthesisRetryRecovers503ButNot401() async throws {
        let ok = CloudSpeech.Result(audio: Data([0x52, 0x49, 0x46, 0x46]), words: [])
        var calls503 = 0
        let recovered = try await CloudSpeech.withSynthesisRetry {
            calls503 += 1
            if calls503 == 1 { throw CloudSpeech.failure(503) }
            return ok
        }
        XCTAssertEqual(calls503, 2)
        XCTAssertEqual(recovered.audio, ok.audio)

        var calls401 = 0
        do {
            _ = try await CloudSpeech.withSynthesisRetry {
                calls401 += 1
                throw CloudSpeech.failure(401)
            }
            XCTFail("401 不应重试，应直接抛出")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 401)
        }
        XCTAssertEqual(calls401, 1)

        // 无 Retry-After 的 502：无法判断是否已计费，不重试。
        var calls502 = 0
        do {
            _ = try await CloudSpeech.withSynthesisRetry {
                calls502 += 1
                throw CloudSpeech.failure(502)
            }
            XCTFail("无重试指示的 502 不应重试")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 502)
        }
        XCTAssertEqual(calls502, 1)

        // 限流最多重试两次，随后抛出保留状态码的错误。
        var calls429 = 0
        do {
            _ = try await CloudSpeech.withSynthesisRetry {
                calls429 += 1
                throw APIError(status: 429, code: "TTS_RATE_LIMIT", retryAfter: 0.05, message: "请求过快")
            }
            XCTFail("持续限流应在有限重试后抛出")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 429)
        }
        XCTAssertEqual(calls429, 3)

        XCTAssertEqual(CloudSpeech.failure(503).status, 503)
        XCTAssertEqual(CloudSpeech.failure(401).status, 401)
        XCTAssertGreaterThanOrEqual(CloudSpeech.failure(429).retryAfter, 2)
    }

    /// 坏缓存淘汰与写入在同一串行队列按序执行：淘汰不会误删新写入，写入也不会复活已淘汰的坏条目。
    @MainActor func testCloudSpeechCacheEvictionOrdering() async throws {
        let key = "import-pipeline-evict-" + UUID().uuidString
        let neighbor = key + "-neighbor"
        let result = CloudSpeech.Result(audio: Data([0x52, 0x49, 0x46, 0x46, 0x01]), words: [.init(text: "甲", start: 0, end: 0.5)])
        defer {
            CloudSpeech.removeCachedResult(forKey: key)
            CloudSpeech.removeCachedResult(forKey: neighbor)
            _ = CloudSpeech.cachedResult(forKey: key) // 同步读排空队列，确保清理完成
        }
        CloudSpeech.enqueueCacheWrite(result, forKey: key)
        let stored = try XCTUnwrap(CloudSpeech.cachedResult(forKey: key))
        XCTAssertEqual(stored.audio, result.audio)
        XCTAssertEqual(stored.words.count, 1)

        // 先写后淘汰：重试读取不能再命中坏条目。
        CloudSpeech.removeCachedResult(forKey: key)
        XCTAssertNil(CloudSpeech.cachedResult(forKey: key))

        // 淘汰后再写：新结果不会被先前的淘汰误删。
        CloudSpeech.enqueueCacheWrite(result, forKey: key)
        XCTAssertNotNil(CloudSpeech.cachedResult(forKey: key))

        // 只淘汰坏条目本身，相邻键不受影响（不需要清整库缓存）。
        CloudSpeech.enqueueCacheWrite(result, forKey: neighbor)
        _ = CloudSpeech.cachedResult(forKey: neighbor)
        CloudSpeech.removeCachedResult(forKey: key)
        XCTAssertNil(CloudSpeech.cachedResult(forKey: key))
        XCTAssertNotNil(CloudSpeech.cachedResult(forKey: neighbor))
    }

    /// 倍率是可观察状态：云调速立即更新发布值并钳制；暂停后跟读时钟必须停止。
    @MainActor func testSpeechPlayerRatePublishedAndClockStoppedOnPause() throws {
        let defaults = UserDefaults.standard
        let savedProvider = defaults.object(forKey: "voice.provider")
        let savedRate = defaults.object(forKey: "voice.rate")
        defaults.set("glm", forKey: "voice.provider")
        defaults.set(1.0, forKey: "voice.rate")
        defer {
            defaults.set(savedProvider, forKey: "voice.provider")
            defaults.set(savedRate, forKey: "voice.rate")
        }
        let player = SpeechPlayer()
        defer { player.stop() }
        XCTAssertEqual(player.rate, 1.0, accuracy: 0.001)
        player.changeRate(1.25)
        XCTAssertEqual(player.rate, 1.25, accuracy: 0.001, "云调速应立即更新发布的倍率")
        XCTAssertEqual(defaults.double(forKey: "voice.rate"), 1.25, accuracy: 0.001)
        player.changeRate(9)
        XCTAssertEqual(player.rate, 2.0, accuracy: 0.001)
        player.changeRate(0.1)
        XCTAssertEqual(player.rate, 0.5, accuracy: 0.001)
        player.pause()
        XCTAssertFalse(player.followClockActive, "暂停后应取消跟读时钟")
    }
}

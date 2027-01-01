import XCTest
import os

/// 使用 DEBUG 临时书库；不依赖现有阅读记录，不调用付费语音或 iCloud。
@MainActor
final class DesignFlowTests: XCTestCase {
    // nil 表示未在尝试首次启动。XCTest 可能从非主线程记录问题。
    private nonisolated let firstLaunchIssues = OSAllocatedUnfairLock<[String]?>(initialState: nil)

    override func setUpWithError() throws { continueAfterFailure = false }

    nonisolated override func record(_ issue: XCTIssue) {
        let description = issue.compactDescription
        if description.contains("Timed out while launching application via Xcode")
            || description.contains("does not have a process ID") {
            let deferred = firstLaunchIssues.withLock { issues in
                guard issues != nil else { return false }
                issues?.append(description)
                return true
            }
            if deferred { return }
        }
        super.record(issue)
    }

    private func launch(_ scene: String?, largeType: Bool = false, appearance: String = "light", original: Bool = false,
                        resumeOnLaunch: Bool = false, resumeEPUB: Bool = false, manualLock: Bool = false) -> XCUIApplication {
        var arguments = ["-ui-fixture", "-ui-reset-preferences", "-launch.resume", resumeOnLaunch ? "YES" : "NO", "-ui-reduce-motion", "-ui-appearance", appearance, "-privacy.appLock", manualLock ? "YES" : "NO", "-reader.original", original ? "YES" : "NO", "-reader.scrolling", "NO", "-shelf.kind", "books", "-voice.rate", "1.0", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if manualLock { arguments.append("-ui-lock-manual") }
        if resumeEPUB { arguments += ["-ui-resume-epub", UUID().uuidString] }
        if let scene { arguments += ["-uireview", scene] }
        if largeType { arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }

        func hasForegroundWindow(_ app: XCUIApplication) -> Bool {
            let deadline = Date().addingTimeInterval(8)
            repeat {
                if app.state == .runningForeground && app.windows.firstMatch.exists { return true }
                RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.05)))
            } while Date() < deadline
            return false
        }

        let app = XCUIApplication()
        app.launchArguments = arguments
        continueAfterFailure = true
        firstLaunchIssues.withLock { $0 = [] }
        // 同步启动单独执行，返回后再轮询窗口，避免进入 XCTest 的等待器。
        app.launch()
        let ready = firstLaunchIssues.withLock { $0?.isEmpty == true } && hasForegroundWindow(app)
        let deferredIssues = firstLaunchIssues.withLock { issues in
            defer { issues = nil }
            return issues ?? []
        }
        if ready && deferredIssues.isEmpty {
            continueAfterFailure = false
            return app
        }

        switch app.state {
        case .runningForeground, .runningBackground, .runningBackgroundSuspended:
            app.terminate()
        default:
            break
        }

        let retry = XCUIApplication()
        retry.launchArguments = arguments
        continueAfterFailure = false
        retry.launch()
        let firstIssue = deferredIssues.first.map { "。首次启动错误：\($0)" } ?? ""
        XCTAssertTrue(hasForegroundWindow(retry), "重试启动后 App 应在前台并提供可访问的窗口\(firstIssue)")
        return retry
    }

    private func screenshot(_ app: XCUIApplication, _ name: String, wholeScreen: Bool = false) {
        let attachment = XCTAttachment(screenshot: wholeScreen ? XCUIScreen.main.screenshot() : app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, viewport: CGRect? = nil,
                        requireCenter: Bool = false,
                        file: StaticString = #filePath, line: UInt = #line) {
        // 目标既可能在视口下方，也可能在上方（例如 8 套主题下方切回上方按钮或继续向下找「阅读排版」）。
        // 元素已存在时根据当前 frame 与视口中线的相对位置温和拖拽，避免快滑过头后永远滑不回来。
        let appFrame = app.frame
        let customViewport = viewport != nil
        let viewport = viewport ?? appFrame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let x = viewport.midX - appFrame.minX
        let top = viewport.minY - appFrame.minY
        let upper = origin.withOffset(CGVector(dx: x, dy: top + viewport.height * 0.25))
        let lower = origin.withOffset(CGVector(dx: x, dy: top + viewport.height * 0.75))

        func isReachable() -> Bool {
            guard element.exists && element.isHittable else { return false }
            return !requireCenter || viewport.insetBy(dx: 0, dy: 12).contains(
                CGPoint(x: element.frame.midX, y: element.frame.midY)
            )
        }

        var missingSteps = 0
        for _ in 0..<24 {
            if isReachable() { return }
            let shouldDragDown: Bool
            if element.exists && !element.frame.isEmpty {
                shouldDragDown = element.frame.midY < viewport.midY
            } else {
                missingSteps += 1
                shouldDragDown = missingSteps > 8
                if !customViewport {
                    if shouldDragDown { app.swipeDown() } else { app.swipeUp() }
                    continue
                }
            }
            let start = shouldDragDown ? upper : lower
            let end = shouldDragDown ? lower : upper
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.12)
        }
        if !waitForUICondition(timeout: 20, isReachable) {
            XCTFail("滚动后应能看到并点按目标：\(element.debugDescription)；界面：\(app.debugDescription)",
                    file: file, line: line)
        }
    }

    private func revealInScrollView(_ element: XCUIElement, in scrollView: XCUIElement, _ message: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        var swipes = 0
        waitForReadingCondition({
            if element.exists && element.isHittable { return true }
            guard swipes < 12, scrollView.exists, scrollView.isHittable else { return false }
            swipes += 1
            // 快速整屏轻扫要么没生效（弹层尚在呈现动画里）要么把目标扫过头（系统字体曾停在 y=-74）。
            // 改为慢速轻扫并留一拍等滚动停稳；元素已滚到可视区上方时往回扫。
            // 用按住再拖动的坐标手势：系统轻扫在 iOS 27 的表单里可能被底部工具栏层吞掉，内容纹丝不动。
            let upper = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            let lower = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            if element.exists, element.frame.minY < scrollView.frame.minY {
                upper.press(forDuration: 0.05, thenDragTo: lower, withVelocity: .slow, thenHoldForDuration: 0.1)
            } else {
                lower.press(forDuration: 0.05, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0.1)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            return false
        }, message, file: file, line: line)
    }

    private func revealTypographyControl(_ element: XCUIElement, in app: XCUIApplication,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let scroll = app.scrollViews["reader.typographyScroll"]
        let navigation = app.navigationBars["阅读排版"]
        let done = app.buttons["完成"]
        guard scroll.waitForExistence(timeout: 10), navigation.exists, done.exists else {
            XCTFail("阅读排版应显示滚动区域和完成按钮", file: file, line: line)
            return
        }
        // 用导航栏与底部按钮之间的区域判断可见性，再小幅滚动，避免在小屏上滑过纸色格。
        let frame = scroll.frame.intersection(app.frame)
        let top = max(frame.minY, navigation.frame.maxY) + 2
        let bottom = min(frame.maxY, done.frame.minY) - 2
        guard bottom - top > 80 else {
            XCTFail("阅读排版的可点击区域过小", file: file, line: line)
            return
        }
        let viewport = CGRect(x: frame.minX, y: top, width: frame.width, height: bottom - top)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        // 大字号预览会把行距滑杆推到视口中央。在中间起拖会被滑杆截获，
        // 甚至改动行距，而不是滚动到纸色。用卡片外侧的滚动留白起拖。
        let x = viewport.minX - app.frame.minX + 26
        let upper = origin.withOffset(CGVector(dx: x, dy: viewport.midY - viewport.height * 0.18 - app.frame.minY))
        let lower = origin.withOffset(CGVector(dx: x, dy: viewport.midY + viewport.height * 0.18 - app.frame.minY))
        for _ in 0..<12 {
            let target = element.exists ? element.frame : .null
            if !target.isEmpty, viewport.contains(target), element.isHittable { return }
            let above = !target.isEmpty && target.minY < top
            let start = above ? upper : lower
            let end = above ? lower : upper
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("滚动后仍无法完整显示阅读排版控件：\(element)", file: file, line: line)
    }

    /// 系统路由按钮的标签随语言变化。优先认我们打上的标识，再认常见标签。
    /// 只在按钮完整落在屏幕内、且不被底部保存栏挡住时返回，避免对屏外元素问 isHittable。
    private func audioOutput(in app: XCUIApplication, above save: XCUIElement) -> XCUIElement? {
        let candidates = [
            app.buttons["voice.audioOutput"],
            app.buttons["AirPlay"],
            app.buttons["隔空播放"],
            app.buttons["选择音频输出设备"],
        ]
        for candidate in candidates {
            guard candidate.exists else { continue }
            let frame = candidate.frame
            guard frame.width > 10, frame.height > 10 else { continue }
            guard app.frame.insetBy(dx: 0, dy: 4).contains(frame) else { continue }
            if save.exists, frame.maxY > save.frame.minY { continue }
            return candidate
        }
        return nil
    }

    private func originalText(_ text: String, in web: XCUIElement) -> XCUIElementQuery {
        web.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
    }

    private func originalElementIsVisible(_ element: XCUIElement, in web: XCUIElement, app: XCUIApplication) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let visible = element.frame.intersection(web.frame).intersection(app.frame)
        return !visible.isNull && visible.width > 1 && visible.height > 1
    }

    /// 在 WebView 里查找已落入视口的原文，避免 allElementsBoundByIndex / isHittable 在 iOS 27.2 上拖垮查询。
    /// 超出范围的 index 用接近 0 的等待立刻停，不走默认查询超时。
    private func firstVisibleOriginalText(_ text: String, in web: XCUIElement, app: XCUIApplication,
                                          limit: Int = 12) -> XCUIElement? {
        let query = originalText(text, in: web)
        for index in 0..<limit {
            let element = query.element(boundBy: index)
            let timeout: TimeInterval = index == 0 ? 0.5 : 0
            guard element.waitForExistence(timeout: timeout) else { return nil }
            let frame = element.frame
            guard !frame.isEmpty else { continue }
            let visible = frame.intersection(web.frame).intersection(app.frame)
            if !visible.isNull && visible.width > 1 && visible.height > 1 {
                return element
            }
        }
        return nil
    }

    private func waitForOriginalElement(_ element: XCUIElement, in web: XCUIElement, app: XCUIApplication,
                                        message: String, minimumSize: CGFloat = 1,
                                        file: StaticString = #filePath, line: UInt = #line) {
        waitForReadingCondition({
            self.originalElementIsVisible(element, in: web, app: app)
                && element.frame.width > minimumSize && element.frame.height > minimumSize
        }, message, timeout: 60, file: file, line: line)
    }

    private func waitForOriginalChapter(_ title: String, in web: XCUIElement, app: XCUIApplication,
                                        file: StaticString = #filePath, line: UInt = #line) {
        // 只查询网页后代，不能让原生顶栏同名标题或空的 WebView 使验收通过。
        waitForOriginalElement(originalText(title, in: web).firstMatch, in: web, app: app,
                               message: "原书网页章节标题应已完成布局并可见：\(title)", file: file, line: line)
        func bodyIsVisible() -> Bool {
            // 样本多处包含同一段文字，firstMatch 可能指向视口外的段落。
            // 不能对 WebView 使用 allElementsBoundByIndex：iOS 27.2 上物化全部匹配会让查询超时。
            firstVisibleOriginalText("把日子放慢一点", in: web, app: app) != nil
        }

        if waitForUICondition(timeout: 45, bodyIsVisible) { return }

        // 标题可能独占首栏。找到实际可见的正文后翻回起点，避免改变调用方的阅读位置。
        let page = app.descendants(matching: .any).matching(identifier: "reader.epubPage").firstMatch
        var turns = 0
        for _ in 0..<3 {
            guard turnOriginalPage(forward: true, in: web, page: page) else { break }
            turns += 1
            if waitForUICondition(timeout: 5, bodyIsVisible) { break }
        }
        XCTAssertTrue(bodyIsVisible(), "原书网页应显示实际正文，不能只出现空白渲染器", file: file, line: line)
        for _ in 0..<turns {
            XCTAssertTrue(turnOriginalPage(forward: false, in: web, page: page),
                          "检查正文后应能翻回原书章节起始栏", file: file, line: line)
        }
        waitForOriginalElement(originalText(title, in: web).firstMatch, in: web, app: app,
                               message: "翻回后应再次看到原书章节标题", file: file, line: line)
    }

    private func turnOriginalPage(forward: Bool, in web: XCUIElement, page: XCUIElement) -> Bool {
        guard waitForUICondition(timeout: 10, { page.exists && page.label.hasPrefix("page|") }) else { return false }
        let previous = page.label
        func pageChanged() -> Bool { page.exists && page.label.hasPrefix("page|") && page.label != previous }
        for _ in 0..<2 {
            if pageChanged() { return true }
            if forward { web.swipeLeft() } else { web.swipeRight() }
            if waitForUICondition(timeout: 10, pageChanged) { return true }
        }
        return pageChanged()
    }

    private func verifyOriginalIllustration(in web: XCUIElement, app: XCUIApplication,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let caption = originalText("午后，山色与树影。", in: web).firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 15), "图注必须来自首章的原书 HTML", file: file, line: line)
        // 小屏可能将整张插图排到下一栏；验证它可达后回到首屏继续排版与目录测试。
        var pageTurns = 0
        for _ in 0..<3 {
            if originalElementIsVisible(caption, in: web, app: app) { break }
            web.swipeLeft()
            pageTurns += 1
        }
        waitForOriginalElement(caption, in: web, app: app, message: "原书插图的图注应可见", file: file, line: line)
        let illustration = web.images.firstMatch
        if illustration.waitForExistence(timeout: 2) {
            waitForOriginalElement(illustration, in: web, app: app, message: "可访问性树中的原书插图应已加载并可见",
                                   minimumSize: 40, file: file, line: line)
        }
        if pageTurns > 0 {
            screenshot(app, "原书图文-插图与图注")
            for _ in 0..<pageTurns { web.swipeRight() }
            waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app, file: file, line: line)
        }
    }

    private struct ReaderLayoutCapture: Equatable {
        let viewport: CGRect
        var text: [String] = []
        var frames: [CGRect] = []
        var pdf: NSDictionary = [:]

        /// Readium 网页的无障碍坐标会在 1 点内来回跳动。工具显隐真正挪动正文栏时位移远大于这个容差。
        func nearlyEquals(_ other: ReaderLayoutCapture, tolerance: CGFloat = 2) -> Bool {
            text == other.text && pdf == other.pdf
                && Self.framesMatch(viewport, other.viewport, tolerance: tolerance)
                && frames.count == other.frames.count
                && zip(frames, other.frames).allSatisfy { Self.framesMatch($0, $1, tolerance: tolerance) }
        }

        private static func framesMatch(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat) -> Bool {
            abs(lhs.minX - rhs.minX) <= tolerance && abs(lhs.minY - rhs.minY) <= tolerance
                && abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
        }
    }

    private func nativeLayout(in app: XCUIApplication) -> ReaderLayoutCapture? {
        let pages = app.staticTexts.matching(identifier: "reader.nativePage").allElementsBoundByIndex
        guard !pages.isEmpty, pages.allSatisfy({ !$0.label.isEmpty && $0.frame.height > 80 }) else { return nil }
        return .init(viewport: pages.reduce(CGRect.null) { $0.union($1.frame) },
                     text: pages.map(\.label), frames: pages.map(\.frame))
    }

    private func pdfLayout(in app: XCUIApplication) -> ReaderLayoutCapture? {
        let pdf = app.descendants(matching: .any).matching(identifier: "reader.pdf").firstMatch
        guard pdf.exists, let value = pdf.value as? String, let data = value.data(using: .utf8),
              let state = try? JSONSerialization.jsonObject(with: data) as? NSDictionary,
              ["page", "scale", "pageX", "pageY", "pageWidth", "pageHeight"].allSatisfy({ state[$0] != nil }),
              (state["scale"] as? NSNumber)?.doubleValue ?? 0 > 0 else { return nil }
        return .init(viewport: pdf.frame, pdf: state)
    }

    private func waitForUICondition(timeout: TimeInterval, _ condition: @escaping () -> Bool) -> Bool {
        let predicate = NSPredicate { _, _ in condition() }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
    }

    private func waitForReadingCondition(_ condition: @escaping () -> Bool, _ message: String, timeout: TimeInterval = 15,
                                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForUICondition(timeout: timeout, condition), message, file: file, line: line)
    }

    /// 点按选项按钮直到其被标记为选中（isSelected）。
    /// 主题切换会整体重建视图树（.id），期间旧树可能短暂残留在无障碍树里，导致
    /// 同名元素多匹配或合成触摸落在已销毁的旧按钮上而丢失（点按后 App 立即 idle、
    /// 主题不变）。因此每次都重新滚动定位，并在所有同名匹配里挑一个真正可点的，
    /// 将按钮中心滚入设置页可见区域再点按，避免 XCTest 对部分裁剪元素计算出视口外的点击位置。
    private func tapOptionUntilSelected(_ identifier: String, in app: XCUIApplication, landmark: XCUIElement,
                                        attempts: Int = 4, timeout: TimeInterval = 15) -> Bool {
        func anySelected() -> Bool {
            app.buttons.matching(identifier: identifier).allElementsBoundByIndex.contains { $0.exists && $0.isSelected }
        }
        for _ in 0..<attempts {
            if anySelected() { return true }
            let option = app.buttons.matching(identifier: identifier).firstMatch
            let frame = app.frame
            let top = landmark.frame.maxY
            // 迷你播放器常驻底部时会盖住列表末行，可视区下沿以它为界。
            let mini = app.buttons["miniPlayer.open"]
            let bottom = mini.exists && !mini.frame.isEmpty ? mini.frame.minY - 16 : frame.maxY - 34
            let viewport = CGRect(x: frame.minX, y: top, width: frame.width, height: bottom - top)
            reveal(option, in: app, viewport: viewport, requireCenter: true)
            let target = option.frame
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: target.midX - frame.minX, dy: target.midY - frame.minY
            )).tap()
            _ = landmark.waitForExistence(timeout: 30)
            if waitForUICondition(timeout: timeout, anySelected) { return true }
        }
        return false
    }

    /// 失败时输出所有主题按钮的选中/可点/可用状态与 frame，便于定位是触摸丢失还是标记未更新。
    private func themeButtonStates(_ app: XCUIApplication) -> String {
        app.buttons.allElementsBoundByIndex
            .filter { $0.identifier.hasPrefix("appearance.theme.") }
            .map { "\($0.identifier)=\($0.isSelected ? "selected" : "-")/\($0.isEnabled ? "enabled" : "disabled")/\($0.isHittable ? "hittable" : "offscreen")@\(String(format: "%.0fx%.0f@%.0f,%.0f", $0.frame.width, $0.frame.height, $0.frame.minX, $0.frame.minY))" }
            .joined(separator: ", ")
    }

    private func captureReaderLayout(_ capture: @escaping () -> ReaderLayoutCapture?,
                                     file: StaticString = #filePath, line: UInt = #line) throws -> ReaderLayoutCapture {
        var captured: ReaderLayoutCapture?
        waitForReadingCondition({
            guard let next = capture(), next.viewport.width > 40, next.viewport.height > 80 else { return false }
            captured = next
            return true
        }, "应取得有效的正文布局", file: file, line: line)
        return try XCTUnwrap(captured, file: file, line: line)
    }

    /// 无障碍树回报的 CGRect 经像素换算可能带极小浮点尾差（如 44pt 报成 43.99999999999994）。
    private func assertMinimumTapHeight(_ element: XCUIElement, minimum: CGFloat = 44, tolerance: CGFloat = 0.01,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let height = element.frame.height
        XCTAssertGreaterThanOrEqual(height, minimum - tolerance,
                                    "可点按控件高度应不少于 \(minimum)pt（实测 \(height)pt）",
                                    file: file, line: line)
    }

    /// 正文视口延伸在 chrome 覆盖层下方；小屏或辅助听书增高底面板时，
    /// 原视口中心可能已落在面板内。返回扣除顶栏与底面板后实际露出的正文区域。
    private func exposedReadingViewport(for frame: CGRect, in app: XCUIApplication,
                                        file: StaticString = #filePath, line: UInt = #line) -> CGRect? {
        let viewport = frame.intersection(app.frame)
        let back = app.buttons["reader.back"]
        let tools = app.scrollViews["reader.tools"]
        let top = back.exists ? max(viewport.minY, back.frame.maxY) : viewport.minY
        let bottom = tools.exists ? min(viewport.maxY, tools.frame.minY) : viewport.maxY
        guard !viewport.isNull, viewport.width > 1, bottom - top > 1 else {
            XCTFail("阅读工具覆盖层之间应有可点按的正文区域", file: file, line: line)
            return nil
        }
        return CGRect(x: viewport.minX, y: top, width: viewport.width, height: bottom - top)
    }

    private func tapReadingCenter(in app: XCUIApplication, frame: CGRect) {
        // 双页时第一张纸页的中央属于上一页区；使用整个窗口的中央 x。
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width / 2, dy: frame.midY - app.frame.minY)).tap()
    }

    /// 从真正露出的正文内部翻页，避免在底栏或系统屏幕边缘起手。
    private func turnPagedReader(forward: Bool, in app: XCUIApplication, frame: CGRect,
                                 until changed: @escaping () -> Bool,
                                 file: StaticString = #filePath, line: UInt = #line) {
        guard let exposed = exposedReadingViewport(for: frame, in: app, file: file, line: line) else { return }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let left = origin.withOffset(CGVector(dx: exposed.minX + exposed.width * 0.14 - app.frame.minX,
                                              dy: exposed.midY - app.frame.minY))
        let right = origin.withOffset(CGVector(dx: exposed.maxX - exposed.width * 0.14 - app.frame.minX,
                                               dy: exposed.midY - app.frame.minY))
        let edge = forward ? right : left
        edge.tap()
        if waitForUICondition(timeout: 12, changed) || changed() { return }
        edge.press(forDuration: 0.05, thenDragTo: forward ? left : right)
        waitForReadingCondition(changed, forward ? "必须实际翻到另一页正文" : "上一页应回到原来那一页文字",
                                timeout: 25, file: file, line: line)
    }

    private func setReadingTools(_ visible: Bool, in app: XCUIApplication, frame: CGRect,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let more = app.buttons["reader.more"]
        if more.exists != visible {
            guard let exposed = exposedReadingViewport(for: frame, in: app, file: file, line: line) else { return }
            tapReadingCenter(in: app, frame: exposed)
        }
        // 与 openReaderMorePanel / waitForReadingCondition 使用同一 15 秒口径。
        // 显示必须同时存在且可点；隐藏仍要求从可访问性树移除，不能只验不可点。
        if visible {
            waitForReadingCondition({ more.exists && more.isHittable }, "阅读工具应显示且可点按", file: file, line: line)
        } else {
            XCTAssertTrue(more.waitForNonExistence(timeout: 15), "阅读工具应已隐藏", file: file, line: line)
        }
    }

    /// 打开阅读页「更多」面板并找到面板里的某个条目。
    ///
    /// 面板是 SwiftUI popover：在最大辅助字号下弹层可能来得慢，条目也可能落在可视区外；
    /// 一次 5 秒的 waitForExistence 判不出「没开」和「开了但要滚」的区别。
    /// 这里依次尝试：按「更多」→ 等条目 → 面板里向上滚一程再等 → 面板没开就再按一次。
    private func openReaderMorePanel(_ app: XCUIApplication, expect row: String,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let target = app.buttons[row]
        if !target.exists {
            let more = app.buttons["reader.more"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "更多按钮应存在", file: file, line: line)
            more.tap()
        }
        // 瘦身后更多面板至多 6 行，无需面板内滚动。
        XCTAssertTrue(target.waitForExistence(timeout: 10), "更多面板未出现「\(row)」", file: file, line: line)
    }

    private func assertReaderChromePreservesLayout(in app: XCUIApplication, baseline: ReaderLayoutCapture,
                                                  capture: @escaping () -> ReaderLayoutCapture?, name: String,
                                                  file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertTrue(app.buttons["reader.more"].isHittable, file: file, line: line)
        for (index, visible) in [false, true, false, true].enumerated() {
            setReadingTools(visible, in: app, frame: baseline.viewport)
            let current = try captureReaderLayout(capture, file: file, line: line)
            XCTAssertEqual(current.text, baseline.text, "实际页文字应保持，不能仅让章节编号不变", file: file, line: line)
            XCTAssertEqual(current.pdf, baseline.pdf, "工具显隐不能改变 PDF 页码、缩放或页内位置", file: file, line: line)
            XCTAssertTrue(current.nearlyEquals(baseline), "工具显隐不能移动或收缩实际正文视口，也不能重排正文元素", file: file, line: line)
            if index == 0 || index == 3 { screenshot(app, "\(name)-\(visible ? "显示工具" : "隐藏工具")") }
        }
        XCTAssertFalse(app.buttons["reader.toggle"].exists, "工具显隐不应启动辅助听书", file: file, line: line)
    }

    private func cancelConfirmation(in app: XCUIApplication, confirming action: String) {
        // iOS 27 的 confirmationDialog 往往只有 label「取消」，identifier 可能为空；也可能在 sheet/alert 上。
        let cancelPredicate = NSPredicate(format: "label IN %@ OR identifier IN %@",
                                          ["取消", "Cancel"], ["取消", "Cancel"])
        let regions = app.otherElements.matching(identifier: "PopoverDismissRegion")
        var dismissRegion: XCUIElement?
        var cancel: XCUIElement?
        waitForReadingCondition({
            var buttons = [app.buttons.matching(cancelPredicate).firstMatch]
            if app.alerts.firstMatch.exists {
                buttons.append(app.alerts.buttons.matching(cancelPredicate).firstMatch)
            }
            if app.sheets.firstMatch.exists {
                buttons.append(app.sheets.buttons.matching(cancelPredicate).firstMatch)
            }
            if let button = buttons.first(where: { $0.exists && $0.isHittable }) {
                cancel = button
                dismissRegion = nil
                return true
            }
            let visibleRegions = regions.allElementsBoundByIndex.filter {
                $0.exists && !$0.frame.intersection(app.frame).isEmpty
            }
            dismissRegion = visibleRegions.first { $0.isHittable } ?? visibleRegions.first
            if dismissRegion != nil {
                cancel = nil
                return true
            }
            return false
        }, "确认框应能通过取消按钮或外部区域关闭")
        if let dismissRegion {
            // 不点状态栏：状态栏触摸不会关闭 popover。
            dismissRegion.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.25)).tap()
        } else {
            cancel?.tap()
        }
        XCTAssertTrue(app.buttons.matching(identifier: action).firstMatch.waitForNonExistence(timeout: 15),
                      "取消后应关闭确认框")
    }

    private func openReaderNotesAndReturn(in app: XCUIApplication) {
        let notes = app.buttons["reader.notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        XCTAssertTrue(app.navigationBars["目录与摘记"].waitForExistence(timeout: 5))
        let notesTab = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "笔记 ")).firstMatch
        XCTAssertTrue(notesTab.waitForExistence(timeout: 10))
        XCTAssertTrue(notesTab.isSelected, "摘记入口应直接打开笔记，而非让读者再切换章节页签")
        // 切到笔记页后内容还需一拍完成布局：等提示文字真正可达，不采样一次下结论。
        let noteHint = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "长按正文")).firstMatch
        waitForReadingCondition({ noteHint.isHittable }, "笔记页应显示可达的「长按正文」提示")
        XCTAssertFalse(app.buttons["player.toggle"].exists)
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["reader.more"].waitForExistence(timeout: 5))
    }

    private func epubWeb(in app: XCUIApplication) -> XCUIElement {
        // 首个 EPUB 用例会触发冷启动 Readium + WKWebView 进程初始化，在 CI 模拟器上可能超过 20s。
        XCTAssertTrue(app.buttons["reader.contents"].waitForExistence(timeout: 45))
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 25))
        return web
    }
    private func openEPUBChapter(_ title: String, in app: XCUIApplication) {
        app.buttons["reader.contents"].tap()
        XCTAssertTrue(app.navigationBars["目录"].waitForExistence(timeout: 5))
        let chapter = app.buttons[title]
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        chapter.tap()
        XCTAssertTrue(app.navigationBars["目录"].waitForNonExistence(timeout: 5))
        waitForReadingCondition({ app.staticTexts["reader.currentTitle"].label == title }, "EPUB 跳章应已确认")
    }
    private func setEPUBTools(_ visible: Bool, in app: XCUIApplication, web: XCUIElement) {
        let back = app.buttons["reader.back"]
        if back.exists != visible { tapReadingCenter(in: app, frame: web.frame) }
        waitForReadingCondition({ back.exists == visible }, "EPUB 工具显隐应完成")
    }
    private func epubLayout(in app: XCUIApplication) -> ReaderLayoutCapture? {
        let web = app.webViews.firstMatch
        let page = app.staticTexts.matching(identifier: "reader.epubPage").firstMatch
        guard web.exists, page.exists, web.frame.width > 40, web.frame.height > 80 else { return nil }
        let token = page.label
        guard token.hasPrefix("page|") else { return nil }
        func q(_ value: CGFloat) -> CGFloat { value.rounded() }
        let frame = web.frame
        return .init(viewport: CGRect(x: q(frame.minX), y: q(frame.minY), width: q(frame.width), height: q(frame.height)),
                     text: [token])
    }
    func testEPUBDerivedFixtureSmokeAndSearch() {
        let app = launch("reader-original", original: true)
        let web = epubWeb(in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        let searchButton = app.buttons["reader.search"]
        waitForReadingCondition({ searchButton.exists && searchButton.isHittable && searchButton.isEnabled },
                                "EPUB 工具栏应直接提供书内搜索，不需要先打开目录")
        assertMinimumTapHeight(searchButton)
        searchButton.tap()
        let search = app.searchFields["搜索章节与全文"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("把日子放慢一点")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "把日子放慢一点")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10)); hit.tap()
        XCTAssertTrue(app.buttons["reader.preferences"].waitForExistence(timeout: 5))
        app.buttons["reader.preferences"].tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        app.buttons["reader.back"].tap()
        XCTAssertTrue(app.buttons["study.heroContinue"].waitForExistence(timeout: 10))
    }

    func testHomeShowsContinueAndRecentWithoutScrolling() {
        // 131 起没有独立「今日」页：书库即根页面（书房），续读由正在读大卡承担，
        // 原 continue.reading / now.listen 标识已随 Now 页删除。
        let app = launch("shelf")
        let read = app.buttons["study.heroContinue"]
        XCTAssertTrue(read.waitForExistence(timeout: 15))
        waitForReadingCondition({ read.isHittable && app.buttons["study.heroListen"].isHittable }, "续读卡两项动作应完成布局")
        XCTAssertTrue(read.label.contains("继续阅读"))
        assertMinimumTapHeight(read)
        XCTAssertTrue(app.buttons["study.heroListen"].isHittable, "听书是大卡上的第二动作")
        waitForReadingCondition({ app.staticTexts["study.heroTitle"].label == "一本用来检查长标题和阅读体验的书" }, "大卡应是最近在读的书")
        waitForReadingCondition({ app.staticTexts["study.heroChapter"].label.contains("第 1 / 2 章") }, "大卡应显示阅读进度")
        screenshot(app, "书房-首屏续读大卡")
    }

    func testLaunchResumeOpensMostRecentReadingAndCanReturnToShelf() {
        let app = launch(nil, resumeOnLaunch: true)
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "开启启动续读后应直接显示正文")
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2", "应打开有两章的最近读过的书")
        // 冷启动续读后不能「闪回书架」：停留数秒并回前台一次，阅读器应仍在前台且可操作。
        sleep(4)
        waitForReadingCondition({ app.buttons["reader.back"].isHittable && !app.buttons["study.heroContinue"].isHittable }, "续读打开数秒后不应自动退回书架")
        backgroundAndReturn(app)
        waitForReadingCondition({ app.buttons["reader.back"].isHittable && !app.buttons["study.heroContinue"].isHittable }, "冷启动续读后回前台不应退回书架")
        app.buttons["reader.back"].tap()
        waitForReadingCondition({ app.buttons["study.heroContinue"].isHittable }, "退出阅读后应停在书库")
    }

    private func backgroundAndReturn(_ app: XCUIApplication) {
        // 部分无头模拟器的 Home 按键不会让场景离开前台，必须核实状态。
        XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        waitForReadingCondition({ app.state == .runningBackground || app.state == .runningBackgroundSuspended }, "应用应确实进入后台")
        app.activate()
    }

    func testAppLockCoversPresentedReaderUntilUnlocked() {
        let app = launch(nil, resumeOnLaunch: true, manualLock: true)
        let unlock = app.buttons["privacy.unlock"].firstMatch
        let back = app.buttons["reader.back"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 15))
        XCTAssertFalse(back.exists)
        unlock.tap()
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "解锁后应自动打开正文", timeout: 30)
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        XCTAssertTrue(back.isHittable)
        app.buttons["reader.nextChapter"].tap()
        let chapter = app.staticTexts["reader.currentChapter"]
        waitForReadingCondition({ chapter.label == "2 / 2" }, "打开第二章")
        backgroundAndReturn(app)
        screenshot(app, "应用锁-全屏阅读时回前台", wholeScreen: true)
        waitForReadingCondition({ app.buttons["privacy.unlock"].firstMatch.exists && app.buttons["privacy.unlock"].firstMatch.isHittable }, "已呈现的阅读器不能盖住应用锁")
        XCTAssertFalse(back.exists && back.isHittable, "锁定期间不能操作正文")
        unlock.tap()
        waitForReadingCondition({ back.isHittable && chapter.label == "2 / 2" }, "解锁后应回到原章节而不是书架")
    }

    func testPausedMiniPlayerReturnsToHighlightedSentence() {
        let app = launch("player")
        let collapse = app.buttons["player.collapse"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 15))
        collapse.tap()
        let jump = app.buttons["miniPlayer.returnToSpeech"]
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        jump.tap()
        let toggle = app.buttons["reader.toggle"]
        // 工具栏展开时，暂停中的播放控制收在统一听书菜单里。
        if !toggle.waitForExistence(timeout: 5) { showActiveListeningMenu(in: app) }
        waitForReadingCondition({ toggle.exists && toggle.label.contains("继续") && toggle.value as? String == "跟读高亮" },
                                "从暂停的迷你播放器回到朗读处时，应该高亮且保持暂停")
    }

    func testLaunchResumeKeepsEPUBOnRememberedChapter() {
        let app = launch(nil, original: true, resumeOnLaunch: true, resumeEPUB: true)
        let web = epubWeb(in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        let chapter = "第二章 · 安静的回声"
        openEPUBChapter(chapter, in: app)
        waitForOriginalChapter(chapter, in: web, app: app)
        backgroundAndReturn(app)
        waitForOriginalChapter(chapter, in: epubWeb(in: app), app: app)
        app.terminate()
        app.launch()
        waitForOriginalChapter(chapter, in: epubWeb(in: app), app: app)
        app.buttons["reader.back"].tap()
        waitForReadingCondition({ app.buttons["study.heroContinue"].isHittable }, "主动返回后应留在书架")
        backgroundAndReturn(app)
        // activate() 可能在系统切换动画结束前返回；核对前台状态、书架交互和阅读器是否消失。
        waitForReadingCondition({
            app.state == .runningForeground && app.buttons["study.heroContinue"].isHittable && !app.buttons["reader.back"].exists
        }, "同次启动中回前台不应重新打开已经关闭的书")
    }

    private func assertSharedReaderChrome(in app: XCUIApplication, bookTitle: String? = nil,
                                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["reader.back"].isHittable, file: file, line: line)
        let title = app.staticTexts["reader.bookTitle"]
        XCTAssertTrue(title.exists, file: file, line: line)
        if let bookTitle { XCTAssertEqual(title.label, bookTitle, file: file, line: line) }
        let navigation = app.buttons["reader.contents"]
        let display = app.buttons["reader.preferences"]
        XCTAssertEqual(navigation.label, "导航", file: file, line: line)
        XCTAssertEqual(display.label, "显示", file: file, line: line)
        XCTAssertLessThan(navigation.frame.midX, display.frame.midX, file: file, line: line)
    }

    /// Foliate 网页渲染（MOBI 系 / FB2）与原生、Readium 共用底栏：导航、搜索、听书、摘记、显示与进度。
    func testWebReaderShowsUnifiedBottomMenu() {
        let app = launch("reader-web")
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30), "网页渲染应直接显示正文")
        XCTAssertFalse(app.buttons["reader.contents"].exists, "网页阅读器打开时工具应收起")
        waitForReadingCondition({
            if app.buttons["reader.contents"].exists { return true }
            self.tapReadingCenter(in: app, frame: web.frame)
            return app.buttons["reader.contents"].waitForExistence(timeout: 2)
        }, "轻点网页正文应呼出统一工具")
        for id in ["reader.back", "reader.contents", "reader.search", "reader.startListening", "reader.notes", "reader.preferences"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 10), "网页阅读器应提供统一功能键：\(id)")
        }
        assertSharedReaderChrome(in: app, bookTitle: "网页外壳示例")
        XCTAssertTrue(app.staticTexts["reader.bookPercent"].exists)
        screenshot(app, "阅读-网页渲染统一底栏")
        app.buttons["reader.preferences"].tap()
        XCTAssertTrue(app.navigationBars["网页排版"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        waitForReadingCondition({ app.buttons["reader.notes"].isHittable }, "关闭排版面板后应回到网页阅读器")
        app.buttons["reader.notes"].tap()
        XCTAssertTrue(app.navigationBars["目录与摘记"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        startReaderListening(in: app)
        XCTAssertFalse(app.buttons["reader.returnToSpeech"].exists, "网页文本无逐句定位时不能显示跟读")
        let toggle = app.buttons["reader.toggle"]
        waitForReadingCondition({ toggle.label.contains("暂停") }, "点击开始才播放")
        app.buttons["reader.collapseListening"].tap()
        showActiveListeningMenu(in: app)
        XCTAssertTrue(toggle.label.contains("暂停"), "收起菜单后声音应继续")
        endReaderListening(in: app)
        app.buttons["reader.collapseListening"].tap()
        app.buttons["reader.back"].tap()
        XCTAssertTrue(waitForUICondition(timeout: 15, { app.buttons["study.heroContinue"].isHittable }), "退出网页阅读器后应停在书库")
    }

    private func startReaderListening(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let entry = app.buttons["reader.startListening"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10), file: file, line: line)
        entry.tap()
        let play = app.buttons["reader.playListening"]
        XCTAssertTrue(play.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertFalse(app.buttons["reader.toggle"].exists, "打开菜单不应开始播放", file: file, line: line)
        XCTAssertFalse(app.buttons["player.toggle"].exists, "打开菜单不应离开正文", file: file, line: line)
        play.tap()
        XCTAssertTrue(app.buttons["reader.toggle"].waitForExistence(timeout: 10), file: file, line: line)
    }

    private func showActiveListeningMenu(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let collapse = app.buttons["reader.collapseListening"]
        if collapse.exists { return }
        let entry = app.buttons["reader.openPlayer"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), file: file, line: line)
        entry.tap()
        XCTAssertTrue(collapse.waitForExistence(timeout: 5), file: file, line: line)
    }

    private func endReaderListening(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        app.buttons["reader.expandPlayer"].tap()
        let more = app.buttons["player.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), file: file, line: line)
        more.tap()
        app.buttons["player.endListening"].tap()
        app.buttons["结束听书"].tap()
        XCTAssertTrue(app.buttons["reader.playListening"].waitForExistence(timeout: 10), file: file, line: line)
    }

    func testRecentReadingStaysPrimaryWhileAnotherBookHasListeningProgress() {
        // 同 E1：续读看书房大卡（study.heroContinue），进度看大卡上的章节文本，
        // 原 continue.reading / now.readingProgress / now.listen 均已删除。
        let app = launch("now-listening")
        let reading = app.buttons["study.heroContinue"]
        XCTAssertTrue(reading.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["miniPlayer.toggle"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["miniPlayer.toggle"].label.contains("继续"))
        waitForReadingCondition({ app.staticTexts["study.heroTitle"].label == "一本用来检查长标题和阅读体验的书" }, "续读大卡应属于最近阅读的书")
        waitForReadingCondition({ app.staticTexts["study.heroChapter"].label.contains("第 2 / 2 章") }, "大卡进度属于最近阅读（第 2 章），不属于刚听过的另一本书")
        screenshot(app, "阅读优先-最近阅读与独立听书条")
        reading.tap()
        XCTAssertTrue(app.buttons["reader.contents"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
        XCTAssertFalse(app.buttons["player.toggle"].exists, "继续阅读不能把用户送入播放器")
    }

    func testHomeSearchOpensExistingShelfSearch() {
        // 搜索入口就在书房根页面（shelf.search），原 now.search 已删除。
        let app = launch("shelf")
        let search = app.buttons["shelf.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        let field = app.textFields["shelf.search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("长标题")
        field.typeText("\n")
        let result = app.buttons["book.detail.ui-long"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        waitForReadingCondition({ result.isHittable }, "小屏键盘上方应能直接操作搜索结果")
        screenshot(app, "书房-从根页面搜索书架")
        result.tap()
        XCTAssertTrue(app.buttons["detail.reading"].waitForExistence(timeout: 5))
    }

    func testReaderToolsAndTypographyRemainAvailable() {
        let app = launch("reader")
        let preferences = app.buttons["reader.preferences"]
        XCTAssertTrue(preferences.waitForExistence(timeout: 15))
        assertSharedReaderChrome(in: app, bookTitle: "一本用来检查长标题和阅读体验的书")
        screenshot(app, "专注-阅读工具栏")
        preferences.tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        let font = app.buttons["系统字体"]
        let panel = app.scrollViews.containing(.staticText, identifier: "让这一页更舒服").firstMatch
        revealInScrollView(font, in: panel, "阅读排版面板中的系统字体应可点按")
        XCTAssertTrue(font.isSelected)
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["reader.contents"].waitForExistence(timeout: 5))
        app.buttons["reader.contents"].tap()
        XCTAssertTrue(app.navigationBars["目录与摘记"].waitForExistence(timeout: 5))
    }

    func testPagedReaderChromeDoesNotReflowOrMoveReadingPosition() throws {
        let app = launch("reader")
        let more = app.buttons["reader.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        waitForReadingCondition({ more.isHittable }, "阅读工具应显示且可点按")
        let capture = { self.nativeLayout(in: app) }
        let first = try captureReaderLayout(capture)
        XCTAssertTrue(app.staticTexts["reader.bookPercent"].label.hasPrefix("全书 "))
        XCTAssertTrue(app.staticTexts["reader.chapterPercent"].label.hasPrefix("本章 "))
        turnPagedReader(forward: true, in: app, frame: first.viewport) {
            capture().map { $0.text != first.text } == true
        }
        let reading = try captureReaderLayout(capture)
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2", "应在章内非首页验证分页稳定")
        try assertReaderChromePreservesLayout(in: app, baseline: reading, capture: capture, name: "固定正文-分页")
        turnPagedReader(forward: false, in: app, frame: reading.viewport) {
            capture()?.text == first.text
        }
    }

    func testDarkHomeAndShelfKeepPrimaryActionsReachable() {
        // 根页面即书架：夜间断言直接在书房做，不再经 navigation.tab.0 切页签。
        let app = launch("shelf", appearance: "dark")
        XCTAssertTrue(app.buttons["study.heroContinue"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["study.heroListen"].isHittable)
        screenshot(app, "书房-夜间首页")
        XCTAssertTrue(app.buttons["shelf.organize"].waitForExistence(timeout: 5))
        reveal(app.buttons["book.detail.ui-long"], in: app)
        screenshot(app, "书房-夜间书架")
    }

    func testCoverRoomChangesSelectionWithoutOpeningReader() {
        let app = launch("shelf")
        let title = app.staticTexts["study.heroTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let original = title.label
        let next = app.buttons["下一本"], previous = app.buttons["上一本"]
        let forward = next.isEnabled
        let change = forward ? next : previous
        reveal(change, in: app)
        change.tap()
        waitForReadingCondition({ title.exists && title.label != original }, "切换封面应更新当前书名，而不直接进入阅读器")
        XCTAssertTrue(app.buttons["study.heroContinue"].exists)
        (forward ? previous : next).tap()
        waitForReadingCondition({ title.label == original }, "返回原封面应恢复原书名")
        screenshot(app, "cover-room-shelf")
    }

    func testShelfOrganizeAndDetailsAreExplicit() {
        let app = launch("shelf")
        let organize = app.buttons["shelf.organize"]
        XCTAssertTrue(organize.waitForExistence(timeout: 15))
        // 小屏上首本书位于页首与英雄卡下方、初始不在可视区，先滚动到位再断言。
        reveal(app.buttons["book.detail.ui-long"], in: app)
        XCTAssertTrue(app.buttons["book.detail.ui-long"].isHittable)
        screenshot(app, "书架-文字整理与详情入口")
        reveal(organize, in: app)
        organize.tap()
        XCTAssertTrue(app.buttons["取消整理"].waitForExistence(timeout: 5))
        app.buttons["取消整理"].tap()
        XCTAssertTrue(organize.waitForExistence(timeout: 5))
        let detail = app.buttons["book.detail.ui-long"]
        reveal(detail, in: app)
        detail.tap()
        let reading = app.buttons["detail.reading"]
        if !reading.waitForExistence(timeout: 5) {
            reveal(detail, in: app)
            detail.tap()
        }
        XCTAssertTrue(reading.waitForExistence(timeout: 10))
        XCTAssertEqual(reading.label, "打开", "v31 详情主动作应明确打开书籍")
        XCTAssertEqual(app.staticTexts["detail.readingProgress"].label, "读至第 1 章", "已读书籍仍须明确显示续读位置")
        XCTAssertTrue(reading.isHittable)
        XCTAssertTrue(app.buttons["detail.listen"].isHittable)
        XCTAssertLessThan(reading.frame.minY, app.buttons["detail.listen"].frame.minY)
        assertMinimumTapHeight(reading)
        reading.tap()
        XCTAssertTrue(app.buttons["reader.contents"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2", "打开应恢复本书阅读进度")
    }

    func testPlayerCanScrubSentencesAndKeepPaused() {
        let app = launch("player")
        // 句子进度是自定义刻度轨（非系统 Slider），用与真实手指相同的坐标拖动手势验证。
        let scrubber = app.descendants(matching: .any)["player.sentence-progress"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 15))
        let toggle = app.buttons["player.toggle"]
        XCTAssertTrue(toggle.label.contains("继续朗读"))
        waitForReadingCondition({ app.staticTexts["player.readingStatus"].isHittable }, "跟读状态应固定在卡片顶部，不随长句滚出视口")
        let original = scrubber.value as? String
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5)))
        XCTAssertTrue(waitForValueChange(of: scrubber, from: original), "拖动后句子标签应离开 \(original ?? "nil")")
        let scrubbed = scrubber.value as? String
        XCTAssertTrue(scrubbed?.contains("句") == true)
        XCTAssertTrue(toggle.label.contains("继续朗读"), "拖动不能擅自恢复已暂停的朗读")
        app.buttons["player.nextSentence"].tap()
        XCTAssertTrue(waitForValueChange(of: scrubber, from: scrubbed))
        toggle.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.label.contains("暂停朗读"))
        toggle.tap()
        XCTAssertTrue(toggle.label.contains("继续朗读"))
        waitForReadingCondition({ app.staticTexts["player.readingStatus"].isHittable }, "跟读状态应固定在卡片顶部，不随长句滚出视口")
        screenshot(app, "播放器-句子拖动与暂停")
    }

    /// 等无障碍值真正刷新，避免手势完成后立刻读取到旧快照。
    private func waitForValueChange(of element: XCUIElement, from old: String?, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if (element.value as? String) != old { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return (element.value as? String) != old
    }

    func testLargestTypePlayerControlsRemainReachable() {
        let app = launch("player", largeType: true)
        let toggle = app.buttons["player.toggle"]
        XCTAssertTrue(app.buttons["player.more"].waitForExistence(timeout: 15))
        let tools = app.scrollViews["player.tools"]
        waitForReadingCondition({ tools.exists && tools.value as? String == "辅助功能字号" },
                                "必须实际进入辅助功能字号布局，紧凑高度分支不能代替")
        let previous = app.buttons["player.previousSentence"]
        let next = app.buttons["player.nextSentence"]
        var lastFrames: [CGRect] = []
        var stableSince = Date()
        waitForReadingCondition({
            guard toggle.exists && toggle.isHittable, tools.exists,
                  previous.exists, next.exists else { return false }
            let frames = [toggle.frame, tools.frame, previous.frame, next.frame]
            guard frames.allSatisfy({ !$0.isEmpty }) else { return false }
            if frames != lastFrames {
                lastFrames = frames
                stableSince = Date()
            }
            return Date().timeIntervalSince(stableSince) >= 0.5
        }, "最大字号下播放控制也应固定可见，且播放器布局已经稳定", timeout: 25)
        // player.tools 标在 ScrollView 上，XCTest 常回报内容理想宽度（如 466pt）而非可见表面。
        // 在 iPhone Duo 这类宽屏设备上窗口本身也可能宽于播放器，窗口交集裁不出可见宽度。
        // 改用实际排版的跳句键跨度量取可见播放器表面：左右跳句键各占一半可见宽度，
        // 其外接矩形的中心就是可见表面中心；再与工具框求交。2pt 精度保持不变。
        let toolsFrame = lastFrames[1]
        let previousFrame = lastFrames[2]
        let nextFrame = lastFrames[3]
        let visibleLeft = min(previousFrame.minX, nextFrame.minX)
        let visibleRight = max(previousFrame.maxX, nextFrame.maxX)
        let visibleSurface = CGRect(x: visibleLeft, y: toolsFrame.minY,
                                    width: visibleRight - visibleLeft, height: toolsFrame.height)
        let toolsSurface = toolsFrame.intersection(visibleSurface)
        XCTAssertFalse(toolsSurface.isNull || toolsSurface.isEmpty, "辅助功能字号下应能量到播放器可见工具表面")
        XCTAssertEqual(lastFrames[0].midX, toolsSurface.midX, accuracy: 2, "跳句文字放大后不能把播放键挤偏")
        screenshot(app, "播放器-最大字号长书名")
        screenshot(app, "播放器-最大字号播放控制")
        // Scroll within the content area: swiping the sheet itself can dismiss the player.
        XCTAssertTrue(tools.exists)
        let contents = app.buttons["player.contents"]
        for _ in 0..<10 {
            if contents.isHittable { break }
            tools.swipeUp()
        }
        XCTAssertTrue(contents.isHittable, "最大字号下目录必须能从播放器内容区滚动到达")
        contents.tap()
        XCTAssertTrue(app.navigationBars["听书目录"].waitForExistence(timeout: 5))
    }

    func testLargestTypeHomeAndShelfActionsRemainReachable() {
        let app = launch("shelf", largeType: true)
        let read = app.buttons["study.heroContinue"]
        XCTAssertTrue(read.waitForExistence(timeout: 15))
        reveal(read, in: app)
        screenshot(app, "书房-最大字号")
        // 旧三页签已删除：「我的」是根页面右上角的单一入口（study.openProfile），书库就是根页面本身。
        let profile = app.buttons["study.openProfile"]
        XCTAssertEqual(profile.label, "我的")
        XCTAssertTrue(profile.isHittable)
        let organize = app.buttons["shelf.organize"]
        reveal(organize, in: app)
        screenshot(app, "书架-最大字号列表")
    }

    func testMixedImportUsesResultsInsteadOfSuccessAlert() {
        let app = launch("import-results")
        let results = app.buttons["import.results"]
        waitForReadingCondition({ results.exists && results.isHittable }, "应显示可打开的导入结果", timeout: 25)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        results.tap()
        XCTAssertTrue(app.staticTexts["成功示例.txt"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["失败示例.json"].exists)
        XCTAssertTrue(app.buttons["重新选择失败文件"].isHittable)
        screenshot(app, "导入-逐项结果与重试")
    }

    private func checkReaderMenuClearance(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let page = app.scrollViews["reader.pageWindow"]
        let menu = app.scrollViews["reader.tools"]
        waitForReadingCondition({
            page.exists && menu.exists && page.frame.height > 0 && page.frame.maxY + 8 <= menu.frame.minY
        }, "正文可滚动区域和底栏之间应保留间距", file: file, line: line)
    }

    func testShelfListeningFollowsOriginalAndRespectsManualChapter() {
        let app = launch("shelf")
        let listen = app.buttons["study.heroListen"], original = app.buttons["player.backToReader"]
        XCTAssertTrue(listen.waitForExistence(timeout: 15))
        listen.tap()
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "返回后应显示原文")
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        showActiveListeningMenu(in: app)
        let toggle = app.buttons["reader.toggle"]
        waitForReadingCondition({ toggle.value as? String == "跟读高亮" }, "从书架听书后看原文，首屏就应出现跟读高亮")
        app.buttons["reader.collapseListening"].tap()
        app.buttons["reader.nextChapter"].tap()
        showActiveListeningMenu(in: app)
        waitForReadingCondition({ toggle.value as? String == "无跟读高亮" && app.buttons["reader.returnToSpeech"].exists },
                                "手动翻章后应脱离跟读")
        app.buttons["reader.expandPlayer"].tap()
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["player.currentChapter"].label, "第 1 / 2 章")
        original.tap()
        showActiveListeningMenu(in: app)
        waitForReadingCondition({ toggle.value as? String == "跟读高亮" }, "主动看原文应恢复跟读高亮")
        app.buttons["reader.collapseListening"].tap()
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2", "回到原文应跳到朗读处")
        app.buttons["reader.back"].tap()
        let read = app.buttons["study.heroContinue"]
        XCTAssertTrue(read.waitForExistence(timeout: 10))
        read.tap()
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "重开后应显示原文")
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        showActiveListeningMenu(in: app)
        waitForReadingCondition({ toggle.exists && toggle.value as? String == "跟读高亮" }, "同书仍在播放时重开原文应继续跟读")
    }

    func testEPUBPlayerOriginalRestoresFollowing() throws {
        let app = launch("reader-original", original: true)
        waitForOriginalChapter("第一章 · 纸上的风景", in: epubWeb(in: app), app: app)
        startReaderListening(in: app)
        app.buttons["reader.expandPlayer"].tap()
        let original = app.buttons["player.backToReader"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        showActiveListeningMenu(in: app)
        let follow = app.buttons["reader.returnToSpeech"]
        waitForReadingCondition({ follow.exists && follow.label.contains("停止跟随") && follow.value as? String == "跟读高亮" },
                                "看原文不是普通章节跳转，应同时保持 EPUB 跟随和高亮")
        app.buttons["reader.toggle"].tap()
        waitForReadingCondition({ app.buttons["reader.toggle"].label.contains("继续") }, "暂停以排除自然翻页")
        let initial = try captureReaderLayout { self.epubLayout(in: app) }
        let window = app.scrollViews["reader.pageWindow"].frame
        for visible in [false, true] {
            setEPUBTools(visible, in: app, web: app.webViews.firstMatch)
            let current = try captureReaderLayout { self.epubLayout(in: app) }
            XCTAssertTrue(initial.nearlyEquals(current), "听书菜单显隐不应移动 EPUB 页或切换文字")
            XCTAssertEqual(app.scrollViews["reader.pageWindow"].frame, window)
        }
    }

    func testOfflineVoicePreviewCompletes() {
        let app = launch("settings")
        let entry = app.buttons["profile.voice"]
        reveal(entry, in: app); entry.tap()
        let picker = app.buttons["voice.provider"].firstMatch
        reveal(picker, in: app); picker.tap()
        let offline = app.buttons["离线神经语音（本机 sherpa-onnx）"].firstMatch
        XCTAssertTrue(offline.waitForExistence(timeout: 5))
        offline.tap()
        let preview = app.buttons["voice.preview"]
        preview.tap()
        waitForReadingCondition({ preview.label == "停止试听" }, "离线试听应开始")
        waitForReadingCondition({ preview.label == "试听" }, "离线试听应正常结束", timeout: 30)
        XCTAssertTrue(app.buttons["voice.cancel"].isHittable)
    }

    func testReaderKeepsActionSlotsAndChapterNavigationDoesNotSeekAudio() throws {
        let app = launch("reader")
        XCTAssertTrue(app.buttons["reader.notes"].waitForExistence(timeout: 15))
        let ids = ["reader.contents", "reader.search", "reader.notes", "reader.preferences"]
        let positions = ids.map { app.buttons[$0].frame.midX }
        XCTAssertEqual(positions, positions.sorted())
        let listen = app.buttons["reader.startListening"]
        XCTAssertTrue(listen.waitForExistence(timeout: 5), "听书应在底栏中间")
        checkReaderMenuClearance(in: app)
        let controls = app.scrollViews["reader.tools"]
        XCTAssertLessThanOrEqual(controls.frame.height, 135, "折叠底栏应为正文留出更多空间")
        let book = app.staticTexts["reader.bookPercent"], chapter = app.staticTexts["reader.chapterPercent"]
        XCTAssertTrue(controls.frame.contains(book.frame))
        XCTAssertTrue(controls.frame.contains(chapter.frame))
        XCTAssertLessThan(book.frame.midX, chapter.frame.midX)
        XCTAssertLessThan(chapter.frame.maxY, app.buttons["reader.nextChapter"].frame.minY)
        XCTAssertLessThan(app.buttons["reader.nextChapter"].frame.maxY, listen.frame.minY)
        let listenX = listen.frame.midX
        XCTAssertLessThan(app.buttons["reader.search"].frame.midX, listenX)
        XCTAssertGreaterThan(app.buttons["reader.notes"].frame.midX, listenX)
        assertMinimumTapHeight(listen)
        startReaderListening(in: app)
        // 示例长句横跨两页，固定声音光标再比较实际文字，排除换页恰好发生在点击期间。
        let toggle = app.buttons["reader.toggle"]
        waitForReadingCondition({ toggle.label.contains("暂停") && toggle.value as? String == "跟读高亮" }, "从原文启动就应高亮")
        toggle.tap()
        waitForReadingCondition({ toggle.label.contains("继续") }, "暂停以排除自然翻页")
        let withMenu = try captureReaderLayout { self.nativeLayout(in: app) }
        let window = app.scrollViews["reader.pageWindow"]
        let windowFrame = window.frame
        XCTAssertGreaterThan(windowFrame.maxY, controls.frame.minY, "听书菜单应覆盖纸面，不再挤压正文")
        setReadingTools(false, in: app, frame: withMenu.viewport)
        let withoutMenu = try captureReaderLayout { self.nativeLayout(in: app) }
        XCTAssertTrue(withoutMenu.nearlyEquals(withMenu), "听书菜单收起前后，实际文字和位置必须相同")
        XCTAssertEqual(window.frame, windowFrame, "菜单不得改变听书正文的滚动窗口")
        waitForReadingCondition({
            guard let layout = self.nativeLayout(in: app) else { return false }
            return layout.viewport.maxY <= app.buttons["reader.toggle"].frame.minY
        }, "朗读快捷条出现时正文视口必须完整位于快捷条上方")
        let toggleFrame = toggle.frame
        for _ in 0..<3 {
            if toggle.label.contains("暂停") { toggle.tap(); waitForReadingCondition({ toggle.label.contains("继续") }, "暂停应已生效") }
            XCTAssertTrue(toggle.waitForExistence(timeout: 2), "暂停后快捷条必须保持，后续点击不能穿透正文")
            XCTAssertEqual(toggle.frame, toggleFrame, "暂停与继续不能移动快捷条")
            toggle.tap()
            waitForReadingCondition({ toggle.label.contains("暂停") }, "继续播放应已生效")
            XCTAssertTrue(app.staticTexts["跟随朗读"].waitForExistence(timeout: 5),
                          "连续暂停与继续后仍应保持跟随朗读及原文高亮")
            XCTAssertEqual(toggle.frame, toggleFrame)
        }
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        XCTAssertTrue(app.buttons["reader.back"].isHittable)
        XCTAssertEqual(window.frame, windowFrame, "再次展开菜单不得把正文上推")
        XCTAssertFalse(app.buttons["player.toggle"].exists, "辅助听书启动后应留在正文")
        if app.buttons["reader.toggle"].label.contains("暂停") { app.buttons["reader.toggle"].tap() }
        app.buttons["reader.collapseListening"].tap()
        for (index, id) in ids.enumerated() {
            XCTAssertEqual(app.buttons[id].frame.midX, positions[index], accuracy: 1, "播放状态不能改变功能键的位置")
        }
        XCTAssertEqual(app.buttons["reader.openPlayer"].frame.midX, listenX, accuracy: 1, "听书键位置不能因状态改变")
        app.buttons["reader.nextChapter"].tap()
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "2 / 2" }, "章节导航应已完成")
        XCTAssertFalse(app.buttons["reader.nextChapter"].isEnabled)
        showActiveListeningMenu(in: app)
        XCTAssertEqual(app.buttons.matching(identifier: "reader.expandPlayer").count, 1)
        XCTAssertTrue(app.buttons["reader.toggle"].label.contains("继续"), "展开和收起不能改变播放状态")
        app.buttons["reader.expandPlayer"].tap()
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["player.currentChapter"].label, "第 1 / 2 章", "阅读翻章不能改变听书章节")
        XCTAssertTrue(app.buttons["player.toggle"].label.contains("继续"), "展开听书页不能擅自恢复播放")
        let listeningProgress = app.descendants(matching: .any)["player.sentence-progress"]
        let oldListeningPosition = listeningProgress.value as? String
        app.buttons["player.nextSentence"].tap()
        XCTAssertTrue(waitForValueChange(of: listeningProgress, from: oldListeningPosition), "应实际触发一次音频进度回写")
        XCTAssertTrue(app.buttons["player.toggle"].label.contains("继续"))
        app.buttons["player.collapse"].tap()
        app.buttons["reader.collapseListening"].tap()
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2", "音频进度回调不能覆盖眼前的阅读位置")
        showActiveListeningMenu(in: app)
        app.buttons["reader.toggle"].tap()
        waitForReadingCondition({ app.buttons["reader.toggle"].label.contains("暂停") }, "继续声音应已生效")
        app.buttons["reader.collapseListening"].tap()
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2", "继续声音也不能擅自开启跟随")
        showActiveListeningMenu(in: app)
        app.buttons["reader.toggle"].tap()
        app.buttons["reader.back"].tap()
        // 退出阅读器回到书房根页，重开走正在读大卡（原 continue.reading 已随 Now 页删除）。
        XCTAssertTrue(app.buttons["study.heroContinue"].waitForExistence(timeout: 5))
        app.buttons["study.heroContinue"].tap()
        XCTAssertTrue(app.buttons["reader.contents"].waitForExistence(timeout: 5))
        // 新规则：听书断点比阅读断点新时，重开恢复到朗读记忆位置（displayProgress 取新者）。
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "1 / 2" }, "退出重开应恢复较新的听书断点")
        showActiveListeningMenu(in: app)
        app.buttons["reader.returnToSpeech"].tap()
        app.buttons["reader.collapseListening"].tap()
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2")
        screenshot(app, "阅读优先-固定阅读工具与独立听书进度")
    }

    func testOriginalReaderKeepsFollowingThroughRepeatedPlaybackToggles() throws {
        let app = launch("reader-original", original: true)
        let web = epubWeb(in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        startReaderListening(in: app)
        let toggle = app.buttons["reader.toggle"], follow = app.buttons["reader.returnToSpeech"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let frame = toggle.frame
        for _ in 0..<3 {
            waitForReadingCondition({ follow.value as? String == "跟读高亮" }, "EPUB 正文应有句级跟读高亮")
            if toggle.label.contains("暂停") { toggle.tap() }
            waitForReadingCondition({ toggle.label.contains("继续") && follow.value as? String == "无跟读高亮" }, "暂停应清除 TTS 高亮")
            XCTAssertEqual(toggle.frame, frame)
            toggle.tap()
            waitForReadingCondition({ toggle.label.contains("暂停") && follow.value as? String == "跟读高亮" }, "继续应恢复 TTS 高亮")
            XCTAssertEqual(toggle.frame, frame)
        }
        toggle.tap()
        waitForReadingCondition({ toggle.label.contains("继续") && follow.value as? String == "无跟读高亮" }, "暂停应完成")
        app.buttons["reader.collapseListening"].tap()
        openEPUBChapter("第二章 · 安静的回声", in: app)
        waitForOriginalChapter("第二章 · 安静的回声", in: web, app: app)
        showActiveListeningMenu(in: app)
        app.buttons["reader.returnToSpeech"].tap()
        waitForReadingCondition({ app.staticTexts["reader.currentTitle"].label == "第一章 · 纸上的风景" }, "阅读跳章不应 seek 声音，回到朗读仍应在第一章")
        XCTAssertFalse(app.buttons["player.toggle"].exists)
    }

    func testReaderListeningResumesSavedPositionWithoutMovingReadingChapter() {
        let app = launch("reader")
        startReaderListening(in: app)
        let toggle = app.buttons["reader.toggle"]
        if toggle.label.contains("暂停") { toggle.tap() }
        waitForReadingCondition({ toggle.label.contains("继续") }, "先暂停，以便保持第一章的听书位置")
        app.buttons["reader.listeningRate"].tap()
        let rate = app.buttons["player.rate.1.25"]
        XCTAssertTrue(rate.waitForExistence(timeout: 5))
        rate.tap()
        waitForReadingCondition({ toggle.isHittable && toggle.label.contains("继续") }, "修改语速不应继续播放")
        app.buttons["reader.collapseListening"].tap()
        app.buttons["reader.nextChapter"].tap()
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "2 / 2" }, "阅读位置应在第二章")
        showActiveListeningMenu(in: app)
        endReaderListening(in: app)
        let resume = app.buttons["reader.playListening"]
        XCTAssertEqual(resume.label, "继续听")
        XCTAssertTrue(app.buttons["reader.playFromCurrent"].isHittable)
        XCTAssertTrue(app.staticTexts["reader.listeningPosition"].label.contains("上次听到第 1 章"))
        resume.tap()
        waitForReadingCondition({ toggle.label.contains("暂停") && app.staticTexts["reader.listeningPosition"].label.contains("第 1 章") },
                                "续听应使用第一章独立断点")
        app.buttons["reader.collapseListening"].tap()
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
    }

    func testReaderNotesAndSearchOpenWithoutStartingAudio() {
        let app = launch("reader")
        XCTAssertTrue(app.buttons["reader.notes"].waitForExistence(timeout: 15))
        openReaderNotesAndReturn(in: app)
        XCTAssertFalse(app.buttons["reader.toggle"].exists)
        let search = app.buttons["reader.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        let field = app.searchFields["搜索章节与全文"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable, "激活搜索后应直接显示可输入的搜索框")
        XCTAssertTrue(app.buttons["章节"].isSelected, "书内搜索应打开章节与全文结果")
        field.tap()
        field.typeText("第二章")
        XCTAssertTrue(app.staticTexts["reader.searchResultCount"].waitForExistence(timeout: 5))
        // 搜索态收起页首介绍与分栏，首条结果直接落在键盘上方；避免对被键盘覆盖的列表做 swipeUp 误触键盘。
        let chapter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "02、第二章")).firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        waitForReadingCondition({ chapter.isHittable }, "搜索结果完成布局后应能直接点击")
        screenshot(app, "阅读优先-书内搜索结果")
        chapter.tap()
        XCTAssertTrue(app.buttons["reader.notes"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
        XCTAssertFalse(app.buttons["reader.toggle"].exists, "阅读搜索与摘记不应开启声音")
        screenshot(app, "阅读优先-摘记直达与书内搜索")
    }

    func testReaderDayNightAndSearchAreOnTopBarAndMoreIsShort() {
        let app = launch("reader")
        XCTAssertTrue(app.buttons["reader.dayNight"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["reader.search"].isHittable)
        XCTAssertTrue(app.buttons["reader.bookmark"].isHittable)
        app.buttons["reader.dayNight"].tap()
        XCTAssertTrue(app.buttons["reader.dayNight"].waitForExistence(timeout: 5))
        openReaderMorePanel(app, expect: "reader.export")
        XCTAssertTrue(app.buttons["reader.export"].exists)
        screenshot(app, "功能键-顶栏日夜搜索与瘦身更多")
    }

    func testShelfViewOptionsPanelFiltersSortsAndProtectsDeletion() {
        let app = launch("shelf")
        let options = app.buttons["shelf.viewOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        reveal(options, in: app)
        XCTAssertEqual(app.buttons.matching(identifier: "import.book").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "shelf.search").count, 1)
        let search = app.buttons["shelf.search"]
        let add = app.buttons["import.book"]
        let account = app.buttons["study.openProfile"]
        XCTAssertTrue(search.isHittable && add.isHittable && account.isHittable)
        XCTAssertEqual(search.frame.midY, add.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(search.frame.midY, account.frame.maxY)
        assertMinimumTapHeight(search)
        assertMinimumTapHeight(add)
        options.tap()
        let pending = app.buttons["shelf.filter.pending"].firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 15))
        pending.tap()
        let clear = app.buttons["shelf.clearFilters"]
        XCTAssertTrue(clear.waitForExistence(timeout: 15))
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 15), "清除后应恢复全部状态与分类")
        let sort = app.buttons["shelf.sort.title"].firstMatch
        sort.tap()
        waitForReadingCondition({ sort.exists && sort.isSelected }, "应已按书名排序")
        let grid = app.buttons["shelf.layout.grid"]
        grid.tap()
        waitForReadingCondition({ grid.exists && grid.isSelected }, "应已切换至封面网格")
        let close = app.buttons["sheet.close"].firstMatch
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 20), "书架视图选项面板应已关闭")
        reveal(options, in: app)
        waitForReadingCondition({ options.exists && options.isHittable }, "应回到书库并完成布局", timeout: 20)
        let book = app.buttons["book.detail.ui-long"]
        reveal(book, in: app)
        XCTAssertTrue(book.waitForExistence(timeout: 20), "关闭视图选项后网格应保留这本书")
        screenshot(app, "功能键-书架视图选项面板")
        let organize = app.buttons["shelf.organize"]
        reveal(organize, in: app)
        organize.tap()
        XCTAssertFalse(app.buttons["shelf.delete"].isEnabled)
        app.buttons["shelf.selectAll"].tap()
        XCTAssertTrue(app.buttons["shelf.move"].isEnabled)
        app.buttons["shelf.delete"].tap()
        XCTAssertTrue(app.buttons["删除本机副本"].waitForExistence(timeout: 5))
        cancelConfirmation(in: app, confirming: "删除本机副本")
        let finish = app.buttons["shelf.finishOrganizing"]
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 15), "应已退出整理模式")
        reveal(book, in: app)
        XCTAssertTrue(book.waitForExistence(timeout: 20), "取消删除应保留书籍")
    }

    func testShelfGroupShowsOneSetOfBrowseActions() {
        let app = launch("shelf-group")
        let groups = app.buttons["分组"]
        reveal(groups, in: app)
        groups.tap()
        let folder = app.buttons["shelf.group.测试分组"]
        reveal(folder, in: app)
        folder.tap()
        XCTAssertTrue(app.navigationBars["测试分组"].waitForExistence(timeout: 5))
        let options = app.buttons["shelf.viewOptions"]
        reveal(options, in: app)
        for id in ["import.book", "shelf.organize", "shelf.viewOptions"] {
            XCTAssertEqual(app.buttons.matching(identifier: id).count, 1, "分组内每个书架入口应只出现一次")
        }
        options.tap()
        XCTAssertTrue(app.buttons["shelf.filter.all"].waitForExistence(timeout: 5))
    }

    func testPlayerToolsAreDirectAndPreservePausedState() throws {
        let app = launch("player")
        XCTAssertTrue(app.buttons["player.voice"].waitForExistence(timeout: 15))
        let ids = ["player.contents", "player.rate", "player.voice", "player.sleep"]
        let positions = ids.map { app.buttons[$0].frame.midX }
        XCTAssertEqual(positions, positions.sorted())
        for id in ids { XCTAssertTrue(app.buttons[id].isHittable) }
        let output = app.buttons["voice.audioOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 5))
        let original = app.buttons["player.backToReader"]
        XCTAssertTrue(output.isHittable && original.isHittable)
        XCTAssertLessThan(output.frame.midY, original.frame.midY)
        XCTAssertLessThan(app.buttons["player.rate"].frame.midX, original.frame.midX)
        XCTAssertLessThan(original.frame.midX, app.buttons["player.voice"].frame.midX)
        assertMinimumTapHeight(original)
        XCTAssertTrue(app.buttons["player.toggle"].label.contains("继续"))
        app.buttons["player.rate"].tap()
        XCTAssertTrue(app.buttons["player.rate.1.25"].waitForExistence(timeout: 5))
        app.buttons["player.rate.1.25"].tap()
        XCTAssertTrue(app.buttons["player.toggle"].label.contains("继续"))
        app.buttons["player.sleep"].tap()
        XCTAssertTrue(app.buttons["player.sleep.15"].waitForExistence(timeout: 5))
        app.buttons["player.sleep.15"].tap()
        XCTAssertTrue((app.buttons["player.sleep"].value as? String)?.contains("15") == true)
        app.buttons["player.sleep"].tap()
        app.buttons["player.sleep.off"].tap()
        XCTAssertEqual(app.buttons["player.sleep"].value as? String, "未开启")
        XCTAssertTrue(app.buttons["player.toggle"].label.contains("继续"))
        screenshot(app, "功能键-听书工具排与语速定时面板")
    }

    func testMiniPlayerOnlyExpandsAndTogglesAndEndNeedsConfirmation() {
        let app = launch("player")
        XCTAssertTrue(app.buttons["player.collapse"].waitForExistence(timeout: 15))
        app.buttons["player.collapse"].tap()
        XCTAssertTrue(app.buttons["miniPlayer.open"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["miniPlayer.toggle"].label.contains("继续"))
        XCTAssertFalse(app.buttons["下一句"].exists)
        screenshot(app, "功能键-精简迷你播放器")
        app.buttons["miniPlayer.open"].tap()
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["player.toggle"].label.contains("继续"))
        // 更多菜单行与确认按钮同标签「结束听书」：用谓词排除 player.endListening，
        // 并等确认按钮真正可点后再 tap，避免误点仍在退场的菜单行（Xcode Cloud #174）。
        let endListening = app.buttons["player.endListening"]
        let confirmEnd = app.buttons.element(matching: NSPredicate(
            format: "label == %@ AND identifier != %@", "结束听书", "player.endListening"
        ))
        app.buttons["player.more"].tap()
        endListening.tap()
        waitForReadingCondition({ confirmEnd.exists && confirmEnd.isHittable }, "应显示可点按的结束听书确认框")
        cancelConfirmation(in: app, confirming: "结束听书")
        waitForReadingCondition({ app.buttons["player.toggle"].isHittable }, "取消结束听书后播放键应仍可点按")
        app.buttons["player.more"].tap()
        endListening.tap()
        waitForReadingCondition({ confirmEnd.exists && confirmEnd.isHittable }, "应再次显示可点按的结束听书确认框")
        confirmEnd.tap()
        waitForReadingCondition({ !confirmEnd.exists }, "确认后确认框应关闭")
        XCTAssertTrue(app.buttons["shelf.organize"].waitForExistence(timeout: 5), "结束听书后应回到书库根页面（旧页签已删除）")
        waitForReadingCondition({ !app.buttons["miniPlayer.open"].exists }, "确认结束听书后，迷你播放器应消失")
    }

    func testLargestTypeReaderToolsCanScrollWithoutLosingBackButton() {
        let app = launch("reader", largeType: true)
        XCTAssertTrue(app.buttons["reader.back"].waitForExistence(timeout: 15))
        checkReaderMenuClearance(in: app)
        let tools = app.scrollViews["reader.tools"]
        for id in ["reader.contents", "reader.preferences", "reader.notes", "reader.startListening"] {
            let button = app.buttons[id]
            for _ in 0..<5 {
                let visible = tools.frame.intersection(app.frame)
                if button.isHittable && visible.contains(button.frame) { break }
                let top = tools.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.18))
                let bottom = tools.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.82))
                if button.exists && button.frame.midY < visible.midY {
                    top.press(forDuration: 0.05, thenDragTo: bottom)
                } else {
                    bottom.press(forDuration: 0.05, thenDragTo: top)
                }
            }
            XCTAssertTrue(button.isHittable)
            let visible = tools.frame.intersection(app.frame)
            XCTAssertTrue(visible.contains(button.frame), "滚动后工具按钮 \(id) 必须完整露出：\(button.frame) 超出 \(visible)")
            XCTAssertTrue(app.buttons["reader.back"].isHittable)
            assertMinimumTapHeight(button)
            // 大字号下保留至少 16pt 水平边距。
            XCTAssertGreaterThanOrEqual(button.frame.minX, 16)
            XCTAssertLessThanOrEqual(button.frame.maxX, app.frame.maxX - 16, "大字号不能把工具面板撑出水平边距")
        }
        XCTAssertLessThanOrEqual(app.buttons["reader.bookmark"].frame.maxX, app.frame.maxX - 12)
        screenshot(app, "功能键-最大字号阅读工具")
        XCTAssertTrue(app.buttons["reader.dayNight"].isHittable)
        app.buttons["reader.dayNight"].tap()
    }

    func testMarginProfileAndReadingStatsRemainAvailable() {
        let app = launch("stats")
        let settings = app.buttons["profile.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        // 「我的」在新结构里不用系统导航栏：StatsView(ji) 自绘页眉（构建 135 起 ji 版隐藏系统导航栏、
        // 无系统返回箭头），目的地标志是页眉的「我的」标题与它专属的返回按钮 study.profileBack，
        // app.navigationBars["我的"] 在此结构下不存在，原断言落点错误。
        XCTAssertTrue(app.staticTexts["我的"].exists, "当前目的地应是「我的」（旧页签已删除）")
        XCTAssertTrue(app.buttons["study.profileBack"].exists, "「我的」页眉应带返回书库的按钮")
        let statistics = app.buttons["profile.stats"]
        XCTAssertTrue(statistics.isHittable)
        statistics.tap()
        let back = app.buttons["profile.statsBack"]
        waitForReadingCondition({ back.exists && back.isHittable }, "阅读足迹页应提供可见的返回按钮")
        let day = app.buttons["按日查看"]
        XCTAssertTrue(day.waitForExistence(timeout: 15))
        XCTAssertTrue(day.isSelected)
        XCTAssertTrue(app.buttons["stats.export"].isHittable)
        screenshot(app, "听页-阅读足迹")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 15))
        waitForReadingCondition({ settings.exists && settings.isHittable }, "应返回带设置入口的「我的」页")
    }

    func testVoiceProviderSettingsKeepDraftsUntilSave() {
        let app = launch("settings")
        let entry = app.buttons["profile.voice"]
        let navigation = app.navigationBars["声音与朗读"]
        func openSettings() {
            reveal(entry, in: app)
            entry.tap()
            XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        }
        func selectProvider(_ name: String) {
            let picker = app.buttons["voice.provider"].firstMatch
            reveal(picker, in: app)
            picker.tap()
            let option = app.buttons[name].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }

        openSettings()
        selectProvider("Microsoft Azure")
        let region = app.textFields["voice.azure.region"]
        reveal(region, in: app)
        region.tap()
        region.typeText("westus")
        selectProvider("系统声音 · 离线")
        XCTAssertTrue(region.waitForNonExistence(timeout: 5))
        selectProvider("Microsoft Azure")
        XCTAssertTrue(region.waitForExistence(timeout: 5))
        XCTAssertEqual(region.value as? String, "westus")
        let cancel = app.buttons["voice.cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(navigation.waitForNonExistence(timeout: 10))

        openSettings()
        selectProvider("Microsoft Azure")
        XCTAssertTrue(region.waitForExistence(timeout: 5))
        XCTAssertNotEqual(region.value as? String, "westus")
    }

    func testAppThemePickerSwitchesEveryTheme() {
        let app = launch("settings")
        let settings = app.navigationBars["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        let firstTheme = app.buttons["appearance.theme.terracotta"]
        XCTAssertTrue(app.buttons["profile.reading"].isHittable)
        XCTAssertTrue(app.buttons["profile.voice"].isHittable)
        reveal(firstTheme, in: app)
        XCTAssertTrue(firstTheme.isSelected)
        let themes = [("terracotta", "宣纸朱印"), ("moss", "竹影青瓷"), ("press", "墨白"), ("night", "夜读灯"),
                      ("paperEdit", "吉维尼睡莲"), ("distantPeaks", "香榭香氛"), ("swissGrid", "蔚蓝海岸"), ("soundField", "歌剧魅影"),
                      ("parisLove", "蒙马特画室"), ("leftBankCafe", "晨间面包坊"), ("seineNight", "国庆烟火"), ("provenceHoliday", "诺曼底海风"),
                      ("mangaShonen", "机甲出击"), ("mangaShojo", "魔法少女"), ("mangaNoir", "赛博霓虹"), ("mangaPop", "四格日常")]
        XCTAssertEqual(themes.count, 16)
        for (theme, name) in themes {
            let option = app.buttons.matching(identifier: "appearance.theme.\(theme)").firstMatch
            reveal(option, in: app)
            XCTAssertTrue(option.label.contains(name), option.label)
            // A theme change recreates the whole view tree (.id) and may force the
            // window dark; always re-query by identifier, never a stale snapshot.
            let selected = tapOptionUntilSelected("appearance.theme.\(theme)", in: app, landmark: settings)
            if !selected {
                XCTFail("选择主题后应留在设置，并标记当前主题: \(name); 主题按钮状态: \(themeButtonStates(app))", file: #filePath, line: #line)
            }
            reveal(option, in: app)
            screenshot(app, "听页-主题-\(name)")
        }
    }

    func testSeineNightForcesDarkAndOtherFrenchThemesRestoreAppearanceChoices() {
        let app = launch("settings")
        let navigation = app.navigationBars["设置"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 20))
        XCTAssertTrue(tapOptionUntilSelected("appearance.theme.seineNight", in: app, landmark: navigation))
        let dark = app.buttons["appearance.dark"].firstMatch
        reveal(dark, in: app)
        XCTAssertFalse(dark.isEnabled, "国庆烟火必须锁定深色界面")
        screenshot(app, "巴黎贴纸-国庆烟火-强制深色")
        XCTAssertTrue(tapOptionUntilSelected("appearance.theme.provenceHoliday", in: app, landmark: navigation))
        reveal(dark, in: app)
        XCTAssertTrue(dark.isEnabled, "切到诺曼底海风后应恢复明暗模式选择")
    }

    func testEightEditionsRetainShelfActionsThroughSettings() {
        let app = launch("shelf")
        for id in ["paperEdit", "distantPeaks", "swissGrid", "soundField", "parisLove", "leftBankCafe", "seineNight", "provenceHoliday"] {
            selectEditionFromShelf(id, in: app)
            let add = app.buttons["import.book"]
            XCTAssertTrue(add.waitForExistence(timeout: 10), "\(id) · 应提供添书入口")
            XCTAssertTrue(add.isEnabled)
            assertMinimumTapHeight(add)
            // Tap the visible control and validate the resulting sheet. XCTest can
            // report an offscreen hit point for the safe-area inset after navigation.
            let screen = app.frame
            let center = CGPoint(x: add.frame.midX, y: add.frame.midY)
            XCTAssertTrue(screen.contains(center), "\(id) · 添书应显示在屏幕内")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: center.x - screen.minX, dy: center.y - screen.minY
            )).tap()
            let importHub = app.navigationBars["添加书籍"]
            XCTAssertTrue(importHub.waitForExistence(timeout: 10), "\(id) · 添书应打开导入面板")
            importHub.buttons["完成"].tap()
            XCTAssertTrue(importHub.waitForNonExistence(timeout: 10))
            for key in ["shelf.search", "study.heroContinue", "study.heroListen"] {
                let button = app.buttons[key]
                reveal(button, in: app)
                waitForReadingCondition({ button.exists && button.isHittable }, "\(id) · \(key)")
                assertMinimumTapHeight(button)
            }
            screenshot(app, "书房-\(id)")
        }
    }

    func testCoverlessBooksUseThemeLayoutAfterManualList() {
        let app = launch("shelf")
        selectEditionFromShelf("distantPeaks", in: app)
        let options = app.buttons["shelf.viewOptions"].firstMatch
        let shelf = app.scrollViews["shelf.content"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 10))
        let viewport = shelf.frame.intersection(app.frame)
        let bottom = min(viewport.maxY, app.buttons["shelf.search"].frame.minY)
        reveal(options, in: app, viewport: CGRect(x: viewport.minX, y: viewport.minY,
                                                    width: viewport.width, height: bottom - viewport.minY))
        options.tap()
        let automatic = app.buttons["shelf.layout.theme"]
        reveal(automatic, in: app)
        XCTAssertTrue(app.buttons["shelf.layout.list"].isSelected)
        automatic.tap()
        waitForReadingCondition({ automatic.isSelected }, "应可从手选列表恢复主题布局")
        let close = app.buttons["sheet.close"].firstMatch
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "shelf.coverGrid").firstMatch.waitForExistence(timeout: 10),
                      "v33 浪漫主义四套精品主题统一使用封面网格")
        let book = app.buttons["book.ui-long"]
        reveal(book, in: app)
        XCTAssertTrue(book.label.contains("一本用来检查长标题和阅读体验的书"))
        XCTAssertTrue(app.buttons["book.detail.ui-long"].exists)
        screenshot(app, "香榭香氛-无封面色块")
        selectEditionFromShelf("swissGrid", in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "shelf.coverGrid").firstMatch.waitForExistence(timeout: 10),
                      "蔚蓝海岸同样使用封面网格")
        let scroller = shelf.frame.intersection(app.frame)
        let visibleBottom = min(scroller.maxY, app.buttons["shelf.search"].frame.minY)
        let visibleShelf = CGRect(x: scroller.minX, y: scroller.minY,
                                  width: scroller.width, height: visibleBottom - scroller.minY)
        reveal(book, in: app, viewport: visibleShelf, requireCenter: true)
        XCTAssertTrue(app.buttons["book.detail.ui-long"].exists)
        screenshot(app, "蔚蓝海岸-无封面书卡")
        let frame = book.frame
        let window = app.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: frame.midX - window.minX, dy: frame.midY - window.minY
        )).tap()
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "点按蔚蓝海岸书卡应打开正文")
    }

    func testCollectionThemeCanSwitchAppearanceAtLargestType() {
        let app = launch("settings", largeType: true)
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 20))
        let paperEdit = app.buttons.matching(identifier: "appearance.theme.paperEdit").firstMatch
        let peaks = app.buttons.matching(identifier: "appearance.theme.distantPeaks").firstMatch
        reveal(paperEdit, in: app)
        XCTAssertTrue(paperEdit.label.contains("吉维尼睡莲"))
        XCTAssertTrue(peaks.exists)
        XCTAssertGreaterThan(peaks.frame.midY, paperEdit.frame.midY, "辅助功能字号下应纵向排列主题选项")
        assertMinimumTapHeight(paperEdit)
        let settingsBar = app.navigationBars["设置"]
        XCTAssertTrue(tapOptionUntilSelected("appearance.theme.paperEdit", in: app, landmark: settingsBar), "吉维尼睡莲应读作当前所选主题")

        let day = app.buttons.matching(identifier: "appearance.light").firstMatch
        let night = app.buttons.matching(identifier: "appearance.dark").firstMatch
        reveal(night, in: app)
        XCTAssertTrue(day.isSelected)
        XCTAssertTrue(tapOptionUntilSelected("appearance.dark", in: app, landmark: settingsBar), "精品主题应支持夜间外观")
        reveal(paperEdit, in: app)
        XCTAssertTrue(paperEdit.isSelected, "切换夜间外观应保留主题并明确标记选中状态")
        screenshot(app, "听页-吉维尼睡莲-夜间最大字号")
        reveal(day, in: app)
        XCTAssertTrue(tapOptionUntilSelected("appearance.light", in: app, landmark: settingsBar), "精品主题应可切回日间外观")
    }

    func testMarginAppearanceKeepsReadingTypographyIndependent() {
        let app = launch("shelf")
        let settings = app.buttons["study.openSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        reveal(app.buttons["appearance.light"], in: app)
        waitForReadingCondition({ app.buttons["appearance.light"].isSelected }, "初始应处于浅色外观")
        app.buttons["appearance.dark"].tap()
        waitForReadingCondition({ app.buttons["appearance.dark"].isSelected }, "深色外观选择应在界面更新后生效")
        screenshot(app, "听页-夜间外观选择")
        let reading = app.buttons["profile.reading"]
        reveal(reading, in: app)
        reading.tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        revealTypographyControl(app.buttons["系统字体"], in: app)
        XCTAssertTrue(app.buttons["系统字体"].isSelected, "外观切换不能改变正文的独立字体偏好")
        screenshot(app, "听页-夜间阅读排版")
        let paper = app.buttons["reader.paper.moss"]
        revealTypographyControl(paper, in: app)
        paper.tap()
        waitForReadingCondition({ paper.isSelected }, "竹影青瓷应保存为当前纸色")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        reveal(app.buttons["appearance.dark"], in: app)
        XCTAssertTrue(app.buttons["appearance.dark"].isSelected)
        app.buttons["appearance.light"].tap()
        waitForReadingCondition({ app.buttons["appearance.light"].isSelected }, "浅色外观选择应在界面更新后生效")
        reveal(reading, in: app)
        reading.tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        revealTypographyControl(app.buttons["reader.paper.moss"], in: app)
        XCTAssertTrue(app.buttons["reader.paper.moss"].isSelected, "全局外观切换不能重置独立选择的纸色")
        revealTypographyControl(app.buttons["系统字体"], in: app)
        XCTAssertTrue(app.buttons["系统字体"].isSelected, "日夜切换不能改变正文字体")
    }

    func testTXTPremiumThemePreservesManualTypographyAndChapter() {
        let app = launch("reader")
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "纯文本应完成排版")
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        app.buttons["reader.nextChapter"].tap()
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "2 / 2" }, "先留下第二章断点")
        let fontSize = saveManualReadingPreferences(in: app)
        app.buttons["reader.back"].tap()
        selectEditionFromShelf("parisLove", in: app)
        let resume = app.buttons["study.heroContinue"]
        reveal(resume, in: app)
        resume.tap()
        waitForReadingCondition({ self.nativeLayout(in: app) != nil }, "从书房应重开同一本 TXT")
        setReadingTools(true, in: app, frame: nativeLayout(in: app)?.viewport ?? app.frame)
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "2 / 2" }, "蒙马特画室应恢复已保存的章节")
        assertManualReadingPreferences(fontSize, in: app)
    }

    func testReflowableEPUBPremiumThemePreservesManualTypographyAndChapter() {
        let app = launch("reader-original", original: true)
        let web = epubWeb(in: app)
        let title = "第二章 · 安静的回声"
        openEPUBChapter(title, in: app)
        waitForOriginalChapter(title, in: web, app: app)
        let fontSize = saveManualReadingPreferences(in: app)
        waitForOriginalChapter(title, in: web, app: app)
        app.buttons["reader.back"].tap()
        selectEditionFromShelf("provenceHoliday", in: app)
        let resume = app.buttons["study.heroContinue"]
        reveal(resume, in: app)
        resume.tap()
        let reopened = epubWeb(in: app)
        waitForOriginalChapter(title, in: reopened, app: app)
        waitForReadingCondition({ app.staticTexts["reader.currentTitle"].label == title }, "诺曼底海风应恢复已保存的 EPUB 章节")
        assertManualReadingPreferences(fontSize, in: app)
    }

    func testSoundFieldPlayerKeepsHighlightAndTransportTogether() {
        let app = launch("player")
        let collapse = app.buttons["player.collapse"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 15))
        collapse.tap()
        selectEditionFromShelf("soundField", in: app)
        let miniPlayer = app.buttons["miniPlayer.open"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        miniPlayer.tap()

        let toggle = app.buttons["player.toggle"]
        let current = app.staticTexts["player.currentSentence"]
        let scrubber = app.descendants(matching: .any)["player.sentence-progress"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.label.contains("继续朗读"))
        let firstSentence = current.label
        let firstProgress = scrubber.value as? String
        app.buttons["player.nextSentence"].tap()
        XCTAssertTrue(waitForValueChange(of: scrubber, from: firstProgress))
        waitForReadingCondition({ current.exists && current.label != firstSentence }, "下一句应更新跟读当前句")
        app.buttons["player.previousSentence"].tap()
        waitForReadingCondition({ current.exists && current.label == firstSentence && scrubber.value as? String == firstProgress },
                                "上一句应恢复跟读文字和进度")
        XCTAssertTrue(toggle.label.contains("继续朗读"))
        toggle.tap()
        waitForReadingCondition({ toggle.label.contains("暂停朗读") }, "歌剧魅影应继续播放")
        toggle.tap()
        waitForReadingCondition({ toggle.label.contains("继续朗读") && current.exists }, "暂停后仍应保留当前句")
        screenshot(app, "精品主题-歌剧魅影-暂停跟读")
    }

    private func selectEditionFromShelf(_ id: String, in app: XCUIApplication) {
        let settings = app.buttons["study.openSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let navigation = app.navigationBars["设置"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        let option = app.buttons.matching(identifier: "appearance.theme.\(id)").firstMatch
        reveal(option, in: app)
        XCTAssertTrue(tapOptionUntilSelected("appearance.theme.\(id)", in: app, landmark: navigation), "主题应保存为当前选择")
        // 返回按钮的点按同样可能丢失，未退出设置页时重试，避免在设置页上断言书房按钮。
        var dismissed = false
        for _ in 1...3 {
            if navigation.exists { navigation.buttons.firstMatch.tap() }
            dismissed = navigation.waitForNonExistence(timeout: 10)
            if dismissed { break }
        }
        XCTAssertTrue(dismissed, "返回书库后设置页应关闭")
    }

    private func saveManualReadingPreferences(in app: XCUIApplication) -> String {
        let settings = app.buttons["reader.preferences"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 10))
        let size = app.sliders["字号"]
        let original = size.value as? String
        revealTypographyControl(app.buttons["增大字号"], in: app)
        if original == "34" { app.buttons["减小字号"].tap() }
        else { app.buttons["增大字号"].tap() }
        XCTAssertTrue(waitForValueChange(of: size, from: original), "先手动更改字号")
        let saved = size.value as? String ?? ""
        XCTAssertFalse(saved.isEmpty)
        let paper = app.buttons["reader.paper.moss"]
        revealTypographyControl(paper, in: app)
        paper.tap()
        waitForReadingCondition({ paper.isSelected }, "先手选竹影青瓷纸色")
        app.buttons["完成"].tap()
        return saved
    }

    private func assertManualReadingPreferences(_ fontSize: String, in app: XCUIApplication) {
        app.buttons["reader.preferences"].tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.sliders["字号"].value as? String, fontSize)
        let paper = app.buttons["reader.paper.moss"]
        revealTypographyControl(paper, in: app)
        XCTAssertTrue(paper.isSelected, "切换主题后应保留手选纸色")
        app.buttons["完成"].tap()
    }

    func testOriginalReaderKeepsTypographyAndContentsReachable() {
        let app = launch("reader-original", original: true)
        let web = epubWeb(in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        XCTAssertTrue(app.staticTexts["reader.bookPercent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["reader.chapterPercent"].exists)
        assertSharedReaderChrome(in: app, bookTitle: "纸上的风景")
        for id in ["reader.back", "reader.bookmark", "reader.search", "reader.dayNight", "reader.contents", "reader.preferences", "reader.notes", "reader.startListening"] {
            XCTAssertTrue(app.buttons[id].isHittable, "EPUB 统一功能键应可见可点：\(id)")
        }
        app.buttons["reader.preferences"].tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        let systemFont = app.buttons["系统字体"]
        revealTypographyControl(systemFont, in: app)
        XCTAssertTrue(systemFont.isSelected)
        revealTypographyControl(app.buttons["reader.paper.terracotta"], in: app)
        app.buttons["reader.paper.terracotta"].tap()
        waitForReadingCondition({ app.buttons["reader.paper.terracotta"].isSelected }, "宣纸朱印应在纸色网格中选中")
        app.buttons["完成"].tap()
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        openEPUBChapter("第二章 · 安静的回声", in: app)
        waitForOriginalChapter("第二章 · 安静的回声", in: web, app: app)
        app.buttons["reader.preferences"].tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        revealTypographyControl(app.buttons["reader.paper.terracotta"], in: app)
        XCTAssertTrue(app.buttons["reader.paper.terracotta"].isSelected)
        app.buttons["完成"].tap()
        app.buttons["reader.back"].tap()
        XCTAssertTrue(app.buttons["study.heroContinue"].waitForExistence(timeout: 10))
    }

    func testOriginalReaderDarkModeKeepsChapterControlsReachable() {
        let app = launch("reader-original", appearance: "dark", original: true)
        let web = epubWeb(in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        for id in ["reader.back", "reader.bookmark", "reader.contents", "reader.preferences"] { XCTAssertTrue(app.buttons[id].isHittable) }
        openEPUBChapter("第二章 · 安静的回声", in: app)
        waitForOriginalChapter("第二章 · 安静的回声", in: web, app: app)
        openEPUBChapter("第一章 · 纸上的风景", in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        screenshot(app, "EPUB-夜间目录导航")
    }

    func testOriginalReaderChromeDoesNotResizeOrMoveItsColumn() throws {
        let app = launch("reader-original", original: true)
        let web = epubWeb(in: app)
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        let capture = { self.epubLayout(in: app) }
        let first = try captureReaderLayout(capture)
        let page = app.descendants(matching: .any).matching(identifier: "reader.epubPage").firstMatch
        XCTAssertTrue(turnOriginalPage(forward: true, in: web, page: page), "必须实际翻到与首屏不同的原书页")
        waitForReadingCondition({ capture().map { $0.text != first.text } == true }, "原书下一页应完成渲染并更新页面标记", timeout: 30)
        let reading = try captureReaderLayout(capture)
        XCTAssertNotEqual(reading.text, first.text)
        for visible in [false, true, false, true] {
            setEPUBTools(visible, in: app, web: web)
            let current = try captureReaderLayout(capture)
            XCTAssertEqual(current.text, reading.text, "工具显隐不能换掉当前页文字")
            XCTAssertTrue(current.nearlyEquals(reading), "工具显隐不能移动或收缩 EPUB 正文栏")
        }
        XCTAssertTrue(turnOriginalPage(forward: false, in: web, page: page), "应能翻回原书首栏")
        waitForReadingCondition({ capture()?.text == first.text }, "原书上一页应回到起始栏")
        waitForOriginalChapter("第一章 · 纸上的风景", in: web, app: app)
        XCTAssertFalse(app.buttons["player.toggle"].exists)
    }

    func testPDFReaderKeepsReadingToolsAndNotesReachable() {
        let app = launch("reader-pdf")
        XCTAssertTrue(app.buttons["reader.notes"].waitForExistence(timeout: 15))
        assertSharedReaderChrome(in: app, bookTitle: "纸上的风景 · 原版")
        for id in ["reader.contents", "reader.preferences", "reader.notes", "reader.startListening"] {
            XCTAssertTrue(app.buttons[id].isHittable)
        }
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2")
        XCTAssertEqual(app.staticTexts["reader.bookPercent"].label, "全书 50%")
        XCTAssertFalse(app.staticTexts["reader.chapterPercent"].exists)
        openReaderNotesAndReturn(in: app)
        app.buttons["reader.contents"].tap()
        XCTAssertTrue(app.navigationBars["页面目录"].waitForExistence(timeout: 5))
        let secondPage = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "第 2 页")).firstMatch
        XCTAssertTrue(secondPage.isHittable)
        secondPage.tap()
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "2 / 2" }, "导航应打开所选 PDF 页")
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
        XCTAssertEqual(app.staticTexts["reader.bookPercent"].label, "全书 100%")
        XCTAssertFalse(app.buttons["reader.nextChapter"].isEnabled)
        XCTAssertFalse(app.buttons["player.toggle"].exists)
        screenshot(app, "阅读优先-PDF工具与摘记")

        let display = app.buttons["reader.preferences"]
        let mode = app.buttons["reader.pdfDisplayTextMode"]
        display.tap()
        XCTAssertTrue(app.navigationBars["显示设置"].waitForExistence(timeout: 5))
        mode.tap()
        waitForReadingCondition({ display.isHittable }, "文字阅读应保留阅读工具")
        display.tap()
        XCTAssertTrue(app.navigationBars["阅读排版"].waitForExistence(timeout: 5))
        mode.tap()
        waitForReadingCondition({ display.isHittable }, "切回原版应保留阅读工具")
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
        startReaderListening(in: app)
        XCTAssertFalse(app.buttons["reader.returnToSpeech"].exists, "PDF 原版可听书，但不自动切成文字模式")
        app.buttons["reader.collapseListening"].tap()
        display.tap()
        XCTAssertTrue(app.navigationBars["显示设置"].waitForExistence(timeout: 5))
        mode.tap()
        waitForReadingCondition({ display.isHittable }, "文字模式继续使用同一听书菜单")
        showActiveListeningMenu(in: app)
        XCTAssertTrue(app.buttons["reader.returnToSpeech"].exists, "PDF 文字模式可跟读")
    }

    func testScannedPDFKeepsOCROptionWithoutListening() {
        let app = launch("reader-pdf-scan")
        let ocr = app.buttons["reader.ocr"]
        XCTAssertTrue(ocr.waitForExistence(timeout: 15))
        XCTAssertTrue(ocr.isHittable)
        XCTAssertFalse(app.buttons["reader.startListening"].exists)
    }

    func testComicUsesSharedNavigationAndDisplayWithoutTextTools() {
        let app = launch("reader-comic")
        let navigation = app.buttons["reader.contents"]
        XCTAssertFalse(navigation.exists)
        XCTAssertTrue(waitForUICondition(timeout: 15, {
            if navigation.exists { return true }
            self.tapReadingCenter(in: app, frame: app.frame)
            return navigation.waitForExistence(timeout: 1)
        }), "轻点漫画页面应显示阅读工具")
        let back = app.buttons["reader.back"]
        waitForReadingCondition({ back.isHittable && navigation.isHittable },
                                "漫画顶栏和底栏应可点按（返回 \(back.frame)，导航 \(navigation.frame)）")
        assertSharedReaderChrome(in: app, bookTitle: "纸上的漫画")
        XCTAssertTrue(app.buttons["reader.bookmark"].isHittable)
        XCTAssertTrue(app.buttons["reader.ocr"].isHittable)
        XCTAssertFalse(app.buttons["reader.search"].exists)
        XCTAssertFalse(app.buttons["reader.startListening"].exists)

        navigation.tap()
        XCTAssertTrue(app.navigationBars["页面目录"].waitForExistence(timeout: 5))
        let secondPage = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "第 2 页")).firstMatch
        XCTAssertTrue(secondPage.isHittable)
        secondPage.tap()
        waitForReadingCondition({ app.staticTexts["reader.currentChapter"].label == "2 / 2" }, "导航应打开所选漫画页")

        app.buttons["reader.preferences"].tap()
        XCTAssertTrue(app.navigationBars["显示设置"].waitForExistence(timeout: 5))
        let vertical = app.buttons["上下滚动（条漫）"]
        XCTAssertTrue(vertical.isHittable)
        vertical.tap()
        XCTAssertFalse(app.sliders["字号"].exists)
        app.buttons["完成"].tap()
        waitForReadingCondition({ app.staticTexts["reader.currentTitle"].label.contains("上下滚动") },
                                "修改阅读方向后应回到同一页")
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
    }

    func testPDFReaderChromeDoesNotResizeScaleOrMoveItsPage() throws {
        let app = launch("reader-pdf")
        XCTAssertTrue(app.buttons["reader.nextChapter"].waitForExistence(timeout: 15))
        let capture = { self.pdfLayout(in: app) }
        let first = try captureReaderLayout(capture)
        app.buttons["reader.nextChapter"].tap()
        waitForReadingCondition({
            guard let page = capture()?.pdf["page"] as? NSNumber else { return false }
            return page != first.pdf["page"] as? NSNumber
        }, "PDFKit 必须实际进入另一页")
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "2 / 2")
        let reading = try captureReaderLayout(capture)
        try assertReaderChromePreservesLayout(in: app, baseline: reading, capture: capture, name: "固定正文-PDF")
        app.buttons["reader.previousChapter"].tap()
        waitForReadingCondition({ capture()?.pdf["page"] as? NSNumber == first.pdf["page"] as? NSNumber },
                                "工具开关后 PDF 应能返回原页")
        XCTAssertEqual(app.staticTexts["reader.currentChapter"].label, "1 / 2")
    }

    func testMarginDarkPlayerAndReaderKeepControlsReachable() {
        let app = launch("player", appearance: "dark")
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["player.toggle"].isHittable)
        screenshot(app, "余白-夜间听书")
        app.terminate()
        let reader = launch("reader", appearance: "dark")
        XCTAssertTrue(reader.buttons["reader.preferences"].waitForExistence(timeout: 15))
        XCTAssertTrue(reader.buttons["reader.back"].isHittable)
        XCTAssertTrue(reader.buttons["reader.contents"].isHittable)
        screenshot(reader, "余白-夜间正文")
    }

    func testLandscapePlayerKeepsPlaybackVisible() {
        addTeardownBlock { @MainActor () async throws in XCUIDevice.shared.orientation = .portrait }
        let app = launch("player")
        let toggle = app.buttons["player.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        // iOS 27.2 模拟器上单次赋值有时不会立刻落到横屏，重复施加直到设备方向变为横屏。
        let rotateUntil = Date().addingTimeInterval(8)
        while Date() < rotateUntil, !XCUIDevice.shared.orientation.isLandscape {
            XCUIDevice.shared.orientation = .landscapeLeft
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        if !XCUIDevice.shared.orientation.isLandscape {
            XCUIDevice.shared.orientation = .landscapeRight
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        }
        let controls = ["player.previousSentence", "player.toggle", "player.nextSentence"].map { app.buttons[$0] }
        // XCTest 的 App 截图坐标可能仍为竖屏。播放键的值来自播放器实际布局的宽高。
        waitForReadingCondition({
            XCUIDevice.shared.orientation.isLandscape && toggle.exists && toggle.value as? String == "横屏布局"
                && controls.allSatisfy { $0.exists && !$0.frame.isEmpty && $0.isHittable }
        }, "必须实际进入横屏布局，且播放与跳句键均可见可点", timeout: 30)
        screenshot(app, "功能键-横屏固定播放控制", wholeScreen: true)
        toggle.tap()
        // 系统语音首次准备可能较慢；放宽等待但不放宽断言，失败时留截图便于定位。
        let started = waitForUICondition(timeout: 30) { toggle.exists && toggle.label.contains("暂停朗读") }
        if !started { screenshot(app, "横屏-未能开始播放", wholeScreen: true) }
        XCTAssertTrue(started, "横屏播放键应能开始播放")
        toggle.tap()
        let paused = waitForUICondition(timeout: 30) { toggle.exists && toggle.label.contains("继续朗读") }
        if !paused { screenshot(app, "横屏-未能暂停", wholeScreen: true) }
        XCTAssertTrue(paused, "横屏播放键应能暂停")
    }
}


extension DesignFlowTests {
    private func cancelSystemBookPicker(_ app: XCUIApplication, screenshotName: String? = nil,
                                        reopen: (() -> Void)? = nil,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let filesApps = [
            XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp"),
            XCUIApplication(bundleIdentifier: "com.apple.DocumentManager"),
            XCUIApplication(bundleIdentifier: "com.apple.DocumentManagerUI"),
        ]
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let dismiss = NSPredicate(format: "label IN %@ AND identifier != %@",
                                  ["取消", "Cancel", "关闭", "Close", "完成", "Done", "Dismiss"], "sheet.close")
        let browserLabels = NSPredicate(format: "label IN %@", [
            "浏览", "瀏覽", "Browse", "最近项目", "最近項目", "Recents", "Recent", "位置", "Locations",
            "听页导入回归.txt", "文件", "Files", "iCloud 云盘", "iCloud Drive",
            "我的 iPhone", "On My iPhone", "我的 iPad", "On My iPad", "下载", "Downloads",
        ])
        let allow = NSPredicate(format: "label IN %@", ["允许", "Allow", "允许访问", "Allow Access"])

        func allowFileAccess(on surface: XCUIApplication) -> Bool {
            let button = surface.alerts.buttons.matching(allow).firstMatch
            guard button.exists && button.isHittable else { return false }
            button.tap()
            return true
        }

        func dismissButton(on surface: XCUIApplication) -> XCUIElement? {
            guard !surface.alerts.firstMatch.exists else { return nil }
            let picker = surface.descendants(matching: .any).matching(identifier: "import.documentPicker").firstMatch
            // 文件浏览器可能由远程视图承载，此时宿主的 UIKit 标识不可见。
            // 仍需要文件界面特征，避免把普通「取消」按钮误认成系统选择器。
            let hasBrowser = picker.exists
                || surface.buttons.matching(browserLabels).firstMatch.exists
                || surface.staticTexts.matching(browserLabels).firstMatch.exists
                || surface.navigationBars.matching(browserLabels).firstMatch.exists
            guard hasBrowser else { return nil }
            let buttons = surface.buttons.matching(dismiss)
            let matches = buttons.allElementsBoundByIndex
            if let found = matches.first(where: { $0.exists && $0.isHittable })
                ?? matches.first(where: { $0.exists && !$0.frame.isEmpty }) {
                return found
            }
            let navButtons = surface.navigationBars.buttons.allElementsBoundByIndex
            return navButtons.first { $0.exists && $0.isHittable && ($0.label == "取消" || $0.label == "Cancel" || $0.label == "关闭" || $0.label == "Close") }
        }

        let started = Date()
        let deadline = started.addingTimeInterval(60)
        var cancel: XCUIElement?
        var didReopen = false
        let appPicker = app.descendants(matching: .any).matching(identifier: "import.documentPicker").firstMatch
        repeat {
            if allowFileAccess(on: springboard) || allowFileAccess(on: app) {
                cancel = nil
                continue
            }
            cancel = dismissButton(on: app) ?? dismissButton(on: springboard)
            if cancel?.isHittable != true {
                // Files 可能由系统稍后启动；有可查询的进程前继续轮询。
                for files in filesApps {
                    let state = files.state
                    guard state == .runningForeground || state == .runningBackground else { continue }
                    if allowFileAccess(on: files) { cancel = nil; break }
                    else if let button = dismissButton(on: files) { cancel = button; break }
                }
            }
            if cancel?.isHittable == true { break }
            // 若系统文件选择器容器已挂在屏幕上，说明正在等待远程文件视图渲染取消按钮，切勿重开或滚动底层页面。
            if !didReopen, reopen != nil, Date().timeIntervalSince(started) >= 12, !appPicker.exists {
                didReopen = true
                reopen?()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        } while Date() < deadline
        guard let cancel, cancel.exists else {
            XCTFail("系统文件选择器应已打开，并能取消", file: file, line: line)
            return
        }
        if let screenshotName { screenshot(app, screenshotName, wholeScreen: true) }
        if cancel.isHittable {
            cancel.tap()
        } else {
            XCTAssertFalse(cancel.frame.isEmpty, "系统选择器的关闭按钮应有可点按区域", file: file, line: line)
            cancel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let profile = app.buttons["study.openProfile"]
        waitForReadingCondition({ profile.exists && profile.isHittable }, "取消文件选择后应回到书库",
                                timeout: 25, file: file, line: line)
    }

    func testSystemFilePickerPresentsFromSources() {
        let app = launch("sources-file-import")
        let single = app.buttons["sources.importFile"]
        waitForReadingCondition({ single.exists && single.isHittable }, "应能从添书面板打开单选文件入口", timeout: 25)
        let batch = app.buttons["sources.importBatch"]
        XCTAssertTrue(batch.isHittable)
        XCTAssertEqual(single.frame.midY, batch.frame.midY, accuracy: 2)
        assertMinimumTapHeight(single)
        assertMinimumTapHeight(batch)
        single.tap()
        // 单选入口与批量入口共用根选择器；首次呈现偶尔不及时，12s 后重 tap 一次（与批量用例一致）。
        // 仍要求系统选择器真正打开并能取消，不放宽验收。
        cancelSystemBookPicker(app, screenshotName: "系统单选导入-文件选择器", reopen: {
            if single.exists && single.isHittable {
                single.tap()
                return
            }
            let addBook = app.buttons["import.book"]
            if addBook.exists && addBook.isHittable {
                addBook.tap()
                if single.waitForExistence(timeout: 8), single.isHittable {
                    single.tap()
                }
            }
        })

        // 根选择器会先关闭添书面板。取消后从书库重新打开添书，验证入口可再次使用。
        let add = app.buttons["import.book"]
        revealInScrollView(add, in: app.scrollViews.firstMatch, "取消后仍可打开添书面板")
        add.tap()
        waitForReadingCondition({ single.exists && single.isHittable }, "取消后选择文件入口仍可点按")
    }

    func testBatchCancelThenSingleAndResultsRetryUseOneRootPicker() {
        let app = launch("sources-file-import")
        let batch = app.buttons["sources.importBatch"]
        XCTAssertTrue(batch.waitForExistence(timeout: 15))
        reveal(batch, in: app); batch.tap()
        cancelSystemBookPicker(app, reopen: {
            if batch.exists && batch.isHittable {
                batch.tap()
                return
            }
            let addBook = app.buttons["import.book"]
            if addBook.exists && addBook.isHittable {
                addBook.tap()
                if batch.waitForExistence(timeout: 8), batch.isHittable {
                    batch.tap()
                }
            }
        })
        let add = app.buttons["import.book"]
        XCTAssertTrue(add.waitForExistence(timeout: 10)); reveal(add, in: app); add.tap()
        let single = app.buttons["sources.importFile"]
        XCTAssertTrue(single.waitForExistence(timeout: 10)); single.tap()
        cancelSystemBookPicker(app)
        let resultApp = launch("import-results")
        let results = resultApp.buttons["import.results"]
        XCTAssertTrue(results.waitForExistence(timeout: 20)); results.tap()
        let retry = resultApp.buttons["import.retrySelection"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10)); reveal(retry, in: resultApp); retry.tap()
        cancelSystemBookPicker(resultApp)
        XCTAssertTrue(retry.waitForNonExistence(timeout: 15), "结果 sheet 应先关闭，再由根选择器接管")
        screenshot(resultApp, "结果重选-取消回书库")
    }
}

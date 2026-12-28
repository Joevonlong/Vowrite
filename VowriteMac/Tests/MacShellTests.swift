// Requires VOWRITE_DISPOSABLE_VM=1; run only in a disposable VM.
import AppKit
import XCTest
import VowriteKit
@testable import VowriteMac

@MainActor
final class MacShellTests: XCTestCase {
    func testSetupValidationAndSceneTitles() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1",
                          "ModeManager writes user settings and requires a disposable user profile")
        let manager = ModeManager.shared
        let previous = manager.currentMode
        defer { manager.select(previous) }
        var config = SplitAPIConfiguration.recommended
        config.stt = .init(provider: .custom, model: "speech", baseURL: "http://localhost:9000")
        func speechOnly() -> MacSetup { MacSetup(config: config) { $0.provider == .custom } }
        manager.select(Mode.builtinModes[0])
        XCTAssertNil(speechOnly().issue)
        XCTAssertNotNil(speechOnly().translationIssue)
        manager.select(Mode.builtinModes[1])
        XCTAssertNotNil(speechOnly().issue)
        let complete = MacSetup(config: config) { _ in true }
        XCTAssertNil(complete.issue)
        XCTAssertNil(complete.translationIssue)
        let expected = ["听写", "通顺", "邮件", "消息", "笔记", "代码注释", "指令", "翻译"]
        let modes = Mode.builtinModes
        XCTAssertEqual(modes.count, expected.count)
        for (index, mode) in modes.enumerated() {
            XCTAssertEqual(mode.macTitle, interfaceText(expected[index], mode.name))
        }
    }

    func testOnboardingWindowReuseAndDismissal() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1",
                          "AppState and onboarding UI require a disposable user profile")
        _ = NSApplication.shared
        let app = AppState()
        defer { app.hotkeyManager.unregister() }
        let presenter = OnboardingPresenter()
        let title = interfaceText("欢迎使用 Vowrite", "Welcome to Vowrite")
        func visible() -> [NSWindow] { NSApp.windows.filter { $0.title == title && $0.isVisible } }
        presenter.present(app)
        let first = visible()
        XCTAssertEqual(first.count, 1)
        presenter.present(app)
        XCTAssertEqual(visible(), first)
        first[0].close()
        XCTAssertTrue(visible().isEmpty)
        presenter.present(app)
        let reopened = visible()
        XCTAssertEqual(reopened.count, 1)
        XCTAssertNotEqual(reopened.first, first.first)
    }
}

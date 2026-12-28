// Compile with the macOS UI fixture in an isolated VM, never against a user's profile.
import AppKit
import VowriteKit

@MainActor
enum MacShellTests {
    static func check(_ app: AppState) {
        let manager = ModeManager.shared
        let previous = manager.currentMode
        defer { manager.select(previous) }
        var config = SplitAPIConfiguration.recommended
        config.stt = .init(provider: .custom, model: "speech", baseURL: "http://localhost:9000")
        func speechOnly() -> MacSetup { MacSetup(config: config) { $0.provider == .custom } }
        manager.select(Mode.builtinModes[0])
        precondition(speechOnly().issue == nil && speechOnly().translationIssue != nil)
        manager.select(Mode.builtinModes[1])
        precondition(speechOnly().issue != nil)
        let complete = MacSetup(config: config) { _ in true }
        precondition(complete.issue == nil && complete.translationIssue == nil)
        print("PASS speech only, HTTP, scene switch, separate translation")
        let expected = ["听写", "通顺", "邮件", "消息", "笔记", "代码注释", "指令", "翻译"]
        let modes = Mode.builtinModes
        precondition(modes.count == expected.count)
        for (index, mode) in modes.enumerated() {
            precondition(mode.macTitle == interfaceText(expected[index], mode.name))
        }
        let presenter = OnboardingPresenter()
        let title = interfaceText("欢迎使用 Vowrite", "Welcome to Vowrite")
        func visible() -> [NSWindow] { NSApp.windows.filter { $0.title == title && $0.isVisible } }
        presenter.present(app)
        let first = visible()
        precondition(first.count == 1)
        presenter.present(app)
        precondition(visible() == first)
        first[0].close()
        presenter.present(app)
        precondition(visible().isEmpty)
        print("PASS eight scene titles and onboarding window reuse/dismissal")
    }
}

import AppKit
import XCTest
import Carbon.HIToolbox
import VowriteKit
@testable import VowriteMac
extension MacFixUITests {
    @MainActor func testTranslationShortcutStopsOnlyTranslation() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1")
        let app = AppState()
        defer { app.hotkeyManager.unregister() }
        app.engine.state = .recording
        app.hotkeyManager.onTranslateToggle?()
        await Task.yield()
        XCTAssertTrue(app.isRecording)
        app.engine.state = .idle
        app.engine.setSessionModeOverride(try XCTUnwrap(Mode.builtinModes.first { $0.isTranslation }))
        app.engine.state = .recording
        app.hotkeyManager.onTranslateToggle?()
        await Task.yield()
        XCTAssertFalse(app.isRecording)
    }
    @MainActor private func send(_ id: UInt32, _ down: Bool) throws {
        var key = EventHotKeyID(signature: 0x564F5841, id: id)
        var ref: EventRef?
        XCTAssertEqual(CreateEvent(nil, UInt32(kEventClassKeyboard),
            UInt32(down ? kEventHotKeyPressed : kEventHotKeyReleased), 0, 0, &ref), noErr)
        let event = try XCTUnwrap(ref)
        defer { ReleaseEvent(event) }
        XCTAssertEqual(SetEventParameter(event, UInt32(kEventParamDirectObject),
            UInt32(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &key), noErr)
        XCTAssertEqual(SendEventToEventTarget(event, GetApplicationEventTarget()), noErr)
    }

    @MainActor func testDictateReleaseStopsMappedTranslationButTranslateReleaseKeepsDictation() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1")
        let app = AppState()
        let manager = app.hotkeyManager
        let previous = manager.pushToTalkEnabled
        defer {
            manager.pushToTalkEnabled = previous
            manager.unregister()
        }
        manager.pushToTalkEnabled = true
        app.engine.state = .recording
        XCTAssertFalse(app.engine.isInTranslateSession)
        try send(2, true)
        try send(2, false)
        XCTAssertTrue(app.isRecording)
        app.engine.state = .idle

        let translation = try XCTUnwrap(Mode.builtinModes.first { $0.isTranslation })
        // Simulate the per-app selection and recording start without opening a microphone.
        manager.onToggle = { [unowned app] in
            app.applySessionMode(translation)
            app.engine.state = .recording
        }
        try send(1, true)
        XCTAssertTrue(app.isRecording && app.engine.isInTranslateSession)
        try send(1, false)
        XCTAssertFalse(app.isRecording)
    }

    @MainActor func testCarbonPressReleaseAndCapture() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1")
        _ = NSApplication.shared
        let manager = MacHotkeyManager()
        let previous = manager.pushToTalkEnabled
        defer {
            manager.pushToTalkEnabled = previous
            MacHotkeyManager.capture = nil
            manager.unregister()
        }
        manager.register()
        manager.pushToTalkEnabled = true
        var translations = 0, dictations = 0, releases = 0, captures = 0
        manager.onToggle = { dictations += 1 }
        manager.onTranslateToggle = { translations += 1 }
        manager.onPushToTalkRelease = { _ in releases += 1 }
        for id: UInt32 in [1, 2] {
            MacHotkeyManager.capture = { _, _ in captures += 1; MacHotkeyManager.capture = nil }
            try send(id, true)
            try send(id, true)
            try send(id, false)
            for _ in 0..<2 {
                try send(id, true)
                try send(id, true)
                try send(id, false)
            }
        }
        XCTAssertEqual([captures, dictations, translations, releases], [2, 2, 2, 4])
    }
    @MainActor func testRecorderSurvivesButtonActionUntilCancel() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1")
        _ = NSApplication.shared
        weak var shown: HotkeyCapturePanel?
        autoreleasepool {
            let panel = HotkeyCapturePanel(translate: false) { _, _ in XCTFail() }
            shown = panel
            panel.showCapture()
        }
        let panel = try XCTUnwrap(shown)
        XCTAssertTrue(panel.isVisible)
        let view = try XCTUnwrap(panel.contentView as? HotkeyCaptureView)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        let waiting = interfaceText("等待按键…", "Waiting for your shortcut…")
        let status = try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == waiting })
        panel.resignKey() // another Vowrite window took focus
        XCTAssertEqual(status.stringValue, waiting)
        XCTAssertNotNil(MacHotkeyManager.capture)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        XCTAssertEqual(status.stringValue, interfaceText("点这里再按键", "Click here, then press your shortcut."))
        XCTAssertNil(MacHotkeyManager.capture)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        XCTAssertEqual(status.stringValue, waiting)
        view.onCancel?()
        XCTAssertFalse(panel.isVisible)
        XCTAssertNil(MacHotkeyManager.capture)
    }
    @MainActor func testResetSendsTheDefaultForTheSelectedRow() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1")
        _ = NSApplication.shared
        for translate in [false, true] {
            var result: [UInt32] = []
            let panel = HotkeyCapturePanel(translate: translate) { result = [$0, $1] }
            panel.showCapture()
            let view = try XCTUnwrap(panel.contentView as? HotkeyCaptureView)
            view.onReset?()
            let mods = controlKey | shiftKey | (translate ? optionKey : 0)
            XCTAssertEqual(result, [UInt32(kVK_Space), UInt32(mods)])
            XCTAssertFalse(panel.isVisible)
            XCTAssertNil(MacHotkeyManager.capture)
        }
    }

    @MainActor func testShiftAloneDoesNotStealTyping() throws {
        let view = HotkeyCaptureView(frame: .zero)
        var captured: [UInt32] = []
        view.onCapture = { code, _ in captured.append(code) }
        for flags: NSEvent.ModifierFlags in [.shift, .control] {
            view.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)))
        }
        XCTAssertEqual(captured, [0])
    }
    @MainActor func testPanelListensWithAnotherFirstResponderAndStopsOnClose() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1")
        _ = NSApplication.shared
        var saved: [UInt32] = []
        let panel = HotkeyCapturePanel(translate: false) { saved = [$0, $1] }
        defer { panel.close() }
        panel.showCapture()
        let view = try XCTUnwrap(panel.contentView as? HotkeyCaptureView)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        defer { other.close() }
        let field = NSTextField(frame: .zero)
        other.contentView?.addSubview(field)
        other.makeKeyAndOrderFront(nil)
        XCTAssertTrue(other.makeFirstResponder(field))
        let status = try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextField }.first {
            $0.stringValue == interfaceText("等待按键…", "Waiting for your shortcut…")
        })
        func event(_ type: NSEvent.EventType, _ code: UInt16) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.control, .shift],
                timestamp: 0, windowNumber: other.windowNumber, context: nil,
                characters: "d", charactersIgnoringModifiers: "d", isARepeat: false, keyCode: code))
        }
        NSApp.sendEvent(try event(.flagsChanged, 56))
        XCTAssertEqual(status.stringValue, "⌃⇧")
        NSApp.sendEvent(try event(.keyDown, UInt16(kVK_ANSI_D)))
        XCTAssertEqual(saved, [UInt32(kVK_ANSI_D), UInt32(controlKey | shiftKey)])
        XCTAssertFalse(panel.isVisible)
        XCTAssertNil(MacHotkeyManager.capture)
    }
}

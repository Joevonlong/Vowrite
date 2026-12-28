import XCTest
import Carbon.HIToolbox
import VowriteKit
@testable import VowriteMac

final class MacFixUITests: XCTestCase {
    func testProviderKeyAvailabilityRefreshesWhenConfigurationStaysTheSame() {
        let configuration = SplitAPIConfiguration.recommended
        var stored: [APIProvider: String] = [:]
        let missingBeforeSave = ProviderKeyAvailability(isAvailable: { stored[$0] != nil }, maskedKey: { stored[$0] })
        XCTAssertEqual(missingBeforeSave.missingProviders(in: configuration), [.groq, .deepseek])

        stored[.groq] = "saved-mask"
        let afterSave = ProviderKeyAvailability(isAvailable: { stored[$0] != nil }, maskedKey: { stored[$0] })
        XCTAssertNotEqual(missingBeforeSave, afterSave)
        XCTAssertEqual(afterSave.missingProviders(in: configuration), [.deepseek])

        stored[.groq] = "replacement-mask"
        let afterReplace = ProviderKeyAvailability(isAvailable: { stored[$0] != nil }, maskedKey: { stored[$0] })
        XCTAssertNotEqual(afterSave, afterReplace)
        XCTAssertEqual(afterReplace.maskedKey(for: .groq), "replacement-mask")

        stored[.groq] = nil
        let afterDelete = ProviderKeyAvailability(isAvailable: { stored[$0] != nil }, maskedKey: { stored[$0] })
        XCTAssertNotEqual(afterReplace, afterDelete)
        XCTAssertEqual(afterDelete.missingProviders(in: configuration), [.groq, .deepseek])
    }

    @MainActor func testConflictDoesNotSave() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1",
                          "Hotkey registration must run in a disposable user profile")
        let manager = MacHotkeyManager()
        let old = manager.keyCode
        for key in [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                    kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9] {
            XCTAssertEqual(manager.assign(UInt32(key), UInt32(controlKey), translate: false), .scene)
        }
        XCTAssertEqual(manager.assign(manager.translateKeyCode, manager.translateModifiers, translate: false), .translate)
        XCTAssertEqual(manager.assign(old, manager.modifiers, translate: true), .dictate)
        var ref: EventHotKeyRef?
        let code = UInt32(kVK_ANSI_F)
        let mods = UInt32(controlKey | optionKey | shiftKey)
        let id = EventHotKeyID(signature: 123, id: 8)
        XCTAssertEqual(RegisterEventHotKey(code, mods, id, GetApplicationEventTarget(), 0, &ref), noErr)
        defer { if let ref { UnregisterEventHotKey(ref) }; manager.unregister() }
        XCTAssertEqual(manager.assign(code, mods, translate: false), .system)
        XCTAssertEqual(manager.keyCode, old)
    }
}
extension MacFixUITests {
    func testDismissal() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1",
                          "Onboarding settings tests require a disposable user profile")
        let suite = "test.vowrite.onboarding." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(OnboardingManager.shouldOffer(in: defaults))
        OnboardingManager.dismiss(in: defaults)
        XCTAssertFalse(OnboardingManager.shouldOffer(in: defaults))
        XCTAssertFalse(defaults.bool(forKey: "onboardingCompleted"))
    }
}
extension MacFixUITests {
    func testRenamedBuiltin() {
        var mode = Mode.builtinModes[0]
        XCTAssertEqual(mode.macTitle, interfaceText("听写", "Dictation"))
        XCTAssertEqual(mode.name, "Dictation")
        mode.name = "Email"
        XCTAssertEqual(mode.macTitle, "Email")
    }
}

extension MacFixUITests {
    @MainActor func testMappedSessionTitle() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_DISPOSABLE_VM"] == "1",
                          "AppState must run with a disposable user profile")
        let state = AppState()
        defer { state.hotkeyManager.unregister() }
        var mode = Mode.builtinModes[0]
        state.applySessionMode(mode)
        XCTAssertEqual(state.sessionModeTitle, mode.macTitle)
        XCTAssertEqual(state.engine.sessionModeOverrideName, "Dictation")
        mode.name = "Email"
        state.applySessionMode(mode)
        XCTAssertEqual(state.sessionModeTitle, "Email")
    }
}

extension MacFixUITests {
    func testReleaseMicrophoneFilter() {
        XCTAssertFalse(MicrophoneFallback.visible("CADefaultDeviceAggregate-123"))
        XCTAssertTrue(MicrophoneFallback.visible("com.apple.audio.aggregate-123"))
        XCTAssertTrue(MicrophoneFallback.visible("USB-CADefaultDeviceAggregate-123"))
    }
}

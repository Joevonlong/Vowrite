import XCTest
@testable import RecordingDelivery
@testable import VowriteKit

final class SettingsTests: XCTestCase {
    @MainActor func testExplicitAutomaticSourceOverridesFixedSpeechLanguage() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let keyboard = RecordingMailbox(role: .keyboard, defaults: store, now: Date.init)
        var translation = try XCTUnwrap(Mode.mobileModes.first(where: \.isTranslation))
        translation.language = SupportedLanguage.auto.rawValue
        for oneShot in [false, true] {
            let request = try XCTUnwrap(RecordingRequest.start(keyboard: keyboard, selected: oneShot ? Mode.mobileModes[0] : translation,
                oneShot: oneShot, modes: [translation], aiEnabled: true, style: nil, globalLanguage: .de))
            XCTAssertNil(ModeConfig(from: request.mode).language)
        }
    }
}

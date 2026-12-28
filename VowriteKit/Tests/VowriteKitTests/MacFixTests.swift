#if os(macOS)
import AVFoundation
import XCTest
@testable import VowriteKit

final class MacFixTests: XCTestCase {
    func testAACPreflightRejectsUnwritableMultichannelFile() {
        func check(_ channels: Int) throws {
            try AudioEngine.checkAACWriting([
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000.0,
                AVNumberOfChannelsKey: channels,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
        }
        XCTAssertNoThrow(try check(2))
        XCTAssertThrowsError(try check(16))
    }

    func testSelectedInputOnlyRequiresValidHardwareFormat() {
        let valid = AudioEngine.validHardwareFormat
        XCTAssertTrue(valid(44100, 2))
        XCTAssertTrue(valid(24000, 1))
        XCTAssertTrue(valid(48000, 16))
        XCTAssertFalse(valid(0, 1))
        XCTAssertFalse(valid(48000, 0))
        XCTAssertFalse(valid(.infinity, 1))
    }

    func testRetriesOnlyOneInvalidInput() throws {
        for success in 1...3 {
            var attempts = 0
            func make() -> Int? {
                attempts += 1
                return attempts == success ? attempts : nil
            }
            if success == 3 {
                XCTAssertThrowsError(try AudioEngine.checkedInput(make))
            } else {
                XCTAssertEqual(try AudioEngine.checkedInput(make), success)
            }
            XCTAssertEqual(attempts, min(2, success))
        }
    }

    func testMicrophoneRouting() {
        var devices = ["usb": 2, "internal": 1]
        var attempts = [Int]()
        func route(_ id: String, succeeds: Bool = true) -> Bool {
            AudioEngine.needsDefault(id, resolve: { devices[$0] }, bind: {
                attempts.append($0)
                return succeeds
            })
        }
        XCTAssertFalse(route(""))
        XCTAssertTrue(attempts.isEmpty)
        XCTAssertFalse(route("usb"))
        devices.removeValue(forKey: "usb")
        XCTAssertTrue(route("usb"))
        devices["usb"] = 3
        XCTAssertFalse(route("usb"))
        XCTAssertTrue(route("usb", succeeds: false))
        XCTAssertEqual(attempts, [2, 3, 3])
    }
}
#endif
#if os(macOS)
extension MacFixTests {
    func testFailedUpdatePreservesLogin() throws {
        let service = "test.vowrite.macfix." + UUID().uuidString
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: "fixture"]
        defer { SecItemDelete(query as CFDictionary) }
        func save(_ value: String, fail: Bool = false) -> Bool {
            let token = OAuthToken(accessToken: value, refreshToken: nil, expiresAt: nil, email: nil)
            return OAuthTokenStore.save(token, for: "fixture", service: service,
                                        update: fail ? { _, _ in errSecInteractionNotAllowed } : SecItemUpdate)
        }
        XCTAssertTrue(save("first"))
        XCTAssertTrue(save("second"))
        XCTAssertFalse(save("third", fail: true))
        var result: CFTypeRef?
        var read = query
        read[kSecReturnData as String] = true
        XCTAssertEqual(SecItemCopyMatching(read as CFDictionary, &result), errSecSuccess)
        let bytes = try XCTUnwrap(result as? Data)
        let data = try XCTUnwrap(Data(base64Encoded: bytes))
        XCTAssertEqual(try JSONDecoder().decode(OAuthToken.self, from: data).accessToken, "second")
    }
}
#endif

#if os(macOS)
extension MacFixTests {
    @MainActor func testReleaseSceneDefaultsOnlyOnFirstLaunch() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        store.set(true, forKey: StorageKeys.splitAPIMigrationV1Complete)
        ModeManager.seedMacScenes(in: store)
        XCTAssertEqual(ModeManager(store: store, mobile: false).modes, Mode.legacyModes)
        store.removeObject(forKey: StorageKeys.splitAPIMigrationV1Complete)
        ModeManager.seedMacScenes(in: store)
        let manager = ModeManager(store: store, mobile: false)
        XCTAssertEqual(manager.modes.map(\.macPolishLevel), [nil, .smooth, .smooth, .light, .smooth, .smooth, nil, nil])
        let command = ModeConfig(from: manager.modes[6], mobile: false, store: store)
        let prompt = SpeculativePolish.messages(for: command, transcript: "speech",
            context: PromptContext(selectedText: "sample selection", clipboardText: "clip")).system
        XCTAssertTrue(prompt.contains("sample selection"))
        XCTAssertFalse(prompt.contains("{selected}"))
        manager.modes[3].systemPrompt = "custom"
        manager.modes[3].selectMacLevel(.rewrite)
        let before = try XCTUnwrap(store.data(forKey: StorageKeys.vowriteModes))
        ModeManager.seedMacScenes(in: store)
        XCTAssertEqual(store.data(forKey: StorageKeys.vowriteModes), before)
    }
}
#endif

#if os(macOS)
extension MacFixTests {
    func testReleaseRotatedLoginSurvivesWriteFailure() {
        let pending = PendingLogin()
        let token = OAuthToken(accessToken: "fixture", refreshToken: "rotated", expiresAt: nil, email: nil)
        XCTAssertFalse(pending.persist(token) { _ in false })
        XCTAssertEqual(pending.token?.refreshToken, "rotated")
        XCTAssertFalse(pending.retry { _ in false })
        XCTAssertEqual(pending.token?.accessToken, "fixture")
        XCTAssertTrue(pending.retry { $0.refreshToken == "rotated" })
        XCTAssertNil(pending.token)
        XCTAssertFalse(pending.persist(token) { _ in false })
        let (oldSession, _) = pending.snapshot { pending.clear(); return token }
        XCTAssertFalse(pending.persist(token, session: oldSession) { _ in XCTFail(); return true })
        XCTAssertNil(pending.token)
    }
}
#endif

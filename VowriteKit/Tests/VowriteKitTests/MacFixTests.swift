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

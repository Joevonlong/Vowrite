import Security
import XCTest
@testable import VowriteKit

final class KeychainUpdateTests: XCTestCase {
    func testExistingItemOnlyUpdatesDataAndNeverFallsBackOnFailure() {
        for status in [errSecSuccess, errSecInteractionNotAllowed, errSecAuthFailed] {
            var calls = 0
            let result = KeychainHelper.upsert(query: [kSecAttrAccount as String: "fixture"], data: Data([1])) { query, changes in
                calls += 1
                XCTAssertEqual((query as NSDictionary)[kSecAttrAccount] as? String, "fixture")
                XCTAssertEqual((changes as NSDictionary).count, 1)
                XCTAssertEqual((changes as NSDictionary)[kSecValueData] as? Data, Data([1]))
                return status
            } add: { _ in
                XCTFail("Existing credentials must never be recreated")
                return errSecSuccess
            }
            XCTAssertEqual(calls, 1)
            XCTAssertEqual(result, status == errSecSuccess)
        }
    }

    func testMissingItemAddsWithOriginalIdentityAndReportsFailure() {
        for status in [errSecSuccess, errSecDuplicateItem] {
            var calls = 0
            let result = KeychainHelper.upsert(query: [kSecAttrService as String: "fixture"], data: Data([2])) { _, _ in
                errSecItemNotFound
            } add: { item in
                calls += 1
                let attributes = item as NSDictionary
                XCTAssertEqual(attributes[kSecAttrService] as? String, "fixture")
                XCTAssertEqual(attributes[kSecValueData] as? Data, Data([2]))
                XCTAssertEqual(attributes[kSecAttrAccessible] as? String, kSecAttrAccessibleWhenUnlocked as String)
                return status
            }
            XCTAssertEqual(calls, 1)
            XCTAssertEqual(result, status == errSecSuccess)
        }
    }
}

final class SettingsPresentationTests: XCTestCase {
    func testSharedProviderSummaryDeduplicatesAndKeepsOrder() {
        let single = BuiltInAPIPreset.groqOnly.configuration
        XCTAssertEqual(single.providers, [.groq])
        XCTAssertEqual(single.summary, "Groq")
        XCTAssertEqual(SplitAPIConfiguration.recommended.providers, [.groq, .deepseek])
        XCTAssertEqual(SplitAPIConfiguration.recommended.summary, "Groq + DeepSeek")
    }

    func testDictionarySeparatorsAndNames() {
        XCTAssertEqual(DictionaryInput.split(" One， Two,\n Three ,, "), ["One", "Two", "Three"])
        XCTAssertEqual(SupportedLanguage.auto.settingsName, interfaceText("自动识别", "Automatic"))
        XCTAssertEqual(WritingDefaults.templates.count, 5)
    }

    func testConnectionMessagesDoNotExposeServerDetails() {
        XCTAssertEqual(checkMessage(URLError(.timedOut)), interfaceText("没连上，稍后再查", "Couldn’t connect. Check again later."))
        let error = NSError(domain: "test", code: 403, userInfo: [NSLocalizedDescriptionKey: "HTTP 403: private payload"])
        XCTAssertEqual(checkMessage(error), interfaceText("密钥无效，请重新复制", "Invalid key. Copy it again."))
    }
}

extension SettingsPresentationTests {
    func testRawMicAndTranslationCheckDifferentRequirements() throws {
        var config = SplitAPIConfiguration.recommended
        let raw = Mode.legacyModes[0]
        let translation = try XCTUnwrap(Mode.legacyModes.first { $0.isTranslation })
        let speechOnly: (APIEndpointConfiguration) -> Bool = { $0.provider == .groq }
        let issues = config.keyboardIssues(mic: raw, translation: translation, hasKey: speechOnly)
        XCTAssertNil(issues.dictation)
        XCTAssertTrue(issues.translation?.contains(interfaceText("翻译和润色用不了", "Translation and polish are unavailable")) == true)
        XCTAssertNotNil(config.keyboardIssues(mic: translation, translation: translation, hasKey: speechOnly).dictation)
        XCTAssertNotNil(config.keyboardIssues(mic: raw, translation: translation) { _ in false }.dictation)
        config.polish.model = ""
        XCTAssertNil(config.keyboardIssues(mic: raw, translation: translation) { _ in true }.dictation)
        XCTAssertNotNil(config.keyboardIssues(mic: raw, translation: translation) { _ in true }.translation)
    }

    func testMacAcceptsLocalCustomHTTP() {
        XCTAssertTrue(SplitAPIConfiguration.allowedSchemes(for: .custom, mobile: false).contains("http"))
        #if os(macOS)
        var config = SplitAPIConfiguration.recommended
        config.stt = .init(provider: .custom, model: "whisper", baseURL: "http://localhost:9000")
        XCTAssertNil(config.settingsIssue)
        #endif
    }

    func testPhoneCustomServiceRequiresHTTPS() {
        XCTAssertEqual(SplitAPIConfiguration.allowedSchemes(for: .custom, mobile: true), ["https"])
    }

    func testAutoIsExplicitAndLegacyNilStillInherits() {
        var mode = Mode.builtinModes[0]
        let defaults = VowriteStorage.defaults
        let previous = defaults.object(forKey: StorageKeys.globalLanguage)
        defer { defaults.set(previous, forKey: StorageKeys.globalLanguage) }
        LanguageConfig.globalLanguage = .en
        mode.language = nil
        XCTAssertEqual(mode.settingsSource, .en)
        XCTAssertNil(mode.language)
        mode.settingsSource = .auto
        XCTAssertEqual(mode.language, "auto")
        XCTAssertNil(LanguageConfig.resolvedLanguageTag(modeLanguage: mode.language, globalLanguage: .en))
    }

    func testOnlyExplicitRejectionsForbidSaving() {
        XCTAssertTrue(canKeepUncheckedKey(after: URLError(.notConnectedToInternet)))
        for code in [401, 403, 429, 500] {
            XCTAssertEqual(canKeepUncheckedKey(after: VowriteError.apiError("HTTP \(code)")), code != 401 && code != 403)
        }
    }

    func testDeleteReportsLockedKeychain() {
        for status in [errSecSuccess, errSecItemNotFound, errSecInteractionNotAllowed] {
            XCTAssertEqual(KeychainHelper.delete(service: "fixture", account: "test") { _ in status }, status != errSecInteractionNotAllowed)
        }
    }

    #if os(macOS)
    func testRememberedEndpointsAreSeparateByProviderAndUse() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for (provider, speech, model) in [(APIProvider.custom, true, "whisper"), (.custom, false, "local"), (.ollama, false, "llama")] {
            let url = "http://localhost:8000/\(model)"
            let endpoint = APIEndpointConfiguration(provider: provider, model: model, baseURL: url)
            endpoint.rememberEndpoint(speech: speech, defaults: defaults)
        }
        XCTAssertEqual(APIEndpointConfiguration.selectedEndpoint(.custom, speech: true, defaults: defaults).model, "whisper")
        XCTAssertEqual(APIEndpointConfiguration.selectedEndpoint(.custom, speech: false, defaults: defaults).baseURL, "http://localhost:8000/local")
        XCTAssertEqual(APIEndpointConfiguration.selectedEndpoint(.ollama, speech: false, defaults: defaults).model, "llama")
    }
    #endif
}

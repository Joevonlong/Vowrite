import XCTest
@testable import VowriteKit

final class APIPresetRuntimeEligibilityTests: XCTestCase {
    func testPublicBuiltinPickerExcludesRuntimeIneligibleLocalOllamaPreset() {
        XCTAssertFalse(BuiltInAPIPreset.localOllama.isRuntimeEligible)
        XCTAssertFalse(
            APIPresetStore.builtInPresets.contains {
                $0.id == BuiltInAPIPreset.localOllama.id
            }
        )
        XCTAssertTrue(
            APIPresetStore.builtInPresets.allSatisfy { option in
                BuiltInAPIPreset(rawValue: option.id.replacingOccurrences(of: "builtin:", with: ""))?
                    .isRuntimeEligible == true
            }
        )
    }

    func testLegacyLocalOllamaSelectionIsInvalidatedWithoutChangingEndpoints() throws {
        let suite = "APIPresetRuntimeEligibilityTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(BuiltInAPIPreset.localOllama.id, forKey: StorageKeys.splitAPISelectedPresetID)
        defaults.set(APIProvider.ollama.rawValue, forKey: StorageKeys.splitAPISTTProvider)
        defaults.set("whisper-large-v3", forKey: StorageKeys.splitAPISTTModel)
        defaults.set("http://127.0.0.1:11434/v1", forKey: StorageKeys.splitAPISTTBaseURL)
        defaults.set(APIProvider.ollama.rawValue, forKey: StorageKeys.splitAPIPolishProvider)
        defaults.set("qwen3:8b", forKey: StorageKeys.splitAPIPolishModel)
        let endpointKeys = [
            StorageKeys.splitAPISTTProvider,
            StorageKeys.splitAPISTTModel,
            StorageKeys.splitAPISTTBaseURL,
            StorageKeys.splitAPIPolishProvider,
            StorageKeys.splitAPIPolishModel,
        ]
        let before = endpointKeys.map { defaults.object(forKey: $0) as? NSObject }

        XCTAssertEqual(APIConfig.migratePresetIDs(in: defaults), .invalidatedUnavailablePreset)

        XCTAssertNil(defaults.string(forKey: StorageKeys.splitAPISelectedPresetID))
        XCTAssertEqual(
            APIConfig.pendingPresetRecovery(in: defaults)?.presetID,
            BuiltInAPIPreset.localOllama.id
        )
        XCTAssertTrue(
            zip(before, endpointKeys.map { defaults.object(forKey: $0) as? NSObject })
                .allSatisfy { $0 == $1 }
        )
        XCTAssertNil(APIPresetStore.preset(for: BuiltInAPIPreset.localOllama.id))
    }
}

final class VoiceSetupTests: XCTestCase {
    func testFreshSetupUsesOneRegisteredGroqKeyWithoutChangingRecommended() throws {
        let config = try XCTUnwrap(VoiceSetup.plans.first).configuration
        XCTAssertEqual(VoiceSetup.plans.first, .groqOnly)
        XCTAssertEqual(config, BuiltInAPIPreset.groqOnly.configuration)
        XCTAssertEqual(KeyVault.requiredProviders(for: config), [.groq])
        XCTAssertTrue(APIProvider.groq.presetSTTModels.contains(config.stt.model))
        XCTAssertTrue(APIProvider.groq.presetPolishModels.contains(config.polish.model))
        XCTAssertEqual(APIPresetStore.builtInPresets.first?.id, BuiltInAPIPreset.recommended.id)
        XCTAssertEqual(SplitAPIConfiguration.recommended.polish.provider, .deepseek)
    }

    func testOnlyFreshInstallSelectsDefault() throws {
        let name = "VoiceSetupTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(VoiceSetup.isNewInstallation(shared: defaults, legacy: defaults))
        for key in [StorageKeys.hasCompletedOnboarding, StorageKeys.splitAPIMigrationV1Complete,
                    StorageKeys.splitAPISelectedPresetID, StorageKeys.splitAPIPolishBaseURL, "apiProvider", "dualAPI_enabled"] {
            defaults.set(true, forKey: key)
            XCTAssertFalse(VoiceSetup.isNewInstallation(shared: defaults, legacy: defaults))
            defaults.removeObject(forKey: key)
        }
        defaults.set(BuiltInAPIPreset.recommended.id, forKey: StorageKeys.splitAPISelectedPresetID)
        XCTAssertFalse(VoiceSetup.isNewInstallation(shared: defaults, legacy: defaults))
        XCTAssertEqual(defaults.string(forKey: StorageKeys.splitAPISelectedPresetID), BuiltInAPIPreset.recommended.id)
    }

    func testEachProviderIsCheckedIndependentlyAndOnlySpeechAllowsRaw() {
        var setup = VoiceSetup()
        setup.microphone = true
        var fake: [APIProvider: String] = [.deepseek: "fake-polish"]
        var probes: [APIProvider] = []
        setup.check(.recommended) {
            probes.append($0.provider)
            return fake[$0.provider] != nil
        }
        XCTAssertEqual(probes, [.groq, .deepseek])
        XCTAssertFalse(setup.canSpeak)
        XCTAssertTrue(setup.polish)
        XCTAssertEqual(setup.next(after: .keys), .keyboard)
        fake = [.groq: "fake-speech"]
        setup.check(.recommended) { fake[$0.provider] != nil }
        XCTAssertTrue(setup.raw)
        XCTAssertEqual(setup.next(after: .keys), .first)
        fake[.deepseek] = "fake-polish"
        setup.check(.recommended) { fake[$0.provider] != nil }
        XCTAssertFalse(setup.raw)
        XCTAssertTrue(setup.canSpeak)
    }

    func testSkipBackAndRestoreWithMissingPermissions() {
        var setup = VoiceSetup()
        XCTAssertEqual(setup.next(after: .uses), .microphone)
        XCTAssertEqual(setup.next(after: .microphone), .keys)
        XCTAssertEqual(setup.next(after: .keys), .keyboard)
        XCTAssertEqual(setup.back(from: .keyboard), .keys)
        XCTAssertEqual(setup.next(after: .keyboard), .remaining)
        XCTAssertEqual(setup.missing, [.microphone, .keys, .keyboard])
        setup.speech = true
        XCTAssertEqual(setup.resume(.first), .microphone)
        XCTAssertEqual(setup.next(after: .keys), .keyboard)
        setup.microphone = true
        XCTAssertEqual(setup.resume(.practice), .keyboard)
        XCTAssertEqual(setup.back(from: .keyboard), .first)
        XCTAssertEqual(setup.back(from: .first), .keys)
        XCTAssertEqual(setup.back(from: .keys), .microphone)
        XCTAssertEqual(setup.back(from: .microphone), .uses)
        setup.speech = false
        XCTAssertEqual(setup.resume(.practice), .keys)
    }

    func testPracticeRequiresKeyboardAndRejectsKnownMissingAccess() {
        var setup = VoiceSetup()
        setup.microphone = true
        setup.speech = true
        XCTAssertFalse(setup.canPractice)
        setup.keyboard = true
        XCTAssertEqual(setup.next(after: .keyboard), .practice)
        XCTAssertEqual(setup.missing, [.keyboard])
        setup.fullAccess = false
        XCTAssertFalse(setup.canPractice)
        XCTAssertEqual(setup.resume(.practice), .keyboard)
        setup.fullAccess = true
        XCTAssertEqual(setup.resume(.practice), .practice)
        XCTAssertTrue(setup.missing.isEmpty)
        XCTAssertNil(setup.next(after: .practice))
        XCTAssertEqual(setup.next(after: .microphone, repairing: true), .practice)
    }

    func testDirectExerciseWaitsForInsertionAndShowsOriginalOnlyOnce() throws {
        let suite = "Exercise.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let exercise = VoiceSetup.Exercise(raw: true)
        exercise.open(in: store)
        XCTAssertTrue(VoiceSetup.Exercise.live(in: store)?.raw == true)
        exercise.report(.dictation, text: "clean", original: "raw", in: store)
        XCTAssertNil(exercise.consume(field: "", before: "", stage: 0, in: store))
        XCTAssertNil(exercise.consume(field: "typed", before: "", stage: 0, in: store))
        XCTAssertEqual(exercise.consume(field: "clean", before: "", stage: 0, in: store), "raw")
        XCTAssertNil(exercise.consume(field: "clean", before: "", stage: 0, in: store))
        exercise.close(in: store)
        XCTAssertNil(VoiceSetup.Exercise.live(in: store))
    }

    func testDirectExerciseIgnoresWrongIntentAndEarlierSession() throws {
        let suite = "Exercise.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let old = VoiceSetup.Exercise(raw: false)
        old.open(in: store)
        let active = VoiceSetup.Exercise(raw: false)
        active.open(in: store)
        old.report(.dictation, text: "test", original: "", in: store)
        XCTAssertNil(active.consume(field: "test", before: "", stage: 0, in: store))
        active.report(.dictation, text: "test", original: "", in: store)
        XCTAssertNil(active.consume(field: "test", before: "", stage: 1, in: store))
        active.report(.oneShotTranslation, text: "test", original: "原文", in: store)
        XCTAssertEqual(active.consume(field: "a test", before: "a ", stage: 1, in: store), "a test")
        XCTAssertNil(VoiceSetup.Exercise.live(in: store, now: Date().addingTimeInterval(301)))
    }

    func testSpeechProbeUsesPastedCandidateOffline() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SetupProbe.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let qwen = APIEndpointConfiguration(provider: .qwen, model: "qwen3-asr-flash", baseURL: "http://127.0.0.1:1/qwen")
        try await APIConnectionTester.testSTTConnection(configuration: qwen, apiKeyOverride: "silent", session: session)
        let legacy = APIEndpointConfiguration(provider: .together, model: "whisper-large-v3", baseURL: "http://127.0.0.1:1")
        try await APIConnectionTester.testSTTConnection(configuration: legacy, apiKeyOverride: "legacy", session: session)
        let start = ContinuousClock.now
        do {
            try await APIConnectionTester.testSTTConnection(configuration: qwen, apiKeyOverride: "stall", session: session)
            XCTFail("Expected timeout")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            XCTAssertLessThan(start.duration(to: .now), .seconds(17))
            XCTAssertTrue(canKeepUncheckedKey(after: error))
        }
        // Even a regression to the shared session cannot reach a provider.
        for provider in [APIProvider.groq, .custom, .deepgram, .claude] {
            let endpoint = APIEndpointConfiguration(provider: provider, model: "fake", baseURL: "http://127.0.0.1:1")
            if provider != .claude {
                try await APIConnectionTester.testSTTConnection(configuration: endpoint, apiKeyOverride: "fake-speech", session: session)
            }
            if provider != .deepgram {
                try await APIConnectionTester.testChatCompletion(configuration: endpoint, apiKeyOverride: "fake-polish", session: session)
            }
        }
        for (model, key, status) in [("wrong", "fake-speech", 400), ("fake", "wrong", 401),
                                     ("fake", "limited", 429), ("fake", "offline", 0)] {
            let endpoint = APIEndpointConfiguration(provider: .custom, model: model, baseURL: "http://127.0.0.1:1")
            do {
                try await APIConnectionTester.testSTTConnection(configuration: endpoint, apiKeyOverride: key, session: session)
                XCTFail("Expected failure for \(status)")
            } catch {
                if status == 0 { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
                else { XCTAssertTrue(error.localizedDescription.contains("HTTP \(status)")) }
                XCTAssertEqual(canKeepUncheckedKey(after: error), status != 401)
            }
        }
    }
}

private final class SetupProbe: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var status = 401
        let auth = request.value(forHTTPHeaderField: "Authorization")
        switch request.url?.path {
        case "/qwen":
            if auth == "Bearer stall" { return }
            if auth == "Bearer silent" { status = 200 }
        case "/audio/transcriptions", "/listen":
            XCTAssertEqual(request.httpMethod, "POST")
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&bytes, maxLength: bytes.count)
                    guard count > 0 else { break }
                    body.append(bytes, count: count)
                }
            }
            let wav = SoundFeedback.wavData(samples: Array(repeating: 0, count: 1600), sampleRate: 16000, channels: 1, bitsPerSample: 16)
            XCTAssertNotNil(body.range(of: wav))
            if request.url?.path == "/listen" {
                XCTAssertEqual(request.url?.query, "model=fake")
                if auth == "Token fake-speech" { status = 200 }
            } else if auth == "Bearer offline" {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            } else if auth == "Bearer limited" { status = 429 }
            else if auth == "Bearer legacy" { status = body.range(of: Data("openai/whisper-large-v3".utf8)) == nil ? 400 : 200 }
            else if auth == "Bearer fake-speech" {
                status = body.range(of: Data("name=\"model\"\r\n\r\nfake\r\n".utf8)) == nil ? 400 : 200
            }
        case "/chat/completions": if auth == "Bearer fake-polish" { status = 200 }
        case "/messages": if request.value(forHTTPHeaderField: "x-api-key") == "fake-polish" { status = 200 }
        default: status = 404
        }
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: nil
        ) else { client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"text":"","output":{"choices":[{"message":{"content":[]}}]}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

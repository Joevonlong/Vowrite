import XCTest
@testable import VowriteKit

final class ScenePolishRequestTests: XCTestCase {
    private let transcript = "Hello\n你好吗？"
    private let envelope = "\n\n--- TRANSCRIPT START ---\nHello\n你好吗？\n--- TRANSCRIPT END ---"

    private func config(_ mode: Mode, mobile: Bool = true) throws -> ModeConfig {
        let suite = "ScenePolishRequestTests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        return ModeConfig(from: mode, mobile: mobile, store: store)
    }

    private func systemSentByBoth(_ config: ModeConfig, instruction: String) async throws -> String {
        let endpoint = APIEndpointConfiguration(provider: .ollama, model: "test", baseURL: "https://scene.test/v1")
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [SceneEchoProtocol.self]
        let session = URLSession(configuration: settings)
        defer { session.invalidateAndCancel() }
        let ordinary = AIPolishService(
            configurationProvider: { endpoint }, credentialProvider: { _ in nil },
            claudeService: ClaudePolishService(session: session), session: session
        )
        let prepared = SpeculativePolish(
            configurationProvider: { endpoint },
            fallbackPolish: { _, _, _ in throw URLError(.unsupportedURL) },
            sessionConfiguration: settings
        )
        let context = PromptContext(clipboardText: "PRIVATE")
        prepared.prepare(modeConfig: config, promptContext: context)
        let first = try await prepared.execute(transcript: transcript, modeConfig: config)
        let second = try await ordinary.polish(text: transcript, modeConfig: config, promptContext: context)
        func messages(_ echo: String) throws -> [[String: String]] {
            let body = try XCTUnwrap(Data(base64Encoded: echo))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            return try XCTUnwrap(json["messages"] as? [[String: String]])
        }
        let sent = try messages(first)
        XCTAssertEqual(sent, try messages(second))
        XCTAssertEqual(sent.map { $0["role"] }, ["system", "user"])
        XCTAssertEqual(sent.last?["content"], instruction + envelope)
        return try XCTUnwrap(sent.first?["content"])
    }

    func testTranslationIsUnchanged() async throws {
        var mode = try XCTUnwrap(Mode.builtinModes.first(where: \.isTranslation))
        mode.userPrompt = "{clipboard}"
        var expected = PromptConfig.translationSystemPromptTemplate
            .replacingOccurrences(of: "{targetLanguageName}", with: "English")
        if let hint = ReplacementManager.llmVocabularyHint {
            expected += "\n\n---\nImportant vocabulary (preserve exact spelling): \(hint)"
        }
        for mobile in [true, false] {
            let system = try await systemSentByBoth(
                config(mode, mobile: mobile), instruction: "Translate the following transcript. Output ONLY the translation, nothing else."
            )
            XCTAssertEqual(system, expected)
        }
    }

    func testScenesAndDictationLevelsCloseAfterVocabulary() async throws {
        var modes = WritingScene.allCases.map(\.mode)
        for level in PolishLevel.allCases where level != .raw {
            var mode = Mode.mobileModes[1]
            mode.polishLevel = level
            modes.append(mode)
        }
        for mode in modes {
            let config = try config(mode)
            let system = try await systemSentByBoth(config, instruction: "Write up this transcript according to the rules.")
            XCTAssertTrue(system.hasPrefix(ScenePrompt.rules))
            XCTAssertTrue(system.hasSuffix(ScenePrompt.closing))
            XCTAssertEqual(system.components(separatedBy: ScenePrompt.closing).count, 2)
            let prompt = SpeculativePolish.buildSystemPrompt(for: config, vocabularyHint: "Vowrite")
            XCTAssertTrue(prompt.hasSuffix("Vowrite\n\n" + ScenePrompt.closing))
        }
    }

    func testSceneAndVocabularyPlaceholdersStayLiteral() async throws {
        let custom = try XCTUnwrap(Mode.customScene(name: "Mine", prompt: "Keep {clipboard}"))
        var builtin = WritingScene.email.mode
        builtin.userPrompt = "Keep {clipboard}"
        for mode in [custom, builtin] {
            let config = try config(mode)
            let system = try await systemSentByBoth(config, instruction: "Write up this transcript according to the rules.")
            XCTAssertTrue(system.contains("Keep {clipboard}"))
            XCTAssertFalse(system.contains("PRIVATE"))
            let prompt = SpeculativePolish.buildSystemPrompt(for: config, vocabularyHint: "Name {clipboard}")
            let messages = SpeculativePolish.messages(
                for: config, transcript: transcript, context: PromptContext(clipboardText: "PRIVATE"),
                preparedSystemPrompt: prompt
            )
            XCTAssertTrue(messages.system.hasSuffix("Name {clipboard}\n\n" + ScenePrompt.closing))
            XCTAssertFalse(messages.system.contains("PRIVATE"))
        }
    }

    func testLegacyMobileTemplateStillExpandsVariables() async throws {
        let mode = Mode.legacyModes[6]
        let system = try await systemSentByBoth(config(mode), instruction: "Write up this transcript according to the rules.")
        XCTAssertTrue(system.contains("PRIVATE"))
        XCTAssertTrue(system.contains(transcript))
        XCTAssertFalse(system.contains("{clipboard}"))
        XCTAssertTrue(system.hasSuffix(ScenePrompt.closing))
    }

    #if os(macOS)
    func testMacPolishIsUnchanged() async throws {
        var mode = Mode.legacyModes[1]
        mode.systemPrompt = "Keep {clipboard}"
        mode.userPrompt = ScenePrompt.closing
        let system = try await systemSentByBoth(
            config(mode, mobile: false), instruction: "Clean up the following speech transcript. Output ONLY the cleaned text, nothing else."
        )
        var expected = PromptConfig.effectiveSystemPrompt
        expected += "\n\n---\nOutput formatting for current mode (Clean):\nKeep PRIVATE"
        expected += "\n\n---\nAdditional user preferences for this mode:\n" + ScenePrompt.closing
        if let hint = ReplacementManager.llmVocabularyHint {
            expected += "\n\n---\nImportant vocabulary (always use these exact spellings when relevant): \(hint)"
        }
        XCTAssertEqual(system, expected)
    }
    #endif
}

/// Return the serialized request as model output without sharing state across tests.
private final class SceneEchoProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: 4096)
                guard count > 0 else { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let body = """
        {"choices":[{"message":{"content":"\(data.base64EncodedString())"},"finish_reason":"stop"}]}
        """
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

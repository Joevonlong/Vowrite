import XCTest
@testable import VowriteKit

/// Offline tests for residue, duplicated words and lost text around polish.
final class PolishResidueTests: XCTestCase {
    private let storageKey = "vowriteReplacements"
    private let mode = ModeConfig(from: Mode.builtinModes[1])

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        ResidueStub.body = ""
        super.tearDown()
    }

    private func setRules(_ pairs: [(String, String)]) throws {
        let rules = pairs.map { ReplacementRule(trigger: $0.0, replacement: $0.1) }
        UserDefaults.standard.set(try JSONEncoder().encode(rules), forKey: storageKey)
    }

    private func stubSession() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ResidueStub.self]
        return configuration
    }

    private func polish(_ body: String, source: String = "hello", streaming: Bool = false) async throws -> String {
        ResidueStub.body = body
        let endpoint = APIEndpointConfiguration(provider: .ollama, model: "test-model", baseURL: "https://polish.test/v1")
        let subject = SpeculativePolish(
            configurationProvider: { endpoint },
            fallbackPolish: { _, _, _ in "fallback" },
            sessionConfiguration: stubSession()
        )
        subject.prepare(modeConfig: mode)
        let onPartial: ((String) -> Void)? = streaming ? { _ in } : nil
        return try await subject.execute(transcript: source, modeConfig: mode, onPartial: onPartial)
    }

    private func reply(_ content: String, finish: String? = nil, streaming: Bool = false) throws -> String {
        var choice: [String: Any] = [streaming ? "delta" : "message": ["content": content]]
        choice["finish_reason"] = finish
        let data = try JSONSerialization.data(withJSONObject: ["choices": [choice]])
        let json = String(decoding: data, as: UTF8.self)
        return streaming ? "data: \(json)\n\ndata: [DONE]\n\n" : json
    }

    private func assertThrows(_ body: String, streaming: Bool) async {
        do {
            let result = try await polish(body, streaming: streaming)
            XCTFail("Expected failure, got '\(result)'")
        } catch {}
    }

    func testRepeatedReplacementDoesNotStack() throws {
        try setRules([("AI", "AI 助手")])
        let once = ReplacementManager.apply(to: "问一下AI")
        XCTAssertEqual(once, "问一下AI 助手")
        XCTAssertEqual(ReplacementManager.apply(to: once), once)
        XCTAssertEqual(ReplacementManager.apply(to: "AI助手和 AI"), "AI助手和 AI 助手")
    }

    func testResidueIsRemovedOnBothTransports() async throws {
        let dirty = "Here is the cleaned text:\n\"Hello.\""
        for streaming in [false, true] {
            let result = try await polish(try reply(dirty, streaming: streaming), streaming: streaming)
            XCTAssertEqual(result, "Hello.")
        }
    }

    func testCleanerRemovesOnlyAddedResidue() {
        for (output, expected) in [
            ("--- TRANSCRIPT START ---\n你好\n--- TRANSCRIPT END ---", "你好"),
            ("以下是润色后的文本：\n你好", "你好"),
            ("Hier ist der überarbeitete Text:\nHallo", "Hallo"),
            ("“你好。”", "你好。"),
            ("```\n你好\n```", "你好")
        ] {
            XCTAssertEqual(PolishOutputCleaner.clean(output, source: "嗯你好"), expected)
        }
        for (output, source) in [
            ("\"Hello\"", "he wrote \"Hello\""),
            ("\"Yes\" or \"No\"", "yes or no"),
            ("以下是今天的安排：\n开会", "以下是今天的安排开会"),
            ("Here is the cleaned text:\nmore", "here is the cleaned text more"),
            ("运行：\n```\nls\n```", "运行这段代码"),
            ("```swift\nlet a = 1\n```", "let a equals 1"),
            ("wir treffen uns um 15 Uhr", "wir treffen uns um 15 Uhr")
        ] {
            XCTAssertEqual(PolishOutputCleaner.clean(output, source: source), output)
        }
    }

    func testTruncatedOrEmptyOutputFails() async throws {
        for streaming in [false, true] {
            await assertThrows(try reply("half", finish: "length", streaming: streaming), streaming: streaming)
            await assertThrows(try reply("<think>only thoughts</think>", streaming: streaming), streaming: streaming)
            let complete = try await polish(try reply("done", finish: "stop", streaming: streaming), streaming: streaming)
            XCTAssertEqual(complete, "done")
        }
    }

    func testClaudeStopAtOutputLimitFails() async {
        ResidueStub.body = """
        data: {"type":"content_block_delta","delta":{"text":"half"}}

        data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}

        data: {"type":"message_stop"}

        """
        let service = ClaudePolishService(session: URLSession(configuration: stubSession()))
        do {
            let result = try await service.polish(
                text: "hello", systemPrompt: "s", userPrompt: "u", apiKey: "test",
                model: "claude-test", baseURL: "https://polish.test/v1", temperature: 0
            )
            XCTFail("Expected failure, got '\(result)'")
        } catch {}
    }

    func testPrivateSnippetsStayOutOfThePrompt() throws {
        let private1 = ["me@example.com", "https://example.test/x", "example.com/me", "DE12 3456 7890",
                        String(repeating: "长", count: 31)]
        let shared = ["中文目标词", "Node.js", "ASP.NET", "Socket.io", "Booking.com"]
        try setRules((private1 + shared).enumerated().map { ("t\($0.offset)", $0.element) })
        let hint = ReplacementManager.llmVocabularyHint ?? ""
        for term in private1 { XCTAssertFalse(hint.contains(term), term) }
        for term in shared { XCTAssertTrue(hint.contains(term), term) }
        XCTAssertEqual(ReplacementManager.apply(to: "t0"), "me@example.com")
    }

    func testShortRepliesPassOnlyWithEnoughAudio() {
        for text in ["谢谢", "OK.", "No", "不要。不要。"] {
            XCTAssertFalse(HallucinationFilter.isHallucination(text, voicedDuration: 0.4), text)
            XCTAssertTrue(HallucinationFilter.isHallucination(text, voicedDuration: 0.2), text)
            XCTAssertTrue(HallucinationFilter.isHallucination(text, voicedDuration: nil), text)
        }
        for text in ["Thank you.", "Thanks for watching.", "♪", "you you you you", "谢谢。谢谢。谢谢。"] {
            XCTAssertTrue(HallucinationFilter.isHallucination(text, voicedDuration: 3), text)
        }
    }

    func testVoiceMeterCountsOnlySustainedSound() throws {
        let rate = 16_000.0
        func tone(_ seconds: Double, _ level: Float) -> [Float] {
            (0..<Int(seconds * rate)).map { $0.isMultiple(of: 2) ? level : -level }
        }
        func voiced(_ samples: [Float]) throws -> TimeInterval {
            var meter = VoiceMeter(sampleRate: rate)
            samples.forEach { meter.add($0) }
            return try XCTUnwrap(meter.voicedDuration)
        }
        XCTAssertEqual(try voiced(tone(2, 0)), 0)
        XCTAssertEqual(try voiced(tone(2, 0.005)), 0)
        XCTAssertLessThan(try voiced(tone(0.05, 0.8)), 0.3)
        XCTAssertLessThan(try voiced(tone(5, 0.002) + tone(0.05, 0.8) + tone(5, 0.002)), 0.3)
        XCTAssertGreaterThanOrEqual(try voiced(tone(0.5, 0) + tone(0.4, 0.1) + tone(0.5, 0)), 0.3)
        XCTAssertNil(VoiceMeter(sampleRate: 0).voicedDuration)
    }

    func testFinalStreamingChunkWithoutContent() async throws {
        func stream(_ finish: String) -> String {
            "data: {\"choices\":[{\"delta\":{\"content\":\"half\"}}]}\n\n"
                + "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"\(finish)\"}]}\n\ndata: [DONE]\n\n"
        }
        await assertThrows(stream("length"), streaming: true)
        let complete = try await polish(stream("stop"), streaming: true)
        XCTAssertEqual(complete, "half")
    }
}

private final class ResidueStub: URLProtocol {
    static var body = ""

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

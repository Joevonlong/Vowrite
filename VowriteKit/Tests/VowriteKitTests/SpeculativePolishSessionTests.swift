import XCTest
@testable import VowriteKit

/// Offline tests for the request time limits of SpeculativePolish.
/// Every stub behavior ends on its own, so a limit that fails to fire shows up
/// as a failed assertion rather than a hung run.
final class SpeculativePolishSessionTests: XCTestCase {
    private var configuration = APIEndpointConfiguration(
        provider: .ollama, model: "test-model", baseURL: "https://polish.test/v1"
    )
    private let mode = ModeConfig(from: Mode.builtinModes[1])

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
    }

    private func makeSubject(
        warmUp: TimeInterval = SpeculativePolish.warmUpTimeLimit,
        limit: TimeInterval = SpeculativePolish.requestTimeLimit
    ) -> SpeculativePolish {
        let session = URLSessionConfiguration.ephemeral
        session.protocolClasses = [StubURLProtocol.self]
        let subject = SpeculativePolish(
            configurationProvider: { self.configuration },
            fallbackPolish: { _, _, _ in "fallback" },
            sessionConfiguration: session,
            warmUpTimeLimit: warmUp,
            requestTimeLimit: limit
        )
        subject.prepare(modeConfig: mode)
        return subject
    }

    private func run(_ subject: SpeculativePolish, streaming: Bool) async throws -> String {
        let onPartial: ((String) -> Void)? = streaming ? { _ in } : nil
        return try await subject.execute(transcript: "hello", modeConfig: mode, onPartial: onPartial)
    }

    private func assertFails(_ subject: SpeculativePolish, streaming: Bool, with code: URLError.Code) async {
        do {
            let result = try await run(subject, streaming: streaming)
            XCTFail("Expected \(code), got \(result)")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, code, "\(error)")
        }
    }

    func testRequestSlowerThanWarmUpLimitSucceeds() async throws {
        for streaming in [false, true] {
            StubURLProtocol.behavior = .respond(after: 0.6, streaming: streaming)
            let subject = makeSubject(warmUp: 0.2, limit: 5)
            subject.warmUpConnection()
            let result = try await run(subject, streaming: streaming)
            XCTAssertEqual(result, "done")
        }
    }

    func testTotalLimitFailsSilentRequestWithAndWithoutWarmUp() async {
        for (streaming, warm) in [(false, false), (false, true), (true, false), (true, true)] {
            StubURLProtocol.behavior = .respond(after: 4, streaming: streaming)
            let subject = makeSubject(limit: 0.5)
            if warm { subject.warmUpConnection() }
            await assertFails(subject, streaming: streaming, with: .timedOut)
        }
    }

    func testTotalLimitFailsStreamThatKeepsSendingData() async {
        StubURLProtocol.behavior = .trickle
        await assertFails(makeSubject(limit: 1), streaming: true, with: .timedOut)
    }

    func testCancellationStopsRequest() async {
        for streaming in [false, true] {
            StubURLProtocol.reset()
            StubURLProtocol.behavior = .respond(after: 4, streaming: streaming)
            let started = expectation(description: "started")
            let stopped = expectation(description: "stopped")
            StubURLProtocol.onStart = { started.fulfill() }
            StubURLProtocol.onStop = { stopped.fulfill() }
            let subject = makeSubject()
            let task = Task { try await run(subject, streaming: streaming) }
            await fulfillment(of: [started], timeout: 2)
            task.cancel()
            await fulfillment(of: [stopped], timeout: 2)
            let result = await task.result
            XCTAssertThrowsError(try result.get())
        }
    }

    func testInFlightRequestSurvivesNewWarmUpAndSwitchToClaude() async throws {
        for streaming in [false, true] {
            StubURLProtocol.reset()
            configuration.provider = .ollama
            StubURLProtocol.behavior = .respond(after: 0.5, streaming: streaming)
            let started = expectation(description: "started")
            StubURLProtocol.onStart = { started.fulfill() }
            let subject = makeSubject()
            subject.warmUpConnection()
            let task = Task { try await run(subject, streaming: streaming) }
            await fulfillment(of: [started], timeout: 2)
            subject.warmUpConnection()
            configuration.provider = .claude
            subject.warmUpConnection()
            let result = try await task.value
            XCTAssertEqual(result, "done")
        }
    }

    func testHTTPAndNetworkErrorsPropagate() async {
        for streaming in [false, true] {
            StubURLProtocol.behavior = .status(500)
            do {
                _ = try await run(makeSubject(), streaming: streaming)
                XCTFail("Expected HTTP error")
            } catch {
                XCTAssertNil(error as? URLError)
            }
            StubURLProtocol.behavior = .offline
            await assertFails(makeSubject(), streaming: streaming, with: .notConnectedToInternet)
        }
    }

    private func ordinary(claude: Bool, limit: TimeInterval) -> AIPolishService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        var endpoint = configuration
        if claude { endpoint.provider = .claude }
        return AIPolishService(
            configurationProvider: { endpoint }, credentialProvider: { _ in "stub" },
            claudeService: ClaudePolishService(session: session, requestTimeLimit: limit),
            session: session, requestTimeLimit: limit
        )
    }

    func testOrdinaryTimeoutCancelsSilentAndTricklingRequests() async {
        for claude in [true, false] {
            for behavior in [StubURLProtocol.Behavior.trickle, .respond(after: 3, streaming: false)] {
                StubURLProtocol.reset()
                StubURLProtocol.behavior = behavior
                let stopped = expectation(description: "network cancelled")
                StubURLProtocol.onStop = { stopped.fulfill() }
                do {
                    _ = try await ordinary(claude: claude, limit: 0.5).polish(text: "hello", modeConfig: mode)
                    XCTFail("Accepted partial or late result")
                } catch {
                    XCTAssertEqual((error as? URLError)?.code, .timedOut)
                    XCTAssertEqual(DictationOutput.fallback("hello", translation: false, error: error)?.text, "hello")
                    let output = DictationOutput.fallback("hello", translation: true, error: error)
                    var history: [String] = []
                    output?.record(raw: "hello", duration: 1) { raw, final, _, translated in
                        XCTAssertEqual(raw, "hello")
                        XCTAssertTrue(translated)
                        history.append(final)
                    }
                    XCTAssertEqual(history, ["hello"])
                    XCTAssertEqual(output?.warning, "翻译失败，已输出原文")
                }
                await fulfillment(of: [stopped], timeout: 2)
            }
        }
    }

    func testTransportCancellationAloneKeepsOriginal() {
        let output = DictationOutput.fallback("hello", translation: false, error: URLError(.cancelled))
        XCTAssertEqual(output?.text, "hello")
        XCTAssertEqual(output?.warning, "润色失败，已输出原文")
    }

    func testFinishReasonWithoutDone() async throws {
        StubURLProtocol.behavior = .finish("stop")
        let result = try await run(makeSubject(limit: 3), streaming: true)
        XCTAssertEqual(result, "done")
    }

    func testRejectedFinishReasonDoesNotDeliverPartialText() async {
        for reason in ["error", "content_filter"] {
            StubURLProtocol.behavior = .finish(reason)
            do {
                _ = try await run(makeSubject(limit: 3), streaming: true)
                XCTFail("Accepted rejected stream")
            } catch {
                XCTAssertEqual(error.localizedDescription, "接口返回失败结束标记")
            }
        }
    }

    func testEarlyEOFDoesNotDeliverPartialText() async {
        StubURLProtocol.behavior = .incomplete
        for claude in [true, false] {
            do {
                if claude {
                    _ = try await ordinary(claude: true, limit: 3).polish(text: "hello", modeConfig: mode)
                } else {
                    _ = try await run(makeSubject(limit: 3), streaming: true)
                }
                XCTFail("Accepted an incomplete stream")
            } catch {
                XCTAssertTrue(error is VowriteError)
                XCTAssertEqual(error.localizedDescription, "接口没有发送结束标记")
            }
        }
    }

    func testNativeClaudeDirectCallStopsMidStream() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let service = ClaudePolishService(session: URLSession(configuration: config), requestTimeLimit: 0.5)
        StubURLProtocol.behavior = .trickle
        let stopped = expectation(description: "Claude cancelled")
        StubURLProtocol.onStop = { stopped.fulfill() }
        do {
            _ = try await service.polish(text: "hello", systemPrompt: "", userPrompt: "hello",
                                         apiKey: "stub", model: "test", baseURL: "https://polish.test", temperature: 0)
            XCTFail("Accepted partial Claude output")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
        await fulfillment(of: [stopped], timeout: 2)
    }

    func testFallbackSelectionDoesNotRestartDeadline() async {
        StubURLProtocol.behavior = .respond(after: 0.7, streaming: false)
        let service = ordinary(claude: false, limit: 3)
        let stopped = expectation(description: "fallback stopped")
        StubURLProtocol.onStop = { stopped.fulfill() }
        let subject = SpeculativePolish(configurationProvider: { self.configuration }, fallbackPolish: { text, mode, _ in
            try await Task.sleep(for: .milliseconds(500))
            return try await service.polish(text: text, modeConfig: mode)
        }, requestTimeLimit: 0.9)
        await assertFails(subject, streaming: false, with: .timedOut)
        await fulfillment(of: [stopped], timeout: 2)
    }

    func testUserCancellationIsNotTimeout() async {
        for claude in [false, true] {
            StubURLProtocol.reset()
            StubURLProtocol.behavior = .trickle
            let sent = expectation(description: "sent partial")
            let stopped = expectation(description: "cancelled")
            StubURLProtocol.onToken = { sent.fulfill() }
            StubURLProtocol.onStop = { stopped.fulfill() }
            let service = ordinary(claude: claude, limit: 3)
            let task = Task { try await service.polish(text: "hello", modeConfig: mode) }
            await fulfillment(of: [sent], timeout: 2)
            task.cancel()
            do {
                _ = try await task.value
                XCTFail("Accepted cancelled output")
            } catch {
                XCTAssertTrue(error is CancellationError)
                XCTAssertNil(DictationOutput.fallback("hello", translation: false, error: error))
            }
            await fulfillment(of: [stopped], timeout: 2)
        }
    }

    func testProductionLimits() {
        XCTAssertEqual(SpeculativePolish.warmUpTimeLimit, 5)
        XCTAssertEqual(SpeculativePolish.requestTimeLimit, 120)
        let subject = SpeculativePolish()
        XCTAssertEqual(subject.session.configuration.timeoutIntervalForResource, 120)

        let started = expectation(description: "HEAD")
        StubURLProtocol.onStart = { started.fulfill() }
        makeSubject().warmUpConnection()
        wait(for: [started], timeout: 2)
        XCTAssertEqual(StubURLProtocol.headTimeout, 5)
    }
}

private final class StubURLProtocol: URLProtocol {
    enum Behavior {
        case respond(after: TimeInterval, streaming: Bool)
        case finish(String)
        case incomplete
        case trickle
        case status(Int)
        case offline
    }

    static var behavior = Behavior.offline
    static var onStart: (() -> Void)?
    static var onStop: (() -> Void)?
    static var onToken: (() -> Void)?
    static var headTimeout: TimeInterval?

    private let queue = DispatchQueue(label: "StubURLProtocol")
    private let stateLock = NSLock()
    private var stopped = false
    private var requestBehavior = Behavior.offline
    private var requestOnStart: (() -> Void)?
    private var requestOnStop: (() -> Void)?
    private var requestOnToken: (() -> Void)?

    static func reset() {
        behavior = .offline
        onStart = nil
        onStop = nil
        onToken = nil
        headTimeout = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        requestBehavior = Self.behavior
        requestOnStart = Self.onStart
        requestOnStop = Self.onStop
        requestOnToken = Self.onToken
        if request.httpMethod == "HEAD" {
            Self.headTimeout = request.timeoutInterval
            // onStart reports the HEAD only when no POST behavior is under test.
            if case .offline = requestBehavior { requestOnStart?() }
            sendHeaders(200)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        requestOnStart?()
        switch requestBehavior {
        case let .respond(delay, streaming):
            queue.asyncAfter(deadline: .now() + delay) {
                guard !self.isStopped else { return }
                self.sendHeaders(200)
                let body = streaming
                    ? Self.event("done") + "data: [DONE]\n\n"
                    : #"{"choices":[{"message":{"content":"done"}}]}"#
                self.send(body)
                self.client?.urlProtocolDidFinishLoading(self)
            }
        case let .finish(reason):
            sendHeaders(200)
            send(Self.event("done"))
            send(#"data: {"choices":[{"delta":{},"finish_reason":"\#(reason)"}]}"# + "\n\n")
            client?.urlProtocolDidFinishLoading(self)
        case .incomplete:
            sendHeaders(200)
            sendToken()
            client?.urlProtocolDidFinishLoading(self)
        case .trickle:
            sendHeaders(200)
            trickle(remaining: 50)
        case let .status(code):
            sendHeaders(code)
            client?.urlProtocolDidFinishLoading(self)
        case .offline:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
    }

    override func stopLoading() {
        stateLock.lock()
        guard !stopped else { stateLock.unlock(); return }
        stopped = true
        stateLock.unlock()
        requestOnStop?()
    }

    private static func event(_ token: String) -> String {
        "data: {\"choices\":[{\"delta\":{\"content\":\"\(token)\"}}]}\n\n"
    }

    /// Sends a token every 0.1 s and finishes successfully after about 5 s.
    private func trickle(remaining: Int) {
        queue.asyncAfter(deadline: .now() + 0.1) {
            guard !self.isStopped else { return }
            guard remaining > 0 else {
                self.client?.urlProtocolDidFinishLoading(self)
                return
            }
            self.sendToken()
            if remaining == 50 { self.requestOnToken?() }
            self.trickle(remaining: remaining - 1)
        }
    }

    private func sendToken() {
        if request.url?.lastPathComponent == "messages" {
            send(#"data: {"type":"content_block_delta","delta":{"text":"x"}}"# + "\n\n")
        } else {
            send(Self.event("x"))
        }
    }

    private var isStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopped
    }

    private func sendHeaders(_ status: Int) {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/event-stream"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }

    private func send(_ body: String) {
        client?.urlProtocol(self, didLoad: Data(body.utf8))
    }
}

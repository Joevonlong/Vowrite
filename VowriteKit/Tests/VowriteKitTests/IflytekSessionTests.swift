import Foundation
import XCTest
@testable import VowriteKit

final class IflytekSessionTests: XCTestCase {
    private final class Socket: IflytekSocket, @unchecked Sendable {
        typealias Message = URLSessionWebSocketTask.Message
        private let lock = NSLock()
        private var frames: [Message]
        private var pending: CheckedContinuation<Message, Error>?
        private var closed = false
        let receiving = XCTestExpectation(description: "waiting for a frame")

        init(_ frames: [Message] = []) { self.frames = frames }
        var isClosed: Bool { lock.withLock { closed } }
        func send(_ message: Message) async throws {}

        func receive() async throws -> Message {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock {
                    if closed {
                        continuation.resume(throwing: CancellationError())
                    } else if frames.isEmpty {
                        pending = continuation
                        receiving.fulfill()
                    } else {
                        continuation.resume(returning: frames.removeFirst())
                    }
                }
            }
        }

        func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
            lock.withLock {
                closed = true
                pending?.resume(throwing: CancellationError())
                pending = nil
            }
        }
    }

    private func run(_ socket: Socket, timeout: Duration = .seconds(2)) async throws -> String {
        defer { XCTAssertTrue(socket.isClosed) }
        return try await IflytekSTTAdapter().performTranscription(
            task: socket, pcmData: Data([0]), appID: "test", language: "zh_cn",
            domain: "iat", receiveTimeout: timeout, maxMessages: 2
        )
    }

    func testFinalFrameAtLimit() async throws {
        let socket = Socket([
            .string(#"{"code":0,"data":{"status":1,"result":{"ws":[{"cw":[{"w":"你"}]}]}}}"#),
            .string(#"{"code":0,"data":{"status":2,"result":{"ws":[{"cw":[{"w":"好"}]}]}}}"#)
        ])
        let result = try await run(socket)
        XCTAssertEqual(result, "你好")
    }

    func testNonFinalAndMalformedFramesCountTowardLimit() async throws {
        let socket = Socket([.string(#"{"code":0,"data":{"status":1}}"#), .string("bad")])
        do {
            _ = try await run(socket)
            XCTFail("Missing final frame")
        } catch IflytekError.incompleteResult {}
    }

    func testSilentServer() async throws {
        do {
            _ = try await run(Socket(), timeout: .milliseconds(50))
            XCTFail("Expected timeout")
        } catch IflytekError.timedOut {}
    }

    func testCancellationUnblocksReceive() async throws {
        let socket = Socket()
        let task = Task { try await self.run(socket, timeout: .seconds(30)) }
        await fulfillment(of: [socket.receiving], timeout: 1)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }

    func testProviderErrorClosesSocket() async throws {
        do {
            _ = try await run(Socket([.string(#"{"code":10105}"#)]))
            XCTFail("Expected provider error")
        } catch VowriteError.apiError(let message) {
            XCTAssertTrue(message.contains("10105"))
        }
    }

    func testInvalidCredentialsCleanUpAudio() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([0]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            _ = try await IflytekSTTAdapter().transcribe(
                audioURL: file, model: "iat", language: nil, prompt: nil,
                apiKey: nil, baseURL: "", provider: .iflytek
            )
            XCTFail("Expected invalid credentials")
        } catch IflytekError.invalidCredentials {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}

import Foundation
import XCTest
@testable import VowriteKit

private final class DeepgramStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "deepgram.invalid"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        #if os(macOS)
        XCTAssertEqual(request.timeoutInterval, 180)
        #else
        XCTAssertEqual(request.timeoutInterval, 60)
        #endif
        XCTAssertEqual(request.url?.path, "/v1/listen")
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let json = #"{"results":{"channels":[{"alternatives":[{"transcript":"done"}]}]}}"#
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class DeepgramRequestTests: XCTestCase {
    private func transcribe(key: String?, base: String) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: file)
        defer {
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
            try? FileManager.default.removeItem(at: file)
        }
        return try await DeepgramSTTAdapter().transcribe(
            audioURL: file, model: "nova-3", language: "en-GB", prompt: nil,
            apiKey: key, baseURL: base, provider: .deepgram
        )
    }

    func testLongRecognitionRequestTimeout() async throws {
        XCTAssertTrue(URLProtocol.registerClass(DeepgramStub.self))
        defer { URLProtocol.unregisterClass(DeepgramStub.self) }
        let text = try await transcribe(key: "stub", base: "https://deepgram.invalid/v1")
        XCTAssertEqual(text, "done")
    }

    func testMissingKeyCleansUp() async throws {
        do {
            _ = try await transcribe(key: nil, base: "https://deepgram.invalid")
            XCTFail("Expected missing key error")
        } catch VowriteError.apiError {}
    }

    func testMalformedURLThrowsAndCleansUp() async throws {
        do {
            _ = try await transcribe(key: "stub", base: "https://bad host.invalid")
            XCTFail("Expected URL error")
        } catch VowriteError.apiError {}
    }
}

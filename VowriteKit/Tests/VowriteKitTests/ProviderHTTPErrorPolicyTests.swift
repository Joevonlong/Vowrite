import XCTest
@testable import VowriteKit

final class ProviderHTTPErrorPolicyTests: XCTestCase {
    func testPublicErrorDiscardsVeryLargeSecretResponseBody() throws {
        let secret = "provider-secret-token-should-never-be-public"
        let body = Data((secret + String(repeating: "x", count: 1_000_000)).utf8)
        let response = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://api.example.com/v1/chat/completions")!,
            statusCode: 429,
            httpVersion: nil,
            headerFields: ["X-Request-ID": "req-safe-123"]
        ))

        let error = ProviderHTTPErrorPolicy.publicError(
            context: .polishRequest,
            response: response,
            discardingResponseBody: body
        )
        let description = error.localizedDescription

        XCTAssertEqual(
            description,
            "Polish API request failed (HTTP 429, request ID: req-safe-123)."
        )
        XCTAssertFalse(description.contains(secret))
        XCTAssertLessThan(description.utf8.count, 160)
    }

    func testRequestIDIsRejectedWhenItContainsUnsafeCharacters() throws {
        let response = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://api.example.com/v1/messages")!,
            statusCode: 500,
            httpVersion: nil,
            headerFields: [
                "Anthropic-Request-ID": "req-safe\r\nAuthorization: provider-secret"
            ]
        ))

        let error = ProviderHTTPErrorPolicy.publicError(
            context: .claudePolishRequest,
            response: response
        )

        XCTAssertEqual(error.localizedDescription, "Claude API request failed (HTTP 500).")
        XCTAssertFalse(error.localizedDescription.contains("provider-secret"))
        XCTAssertFalse(error.localizedDescription.contains("Authorization"))
    }

    func testRequestIDIsBoundedToPublicPolicyLimit() throws {
        let longRequestID = "req-" + String(repeating: "a", count: 500)
        let response = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://api.example.com/v1/audio/transcriptions")!,
            statusCode: 503,
            httpVersion: nil,
            headerFields: ["Request-ID": longRequestID]
        ))

        let error = ProviderHTTPErrorPolicy.publicError(
            context: .sttRequest,
            response: response
        )
        let description = error.localizedDescription
        let requestIDSuffix = try XCTUnwrap(
            description.components(separatedBy: "request ID: ").last
        )
        let requestID = try XCTUnwrap(requestIDSuffix.split(separator: ")", maxSplits: 1).first)

        XCTAssertEqual(requestID.count, ProviderHTTPErrorPolicy.maximumRequestIDLength)
        XCTAssertTrue(requestID.allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || "-_.:".contains($0))
        })
        XCTAssertFalse(description.contains(String(repeating: "a", count: 65)))
    }

    func testProviderMessageCannotLeakThroughLegacyIflytekError() {
        let secret = "provider-secret-in-websocket-message"
        let error = IflytekError.apiError(code: 10105, message: secret)

        XCTAssertEqual(
            error.localizedDescription,
            "iFlytek API request failed (provider code 10105)."
        )
        XCTAssertFalse(error.localizedDescription.contains(secret))
    }
}

extension ProviderHTTPErrorPolicyTests {
    func testLimitScopeUsesProviderSpecificHeadersAndBoundedErrorFields() throws {
        func classify(_ host: String = "api.groq.com", _ headers: [String: String]? = nil,
                      message: String = "", code: String = "", status: Int = 429) throws -> ProviderLimit? {
            let response = try XCTUnwrap(HTTPURLResponse(url: URL(string: "https://\(host)/")!,
                statusCode: status, httpVersion: nil, headerFields: headers))
            let body = try JSONSerialization.data(withJSONObject: ["error": ["message": message, "code": code]])
            let error = ProviderHTTPErrorPolicy.publicError(context: .sttRequest, response: response,
                                                           discardingResponseBody: body)
            XCTAssertEqual(error.localizedDescription, "STT API request failed (HTTP \(status)).")
            if case .limited(let kind, _) = error { return kind }
            return nil
        }
        let exhausted = ["X-RateLimit-Remaining-Requests": "0"]
        XCTAssertEqual(try classify("api.groq.com", exhausted), .quota)
        XCTAssertEqual(try classify("api.openai.com", exhausted), .minute)
        XCTAssertEqual(try classify("api.groq.com", ["x-ratelimit-remaining-tokens": "0"]), .minute)
        XCTAssertEqual(try classify(message: "Rate limit reached on audio seconds per day (ASD)"), .quota)
        XCTAssertEqual(try classify("api.example.com", message: "Monthly quota exceeded"), .quota)
        XCTAssertEqual(try classify(message: "Rate limit reached on tokens per minute (TPM)"), .minute)
        XCTAssertEqual(try classify("api.openai.com", code: "insufficient_quota"), .quota)
        XCTAssertEqual(try classify(message: "Rate limit reached on audio seconds per hour (ASH)"), .minute)
        XCTAssertEqual(try classify(message: "Too many requests"), .minute)
        XCTAssertEqual(try classify(message: "Check both RPM and RPD"), .minute)
        let bare = try XCTUnwrap(HTTPURLResponse(url: URL(string: "https://api.groq.com/")!,
                                                 statusCode: 429, httpVersion: nil, headerFields: nil))
        guard case .limited(.minute, _) = ProviderHTTPErrorPolicy.publicError(context: .sttRequest, response: bare)
        else { return XCTFail("Unknown window should default to a short limit") }
        XCTAssertEqual(try classify("api.groq.com", ["retry-after": "1200"]), .minute)
        XCTAssertNil(try classify("api.groq.com", exhausted, status: 503))
    }
}

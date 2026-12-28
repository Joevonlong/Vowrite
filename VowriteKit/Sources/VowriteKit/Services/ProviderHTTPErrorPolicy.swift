import Foundation

public enum ProviderLimit: String, Sendable {
    case quota, minute

    /// Only Groq defines remaining requests as RPD. Retry delays don't identify the window.
    /// https://console.groq.com/docs/rate-limits
    /// https://developers.openai.com/api/docs/guides/rate-limits
    static func classify(_ response: HTTPURLResponse, body: Data?) -> Self? {
        guard response.statusCode == 429 else { return nil }
        if response.url?.host?.lowercased() == "api.groq.com",
           response.value(forHTTPHeaderField: "x-ratelimit-remaining-requests") == "0" {
            return .quota
        }
        // Never retain or display provider diagnostics. Inspect only small error envelopes.
        guard let body, body.count <= 16_384,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return .minute }
        let error = object["error"] as? [String: Any] ?? object
        let fields = ["code", "type", "message", "error"].compactMap { error[$0] as? String }
        let text = fields.joined(separator: " ").lowercased().replacingOccurrences(of: "_", with: " ")
        let shortWindow = #"\b(per (minute|hour)|rpm|tpm|ash)\b"#
        if text.range(of: shortWindow, options: .regularExpression) != nil { return .minute }
        let longWindow = #"\b(per (day|month)|(daily|monthly) (request |token |usage |spend )?(limit|quota|cap)|rpd|tpd|asd|insufficient quota)\b"#
        return text.range(of: longWindow, options: .regularExpression) == nil ? .minute : .quota
    }
}

/// Builds caller-visible provider failures without exposing provider response bodies.
///
/// Provider bodies can contain echoed prompts, transcripts, credentials, or very large
/// diagnostics. They must never be copied into `localizedDescription` (and therefore
/// into UI or logs). Only a numeric status/code and a bounded, token-safe request ID
/// are allowed through this boundary.
public enum ProviderHTTPErrorPolicy {
    public static let maximumRequestIDLength = 64

    public enum Context: String, Sendable {
        case polishRequest = "Polish API request"
        case polishStreamingRequest = "Polish streaming request"
        case claudePolishRequest = "Claude API request"
        case connectionTest = "Connection test"
        case claudeConnectionTest = "Claude connection test"
        case sttConnectionTest = "STT connection test"
        case deepgramConnectionTest = "Deepgram connection test"
        case sttRequest = "STT API request"
        case deepgramSTTRequest = "Deepgram STT request"
        case qwenASRRequest = "Qwen ASR request"
        case qwenASRSubmitRequest = "Qwen ASR submit request"
        case qwenASRStatusRequest = "Qwen ASR status request"
        case qwenASRTask = "Qwen ASR task"
        case iflytekSTTRequest = "iFlytek API request"
    }

    /// Produces an error from response metadata only. The response body is never read.
    public static func publicError(
        context: Context,
        response: HTTPURLResponse
    ) -> VowriteError {
        httpError(context: context, response: response, body: nil)
    }

    /// The only information allowed out of a 429 body is its limit category.
    public static func publicError(
        context: Context,
        response: HTTPURLResponse,
        discardingResponseBody body: Data
    ) -> VowriteError {
        httpError(context: context, response: response, body: body)
    }

    private static func httpError(context: Context, response: HTTPURLResponse, body: Data?) -> VowriteError {
        let error = makeError(
            context: context,
            codeDescription: "HTTP \(response.statusCode)",
            requestID: requestID(from: response)
        )
        guard let kind = ProviderLimit.classify(response, body: body),
              case .apiError(let message) = error else { return error }
        return .limited(kind, message)
    }

    /// Produces a sanitized error for provider protocols that expose a numeric code
    /// outside HTTP status (for example, a WebSocket message).
    public static func publicError(
        context: Context,
        providerCode: Int,
        requestID: String? = nil
    ) -> VowriteError {
        makeError(
            context: context,
            codeDescription: "provider code \(providerCode)",
            requestID: sanitizedRequestID(requestID)
        )
    }

    /// Produces a sanitized semantic provider failure when no numeric code is available.
    public static func publicError(
        context: Context,
        requestID: String? = nil
    ) -> VowriteError {
        makeError(
            context: context,
            codeDescription: nil,
            requestID: sanitizedRequestID(requestID)
        )
    }

    /// Produces a semantic provider failure while still preserving a safe request ID
    /// from HTTP response metadata. The successful HTTP status is intentionally omitted.
    public static func publicError(
        context: Context,
        responseMetadata response: HTTPURLResponse
    ) -> VowriteError {
        makeError(
            context: context,
            codeDescription: nil,
            requestID: requestID(from: response)
        )
    }

    private static let requestIDHeaderNames = [
        "Request-ID",
        "X-Request-ID",
        "OpenAI-Request-ID",
        "Anthropic-Request-ID",
        "X-DashScope-Request-ID",
        "X-DG-Request-ID",
        "DG-Request-ID",
        "CF-Ray",
    ]

    private static let allowedRequestIDCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.:"
    )

    private static func requestID(from response: HTTPURLResponse) -> String? {
        for headerName in requestIDHeaderNames {
            if let requestID = sanitizedRequestID(response.value(forHTTPHeaderField: headerName)) {
                return requestID
            }
        }
        return nil
    }

    private static func sanitizedRequestID(_ rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.unicodeScalars.allSatisfy({ allowedRequestIDCharacters.contains($0) }) else {
            return nil
        }
        return String(trimmed.prefix(maximumRequestIDLength))
    }

    private static func makeError(
        context: Context,
        codeDescription: String?,
        requestID: String?
    ) -> VowriteError {
        let details = [codeDescription, requestID.map { "request ID: \($0)" }].compactMap { $0 }
        let suffix = details.isEmpty ? "" : " (\(details.joined(separator: ", ")))"
        return .apiError("\(context.rawValue) failed\(suffix).")
    }
}

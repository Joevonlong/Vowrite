import Foundation

/// STT adapter for Deepgram's `/listen` endpoint.
/// Uses Token auth (not Bearer) and raw binary body (not multipart).
struct DeepgramSTTAdapter: STTAdapter {

    func transcribe(
        audioURL: URL,
        model: String,
        language: String?,
        prompt: String?,
        apiKey: String?,
        baseURL: String,
        provider: APIProvider
    ) async throws -> String {
        defer { try? FileManager.default.removeItem(at: audioURL) }
        guard let apiKey = apiKey, !apiKey.isEmpty else {
            throw VowriteError.apiError("Deepgram API key is required for STT.")
        }

        guard var components = URLComponents(string: "\(baseURL)/listen"),
              let scheme = components.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = components.host, !host.isEmpty else {
            throw VowriteError.apiError("Invalid Deepgram URL")
        }
        var queryItems = [
            URLQueryItem(name: "model", value: model),
            URLQueryItem(name: "smart_format", value: "true"),
        ]
        // F-079: Deepgram's /listen API accepts full BCP-47 region tags
        // (e.g. "en-GB") directly — no downgrade needed.
        if let language = LanguageConfig.deepgramLanguage(for: language), !language.isEmpty {
            queryItems.append(URLQueryItem(name: "language", value: language))
        }
        components.queryItems = queryItems

        guard let url = components.url else {
            throw VowriteError.apiError("Invalid Deepgram URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")
        #if os(macOS)
        request.timeoutInterval = TimeInterval(DictationWait.recognitionCap)
        #else
        request.timeoutInterval = 60
        #endif

        let audioData = try Data(contentsOf: audioURL)
        request.httpBody = audioData

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw VowriteError.networkError("Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            throw ProviderHTTPErrorPolicy.publicError(
                context: .deepgramSTTRequest,
                response: httpResponse,
                discardingResponseBody: data
            )
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [String: Any],
              let channels = results["channels"] as? [[String: Any]],
              let firstChannel = channels.first,
              let alternatives = firstChannel["alternatives"] as? [[String: Any]],
              let firstAlt = alternatives.first,
              let transcript = firstAlt["transcript"] as? String
        else {
            throw VowriteError.apiError("Failed to parse Deepgram response")
        }

        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

import Foundation

/// STT adapter for OpenAI-compatible `/audio/transcriptions` endpoints.
/// Covers: OpenAI, Groq, SiliconFlow, Together, Ollama, Custom.
struct OpenAISTTAdapter: STTAdapter {

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func transcribe(
        audioURL: URL,
        model: String,
        language: String?,
        prompt: String?,
        apiKey: String?,
        baseURL: String,
        provider: APIProvider
    ) async throws -> String {
        // V-021: always clean up the recording temp file, even on failure.
        defer { try? FileManager.default.removeItem(at: audioURL) }

        let endpoint = "\(baseURL)/audio/transcriptions"

        let boundary = UUID().uuidString
        var request = URLRequest(url: try URL.validated(endpoint, label: "STT transcription endpoint"))
        request.httpMethod = "POST"
        if let apiKey = apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        #if os(macOS)
        request.timeoutInterval = TimeInterval(DictationWait.recognitionCap)
        #else
        request.timeoutInterval = 60
        #endif
        provider.applyHeaders(to: &request)

        let audioData = try Data(contentsOf: audioURL)

        let fileSizeMB = Double(audioData.count) / (1024 * 1024)
        if fileSizeMB > 25 {
            throw VowriteError.apiError("录音文件过大（\(String(format: "%.1f", fileSizeMB))MB），Whisper 限制 25MB。请缩短录音时间。")
        }

        var body = Data()
        body.appendMultipart(boundary: boundary, name: "model", value: model)
        let jsonResponseModel =
            (model.hasPrefix("gpt-4o-transcribe") || model.hasPrefix("gpt-4o-mini-transcribe")) &&
            !model.contains("diarize")
        body.appendMultipart(
            boundary: boundary,
            name: "response_format",
            value: jsonResponseModel ? "json" : "text"
        )

        if let language = language, !language.isEmpty {
            // F-079: Whisper's `language` field only accepts ISO-639-1 main
            // codes — downgrade a region variant tag (e.g. "zh-TW") before
            // sending. Plain codes pass through unchanged.
            let languageCode = transcriptionLanguageCode(language, model: model)
            if provider == .openai && model == "gpt-transcribe" {
                body.appendMultipart(boundary: boundary, name: "languages[]", value: languageCode)
            } else {
                body.appendMultipart(boundary: boundary, name: "language", value: languageCode)
            }
        }
        if let prompt = prompt, !prompt.isEmpty {
            body.appendMultipart(boundary: boundary, name: "prompt", value: prompt)
        }

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw VowriteError.networkError("Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            throw ProviderHTTPErrorPolicy.publicError(
                context: .sttRequest,
                response: httpResponse,
                discardingResponseBody: data
            )
        }
        if jsonResponseModel {
            struct TranscriptionResponse: Decodable { let text: String }
            guard let decoded = try? JSONDecoder().decode(TranscriptionResponse.self, from: data) else {
                throw VowriteError.apiError("Failed to decode STT JSON response")
            }
            return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw VowriteError.apiError("Failed to decode STT response")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func transcriptionLanguageCode(_ language: String, model: String) -> String {
        let normalized = language.lowercased().replacingOccurrences(of: "_", with: "-")
        if providerSupportsRegionHints(model: model) {
            switch normalized {
            case "zh-cn", "zh-sg": return "zh-cn"
            case "zh-tw": return "zh-tw"
            case "zh-hk": return "zh-hk"
            default: break
            }
        }
        return LanguageConfig.whisperMainCode(from: language)
    }

    private func providerSupportsRegionHints(model: String) -> Bool {
        model == "gpt-transcribe"
    }
}

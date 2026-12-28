import Foundation

public enum APIConnectionTester {
    public static func testChatCompletion(
        configuration: APIEndpointConfiguration,
        apiKeyOverride: String? = nil,
        session: URLSession = .shared
    ) async throws {
        let apiKey = apiKeyOverride?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? configuration.key
        let payload = chatCompletionProbePayload(configuration: configuration)

        // Claude uses its own Messages API
        if configuration.provider == .claude {
            try await testClaudeConnection(configuration: configuration, apiKey: apiKey, payload: payload, session: session)
            return
        }

        let endpoint = "\(configuration.resolvedBaseURL)/chat/completions"
        guard let url = URL(string: endpoint) else {
            throw VowriteError.apiError("Invalid base URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        if let apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        // Provider-specific headers (e.g. OpenRouter requires HTTP-Referer)
        configuration.provider.applyHeaders(to: &request)

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw VowriteError.networkError("Invalid response")
        }

        guard httpResponse.statusCode == 200 else {
            throw ProviderHTTPErrorPolicy.publicError(
                context: .connectionTest,
                response: httpResponse,
                discardingResponseBody: data
            )
        }
    }

    // MARK: - Claude Connection Test

    private static func testClaudeConnection(
        configuration: APIEndpointConfiguration,
        apiKey: String?,
        payload: [String: Any],
        session: URLSession
    ) async throws {
        let endpoint = "\(configuration.resolvedBaseURL)/messages"
        guard let url = URL(string: endpoint) else {
            throw VowriteError.apiError("Invalid Claude base URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = 15

        if let apiKey {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw VowriteError.networkError("Invalid response")
        }

        guard httpResponse.statusCode == 200 else {
            throw ProviderHTTPErrorPolicy.publicError(
                context: .claudeConnectionTest,
                response: httpResponse,
                discardingResponseBody: data
            )
        }
    }

    /// Pure probe payload construction used by both OpenAI-compatible and
    /// Claude-native connection tests. Probe requests obey the same model
    /// safety and per-model override rules as production dictation requests.
    static func chatCompletionProbePayload(
        configuration: APIEndpointConfiguration
    ) -> [String: Any] {
        let provider = configuration.provider
        let model = ProviderModelSafetyRules.safeModel(
            providerID: provider.providerID,
            capability: .polish,
            storedModel: configuration.resolvedModel
        )
        let overrides = ProviderRegistry.shared.polishOverrides(
            providerID: provider.providerID,
            modelID: model
        )
        var payload: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "Say hi"]],
            "max_tokens": 5
        ]
        applyPolishOverrides(to: &payload, overrides: overrides)
        return payload
    }

    // MARK: - STT Connection Test

    /// User-initiated probe. Only synthetic silence is sent, never a recording.
    public static func testSTTConnection(
        configuration: APIEndpointConfiguration,
        apiKeyOverride: String? = nil,
        session: URLSession = .shared
    ) async throws {
        _ = try await PolishDeadline.run(seconds: 15) {
            do { try await probeSpeech(configuration, apiKeyOverride, session) }
            catch VowriteError.apiError("Qwen ASR: failed to parse transcription from response") where configuration.provider == .qwen {
                // The adapter only reaches transcription parsing after HTTP 200. Silence may have no text.
            }
            return ""
        }
    }
    private static func probeSpeech(_ configuration: APIEndpointConfiguration, _ apiKeyOverride: String?, _ session: URLSession) async throws {
        guard configuration.provider.hasSTTSupport else {
            throw VowriteError.apiError("\(configuration.provider.rawValue) doesn't support STT")
        }

        if configuration.provider == .doubaoSpeech {
            try await testDoubaoSpeechConnection(
                configuration: configuration,
                apiKeyOverride: apiKeyOverride,
                session: session
            )
            return
        }

        let provider = configuration.provider
        let key = apiKeyOverride?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? configuration.key
        let base = configuration.resolvedBaseURL
        let model = ProviderModelSafetyRules.safeModel(providerID: provider.providerID, capability: .stt, storedModel: configuration.resolvedModel)
        if provider == .qwen {
            let probe = try DoubaoSTTAdapter.makeSilentProbeWAV()
            defer { try? FileManager.default.removeItem(at: probe) }
            _ = try await QwenSTTAdapter(session: session).transcribe(
                audioURL: probe, model: model, language: nil, prompt: nil,
                apiKey: key, baseURL: base, provider: provider)
            return
        }
        guard provider != .iflytek, provider != .sherpa else {
            throw VowriteError.apiError("Automatic speech check unavailable")
        }

        let wav = SoundFeedback.wavData(samples: Array(repeating: 0, count: 1600),
                                        sampleRate: 16000, channels: 1, bitsPerSample: 16)
        var request: URLRequest
        if provider == .deepgram {
            var components = URLComponents(string: "\(base)/listen")
            components?.queryItems = [URLQueryItem(name: "model", value: model)]
            guard let url = components?.url else { throw VowriteError.apiError("Invalid Deepgram URL") }
            request = URLRequest(url: url)
            if let key { request.setValue("Token \(key)", forHTTPHeaderField: "Authorization") }
            request.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
            request.httpBody = wav
        } else {
            request = URLRequest(url: try URL.validated("\(base)/audio/transcriptions", label: "STT endpoint"))
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            provider.applyHeaders(to: &request)
            let boundary = UUID().uuidString
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            var body = Data()
            body.appendMultipart(boundary: boundary, name: "model", value: model)
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"probe.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
            body.append(wav)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            request.httpBody = body
        }
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw VowriteError.networkError("Invalid response")
        }

        guard httpResponse.statusCode == 200 else {
            throw ProviderHTTPErrorPolicy.publicError(
                context: .sttConnectionTest,
                response: httpResponse,
                discardingResponseBody: data
            )
        }
    }

    /// Doubao Speech does not expose an OpenAI `/models` endpoint. Test the
    /// configured key against the same Flash adapter used for dictation, using
    /// a generated all-zero WAV so no recorded audio is ever uploaded.
    private static func testDoubaoSpeechConnection(
        configuration: APIEndpointConfiguration,
        apiKeyOverride: String?,
        session: URLSession
    ) async throws {
        let override = apiKeyOverride?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let apiKey = override ?? configuration.key
        guard let apiKey else {
            throw VowriteError.apiError("A Doubao Speech console API Key is required for the connection test.")
        }

        let probeURL = try DoubaoSTTAdapter.makeSilentProbeWAV()
        defer { try? FileManager.default.removeItem(at: probeURL) }
        _ = try await DoubaoSTTAdapter(session: session).transcribe(
            audioURL: probeURL,
            model: configuration.model,
            language: nil,
            prompt: nil,
            apiKey: apiKey,
            baseURL: APIEndpointConfiguration.normalizeBaseURL(configuration.baseURL, provider: .doubaoSpeech),
            provider: .doubaoSpeech
        )
    }
}

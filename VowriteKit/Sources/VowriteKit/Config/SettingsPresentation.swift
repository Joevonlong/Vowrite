import Foundation

public enum SettingsField: String, Identifiable {
    case provider, model, url
    public var id: String { rawValue }
}

public extension APIProvider {
    func keyCheckMessage(_ error: Error) -> String {
        if self == .doubaoSpeech, error.localizedDescription.contains("HTTP 403") { return doubaoAccessMessage }
        if canKeepUncheckedKey(after: error) { return checkMessage(error) }
        return interfaceText("\(settingsName) 不接受这个密钥。确认复制完整、服务商没选错，再粘贴一次。",
                             "\(settingsName) didn’t accept this key. Check that it is complete and for the right provider, then paste it again.")
    }

    var keyInstructions: [String] {
        let use = hasSTTSupport
            ? (hasPolishSupport ? interfaceText("识别语音、整理文字", "recognise speech and polish text") : interfaceText("识别语音", "recognise speech"))
            : interfaceText("整理和翻译文字，不管识别语音", "polish and translate text, not to recognise speech")
        return [
            interfaceText("密钥是一串字符，让 Vowrite 用你自己的 \(settingsName) 账号\(use)。",
                          "A key is a line of characters that lets Vowrite use your own \(settingsName) account to \(use)."),
            interfaceText("1. 打开 \(settingsName) 网站，登录或注册", "1. Open the \(settingsName) website and sign in or sign up"),
            interfaceText("2. 新建一个密钥，复制", "2. Create a key and copy it"),
            interfaceText("3. 回到这里粘贴", "3. Come back and paste it here")
        ]
    }

    var settingsName: String {
        switch self {
        case .custom: interfaceText("自定义服务", "Custom service")
        case .kimi: "Kimi"
        case .volcengine: interfaceText("火山引擎", "Volcengine")
        case .doubaoSpeech: interfaceText("豆包语音", "Doubao Speech")
        case .qwen: interfaceText("通义千问", "Qwen")
        case .zhipu: interfaceText("智谱清言", "Zhipu")
        case .qianfan: interfaceText("百度千帆", "Baidu Qianfan")
        case .iflytek: interfaceText("讯飞", "iFlytek")
        case .siliconflow: interfaceText("硅基流动", "SiliconFlow")
        default: rawValue
        }
    }
}

public extension SplitAPIConfiguration {
    internal static func allowedSchemes(for provider: APIProvider, mobile: Bool) -> [String] {
        if provider == .iflytek { return ["wss"] }
        return provider == .custom && mobile ? ["https"] : ["https", "http"]
    }

    var settingsIssue: (speech: Bool, message: String, field: SettingsField)? {
        for speech in [true, false] {
            let endpoint = speech ? stt : polish
            let name = endpoint.provider.settingsName
            let choices = speech ? APIProvider.availableSTTCases : APIProvider.availablePolishCases
            guard choices.contains(endpoint.provider) else {
                return (speech, interfaceText("\(name) 不可用", "\(name) unavailable"), .provider)
            }
            let schemes = Self.allowedSchemes(for: endpoint.provider, mobile: Mode.isMobile)
            guard let url = URL(string: endpoint.resolvedBaseURL), url.host?.isEmpty == false, schemes.contains(url.scheme ?? "") else {
                return (speech, interfaceText("\(name) 需要有效的接口地址", "\(name) needs a valid base URL"), endpoint.provider == .custom ? .url : .provider)
            }
            if endpoint.resolvedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (speech, interfaceText("\(name) 缺模型", "\(name) needs a model"), .model)
            }
        }
        return nil
    }
    @MainActor func keyboardIssues(_ modes: ModeManager) -> (dictation: String?, translation: String?) {
        let translation = modes.currentMode.isTranslation ? modes.currentMode : modes.modes.first { $0.isTranslation }
        return keyboardIssues(mic: modes.dictationMode, translation: translation ?? modes.currentMode)
    }

    func keyboardIssues(mic: Mode, translation: Mode, hasKey: (APIEndpointConfiguration) -> Bool = { $0.hasKey })
        -> (dictation: String?, translation: String?) {
        let issue = settingsIssue
        if let issue, issue.speech { return (issue.message, nil) }
        if stt.requiresAPIKey && !hasKey(stt) {
            let name = stt.provider.settingsName
            return (interfaceText("还没填 \(name) 的密钥，现在说话不会出字", "Missing API key for \(name). Dictation won’t work."), nil)
        }
        guard mic.polishEnabled || translation.polishEnabled else { return (nil, nil) }
        let missing = polish.requiresAPIKey && !hasKey(polish)
        guard issue != nil || missing else { return (nil, nil) }
        let reason = issue?.message ?? interfaceText("还没填 \(polish.provider.settingsName) 的密钥", "Missing key for \(polish.provider.settingsName)")
        let message = reason + interfaceText("，翻译和润色用不了", ". Translation and polish are unavailable.")
        return mic.polishEnabled ? (message, nil) : (nil, message)
    }

    var providers: [APIProvider] { stt.provider == polish.provider ? [stt.provider] : [stt.provider, polish.provider] }
    var missingKeys: [APIProvider] { providers.filter { $0.requiresAPIKey && ($0 == stt.provider ? !stt.hasKey : !polish.hasKey) } }
    var summary: String { providers.map(\.settingsName).joined(separator: " + ") }

    func check(_ provider: APIProvider? = nil, candidate: String? = nil) async throws {
        if provider == nil || provider == stt.provider {
            try await APIConnectionTester.testSTTConnection(configuration: stt, apiKeyOverride: candidate)
        }
        if provider == nil || provider == polish.provider {
            try await APIConnectionTester.testChatCompletion(configuration: polish, apiKeyOverride: candidate)
        }
    }
}

public func canKeepUncheckedKey(after error: Error) -> Bool {
    error.localizedDescription.range(of: #"HTTP (401|403)\b"#, options: .regularExpression) == nil
}

private var doubaoAccessMessage: String {
    interfaceText("密钥不对，或没有开通这个服务", "Invalid key or service not enabled.")
}

public func checkMessage(_ error: Error) -> String {
    let reason = error.localizedDescription
    if reason.contains("Doubao Speech rejected"), reason.contains("HTTP 403") {
        return doubaoAccessMessage
    }
    if !canKeepUncheckedKey(after: error) { return interfaceText("密钥无效，请重新复制", "Invalid key. Copy it again.") }
    if reason.contains("HTTP 429") { return interfaceText("额度受限，请稍后重试", "Rate or quota limit. Retry later.") }
    if case VowriteError.networkError = error { return interfaceText("没连上，稍后再查", "Couldn’t connect. Check again later.") }
    if case VowriteError.limited = error { return interfaceText("额度受限，请稍后重试", "Rate or quota limit. Retry later.") }
    if error is URLError { return interfaceText("没连上，稍后再查", "Couldn’t connect. Check again later.") }
    return interfaceText("检查失败，请重试", "Check failed. Try again.")
}

public extension SupportedLanguage {
    var settingsName: String {
        if self == .auto { return interfaceText("自动识别", "Automatic") }
        let locale = Locale(identifier: interfaceText("zh-Hans", "en"))
        return locale.localizedString(forIdentifier: rawValue) ?? displayName
    }
}

public extension Mode {
    var settingsSource: SupportedLanguage {
        get { language.flatMap(SupportedLanguage.init(rawValue:)) ?? LanguageConfig.globalLanguage }
        set { language = newValue.rawValue }
    }
}

#if os(macOS)
public extension APIEndpointConfiguration {
    private static func cacheKey(_ provider: APIProvider, speech: Bool) -> String {
        "settings.\(speech ? "speech" : "polish").\(provider.providerID)"
    }

    func rememberEndpoint(speech: Bool, defaults: UserDefaults = VowriteStorage.defaults) {
        guard provider == .custom || provider == .ollama else { return }
        guard let url = URLComponents(string: baseURL), url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return }
        let key = Self.cacheKey(provider, speech: speech)
        defaults.set(["model": model, "url": baseURL], forKey: key)
    }

    static func selectedEndpoint(_ provider: APIProvider, speech: Bool, defaults: UserDefaults = VowriteStorage.defaults) -> Self {
        let saved = defaults.dictionary(forKey: cacheKey(provider, speech: speech))
        return .init(provider: provider, model: saved?["model"] as? String ?? (speech ? provider.defaultSTTModel : provider.defaultPolishModel),
                     baseURL: saved?["url"] as? String)
    }
}
#endif

public extension ModeManager {
    var settingsTranslation: Mode? { modes.first { $0.isBuiltin && $0.isTranslation } }
    var settingsTarget: SupportedLanguage {
        guard let raw = settingsTranslation?.targetLanguage, let value = SupportedLanguage(rawValue: raw), value != .auto else { return .en }
        return value
    }
}

public enum WritingDefaults {
    public static var templates: [(String, String)] { [
        (interfaceText("正式", "Formal"), interfaceText("用正式、专业的语气，清楚简洁。", "Use a formal, professional tone. Clear and concise.")),
        (interfaceText("随意", "Casual"), interfaceText("自然口语，放松一点。", "Keep it natural and relaxed.")),
        (interfaceText("学术", "Academic"), interfaceText("用学术写法，术语准确。", "Academic style with precise terms.")),
        (interfaceText("创意", "Creative"), interfaceText("可以有画面感，用词生动。", "Vivid language is welcome.")),
        (interfaceText("技术", "Technical"), interfaceText("技术词原样保留，准确不含糊。", "Keep technical terms exactly as said."))
    ] }
}

public enum DictionaryInput {
    public static func split(_ input: String) -> [String] {
        input.split(whereSeparator: { $0 == "," || $0 == "，" || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

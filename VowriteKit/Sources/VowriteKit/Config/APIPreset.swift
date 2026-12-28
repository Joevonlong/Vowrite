import Foundation

private let prefersChineseLanguage = Locale.preferredLanguages.first?.hasPrefix("zh") == true

public struct UserAPIPreset: Codable, Identifiable, Equatable {
    public let id: UUID
    public var name: String
    public var configuration: SplitAPIConfiguration

    public init(id: UUID, name: String, configuration: SplitAPIConfiguration) {
        self.id = id
        self.name = name
        self.configuration = configuration
    }
}

public enum BuiltInAPIPreset: String, CaseIterable, Identifiable {
    case recommended
    case openAIAllInOne
    case siliconflowKimi
    case localOllama
    case localMLX
    case groqOnly

    public var id: String {
        "builtin:\(rawValue)"
    }

    /// True only when every endpoint has a production request path in this
    /// build. The legacy ID remains decodable for explicit upgrade recovery.
    public var isRuntimeEligible: Bool {
        self != .localOllama
    }

    public var name: String {
        switch self {
        case .groqOnly: return prefersChineseLanguage ? "只用 Groq" : "Groq only"
        case .recommended: return "Recommended"
        case .openAIAllInOne: return "OpenAI all-in-one"
        case .siliconflowKimi: return "SiliconFlow + Kimi"
        case .localOllama: return "Sherpa + Ollama"
        case .localMLX: return "Groq STT + MLX Polish"
        }
    }

    public var summary: String {
        switch self {
        case .groqOnly:
            return prefersChineseLanguage ? "Groq 语音识别和润色" : "Groq STT and polish"
        case .recommended:
            return "Groq STT + DeepSeek polish"
        case .openAIAllInOne:
            return "OpenAI handles both STT and polish"
        case .siliconflowKimi:
            return "SiliconFlow STT (SenseVoice) + Kimi polish"
        case .localOllama:
            return "Offline Sherpa STT + local Ollama polish"
        case .localMLX:
            return "Groq STT + local MLX polish (Apple Silicon optimized)"
        }
    }

    public var configuration: SplitAPIConfiguration {
        switch self {
        case .groqOnly:
            return SplitAPIConfiguration(
                stt: APIEndpointConfiguration(provider: .groq, model: APIProvider.groq.defaultSTTModel),
                polish: APIEndpointConfiguration(provider: .groq, model: APIProvider.groq.defaultPolishModel)
            )
        case .recommended:
            return .recommended
        case .openAIAllInOne:
            return SplitAPIConfiguration(
                stt: APIEndpointConfiguration(provider: .openai, model: "gpt-4o-mini-transcribe"),
                polish: APIEndpointConfiguration(provider: .openai, model: "gpt-5.4-mini")
            )
        case .siliconflowKimi:
            return SplitAPIConfiguration(
                stt: APIEndpointConfiguration(provider: .siliconflow, model: "FunAudioLLM/SenseVoiceSmall"),
                polish: APIEndpointConfiguration(provider: .kimi, model: "kimi-k2.6")
            )
        case .localOllama:
            return SplitAPIConfiguration(
                stt: APIEndpointConfiguration(
                    provider: .sherpa,
                    model: "sensevoice-small",
                    baseURL: APIProvider.sherpa.defaultBaseURL
                ),
                polish: APIEndpointConfiguration(
                    provider: .ollama,
                    model: "qwen3:8b",
                    baseURL: APIProvider.ollama.defaultBaseURL
                )
            )
        case .localMLX:
            return SplitAPIConfiguration(
                stt: APIEndpointConfiguration(provider: .groq, model: "whisper-large-v3-turbo"),
                polish: APIEndpointConfiguration(
                    provider: .mlxServer,
                    model: "mlx-community/Qwen3.5-9B-MLX-4bit",
                    baseURL: APIProvider.mlxServer.defaultBaseURL
                )
            )
        }
    }
}

public struct APIPresetOption: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let summary: String
    public let configuration: SplitAPIConfiguration
    public let isBuiltIn: Bool
    public let userPresetID: UUID?

    public init(id: String, name: String, summary: String, configuration: SplitAPIConfiguration, isBuiltIn: Bool, userPresetID: UUID?) {
        self.id = id
        self.name = name
        self.summary = summary
        self.configuration = configuration
        self.isBuiltIn = isBuiltIn
        self.userPresetID = userPresetID
    }
}

public enum APIPresetStore {
    private static let userPresetsKey = StorageKeys.splitAPIUserPresets

    public static var builtInPresets: [APIPresetOption] {
        BuiltInAPIPreset.allCases
            .filter { preset in
                guard preset.isRuntimeEligible else { return false }
                #if os(iOS)
                return preset != .localOllama && preset != .localMLX
                #else
                return true
                #endif
            }
            .map {
                APIPresetOption(
                    id: $0.id,
                    name: $0.name,
                    summary: $0.summary,
                    configuration: $0.configuration,
                    isBuiltIn: true,
                    userPresetID: nil
                )
            }
    }

    public static var userPresets: [UserAPIPreset] {
        get {
            ProviderModelConfigurationLock.readSnapshot {
                loadUserPresets(from: VowriteStorage.defaults)
            }
        }
        set {
            ProviderModelConfigurationLock.performMutation {
                writeUserPresets(newValue, to: VowriteStorage.defaults)
            }
        }
    }

    public static var allPresets: [APIPresetOption] {
        builtInPresets + userPresets.map {
            APIPresetOption(
                id: userPresetID(for: $0.id),
                name: $0.name,
                summary: summary(for: $0.configuration),
                configuration: $0.configuration,
                isBuiltIn: false,
                userPresetID: $0.id
            )
        }
    }

    public static func preset(for id: String) -> APIPresetOption? {
        allPresets.first { $0.id == id }
    }

    public static func matchingPreset(for configuration: SplitAPIConfiguration) -> APIPresetOption? {
        allPresets.first { $0.configuration == configuration }
    }

    @discardableResult
    public static func saveUserPreset(name: String, configuration: SplitAPIConfiguration) -> UserAPIPreset {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = UserAPIPreset(
            id: UUID(),
            name: trimmedName.isEmpty ? defaultPresetName(for: configuration) : trimmedName,
            configuration: configuration
        )
        ProviderModelConfigurationLock.performMutation {
            var presets = loadUserPresets(from: VowriteStorage.defaults)
            presets.append(preset)
            writeUserPresets(presets, to: VowriteStorage.defaults)
        }
        return preset
    }

    public static func deleteUserPreset(id: UUID) {
        ProviderModelConfigurationLock.performMutation {
            var presets = loadUserPresets(from: VowriteStorage.defaults)
            presets.removeAll { $0.id == id }
            writeUserPresets(presets, to: VowriteStorage.defaults)
        }
    }

    public static func defaultPresetName(for configuration: SplitAPIConfiguration) -> String {
        "\(configuration.stt.provider.rawValue) + \(configuration.polish.provider.rawValue)"
    }

    public static func summary(for configuration: SplitAPIConfiguration) -> String {
        "\(configuration.stt.provider.rawValue) STT + \(configuration.polish.provider.rawValue) polish"
    }

    public static func userPresetID(for id: UUID) -> String {
        "user:\(id.uuidString.lowercased())"
    }

    private static func loadUserPresets(from defaults: UserDefaults) -> [UserAPIPreset] {
        guard let data = defaults.data(forKey: userPresetsKey),
              let presets = try? JSONDecoder().decode([UserAPIPreset].self, from: data) else {
            return []
        }
        return presets.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func writeUserPresets(_ presets: [UserAPIPreset], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: userPresetsKey)
    }
}

/// Only non-sensitive navigation and capability flags belong in setup progress.
public struct VoiceSetup: Equatable {
    public enum Step: Int, CaseIterable, Codable {
        case uses, microphone, keys, first, keyboard, practice, remaining
    }

    public static let plans: [BuiltInAPIPreset] = [.groqOnly, .openAIAllInOne, .recommended, .siliconflowKimi]

    /// Check before migration creates the default endpoints on first launch.
    public static func isNewInstallation(shared: UserDefaults, legacy: UserDefaults) -> Bool {
        let saved = [StorageKeys.splitAPISelectedPresetID, StorageKeys.splitAPISTTProvider,
                     StorageKeys.splitAPIPolishProvider, StorageKeys.splitAPISTTModel, StorageKeys.splitAPIPolishModel,
                     StorageKeys.splitAPISTTBaseURL, StorageKeys.splitAPIPolishBaseURL]
        let previous = ["apiProvider", "apiBaseURL", "apiSTTModel", "apiPolishModel", "dualAPI_enabled"]
        return !shared.bool(forKey: StorageKeys.hasCompletedOnboarding) &&
            !shared.bool(forKey: StorageKeys.splitAPIMigrationV1Complete) &&
            saved.allSatisfy { shared.object(forKey: $0) == nil } &&
            previous.allSatisfy { legacy.object(forKey: $0) == nil }
    }

    public var microphone = false
    public var speech = false
    public var polish = false
    public var keyboard = false
    public var fullAccess: Bool?
    public var raw: Bool { speech && !polish }
    public var canSpeak: Bool { microphone && speech }
    public var canPractice: Bool { canSpeak && keyboard && fullAccess != false }
    public var missing: [Step] {
        var steps: [Step] = []
        if !microphone { steps.append(.microphone) }
        if !speech { steps.append(.keys) }
        if !keyboard || fullAccess != true { steps.append(.keyboard) }
        return steps
    }

    public init() {}

    public mutating func check(_ configuration: SplitAPIConfiguration, available: (APIEndpointConfiguration) -> Bool) {
        speech = available(configuration.stt)
        polish = available(configuration.polish)
    }

    public func next(after step: Step, repairing: Bool = false) -> Step? {
        for target in Step.allCases where target.rawValue > step.rawValue {
            switch target {
            case .first where !canSpeak || repairing: continue
            case .practice where !canPractice: continue
            case .remaining: return missing.isEmpty ? nil : .remaining
            case .microphone, .keys, .keyboard:
                if repairing && !missing.contains(target) { continue }
            default: break
            }
            return target
        }
        return nil
    }

    public func resume(_ step: Step) -> Step {
        switch step {
        case .first, .practice:
            if !microphone { return .microphone }
            if !speech { return .keys }
            if step == .practice && !canPractice { return .keyboard }
        default: break
        }
        return step
    }

    public func back(from step: Step) -> Step {
        if step == .keyboard && !canSpeak { return .keys }
        return Step(rawValue: step.rawValue - 1) ?? .uses
    }
}

extension VoiceSetup {
    /// Short-lived rendezvous between the focused exercise field and direct keyboard recording.
    public struct Exercise: Codable, Equatable {
        private static let active = "voiceSetup.active"
        private static let receipt = "voiceSetup.receipt"
        private let id: UUID
        public let raw: Bool
        private var issued: Date

        public init(raw: Bool) { self.id = UUID(); self.raw = raw; self.issued = Date() }

        public func open(in store: UserDefaults = VowriteStorage.defaults) {
            store.removeObject(forKey: Self.receipt)
            store.set(try? JSONEncoder().encode(self), forKey: Self.active)
        }

        public func renew(in store: UserDefaults = VowriteStorage.defaults) {
            guard var active = Self.live(in: store), active.id == id else { return }
            active.issued = Date()
            store.set(try? JSONEncoder().encode(active), forKey: Self.active)
        }

        public static func live(in store: UserDefaults = VowriteStorage.defaults, now: Date = Date()) -> Self? {
            guard let data = store.data(forKey: active), let value = try? JSONDecoder().decode(Self.self, from: data),
                  (0..<5).contains(now.timeIntervalSince(value.issued)) else { return nil }
            return value
        }

        public func close(in store: UserDefaults = VowriteStorage.defaults) {
            guard let data = store.data(forKey: Self.active),
                  (try? JSONDecoder().decode(Self.self, from: data))?.id == id else { return }
            Self.reset(in: store)
        }

        public static func reset(in store: UserDefaults = VowriteStorage.defaults) {
            store.removeObject(forKey: Self.active)
            store.removeObject(forKey: Self.receipt)
        }

        public func report(_ intent: RecordingMailbox.Intent, text: String, original: String,
                           in store: UserDefaults = VowriteStorage.defaults) {
            guard Self.live(in: store)?.id == id, !text.isEmpty else { return }
            store.set(["id": id.uuidString, "intent": intent.rawValue, "text": text,
                       "original": raw ? original : ""], forKey: Self.receipt)
        }

        /// A generated result may still be held by the keyboard. Wait for insertion.
        public func consume(field: String, before: String, stage: Int,
                            in store: UserDefaults = VowriteStorage.defaults) -> String? {
            guard Self.live(in: store)?.id == id, let item = store.dictionary(forKey: Self.receipt) as? [String: String],
                  item["id"] == id.uuidString, let text = item["text"], !text.isEmpty,
                  field != before, let range = field.range(of: text, options: .backwards),
                  field.replacingCharacters(in: range, with: "") == before else { return nil }
            store.removeObject(forKey: Self.receipt)
            let wanted: RecordingMailbox.Intent = stage == 0 ? .dictation : .oneShotTranslation
            guard stage < 2, item["intent"] == wanted.rawValue else { return nil }
            if raw, let original = item["original"], !original.isEmpty {
                return field.replacingCharacters(in: range, with: original)
            }
            return field
        }
    }
}

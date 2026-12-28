import Foundation

@MainActor
public final class ModeManager: ObservableObject {
    public static let shared = ModeManager()

    nonisolated private static let modesKey = StorageKeys.vowriteModes
    nonisolated private static let currentModeIdKey = StorageKeys.vowriteCurrentModeId
    nonisolated private static let defaultModeId = UUID(uuidString: "00000000-0000-0000-0000-000000000002")! // Clean mode

    private let store: UserDefaults
    private let mobile: Bool
    private var reloading = false

    @Published public var modes: [Mode] {
        didSet { if !reloading { saveModes() } }
    }

    @Published public var currentModeId: UUID {
        didSet {
            if !reloading { store.set(currentModeId.uuidString, forKey: Self.currentModeIdKey) }
        }
    }

    public var currentMode: Mode {
        if mobile, currentModeId == Self.defaultModeId || currentModeId == Mode.legacyModes[0].id {
            return dictationMode
        }
        return modes.first { $0.id == currentModeId } ?? modes[0]
    }

    /// Snapshot the mic setting in the Mode sent from the keyboard to the app.
    public var dictationMode: Mode {
        let level = polishLevel
        let fallback = Mode.mobileModes[level == .raw ? 0 : 1]
        var mode = modes.first { $0.id == fallback.id } ?? fallback
        mode.polishLevel = level
        mode.polishEnabled = level != .raw
        return mode
    }

    public var scenes: [Mode] {
        guard mobile else { return [] }
        return WritingScene.allCases.compactMap { scene in modes.first { $0.writingScene == scene } }
    }

    public var polishLevel: PolishLevel { PolishLevel.read(from: store) }

    public func selectLevel(_ level: PolishLevel) {
        guard mobile else { return }
        level.save(to: store)
        currentModeId = level == .raw ? Mode.legacyModes[0].id : Self.defaultModeId
    }

    /// Run once, before startup migrations create keys even on a clean install.
    public static func seedMacScenes(in store: UserDefaults) {
        guard VoiceSetup.isNewInstallation(shared: store, legacy: store),
              StorageKeys.all.allSatisfy({ store.object(forKey: $0) == nil }) else { return }
        var modes = Mode.legacyModes
        for index in modes.indices where modes[index].polishEnabled && !modes[index].isTranslation {
            guard !modes[index].hasMacTemplateVariables else { continue }
            let level: PolishLevel = modes[index].id == WritingScene.message.modeID ? .light : .smooth
            modes[index].selectMacLevel(level)
        }
        if let data = try? JSONEncoder().encode(modes) { store.set(data, forKey: modesKey) }
    }

    private convenience init() {
        let defaults = VowriteStorage.defaults
        if Mode.isMobile {
            ProviderModelConfigurationLock.performMutation { Mode.migrateScenes(in: defaults) }
        }
        self.init(store: defaults, mobile: Mode.isMobile)
    }

    init(store: UserDefaults, mobile: Bool) {
        self.store = store
        self.mobile = mobile
        // Load saved modes or use builtins
        if let data = store.data(forKey: Self.modesKey),
           let saved = try? JSONDecoder().decode([Mode].self, from: data),
           !saved.isEmpty {
            self.modes = Self.mergeBuiltins(saved: saved, mobile: mobile)
        } else {
            self.modes = mobile ? Mode.mobileModes : Mode.legacyModes
        }

        // Load current mode selection
        if let idStr = store.string(forKey: Self.currentModeIdKey),
           let id = UUID(uuidString: idStr) {
            self.currentModeId = id
        } else {
            self.currentModeId = Self.defaultModeId
        }
    }

    /// Ensure all builtin modes exist (user may have customized them)
    private static func mergeBuiltins(saved: [Mode], mobile: Bool) -> [Mode] {
        if mobile {
            return Mode.mobileModes.map { builtin in saved.first { $0.id == builtin.id } ?? builtin }
                + saved.filter { mode in !Mode.mobileModes.contains { $0.id == mode.id } }
        }
        var result = saved
        for builtin in Mode.legacyModes {
            if !result.contains(where: { $0.id == builtin.id }) {
                result.insert(builtin, at: 0)
            }
        }
        return result
    }

    public func select(_ mode: Mode) {
        if mobile, mode.id == Mode.legacyModes[0].id { PolishLevel.raw.save(to: store) }
        if mobile, mode.id == Self.defaultModeId && polishLevel == .raw { PolishLevel.smooth.save(to: store) }
        currentModeId = mode.id
    }

    public func addMode(_ mode: Mode) {
        modes.append(mode)
    }

    public func updateMode(_ mode: Mode) {
        if let idx = modes.firstIndex(where: { $0.id == mode.id }) {
            modes[idx] = mode
        }
    }

    public func deleteMode(_ mode: Mode) {
        guard !mode.isBuiltin else { return }
        modes.removeAll { $0.id == mode.id }
        if currentModeId == mode.id {
            currentModeId = Self.defaultModeId
        }
    }

    /// Reload all data from UserDefaults.
    /// Used by iOS keyboard extension: user may have changed config in Container App.
    public func reload() {
        reloading = true
        defer { reloading = false }
        store.synchronize()
        if let data = store.data(forKey: Self.modesKey),
           let saved = try? JSONDecoder().decode([Mode].self, from: data),
           !saved.isEmpty {
            self.modes = Self.mergeBuiltins(saved: saved, mobile: mobile)
        }

        if let idStr = store.string(forKey: Self.currentModeIdKey),
           let id = UUID(uuidString: idStr) {
            self.currentModeId = id
        }
    }

    public func resetBuiltinMode(_ mode: Mode) {
        guard mode.isBuiltin,
              let original = (mobile ? Mode.mobileModes : Mode.legacyModes).first(where: { $0.id == mode.id }),
              let idx = modes.firstIndex(where: { $0.id == mode.id }) else { return }
        modes[idx] = original
    }

    private func saveModes() {
        if let data = try? JSONEncoder().encode(modes) {
            ProviderModelConfigurationLock.performMutation {
                store.set(data, forKey: Self.modesKey)
            }
        }
    }

    // MARK: - Thread-safe access for services

    /// Thread-safe access to current mode config. Reads directly from UserDefaults.
    nonisolated public static var currentModeConfig: ModeConfig {
        let currentId: UUID
        if let idStr = VowriteStorage.defaults.string(forKey: currentModeIdKey),
           let id = UUID(uuidString: idStr) {
            currentId = id
        } else {
            currentId = defaultModeId
        }

        // Try to load from saved modes
        if let data = VowriteStorage.defaults.data(forKey: modesKey),
           let modes = try? JSONDecoder().decode([Mode].self, from: data),
           let mode = modes.first(where: { $0.id == currentId }) {
            return ModeConfig(from: mode)
        }

        // Fall back to builtins
        if let mode = Mode.builtinModes.first(where: { $0.id == currentId }) {
            return ModeConfig(from: mode)
        }

        // Ultimate fallback: Clean mode
        return ModeConfig(from: Mode.builtinModes[1])
    }
}

/// Lightweight value type for thread-safe service access
public struct ModeConfig {
    public let polishEnabled: Bool
    public let polishModel: String?
    public let sttModel: String?
    public private(set) var language: String?
    public let systemPrompt: String
    public let userPrompt: String
    public let temperature: Double
    public let autoPaste: Bool
    public let modeName: String
    public private(set) var outputStyleId: UUID?
    // F-063: Translation mode flags
    public let isTranslation: Bool
    public let targetLanguage: String?

    public let usesSceneRules: Bool
    public let expandsVariables: Bool

    public init(from mode: Mode) {
        self.init(from: mode, mobile: Mode.isMobile, store: VowriteStorage.defaults)
    }

    init(from source: Mode, mobile: Bool, store: UserDefaults) {
        var mode = source
        if mobile, !mode.isTranslation, mode.id == Mode.legacyModes[0].id || mode.id == Mode.legacyModes[1].id {
            let selected = PolishLevel.read(from: store)
            let currentID = store.string(forKey: StorageKeys.vowriteCurrentModeId).flatMap(UUID.init(uuidString:))
                ?? Mode.legacyModes[1].id
            let fallback: PolishLevel = mode.id == Mode.legacyModes[0].id ? .raw : (selected == .raw ? .smooth : selected)
            mode.polishLevel = mode.polishLevel ?? (mode.id == currentID ? selected : fallback)
            mode.polishEnabled = mode.polishLevel != .raw
        }
        let desktopLevel = mobile || mode.isTranslation ? nil : mode.macPolishLevel
        if let desktopLevel {
            mode.polishLevel = desktopLevel
            mode.polishEnabled = desktopLevel != .raw
        }
        usesSceneRules = (mobile || desktopLevel != nil) && !mode.isTranslation && mode.polishEnabled && mode.polishLevel != .raw
        let legacyTemplate = mode.polishLevel == nil || (mode.isBuiltin && mode.writingScene == nil)
        expandsVariables = !mode.isTranslation && (mobile ? legacyTemplate : desktopLevel == nil)
        self.polishEnabled = mode.polishEnabled
        self.polishModel = mode.polishModel
        self.sttModel = mode.sttModel
        self.language = mode.language
        if mobile || desktopLevel != nil {
            (self.systemPrompt, self.userPrompt) = ScenePrompt.sections(
                for: mode, level: .smooth,
                preferences: mode.isTranslation ? "" : store.string(forKey: StorageKeys.promptUserPrompt) ?? ""
            )
        } else {
            self.systemPrompt = mode.systemPrompt
            self.userPrompt = mode.userPrompt
        }
        self.temperature = mode.temperature
        self.autoPaste = mode.autoPaste
        self.modeName = mode.name
        self.outputStyleId = mode.outputStyleId
        self.isTranslation = mode.isTranslation
        self.targetLanguage = mode.targetLanguage
    }

    /// Returns a copy with the output style overridden.
    /// Used by iOS keyboard extension when user selects a style independent of mode.
    public func withStyleOverride(_ styleId: UUID?) -> ModeConfig {
        var copy = self
        copy.outputStyleId = styleId
        return copy
    }

    /// Returns a copy with `language` replaced by an already-resolved tag —
    /// e.g. the mode-nil-falls-back-to-global-default result from
    /// `LanguageConfig.resolvedLanguageTag(modeLanguage:globalLanguage:)`.
    /// Used before `SpeculativePolish.prepare(modeConfig:)` so the polish
    /// system prompt sees the same effective language as the STT path (F-079).
    public func withResolvedLanguage(_ resolvedLanguage: String?) -> ModeConfig {
        var copy = self
        copy.language = resolvedLanguage
        return copy
    }
}

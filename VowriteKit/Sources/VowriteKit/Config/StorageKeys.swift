import Foundation

/// Centralized namespace for the string constants VowriteKit uses as
/// `UserDefaults` keys (read/written via `VowriteStorage.defaults`).
///
/// Why this exists: before this file, each Config/Auth type declared its own
/// private key constant, and `StorageMigration.keysToMigrate` independently
/// hand-copied the literal string into a second list. Those two copies could
/// (and did — see the "googleEmail"/"googleUserEmail" drift) silently
/// diverge. Centralizing the literal in one place means both sides reference
/// the same constant, so a rename or typo is a compile error instead of a
/// silent runtime data-loss bug.
///
/// This is constant extraction, not renaming: every value below is
/// byte-identical to the string literal it replaces.
public enum StorageKeys {
    public static let keyboardTranslationTargets = "keyboardTranslationTargets"
    public static let keyboardRecentTranslationTargets = "keyboardRecentTranslationTargets"

    // MARK: - Split API configuration (APIConfig)

    public static let splitAPISTTProvider = "splitAPI.stt.provider"
    public static let splitAPISTTModel = "splitAPI.stt.model"
    public static let splitAPISTTBaseURL = "splitAPI.stt.baseURL"
    public static let splitAPIPolishProvider = "splitAPI.polish.provider"
    public static let splitAPIPolishModel = "splitAPI.polish.model"
    public static let splitAPIPolishBaseURL = "splitAPI.polish.baseURL"
    public static let splitAPISelectedPresetID = "splitAPI.selectedPresetID"
    public static let splitAPIInvalidatedPresetID = "splitAPI.invalidatedPresetID"

    /// APIPreset — user-defined provider presets.
    public static let splitAPIUserPresets = "splitAPI.userPresets"

    /// APIConfigMigration — one-shot v0.1.x -> split-API migration flag.
    public static let splitAPIMigrationV1Complete = "splitAPI.migration.v1.complete"

    /// F-084 provider-scoped model compatibility migration markers. The ID and
    /// ruleset hash are written only after every journaled value is verified.
    public static let providerModelCompatibilityMigrationID = "providerModelCompatibility.migrationID"
    public static let providerModelCompatibilityRulesetHash = "providerModelCompatibility.rulesetHash"

    // MARK: - Modes (ModeManager)

    static let polishLevel = "vowritePolishLevel"
    static let scenesMigrated = "vowriteScenesMigratedV1"
    public static let vowriteModes = "vowriteModes"
    public static let vowriteCurrentModeId = "vowriteCurrentModeId"

    // MARK: - Output styles (OutputStyleManager)

    public static let vowriteOutputStyles = "vowriteOutputStyles"

    // MARK: - Prompt (PromptConfig)

    public static let promptUserPrompt = "promptUserPrompt"
    public static let promptUserPromptLocked = "promptUserPromptLocked"

    // MARK: - Vocabulary (VocabularyManager)

    public static let personalVocabulary = "personalVocabulary"

    // MARK: - Replacements (ReplacementManager, F-051)

    public static let vowriteReplacements = "vowriteReplacements"

    // MARK: - Learning master toggle (ReplacementManager.learningEnabled, F-080)
    //
    // Deliberately the same string as the pre-F-080 Mac-only
    // `@AppStorage("autoLearnCorrections")` toggle in GeneralPage.swift — see
    // `ReplacementManager.learningEnabled` for why that's intentional, not a
    // collision. Not added to StorageMigration.keysToMigrate: it isn't
    // pre-App-Group legacy data, it's a brand-new key.

    public static let autoLearnCorrections = "autoLearnCorrections"

    // MARK: - Language (LanguageConfig)

    public static let globalLanguage = "globalLanguage"

    // MARK: - Dictation stats (Engine/DictationEngine)
    // Declared here for StorageMigration coverage; DictationEngine's own call
    // sites are out of scope for this refactor (owned by Engine/, not Config/).

    public static let totalDictationTime = "totalDictationTime"
    public static let totalWords = "totalWords"
    public static let totalDictations = "totalDictations"

    // MARK: - Auth (AuthManager)

    public static let authMode = "authMode"
    public static let googleUserEmail = "googleUserEmail"
    public static let googleUserName = "googleUserName"

    // MARK: - Google Auth (GoogleAuthService)
    // Declared here for StorageMigration coverage; GoogleAuthService's own
    // call site is out of scope for this refactor (Auth/, not AuthManager).

    public static let googleOAuthClientID = "googleOAuthClientID"

    // MARK: - OAuth auth-method preference (KeyVault, MiniMax migration/purge)

    /// Prefix composed with a provider ID: "auth.method.\(providerID)".
    public static let authMethodPrefix = "auth.method."
    public static let authMethodKimi = authMethodPrefix + "kimi"
    public static let authMethodOpenAI = authMethodPrefix + "openai"

    // MARK: - Onboarding (platform AppStorage, e.g. VowriteIOS/App)

    public static let hasCompletedOnboarding = "hasCompletedOnboarding"

    // MARK: - Per-app Mode mapping (F-081, mac-only)
    //
    // The manager that reads/writes these keys — `PerAppModeManager` — lives
    // in VowriteMac/Sources/Services/, not VowriteKit: resolving "which app
    // is frontmost" requires NSWorkspace (AppKit-only), so this feature has
    // no iOS surface. The keys are still declared centrally here per this
    // file's stated purpose (single source of truth for the literal string),
    // and so `StorageMigrationTests`' `StorageKeys.all` coverage extends to
    // them even though they're never migrated (mac-only, nothing to move to
    // an App Group). The pure decision/encode-decode logic they back
    // (`PerAppModeDecision`) lives in VowriteKit so it's covered by `swift test`.

    public static let perAppModeEnabled = "perAppModeEnabled"
    public static let perAppModeMapping = "perAppModeMapping"

    // MARK: - Indicator preset (Animation/IndicatorTheme)

    public static let indicatorPreset = "indicatorPreset"

    // MARK: - Sound feedback (Audio/SoundFeedback)

    public static let soundFeedbackDisabled = "soundFeedbackDisabled"

    // MARK: - StorageMigration itself

    public static let storageMigrationV2Complete = "v2_storage_migrated"

    // MARK: - All declared keys

    /// Every key declared above. Used by `StorageMigrationTests` to assert
    /// `StorageMigration.keysToMigrate` stays a subset of this list, so a
    /// future key addition to one side can't silently drift from the other.
    public static let all: Set<String> = [
        splitAPISTTProvider, splitAPISTTModel, splitAPISTTBaseURL,
        splitAPIPolishProvider, splitAPIPolishModel, splitAPIPolishBaseURL,
        splitAPISelectedPresetID, splitAPIInvalidatedPresetID,
        splitAPIUserPresets, splitAPIMigrationV1Complete,
        providerModelCompatibilityMigrationID, providerModelCompatibilityRulesetHash,
        vowriteModes, vowriteCurrentModeId, polishLevel, scenesMigrated,
        vowriteOutputStyles,
        promptUserPrompt, promptUserPromptLocked,
        personalVocabulary,
        vowriteReplacements,
        autoLearnCorrections,
        globalLanguage,
        totalDictationTime, totalWords, totalDictations,
        authMode, googleUserEmail, googleUserName,
        googleOAuthClientID,
        authMethodKimi, authMethodOpenAI,
        hasCompletedOnboarding,
        perAppModeEnabled, perAppModeMapping,
        indicatorPreset,
        soundFeedbackDisabled,
        storageMigrationV2Complete,
    ]
}

/// Shared by Settings and the keyboard. Reading never turns recents into preferences.
public enum KeyboardTranslationTargets {
    private static func read(_ key: String, in defaults: UserDefaults) -> [SupportedLanguage] {
        (defaults.array(forKey: key) ?? []).compactMap { ($0 as? String).flatMap(SupportedLanguage.init(rawValue:)) }
    }

    private static func unique(_ languages: [SupportedLanguage]) -> [SupportedLanguage] {
        var seen = Set<SupportedLanguage>()
        return languages.filter { $0 != .auto && seen.insert($0).inserted }
    }

    public static func ordered(current: SupportedLanguage, in defaults: UserDefaults) -> [SupportedLanguage] {
        let saved = unique(read(StorageKeys.keyboardTranslationTargets, in: defaults))
        if !saved.isEmpty { return Array(saved.prefix(5)) }
        let recent = read(StorageKeys.keyboardRecentTranslationTargets, in: defaults)
        return Array(unique([current] + recent + [.de, .en, .zhHans]).prefix(3))
    }

    public static func all(current: SupportedLanguage, in defaults: UserDefaults) -> [SupportedLanguage] {
        unique(ordered(current: current, in: defaults) + [current] + SupportedLanguage.familyRoots + [.zhHant])
    }

    public static func edit(current: SupportedLanguage, in defaults: UserDefaults,
                            _ change: (inout [SupportedLanguage]) -> Void) {
        let original = ordered(current: current, in: defaults)
        var list = original
        change(&list)
        guard (1...5).contains(list.count), list == unique(list), list != original else { return }
        defaults.set(list.map(\.rawValue), forKey: StorageKeys.keyboardTranslationTargets)
    }

    public static func switched(from previous: SupportedLanguage, to language: SupportedLanguage, in defaults: UserDefaults) {
        guard unique(read(StorageKeys.keyboardTranslationTargets, in: defaults)).isEmpty else { return }
        let recent = ordered(current: previous, in: defaults)
        defaults.set(([language] + recent).map(\.rawValue), forKey: StorageKeys.keyboardRecentTranslationTargets)
    }
}

import SwiftUI
import Combine
import os

public enum VowriteState: Equatable {
    case idle
    case recording
    case processing
    case error(String)
}

/// BUG-017: pure mapping from failure kind to the user-facing message shown
/// when AI polish/translation is attempted, throws, and the pipeline falls
/// back to the raw (or replacement-corrected) transcript. A silent fallback
/// — success sound, no indication anything went wrong — is the exact defect
/// this fixes: the user must always be told when the text on screen isn't
/// what they expected.
///
/// Shared by `DictationEngine` (macOS/in-app iOS) and
/// `BackgroundRecordingService` (iOS keyboard-triggered background
/// recording) so both platforms use identical failure-kind wording, differing
/// only in the verb matching how each platform actually delivers the text —
/// macOS pastes ("output"), the iOS keyboard inserts directly ("input").
public enum PolishFailureMessage {
    /// macOS / in-app iOS wording — text is delivered via paste/clipboard.
    public static func macMessage(isTranslation: Bool) -> String {
        isTranslation ? "翻译失败，已输出原文" : "润色失败，已输出原文"
    }

    /// iOS keyboard wording — text is inserted directly into the text field.
    public static func iosMessage(isTranslation: Bool) -> String {
        isTranslation ? "翻译失败，已输入原文" : "润色失败，已输入原文"
    }
}

struct DictationOutput {
    var text: String
    let translation: Bool
    var warning: String?

    func record(raw: String, duration: TimeInterval, save: ((String, String, TimeInterval, Bool) -> Void)?) {
        save?(raw, text, duration, translation)
    }

    static func finish(
        _ text: String, translation: Bool, replace: (String) -> String = ReplacementManager.apply(to:)
    ) -> String {
        translation ? text : replace(text)
    }

    static func fallback(_ transcript: String, translation: Bool, error: Error) -> Self? {
        guard !Task.isCancelled, !(error is CancellationError) else { return nil }
        return Self(text: transcript, translation: translation,
                    warning: PolishFailureMessage.macMessage(isTranslation: translation))
    }
}

@MainActor
public final class DictationEngine: ObservableObject {
    @Published public var state: VowriteState = .idle
    @Published public var audioLevel: Float = 0
    @Published public var recordingDuration: TimeInterval = 0
    @Published public var lastResult: String?
    @Published public var lastRawTranscript: String?
    /// BUG-017: non-nil only for the session that just completed with a
    /// polish/translate failure fallback — nil at all other times (including
    /// success, hard STT/API failures, and paste failures). Distinct from
    /// `state` so platform layers can hook a dedicated visible warning
    /// (e.g. a toast) onto exactly this case without also firing on every
    /// other `.error` state, which already has its own surface (menu bar /
    /// keyboard error banner) and doesn't need a second one.
    @Published public var polishWarning: String?

    private let logger = Logger(subsystem: "com.vowrite.kit", category: "dictation")

    public let audioEngine = AudioEngine()
    public let whisperService = WhisperService()
    public let aiPolishService = AIPolishService()
    private let speculativePolish = SpeculativePolish()

    private let textOutput: TextOutputProvider
    private let permissions: PermissionProvider
    private let overlay: OverlayProvider
    private let feedback: FeedbackProvider

    private var recordingTimer: Timer?
    private var levelTimer: Timer?
    private var promptContext: PromptContext?

    /// Oneshot mode override for the current recording session. Set by
    /// `startTranslateRecording()` (F-063) or `setSessionModeOverride(_:)`
    /// (F-081) and cleared on completion / cancel. When set,
    /// `effectiveModeConfig` returns this Mode instead of the user's
    /// currently-selected ModeManager mode — so neither the translate
    /// hotkey nor a per-app auto-mode mapping ever mutates the user's
    /// selected Mode. Both features share this exact seam and never
    /// overlap in a single session: F-081's `PerAppModeDecision.resolve`
    /// never applies a mapping while a translate session is in progress.
    private var sessionModeOverride: Mode?

    /// F-063: True while the current recording was started by the translate hotkey.
    /// Read by the overlay to render the target-language badge.
    public var isInTranslateSession: Bool {
        sessionModeOverride?.isTranslation == true
    }

    /// F-063: Target language for the active translate session, or nil if not in one.
    /// Returns the SupportedLanguage rawValue (e.g. "en", "zh-Hans").
    public var sessionTranslationTarget: String? {
        guard let mode = sessionModeOverride, mode.isTranslation else { return nil }
        return mode.targetLanguage
    }

    /// F-081: True while the current recording is running under a per-app
    /// mapped Mode override rather than the user's normally-selected Mode.
    /// The platform layer (`PerAppModeManager`, VowriteMac) is the only
    /// caller of `setSessionModeOverride(_:)`, and never calls it during a
    /// translate session (see `PerAppModeDecision`), so "override is set
    /// and it isn't a translate session" unambiguously means a per-app
    /// mapping applied. Read by the overlay to render the Mode-name badge.
    public var isInPerAppModeSession: Bool {
        sessionModeOverride != nil && !isInTranslateSession
    }

    /// F-081: Name of the Mode applied by a per-app mapping, for the
    /// overlay badge. `nil` unless `isInPerAppModeSession`.
    public var sessionModeOverrideName: String? {
        guard isInPerAppModeSession else { return nil }
        return sessionModeOverride?.name
    }

    /// F-081: Set a oneshot Mode override for the NEXT recording only,
    /// without mutating `ModeManager.currentModeId`. Called by
    /// `PerAppModeManager` (VowriteMac) right before a normal (non-translate)
    /// recording starts, once it has resolved a per-app mapping hit. No-op
    /// once a recording/processing session is already in flight — mirrors
    /// the same guard `startTranslateRecording()` uses, so a slow caller
    /// can't clobber an in-progress session's mode mid-flight.
    public func setSessionModeOverride(_ mode: Mode) {
        guard state != .recording, state != .processing else { return }
        sessionModeOverride = mode
    }

    public var isRecording: Bool { state == .recording }

    public var menuBarIcon: String {
        switch state {
        case .idle: return "mic"
        case .recording: return "mic.fill"
        case .processing: return "ellipsis.circle"
        case .error: return "exclamationmark.triangle"
        }
    }

    // MARK: Stats
    public var totalDictationTime: TimeInterval {
        VowriteStorage.defaults.double(forKey: "totalDictationTime")
    }
    public var totalWords: Int {
        VowriteStorage.defaults.integer(forKey: "totalWords")
    }
    public var totalDictations: Int {
        VowriteStorage.defaults.integer(forKey: "totalDictations")
    }

    /// External override for polishEnabled. nil = use Mode default.
    /// Used by keyboard extension's temporary AI toggle.
    public var polishEnabledOverride: Bool? = nil

    /// When true, always insert text regardless of Mode's autoPaste setting.
    /// Keyboard extension sets this to true (not inserting text makes no sense in a keyboard).
    public var forceAutoPaste: Bool = false

    public var hasAPIKey: Bool {
        isReadyForCurrentMode
    }

    public init(textOutput: TextOutputProvider, permissions: PermissionProvider,
                overlay: OverlayProvider, feedback: FeedbackProvider) {
        self.textOutput = textOutput
        self.permissions = permissions
        self.overlay = overlay
        self.feedback = feedback
    }

    private func updateStats(duration: TimeInterval, text: String) {
        let wordCount = text.split(separator: " ").count + text.split(separator: "\u{3000}").count
        VowriteStorage.defaults.set(totalDictationTime + duration, forKey: "totalDictationTime")
        VowriteStorage.defaults.set(totalWords + wordCount, forKey: "totalWords")
        VowriteStorage.defaults.set(totalDictations + 1, forKey: "totalDictations")
        objectWillChange.send()
    }

    public func toggleRecording() {
        switch state {
        case .idle, .error:
            startRecording()
        case .recording:
            stopRecording()
        case .processing:
            break
        }
    }

    /// F-063: Start a recording that will translate to the configured target
    /// language instead of polishing in the current mode. Called by the
    /// dedicated translate hotkey. No-op if already recording.
    public func startTranslateRecording() {
        guard state != .recording, state != .processing else { return }

        let translateMode = ModeManager.shared.modes.first { $0.isTranslation }
        guard let mode = translateMode else {
            state = .error("未找到翻译模式")
            return
        }
        sessionModeOverride = mode
        startRecording()
    }

    /// F-063: Returns the override mode config if a translate session is active,
    /// otherwise the user's currently-selected mode config. All pipeline reads
    /// of ModeManager.currentModeConfig inside this engine go through here so
    /// that mid-recording mode switches don't change the active session.
    private var effectiveModeConfig: ModeConfig {
        if let override = sessionModeOverride {
            return ModeConfig(from: override)
        }
        return ModeManager.currentModeConfig
    }

    public func startRecording() {
        guard permissions.hasMicrophoneAccess() else {
            Task {
                let granted = await permissions.requestMicrophoneAccess()
                if granted {
                    startRecording()
                }
            }
            return
        }

        // Remember which app has focus BEFORE we start (so we can paste back into it)
        textOutput.prepareForOutput()

        // F-045: Capture selected text and clipboard before overlay changes focus
        promptContext = PromptContext.capture()

        do {
            try audioEngine.startRecording()
            state = .recording
            recordingDuration = 0
            audioLevel = 0
            polishWarning = nil   // BUG-017: don't let a prior session's warning linger

            // Show floating overlay
            overlay.showRecording()

            // Pre-warm Polish API connection during recording
            speculativePolish.warmUpConnection()

            // Start recording sound
            feedback.playStartSound()

            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor [self] in
                    self.recordingDuration += 0.1
                }
            }
            levelTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor [self] in
                    self.audioLevel = self.audioEngine.currentLevel
                    self.overlay.updateLevel(self.audioLevel)
                }
            }
        } catch {
            logger.error("startRecording failed: \(error.localizedDescription, privacy: .public)")
            let desc = error.localizedDescription
            let truncated = desc.count > 80 ? String(desc.prefix(80)) + "..." : desc
            state = .error("录音失败: \(truncated)")
            // F-063: clear oneshot translate override so the next normal hotkey
            // press doesn't accidentally inherit translate mode.
            sessionModeOverride = nil
        }
    }

    public func stopRecording() {
        recordingTimer?.invalidate()
        levelTimer?.invalidate()

        let wasSilent = audioEngine.wasSilent
        let hadWriteFailures = audioEngine.hadWriteFailures
        guard let audioURL = audioEngine.stopRecording() else {
            sessionModeOverride = nil   // F-063
            state = .error("未录到音频，请重试")
            overlay.hide()
            return
        }

        // One or more audio buffers failed to write to disk (e.g. disk full).
        // The file may be truncated/corrupt regardless of what peakRMS/silence
        // detection below reports (that's computed from the in-memory buffer,
        // not the file) — surface this distinctly instead of silently sending a
        // partial recording to Whisper.
        guard !hadWriteFailures else {
            try? FileManager.default.removeItem(at: audioURL)
            sessionModeOverride = nil   // F-063
            state = .error("录音写入失败，请重试")
            overlay.hide()
            return
        }

        // Layer 2: Minimum duration check — block accidental taps
        guard recordingDuration >= 0.5 else {
            try? FileManager.default.removeItem(at: audioURL)
            sessionModeOverride = nil   // F-063
            state = .error("录音太短，请重试")
            overlay.hide()
            return
        }

        // Layer 1: Pre-API silence detection — skip Whisper if no speech detected
        guard !wasSilent else {
            try? FileManager.default.removeItem(at: audioURL)
            sessionModeOverride = nil   // F-063
            state = .error("未检测到语音，请重试")
            overlay.hide()
            return
        }

        state = .processing
        // Overlay stays visible but shows "Thinking"
        overlay.showProcessing()

        // F-033: Pre-build Polish request during STT (runs in parallel)
        // F-063: Use effectiveModeConfig so a translate session uses the override
        // mode for prompt building instead of whatever ModeManager has selected.
        let modeConfig = effectiveModeConfig
        let effectivePolishEnabled = polishEnabledOverride ?? modeConfig.polishEnabled
        if effectivePolishEnabled {
            // F-079: resolve mode.language == nil to the global default
            // (same cascade the STT step below uses) before building the
            // polish system prompt, so a global default region variant
            // (e.g. zh-TW) gets the polish-output region instruction even
            // when the mode itself has no language override.
            let resolvedLanguage = LanguageConfig.resolvedLanguageTag(modeLanguage: modeConfig.language, globalLanguage: LanguageConfig.globalLanguage)
            speculativePolish.prepare(modeConfig: modeConfig.withResolvedLanguage(resolvedLanguage), promptContext: promptContext)
        }

        processAudio(url: audioURL)
    }

    public func cancelRecording() {
        recordingTimer?.invalidate()
        levelTimer?.invalidate()
        _ = audioEngine.stopRecording()
        speculativePolish.reset()
        promptContext = nil
        sessionModeOverride = nil   // F-063: clear oneshot translate override on cancel
        state = .idle
        overlay.hide()
        feedback.playErrorSound()
    }

    /// Callback for saving to history — set by platform AppState.
    /// F-063: 4th argument indicates whether the record came from translate mode,
    /// so the platform layer can persist `wasTranslation` for History filtering.
    public var onRecordComplete: ((String, String, TimeInterval, Bool) -> Void)?

    private func processAudio(url: URL) {
        Task {
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                // Refresh OAuth tokens before API calls (3s timeout, silent on failure)
                await CredentialManager.prepareCredentials(for: APIConfig.current)

                // Load current mode config — F-063: read through effectiveModeConfig
                // so a translate session uses the override mode regardless of what
                // ModeManager.currentModeId may have been switched to mid-recording.
                let modeConfig = effectiveModeConfig

                if let setupError = setupErrorMessage(for: modeConfig) {
                    sessionModeOverride = nil   // F-063
                    state = .error(setupError)
                    overlay.hide()
                    return
                }

                // Step 1: Whisper STT
                logger.debug("Starting STT transcription (mode: \(modeConfig.modeName, privacy: .public))...")
                // Mode language override > global language setting (F-079: shared
                // with the polish-prompt resolution above via the same pure helper).
                let whisperLanguage = LanguageConfig.resolvedLanguageTag(modeLanguage: modeConfig.language, globalLanguage: LanguageConfig.globalLanguage)
                let vocabPrompt = VocabularyManager.whisperPrompt
                let rawTranscript = try await whisperService.transcribe(
                    audioURL: url,
                    language: whisperLanguage,
                    prompt: vocabPrompt,
                    model: modeConfig.sttModel
                )
                lastRawTranscript = rawTranscript
                logger.debug("STT result: '\(rawTranscript, privacy: .private)'")

                guard !rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    sessionModeOverride = nil   // F-063
                    state = .error("未检测到语音，请重试")
                    overlay.hide()
                    return
                }

                // Layer 3: Post-transcription hallucination filter
                guard await !HallucinationFilter.isHallucination(rawTranscript, recording: url) else {
                    logger.debug("Hallucination filtered: '\(rawTranscript, privacy: .private)'")
                    sessionModeOverride = nil   // F-063
                    state = .error("未检测到语音，请重试")
                    overlay.hide()
                    return
                }

                // Step 1.5: F-051 — Apply text replacement rules after STT
                let correctedTranscript = ReplacementManager.apply(to: rawTranscript)
                if correctedTranscript != rawTranscript {
                    logger.debug("Replacement applied: '\(rawTranscript, privacy: .private)' → '\(correctedTranscript, privacy: .private)'")
                }

                // Step 2: AI Polish (skip if mode has polishEnabled=false)
                // F-033: Uses speculative pre-built request for near-instant LLM fire
                var output = DictationOutput(text: correctedTranscript, translation: modeConfig.isTranslation)
                let effectivePolishEnabled = polishEnabledOverride ?? modeConfig.polishEnabled
                if effectivePolishEnabled {
                    var acceptingPartials = true
                    defer { acceptingPartials = false }
                    do {
                        logger.debug("Starting AI polish (speculative)...")
                        let polished = try await speculativePolish.execute(
                            transcript: correctedTranscript,
                            modeConfig: modeConfig,
                            promptContext: promptContext,
                            onPartial: { [weak self] partial in
                                Task { @MainActor in
                                    guard acceptingPartials else { return }
                                    self?.lastResult = partial
                                }
                            }
                        )
                        // F-051: fix re-introduced terms only in the source language.
                        output.text = DictationOutput.finish(polished, translation: modeConfig.isTranslation)
                        logger.debug("Polish result: '\(polished, privacy: .private)'")
                        if output.text != polished {
                            logger.debug("Post-polish replacement: '\(polished, privacy: .private)' → '\(output.text, privacy: .private)'")
                        }
                    } catch {
                        guard let fallback = DictationOutput.fallback(
                            correctedTranscript, translation: modeConfig.isTranslation, error: error
                        ) else {
                            lastResult = nil
                            speculativePolish.reset()
                            promptContext = nil
                            sessionModeOverride = nil
                            overlay.hide()
                            state = .idle
                            return
                        }
                        output = fallback
                        // BUG-017: was `.debug` — a silently-swallowed polish failure
                        // must be visible in release sysdiagnose, not just local debug
                        // builds.
                        logger.error("Polish failed (using corrected transcript): \(error.localizedDescription, privacy: .public)")
                    }
                } else {
                    logger.debug("Polish skipped (Dictation mode)")
                }
                let finalText = output.text
                lastResult = finalText

                // Step 3: Hide overlay
                overlay.hide()

                // Step 4: Output text (inject or copy)
                // E-5: `output` reports whether delivery actually happened — macOS
                // aborts (returns false) if it couldn't confirm the target app
                // activated, to avoid pasting into the wrong window. That must not
                // be silently swallowed: the pipeline already did the expensive
                // work (STT + polish), so we still save to history/stats below
                // (the user can recover the text from there) but report failure
                // instead of success.
                var outputDelivered = true
                if forceAutoPaste || modeConfig.autoPaste {
                    outputDelivered = await textOutput.output(text: finalText)
                }

                // Step 5: Save to history via callback
                output.record(raw: rawTranscript, duration: recordingDuration, save: onRecordComplete)

                // Step 6: Update stats
                updateStats(duration: recordingDuration, text: finalText)

                // Step 7: Success feedback (or polish/translate-failed / paste-failed warning)
                speculativePolish.reset()
                promptContext = nil
                sessionModeOverride = nil   // F-063: clear oneshot translate override
                if !outputDelivered {
                    feedback.playErrorSound()
                    polishWarning = nil
                    state = .error("粘贴失败，请手动复制文本")
                } else if let message = output.warning {
                    // BUG-017: any attempted-and-failed polish/translate must be
                    // visibly surfaced — was previously silent (success sound +
                    // .idle) for non-translation modes, which is exactly the
                    // "polish没有进行却不告诉我" defect. `polishWarning` gives
                    // platform layers a dedicated hook (e.g. a toast) distinct
                    // from the general `.error` surface.
                    feedback.playErrorSound()
                    polishWarning = message
                    state = .error(message)
                } else {
                    polishWarning = nil
                    feedback.playSuccessSound()
                    state = .idle
                }

            } catch {
                let message: String
                let desc = error.localizedDescription
                logger.error("processAudio error: \(desc, privacy: .public)")
                if desc.contains("insufficient_quota") {
                    message = "API 额度不足，请充值"
                } else if desc.contains("invalid_api_key") || desc.contains("Incorrect API key") || desc.contains("401") {
                    message = "API Key 无效，请在设置中检查"
                } else if desc.contains("rate_limit") || desc.contains("429") {
                    message = "请求过于频繁，请稍后重试"
                } else if desc.contains("404") || desc.contains("not found") || desc.contains("Not Found") {
                    message = "API 端点不支持，请检查 Provider 设置"
                } else if (error as? URLError)?.code == .notConnectedToInternet {
                    message = "无网络连接"
                } else if (error as? URLError)?.code == .timedOut {
                    message = "请求超时，请检查 API 设置或网络"
                } else if (error as? URLError)?.code == .networkConnectionLost {
                    message = "网络连接中断"
                } else {
                    // Show actual error for debugging — truncate if too long
                    let truncated = desc.count > 80 ? String(desc.prefix(80)) + "..." : desc
                    message = truncated
                }
                speculativePolish.reset()
                sessionModeOverride = nil   // F-063: clear oneshot translate override on hard failure
                state = .error(message)
                overlay.hide()
                feedback.playErrorSound()
            }
        }
    }

    private var isReadyForCurrentMode: Bool {
        // F-063: prefer effectiveModeConfig so a queued translate session also
        // validates against the override (in case Translate mode requires polish
        // and the user's selected mode does not).
        setupErrorMessage(for: effectiveModeConfig) == nil
    }

    private func setupErrorMessage(for modeConfig: ModeConfig) -> String? {
        let sttConfiguration = APIConfig.stt
        if !sttConfiguration.provider.hasSTTSupport {
            return "\(sttConfiguration.provider.rawValue) 不支持语音识别，请在设置中修改 STT Provider"
        }
        if sttConfiguration.requiresAPIKey && sttConfiguration.key == nil {
            return "请先在设置中配置 \(sttConfiguration.provider.rawValue) API Key"
        }

        if modeConfig.polishEnabled {
            let polishConfiguration = APIConfig.polish
            if polishConfiguration.requiresAPIKey && polishConfiguration.key == nil {
                return "请先在设置中配置 \(polishConfiguration.provider.rawValue) API Key"
            }
        }

        return nil
    }

    /// F-018: Switch to mode by index (0-based)
    public func switchToMode(at index: Int) {
        let modes = ModeManager.shared.modes
        guard index >= 0, index < modes.count else { return }
        ModeManager.shared.select(modes[index])
    }
}

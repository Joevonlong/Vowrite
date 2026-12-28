import SwiftUI
import Combine
import os

/// Adapters may delete their input. Only the recording owner discards the original.
public struct RetryRecording: Sendable {
    private let source: URL
    public init(_ url: URL) { source = url }
    public func discard() { try? FileManager.default.removeItem(at: source) }

    public struct CopyFailure: LocalizedError {
        public var errorDescription: String? {
            interfaceText("无法复制录音，请检查可用空间后重试。", "Couldn’t copy the recording. Check free space and retry.")
        }
    }

    public func transcribe(_ recognize: (URL) async throws -> String) async throws -> String {
        try await transcribe(copy: FileManager.default.copyItem(at:to:), recognize)
    }

    // Initialize once per process, before any uploads. Originals live outside this directory.
    public static let mobileUploads = prepareUploads(in: FileManager.default.temporaryDirectory)
    static func prepareUploads(in root: URL) -> URL {
        let directory = root.appendingPathComponent("vowrite-transcription-uploads", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func transcribe(copy: (URL, URL) throws -> Void, center: NotificationCenter = .default,
                    _ recognize: (URL) async throws -> String) async throws -> String {
        try Task.checkCancellation()
        #if os(iOS)
        let directory = Self.mobileUploads
        #else
        let directory = source.deletingLastPathComponent()
        #endif
        let input = directory.appendingPathComponent("vowrite_\(UUID())").appendingPathExtension(source.pathExtension)
        #if os(macOS)
        let observer = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            try? FileManager.default.removeItem(at: input)
        }
        defer { center.removeObserver(observer) }
        #endif
        defer { try? FileManager.default.removeItem(at: input) }
        do {
            try copy(source, input)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: input.path)
            #endif
        } catch { throw CopyFailure() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await recognize(input)
        } onCancel: { try? FileManager.default.removeItem(at: input) }
    }
}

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
    public var onInputWarning: ((String) -> Void)?
    private var ignoreShortcutUntil = ContinuousClock.now
    private var lastDisconnectWarning = ""
    public func acceptRecordingShortcut() -> Bool {
        guard ContinuousClock.now < ignoreShortcutUntil else { return true }
        onInputWarning?(lastDisconnectWarning)
        return false
    }
    private var interruptedInput = false
    private var disconnectMessage: String {
        interfaceText("麦克风断开了，只识别断开前的话。", "Microphone disconnected. Only what you said before that was transcribed.")
    }
    public let whisperService = WhisperService()
    public let aiPolishService = AIPolishService()
    private var speculativePolish = SpeculativePolish()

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
    private var stamp: RecordingStamp?
    public var totalDictationTime: TimeInterval { DictationStats.shared.latest.total.seconds }
    public var totalWords: Int { DictationStats.shared.latest.total.words }
    public var totalDictations: Int { DictationStats.shared.latest.total.dictations }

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
        guard interactive == nil || (state != .recording && state != .processing) else { return }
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
        if interactive == nil { textOutput.prepareForOutput() }

        // F-045: Capture selected text and clipboard before overlay changes focus
        let context = PromptContext.capture()

        do {
            try audioEngine.startRecording()
            interruptedInput = false
            if interactive != nil {
                discardAudio()
                wait = nil
                retryJob = nil
                sessionRecord = nil
                overlay.hide()
                textOutput.prepareForOutput()
            }
            promptContext = context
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
            levelTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] tick in
                guard let self else { return }
                Task { @MainActor [self] in
                    guard tick === self.levelTimer, tick.isValid, self.state == .recording else { return }
                    #if os(macOS)
                    if self.audioEngine.inputLost {
                        self.interruptedInput = true
                        self.stopRecording()
                        return
                    }
                    #endif
                    self.audioLevel = self.audioEngine.currentLevel
                    self.overlay.updateLevel(self.audioLevel)
                }
            }
        } catch {
            logger.error("startRecording failed: \(error.localizedDescription, privacy: .public)")
            let desc = error.localizedDescription
            let truncated = desc.count > 80 ? String(desc.prefix(80)) + "..." : desc
            state = .error(error is AudioEngine.MissingMicrophone ? desc : "录音失败: \(truncated)")
            if error is AudioEngine.MissingMicrophone { onInputWarning?(desc) }
            // F-063: clear oneshot translate override so the next normal hotkey
            // press doesn't accidentally inherit translate mode.
            sessionModeOverride = nil
        }
    }

    public func stopRecording() {
        guard interactive == nil || state == .recording else { return }
        recordingTimer?.invalidate()
        levelTimer?.invalidate()

        let ended = RecordingStamp()
        let url = audioEngine.stopRecording()
        let wasSilent = audioEngine.wasSilent
        let hadWriteFailures = audioEngine.hadWriteFailures
        if interruptedInput {
            let message = wasSilent || url == nil ? interfaceText("麦克风断开了。", "Microphone disconnected.") : disconnectMessage
            lastDisconnectWarning = message
            ignoreShortcutUntil = .now + .seconds(1)
            onInputWarning?(message)
            if wasSilent || url == nil {
                if let url { try? FileManager.default.removeItem(at: url) }
                sessionModeOverride = nil
                state = .error(message)
                overlay.hide()
                return
            }
        }
        guard let audioURL = url else {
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
        guard interruptedInput || !hadWriteFailures else {
            try? FileManager.default.removeItem(at: audioURL)
            sessionModeOverride = nil   // F-063
            state = .error("录音写入失败，请重试")
            overlay.hide()
            return
        }

        // Layer 2: Minimum duration check — block accidental taps
        guard interruptedInput || recordingDuration >= 0.5 else {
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

        stamp = ended
        processAudio(.audio(audioURL), modeConfig: effectiveModeConfig)
    }

    private enum Input { case audio(URL), translation(String) }

    private func processAudio(_ input: Input, modeConfig: ModeConfig) {
        let recording = stamp
        let seconds = recordingDuration
        state = .processing
        if interactive != nil {
            autoPasteOnTimeout = modeConfig.autoPaste
            var next = DictationWait(translation: modeConfig.isTranslation, duration: recordingDuration)
            switch input {
            case .audio(let url): audioFile = url
            case .translation(let text): next.recognized(text)
            }
            beginWait(next) { [weak self] text in
                guard let self else { return }
                let input = self.audioFile.map(Input.audio) ?? .translation(text)
                self.processAudio(input, modeConfig: modeConfig)
            }
        }
        if interactive == nil { overlay.showProcessing() }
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

        var token = wait?.id
        pipeline = Task {
            defer {
                if interactive == nil, case .audio(let url) = input { try? FileManager.default.removeItem(at: url) }
            }
            guard current(token) else { return }
            do {
                // Refresh OAuth tokens before API calls (3s timeout, silent on failure)
                await CredentialManager.prepareCredentials(for: APIConfig.current)

                guard current(token) else { return }
                if let setupError = setupErrorMessage(for: modeConfig) {
                    if interactive != nil { failStage(setupError); return }
                    sessionModeOverride = nil   // F-063
                    state = .error(setupError)
                    overlay.hide()
                    return
                }

                let rawTranscript: String
                switch input {
                case .translation(let text): rawTranscript = text
                case .audio(let url):
                    let language = LanguageConfig.resolvedLanguageTag(modeLanguage: modeConfig.language, globalLanguage: LanguageConfig.globalLanguage)
                    rawTranscript = try await RetryRecording(url).transcribe { input in
                        try await self.whisperService.transcribe(audioURL: input, language: language,
                            prompt: VocabularyManager.whisperPrompt, model: modeConfig.sttModel)
                    }
                    guard current(token) else { return }
                    lastRawTranscript = rawTranscript
                    let empty = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    let filtered = empty ? true : await HallucinationFilter.isHallucination(rawTranscript, recording: url)
                    guard current(token) else { return }
                    if filtered {
                        discardAudio()
                        wait = nil
                        sessionModeOverride = nil
                        state = .error(interruptedInput ? interfaceText("麦克风断开了。", "Microphone disconnected.") : "未检测到语音，请重试")
                        overlay.hide()
                        return
                    }
                    discardAudio()
                    if effectivePolishEnabled {
                        wait?.recognized(rawTranscript)
                        token = wait?.id
                    }
                }

                // Step 1.5: F-051 — Apply text replacement rules after STT
                let correctedTranscript = ReplacementManager.apply(to: rawTranscript)
                if correctedTranscript != rawTranscript {
                    logger.debug("Replacement applied: '\(rawTranscript, privacy: .private)' → '\(correctedTranscript, privacy: .private)'")
                }

                // Step 2: AI Polish (skip if mode has polishEnabled=false)
                // F-033: Uses speculative pre-built request for near-instant LLM fire
                var output = DictationOutput(text: correctedTranscript, translation: modeConfig.isTranslation)
                if effectivePolishEnabled {
                    var acceptingPartials = true
                    defer { acceptingPartials = false }
                    do {
                        logger.debug("Starting AI polish (speculative)...")
                        let polished = try await speculativePolish.execute(
                            transcript: correctedTranscript,
                            modeConfig: modeConfig,
                            promptContext: promptContext,
                            onPartial: { [token] partial in
                                Task { @MainActor [weak engine = self] in
                                    guard acceptingPartials, engine?.current(token) == true else { return }
                                    engine?.lastResult = partial
                                }
                            }
                        )
                        guard current(token) else { return }
                        if interactive != nil, modeConfig.isTranslation, polished.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            failStage(); return
                        }
                        // F-051: fix re-introduced terms only in the source language.
                        output.text = DictationOutput.finish(polished, translation: modeConfig.isTranslation)
                        logger.debug("Polish result: '\(polished, privacy: .private)'")
                        if output.text != polished {
                            logger.debug("Post-polish replacement: '\(polished, privacy: .private)' → '\(output.text, privacy: .private)'")
                        }
                    } catch {
                        guard current(token) else { return }
                        if interactive != nil, modeConfig.isTranslation { failStage(); return }
                        guard let fallback = DictationOutput.fallback(
                            correctedTranscript, translation: modeConfig.isTranslation, error: error
                        ) else {
                            wait = nil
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

                let shouldPaste = forceAutoPaste || modeConfig.autoPaste
                var outputDelivered = true
                if let interactive {
                    var result = wait
                    wait = nil // release keys and invalidate callbacks before synchronous AX work
                    if shouldPaste { outputDelivered = interactive.insert(finalText, atCursor: false) }
                    if outputDelivered { overlay.hide() }
                    else {
                        result?.change(interactive.permissionMissing ? .permission : .moved, text: finalText)
                        wait = result
                    }
                } else {
                    overlay.hide()
                    if shouldPaste { outputDelivered = await textOutput.output(text: finalText) }
                }

                // Step 5: Save to history via callback
                saveRecord(rawTranscript, finalText, output.translation)
                if interruptedInput { onInputWarning?(disconnectMessage) }

                // Step 6: Update stats
                if let recording { DictationStats.shared.record(recording, text: finalText, duration: seconds) }

                // Step 7: Success feedback (or polish/translate-failed / paste-failed warning)
                speculativePolish.reset()
                promptContext = nil
                sessionModeOverride = nil   // F-063: clear oneshot translate override
                if !outputDelivered {
                    feedback.playErrorSound()
                    polishWarning = nil
                    state = interactive == nil ? .error("粘贴失败，请手动复制文本") : .idle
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
                guard current(token) else { return }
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
                if interactive != nil { failStage(message); return }
                speculativePolish.reset()
                sessionModeOverride = nil   // F-063: clear oneshot translate override on hard failure
                state = .error(message)
                overlay.hide()
                feedback.playErrorSound()
            }
        }
    }

    public func cancelRecording() {
        guard interactive == nil || state == .recording else { return }
        recordingTimer?.invalidate()
        levelTimer?.invalidate()
        if let file = audioEngine.stopRecording(), interactive != nil { try? FileManager.default.removeItem(at: file) }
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

    public var onSessionRecord: ((DictationRecord) -> Void)?
    private var sessionRecord: DictationRecord?
    // A failed translation is durable immediately. Retries reuse its SwiftData identity.
    func saveRecord(_ raw: String, _ final: String, _ translation: Bool) {
        guard let onSessionRecord else { onRecordComplete?(raw, final, recordingDuration, translation); return }
        // SwiftData detaches a deleted row after save and clears isDeleted.
        if let prior = sessionRecord, prior.modelContext == nil || prior.isDeleted { sessionRecord = nil }
        let record = sessionRecord ?? DictationRecord(rawTranscript: raw, polishedText: final, duration: recordingDuration, detectedLanguage: nil)
        record.polishedText = final
        record.wasTranslation = translation ? true : nil
        sessionRecord = record
        onSessionRecord(record)
    }

    private var interactive: InteractiveOutput? { textOutput as? InteractiveOutput }
    private var pipeline: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var retryJob: ((String) -> Void)?
    private var autoPasteOnTimeout = true
    private var audioFile: URL?
    public var onWaitChange: ((DictationWait?) -> Void)?
    public private(set) var wait: DictationWait? {
        didSet {
            onWaitChange?(wait)
            guard oldValue?.id != wait?.id else { return }
            timer?.cancel()
            guard let wait, let delay = wait.delay else { return }
            timer = Task { [weak self] in
                do { try await Task.sleep(until: wait.start.advanced(by: .seconds(delay)), clock: .continuous) }
                catch { return }
                self?.act(wait.busy ? .timeout : .close, id: wait.id)
            }
        }
    }

    func beginWait(_ next: DictationWait, retry: @escaping (String) -> Void) {
        retryJob = retry
        wait = next
    }

    public func discardAudio() {
        if let audioFile { RetryRecording(audioFile).discard() }
        audioFile = nil
    }
    public func yieldEscape() {
        if wait?.ownsEscape == true { wait?.yieldEscape() }
    }
    private func current(_ token: UUID?) -> Bool {
        guard let token else { return interactive == nil }
        guard let wait, wait.accepts(token) else { return false }
        if wait.expired() {
            act(.timeout, id: token)
            return false
        }
        return true
    }
    private func stopWaiting() {
        // The cancelled worker may still be reading its prepared request.
        // Never mutate/reuse that instance for another recording or retry.
        if pipeline != nil { speculativePolish = SpeculativePolish() }
        if audioFile == nil && wait?.translation != true { promptContext = nil }
        pipeline?.cancel()
        pipeline = nil
        sessionModeOverride = nil
        lastResult = nil
        state = .idle
    }
    func failStage(_ message: String? = nil, timedOut: Bool = false) {
        stopWaiting()
        if let message { state = .error(message) }
        wait?.change(audioFile == nil ? .translationFailed : timedOut ? .audioTimeout : .audioFailed)
        if let wait, wait.phase == .translationFailed { saveRecord(wait.text, wait.text, false) }
        feedback.playErrorSound()
    }

    public func act(_ action: DictationWait.Action, id: UUID) {
        act(action, id: id, at: .now)
    }
    func act(_ action: DictationWait.Action, id: UUID, at time: ContinuousClock.Instant) {
        guard let snapshot = wait, let interactive else { return }
        let text = snapshot.text
        switch snapshot.decision(action, id: id, at: time) {
        case .ignore: return
        case .retryAudio, .retryTranslation: failStage(timedOut: true)
        case .cancel:
            stopWaiting()
            wait?.change(.cancelled)
            if !text.isEmpty {
                promptContext = nil
                saveRecord(snapshot.text, text, false)
            }
        case .retry:
            retryJob?(text)
        case .close:
            if audioFile != nil { wait?.change(.retained) }
            else { retryJob = nil; promptContext = nil; wait = nil; overlay.hide() }
        case .original, .here:
            let text = action == .here ? snapshot.text : ReplacementManager.apply(to: snapshot.text)
            var result = snapshot
            wait = nil
            stopWaiting()
            if snapshot.phase != .cancelled && snapshot.phase != .moved {
                saveRecord(snapshot.text, text, false)
                if let stamp { DictationStats.shared.record(stamp, text: text, duration: recordingDuration) }
            }
            lastResult = text
            if action == .timeout && !forceAutoPaste && !autoPasteOnTimeout {
                result.change(.saved)
            } else if interactive.insert(text, atCursor: action == .here) {
                if action == .here { overlay.hide(); return }
                result.change(.inserted)
            } else { result.change(interactive.permissionMissing ? .permission : .moved, text: text) }
            wait = result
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

/// Opt-in for the interactive Mac overlay. Each stage has a fresh token so a
/// queued click, timer or provider result can only affect the stage it saw.
public struct DictationWait {
    public enum Phase { case recognizing, polishing, translating, cancelled, audioFailed, audioTimeout, translationFailed, permission, moved, inserted, saved, retained }
    public enum Action { case cancel, original, retry, here, close, timeout }
    enum Decision { case ignore, cancel, original, retry, here, close, retryAudio, retryTranslation }
    static let slow = 10, undo = 8, stop = 60, recognitionCap = 180
    public private(set) var phase: Phase = .recognizing
    public private(set) var id = UUID()
    public private(set) var start = ContinuousClock.now
    public let translation: Bool
    public private(set) var text = ""
    private var yielded = false
    private let duration: Double

    init(translation: Bool, duration: Double = 0) {
        self.translation = translation
        self.duration = duration
    }
    public var busy: Bool { [.recognizing, .polishing, .translating].contains(phase) }
    public var ownsEscape: Bool { handlesEscape(chord: false) }
    public func handlesEscape(chord: Bool) -> Bool { busy && (chord || !yielded) }
    public var card: Bool { phase == .moved || phase == .permission || phase == .translationFailed }
    public var canRetryAudio: Bool { [.retained, .audioFailed, .audioTimeout].contains(phase) || (phase == .cancelled && text.isEmpty) }
    // Allow half the audio duration for long recordings, up to three minutes.
    var limit: Int { phase == .recognizing ? max(Self.stop, min(Self.recognitionCap, Int(duration / 2))) : Self.stop }
    var delay: Int? {
        switch phase {
        case .cancelled: return Self.undo
        case .inserted, .saved: return 3
        default: return busy ? limit : nil
        }
    }
    public func seconds(at time: ContinuousClock.Instant = .now) -> Int? {
        let elapsed = Int((time - start).components.seconds)
        return elapsed >= Self.slow ? elapsed : nil
    }
    mutating func yieldEscape() { yielded = true }
    mutating func recognized(_ raw: String) {
        text = raw
        change(translation ? .translating : .polishing)
    }
    mutating func change(_ next: Phase, text: String? = nil) {
        phase = next
        id = UUID()
        start = .now
        if let text { self.text = text }
    }
    func expired(at time: ContinuousClock.Instant = .now) -> Bool {
        busy && time - start >= .seconds(limit)
    }
    func accepts(_ token: UUID) -> Bool { busy && id == token }
    func decision(_ action: Action, id token: UUID, at time: ContinuousClock.Instant = .now) -> Decision {
        guard token == id else { return .ignore }
        switch action {
        case .cancel: return busy ? .cancel : .ignore
        case .timeout:
            guard expired(at: time) else { return .ignore }
            return phase == .recognizing ? .retryAudio : translation ? .retryTranslation : .original
        case .original:
            switch phase {
            case .polishing: return time - start >= .milliseconds(500) ? .original : .ignore
            case .cancelled: return !text.isEmpty && time - start < .seconds(Self.undo) ? .original : .ignore
            case .translationFailed: return .original
            default: return .ignore
            }
        case .retry: return canRetryAudio || phase == .translationFailed ? .retry : .ignore
        case .here: return phase == .moved ? .here : .ignore
        case .close: return busy ? .ignore : .close
        }
    }

    public enum Match { case field, window, app, unsafe }
    public static func match<T: Equatable>(app: Bool, window: (T?, T?), field: (T?, T?), navigated: Bool) -> Match {
        guard app else { return .unsafe }
        if let a = window.0, let b = window.1, a != b { return .unsafe }
        if let a = field.0, let b = field.1 { return a == b ? .field : .unsafe }
        if navigated { return .unsafe }
        return window.0 != nil && window.1 != nil ? .window : .app
    }
}

@MainActor public protocol InteractiveOutput: TextOutputProvider {
    var permissionMissing: Bool { get }
    func insert(_ text: String, atCursor: Bool) -> Bool
}

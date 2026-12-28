import SwiftUI
import Combine
import AVFoundation
import os
import VowriteKit

@MainActor
final class KeyboardState: ObservableObject {
    /// Codes only. Never log speech, field text or identifiers.
    private static let logger = Logger(subsystem: "com.vowrite.ios.keyboard", category: "recording")

    // UI state
    @Published var viewState: ViewState = .idle
    @Published var audioLevel: Float = 0
    @Published var recordingDuration: TimeInterval = 0
    /// True when background service is not active and user needs to activate it.
    /// The orb is still shown but with a different label ("点击激活").
    @Published var needsActivation: Bool = false

    /// True while the active recording will be translated. Cleared when it ends.
    @Published private(set) var isInTranslateSession = false
    /// Waiting for the first real input from either microphone.
    @Published private(set) var isPreparing = false
    /// The user finished, but the microphone has not reported back yet.
    @Published private(set) var isStopping = false
    /// Decides whether releasing at the top may already finish the recording.
    var heardSpeech: Bool { voicedTicks >= 2 }
    private var voicedTicks = 0
    /// For "try again" after a recording that produced nothing.
    private var lastRoute = Pencil.Route.mic
    var lastWasTranslation: Bool { lastRoute == .translation }
    var recordingScene: String? {
        guard let mode = request?.mode, mode.writingScene != nil || (!mode.isBuiltin && !mode.isTranslation) else { return nil }
        return mode.sceneTitle(chinese: KeyboardText.isChinese, keyboard: true)
    }

    /// What the voice panel shows. The recording itself is driven by `viewState`.
    enum Stage { case ready, preparing, listening, working }
    var stage: Stage {
        if viewState == .processing || isStopping { return .working }
        if viewState == .recording { return .listening }
        return isPreparing ? .preparing : .ready
    }

    // F-071: Input mode toggle
    @Published var inputMode: InputMode = .voice
    @Published var keyboardLayout: KeyboardLayout = .letters
    @Published var keyboardShift: ShiftMode = .off

    // Configuration state
    @Published var currentMode: Mode = Mode.builtinModes[1] // Clean
    @Published var modes: [Mode] = Mode.builtinModes
    @Published var styles: [OutputStyle] = OutputStyle.builtinStyles
    @Published var aiEnabled: Bool = true
    @Published var currentStyleName: String = "Default"
    @Published var hasFullAccess: Bool = false
    @Published var isConfigured: Bool = false

    // IPC
    private let ipc = BackgroundRecordingIPC.shared
    private var pollTimer: Timer?
    private var lastPoll: UInt64?
    private var pendingTouch: [(RecordingDiagnostic.Kind, Date)] = []
    private var previousStage = Stage.ready

    // A microphone tap precedes allocation of its mailbox ID. Preserve the actual timestamps.
    func trace(_ event: RecordingDiagnostic.Kind, code: Int? = nil) {
        if event == .downMic { flushTouches(); pendingTouch = [(event, Date())]; return }
        if event == .upMic, !pendingTouch.isEmpty { pendingTouch.append((event, Date())); return }
        if [.ignored, .systemCancel, .shortSwipe, .hidden].contains(event) { flushTouches() }
        RecordingDiagnostic.record(event, request?.source.id, code: code)
    }

    private func flushTouches(_ id: UUID? = nil) {
        for (kind, time) in pendingTouch { RecordingDiagnostic.record(kind, id, at: time) }
        pendingTouch.removeAll()
    }

    private func traceStage() {
        guard previousStage != stage else { return }
        previousStage = stage
        switch stage {
        case .ready: trace(.ready)
        case .working: trace(.working)
        case .preparing: trace(.preparing)
        case .listening: trace(.listening)
        }
    }
    private var serviceCheckTimer: Timer?
    private static let mailbox = RecordingMailbox(role: .keyboard)
    private static weak var owner: KeyboardState?
    private var request: RecordingRequest?
    private var target: RecordingTarget?
    private var identifierMoved = false
    private var held: HeldResult?
    private var resultRoute = (isX: false, translating: false)
    // Survives controller replacement in this process only. Never retain the old field.
    private static var remainder: XThreadRemainder?
    private static var lastThreadTap: ContinuousClock.Instant?
    var acceptsThreadTap: Bool { XThreadRemainder.acceptsTap(after: Self.lastThreadTap) }
    var thread: XThreadRemainder? { Self.remainder }
    private var micStart = KeyboardMicStart.idle
    private var release = KeyboardMicStart.Release()
    private var releaseStart = ContinuousClock.now
    var defersMicHaptic: Bool { isPreparing && micStart != .idle }
    private var appStartedAt: ContinuousClock.Instant?
    var appElapsed: Duration? { appStartedAt?.duration(to: .now) }
    @Published var micClosing = false
    private var stoppedAt: Date?
    private var retryDeadline: ContinuousClock.Instant?
    private var lastRetry: ContinuousClock.Instant?
    var isRetrying: Bool { retryDeadline != nil && viewState == .processing }
    var canRetry: Bool {
        if case .error = viewState { return request != nil && retryDeadline != nil }
        return false
    }

    // Recording inside the keyboard. See `DirectRecording` for who may hold the microphone.
    private var direct: DirectRecording?
    /// The keyboard's microphone did not start. Use the containing app until the keyboard appears again.
    private var directFailed = false
    private var notedAt = Date.distantPast
    private var directAvailable: Bool {
        !directFailed && hasFullAccess && DirectRecordingSwitch.isOn(in: VowriteStorage.defaults) &&
            MicrophoneAccess.allowsKeyboard(
                own: AVAudioApplication.shared.recordPermission,
                appGranted: VowriteStorage.defaults.bool(forKey: MicrophoneAccess.key)
            )
    }

    weak var inputViewController: UIInputViewController?

    /// SwiftUI openURL action, injected from KeyboardView.
    /// Used as the primary URL-opening strategy (works on iOS 18+).
    var openURLAction: OpenURLAction?

    enum ViewState: Equatable {
        case idle, recording, processing, error(String)
        /// Non-blocking notice after ordinary dictation fell back to the transcript.
        case warning(String)
        /// Ended for a reason the user did not ask for. Stays until dismissed or the next recording.
        case stopped(RecordingStop)
        /// The text is ready, but only the user can confirm that this is the right field.
        case awaitingInsert
        case noFullAccess, noAPIKey, noMicAccess, bgServiceNotRunning
    }

    enum InputMode: Equatable { case voice, keyboard }
    enum KeyboardLayout: Equatable { case letters, numbers, symbols }
    enum ShiftMode: Equatable { case off, shift, capsLock }

    init(inputViewController: UIInputViewController) {
        self.inputViewController = inputViewController
        reloadConfiguration()
        startServiceCheckTimer()
    }

    deinit {
        serviceCheckTimer?.invalidate()
        pollTimer?.invalidate()
    }

    /// A new keyboard session never presents a previous session's interruption.
    func reloadConfiguration(appearing: Bool = false) {
        if appearing { trace(.appeared); traceStage() }
        // A reappearing controller cannot prove continuity of the input target.
        // Never reconstruct a claim or insert a result left by a previous keyboard.
        if canRetry { cancelRecording() }
        interrupt(.keyboardReloaded)
        discardHeld(.keyboardReloaded)
        micClosing = false
        // F-071: Always reset input mode on each keyboard activation
        inputMode = .voice
        keyboardLayout = .letters
        keyboardShift = .off

        hasFullAccess = inputViewController?.hasFullAccess ?? false

        if !hasFullAccess {
            viewState = .noFullAccess
            return
        }

        _ = Self.mailbox
        if Self.owner == nil, let orphan = RecordingRequest.latest(in: VowriteStorage.defaults) {
            // The keyboard process died. Date the stop by its last sign of life.
            if let time = orphan.lastRenewal(in: VowriteStorage.defaults) {
                RecordingStop.keyboardReloaded.remember(in: VowriteStorage.defaults, at: time)
            }
            orphan.clear(in: VowriteStorage.defaults)
            ipc.sendCommand(.cancel)
        }

        // Reload all Managers
        let modeManager = ModeManager.shared
        modeManager.reload()
        OutputStyleManager.shared.reload()
        VocabularyManager.shared.reload()
        ReplacementManager.shared.reload()

        modes = modeManager.modes
        styles = OutputStyleManager.shared.styles
        syncMode()

        // Check API config
        let sttConfig = APIConfig.stt
        isConfigured = sttConfig.provider.hasSTTSupport && (!sttConfig.requiresAPIKey || sttConfig.hasKey)

        if !isConfigured && thread == nil {
            viewState = .noAPIKey
            return
        }

        if appearing { directFailed = false }
        needsActivation = !ipc.isServiceAlive && !directAvailable
        if appearing { _ = RecordingStop.takeRecent(in: VowriteStorage.defaults) }
        viewState = thread == nil ? .idle : .awaitingInsert
    }

    func dismissStop() {
        _ = RecordingStop.takeRecent(in: VowriteStorage.defaults)
        reloadConfiguration()
    }

    /// The host changed text or the cursor, or is moving to another field.
    func updateProxy(_ proxy: UITextDocumentProxy) {
        target?.noteHostChange()
        if case .stop(let reason) = check(proxy) { interrupt(reason) }
    }

    private func check(_ proxy: UITextDocumentProxy) -> RecordingTarget.Check {
        target?.check(id: Self.documentID(proxy)) { Self.fieldHash(proxy) } ?? .same
    }

    /// Declared nonnull, but read through the runtime so a host without one cannot crash the keyboard.
    private static func documentID(_ proxy: UITextDocumentProxy) -> UUID? {
        proxy.perform(#selector(getter: UITextDocumentProxy.documentIdentifier))?.takeUnretainedValue() as? UUID
    }

    /// nil when the field shows no text.
    private static func fieldHash(_ proxy: UITextDocumentProxy) -> Int? {
        let text = [proxy.documentContextBeforeInput, proxy.selectedText, proxy.documentContextAfterInput]
        guard text.contains(where: { $0?.isEmpty == false }) else { return nil }
        var hasher = Hasher()
        hasher.combine(text)
        hasher.combine(proxy.keyboardType?.rawValue)
        hasher.combine(proxy.returnKeyType?.rawValue)
        hasher.combine(proxy.isSecureTextEntry)
        return hasher.finalize()
    }

    func switchMode(to mode: Mode) {
        ModeManager.shared.select(mode)
        syncMode()
    }

    func changeLevel(_ level: PolishLevel) {
        ModeManager.shared.changeMicLevel(level)
        syncMode()
    }

    private func syncMode() {
        currentMode = ModeManager.shared.currentMode
        aiEnabled = currentMode.polishEnabled
        if let styleId = currentMode.outputStyleId {
            currentStyleName = styles.first { $0.id == styleId }?.name ?? "None"
        } else {
            currentStyleName = "None"
        }
    }

    func selectStyle(_ style: OutputStyle) {
        currentStyleName = style.name
    }

    func toggleAI() {
        aiEnabled.toggle()
    }

    // MARK: - Translation target

    /// The mode the next translation uses. See `RecordingRequest.start`.
    private var translation: Mode? {
        currentMode.isTranslation ? currentMode : modes.first { $0.isTranslation }
    }
    var targetLanguage: SupportedLanguage {
        translation?.targetLanguage.flatMap { SupportedLanguage(rawValue: $0) } ?? .en
    }

    private static let recentTargetsKey = "keyboardRecentTranslationTargets"
    /// The current target first, then the ones used before it.
    var recentTargets: [SupportedLanguage] {
        let stored = VowriteStorage.defaults.stringArray(forKey: Self.recentTargetsKey) ?? []
        let all = [targetLanguage] + stored.compactMap { SupportedLanguage(rawValue: $0) } + [.de, .en, .zhHans]
        return Array(all.reduce(into: [SupportedLanguage]()) { if !$0.contains($1) { $0.append($1) } }.prefix(3))
    }

    /// Same place as the app's setting. It applies from the next recording on.
    func setTarget(_ language: SupportedLanguage) {
        let manager = ModeManager.shared
        manager.reload() // Do not write back what the app changed meanwhile.
        guard let id = translation?.id, var mode = manager.modes.first(where: { $0.id == id }) else { return }
        let recent = recentTargets
        mode.targetLanguage = language.rawValue
        manager.updateMode(mode)
        modes = manager.modes
        if currentMode.id == id { currentMode = mode }
        VowriteStorage.defaults.set(([language] + recent).map(\.rawValue), forKey: Self.recentTargetsKey)
    }

    // MARK: - Recording via IPC

    func startRecording() { start(.mic) }
    func startScene() {
        guard stage == .ready, !needsActivation else { return }
        switch viewState {
        case .idle, .warning: start(.pencil)
        default: break
        }
    }
    func startTranslateRecording() { start(.translation) }
    func startAgain() { start(lastRoute) }

    // Keep the original target and route. Only the mailbox source changes.
    func retryRecording() {
        defer { traceStage() }
        trace(.retry)
        guard canRetry, RecordingRetry.acceptsTap(after: lastRetry),
              let old = request, let keyboard = Self.mailbox, Self.owner === self else { return }
        guard let controller = inputViewController, controller.hasFullAccess else { return interrupt(.accessLost) }
        if case .stop(let reason) = check(controller.textDocumentProxy) { return interrupt(reason) }
        guard let retryDeadline, .now < retryDeadline else { return recordingGone() }
        if direct == nil, old.interruption(in: VowriteStorage.defaults) != nil { return recordingGone() }
        lastRetry = .now
        let next = old.retry(with: keyboard.request(old.source.intent))
        viewState = .processing
        isInTranslateSession = next.mode.isTranslation
        stoppedAt = Date()
        if let direct {
            guard direct.resume(next) else {
                _ = keyboard.cancel(next.source)
                return recordingGone()
            }
            request = next
        } else {
            guard next.send(to: VowriteStorage.defaults) else {
                _ = keyboard.cancel(next.source)
                next.clear(in: VowriteStorage.defaults)
                return recordingGone()
            }
            request = next
            trace(.sent)
            ipc.sendCommand(.start)
        }
    }

    private func recordingGone() {
        finish(.error(RecordingRetry.gone), cancel: true)
    }

    private func failed(_ message: String) {
        guard RecordingRetry.eligible(message) else { return finish(.error(message), cancel: direct != nil) }
        retryDeadline = retryDeadline ?? .now + .seconds(600)
        micStart = .idle
        isStopping = false
        isPreparing = false
        isInTranslateSession = false
        viewState = .error(message)
    }

    private func start(_ route: Pencil.Route, allowDirectRetry: Bool = true) {
        defer { flushTouches(); traceStage() }
        guard stage == .ready, thread == nil, acceptsThreadTap else { return }
        let tappedAt = ContinuousClock.now
        if let owner = Self.owner, owner !== self { owner.interrupt(.replaced) }
        if canRetry { cancelRecording() }
        // Never replay a tap later: the keyboard or input target may have changed.
        micClosing = !DirectRecording.canStart(after: direct)
        guard !micClosing else { trace(.closing); return }
        if Self.owner === self { cancelRecording() }
        if case .error(let code) = viewState, LimitNotice(code) != nil {
            viewState = .idle
        }
        lastRoute = route
        let mode = route.resolve(ModeManager.shared, translation: translation)
        discardHeld()
        _ = RecordingStop.takeRecent(in: VowriteStorage.defaults)
        // Update the label too, so the tap has a visible effect even if the app does not open.
        let alive = ipc.isServiceAlive
        guard alive || directAvailable else { needsActivation = true; openContainerApp(path: "activate"); return }
        guard let controller = inputViewController, controller.hasFullAccess,
              let keyboard = Self.mailbox else { viewState = .noFullAccess; return }
        let proxy = controller.textDocumentProxy
        let field = RecordingTarget(id: Self.documentID(proxy), context: Self.fieldHash(proxy))
        // Polish runs in the containing app, so keyboard memory never turns it off.
        guard let attempt = RecordingRequest.start(
            keyboard: keyboard, selected: mode, oneShot: lastWasTranslation, modes: modes,
            aiEnabled: mode.polishEnabled,
            style: nil, globalLanguage: LanguageConfig.globalLanguage
        ) else { viewState = .error("Translate mode not configured"); return }
        Self.owner = self
        flushTouches(attempt.source.id)
        request = attempt
        resultRoute = (attempt.mode.writingScene == .x, attempt.mode.isTranslation || attempt.source.intent != .dictation)
        target = field
        identifierMoved = false
        if !alive { startDirect(attempt, in: controller.view); return }
        guard attempt.send(to: VowriteStorage.defaults) else { interrupt(.startNotSaved); return }
        // With the note in pollIPCState, tells the two suspected silent causes apart on a device.
        Self.logger.notice("start synchronize=\(VowriteStorage.defaults.synchronize(), privacy: .public)")
        appStartedAt = tappedAt
        micStart = .waiting(attempt.source.id, allowDirect: allowDirectRetry)
        prepare(attempt)
        trace(.sent)
        ipc.sendCommand(.start)
        startPolling()
    }

    private func prepare(_ request: RecordingRequest) {
        viewState = .idle
        voicedTicks = 0
        isInTranslateSession = request.mode.isTranslation
        isPreparing = true
    }

    private func showRecording(_ request: RecordingRequest) {
        isInTranslateSession = request.mode.isTranslation
        isPreparing = false
        viewState = .recording
        voicedTicks = 0
        audioLevel = 0
        recordingDuration = 0
    }

    /// Same limit as the silence check before transcription.
    private func show(level: Float, duration: TimeInterval) {
        if level > 0.05 { voicedTicks += 1 }
        audioLevel = level
        recordingDuration = duration
    }

    /// The preparing screen stays until the first real sound arrives.
    private func startDirect(_ attempt: RecordingRequest, in view: UIView) {
        let request = attempt.forExercise(raw: VoiceSetup.Exercise.live()?.raw == true)
        self.request = request
        trace(.direct)
        guard request.isConfigured() else { finish(.error("Missing configuration"), cancel: true); return }
        let polish = SpeculativePolish()
        let limit = DirectAudio.maxDuration(for: APIConfig.stt.provider)
        let recording = DirectRecording(request: request, mic: WebMic(host: view), maxDuration: limit) { input, owns in
            let current = input.request.retryOf == nil ? polish : SpeculativePolish()
            return await input.request.transcribeAndPolish(input: input, polish: current, owns: owns)
        }
        recording.onEvent = { [weak self] event in
            guard let self, self.request?.source == request.source else { return }
            defer { traceStage() }
            switch event {
            case .recording:
                showRecording(request)
                if micStart == .retrying { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                _ = request.isConfigured(warmUp: { polish.warmUpConnection() })
            case .processing:
                stoppedAt = stoppedAt ?? Date()
                viewState = .processing
            case .unavailable:
                trace(.unavailable)
                if micStart == .retrying {
                    directFailed = true
                    finish(.error(KeyboardMicStart.unavailable), cancel: true)
                    return
                }
                // The microphone is off by now, so the containing app may take it.
                finish(.idle, cancel: true)
                if !ipc.isServiceAlive { directFailed = true }
                start(lastRoute, allowDirectRetry: false)
            case .interrupted:
                trace(.interrupted)
                finish(.error("Recording interrupted (phone call or other audio)"), cancel: true)
            }
        }
        direct = recording
        notedAt = .distantPast
        prepare(request)
        startPolling()
        recording.start()
    }

    /// Direct input reports the first sample synchronously. An app recording may already
    /// contain speech when the keyboard is still waiting for its next IPC poll.
    var waitingWithoutCapture: Bool {
        isPreparing && (direct?.isOpening ?? (micStart == .retrying))
    }

    func stopRecording() {
        defer { traceStage() }
        let instant = DispatchTime.now().uptimeNanoseconds
        guard let request else { trace(.noRequest); return }
        guard stoppedAt == nil else { trace(.duplicate); return }
        guard stage == .listening || stage == .preparing else { trace(.notListening); return }
        if waitingWithoutCapture { cancelRecording(); return }
        if let direct {
            guard !direct.isOpening else { trace(.opening); cancelRecording(); return }
            stoppedAt = Date()
            isStopping = true
            trace(.directStop)
            direct.stop()
            return
        }
        guard request.send(to: VowriteStorage.defaults, stop: true, now: instant) else {
            interrupt(request.interruption(in: VowriteStorage.defaults) ?? .stopNotSaved)
            return
        }
        stoppedAt = Date()
        isStopping = true
        // Only the app can trim to the tap and decide whether to return speech.
        // Never time out into direct capture once the user has asked to stop.
        isPreparing = false
        micStart.cancel()
        trace(.stopSent)
        ipc.sendCommand(.stop)
    }

    /// The user cancelled. Everything else must use `interrupt`.
    func cancelRecording() {
        guard request != nil else { trace(.noRequest); return }
        micStart.cancel()
        finish(.idle, cancel: true)
    }

    private func interrupt(_ reason: RecordingStop) {
        guard request != nil else { return }
        trace(.interruption, code: reason.rawValue)
        finish(.idle, cancel: true)
        show(reason)
    }

    private func show(_ reason: RecordingStop) {
        Self.logger.notice("stopped K\(reason.rawValue, privacy: .public)")
        reason.remember(in: VowriteStorage.defaults)
        viewState = .stopped(reason)
    }

    // MARK: - Held result

    // Called only inside the original claim/receipt path. History still gets the full text.
    private func insertFirst(_ text: String, into proxy: UITextDocumentProxy) {
        let posts = XPosts.split(text, isBuiltinX: resultRoute.isX, translating: resultRoute.translating)
        Self.remainder = XThreadRemainder(afterFirst: posts)
        proxy.insertText(posts[0])
    }

    private func afterInsertion(_ warning: String?) -> ViewState {
        guard thread != nil else { return warning.map(ViewState.warning) ?? .idle }
        Self.remainder?.usedOriginal = warning != nil
        return .awaitingInsert
    }

    func insertNext(after inserted: Int, combine: Bool = false) {
        guard acceptsThreadTap, var queue = thread, queue.inserted == inserted, viewState == .awaitingInsert,
              let controller = inputViewController, controller.hasFullAccess else { return }
        let proxy = controller.textDocumentProxy
        var output = ""
        queue.insert(combine: combine) { output = $0 }
        Self.lastThreadTap = .now
        Self.remainder = queue.finished ? nil : queue
        viewState = queue.finished ? (isConfigured ? .idle : .noAPIKey) : .awaitingInsert
        proxy.insertText(output)
    }

    func discardThread() {
        guard acceptsThreadTap, thread != nil else { return }
        Self.remainder = nil
        viewState = isConfigured ? .idle : .noAPIKey
    }

    /// The user confirmed the current field. Works once.
    func insertHeld() {
        guard let held, let keyboard = Self.mailbox, let proxy = inputViewController?.textDocumentProxy,
              held.insert(keyboard: keyboard, into: { insertFirst($0, into: proxy) }) else {
            discardHeld(.resultExpired)
            return
        }
        RecordingDiagnostic.record(.inserted, held.source.id)
        self.held = nil
        ipc.sendCommand(.stop) // Wake the service to book the receipt.
        viewState = afterInsertion(held.warning)
    }

    /// Nothing is inserted or booked. Without a reason, the user asked for it.
    func discardHeld(_ reason: RecordingStop? = nil) {
        guard let held else { return }
        self.held = nil
        _ = Self.mailbox?.cancel(held.source)
        viewState = .idle
        if let reason { show(reason) }
    }

    private func finish(_ state: ViewState, cancel: Bool = false) {
        guard let request else { return }
        request.clear(in: VowriteStorage.defaults)
        if cancel { trace(.cancelSent); _ = Self.mailbox?.cancel(request.source) }
        if let direct {
            self.direct = nil
            direct.cancel() // Closes the microphone and deletes the audio, whatever the state.
            _ = RecordingStop.takeRecent(in: VowriteStorage.defaults)
        } else {
            // Wake the service to reconcile cancellation or a newly written receipt.
            ipc.sendCommand(cancel ? .cancel : .stop)
        }
        if Self.owner === self { Self.owner = nil }
        if case .awaitingInsert = state { trace(.held) }
        trace(.ready)
        previousStage = .ready
        self.request = nil
        retryDeadline = nil
        lastRetry = nil
        appStartedAt = nil
        target = nil
        micStart = .idle
        stoppedAt = nil
        stopPolling()
        isInTranslateSession = false
        isPreparing = false
        isStopping = false
        viewState = state
    }

    /// Also runs when the user switches to another keyboard.
    func viewWillDisappear() {
        trace(.hidden)
        if canRetry { cancelRecording() }
        interrupt(.keyboardClosed)
        discardHeld(.keyboardClosed)
    }

    /// The keyboard is suspended next, without `viewWillDisappear`, and could not close its microphone then.
    func hostDidEnterBackground() {
        if retryDeadline != nil { cancelRecording() }
        if direct != nil || isPreparing { interrupt(.keyboardClosed) }
    }

    // MARK: - Service Alive Check

    /// Periodically re-check if the background service is alive,
    /// so the UI updates when the user activates it via deep link and returns.
    private func startServiceCheckTimer() {
        serviceCheckTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.held?.expired() == true { self.discardHeld(.resultExpired) }
                let alive = self.ipc.isServiceAlive
                if self.needsActivation && alive {
                    #if DEBUG
                    print("[Vowrite KB] Background service detected alive, clearing needsActivation")
                    #endif
                    self.needsActivation = false
                } else if !self.needsActivation && !alive && !self.directAvailable && self.viewState == .idle && self.request == nil {
                    #if DEBUG
                    print("[Vowrite KB] Background service heartbeat lost")
                    #endif
                    self.needsActivation = true
                }
            }
        }
    }

    // MARK: - IPC Polling

    private func startPolling() {
        stopPolling()
        lastPoll = DispatchTime.now().uptimeNanoseconds
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollIPCState() }
        }
        pollTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopPolling() {
        lastPoll = nil
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollIPCState() {
        let tick = DispatchTime.now().uptimeNanoseconds
        if let lastPoll, tick - lastPoll > 500_000_000 {
            RecordingDiagnostic.record(.stalled, request?.source.id, ms: Int((tick - lastPoll) / 1_000_000))
        }
        lastPoll = tick
        defer { traceStage() }
        guard let request, let keyboard = Self.mailbox, let controller = inputViewController else {
            interrupt(.keyboardClosed)
            return
        }
        guard Self.owner === self else { interrupt(.replaced); return }
        guard controller.hasFullAccess else { interrupt(.accessLost); return }
        let proxy = controller.textDocumentProxy
        if direct == nil, micStart != .retrying, let reason = request.interruption(in: VowriteStorage.defaults) {
            if retryDeadline != nil { return recordingGone() }
            return interrupt(reason)
        }
        if RecordingRetry.expired(retryDeadline, running: isRetrying) { return recordingGone() }
        if canRetry { return } // Renew the lease, but never claim the failed source again.
        let field = check(proxy)
        if case .stop(let reason) = field { interrupt(reason); return }
        let unsure = field == .unsure
        if !identifierMoved, target?.id != Self.documentID(proxy) {
            identifierMoved = true
            Self.logger.notice("document identifier moved, empty=\(unsure, privacy: .public)")
        }
        if micStart == .retrying, isPreparing, !micStart.continueRetry(sameField: !unsure) {
            interrupt(.fieldUnconfirmed)
            return
        }
        if let direct { poll(direct, request, unsure: unsure, keyboard: keyboard, proxy: proxy); return }
        if micStart == .retrying {
            retryDirect(request, keyboard: keyboard, controller: controller)
            return
        }
        // The field was checked above in this same main-actor turn.
        let result = request.poll(keyboard: keyboard, targetMatches: true, hold: unsure) {
            // The host may report this insert synchronously, which is not a field change.
            target = nil
            insertFirst($0, into: proxy)
            trace(.inserted)
        }
        guard self.request?.source == request.source else { return }
        if let result { RecordingDiagnostic.result(result, request.source.id) }
        if isPreparing {
            switch result {
            case .recording, nil, .error(KeyboardMicStart.unavailable):
                let failure = result == .error(KeyboardMicStart.unavailable) ? KeyboardMicStart.unavailable : nil
                micStart.update(activeID: ipc.activeSessionId, elapsed: appElapsed ?? .zero, failure: failure,
                                sameField: !unsure, directAvailable: directAvailable)
                if failure == nil, micStart != .listening, (appElapsed ?? .zero) >= .milliseconds(2300) { trace(.timeout) }
                switch micStart {
                case .listening:
                    showRecording(request)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                case .retrying:
                    trace(.fallback)
                    // Retire the source before waiting. Never poll its result again.
                    release = KeyboardMicStart.Release()
                    request.clear(in: VowriteStorage.defaults)
                    _ = keyboard.cancel(request.source)
                    releaseStart = .now
                    ipc.sendCommand(.cancel)
                    retryDirect(request, keyboard: keyboard, controller: controller, confirmed: failure != nil)
                    if direct == nil, micStart == .retrying {
                        let deadline = releaseStart.advanced(by: KeyboardMicStart.Release.limit)
                        Task { [weak self] in
                            try? await Task.sleep(until: deadline, clock: .continuous)
                            guard self?.request?.source == request.source, self?.micStart == .retrying else { return }
                            self?.pollIPCState()
                        }
                    }
                    return
                case .failed: finish(.error(KeyboardMicStart.unavailable), cancel: true); return
                case .cancelled: interrupt(.fieldUnconfirmed); return
                case .idle, .waiting: return
                }
            default: break
            }
        }
        switch result {
        case .done(let text, let warning):
            if unsure { held = HeldResult(source: request.source, text: text, warning: warning) }
            finish(unsure ? .awaitingInsert : afterInsertion(warning))
        case .error(let message):
            failed(message)
        case .cancelled:
            interrupt(stoppedAt == nil ? .cancelledByApp : .nothingUsable)
        case .recording, nil:
            if request.retryOf != nil {
                let elapsed = Date().timeIntervalSince(stoppedAt ?? .distantPast)
                if !RecordingRetry.canAwaitService(heartbeat: ipc.serviceHeartbeat, acknowledged: result != nil, elapsed: elapsed) {
                    recordingGone()
                }
                return
            }
            guard ipc.isServiceAlive else { interrupt(.serviceStopped); return }
            if let stoppedAt, Date().timeIntervalSince(stoppedAt) >= 300 { interrupt(.timedOut); return }
            guard result != nil else { return }
            if stoppedAt != nil, request.isClosed(in: VowriteStorage.defaults) {
                viewState = .processing
            } else {
                show(level: ipc.audioLevel, duration: ipc.recordingDuration)
            }
        }
    }

    private func retryDirect(_ old: RecordingRequest, keyboard: RecordingMailbox, controller: UIInputViewController,
                             confirmed: Bool = false) {
        guard release.ready(activeID: ipc.activeSessionId, confirmed: confirmed || old.isClosed(in: VowriteStorage.defaults),
                            elapsed: releaseStart.duration(to: .now)) else { return }
        guard RecordingRequest.latest(in: VowriteStorage.defaults) == nil else { interrupt(.superseded); return }
        guard directAvailable else { finish(.error(KeyboardMicStart.unavailable), cancel: true); return }
        let next = RecordingRequest(source: keyboard.request(old.source.intent), mode: old.mode, useAI: old.useAI)
        startDirect(next, in: controller.view)
    }

    /// The same decisions as `pollIPCState`, for a recording that never leaves the keyboard.
    private func poll(
        _ direct: DirectRecording, _ request: RecordingRequest, unsure: Bool,
        keyboard: RecordingMailbox, proxy: UITextDocumentProxy
    ) {
        // Standby can still be alive after a timeout. It no longer owns this request.
        direct.tick(serviceAlive: micStart != .retrying && ipc.isServiceAlive)
        guard self.direct === direct else { return }
        if !direct.isOpening, Date().timeIntervalSince(notedAt) >= 5 {
            // If iOS kills the keyboard now, the next one can still say that speech was lost.
            notedAt = Date()
            RecordingStop.keyboardReloaded.remember(in: VowriteStorage.defaults)
        }
        guard let result = direct.takeResult() else {
            if let stoppedAt, Date().timeIntervalSince(stoppedAt) >= 300 { interrupt(.timedOut); return }
            if viewState == .recording {
                show(level: direct.level, duration: direct.duration)
            }
            return
        }
        RecordingDiagnostic.result(result.payload, request.source.id)
        switch result.payload {
        case .done(let text, let warning):
            let ready = HeldResult(source: request.source, text: text, warning: warning, record: result.record)
            if unsure {
                held = ready
                finish(.awaitingInsert)
                return
            }
            // The host may report this insert synchronously, which is not a field change.
            target = nil
            let inserted = ready.insert(keyboard: keyboard) { insertFirst($0, into: proxy) }
            guard self.request?.source == request.source else { return }
            if inserted { trace(.inserted); finish(afterInsertion(warning)) } else { interrupt(.superseded) }
        case .error(let message):
            failed(message)
        case .cancelled, .recording:
            interrupt(.nothingUsable)
        }
    }

    // MARK: - Keyboard actions

    func advanceToNextKeyboard() {
        inputViewController?.advanceToNextInputMode()
    }

    /// Returns the UIInputViewController for UIKit globe button integration
    var viewController: UIInputViewController? {
        inputViewController
    }

    func insertSpace() {
        inputViewController?.textDocumentProxy.insertText(" ")
    }

    func insertReturn() {
        inputViewController?.textDocumentProxy.insertText("\n")
    }

    func deleteBackward() {
        inputViewController?.textDocumentProxy.deleteBackward()
    }

    // MARK: - F-067 Bulk Delete

    /// Tier of the long-press delete popup. Selected based on how long the
    /// finger has rested on the popup before the user lifts.
    enum BulkDeleteTier: Equatable {
        case word, line, paragraph, all

        static func from(elapsed: TimeInterval) -> BulkDeleteTier {
            switch elapsed {
            case ..<0.5:  return .word
            case ..<1.3:  return .line
            case ..<2.5:  return .paragraph
            default:      return .all
            }
        }

        var label: String {
            switch self {
            case .word:      return "删除单词"
            case .line:      return "删除整行"
            case .paragraph: return "删除整段"
            case .all:       return "删除全部"
            }
        }
    }

    /// Delete the chunk of text that corresponds to `tier`, computed by
    /// rewinding through `documentContextBeforeInput`. Each step calls
    /// `deleteBackward()`, which removes one user-perceived character
    /// (grapheme cluster) per call.
    func bulkDelete(tier: BulkDeleteTier) {
        guard let proxy = inputViewController?.textDocumentProxy,
              let context = proxy.documentContextBeforeInput,
              !context.isEmpty
        else { return }

        let count: Int
        switch tier {
        case .word:      count = Self.charsToDeleteForWord(in: context)
        case .line:      count = Self.charsToDeleteForLine(in: context)
        case .paragraph: count = Self.charsToDeleteForParagraph(in: context)
        case .all:       count = context.count
        }

        guard count > 0 else { return }
        for _ in 0..<count {
            proxy.deleteBackward()
        }
    }

    /// Word: skip trailing whitespace from the cursor, then walk back until
    /// the next whitespace or punctuation. CJK text (no spaces) collapses to
    /// "delete back to the previous punctuation" — typically a sentence,
    /// which is still a sensible smallest tier.
    static func charsToDeleteForWord(in text: String) -> Int {
        var idx = text.endIndex
        // Skip trailing whitespace.
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            if text[prev].isWhitespace { idx = prev } else { break }
        }
        // Walk back the word body.
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            let c = text[prev]
            if c.isWhitespace || c.isPunctuation { break }
            idx = prev
        }
        let count = text.distance(from: idx, to: text.endIndex)
        return max(count, 1)
    }

    /// Line: rewind to the position just after the previous `\n`, or the
    /// start of context if none.
    static func charsToDeleteForLine(in text: String) -> Int {
        if let nl = text.lastIndex(of: "\n") {
            return text.distance(from: text.index(after: nl), to: text.endIndex)
        }
        return text.count
    }

    /// Paragraph: rewind to just after the previous `\n\n`, or the start of
    /// context if none.
    static func charsToDeleteForParagraph(in text: String) -> Int {
        if let range = text.range(of: "\n\n", options: .backwards) {
            return text.distance(from: range.upperBound, to: text.endIndex)
        }
        return text.count
    }

    func insertText(_ text: String) {
        inputViewController?.textDocumentProxy.insertText(text)
    }

    // MARK: - F-071 Input Mode

    private var lastShiftTapDate: Date?

    func toggleInputMode() {
        guard viewState != .recording && viewState != .processing && (direct == nil || canRetry) else { return }
        if inputMode == .voice {
            inputMode = .keyboard
        } else {
            keyboardLayout = .letters
            keyboardShift = .off
            inputMode = .voice
        }
    }

    func handleShiftTap() {
        let now = Date()
        switch keyboardShift {
        case .capsLock:
            keyboardShift = .off
        case .shift:
            if let last = lastShiftTapDate, now.timeIntervalSince(last) < 0.4 {
                keyboardShift = .capsLock
            } else {
                keyboardShift = .off
            }
        case .off:
            keyboardShift = .shift
        }
        lastShiftTapDate = now
    }

    func typeLetter(_ char: String) {
        let output = keyboardShift == .off ? char.lowercased() : char.uppercased()
        insertText(output)
        if keyboardShift == .shift { keyboardShift = .off }
    }

    func dismissKeyboard() {
        inputViewController?.dismissKeyboard()
    }

    // MARK: - Container App Deep Link

    /// Open the container app via URL scheme.
    /// Used as a fallback when the `Link`-based approach isn't available
    /// (e.g., StatusBanner action buttons, edge cases in startRecording).
    func openContainerApp(path: String = "activate") {
        guard let url = URL(string: "vowrite://\(path)") else { return }

        // Primary: SwiftUI openURL action (works on iOS 18+)
        if let openURL = openURLAction {
            openURL(url)
            return
        }

        // Fallback: responder chain (works on iOS ≤17)
        let selector = NSSelectorFromString("openURL:")
        var responder: UIResponder? = inputViewController
        while let r = responder {
            if r.responds(to: selector) {
                r.perform(selector, with: url)
                return
            }
            responder = r.next
        }
    }
}

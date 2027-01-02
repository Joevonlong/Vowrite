import SwiftUI
import SwiftData
import Combine
import VowriteKit

@MainActor
final class AppState: ObservableObject {
    @Published var state: VowriteState = .idle
    @Published var audioLevel: Float = 0
    @Published var recordingDuration: TimeInterval = 0
    @Published var lastResult: String?
    @Published var lastRawTranscript: String?
    @Published var historyUnavailable: Bool = false

    @Published var setup = MacSetup()
    func refreshSetup() { setup = MacSetup() }
    func translate() {
        guard !engine.isRecording else { return }
        engine.startTranslateRecording()
    }
    @Published var wait: DictationWait?
    private let output = ProcessingOutput()
    private var waitMonitors: [Any] = []
    let modelContainer: ModelContainer
    let engine: DictationEngine
    let hotkeyManager = MacHotkeyManager()

    private var cancellables = Set<AnyCancellable>()
    private var escGlobalMonitor: Any?
    private var escLocalMonitor: Any?

    var menuBarIcon: String { engine.menuBarIcon }
    var isRecording: Bool { engine.isRecording }
    var hasAPIKey: Bool { engine.hasAPIKey }

    // MARK: Stats
    @Published private(set) var stats = StatsSnapshot()
    var totalDictationTime: TimeInterval { stats.total.seconds }
    var totalWords: Int { stats.total.words }
    var totalDictations: Int { stats.total.dictations }

    init() {
        let schema = Schema([DictationRecord.self])
        let primary = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        if let container = try? ModelContainer(for: schema, configurations: [primary]) {
            modelContainer = container
        } else {
            // Fallback to in-memory store so the app still boots; HistoryView shows a banner.
            let inMemory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                modelContainer = try ModelContainer(for: schema, configurations: [inMemory])
            } catch {
                fatalError("In-memory model container failed to initialize: \(error)")
            }
            historyUnavailable = true
        }

        let overlay = MacOverlayController.shared
        engine = DictationEngine(
            textOutput: output,
            permissions: MacPermissionProvider(),
            overlay: overlay,
            feedback: MacFeedback()
        )

        ModeManager.shared.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshSetup() }.store(in: &cancellables)
        AuthManager.shared.$authMode.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshSetup() }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)
            .sink { [weak self] _ in self?.refreshSetup() }.store(in: &cancellables)

        // Forward engine state to AppState for views
        DictationStats.shared.updates.receive(on: DispatchQueue.main).assign(to: &$stats)
        DictationStats.shared.refresh()
        engine.$state.assign(to: &$state)
        engine.$audioLevel.assign(to: &$audioLevel)
        engine.$recordingDuration.assign(to: &$recordingDuration)
        engine.$lastResult.assign(to: &$lastResult)
        engine.$lastRawTranscript.assign(to: &$lastRawTranscript)

        // Wire overlay to AppState reference
        overlay.appState = self
        engine.onInputWarning = { ToastPresenter.show($0, aboveOverlay: true) }

        // BUG-017: any polish/translate failure that fell back to the raw
        // transcript must be visibly surfaced, not just noted in the menu-bar
        // dropdown text (which the user has to open to ever see). Reuses the
        // toast facility introduced for F-053's vocabulary-learned
        // notification (`CorrectionMonitor`/`ToastPresenter`) so the warning
        // shows near paste time without stealing focus. `engine.$state`
        // already carries `.error` for this case (menu-bar behavior is
        // unchanged) — `polishWarning` is a narrower signal so this toast
        // fires only for the polish/translate-fallback case, not every hard
        // failure (STT/API errors etc.), which already has its own
        // "nothing was pasted yet" context and doesn't need a toast.
        engine.$polishWarning
            .compactMap { $0 }
            .sink { message in
                ToastPresenter.show("⚠️ \(message)")
            }
            .store(in: &cancellables)

        engine.onWaitChange = { [weak self] wait in self?.updateWait(wait) }
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.engine.discardAudio() }.store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] _ in self?.engine.yieldEscape() }.store(in: &cancellables)

        // Wire history save callback
        engine.onSessionRecord = { [weak self] record in
            guard let self else { return }
            let context = self.modelContainer.mainContext
            if self.wait?.phase == .cancelled { record.cancelledOnMac = true }
            if record.modelContext == nil { context.insert(record) }
            do {
                try context.save()
            } catch {
                Log.history.error("Failed to save DictationRecord: \(error.localizedDescription, privacy: .public)")
            }
        }

        // Wire ESC monitor for cancel on recording start/stop
        engine.$state.sink { [weak self] newState in
            guard let self = self else { return }
            if newState == .recording {
                self.installEscMonitors()
            } else {
                self.removeEscMonitors()
            }
        }.store(in: &cancellables)

        setupHotkey()
        AppStateHolder.shared = self
    }

    private func setupHotkey() {
        // Carbon dispatches on the main event target. Resolve this press now,
        // before any queued result can change the active recording.
        hotkeyManager.onToggle = { [weak self] in
            guard let self, self.engine.acceptRecordingShortcut() else { return }
            self.toggleRecording()
        }
        // F-018: Push to Talk — release stops recording
        hotkeyManager.onPushToTalkRelease = { [weak self] translate in
            guard let self, self.isRecording, !translate || self.engine.isInTranslateSession else { return }
            self.stopRecording()
        }
        // F-018: Mode switching via ⌃1-⌃9
        // F-081: this is a manual Mode switch — note it so a per-app mapping
        // doesn't immediately overwrite the user's explicit pick on the next
        // recording (see PerAppModeManager.noteManualModeSwitch).
        hotkeyManager.onModeSwitch = { [weak self] index in
            Task { @MainActor in
                self?.engine.switchToMode(at: index)
                PerAppModeManager.shared.noteManualModeSwitch()
            }
        }
        // A translation press must never interrupt ordinary dictation.
        hotkeyManager.onTranslateToggle = { [weak self] in
            guard let self, self.engine.acceptRecordingShortcut() else { return }
            if self.isRecording {
                if self.engine.isInTranslateSession { self.stopRecording() }
            } else {
                self.translate()
            }
        }
        hotkeyManager.register()
    }

    func toggleRecording() {
        // F-081: only resolve/apply a per-app mapping right before an actual
        // "start" — mirrors DictationEngine.toggleRecording()'s own switch so
        // we don't waste a mapping resolution (or worse, stomp a mid-flight
        // sessionModeOverride) on what's really a "stop" tap.
        switch engine.state {
        case .idle, .error:
            applyPerAppModeOverrideIfNeeded()
        case .processing:
            if let wait { engine.act(.original, id: wait.id) }
            return
        case .recording: break
        }
        engine.toggleRecording()
    }
    func startRecording() { engine.startRecording() }
    func stopRecording() { engine.stopRecording() }
    func cancelRecording() { engine.cancelRecording() }

    /// F-081: Normal hotkey path only — resolve whether the frontmost app
    /// has a per-app Mode mapping and, if so, apply it as this session's
    /// oneshot override via the same seam F-063 uses for translate. Reads
    /// `NSWorkspace.frontmostApplication` synchronously here (not inside
    /// `DictationEngine`, which is cross-platform Kit code and can't import
    /// AppKit) — at this point in the call stack nothing has run yet that
    /// could steal focus, so it's equivalent to reading it at the top of
    /// `engine.startRecording()` alongside `PromptContext.capture()`.
    private func applyPerAppModeOverrideIfNeeded() {
        guard let modeId = PerAppModeManager.shared.resolveSessionOverride(isTranslateSession: false),
              let mode = ModeManager.shared.modes.first(where: { $0.id == modeId }) else { return }
        applySessionMode(mode)
    }

    // Snapshot the display title alongside the engine's unmodified session mode.
    private(set) var sessionModeTitle: String?

    func applySessionMode(_ mode: Mode) {
        guard engine.state != .recording, engine.state != .processing else { return }
        sessionModeTitle = mode.macTitle
        engine.setSessionModeOverride(mode)
    }

    private func updateWait(_ next: DictationWait?) {
        let previous = wait
        wait = next
        if previous?.busy != next?.busy || previous?.ownsEscape != next?.ownsEscape {
            updateCancelKeys(next)
        }
        if let next, previous?.phase != next.phase, next.phase != .retained {
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: next.title, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        let overlay = MacOverlayController.shared
        overlay.waitSize = next?.phase == .retained ? nil : next?.panelSize
        if next != nil { overlay.showProcessing() }
    }

    private func updateCancelKeys(_ next: DictationWait?) {
        waitMonitors.forEach(NSEvent.removeMonitor)
        waitMonitors.removeAll()
        guard let next, next.busy else {
            _ = hotkeyManager.setCancellation(escape: false, handler: nil)
            return
        }
        let bound = hotkeyManager.setCancellation(escape: next.ownsEscape && AXIsProcessTrusted()) { [weak self] in
            guard let self, let wait = self.wait else { return }
            self.engine.act(.cancel, id: wait.id)
        }
        let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let observe: (NSEvent) -> Void = { [weak self] event in
            guard let self, let wait = self.wait, wait.busy else { return }
            if event.type != .keyDown || event.keyCode != 53 {
                if event.type != .keyDown || event.keyCode == 48 { self.output.navigated = true }
                self.engine.yieldEscape()
            } else if !self.hotkeyManager.chordRegistered,
                      event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.control, .shift] {
                self.engine.act(.cancel, id: wait.id)
            }
        }
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: observe)
        if let global { waitMonitors.append(global) }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            if !(event.window is NonActivatingPanel) { observe(event) }
            return event
        }
        if let local { waitMonitors.append(local) }
        if next.ownsEscape && (!bound || global == nil || local == nil) {
            // Avoid re-entering the engine's property observer during registration.
            Task { @MainActor [weak self] in
                if self?.wait?.id == next.id { self?.engine.yieldEscape() }
            }
        }
    }

    // MARK: - ESC monitors

    private func installEscMonitors() {
        let escHandler: (NSEvent) -> Void = { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor in
                    self?.cancelRecording()
                }
            }
        }
        escGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: escHandler)
        escLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor in
                    self?.cancelRecording()
                }
                return nil
            }
            return event
        }
    }

    private func removeEscMonitors() {
        if let m = escGlobalMonitor { NSEvent.removeMonitor(m); escGlobalMonitor = nil }
        if let m = escLocalMonitor { NSEvent.removeMonitor(m); escLocalMonitor = nil }
    }
}

struct MacSetup {
    var mic = MacPermissionProvider().hasMicrophoneAccess()
    var access = MacPermissionProvider().hasAccessibilityAccess()
    var issue: String?
    var translationIssue: String?
    var refreshProvider: APIProvider?
    var ready: Bool { mic && issue == nil }
    var translationReady: Bool { mic && translationIssue == nil }

    @MainActor init(config: SplitAPIConfiguration = APIConfig.current,
                    hasKey: (APIEndpointConfiguration) -> Bool = { $0.key != nil }) {
        func problem(_ mode: ModeConfig) -> String? {
            guard config.stt.provider.hasSTTSupport else {
                return interfaceText("当前服务不支持语音识别", "This provider doesn’t support transcription.")
            }
            let endpoints = mode.polishEnabled ? [config.stt, config.polish] : [config.stt]
            let providers = endpoints.filter { $0.requiresAPIKey && !hasKey($0) }.map(\.provider)
            if let first = providers.first, let explanation = KeyRefresh.current.message(for: first) {
                if refreshProvider == nil, !KeyRefresh.current.usesLogin(first) { refreshProvider = first }
                return explanation
            }
            let names = providers.map(\.settingsName)
            guard !names.isEmpty else { return nil }
            let missing = names.first == names.last ? names[0] : names.joined(separator: interfaceText("、", ", "))
            return interfaceText("还没填 \(missing) 的密钥，现在说话不会出字", "Missing API key for \(missing). Dictation won’t work.")
        }
        issue = problem(ModeManager.currentModeConfig)
        if let mode = ModeManager.shared.modes.first(where: \.isTranslation) {
            translationIssue = problem(ModeConfig(from: mode))
        } else { translationIssue = interfaceText("没有翻译场景", "No translation scene") }
    }
}

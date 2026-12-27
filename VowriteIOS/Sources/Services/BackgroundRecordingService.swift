// swiftlint:disable file_length
import AVFoundation
import SwiftUI
import VowriteKit

// MARK: - BGServiceDuration

enum BGServiceDuration: Int, CaseIterable, Identifiable {
    case oneMinute = 60
    case fiveMinutes = 300
    case tenMinutes = 600
    case always = 0

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .oneMinute:   return "1 min"
        case .fiveMinutes: return "5 min"
        case .tenMinutes:  return "10 min"
        case .always:      return "Always"
        }
    }

    var seconds: TimeInterval? {
        self == .always ? nil : TimeInterval(rawValue)
    }

    /// Persisted duration preference, defaulting to 5 minutes when unset.
    /// `UserDefaults.integer(forKey:)` returns 0 for a missing key, which
    /// collides with `.always`'s rawValue (0); an explicit 0 still means Always.
    static func persisted(in defaults: UserDefaults, key: String = "bgServiceDuration") -> BGServiceDuration {
        guard defaults.object(forKey: key) != nil else { return .fiveMinutes }
        return BGServiceDuration(rawValue: defaults.integer(forKey: key)) ?? .fiveMinutes
    }
}

/// Main App background recording service.
/// Listens for commands from keyboard extension via Darwin Notifications,
/// records audio, processes STT + AI polish, and writes results back via IPC.
///
/// Architecture: The keyboard extension is a remote control only — all recording happens here in the main app process.
///
/// Audio strategy — Background Audio Session pattern (industry standard):
/// - AVAudioEngine with persistent input tap (started in foreground, runs in background)
/// - The engine input tap itself provides UIBackgroundModes: audio activity (no silent player needed)
/// - Session activated once in foreground, stays warm for configured duration, then auto-closes
/// - Keyboard auto-jumps to container app for activation when session is not active
/// - Same approach used by Typeless, Willow, iFlytek (讯飞), Baidu Input
///
/// References: AVAudioNode.installTap docs, Picovoice ios-voice-processor, WWDC19-510.
@MainActor
// swiftlint:disable:next type_body_length
final class BackgroundRecordingService: ObservableObject {
    @Published var isActive = false
    @Published var isRecording = false
    @Published var activationError: String?
    @Published var remainingTime: TimeInterval? = nil

    private let ipc = BackgroundRecordingIPC.shared
    private static let mailbox: RecordingMailbox? = {
        let endpoint = RecordingMailbox(role: .service)
        // No recorder or processing task survives a service process restart.
        // publish only transitions an existing recording, never a completed slot.
        if let interrupted = RecordingRequest.latest(in: VowriteStorage.defaults) {
            _ = endpoint?.publish(.cancelled, from: interrupted.source)
        }
        return endpoint
    }()
    private let whisperService = WhisperService()
    private struct Session {
        let request: RecordingRequest
        let polish = SpeculativePolish()
        let context: PromptContext?
        let started = Date()
        var source: RecordingMailbox.Source { request.source }
        var trimmedURL: URL { url.appendingPathExtension("prefix.wav") }
        var url: URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("vowrite_\(source.id.uuidString).wav")
        }
    }
    private var active: Session?
    private var processing: Task<Void, Never>?
    private var accountTimer: Timer?
    private let ledger = RecordingLedger()

    // MARK: - Audio Engine (replaces AVAudioRecorder)
    // AVAudioEngine with input tap keeps microphone active continuously.
    // iOS allows this in background because the engine was started in foreground.
    // "Recording" = opening a file and writing tap data (not starting new input).
    private var audioEngine: AVAudioEngine?
    private nonisolated(unsafe) var audioFile: AVAudioFile?     // guarded by fileLock
    private var routeObserver: NSObjectProtocol?
    private var inputFormat: AVAudioFormat?
    private nonisolated(unsafe) var lastRMSLevel: Float = 0
    private nonisolated(unsafe) var boundary = RecordingBoundary()
    private let fileLock = NSLock()         // protects audioFile across audio render + main threads

    private var recordingTimer: Timer?
    private var levelTimer: Timer?
    private var heartbeatTimer: Timer?
    private var interruptionObserver: NSObjectProtocol?
    private var interruptionGeneration = UUID()

    // MARK: - Auto-deactivation timer
    private var countdownTimer: Timer?
    private var activatedAt: Date?
    private var activeDuration: BGServiceDuration = .always
    private var pendingAutoDeactivation: UUID?

    init() { account() }

    // MARK: - Activate / Deactivate

    func activate(duration: BGServiceDuration = .always) {
        // If already active, just update the timer (e.g. user changed duration picker)
        if isActive {
            activeDuration = duration
            setupAutoDeactivation(duration: duration)
            #if DEBUG
            print("[Vowrite BG] activate() called while active, updated duration to \(duration.label)")
            #endif
            return
        }
        activationError = nil

        #if DEBUG
        print("[Vowrite BG] activate() starting...")
        #endif

        #if os(iOS)
        // 1. Check microphone permission
        let micPermission = AVAudioApplication.shared.recordPermission
        #if DEBUG
        print("[Vowrite BG] Mic permission: \(micPermission == .granted ? "granted" : micPermission == .denied ? "denied" : "undetermined")")
        #endif

        if micPermission == .denied {
            activationError = "Microphone access denied. Go to Settings → Vowrite → Microphone to enable."
            return
        }

        if micPermission == .undetermined {
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                Task { @MainActor in
                    if granted {
                        self?.activate(duration: duration)
                    } else {
                        self?.activationError = "Microphone access denied."
                    }
                }
            }
            return
        }

        // 2. Configure audio session (.playAndRecord + .mixWithOthers)
        //    This session supports simultaneous silent playback + engine recording.
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
            )
            try session.setActive(true)
            #if DEBUG
            print("[Vowrite BG] Audio session configured: .playAndRecord + mixWithOthers, active=true")
            print("[Vowrite BG] Input available: \(session.isInputAvailable), routes: \(session.currentRoute.inputs.map(\.portName))")
            #endif
        } catch {
            activationError = "Audio session failed: \(error.localizedDescription)"
            #if DEBUG
            print("[Vowrite BG] Audio session setup FAILED: \(error)")
            #endif
            return
        }

        // 3. Start AVAudioEngine with continuous input tap.
        //    This keeps the microphone input active even when the app is in background.
        //    When recording is needed, we just open a file and the tap writes to it.
        //    Ref: https://developer.apple.com/documentation/avfaudio/avaudionode/1387122-installtap
        do {
            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)

            inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, when in
                guard let self else { return }

                let arrival = DispatchTime.now().uptimeNanoseconds
                self.fileLock.lock()
                defer { self.fileLock.unlock() }
                guard let file = self.audioFile, arrival >= self.boundary.attached else { return }
                let written = self.boundary.writtenFrames
                self.boundary.append(buffer, when: when, arrival: arrival, to: file)
                guard self.boundary.writtenFrames != written else { return }
                self.lastRMSLevel = self.calculateRMS(buffer: buffer)
            }

            try engine.start()
            self.audioEngine = engine
            self.inputFormat = format
            #if DEBUG
            print("[Vowrite BG] AVAudioEngine started, input: \(format.sampleRate)Hz \(format.channelCount)ch")
            #endif
        } catch {
            activationError = "Audio engine failed: \(error.localizedDescription)"
            #if DEBUG
            print("[Vowrite BG] AVAudioEngine start FAILED: \(error)")
            #endif
            return
        }

        // 4. Observe audio interruptions (phone calls, etc.)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.handleInterruption(notification)
            }
        }
        #endif

        account()
        ipc.serviceActive = true
        ipc.serviceHeartbeat = Date()

        // Start heartbeat timer (2s interval, keyboard checks within 5s window)
        let heartbeat = Timer(timeInterval: 2.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.heartbeatTimer === timer else { return }
                self.ipc.serviceHeartbeat = Date()
                self.reconcile(nil)
            }
        }

        heartbeatTimer = heartbeat
        RunLoop.main.add(heartbeat, forMode: .common)

        // Listen for keyboard commands via Darwin Notifications
        ipc.observeCommands { [weak self] command in
            Task { @MainActor in
                #if DEBUG
                print("[Vowrite BG] Received command from keyboard: \(command)")
                #endif
                self?.reconcile(command)
            }
        }

        isActive = true
        activeDuration = duration
        setupAutoDeactivation(duration: duration)
        #if DEBUG
        print("[Vowrite BG] Background recording service ACTIVATED successfully (duration: \(duration.label))")
        #endif
    }

    func deactivate() {
        guard isActive else { return }

        interruptionGeneration = UUID()
        pendingAutoDeactivation = nil
        if let active { finish(active, .cancelled) }
        account()

        // Clean up auto-deactivation timers
        countdownTimer?.invalidate()
        countdownTimer = nil
        remainingTime = nil
        activatedAt = nil

        heartbeatTimer?.invalidate()
        heartbeatTimer = nil

        // Stop audio engine and remove input tap
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        inputFormat = nil

        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
            interruptionObserver = nil
        }

        ipc.stopObserving()
        ipc.serviceActive = false

        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif

        isActive = false
        #if DEBUG
        print("[Vowrite BG] Background recording service deactivated")
        #endif
    }

    // MARK: - Auto-Deactivation Timer

    private func setupAutoDeactivation(duration: BGServiceDuration) {
        countdownTimer?.invalidate()
        countdownTimer = nil
        pendingAutoDeactivation = nil

        if let seconds = duration.seconds {
            // Check if resuming from a persisted activation timestamp
            let persistedAt = VowriteStorage.defaults.double(forKey: "bgServiceActivatedAt")
            if persistedAt > 0 {
                let elapsed = Date().timeIntervalSince(Date(timeIntervalSince1970: persistedAt))
                let remaining = seconds - elapsed
                if remaining <= 0 {
                    // Timer already expired (e.g. app was killed)
                    autoDeactivate()
                    return
                }
                activatedAt = Date(timeIntervalSince1970: persistedAt)
            } else {
                activatedAt = Date()
                VowriteStorage.defaults.set(Date().timeIntervalSince1970, forKey: "bgServiceActivatedAt")
            }
            startCountdown(totalSeconds: seconds)
        } else {
            // "Always" mode — no timer
            activatedAt = nil
            remainingTime = nil
            VowriteStorage.defaults.removeObject(forKey: "bgServiceActivatedAt")
        }
    }

    private func startCountdown(totalSeconds: TimeInterval) {
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.countdownTimer === timer, let activated = self.activatedAt else { return }
                let elapsed = Date().timeIntervalSince(activated)
                let remaining = totalSeconds - elapsed
                if remaining <= 0 {
                    self.autoDeactivate()
                } else {
                    self.remainingTime = remaining
                }
            }
        }
        // Set initial remaining time
        if let activated = activatedAt {
            remainingTime = totalSeconds - Date().timeIntervalSince(activated)
        } else {
            remainingTime = totalSeconds
        }
    }

    private func autoDeactivate() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        remainingTime = 0

        if let active {
            pendingAutoDeactivation = active.source.id
            // Reconcile an expired lease or a stop that is already in transit.
            reconcile(nil)
        } else {
            resolveAutoDeactivation()
        }
    }

    /// Only the automatic timer enters here. Explicit deactivation still
    /// cancels immediately, regardless of any outstanding keyboard request.
    @discardableResult
    private func resolveAutoDeactivation() -> RecordingRequest? {
        if let request = ledger.graceRequest(in: VowriteStorage.defaults) {
            pendingAutoDeactivation = request.source.id
            return request
        }
        deactivate()
        VowriteStorage.defaults.set(false, forKey: "bgServiceEnabled")
        VowriteStorage.defaults.removeObject(forKey: "bgServiceActivatedAt")
        #if DEBUG
        print("[Vowrite BG] Auto-deactivated (timer expired)")
        #endif
        return nil
    }

    // MARK: - Audio Interruption Handling

    private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        guard isActive, let engine = audioEngine else { return }
        interruptionGeneration = UUID()
        switch type {
        case .began:
            #if DEBUG
            print("[Vowrite BG] Audio interruption began")
            #endif
            if let active { reconcileSession(active, interrupted: true) }
            audioEngine?.pause()

        case .ended:
            #if DEBUG
            print("[Vowrite BG] Audio interruption ended")
            #endif
            let options = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: options)
                .contains(.shouldResume)

            if shouldResume {
                do {
                    try AVAudioSession.sharedInstance().setActive(true)
                    try engine.start()
                    guard engine.isRunning else { throw CancellationError() }
                    #if DEBUG
                    print("[Vowrite BG] Session + engine reactivated after interruption")
                    #endif
                } catch {
                    #if DEBUG
                    print("[Vowrite BG] Reactivation failed, retrying in 0.5s: \(error)")
                    #endif
                    let recovery = EngineRecovery(generation: interruptionGeneration, engine: ObjectIdentifier(engine))
                    Task { @MainActor [weak engine] in
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        guard let engine, recovery.canRetry(generation: self.interruptionGeneration,
                                                            engine: self.audioEngine, active: self.isActive) else { return }
                        do {
                            try AVAudioSession.sharedInstance().setActive(true)
                            try engine.start()
                        } catch { return }
                    }
                }
            } else {
                #if DEBUG
                print("[Vowrite BG] shouldResume=false, not reactivating")
                #endif
            }

        @unknown default:
            break
        }
    }

    // MARK: - Recording ownership

    private var latest: RecordingRequest? { RecordingRequest.live(in: VowriteStorage.defaults) }

    private func owns(_ session: Session) -> Bool {
        isActive && active?.source == session.source && latest?.source == session.source && !Task.isCancelled
    }

    private func reconcileSession(_ session: Session, interrupted: Bool = false) {
        session.request.reconcile(
            in: VowriteStorage.defaults, recording: isRecording, interrupted: interrupted,
            stop: { stopRecording(session, at: $0) },
            finish: { finish(session, $0) }
        )
    }

    private func reconcile(_ command: RecordingCommand?) {
        guard isActive else { return }
        defer { if command != nil { account() } }
        if let active { reconcileSession(active) }
        guard isActive, active == nil else { return }

        // Cleanup may have passed the grace period to a different request.
        // Never decide whether to stop or start from a pre-cleanup snapshot.
        guard pendingAutoDeactivation != nil || command == .start else { return }
        let request = pendingAutoDeactivation == nil ? latest : resolveAutoDeactivation()
        if command == .start, let request { startRecording(request) }
    }

    private func usable(_ endpoint: APIEndpointConfiguration, model: String?) -> Bool {
        guard let url = URL(string: endpoint.resolvedBaseURL), url.host != nil,
              (endpoint.provider == .iflytek ? ["wss"] : ["https", "http"]).contains(url.scheme ?? ""),
              !(model ?? endpoint.resolvedModel).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return !endpoint.requiresAPIKey || endpoint.hasKey
    }

    private func canPolish(_ request: RecordingRequest) -> Bool {
        let endpoint = APIConfig.polish
        return request.useAI && APIProvider.availablePolishCases.contains(endpoint.provider) &&
            usable(endpoint, model: request.mode.polishModel)
    }

    private func configured(_ request: RecordingRequest, warmUp: () -> Void = {}) -> Bool {
        let stt = APIConfig.stt
        return request.ready(
            stt: APIProvider.availableSTTCases.contains(stt.provider) && usable(stt, model: request.mode.sttModel),
            polish: canPolish(request), warmUp: warmUp
        )
    }

    private func startRecording(_ request: RecordingRequest) {
        guard latest?.source == request.source, Self.mailbox?.begin(request.source) == true else { return }
        let session = Session(request: request, context: request.mode.isTranslation ? nil : PromptContext.capture())
        active = session
        guard request.control(current: latest, recording: true) == .wait else { finish(session, .cancelled); return }
        guard let format = inputFormat, audioEngine?.isRunning == true else {
            finish(session, .failure("Audio engine not initialized"))
            return
        }
        guard configured(request, warmUp: {
            if request.canAttach(current: latest, running: audioEngine?.isRunning == true) { session.polish.warmUpConnection() }
        }) else { finish(session, .missingConfiguration); return }

        do {
            let file = try AVAudioFile(forWriting: session.url, settings: format.settings)
            #if os(iOS)
            let route = RecordingBoundary.Route {
                let session = AVAudioSession.sharedInstance()
                return (session.currentRoute.inputs.first?.uid, session.sampleRate)
            }
            routeObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
            ) { [weak self, weak file] note in
                guard let self else { return }
                let old = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
                guard route.notice(previous: old?.inputs.first?.uid) else { return }
                self.fileLock.withLock {
                    guard let file, self.audioFile === file else { return }
                    self.boundary.invalidate()
                }
            }
            #endif
            guard request.canAttach(current: latest, running: audioEngine?.isRunning == true) else {
                closeRecording()
                finish(session, .cancelled)
                return
            }
            fileLock.lock()
            lastRMSLevel = 0
            audioFile = file
            boundary.reset(at: DispatchTime.now().uptimeNanoseconds)
            #if os(iOS)
            boundary.route = route
            #endif
            fileLock.unlock()
        } catch {
            finish(session, .failure("Unknown error"))
            return
        }

        isRecording = true
        ipc.recordingDuration = 0
        ipc.audioLevel = 0
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRecording, self.active?.source == session.source else { return }
                self.reconcile(nil)
                guard self.isRecording, self.active?.source == session.source else { return }
                self.ipc.recordingDuration = Date().timeIntervalSince(session.started)
            }
        }
        recordingTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        levelTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording, self.active?.source == session.source else { return }
                self.ipc.audioLevel = self.fileLock.withLock { self.lastRMSLevel }
            }
        }
    }

    private func closeRecording() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        levelTimer?.invalidate()
        levelTimer = nil
        fileLock.withLock { audioFile = nil }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        routeObserver = nil
        isRecording = false
    }

    private func stopRecording(_ session: Session, at stop: UInt64) {
        guard processing == nil else { return }
        let initial = fileLock.withLock { boundary.seal(before: stop, now: DispatchTime.now().uptimeNanoseconds) }
        guard initial != .cancelled else { finish(session, .cancelled); return }
        let request = session.request
        let mode = ModeConfig(from: request.mode)
        processing = Task {
            // Cancellation can race execute on its executor. Only this task
            // releases its prepared prompt, after the last await has returned.
            defer { session.polish.reset() }
            var seal = initial
            while seal == .waiting {
                let elapsed = DispatchTime.now().uptimeNanoseconds - stop
                if elapsed < RecordingBoundary.tailWait {
                    try? await Task.sleep(nanoseconds: min(RecordingBoundary.tailWait - elapsed, 5_000_000))
                }
                guard !Task.isCancelled, active?.source == session.source else { return }
                seal = fileLock.withLock { boundary.seal(before: stop, now: DispatchTime.now().uptimeNanoseconds) }
            }
            guard owns(session) else { finish(session, .cancelled); return }
            closeRecording()
            request.confirmClosed(in: VowriteStorage.defaults)
            guard case .ready(let range) = seal else { finish(session, .failure("Unknown error")); return }
            let trimmed = session.trimmedURL
            defer { try? FileManager.default.removeItem(at: trimmed) }
            let duration: TimeInterval
            let voiced: TimeInterval?
            do {
                let audio = try await RecordingBoundary.audio(
                    from: session.url, written: boundary.writtenFrames, keeping: range, trimmed: trimmed
                )
                guard owns(session), audio.peak >= 0.01 else { finish(session, .cancelled); return }
                duration = audio.duration
                voiced = audio.voiced
                try? FileManager.default.removeItem(at: session.url)
            } catch {
                finish(session, .failure("Unknown error"))
                return
            }
            let (outcome, raw) = await request.process(
                voicedDuration: voiced,
                owns: { self.owns(session) },
                configured: { self.configured(request) },
                canPolish: { self.canPolish(request) },
                transcribe: {
                    guard self.owns(session) else { throw CancellationError() }
                    if self.canPolish(request) {
                        session.polish.prepare(modeConfig: mode, promptContext: session.context)
                    }
                    guard self.configured(request), self.owns(session) else { throw CancellationError() }
                    return try await self.whisperService.transcribe(
                        audioURL: trimmed, language: mode.language, prompt: VocabularyManager.whisperPrompt, model: mode.sttModel
                    )
                },
                polish: { text in
                    guard self.owns(session) else { throw CancellationError() }
                    return try await session.polish.execute(transcript: text, modeConfig: mode, promptContext: session.context)
                }
            )
            finish(session, outcome, raw: raw, duration: duration)
        }
    }

    private func finish(_ session: Session, _ outcome: RecordingMailbox.Outcome, raw: String = "", duration: TimeInterval = 0) {
        guard active?.source == session.source else { return }
        if isRecording { closeRecording() }
        let terminal = owns(session) ? outcome : .cancelled
        if let mailbox = Self.mailbox {
            let published = ledger.publish(terminal, from: session.source, mailbox: mailbox, raw: raw, duration: duration)
            if case .done? = published { account() }
        }

        guard active?.source == session.source else { return }
        processing?.cancel()
        processing = nil
        try? FileManager.default.removeItem(at: session.url)
        try? FileManager.default.removeItem(at: session.trimmedURL)
        active = nil
        if pendingAutoDeactivation == session.source.id {
            resolveAutoDeactivation()
        }
    }

    func account() {
        guard let mailbox = Self.mailbox else { return }
        ledger.account(mailbox: mailbox) { record in
            PendingRecordStore.save(record)
            let store = VowriteStorage.defaults
            let text = record.polishedText
            let words = text.split(separator: " ").count + text.split(separator: "\u{3000}").count
            store.set(store.double(forKey: "totalDictationTime") + record.duration, forKey: "totalDictationTime")
            store.set(store.integer(forKey: "totalWords") + words, forKey: "totalWords")
            store.set(store.integer(forKey: "totalDictations") + 1, forKey: "totalDictations")
        }
        accountTimer?.invalidate()
        accountTimer = nil
        guard !ledger.isEmpty else { return }
        // Also runs after auto-deactivation if the app remains awake. No idle scans.
        accountTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.account() }
        }
    }

    // MARK: - Audio Level (RMS from engine tap buffer)

    /// Calculate RMS level from audio buffer for waveform display.
    /// Called on the audio render thread from the input tap callback.
    /// Ref: https://github.com/Picovoice/ios-voice-processor
    private nonisolated func calculateRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }

        var sum: Float = 0
        let data = channelData[0] // channel 0
        for i in 0..<frameLength {
            let sample = data[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameLength))
        // Amplify for UI visibility (speech RMS is typically 0.01-0.1)
        return min(rms * 5.0, 1.0)
    }
}

#if os(iOS)
import AVFoundation
import Combine
import UIKit
import VowriteKit

/// Owns standby expiry, keyboard requests and delivery. PiPRecordingSession owns the hardware.
@MainActor final class PiPRecordingService: ObservableObject {
    let generated = PassthroughSubject<(RecordingMailbox.Intent, String), Never>()
    var verbatimExercise = false
    @Published var isActive = false
    @Published var isRecording = false
    @Published var activationError: String?
    @Published var remainingTime: TimeInterval?

    let session = PiPRecordingSession()
    private var core: PiPRecordingCore { session.core }
    private let ipc = BackgroundRecordingIPC.shared
    private let store = VowriteStorage.defaults
    private let mailbox = RecordingMailbox(role: .service)
    private let ledger = RecordingLedger()
    private struct Job {
        let request: RecordingRequest
        let polish = SpeculativePolish()
    }
    private var active: Job?
    private var retry: RecordingRetry?
    private var processing: Task<Void, Never>?
    private var heartbeat: Timer?
    private var countdown: Timer?
    private var deadline: Date?
    private var ticker: Timer?
    private var accountTimer: Timer?
    private var hold = UIBackgroundTaskIdentifier.invalid

    init() {
        // Nothing survives a restart of this process, neither a recording nor its file.
        ipc.activeSessionId = nil
        if let old = RecordingRequest.latest(in: store) {
            _ = mailbox?.publish(old.retryOf == nil ? .cancelled : .failure(RecordingRetry.gone), from: old.source)
        }
        DirectAudio.sweep(FileManager.default.temporaryDirectory)
        account()
        publishMicrophoneAccess()
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.publishMicrophoneAccess()
                self?.session.observeFold()
            }
        }
        session.onEvent = { [weak self] in self?.handle($0) }
    }

    private func publishMicrophoneAccess() {
        MicrophoneAccess.publish(AVAudioApplication.shared.recordPermission, to: store)
    }

    // MARK: - Standby

    func activate(duration: BGServiceDuration = .always) {
        if isActive { return scheduleExpiry(duration) }
        activationError = nil
        switch AVAudioApplication.shared.recordPermission {
        case .granted: break
        case .undetermined:
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                Task { @MainActor in
                    self?.publishMicrophoneAccess()
                    if granted { self?.activate(duration: duration) } else { self?.activationError = "Microphone access denied." }
                }
            }
            return
        default:
            activationError = "Microphone access denied. Go to Settings → Vowrite → Microphone to enable."
            return
        }
        do { try session.start() } catch {
            RecordingDiagnostic.record(.standbyFailed)
            activationError = "Audio session failed: \(error.localizedDescription)"
            return
        }
        isActive = true
        scheduleExpiry(duration)
        guard isActive else { return }
        account()
        ipc.observeCommands { [weak self] command in Task { @MainActor in self?.reconcile(command) } }
        heartbeat = repeating(2) { service in
            service.session.beat()
            service.reconcile(nil)
            service.publishReadiness()
        }
        publishReadiness()
    }

    func deactivate() {
        guard isActive else { return }
        countdown?.invalidate()
        deadline = nil
        remainingTime = nil
        if let active {
            RecordingDiagnostic.record(.cancelled, active.request.source.id)
            finish(active, .cancelled)
        }
        discardRetry()
        account()
        heartbeat?.invalidate()
        ipc.stopObserving()
        isActive = false
        ipc.serviceActive = false
        session.stop()
    }

    private func scheduleExpiry(_ duration: BGServiceDuration) {
        countdown?.invalidate()
        deadline = duration.deadline(in: store)
        countdown = deadline == nil ? nil : repeating(1) { $0.updateExpiry() }
        updateExpiry()
    }

    /// Honor an in-flight start, active work and any retry still owned by the keyboard.
    private func updateExpiry() {
        guard let deadline else { remainingTime = nil; return }
        let remaining = max(0, deadline.timeIntervalSinceNow)
        remainingTime = remaining
        guard remaining == 0, active == nil, ledger.graceRequest(in: store, retry: retry) == nil else { return }
        RecordingDiagnostic.record(.expired)
        store.set(false, forKey: "bgServiceEnabled")
        store.removeObject(forKey: "bgServiceActivatedAt")
        deactivate()
    }

    private func publishReadiness() {
        guard isActive else { return }
        ipc.serviceActive = core.ready(busy: active != nil)
        ipc.serviceHeartbeat = Date()
    }

    private func handle(_ event: PiPRecordingSession.Event) {
        switch event {
        case .changed: updateExpiry()
        case .interrupted:
            if let active, isRecording {
                RecordingDiagnostic.record(.interrupted, active.request.source.id)
                stop(active, at: nil)
            }
        case .terminating: return deactivate()
        }
        publishReadiness()
    }

    private func repeating(_ interval: TimeInterval, _ work: @escaping @MainActor (PiPRecordingService) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated { if let self, timer.isValid { work(self) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    // MARK: - Recording

    private var latest: RecordingRequest? { RecordingRequest.live(in: store) }

    private func owns(_ job: Job) -> Bool {
        isActive && isCurrent(job) && latest?.source == job.request.source && !Task.isCancelled
    }

    private func isCurrent(_ job: Job) -> Bool { active?.request.source == job.request.source }

    private func reconcile(_ command: RecordingCommand?) {
        if let command {
            let kind: RecordingDiagnostic.Kind = switch command {
            case .start: .receivedStart
            case .stop: .receivedStop
            case .cancel: .receivedCancel
            }
            RecordingDiagnostic.record(kind, command == .start ? latest?.source.id : active?.request.source.id)
        }
        guard isActive else { return }
        if let active {
            active.request.reconcile(in: store, recording: isRecording, stop: { stop(active, at: $0) }, finish: { outcome in
                let lost = RecordingRequest.latest(in: store)?.source == active.request.source
                RecordingDiagnostic.record(lost ? .disconnected : .cancelled, active.request.source.id)
                finish(active, outcome)
            })
        }
        if isActive, active == nil {
            let current = latest
            if retry?.keep(for: current) == false { retry = nil }
            if let current, command == .start || current.retryOf != nil { start(current) }
        }
        if command != nil { account() }
    }

    private func start(_ request: RecordingRequest) {
        guard mailbox?.begin(request.source) == true else { return }
        session.log.number = request.source.id.shortNumber
        if request.retryOf != nil {
            guard let retry, retry.resume(request) else {
                session.log.number = nil
                discardRetry()
                _ = mailbox?.publish(.failure(RecordingRetry.gone), from: request.source)
                return
            }
            let job = Job(request: retry.request)
            active = job
            return stop(job, at: nil)
        }
        discardRetry()
        let request = request.forExercise(raw: verbatimExercise && UIApplication.shared.applicationState == .active)
        let job = Job(request: request)
        active = job
        guard request.control(current: latest, recording: true) == .wait else { return finish(job, .cancelled) }
        guard request.isConfigured(warmUp: { job.polish.warmUpConnection() }) else { return finish(job, .missingConfiguration) }
        do { try core.openMic() } catch { return fallback(job) }
        isRecording = true
        ipc.recordingDuration = 0
        ipc.audioLevel = 0
        ticker = repeating(0.1) { service in
            service.reconcile(nil)
            guard service.isCurrent(job), service.processing == nil, !service.session.restarting,
                  let capture = service.core.capture else { return }
            service.ipc.recordingDuration = capture.duration
            service.ipc.audioLevel = capture.level
            // The mailbox acknowledges receipt immediately. Only this ID confirms real input.
            let verdict = service.core.tick { service.ipc.activeSessionId = request.source.id.uuidString }
            switch verdict {
            case .silent:
                RecordingDiagnostic.record(.silence, request.source.id)
                service.fallback(job)
            case .ended:
                RecordingDiagnostic.record(capture.isFull ? .limit : .silence, request.source.id)
                service.stop(job, at: nil)
            case .idle, .preparing, .listening: break
            }
        }
    }

    /// Both startup failures block standby. Publish one request-specific error after releasing input.
    private func fallback(_ job: Job) {
        RecordingDiagnostic.record(.unavailable, job.request.source.id)
        finish(job, .failure("Microphone unavailable"))
    }

    private func closeMic(since stop: UInt64? = nil) -> PiPRecordingCapture? {
        ticker?.invalidate()
        isRecording = false
        let capture = core.closeMic(since: stop)
        ipc.activeSessionId = nil
        return capture
    }

    /// nil means the microphone was lost. What was said until then is still used.
    private func stop(_ job: Job, at requested: UInt64?) {
        guard processing == nil else { return }
        let stamp = job.request.stamp(in: store, at: requested)
        if requested != nil { RecordingDiagnostic.record(.user, job.request.source.id) }
        session.cancelRecovery()
        // Without Picture in Picture the app could be suspended once the microphone is off.
        hold = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(job) else { return }
                self.release()
                if !self.core.gate.canOutlastBackgroundTask {
                    self.finish(job, .failure("Vowrite was stopped in the background"))
                }
            }
        }
        processing = Task {
            guard !Task.isCancelled, isCurrent(job) else { return }
            if job.request.retryOf != nil { return run(job) }
            let stop = requested ?? DispatchTime.now().uptimeNanoseconds
            // The last buffer arrives a little after the tap.
            while requested != nil, core.capture?.covers(stop) == false, DispatchTime.now().uptimeNanoseconds < stop + 300_000_000 {
                try? await Task.sleep(nanoseconds: 10_000_000)
                guard !Task.isCancelled, isCurrent(job) else { return }
            }
            let audio = closeMic(since: stop)?.take(before: stop)
            job.request.confirmClosed(in: store)
            guard let audio else {
                return finish(job, requested == nil ? .failure("Recording interrupted (phone call or other audio)") : .cancelled)
            }
            guard let file = try? audio.write(in: FileManager.default.temporaryDirectory) else {
                return finish(job, .failure("Unknown error"))
            }
            retry = RecordingRetry(job.request, file: file, audio: audio, stamp: stamp)
            run(job)
        }
    }

    private func run(_ job: Job) {
        retry?.run({ input, owns in
            await job.request.transcribeAndPolish(input: input, polish: job.polish, owns: owns)
        }, owns: { [weak self] in self?.owns(job) == true }) { [weak self] in
            self?.finish(job, $0, raw: $1, duration: $2)
        }
    }

    private func discardRetry() {
        retry?.clear()
        retry = nil
    }

    private func finish(_ job: Job, _ outcome: RecordingMailbox.Outcome, raw: String = "", duration: TimeInterval = 0) {
        guard isCurrent(job) else { return }
        _ = closeMic()
        if let mailbox {
            let result = ledger.publish(owns(job) ? outcome : .cancelled, from: job.request.source, mailbox: mailbox, raw: raw, duration: duration, stamp: retry?.stamp)
            if let result { RecordingDiagnostic.result(result, job.request.source.id) }
            if case .error(let code) = result, RecordingRetry.eligible(code) {
                if retry?.keep(for: latest) == false { retry = nil }
            } else { discardRetry() }
            if case let .done(text, _)? = result {
                generated.send((job.request.source.intent, text))
                account()
            }
        }
        guard isCurrent(job) else { return }
        processing?.cancel()
        processing = nil
        active = nil
        session.log.number = nil
        release()
        if deadline != nil { updateExpiry() }
        publishReadiness()
    }

    private func release() {
        guard hold != .invalid else { return }
        UIApplication.shared.endBackgroundTask(hold)
        hold = .invalid
    }

    /// Book history only for insertions acknowledged by the keyboard.
    func account() {
        guard let mailbox else { return }
        ledger.account(mailbox: mailbox) { $0.book() }
        accountTimer?.invalidate()
        accountTimer = ledger.isEmpty ? nil : repeating(10) { $0.account() }
    }
}
#endif

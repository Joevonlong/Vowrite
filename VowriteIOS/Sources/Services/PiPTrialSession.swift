#if os(iOS)
import AVFoundation
import AVKit
import UIKit
import VowriteKit

// Adapted from type4me (iOS/App/Pipeline/PiPKeeper.swift and iOS/App/Audio), MIT License,
// Copyright (c) 2026 Type4Me Contributors. Full text in VowriteKeyboard/THIRD_PARTY_LICENSES.txt.

/// Keeps Picture in Picture available in standby. Only a recording owns an audio engine.
@MainActor final class PiPRecordingSession: NSObject, PiPRecordingMic, AVPictureInPictureControllerDelegate {
    enum Event { case changed, interrupted, terminating }

    let log = PiPRecordingLog()
    private(set) lazy var core = PiPRecordingCore(mic: self, log: log)
    var onEvent: ((Event) -> Void)?
    private var engine: AVAudioEngine?
    private var engineObserver: NSObjectProtocol?
    private var engineRun = UUID()
    private var restarts = 0
    private(set) var restarting = false
    private var pip: AVPictureInPictureController?
    private var anchor: UIView?
    private var possible: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []

    private weak var observedWindow: UIWindow?
    func observeFold() {
        guard #available(iOS 27.1, *),
              let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              observedWindow !== window else { return }
        observedWindow = window
        window.addInteraction(UIHingeInteraction { [weak log] _, update in
            switch update.hinge?.status {
            case .closed: log?.fold = "折叠"
            case .fullyOpen: log?.fold = "展开"
            case .partiallyOpen: log?.fold = "部分展开"
            default: break
            }
        })
    }

    // MARK: - Lifetime

    func start() throws {
        UIDevice.current.isBatteryMonitoringEnabled = true
        try prepareSession()
        core.gate = PiPRecordingGate(foreground: UIApplication.shared.applicationState != .background)
        observe(UIApplication.didBecomeActiveNotification) { $0.returned() }
        observe(UIApplication.didEnterBackgroundNotification) { session, _ in
            session.core.gate.foreground = false
            session.core.gate.leftAt = DispatchTime.now().uptimeNanoseconds
            session.onEvent?(.changed)
        }
        observe(UIApplication.willTerminateNotification) { session, _ in session.onEvent?(.terminating) }
        observe(AVAudioSession.interruptionNotification, hop: true) { $0.interruption($1) }
        observe(AVAudioSession.mediaServicesWereResetNotification, hop: true) { session, _ in session.recover() }
        core.standby(true)
        startPiP()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        core.standby(false)
        close()
        pip?.stopPictureInPicture()
        dropPiP()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func beat() {
        core.beat()
        if !restarting { restarts = 0 }
    }

    /// `hop`: audio notices may come from a system queue, which must not wait here while an engine is torn down.
    private func observe(
        _ name: Notification.Name, hop: Bool = false, _ handle: @escaping @MainActor (PiPRecordingSession, Notification) -> Void
    ) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: hop ? nil : .main) { [weak self] note in
            if hop {
                Task { @MainActor in if let self, !self.observers.isEmpty { handle(self, note) } }
            } else {
                MainActor.assumeIsolated { if let self { handle(self, note) } }
            }
        })
    }

    private func observe(_ name: Notification.Name, _ handle: @escaping @MainActor (PiPRecordingSession) -> Void) {
        observe(name) { session, _ in handle(session) }
    }

    private func returned() {
        core.gate.returned()
        if core.gate.blocked { recover() }
        startPiP()
        onEvent?(.changed)
    }

    // MARK: - Audio

    var state: PiPRecordingState {
        let session = AVAudioSession.sharedInstance()
        let ports = [session.currentRoute.inputs, session.currentRoute.outputs]
            .map { $0.map(\.portType.rawValue).joined(separator: "+") }
        let battery = UIDevice.current.batteryLevel
        return PiPRecordingState(
            battery: battery < 0 ? nil : Int((battery * 100).rounded()), route: ports.joined(separator: ">")
        )
    }

    /// The category is set once, in the foreground, and again only if in-app dictation replaced it.
    /// Without HFP, AirPods keep playing in full quality and the phone's own microphone is used.
    private func prepareSession() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord || !session.categoryOptions.contains(.mixWithOthers) {
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        }
        try session.setActive(true)
    }

    func open(into capture: PiPRecordingCapture) throws {
        restarts = 0
        guard AVAudioApplication.shared.recordPermission == .granted else { throw MicError.unavailable }
        try prepareSession()
        try openWhenReady(capture, retries: 2)
    }

    private func openWhenReady(_ capture: PiPRecordingCapture, retries: Int) throws {
        do { try run(capture) }
        catch MicError.invalidFormat {
            guard retries > 0 else { capture.formatFailed = true; return }
            restarting = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, engineRun] in
                guard let self, self.engineRun == engineRun, self.core.capture === capture else { return }
                self.restarting = false
                do { try self.openWhenReady(capture, retries: retries - 1) }
                catch { capture.formatFailed = true }
            }
        }
    }

    func cancelRecovery() {
        engineRun = UUID()
        restarting = false
    }

    func close() {
        cancelRecovery()
        if let engineObserver { NotificationCenter.default.removeObserver(engineObserver) }
        engineObserver = nil
        engine?.stop()
        engine = nil
    }

    private enum MicError: Error { case unavailable, invalidFormat }

    /// Always a new engine: touching `inputNode` once keeps the input on for as long as that engine runs.
    private func run(_ capture: PiPRecordingCapture) throws {
        close()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let format = try? AudioEngine.checkedTapFormat(for: input) else { throw MicError.invalidFormat }
        input.installTap(onBus: 0, bufferSize: 2_048, format: format, block: Self.tap(capture))
        // Posted on the engine's own queue. Freeing the engine before that callback returns can deadlock.
        let recovery = EngineRecovery(generation: engineRun, engine: ObjectIdentifier(engine))
        engineObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in Task { @MainActor in self?.engineChanged(recovery) } }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    private nonisolated static func tap(_ capture: PiPRecordingCapture) -> AVAudioNodeTapBlock {
        { buffer, when in
            guard let data = buffer.floatChannelData else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            let start = when.isHostTimeValid ? UInt64(AVAudioTime.seconds(forHostTime: when.hostTime) * 1_000_000_000) : now
            capture.append(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)),
                           rate: buffer.format.sampleRate, start: start, now: now)
        }
    }

    /// Another route stops the engine. If it cannot restart, `tick` ends the recording and keeps the speech.
    private func engineChanged(_ recovery: EngineRecovery) {
        guard recovery.canRetry(generation: engineRun, engine: engine, active: !core.gate.blocked),
              engine?.isRunning == false else { return }
        restart()
    }

    private func restart() {
        guard core.gate.canRestart(attempts: restarts), let capture = core.capture else { return }
        restarts += 1
        do { try run(capture) } catch {
            // run() closes the old engine. Only retry the generation left by this failed attempt.
            guard core.gate.canRestart(attempts: restarts) else { return }
            restarting = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self, engineRun] in
                guard let self, self.engineRun == engineRun else { return }
                self.restarting = false
                self.restart()
            }
        }
    }

    private func interruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            core.gate.blocked = true
            core.note(.interrupted)
            onEvent?(.interrupted)
        } else {
            recover()
        }
    }

    private func recover() {
        do {
            try prepareSession()
            core.gate.blocked = false
        } catch {
            core.fail()
        }
        onEvent?(.changed)
    }

    // MARK: - Picture in Picture

    /// Only in the foreground: the system refuses a start from the background.
    private func startPiP() {
        guard !observers.isEmpty, core.gate.foreground else { return }
        if let pip {
            if pip.isPictureInPicturePossible, !pip.isPictureInPictureActive { pip.startPictureInPicture() }
            return
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard AVPictureInPictureController.isPictureInPictureSupported(), let window = windows.first else { return }
        let anchor = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 0.1))
        anchor.isUserInteractionEnabled = false
        window.insertSubview(anchor, at: 0)
        let content = AVPictureInPictureVideoCallViewController()
        content.preferredContentSize = anchor.bounds.size
        let next = AVPictureInPictureController(
            contentSource: .init(activeVideoCallSourceView: anchor, contentViewController: content)
        )
        next.canStartPictureInPictureAutomaticallyFromInline = true
        next.delegate = self
        self.anchor = anchor
        pip = next
        possible = next.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, self.pip === observed, self.core.gate.foreground else { return }
                self.startPiP()
            }
        }
    }

    private func dropPiP() {
        possible = nil
        pip = nil
        anchor?.removeFromSuperview()
        anchor = nil
        core.gate.pip = false
        core.gate.leftAt = nil
    }

    /// The delegate promises no thread, so every callback moves to the main actor before it touches anything.
    private nonisolated func onMain(_ sender: AVPictureInPictureController, _ work: @escaping @MainActor (PiPRecordingSession) -> Void) {
        Task { @MainActor in
            guard sender === self.pip else { return }
            work(self)
            self.onEvent?(.changed)
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        onMain(controller) { $0.core.gate.pip = true; $0.core.note(.pipOn) }
    }

    /// Closed by the user or taken by another app. The next return to the foreground starts a new one.
    /// "Expand" can report the stop after that return, so rebuild here too, but only once per return.
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        onMain(controller) { $0.rebuildPiP(after: .pipOff) }
    }

    private func rebuildPiP(after event: RecordingDiagnostic.Kind) {
        dropPiP()
        core.note(event)
        if core.gate.consumeRebuild() { startPiP() }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error
    ) {
        onMain(controller) { $0.rebuildPiP(after: .pipFailed) }
    }
}
#endif

import AVFoundation
import Foundation
import VowriteKit

/// Turns recording inside the keyboard off as a whole. The keyboard then always
/// goes through the containing app, as before. There is no setting on screen.
enum DirectRecordingSwitch {
    static let key = "keyboardDirectRecordingEnabled"

    static func isOn(in store: UserDefaults) -> Bool {
        store.object(forKey: key) == nil || store.bool(forKey: key)
    }
}

/// Speech from the keyboard's own microphone: one 16 kHz mono 16-bit WAV, in memory only.
///
/// Memory limit: 16,000 samples/s x 2 bytes x 300 s = 9.6 MB. The space is reserved
/// once, so appending never copies it, and only written pages count against the
/// keyboard. The containing app has no limit of its own; Qwen rejects longer files.
final class DirectAudio {
    static let sampleRate = 16_000.0
    static let maxDuration: TimeInterval = 300
    static let filePrefix = "vowrite-keyboard-mic-"
    /// `DoubaoSTTAdapter` writes its own copy and cannot delete it if the keyboard is killed.
    private static let doubaoPrefix = "vowrite-doubao-"

    /// Qwen and Doubao send the whole recording as base64 inside one JSON body, so several
    /// copies of it are in memory at once: three minutes for them. Every other adapter sends
    /// the file as it is, and iFlytek encodes one 1,280-byte frame at a time.
    static func maxDuration(for provider: APIProvider) -> TimeInterval {
        let adapter = ProviderRegistry.shared.sttAdapterID(for: provider.providerID)
        return ["qwen", "doubao-speech"].contains(adapter) ? 180 : maxDuration
    }

    private static let headerSize = 44
    private static let format = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true
    )

    private let limit: Int
    private var wav: Data
    private var source: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var meter = VoiceMeter(sampleRate: sampleRate)
    private(set) var peak: Float = 0
    /// Same scale as `BackgroundRecordingService.calculateRMS`.
    private(set) var level: Float = 0

    init(maxDuration: TimeInterval = DirectAudio.maxDuration) {
        limit = Self.headerSize + Int(maxDuration * Self.sampleRate) * 2
        wav = Data(capacity: limit)
        wav.append(Data(count: Self.headerSize))
    }

    var duration: TimeInterval { Double((wav.count - Self.headerSize) / 2) / Self.sampleRate }
    var voicedDuration: TimeInterval? { meter.voicedDuration }
    var isFull: Bool { wav.count >= limit }

    /// `samples` is little-endian 16-bit mono at `rate`. False means it was not usable.
    @discardableResult func append(_ samples: Data, rate: Double) -> Bool {
        guard !isFull, !samples.isEmpty, samples.count.isMultiple(of: 2), (8_000...192_000).contains(rate) else { return false }
        if source?.sampleRate != rate {
            convert(nil) // Another input device: keep the tail of the old one.
            guard let target = Self.format,
                  let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true),
                  let next = AVAudioConverter(from: format, to: target) else { return false }
            source = format
            converter = next
        }
        guard let source, let buffer = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count / 2)),
              let channel = buffer.int16ChannelData else { return false }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBytes { UnsafeMutableRawPointer(channel[0]).copyMemory(from: $0.baseAddress!, byteCount: samples.count) }
        if rate == Self.sampleRate {
            store(UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))
        } else {
            convert(buffer)
        }
        return true
    }

    /// nil drains what the converter still holds, so the last syllable is not cut.
    private func convert(_ input: AVAudioPCMBuffer?) {
        guard let converter, let target = Self.format else { return }
        var pending = input
        while let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 4_096) {
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, status in
                if let buffer = pending {
                    pending = nil
                    status.pointee = .haveData
                    return buffer
                }
                status.pointee = input == nil ? .endOfStream : .noDataNow
                return nil
            }
            guard output.frameLength > 0, let channel = output.int16ChannelData else { return }
            store(UnsafeBufferPointer(start: channel[0], count: Int(output.frameLength)))
            guard status == .haveData else { return }
        }
    }

    private func store(_ samples: UnsafeBufferPointer<Int16>) {
        let kept = UnsafeBufferPointer(rebasing: samples.prefix(max(0, limit - wav.count) / 2))
        guard !kept.isEmpty else { return }
        wav.append(contentsOf: UnsafeRawBufferPointer(kept))
        var energy: Float = 0
        for sample in kept {
            let value = Float(sample) / 32_768
            peak = max(peak, abs(value))
            energy += value * value
            meter.add(value)
        }
        level = min((energy / Float(kept.count)).squareRoot() * 5, 1)
    }

    /// Call once, after the last `append`.
    func finish() {
        convert(nil)
        converter = nil
        var header = Data()
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) } }
        let size = UInt32(wav.count - Self.headerSize)
        header.append(contentsOf: "RIFF".utf8); add(size + 36)
        header.append(contentsOf: "WAVEfmt ".utf8); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(Self.sampleRate)); add(UInt32(Self.sampleRate) * 2); add(UInt16(2)); add(UInt16(16))
        header.append(contentsOf: "data".utf8); add(size)
        wav.replaceSubrange(0..<Self.headerSize, with: header)
    }

    /// Not atomic: an atomic write goes through a second file that `sweep` would not recognise.
    func write(in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(Self.filePrefix + UUID().uuidString + ".wav")
        do {
            #if os(iOS)
            try wav.write(to: url, options: .completeFileProtection)
            #else
            try wav.write(to: url)
            #endif
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Removes recordings left by a keyboard that was killed, and nothing else. An extension has
    /// its own temporary directory, and this file is not part of the containing app.
    static func sweep(_ directory: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix(filePrefix) || name.hasPrefix(doubaoPrefix) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}

/// One private WAV, then only its transcript. Neither is part of the mailbox request.
@MainActor final class RecordingRetry {
    nonisolated static let providerFailure = "Provider failure"
    nonisolated static let gone = "Recording gone"
    static func eligible(_ message: String) -> Bool {
        message == providerFailure || LimitNotice(message) != nil
    }

    // An offline failure can finish between two taps of the same double tap.
    static func acceptsTap(after last: ContinuousClock.Instant?, now: ContinuousClock.Instant = .now) -> Bool {
        guard let last else { return true }
        return last.duration(to: now) >= .milliseconds(500)
    }

    // A replay needs the service, but never its microphone. Standby readiness can be
    // false during a call even though the app is still sending heartbeats.
    static func canAwaitService(heartbeat: Date, acknowledged: Bool, elapsed: TimeInterval, now: Date = Date()) -> Bool {
        (0..<5).contains(now.timeIntervalSince(heartbeat)) && elapsed < (acknowledged ? 300 : 5)
    }

    // Retention limits the next tap. The attempt already accepted has its own timeout.
    static func expired(_ deadline: ContinuousClock.Instant?, running: Bool, now: ContinuousClock.Instant = .now) -> Bool {
        guard let deadline else { return false }
        return !running && now >= deadline
    }

    typealias Work = @MainActor (RecordingRetry, @escaping () -> Bool) async -> (RecordingMailbox.Outcome, String)
    typealias Completion = (RecordingMailbox.Outcome, String, TimeInterval) -> Void
    private(set) var request: RecordingRequest
    private let originalMode: Mode
    private let speechProvider = APIConfig.sttProvider
    private let polishProvider = APIConfig.polishProvider
    let file: URL
    let stamp: RecordingStamp
    let voiced: TimeInterval?
    let duration: TimeInterval
    private(set) var raw: String?
    private var upload: URL?
    private var task: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var deadline: ContinuousClock.Instant?
    private var waiting = false

    init(_ request: RecordingRequest, file: URL, audio: DirectAudio, stamp: RecordingStamp? = nil) {
        self.stamp = stamp ?? RecordingStamp(id: request.source.id)
        self.request = request
        originalMode = request.mode
        self.file = file
        voiced = audio.voicedDuration
        duration = audio.duration
    }

    // Adapters delete their input even on failure. Give each attempt its own disposable path.
    func uploadFile() throws -> URL {
        let url = file.deletingLastPathComponent().appendingPathComponent(DirectAudio.filePrefix + UUID().uuidString + ".wav")
        upload = url
        try FileManager.default.copyItem(at: file, to: url)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
        return url
    }

    private func removeAudio() {
        if let upload { try? FileManager.default.removeItem(at: upload) }
        upload = nil
        try? FileManager.default.removeItem(at: file)
    }

    func recognized(_ text: String) {
        raw = text
        removeAudio()
    }

    func clear() {
        waiting = false
        timer?.cancel()
        task?.cancel()
        task = nil
        raw = nil
        removeAudio()
    }

    deinit {
        task?.cancel()
        timer?.cancel()
        if let upload { try? FileManager.default.removeItem(at: upload) }
        try? FileManager.default.removeItem(at: file)
    }

    func protectsStandby(for source: RecordingMailbox.Source, now: ContinuousClock.Instant = .now) -> Bool {
        waiting && request.source == source && !Self.expired(deadline, running: false, now: now)
    }

    func keep(for live: RecordingRequest?, now: ContinuousClock.Instant = .now) -> Bool {
        guard let live, live.source == request.source || live.retryOf == request.source.id,
              waiting, !Self.expired(deadline, running: false, now: now) else {
            clear()
            return false
        }
        return true
    }

    func resume(_ next: RecordingRequest, now: ContinuousClock.Instant = .now) -> Bool {
        guard waiting, next.retryOf == request.source.id, next.source.intent == request.source.intent,
              next.source.id != request.source.id, !Self.expired(deadline, running: false, now: now),
              raw != nil || FileManager.default.fileExists(atPath: file.path) else { return false }
        timer?.cancel()
        waiting = false
        // Per-mode model IDs belong to the old provider, not to the captured scene.
        var mode = originalMode
        if speechProvider != APIConfig.sttProvider { mode.sttModel = nil }
        if polishProvider != APIConfig.polishProvider { mode.polishModel = nil }
        request = RecordingRequest(source: next.source, mode: mode, useAI: request.useAI, retryOf: request.source.id)
        return true
    }

    // Finish before the keyboard's 300-second delivery limit, even if an adapter stalls.
    func run(_ work: @escaping Work, timeout: Duration = .seconds(295),
             owns: @escaping () -> Bool, completion: @escaping Completion) {
        guard task == nil, !waiting else { return }
        let id = request.source.id
        timer?.cancel()
        let limit = ContinuousClock.now + timeout
        timer = Task { [weak self] in
            try? await Task.sleep(until: limit, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            timer = nil
            task?.cancel()
            if let raw, !request.mode.isTranslation {
                let warning = PolishFailureMessage.iosMessage(isTranslation: false)
                end(.fallback(ReplacementManager.apply(to: raw), warning: warning), raw, completion)
            } else {
                end(.failure(Self.providerFailure), raw ?? "", completion)
            }
        }
        task = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let (outcome, text) = await work(self) { !Task.isCancelled && self.request.source.id == id && owns() }
            guard !Task.isCancelled, request.source.id == id else { return }
            end(outcome, text, completion)
        }
    }

    private func end(_ outcome: RecordingMailbox.Outcome, _ text: String, _ completion: @escaping Completion) {
        timer?.cancel()
        task = nil
        if let upload { try? FileManager.default.removeItem(at: upload); self.upload = nil }
        guard case .failure(let message) = outcome, Self.eligible(message) else {
            clear()
            return completion(outcome, text, duration)
        }
        if !text.isEmpty { recognized(text) }
        let expiry = deadline ?? .now + .seconds(600)
        guard !Self.expired(expiry, running: false), raw != nil || FileManager.default.fileExists(atPath: file.path) else {
            clear()
            return completion(.failure(Self.gone), "", duration)
        }
        deadline = expiry
        waiting = true
        timer = Task { [weak self] in
            try? await Task.sleep(until: expiry, clock: .continuous)
            if !Task.isCancelled { self?.clear() }
        }
        completion(outcome, text, duration)
    }
}

@MainActor protocol DirectMic: AnyObject {
    /// Little-endian 16-bit mono samples and their rate.
    var onAudio: ((Data, Double) -> Void)? { get set }
    /// The microphone could not start, or stopped by itself.
    var onFailure: (() -> Void)? { get set }
    func open()
    /// The microphone must switch itself off when these calls stop coming.
    func keepAlive()
    /// Calls back once, when the microphone is off.
    func close(_ done: @escaping () -> Void)
}

/// One recording made, transcribed and polished inside the keyboard.
///
/// Who holds the microphone: the containing app always comes first. While its service
/// is alive the keyboard never opens its own microphone. If the service comes alive
/// during a recording here, this one stops at once and what was said is still used.
@MainActor final class DirectRecording {
    enum Event: Equatable {
        /// The first real sound arrived.
        case recording
        /// The microphone is off and the speech is being worked on.
        case processing
        /// No sound was ever received and the microphone is off. Use the containing app.
        case unavailable
        /// The microphone was lost and nothing audible had been recorded. Otherwise the speech is used.
        case interrupted
    }

    struct Result {
        let payload: RecordingMailbox.Payload
        /// Set only for a text. The keyboard books it itself, after the insertion.
        let record: PendingRecord?
    }

    typealias Work = RecordingRetry.Work

    private enum Phase { case opening, recording, stopping, closing, processing, ended }

    static let startLimit: TimeInterval = 2
    static let stallLimit: TimeInterval = 2
    /// Keep listening this long after the tap. The page delivers blocks of 2,048 samples: 43 ms
    /// at 48 kHz, 128 ms at the 16 kHz of a Bluetooth headset. This covers the block being
    /// filled at the tap and its delivery, at either rate.
    static let tailLimit: TimeInterval = 0.2
    private static var closingMics = 0

    /// False while a recording exists or a microphone is still closing, even a cancelled one.
    /// A tap is then ignored: it must not open a second microphone or skip the fallback.
    static func canStart(after current: DirectRecording?) -> Bool { current == nil && closingMics == 0 }

    private(set) var request: RecordingRequest
    var onEvent: ((Event) -> Void)?
    private let exerciseStore: UserDefaults
    private let exercise: VoiceSetup.Exercise?
    private let mic: DirectMic
    private let directory: URL
    private let now: () -> TimeInterval
    private let work: Work
    private var phase = Phase.opening
    private var audio: DirectAudio?
    private var since: TimeInterval = 0
    private var micLost = false
    private var ended: RecordingStamp?
    private var retry: RecordingRetry?
    private var result: Result?

    init(
        request: RecordingRequest, mic: DirectMic, maxDuration: TimeInterval = DirectAudio.maxDuration,
        directory: URL = FileManager.default.temporaryDirectory,
        exerciseStore: UserDefaults = VowriteStorage.defaults,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }, work: @escaping Work
    ) {
        self.exerciseStore = exerciseStore
        exercise = VoiceSetup.Exercise.live(in: exerciseStore)
        self.request = request
        self.mic = mic
        self.directory = directory
        self.now = now
        self.work = work
        audio = DirectAudio(maxDuration: maxDuration)
    }

    var isOpening: Bool { phase == .opening }
    var level: Float { audio?.level ?? 0 }
    var duration: TimeInterval { audio?.duration ?? 0 }

    func start() {
        since = now()
        mic.onAudio = { [weak self] in self?.hear($0, rate: $1) }
        mic.onFailure = { [weak self] in self?.micFailed() }
        mic.open()
    }

    /// Call about ten times a second while the keyboard is on screen.
    func tick(serviceAlive: Bool) {
        switch phase {
        case .opening:
            mic.keepAlive()
            if serviceAlive || now() - since >= Self.startLimit { giveUp() }
        case .recording:
            mic.keepAlive()
            if serviceAlive { finish() } else if now() - since >= Self.stallLimit { micFailed() }
        case .stopping:
            mic.keepAlive()
            if serviceAlive || now() - since >= Self.tailLimit { finish() }
        case .closing, .processing, .ended:
            break
        }
    }

    private func hear(_ samples: Data, rate: Double) {
        guard let audio else { return }
        switch phase {
        case .opening:
            // An input that is not running yet delivers exact zeros.
            guard samples.contains(where: { $0 != 0 }), audio.append(samples, rate: rate) else { return }
            phase = .recording
            since = now()
            onEvent?(.recording)
        case .recording:
            guard audio.append(samples, rate: rate) else { return }
            since = now()
            if audio.isFull { finish() }
        case .stopping:
            audio.append(samples, rate: rate)
            if audio.isFull { finish() }
        case .closing, .processing, .ended:
            break
        }
    }

    private func micFailed() {
        switch phase {
        case .opening: giveUp()
        case .recording: micLost = true; finish()
        case .stopping: finish()
        case .closing, .processing, .ended: break
        }
    }

    /// The user finished speaking.
    func stop() {
        guard phase == .recording else { return }
        ended = RecordingStamp(id: request.source.id)
        phase = .stopping
        since = now()
    }

    /// Nothing is kept, and no event follows. Safe to call at any time.
    func cancel() {
        let open = [.opening, .recording, .stopping].contains(phase)
        phase = .ended
        onEvent = nil
        audio = nil
        result = nil
        retry?.clear()
        retry = nil
        if open { closeMic {} }
    }

    private func closeMic(_ done: @escaping () -> Void) {
        Self.closingMics += 1
        mic.close {
            Self.closingMics -= 1
            done()
        }
    }

    /// Close the microphone first, then report. The caller may hand it to the containing app.
    private func giveUp() {
        phase = .closing
        audio = nil
        closeMic { [weak self] in
            guard let self, phase == .closing else { return }
            phase = .ended
            onEvent?(.unavailable)
        }
    }

    private func finish() {
        if ended == nil { ended = RecordingStamp(id: request.source.id) }
        phase = .closing
        closeMic { [weak self] in self?.process() }
    }

    private func process() {
        guard phase == .closing, let audio else { return }
        self.audio = nil // Freed before the upload, which needs the memory itself.
        audio.finish()
        let audible = audio.peak >= 0.01 // Same silence limit as the containing app.
        if micLost && !audible {
            phase = .ended
            onEvent?(.interrupted)
            return
        }
        phase = .processing
        onEvent?(.processing)
        guard phase == .processing else { return }
        guard audible else { return end(.cancelled, "", 0) }
        guard let url = try? audio.write(in: directory) else { return end(.failure("Unknown error"), "", 0) }
        retry = RecordingRetry(request, file: url, audio: audio, stamp: ended)
        run()
    }

    func resume(_ next: RecordingRequest) -> Bool {
        guard phase == .ended, result == nil, retry?.resume(next) == true else { return false }
        request = next
        phase = .processing
        run()
        return true
    }

    private func run() {
        retry?.run(work, owns: { [weak self] in self?.phase == .processing }) { [weak self] in
            self?.end($0, $1, $2)
        }
    }

    private func end(_ outcome: RecordingMailbox.Outcome, _ raw: String, _ duration: TimeInterval) {
        guard phase == .processing else { return }
        phase = .ended
        let payload = outcome.payload(for: request.source.intent)
        var record: PendingRecord?
        if case .done(let text, _) = payload {
            record = PendingRecord(rawTranscript: raw, polishedText: text, duration: duration, stamp: retry?.stamp)
        }
        result = Result(payload: payload, record: record)
    }

    /// Returns the result once, so a second look cannot insert it again.
    func takeResult() -> Result? {
        guard let result else { return nil }
        self.result = nil
        // A held result still needs insertion. Exercise.consume verifies the field change.
        if case .done(let text, _) = result.payload, let record = result.record {
            exercise?.report(request.source.intent, text: text, original: record.rawTranscript, in: exerciseStore)
        }
        return result
    }

}

extension RecordingMailbox.Outcome {
    /// The rules of `RecordingMailbox.publish`, for a result that never leaves the keyboard.
    func payload(for intent: RecordingMailbox.Intent) -> RecordingMailbox.Payload {
        func filled(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch self {
        case .translated(let text) where intent != .dictation && filled(text): return .done(text, warning: nil)
        case .transcript(let text) where intent == .dictation && filled(text): return .done(text, warning: nil)
        case .fallback(let text, let warning) where intent == .dictation && filled(text): return .done(text, warning: warning)
        case .failure(let message): return .error(message)
        case .missingConfiguration: return .error("Missing configuration")
        case .cancelled: return .cancelled
        default: return .error("No usable output")
        }
    }
}

extension RecordingRequest {
    /// Shared by keyboard and app. Resolve providers and credentials for every attempt.
    @MainActor func transcribeAndPolish(
        input: RecordingRetry, polish: SpeculativePolish, owns: @escaping () -> Bool
    ) async -> (RecordingMailbox.Outcome, String) {
        let config = ModeConfig(from: mode)
        // The app cannot read the clipboard in the background either. Reading it here would prompt the user.
        let context = mode.isTranslation ? nil : PromptContext()
        defer { polish.reset() }
        return await process(
            voicedDuration: input.voiced, cached: input.raw, recognized: input.recognized,
            owns: owns, configured: { input.raw == nil ? isConfigured() : canPolish }, canPolish: { canPolish },
            transcribe: {
                if canPolish { polish.prepare(modeConfig: config, promptContext: context) }
                return try await WhisperService().transcribe(
                    audioURL: input.uploadFile(), language: config.language, prompt: VocabularyManager.whisperPrompt, model: config.sttModel
                )
            },
            polish: { try await polish.execute(transcript: $0, modeConfig: config, promptContext: context) }
        )
    }
}

import AVFoundation
import Darwin
import Foundation
import SQLite3
import VowriteKit

/// Every way a recording can end that the user did not ask for. The code is
/// shown on screen, so a screenshot identifies the path. Never reuse a number.
enum RecordingStop: Int, CaseIterable {
    case startNotSaved = 1, stopNotSaved, replaced, fieldChanged, fieldUnconfirmed
    case requestMissing, leaseExpired, superseded, accessLost, keyboardReloaded
    case cancelledByApp, nothingUsable, noAnswer, serviceStopped, timedOut
    case keyboardClosed, resultExpired

    private static let noteKey = "keyboard_last_stop"

    /// Keep the code and time only, for a keyboard that is hidden or replaced before the user can read it.
    func remember(in store: UserDefaults, at time: Date = Date()) {
        store.set(["code": Double(rawValue), "time": time.timeIntervalSince1970], forKey: Self.noteKey)
        store.synchronize()
    }

    /// Returns a stop from the last minute once. Reading always clears it.
    static func takeRecent(in store: UserDefaults, now: Date = Date()) -> Self? {
        store.synchronize()
        guard let note = store.dictionary(forKey: noteKey) else { return nil }
        store.removeObject(forKey: noteKey)
        store.synchronize()
        guard let code = note["code"] as? Double, let time = note["time"] as? Double,
              (0..<60).contains(now.timeIntervalSince1970 - time) else { return nil }
        return Self(rawValue: Int(code))
    }

    var message: String {
        let reason = switch self {
        case .startNotSaved: "Couldn't start recording"
        case .stopNotSaved: "Couldn't finish recording"
        case .replaced: "Another Vowrite keyboard took over"
        case .fieldChanged: "Text field changed"
        case .fieldUnconfirmed: "Couldn't confirm the text field"
        case .requestMissing: "Recording request was lost"
        case .leaseExpired: "Keyboard was paused too long"
        case .superseded: "A newer recording took over"
        case .accessLost: "Full Access was turned off"
        case .keyboardReloaded: "Keyboard was reloaded"
        case .cancelledByApp: "Vowrite cancelled the recording"
        case .nothingUsable: "No usable speech was recorded"
        case .noAnswer: "Vowrite didn't respond"
        case .serviceStopped: "Vowrite stopped in background"
        case .timedOut: "Vowrite took too long"
        case .keyboardClosed: "Keyboard closed before the text was inserted"
        case .resultExpired: "Text wasn't inserted in time"
        }
        return "\(reason) (K\(rawValue))"
    }
}

/// A keyboard may read "undetermined" although the user allowed the microphone in the
/// containing app. The app therefore publishes what it reads itself.
enum MicrophoneAccess {
    static let key = "containingAppMicrophoneGranted"

    /// Containing app: at launch, on every return to the foreground and after the user answered.
    static func publish(_ permission: AVAudioApplication.recordPermission, to store: UserDefaults) {
        store.set(permission == .granted, forKey: key)
    }

    /// Anything but a clear yes goes to the containing app first, which can ask the user.
    static func allowsKeyboard(own: AVAudioApplication.recordPermission, appGranted: Bool) -> Bool {
        own == .granted || (own != .denied && appGranted)
    }
}

/// The field a recording belongs to. Some hosts hand out a new document
/// identifier without a field change, so a different one is not proof alone.
/// It is tolerated only while the host reported no change and the text around
/// the cursor and field traits still match. Empty fields all look alike, so
/// they need the user's confirmation. Keeps a hash, never text.
struct RecordingTarget {
    enum Check: Equatable { case same, unsure, stop(RecordingStop) }

    let id: UUID?
    /// nil means the field has no text.
    let context: Int?
    private(set) var hostChanged = false

    init(id: UUID?, context: Int?) {
        self.id = id
        self.context = context
    }

    mutating func noteHostChange() { hostChanged = true }

    func check(id current: UUID?, context currentContext: () -> Int?) -> Check {
        if let id, id == current { return .same }
        guard let now = currentContext() else { return .unsure }
        if hostChanged { return .stop(.fieldChanged) }
        return now == context ? .same : .stop(.fieldUnconfirmed)
    }
}

/// A claimed result waiting for the user to confirm the field. It lives only
/// in memory. The mailbox stays the authority: a new request, a cancellation
/// or an earlier insertion makes it unusable, and only an insertion is booked.
struct HeldResult {
    /// Shorter than the 300 s the service keeps the matching history entry.
    static let lifetime: TimeInterval = 240
    let source: RecordingMailbox.Source
    let text: String
    let warning: String?
    var taken = Date()
    /// Set when the text was made inside the keyboard. It has no mailbox entry, so the keyboard books it.
    var record: PendingRecord?

    func expired(now: Date = Date()) -> Bool {
        !(0..<Self.lifetime).contains(now.timeIntervalSince(taken))
    }

    @MainActor func insert(
        keyboard: RecordingMailbox, now: Date = Date(), book: (PendingRecord) -> Void = { $0.book() },
        into field: (String) -> Void
    ) -> Bool {
        guard !expired(now: now) else { return false }
        if let record {
            // Withdrawing the source works once, and only while it is the newest request.
            guard keyboard.cancel(source) else { return false }
            field(text)
            book(record)
            return true
        }
        guard keyboard.awaitsInsertion(of: source) else { return false }
        field(text)
        _ = keyboard.insertionRequested(for: source)
        return true
    }
}

extension PendingRecord {
    /// Adds an inserted text to the history and the totals. Call once per insertion.
    func book() {
        PendingRecordStore.save(self)
        let store = VowriteStorage.defaults
        let words = polishedText.split(separator: " ").count + polishedText.split(separator: "\u{3000}").count
        store.set(store.double(forKey: "totalDictationTime") + duration, forKey: "totalDictationTime")
        store.set(store.integer(forKey: "totalWords") + words, forKey: "totalWords")
        store.set(store.integer(forKey: "totalDictations") + 1, forKey: "totalDictations")
    }
}

/// The adapters expose sanitized status codes and local validation messages.
/// Send only a fixed code to the keyboard, never a provider diagnostic.
enum RecordingRejection: String {
    case invalidKey, tooLong

    static func classify(_ error: Error) -> Self? {
        if (error as? URLError)?.code == .userAuthenticationRequired { return .invalidKey }
        guard case VowriteError.apiError(let message) = error else { return nil }
        // ProviderHTTPErrorPolicy may append a request ID after the status.
        func http(_ status: Int) -> Bool {
            message == "HTTP \(status)" || message.contains("(HTTP \(status))") || message.contains("(HTTP \(status),")
        }
        if http(401) || http(403) || message.hasPrefix("Doubao Speech rejected the APP Key") ||
            message.contains("API key is required") || message.contains("APP Key is required") ||
            message.hasPrefix("No API key configured") { return .invalidKey }
        if http(413) || message.hasPrefix("录音文件过大") || message.hasPrefix("Qwen ASR supports files up to") ||
            message.contains("supports recordings up to") || message.contains("Doubao Speech audio exceeds") {
            return .tooLong
        }
        return nil
    }
}

/// Both delivery paths carry errors as strings. Only enum values cross this boundary.
struct LimitNotice {
    let kind: ProviderLimit
    let provider: APIProvider
    let translation: Bool

    init?(_ code: String) {
        let parts = code.components(separatedBy: "|")
        guard parts.count == 4, parts[0] == "limit",
              let kind = ProviderLimit(rawValue: parts[1]), let provider = APIProvider(rawValue: parts[2]),
              ["speech", "translation"].contains(parts[3]) else { return nil }
        self.kind = kind
        self.provider = provider
        translation = parts[3] != "speech"
    }

    static func failure(_ error: Error, provider: APIProvider, translation: Bool) -> RecordingMailbox.Outcome {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return .cancelled }
        if let rejection = RecordingRejection.classify(error) { return .failure(rejection.rawValue) }
        if let failure = error as? IflytekError {
            switch failure {
            case .invalidCredentials: return .failure(RecordingRejection.invalidKey.rawValue)
            case .invalidBaseURL, .invalidAuthURL: return .missingConfiguration
            case .audioConversionError, .audioConversionFailed: return .failure("Unknown error")
            case .apiError: return .failure(RecordingRetry.providerFailure)
            }
        }
        if error is SherpaError { return .failure("Unknown error") }
        if case VowriteError.recordingError = error { return .failure("Unknown error") }
        guard case VowriteError.limited(let kind, _) = error else { return .failure(RecordingRetry.providerFailure) }
        let stage = translation ? "translation" : "speech"
        return .failure("limit|\(kind.rawValue)|\(provider.rawValue)|\(stage)")
    }
}

/// The keyboard is the sole writer. Darwin notifications are just wakeups:
/// even a reordered notification can only reconcile the latest complete request.
struct RecordingRequest: Codable {
    let source: RecordingMailbox.Source
    let mode: Mode
    let useAI: Bool
    // Only the preceding ID crosses processes. A retry must never open the microphone.
    var retryOf: UUID?
    func retry(with next: RecordingMailbox.Source) -> Self {
        Self(source: next, mode: mode, useAI: useAI, retryOf: source.id)
    }

    private(set) var stopTime: UInt64?
    var stopped: Bool { stopTime != nil }
    private static let leaseKey = "vw2.keyboardPulse"
    private static let closedKey = "vw2.closed"
    private static let key = "vw2.request"

    @MainActor static func start(
        keyboard: RecordingMailbox, selected: Mode, oneShot: Bool, modes: [Mode],
        aiEnabled: Bool, style: String?, globalLanguage: SupportedLanguage
    ) -> Self? {
        var mode = selected
        if oneShot && !mode.isTranslation {
            guard let translation = modes.first(where: { $0.isTranslation }) else { return nil }
            mode = translation
        }
        let intent: RecordingMailbox.Intent = oneShot ? .oneShotTranslation :
            (mode.isTranslation ? .selectedTranslation : .dictation)
        if !mode.isTranslation, let style, let id = OutputStyleManager.styleId(forName: style) {
            mode.outputStyleId = id
        }
        mode.language = LanguageConfig.resolvedLanguageTag(modeLanguage: mode.language, globalLanguage: globalLanguage)
        return Self(source: keyboard.request(intent), mode: mode, useAI: mode.polishEnabled && (oneShot || aiEnabled))
    }

    static func latest(in store: UserDefaults) -> Self? {
        store.synchronize()
        guard let data = store.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    // Preserve the first stop instant, before defaults synchronization or notification delivery.
    func send(to store: UserDefaults, stop: Bool = false, now: UInt64 = DispatchTime.now().uptimeNanoseconds) -> Bool {
        var copy = self
        if stop {
            guard let current = Self.live(in: store, now: now), current.source == source else { return false }
            copy.stopTime = current.stopTime ?? now
        } else if let retryOf {
            guard let old = Self.live(in: store, now: now), old.source.id == retryOf,
                  old.source.intent == source.intent else { return false }
            // Until the request write lands, a service heartbeat can still see the previous ID.
            store.set([retryOf.uuidString: now, source.id.uuidString: now], forKey: Self.leaseKey)
        } else {
            store.set([source.id.uuidString: now], forKey: Self.leaseKey)
        }
        guard let data = try? JSONEncoder().encode(copy) else { return false }
        store.set(data, forKey: Self.key)
        // synchronize() may report failure for a value that was stored. Read it back instead.
        store.synchronize()
        return store.data(forKey: Self.key) == data
    }

    // Only the owning keyboard renews. A paused or dead keyboard cannot revive an expired lease.
    static func live(in store: UserDefaults, renewing owner: RecordingMailbox.Source? = nil, now: UInt64? = nil) -> Self? {
        guard let request = latest(in: store) else { return nil }
        let id = request.source.id.uuidString
        guard let pulse = (store.dictionary(forKey: leaseKey)?[id] as? NSNumber)?.uint64Value else { return nil }
        let instant = now ?? DispatchTime.now().uptimeNanoseconds
        guard instant >= pulse, instant - pulse < 5_000_000_000 else { return nil }
        if owner == request.source, instant - pulse >= 1_000_000_000 {
            store.set([id: instant], forKey: leaseKey)
            store.synchronize()
        }
        return request
    }

    /// Keyboard: renew the lease, or say why this request can no longer continue.
    func interruption(in store: UserDefaults, now: UInt64? = nil) -> RecordingStop? {
        if Self.live(in: store, renewing: source, now: now)?.source == source { return nil }
        guard let latest = Self.latest(in: store) else { return .requestMissing }
        return latest.source == source ? .leaseExpired : .superseded
    }

    /// When the owning keyboard last renewed this request. nil after a restart of the device.
    func lastRenewal(in store: UserDefaults, now: UInt64 = DispatchTime.now().uptimeNanoseconds) -> Date? {
        guard let pulse = (store.dictionary(forKey: Self.leaseKey)?[source.id.uuidString] as? NSNumber)?.uint64Value,
              now >= pulse else { return nil }
        return Date(timeIntervalSinceNow: -Double(now - pulse) / 1_000_000_000)
    }

    enum Control: Equatable { case cancel, stop(UInt64), wait }

    func control(current: Self?, recording: Bool) -> Control {
        guard let current, current.source == source else { return .cancel }
        if recording, let time = current.stopTime { return .stop(time) }
        return .wait
    }

    /// An interruption can arrive before the keyboard's stop wakeup. Use
    /// the same live request and stop path as polling, including its timestamp.
    @MainActor func reconcile(
        in store: UserDefaults, recording: Bool, interrupted: Bool = false, now: UInt64? = nil,
        stop: (UInt64) -> Void, finish: (RecordingMailbox.Outcome) -> Void
    ) {
        guard !interrupted || recording else { return }
        switch control(current: Self.live(in: store, now: now), recording: recording) {
        case .cancel:
            finish(.cancelled)
        case .stop(let time):
            stop(time)
        case .wait:
            if interrupted { finish(.failure("Recording interrupted (phone call or other audio)")) }
        }
    }

    func canAttach(current: Self?, running: Bool) -> Bool {
        running && control(current: current, recording: true) == .wait
    }

    func confirmClosed(in store: UserDefaults) {
        guard let current = Self.latest(in: store), current.source == source, current.stopped else { return }
        store.set(source.id.uuidString, forKey: Self.closedKey)
        store.synchronize()
    }

    func isClosed(in store: UserDefaults) -> Bool {
        store.string(forKey: Self.closedKey) == source.id.uuidString
    }

    func clear(in store: UserDefaults) {
        guard Self.latest(in: store)?.source == source else { return }
        store.removeObject(forKey: Self.key)
        store.removeObject(forKey: Self.leaseKey)
        store.synchronize()
    }

    /// nil means unacknowledged. No suspension between target check, claim, insert and receipt.
    /// With `hold`, a finished text is claimed but neither inserted nor booked. See `HeldResult`.
    @MainActor func poll(
        keyboard: RecordingMailbox, targetMatches: Bool, hold: Bool = false, insert: (String) -> Void
    ) -> RecordingMailbox.Payload? {
        guard targetMatches else { return .cancelled }
        guard keyboard.hasStarted(source) else { return nil }
        guard let payload = keyboard.claim(source, targetMatches: targetMatches) else { return .recording }
        if case .done(let text, _) = payload, !hold {
            insert(text)
            _ = keyboard.insertionRequested(for: source)
        }
        return payload
    }

    func forExercise(raw: Bool) -> Self {
        guard raw, source.intent == .dictation, !mode.isTranslation else { return self }
        return Self(source: source, mode: mode, useAI: false)
    }

    func ready(stt: Bool, polish: Bool, warmUp: () -> Void = {}) -> Bool {
        guard stt, mode.isTranslation == (source.intent != .dictation) else { return false }
        if mode.isTranslation {
            guard let code = mode.targetLanguage, let target = SupportedLanguage(rawValue: code),
                  target != .auto, useAI, mode.polishEnabled, polish else { return false }
        }
        if useAI && polish { warmUp() }
        return true
    }

    private func usable(_ endpoint: APIEndpointConfiguration, model: String?) -> Bool {
        guard let url = URL(string: endpoint.resolvedBaseURL), url.host != nil,
              (endpoint.provider == .iflytek ? ["wss"] : ["https", "http"]).contains(url.scheme ?? ""),
              !(model ?? endpoint.resolvedModel).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return !endpoint.requiresAPIKey || endpoint.hasKey
    }

    @MainActor var canPolish: Bool {
        guard useAI else { return false }
        let endpoint = APIConfig.polish
        return APIProvider.availablePolishCases.contains(endpoint.provider) &&
            usable(endpoint, model: mode.polishModel)
    }

    @MainActor func isConfigured(warmUp: () -> Void = {}) -> Bool {
        let stt = APIConfig.stt
        return ready(
            stt: APIProvider.availableSTTCases.contains(stt.provider) && usable(stt, model: mode.sttModel),
            polish: canPolish, warmUp: warmUp
        )
    }

    /// Recheck configuration immediately before STT and again before polish.
    @MainActor func process(
        voicedDuration: TimeInterval? = nil, cached: String? = nil, recognized: (String) -> Void = { _ in },
        owns: () -> Bool, configured: () -> Bool, canPolish: () -> Bool,
        transcribe: @MainActor () async throws -> String, polish: @MainActor (String) async throws -> String
    ) async -> (RecordingMailbox.Outcome, String) {
        let cancelled = (RecordingMailbox.Outcome.cancelled, "")
        guard owns() else { return cancelled }
        guard configured() else { return (.missingConfiguration, "") }
        let speechProvider = APIConfig.sttProvider
        func measure(_ kind: RecordingDiagnostic.Kind, _ work: @MainActor () async throws -> String) async throws -> String {
            let start = DispatchTime.now().uptimeNanoseconds
            defer { RecordingDiagnostic.record(kind, source.id, ms: Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)) }
            do { return try await work() } catch {
                let provider = kind == .speech ? speechProvider : APIConfig.polishProvider
                let failure = LimitNotice.failure(error, provider: provider, translation: mode.isTranslation)
                if case .failure(let code) = failure { RecordingDiagnostic.record(RecordingDiagnostic.error(code), source.id) }
                throw error
            }
        }
        let raw: String
        do {
            if let cached { raw = cached } else { raw = try await measure(.speech, transcribe) }
        } catch {
            guard owns() else { return cancelled }
            return (LimitNotice.failure(error, provider: speechProvider, translation: mode.isTranslation), "")
        }
        guard owns() else { return cancelled }
        let text = ReplacementManager.apply(to: raw)
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !HallucinationFilter.isHallucination(raw, voicedDuration: voicedDuration) else { return mode.isTranslation ? (.empty, "") : cancelled }
        recognized(raw)
        let fallback: RecordingMailbox.Outcome = mode.isTranslation ? .failure(RecordingRetry.providerFailure) :
            .fallback(text, warning: PolishFailureMessage.iosMessage(isTranslation: false))
        guard useAI else { return mode.isTranslation ? (.missingConfiguration, "") : (.transcript(text), raw) }
        guard canPolish() else { return (mode.isTranslation ? .missingConfiguration : fallback, raw) }
        let polishProvider = APIConfig.polishProvider
        do {
            let output = try await measure(.polish) { try await polish(text) }
            guard owns() else { return cancelled }
            guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return (fallback, raw) }
            if mode.isTranslation { return (.translated(output), raw) }
            let corrected = ReplacementManager.apply(to: output)
            return (corrected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : .transcript(corrected), raw)
        } catch {
            guard owns() else { return cancelled }
            guard mode.isTranslation else { return (fallback, raw) }
            return (LimitNotice.failure(error, provider: polishProvider, translation: true), raw)
        }
    }
}

/// Frame indices are offsets in the original PCM file. Arrival only limits the tail wait.
struct RecordingBoundary {
    static let tailWait: UInt64 = 500_000_000
    enum Seal: Equatable { case waiting, cancelled, invalid, ready(Range<Int64>) }

    final class Route: @unchecked Sendable {
        typealias Input = (uid: String?, rate: Double)

        private let read: () -> Input
        private let original: Input
        private let lock = NSLock()
        private var changed = false

        init(read: @escaping () -> Input) {
            self.read = read
            original = read()
        }

        // A delayed notice cannot establish when the input switched.
        func notice(previous: String?) -> Bool {
            lock.withLock {
                guard previous != original.uid || read() != original else { return false }
                changed = true
                return true
            }
        }

        func permits() -> Bool {
            lock.withLock {
                !changed && original.uid != nil && read() == original
            }
        }
    }

    var route: Route?
    // Integer units of 1 / (timebase.denom * sampleRate) ns. Even UInt64 ticks
    // times a UInt32 numerator and six-digit PCM rate fit Decimal's 38 digits.
    private static let clock: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()
    private static let step = Decimal(clock.denom) * 1_000_000_000

    struct Mark {
        var arrival: UInt64 = 0
        var frames: Int64 = 0
        var start: Decimal = 0
        var length: Int64 = 0
        var scale: Decimal = 1
        var end: Decimal { start + Decimal(length) * RecordingBoundary.step }

        // First frame at or after the boundary, comparing sample times directly.
        func offset(at time: Decimal) -> Int64 {
            var low: Int64 = 0
            var high = length
            while low < high {
                let mid = (low + high) / 2
                if start + Decimal(mid) * RecordingBoundary.step < time {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return frames - length + low
        }
    }

    private var marks = Array(repeating: Mark(), count: 512)
    private var count = 0
    private(set) var attached: UInt64 = 0
    private var last = Mark()
    private var valid = true
    private var first: Int64?
    private var nextSample: Int64?
    private var stop: UInt64?

    mutating func reset(at instant: UInt64) {
        count = 0
        attached = instant
        last = Mark(arrival: instant)
        valid = true
        first = nil
        nextSample = nil
        stop = nil
        route = nil
    }

    mutating func invalidate() { valid = false }

    mutating func append(_ buffer: AVAudioPCMBuffer, when: AVAudioTime, arrival: UInt64, to file: AVAudioFile) {
        guard valid, arrival >= attached else { return }
        if let stop, last.end >= Decimal(stop) * last.scale || (arrival > stop && arrival - stop > Self.tailWait) { return }
        let rate = buffer.format.sampleRate
        let length = Int64(buffer.frameLength)
        guard when.isHostTimeValid, when.hostTime != 0, length > 0,
              !when.isSampleTimeValid || when.sampleRate == rate,
              rate == file.processingFormat.sampleRate else { return invalidate() }
        let scale = Decimal(rate) * Decimal(Self.clock.denom)
        let start = Decimal(when.hostTime) * Decimal(Self.clock.numer) * Decimal(rate)
        guard start + Decimal(length - 1) * Self.step <= Decimal(arrival) * scale else { return invalidate() }
        let opening = Decimal(attached) * scale
        if count == 0 {
            guard start < opening + Self.step else { return invalidate() }
        } else {
            // Tolerate fractional clock rounding, never a missing frame.
            guard start > last.start, abs(start - last.end) * 2 < Self.step else { return invalidate() }
            if let nextSample, when.isSampleTimeValid, when.sampleTime != nextSample { return invalidate() }
        }
        guard !when.isSampleTimeValid || when.sampleTime <= Int64.max - length else { return invalidate() }
        nextSample = when.isSampleTimeValid ? when.sampleTime + length : nil
        do {
            try file.write(from: buffer)
        } catch {
            return invalidate()
        }
        last = Mark(arrival: arrival, frames: last.frames + length, start: start, length: length, scale: scale)
        if first == nil {
            let candidate = last.offset(at: opening)
            if candidate < last.frames { first = candidate }
        }
        marks[count % marks.count] = last
        count += 1
    }

    mutating func seal(before requested: UInt64, now: UInt64) -> Seal {
        let stop = self.stop ?? requested
        guard attached < stop else { return .cancelled }
        guard stop <= now else { return .invalid }
        self.stop = stop
        let end = Decimal(stop) * last.scale
        guard last.end >= end else {
            guard route?.permits() != false else { return .invalid }
            return valid && now - stop < Self.tailWait ? .waiting : .invalid
        }
        for offset in 0..<min(count, marks.count) {
            let mark = marks[(count - 1 - offset) % marks.count]
            if mark.start >= end { continue }
            let coverage = mark.end >= end ? mark : marks[(count - offset) % marks.count]
            guard let first,
                  coverage.arrival <= stop || coverage.arrival - stop <= Self.tailWait else { return .invalid }
            let limit = mark.offset(at: end)
            guard first < limit, route?.permits() != false else { return .invalid }
            // Only a successful seal releases the input check for this window.
            route = nil
            return .ready(first..<limit)
        }
        return .invalid
    }

    var writtenFrames: Int64 { last.frames }

    /// The caller owns both paths and cleans up even on cancellation or a short read.
    static func audio(from url: URL, written: Int64, keeping range: Range<Int64>,
                      trimmed: URL) async throws -> (peak: Float, duration: TimeInterval, voiced: TimeInterval?) {
        let input = try AVAudioFile(forReading: url)
        guard !range.isEmpty, input.length == written, range.lowerBound >= 0,
              range.upperBound <= written else { throw CancellationError() }
        input.framePosition = range.lowerBound
        guard input.framePosition == range.lowerBound else { throw CancellationError() }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 16_384) else {
            throw CancellationError()
        }
        let output = try AVAudioFile(forWriting: trimmed, settings: input.fileFormat.settings)
        var remaining = Int64(range.count)
        var peak: Float = 0
        var meter = VoiceMeter(sampleRate: input.processingFormat.sampleRate)
        while remaining > 0 {
            try Task.checkCancellation()
            let size = AVAudioFrameCount(min(remaining, Int64(buffer.frameCapacity)))
            try input.read(into: buffer, frameCount: size)
            let actual = buffer.frameLength
            guard actual > 0, actual <= size else { throw CancellationError() }
            guard let data = buffer.floatChannelData else { throw CancellationError() }
            for channel in 0..<Int(buffer.format.channelCount) {
                for i in 0..<Int(actual) { peak = max(peak, abs(data[channel][i])) }
            }
            for i in 0..<Int(actual) { meter.add(data[0][i]) }
            try output.write(from: buffer)
            remaining -= Int64(actual)
        }
        guard output.framePosition == Int64(range.count) else { throw CancellationError() }
        return (peak, Double(range.count) / input.processingFormat.sampleRate, meter.voicedDuration)
    }
}

struct EngineRecovery {
    let generation: UUID
    let engine: ObjectIdentifier

    func canRetry(generation: UUID, engine: AnyObject?, active: Bool) -> Bool {
        guard let engine else { return false }
        return active && self.generation == generation && self.engine == ObjectIdentifier(engine)
    }
}

/// The mailbox receipt has no text. Keep a short-lived, app-private staging
/// file outside history so a service restart can reconcile a late receipt.
@MainActor final class RecordingLedger {
    private let file: URL
    private var pending: [UUID: PendingRecord]
    private var lastFinishedID: UUID?
    var isEmpty: Bool { pending.isEmpty }

    init(file: URL = FileManager.default.temporaryDirectory.appendingPathComponent("vw2-pending.json")) {
        self.file = file
        pending = (try? JSONDecoder().decode([UUID: PendingRecord].self, from: Data(contentsOf: file))) ?? [:]
    }

    private func persist() {
        if pending.isEmpty {
            try? FileManager.default.removeItem(at: file)
        } else {
            var options: Data.WritingOptions = .atomic
            #if os(iOS)
            options.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try? JSONEncoder().encode(pending).write(to: file, options: options)
        }
    }

    /// Only one request can be live. Re-read it at every idle expiry decision,
    /// including after cleanup, without consuming a result awaiting its receipt.
    func graceRequest(in store: UserDefaults, retry: RecordingRetry? = nil, now: UInt64? = nil) -> RecordingRequest? {
        guard let request = RecordingRequest.live(in: store, now: now),
              request.source.id != lastFinishedID || retry?.protectsStandby(for: request.source) == true else { return nil }
        return request
    }

    /// Generation succeeds even if the keyboard has already taken the payload.
    @discardableResult func publish(
        _ outcome: RecordingMailbox.Outcome, from source: RecordingMailbox.Source,
        mailbox: RecordingMailbox, raw: String, duration: TimeInterval
    ) -> RecordingMailbox.Payload? {
        // A terminal result alone never extends standby. Only a retained retry can do so.
        lastFinishedID = source.id
        let payload = mailbox.publish(outcome, from: source)
        if case .done(let text, _)? = payload {
            pending[source.id] = PendingRecord(rawTranscript: raw, polishedText: text, duration: duration)
            persist()
        }
        return payload
    }

    func account(mailbox: RecordingMailbox, save: (PendingRecord) -> Void) {
        let count = pending.count
        mailbox.account { id in
            if let record = pending.removeValue(forKey: id) { save(record) }
        }
        pending = pending.filter { Date().timeIntervalSince($0.value.createdAt) < 300 }
        if pending.count != count { persist() }
    }
}

/// No free-form message, field ID, model name or provider response is accepted.
struct RecordingDiagnostic: Codable, Equatable {
    enum Kind: String, Codable {
        case standbyStart = "待机开始", standbyEnd = "待机结束", killed = "被系统结束或划掉", lost = "掉线"
        case standbyFailed = "待机启动失败"
        case pipOn = "画中画开始", pipOff = "画中画停止", interrupted = "被打断", pipFailed = "画中画启动失败"
        case heard = "开麦请求至收到首个非零音频包", closed = "关麦", failed = "失败", legacyEstimate = "开麦到首声"
        case appeared = "键盘出现", hidden = "键盘收起", stalled = "键盘轮询延迟", interruption = "键盘中断"
        case ready = "就绪", preparing = "准备中", listening = "录音中", working = "处理中"
        case downMic = "按下话筒", downFinish = "按下完成", downCancel = "按下取消", downOther = "按下其他"
        case upMic = "抬手话筒", upFinish = "抬手完成", upCancel = "抬手取消", upOther = "抬手其他"
        case debounced = "忽略，连续操作", shortSwipe = "忽略，短划", quiet = "上滑未检测到说话，继续听"
        case closing = "忽略，上次麦克风尚未关闭"
        case early = "完成时尚无首声，取消", tapTranslation = "点按翻译", opening = "忽略，键盘仍在开麦"
        case hold = "长按开始", upZone = "滑入上区", downZone = "滑入下区", center = "滑回中区"
        case dictate = "松手听写", translate = "松手翻译", keep = "松手继续听", ignored = "松手忽略，已失效"
        case liftFinish = "松手完成", liftCancel = "松手取消", systemCancel = "系统取消手势"
        case busy = "忽略，处理中", duplicate = "已请求停止", noRequest = "无录音请求", notListening = "未录音"
        case stopSent = "键盘发停止", cancelSent = "键盘发取消", direct = "键盘开麦", directStop = "键盘停止"
        case timeout = "等待首声超时", fallback = "转键盘录音", unavailable = "开麦失败", sent = "键盘发开始"
        case receivedStart = "收到开始", receivedStop = "收到停止", receivedCancel = "收到取消", expired = "待机到期关闭"
        case user = "用户停止", cancelled = "取消", disconnected = "键盘失联", silence = "两秒无声音包", limit = "时长上限"
        case speech = "语音识别", polish = "润色或翻译", success = "成功", original = "退回原文", empty = "无可用结果"
        case invalidKey = "凭据错误", missing = "配置缺失", failedRequest = "服务错误", rate = "限流或额度"
        case held = "待确认插入", inserted = "已请求插入", retry = "重试"
    }

    let time: Date
    let kind: Kind
    let state: PiPRecordingState
    var ms: Int?
    var number: UInt32?
    var code: Int?
    var keyboard: Bool?

    static func record(_ kind: Kind, _ id: UUID? = nil, ms: Int? = nil, code: Int? = nil, at: Date = Date()) {
        let keyboard = Bundle.main.bundleURL.pathExtension == "appex"
        RecordingJournal.shared?.add([Self(time: at, kind: kind, state: .init(), ms: ms,
            number: id?.shortNumber, code: code, keyboard: keyboard)])
    }

    static func error(_ message: String) -> Kind {
        if LimitNotice(message) != nil { return .rate }
        switch message {
        case RecordingRejection.invalidKey.rawValue: return .invalidKey
        case RecordingRejection.tooLong.rawValue: return .limit
        case KeyboardMicStart.unavailable: return .unavailable
        case "No usable output": return .empty
        case "Missing configuration": return .missing
        default: return .failedRequest
        }
    }

    func line(in zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "MM-dd HH:mm:ss.SSS"
        var parts = [format.string(from: time), keyboard == true ? "键盘" : "App"]
        if let number { parts.append(String(format: "#%08X", number)) }
        parts.append(kind == .legacyEstimate ? "旧版首声估算" : kind.rawValue)
        if let ms { parts.append("\(ms) 毫秒") }
        if let code { parts.append("K\(code)") }
        if !state.route.isEmpty { parts.append("线路 \(state.route)") }
        if let level = state.battery { parts.append("电量 \(level)%") }
        return parts.joined(separator: " | ")
    }
}

extension UUID {
    var shortNumber: UInt32 { UInt32(uuidString.prefix(8), radix: 16) ?? 0 }
}

/// Port types only. Device names never enter the journal.
struct PiPRecordingState: Codable, Equatable {
    var battery: Int?
    var route = ""
}

/// One database in the App Group cache. A serial worker per process and SQLite's
/// writer lock keep inserts and retention atomic without blocking input.
final class RecordingJournal: @unchecked Sendable {
    static let limit = 2_000
    static let shared: RecordingJournal? = {
        #if os(iOS)
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: VowriteStorage.appGroupID)
        else { return nil }
        return RecordingJournal(directory: root.appendingPathComponent("Library/Caches/RecordingDiagnostics"))
        #else
        return nil
        #endif
    }()

    private let file: URL
    private let queue = DispatchQueue(label: "com.vowrite.diagnostics", qos: .utility)

    init(directory: URL) { file = directory.appendingPathComponent("events.sqlite") }

    private func write(_ work: @escaping (Progress) -> Void) {
        queue.async {
            let lifetime = Progress(totalUnitCount: 1)
            #if os(iOS)
            let done = DispatchSemaphore(value: 0)
            let writing = DispatchGroup()
            ProcessInfo.processInfo.performExpiringActivity(withReason: "Recording diagnostics") { expired in
                defer { done.signal() }
                if expired {
                    lifetime.cancel()
                    // The initial callback may never run. Wait only for work already in flight.
                    _ = writing.wait(timeout: .now() + .milliseconds(50))
                } else {
                    writing.enter()
                    defer { writing.leave() }
                    if !lifetime.isCancelled { work(lifetime) }
                }
            }
            done.wait()
            #else
            work(lifetime)
            #endif
        }
    }

    private func access(_ lifetime: Progress = Progress(totalUnitCount: 1), recover: Bool = true, _ body: (OpaquePointer) -> Void) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        // Serialize corruption recovery too. A suspended process must not block other writers indefinitely.
        let fd = open(file.path + ".lock", O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let until = ContinuousClock.now + .seconds(1)
        while !lifetime.isCancelled && flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, ContinuousClock.now < until else { return }
            usleep(1_000)
        }
        guard !lifetime.isCancelled else { return }
        let status = sqlite3_open(file.path, &handle)
        guard let db = handle else { return }
        sqlite3_busy_timeout(db, 10)
        let setup = """
        CREATE TABLE IF NOT EXISTS events(stamp REAL NOT NULL, value BLOB NOT NULL);
        CREATE INDEX IF NOT EXISTS ordered ON events(stamp);
        CREATE TRIGGER IF NOT EXISTS trim AFTER INSERT ON events BEGIN
          DELETE FROM events WHERE rowid IN (SELECT rowid FROM events ORDER BY stamp DESC,rowid DESC LIMIT -1 OFFSET \(Self.limit));
        END;
        DELETE FROM events WHERE stamp < \(Date().timeIntervalSince1970 - 7 * 86400);
        """
        let result = status == SQLITE_OK ? sqlite3_exec(db, setup, nil, nil, nil) : status
        if result == SQLITE_OK, !lifetime.isCancelled { body(db) }
        let error = result == SQLITE_OK ? sqlite3_errcode(db) : result
        sqlite3_close(db)
        guard !lifetime.isCancelled, recover, [SQLITE_CORRUPT, SQLITE_NOTADB].contains(error) else { return }
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(atPath: file.path + "-journal")
        flock(fd, LOCK_UN)
        access(lifetime, recover: false, body)
    }

    func add(_ entries: [RecordingDiagnostic], onCommit: (() -> Void)? = nil) {
        write { [self] lifetime in
            access(lifetime) { db in
                var insert: OpaquePointer?
                guard sqlite3_prepare_v2(db, "INSERT INTO events VALUES(?,?)", -1, &insert, nil) == SQLITE_OK else { return }
                defer { sqlite3_finalize(insert) }
                // Closing the handle rolls back an incomplete batch. Only retire old defaults after commit.
                guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return }
                for entry in entries where entry.time.timeIntervalSinceNow >= -7 * 86400 {
                    guard !lifetime.isCancelled, let data = try? JSONEncoder().encode(entry) else { return }
                    sqlite3_reset(insert)
                    sqlite3_bind_double(insert, 1, entry.time.timeIntervalSince1970)
                    let result = data.withUnsafeBytes { bytes in
                        sqlite3_bind_blob(insert, 2, bytes.baseAddress, Int32(bytes.count), nil)
                        defer { sqlite3_clear_bindings(insert) }
                        return sqlite3_step(insert)
                    }
                    guard result == SQLITE_DONE else { return }
                }
                guard !lifetime.isCancelled else { return }
                if sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK { onCommit?() }
            }
        }
    }

    func read() -> [RecordingDiagnostic] {
        queue.sync {
            var records = [RecordingDiagnostic]()
            access { db in
                var query: OpaquePointer?
                guard sqlite3_prepare_v2(db, "SELECT value FROM events ORDER BY stamp,rowid", -1, &query, nil) == SQLITE_OK else { return }
                defer { sqlite3_finalize(query) }
                while sqlite3_step(query) == SQLITE_ROW, let bytes = sqlite3_column_blob(query, 0) {
                    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(query, 0)))
                    if let entry = try? JSONDecoder().decode(RecordingDiagnostic.self, from: data) { records.append(entry) }
                }
            }
            return records
        }
    }

    func clear() { write { [self] lifetime in access(lifetime) { _ = sqlite3_exec($0, "DELETE FROM events", nil, nil, nil) } } }
}

extension RecordingDiagnostic {
    static func result(_ payload: RecordingMailbox.Payload, _ id: UUID) {
        switch payload {
        case .recording: break
        case .done(_, let warning): record(warning == nil ? .success : .original, id)
        case .cancelled: record(.cancelled, id)
        case .error(let message): record(error(message), id)
        }
    }
}

import VowriteKit
#if os(iOS)
import UIKit
#endif
import Combine
import Foundation

private let second: UInt64 = 1_000_000_000

/// Dashboard preference. Changing the picker clears the start time, relaunching preserves it.
enum BGServiceDuration: Int, CaseIterable, Identifiable {
    case fiveMinutes = 300, tenMinutes = 600, oneHour = 3_600, oneDay = 86_400, always = 0

    var id: Int { rawValue }
    var seconds: TimeInterval? { self == .always ? nil : TimeInterval(rawValue) }
    var label: String {
        switch self {
        case .always: "Always"
        case .oneHour, .oneDay: "\(rawValue / 3600) h"
        case .fiveMinutes, .tenMinutes: "\(rawValue / 60) min"
        }
    }

    @MainActor static func persisted(in defaults: UserDefaults, key: String = "bgServiceDuration") -> Self {
        // Both launch and the dashboard read here. Retire the always-on microphone's timer once.
        let migrated = key + ".pipMigrated"
        if defaults.integer(forKey: key) == 60 {
            defaults.set(Self.fiveMinutes.rawValue, forKey: key)
            defaults.set(true, forKey: migrated)
        } else if !defaults.bool(forKey: migrated) {
            defaults.set(Self.always.rawValue, forKey: key)
            defaults.removeObject(forKey: "bgServiceActivatedAt")
            defaults.set(true, forKey: migrated)
        }
        guard let value = defaults.object(forKey: key) as? Int else { return .always }
        return Self(rawValue: value) ?? .always
    }

    func deadline(in store: UserDefaults, now: Date = Date()) -> Date? {
        let key = "bgServiceActivatedAt"
        guard let seconds else { store.removeObject(forKey: key); return nil }
        let saved = store.double(forKey: key)
        if saved > 0 { return Date(timeIntervalSince1970: saved + seconds) }
        store.set(now.timeIntervalSince1970, forKey: key)
        return now.addingTimeInterval(seconds)
    }
}

/// Whether the keyboard may hand its tap to this app. If not, it uses its existing fallback.
struct PiPRecordingGate {
    var pip = false
    var foreground = true
    /// An interruption is going on, or the microphone was refused or stayed silent.
    var blocked = false
    /// Picture in Picture starts by itself while the app leaves, so allow it a moment.
    var leftAt: UInt64?
    private(set) var mayRebuildPiP = true

    mutating func returned() {
        foreground = true
        leftAt = nil
        mayRebuildPiP = true
    }

    mutating func consumeRebuild() -> Bool {
        guard foreground, mayRebuildPiP else { return false }
        mayRebuildPiP = false
        return true
    }

    func canRestart(attempts: Int) -> Bool { !blocked && attempts < 5 }

    /// Busy requests and the startup grace period advertise readiness but cannot prevent suspension.
    var canOutlastBackgroundTask: Bool { pip }

    func ready(now: UInt64, busy: Bool) -> Bool {
        if busy { return true } // The keyboard drops a running recording when the app looks dead.
        if blocked { return false }
        if pip || foreground { return true }
        return leftAt.map { now < $0 + 2 * second } ?? false
    }
}

/// The original defaults array is imported once. The keyboard only appends.
@MainActor final class PiPRecordingLog: ObservableObject {
    private static let key = "pipTrialLog", beatKey = "pipTrialLastBeat"
    private let store: UserDefaults
    private let journal: RecordingJournal?
    var number: UInt32?
    var records: [RecordingDiagnostic] { journal?.read() ?? [] }

    convenience init() { self.init(store: .standard, journal: .shared) }

    init(store: UserDefaults, journal: RecordingJournal? = nil) {
        self.store = store
        self.journal = journal
        if let journal, let data = store.data(forKey: Self.key),
           let old = try? JSONDecoder().decode([RecordingDiagnostic].self, from: data) {
            let key = Self.key
            journal.add(old) { store.removeObject(forKey: key) }
        }
        if let last = store.object(forKey: Self.beatKey) as? Date {
            add(RecordingDiagnostic(time: last, kind: .killed, state: .init()))
            endStandby()
        }
    }

    struct Snapshot: Sendable {
        let recent: [String]
        let text: String
    }

    func snapshot() async -> Snapshot {
        await Task.detached(priority: .userInitiated) { [journal, header] in
            let lines = journal?.read().map { $0.line() } ?? []
            return Snapshot(recent: Array(lines.suffix(100).reversed()),
                            text: lines.isEmpty ? "" : ([header] + lines).joined(separator: "\n"))
        }.value
    }

    private var header: String {
        #if os(iOS)
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let duration = BGServiceDuration(rawValue: VowriteStorage.defaults.integer(forKey: "bgServiceDuration")) ?? .always
        let language = "系统 \(Locale.preferredLanguages.first ?? "?") / 语音 \(LanguageConfig.globalLanguage.rawValue)"
        let providers = "\(APIConfig.sttProvider.rawValue) / \(APIConfig.polishProvider.rawValue)"
        return "Vowrite \(version) (\(build)) | iOS \(UIDevice.current.systemVersion) | \(model) | \(fold) | 待机 \(duration.label) | 识别/润色 \(providers) | \(language)"
        #else
        return "Vowrite"
        #endif
    }

    var fold = "展开状态未知"

    func add(_ record: RecordingDiagnostic) {
        var entry = record
        entry.number = number
        journal?.add([entry])
        objectWillChange.send()
    }

    func beat(at time: Date = Date()) { store.set(time, forKey: Self.beatKey) }
    func endStandby() { store.removeObject(forKey: Self.beatKey) }

    func clear() {
        journal?.clear()
        store.removeObject(forKey: Self.key)
        objectWillChange.send()
    }
}


/// Sound of one recording. The audio thread appends, the main actor reads. Times are uptime in ns.
final class PiPRecordingCapture: @unchecked Sendable {
    @MainActor var formatFailed = false
    private let lock = NSLock()
    private let audio: DirectAudio
    private var sealed = false
    private var first: (sample: UInt64, received: UInt64)?
    private var last: UInt64
    private var end: UInt64 = 0

    init(opened: UInt64, maxDuration: TimeInterval = 1_200) {
        last = opened
        audio = DirectAudio(maxDuration: maxDuration)
    }

    func append(_ samples: UnsafeBufferPointer<Float>, rate: Double, start: UInt64, now: UInt64) {
        lock.withLock {
            guard !sealed, rate > 0 else { return }
            var from = 0
            if first == nil {
                // Match the keyboard's nonzero 16-bit PCM check.
                guard let index = samples.firstIndex(where: { abs($0) * 32_767 >= 1 }) else { return }
                from = index
            }
            let pcm = samples[from...].map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }
            guard audio.append(pcm.withUnsafeBytes { Data($0) }, rate: rate) else { return }
            if first == nil { first = (start + UInt64(Double(from) / rate * Double(second)), now) }
            last = now
            end = start + UInt64(Double(samples.count) / rate * Double(second))
        }
    }

    var firstReceived: UInt64? { lock.withLock { first?.received } }
    var lastSound: UInt64 { lock.withLock { last } }
    var duration: TimeInterval { lock.withLock { audio.duration } }
    var level: Float { lock.withLock { audio.level } }
    var isFull: Bool { lock.withLock { audio.isFull } }
    func covers(_ time: UInt64) -> Bool { lock.withLock { end >= time } }

    /// Once, after the microphone is off. nil when nothing audible was said before `stop`.
    func take(before stop: UInt64) -> DirectAudio? {
        lock.withLock {
            guard !sealed else { return nil }
            sealed = true
            audio.finish()
            guard let first, first.sample < stop, audio.peak >= 0.01 else { return nil }
            return audio
        }
    }
}

@MainActor protocol PiPRecordingMic: AnyObject {
    var state: PiPRecordingState { get }
    func open(into capture: PiPRecordingCapture) throws
    /// The input is off when this returns. Also called after a failed `open`.
    func close()
}

/// Opens and closes the microphone in strict pairs and decides when it has failed.
@MainActor final class PiPRecordingCore {
    enum Verdict: Equatable { case idle, preparing, listening, ended, silent }

    var gate = PiPRecordingGate()
    let log: PiPRecordingLog
    private(set) var capture: PiPRecordingCapture?
    private unowned let mic: PiPRecordingMic
    private let now: () -> UInt64
    private var opened: UInt64 = 0
    private var reported = false
    private var lastBeat: UInt64?

    init(mic: PiPRecordingMic, log: PiPRecordingLog, now: @escaping () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }) {
        self.mic = mic
        self.log = log
        self.now = now
    }

    func ready(busy: Bool) -> Bool { gate.ready(now: now(), busy: busy) }

    func note(_ kind: RecordingDiagnostic.Kind, since: UInt64? = nil) {
        let instant = now()
        let ms = since.map { Int((instant - min($0, instant)) / 1_000_000) }
        log.add(RecordingDiagnostic(time: Date(), kind: kind, state: mic.state, ms: ms))
    }

    /// The keyboard lease is renewable, so only measure startup inside this process.
    func openMic() throws {
        guard capture == nil else { return }
        opened = now()
        reported = false
        let next = PiPRecordingCapture(opened: opened)
        do {
            try mic.open(into: next)
            capture = next
        } catch {
            mic.close()
            fail()
            throw error
        }
    }

    func tick(onFirstSound: () -> Void = {}) -> Verdict {
        guard let capture else { return .idle }
        if capture.formatFailed { note(.failed); return .silent }
        guard let first = capture.firstReceived else {
            guard now() >= opened + 2 * second else { return .preparing }
            fail()
            return .silent
        }
        if !reported {
            reported = true
            onFirstSound()
            let ms = Int((first - opened) / 1_000_000)
            log.add(RecordingDiagnostic(time: Date(), kind: .heard, state: mic.state, ms: ms))
        }
        return capture.isFull || now() >= capture.lastSound + 2 * second ? .ended : .listening
    }

    /// `stop` is when the user tapped stop. Safe to call again.
    func closeMic(since stop: UInt64? = nil) -> PiPRecordingCapture? {
        guard let capture else { return nil }
        let start = stop ?? now()
        mic.close()
        self.capture = nil
        note(.closed, since: start)
        return capture
    }

    func fail() {
        gate.blocked = true
        note(.failed)
    }

    func standby(_ on: Bool) {
        lastBeat = on ? now() : nil
        note(on ? .standbyStart : .standbyEnd)
        if on { log.beat() } else { log.endStandby() }
    }

    /// Every two seconds. Uptime stops while the device sleeps, so a gap means only this app was suspended.
    func beat() {
        if let lastBeat, now() >= lastBeat + 6 * second { note(.lost, since: lastBeat) }
        lastBeat = now()
        log.beat()
    }
}

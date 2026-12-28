import Combine
import Foundation

private let second: UInt64 = 1_000_000_000

/// Dashboard preference. Changing the picker clears the start time, relaunching preserves it.
enum BGServiceDuration: Int, CaseIterable, Identifiable {
    case oneMinute = 60, fiveMinutes = 300, tenMinutes = 600, always = 0

    var id: Int { rawValue }
    var seconds: TimeInterval? { self == .always ? nil : TimeInterval(rawValue) }
    var label: String { self == .always ? "Always" : "\(rawValue / 60) min" }

    @MainActor static func persisted(in defaults: UserDefaults, key: String = "bgServiceDuration") -> Self {
        // Both launch and the dashboard read here. Retire the always-on microphone's timer once.
        let migrated = key + ".pipMigrated"
        if !defaults.bool(forKey: migrated) {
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

/// Port types only: a port name can contain a person's name.
struct PiPRecordingState: Codable, Equatable {
    var battery: Int?
    var route = ""
}

struct RecordingDiagnostic: Codable, Equatable {
    enum Kind: String, Codable {
        case standbyStart = "待机开始", standbyEnd = "待机结束", killed = "被系统结束或划掉", lost = "掉线"
        case pipOn = "画中画开始", pipOff = "画中画停止", interrupted = "被打断"
        case heard = "开麦请求至收到首个非零音频包", closed = "关麦", failed = "失败"
        case legacyEstimate = "开麦到首声"
    }

    let time: Date
    let kind: Kind
    let state: PiPRecordingState
    var ms: Int?

    func line(in zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "MM-dd HH:mm:ss"
        var parts = [format.string(from: time), kind == .legacyEstimate ? "旧版首声估算" : kind.rawValue]
        if let ms { parts.append("\(ms) 毫秒") }
        parts.append("线路 \(state.route.isEmpty ? "无" : state.route)")
        parts.append("电量 \(state.battery.map { "\($0)%" } ?? "未知")")
        return parts.joined(separator: " | ")
    }
}

/// Stays on this device. Never holds text or sound.
@MainActor final class PiPRecordingLog: ObservableObject {
    static let limit = 500
    // Keep existing on-device diagnostics readable across updates.
    private static let key = "pipTrialLog", beatKey = "pipTrialLastBeat"
    @Published private(set) var records: [RecordingDiagnostic]
    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        records = store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([RecordingDiagnostic].self, from: $0) } ?? []
        // The last process never ended its standby, so it was killed after its last sign of life.
        if let last = store.object(forKey: Self.beatKey) as? Date {
            add(RecordingDiagnostic(time: last, kind: .killed, state: records.last?.state ?? PiPRecordingState()))
            endStandby()
        }
    }

    var text: String { records.map { $0.line() }.joined(separator: "\n") }

    func add(_ record: RecordingDiagnostic) {
        records = Array((records + [record]).suffix(Self.limit))
        store.set(try? JSONEncoder().encode(records), forKey: Self.key)
    }

    func beat(at time: Date = Date()) { store.set(time, forKey: Self.beatKey) }
    func endStandby() { store.removeObject(forKey: Self.beatKey) }

    func clear() {
        records = []
        store.removeObject(forKey: Self.key)
    }
}

/// Sound of one recording. The audio thread appends, the main actor reads. Times are uptime in ns.
final class PiPRecordingCapture: @unchecked Sendable {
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

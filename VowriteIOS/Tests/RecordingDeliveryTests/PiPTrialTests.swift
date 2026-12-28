import XCTest
@testable import RecordingDelivery

/// Offline: a fake microphone and a fake clock. Picture in Picture and the real microphone need a device.
@MainActor final class PiPRecordingTests: XCTestCase {
    private nonisolated static let second: UInt64 = 1_000_000_000

    private final class FakeMic: PiPRecordingMic {
        var state = PiPRecordingState(battery: 80, route: "In>Out")
        var refusal: NSError?
        var calls: [String] = []
        func open(into capture: PiPRecordingCapture) throws {
            calls.append("open")
            if let refusal { throw refusal }
        }
        func close() { calls.append("close") }
    }

    private final class Clock { var now = 100 * PiPRecordingTests.second }

    private let suite = UUID().uuidString
    private let mic = FakeMic()
    private let clock = Clock()
    private lazy var store = UserDefaults(suiteName: suite)!
    private lazy var core = PiPRecordingCore(mic: mic, log: PiPRecordingLog(store: store), now: { [clock] in clock.now })
    private var kinds: [RecordingDiagnostic.Kind] { core.log.records.map(\.kind) }

    override func tearDown() async throws { store.removePersistentDomain(forName: suite) }

    private func pass(_ seconds: Double) { clock.now += UInt64((seconds * Double(Self.second)).rounded()) }

    /// 0.1 s at 16 kHz that ends now.
    private func hear(_ capture: PiPRecordingCapture?, silentSamples: Int = 0, level: Float = 0.5) {
        let samples = (0..<1_600).map { $0 < silentSamples ? 0 : ($0.isMultiple(of: 2) ? level : -level) }
        samples.withUnsafeBufferPointer {
            capture?.append($0, rate: 16_000, start: clock.now - Self.second / 10, now: clock.now)
        }
    }

    // MARK: - When the keyboard may use the app

    func testReadyOnlyWithPictureInPictureOrInForeground() {
        XCTAssertTrue(PiPRecordingGate(pip: false, foreground: true).ready(now: 0, busy: false))
        XCTAssertTrue(PiPRecordingGate(pip: true, foreground: false).ready(now: 0, busy: false))
        XCTAssertFalse(PiPRecordingGate(pip: false, foreground: false).ready(now: 0, busy: false))
        XCTAssertFalse(PiPRecordingGate(pip: true, foreground: true, blocked: true).ready(now: 0, busy: false))
        XCTAssertTrue(PiPRecordingGate(pip: false, foreground: false, blocked: true).ready(now: 0, busy: true))
    }

    func testOnlyActivePiPKeepsProcessingAfterExpiration() {
        var gate = PiPRecordingGate(foreground: false, leftAt: 0)
        XCTAssertTrue(gate.ready(now: 1, busy: true))
        XCTAssertFalse(gate.canOutlastBackgroundTask)
        gate.pip = true
        XCTAssertTrue(gate.canOutlastBackgroundTask)
    }

    func testLeavingTheAppIsToleratedForTwoSeconds() {
        let gate = PiPRecordingGate(pip: false, foreground: false, leftAt: 10 * Self.second)
        XCTAssertTrue(gate.ready(now: 12 * Self.second - 1, busy: false))
        XCTAssertFalse(gate.ready(now: 12 * Self.second, busy: false))
    }

    func testFreshInstallAndUnknownDurationsDefaultToAlways() {
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .always)
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .always)
        store.set(999, forKey: "bgServiceDuration")
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .always)
        store.removeObject(forKey: "bgServiceDuration")
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .always)
    }

    func testUpgradeResetsOldTimerOnceThenKeepsNewSelectionAcrossLaunches() throws {
        store.set(300, forKey: "bgServiceDuration")
        store.set(100, forKey: "bgServiceActivatedAt")
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .always)
        XCTAssertNil(store.object(forKey: "bgServiceActivatedAt"))
        XCTAssertEqual(store.object(forKey: "bgServiceDuration") as? Int, 0)
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .always)

        store.set(300, forKey: "bgServiceDuration")
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(BGServiceDuration.fiveMinutes.deadline(in: store, now: start), start + 300)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        let saved = BGServiceDuration.persisted(in: reopened)
        XCTAssertEqual(saved, .fiveMinutes)
        XCTAssertEqual(saved.deadline(in: reopened, now: start + 90), start + 300)
        XCTAssertEqual(BGServiceDuration.persisted(in: store), .fiveMinutes)
    }

    func testStandbyResumesItsDeadlineAndAlwaysClearsIt() {
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(BGServiceDuration.oneMinute.deadline(in: store, now: start), start + 60)
        XCTAssertEqual(BGServiceDuration.oneMinute.deadline(in: store, now: start + 80), start + 60)
        XCTAssertNil(BGServiceDuration.always.deadline(in: store))
        XCTAssertEqual(BGServiceDuration.tenMinutes.deadline(in: store, now: start + 90), start + 690)
    }

    func testStandbyAloneNeverOpensInput() {
        core.standby(true)
        core.beat()
        core.standby(false)
        XCTAssertTrue(mic.calls.isEmpty)
    }

    func testExpandAndStartFailureShareOneRebuildPerReturn() {
        var gate = PiPRecordingGate(foreground: false)
        XCTAssertFalse(gate.consumeRebuild())
        gate.returned()
        XCTAssertTrue(gate.consumeRebuild())
        XCTAssertFalse(gate.consumeRebuild())
        gate.returned()
        XCTAssertTrue(gate.consumeRebuild())
    }

    func testRouteChangeAllowsOnlyFiveAttemptsAndNoneDuringInterruption() {
        var gate = PiPRecordingGate()
        for attempts in 0..<5 { XCTAssertTrue(gate.canRestart(attempts: attempts)) }
        XCTAssertFalse(gate.canRestart(attempts: 5))
        gate.blocked = true
        XCTAssertFalse(gate.canRestart(attempts: 1))
    }

    func testLateEngineChangeCannotRestartAfterCloseOrReplacement() {
        let engine = NSObject(), run = UUID()
        let notice = EngineRecovery(generation: run, engine: ObjectIdentifier(engine))
        XCTAssertFalse(notice.canRetry(generation: run, engine: nil, active: true))
        XCTAssertFalse(notice.canRetry(generation: UUID(), engine: engine, active: true))
    }

    // MARK: - Opening and closing

    func testEveryOpenIsClosedOnceAndCanBeOpenedAgain() throws {
        for _ in 0..<2 {
            try core.openMic()
            try core.openMic() // Already open.
            XCTAssertNotNil(core.closeMic())
            XCTAssertNil(core.closeMic())
        }
        XCTAssertEqual(mic.calls, ["open", "close", "open", "close"])
        XCTAssertEqual(kinds, [.closed, .closed])
        XCTAssertEqual(core.tick(), .idle)
    }

    func testRefusedMicrophoneIsClosedLoggedAndBlocksTheNextTap() {
        core.gate.pip = true
        mic.refusal = NSError(domain: "test", code: 561_145_187)
        XCTAssertThrowsError(try core.openMic())
        XCTAssertNil(core.capture)
        XCTAssertEqual(mic.calls, ["open", "close"])
        XCTAssertEqual(kinds, [.failed])
        XCTAssertFalse(core.ready(busy: false))
    }

    func testFirstSoundOnceAtBufferReceiptBeforePolling() throws {
        try core.openMic()
        var signals = 0
        hear(core.capture, level: 0.000001) // Zero when converted to PCM.
        XCTAssertEqual(core.tick { signals += 1 }, .preparing)
        XCTAssertEqual(signals, 0)
        pass(0.3)
        hear(core.capture, silentSamples: 800) // The first sound is 50 ms before now.
        pass(0.05)
        XCTAssertEqual(core.tick { signals += 1 }, .listening)
        XCTAssertEqual(core.tick { signals += 1 }, .listening)
        XCTAssertEqual(signals, 1)
        let stop = clock.now
        pass(0.12)
        _ = core.closeMic(since: stop)
        XCTAssertEqual(kinds, [.heard, .closed])
        XCTAssertEqual(core.log.records.map(\.ms), [300, 120])
    }

    func testOnlyZerosForTwoSecondsIsAFailureAndBlocks() throws {
        core.gate.pip = true
        try core.openMic()
        pass(1.9)
        hear(core.capture, silentSamples: 1_600)
        XCTAssertEqual(core.tick { XCTFail() }, .preparing)
        pass(0.1)
        XCTAssertEqual(core.tick { XCTFail() }, .silent)
        XCTAssertEqual(kinds, [.failed])
        XCTAssertFalse(core.ready(busy: false))
    }

    func testLostMicrophoneEndsTheRecordingAndKeepsTheSpeech() throws {
        try core.openMic()
        pass(0.1)
        hear(core.capture)
        pass(1.9)
        XCTAssertEqual(core.tick(), .listening)
        pass(0.1)
        XCTAssertEqual(core.tick(), .ended)
        let audio = try XCTUnwrap(core.closeMic()?.take(before: clock.now))
        XCTAssertEqual(audio.duration, 0.1, accuracy: 0.001)
    }

    // MARK: - Captured sound

    func testCaptureKeepsNothingAfterItWasTaken() throws {
        let capture = PiPRecordingCapture(opened: clock.now)
        hear(capture)
        XCTAssertTrue(capture.covers(clock.now))
        XCTAssertFalse(capture.covers(clock.now + 1))
        let audio = try XCTUnwrap(capture.take(before: clock.now))
        hear(capture)
        XCTAssertEqual(audio.duration, 0.1, accuracy: 0.001)
        XCTAssertNil(capture.take(before: clock.now))
    }

    func testInaudibleOrTooLateSoundIsNotUsed() {
        let quiet = PiPRecordingCapture(opened: clock.now), late = PiPRecordingCapture(opened: clock.now)
        hear(quiet, level: 0.005)
        hear(late)
        XCTAssertNil(quiet.take(before: clock.now))
        XCTAssertNil(late.take(before: clock.now - Self.second))
    }

    func testFullCaptureEnds() {
        let capture = PiPRecordingCapture(opened: clock.now, maxDuration: 0.1)
        hear(capture)
        XCTAssertTrue(capture.isFull)
    }

    // MARK: - Log

    func testRecordLine() {
        let time = Date(timeIntervalSince1970: 0)
        let full = RecordingDiagnostic(time: time, kind: .failed, state: mic.state, ms: 12)
        XCTAssertEqual(full.line(in: .gmt), "01-01 00:00:00 | 失败 | 12 毫秒 | 线路 In>Out | 电量 80%")
        let empty = RecordingDiagnostic(time: time, kind: .standbyStart, state: PiPRecordingState())
        XCTAssertEqual(empty.line(in: .gmt), "01-01 00:00:00 | 待机开始 | 线路 无 | 电量 未知")
    }

    func testOnlyALongGapCountsAsSuspended() {
        core.standby(true)
        pass(5.9)
        core.beat()
        pass(6)
        core.beat()
        core.standby(false)
        XCTAssertEqual(kinds, [.standbyStart, .lost, .standbyEnd])
        XCTAssertEqual(core.log.records[1].ms, 6_000)
        XCTAssertEqual(PiPRecordingLog(store: store).records, core.log.records) // Ended properly, and stored.
    }

    func testKilledStandbyIsReportedOnceAtTheNextLaunch() {
        core.standby(true)
        XCTAssertEqual(PiPRecordingLog(store: store).records.map(\.kind), [.standbyStart, .killed])
        XCTAssertEqual(PiPRecordingLog(store: store).records.map(\.kind), [.standbyStart, .killed])
    }

    func testLogIsLimitedAndCanBeCleared() {
        for _ in 0..<(PiPRecordingLog.limit + 5) { core.note(.pipOn) }
        XCTAssertEqual(core.log.records.count, PiPRecordingLog.limit)
        core.log.clear()
        XCTAssertTrue(PiPRecordingLog(store: store).records.isEmpty)
        XCTAssertEqual(core.log.text, "")
    }
}

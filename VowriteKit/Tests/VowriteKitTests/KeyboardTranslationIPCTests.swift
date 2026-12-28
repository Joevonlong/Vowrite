import XCTest
@testable import VowriteKit

/// The microphone gesture without a screen: movement in points, up is negative.
final class MicPressTests: XCTestCase {
    /// `heldAfter` is how many movements come before the hold delay ends. nil: the finger lifts earlier.
    private func press(_ moves: [CGFloat], heldAfter: Int? = nil) -> MicPress {
        var press = MicPress()
        for (index, y) in moves.enumerated() {
            if index == heldAfter { _ = press.hold() }
            _ = press.move(to: y)
        }
        if heldAfter == moves.count { _ = press.hold() }
        return press
    }

    private func release(_ press: MicPress) -> [MicPress.Release] {
        [press.release(heardSpeech: false), press.release(heardSpeech: true)]
    }

    func testTapDictatesAndAQuickSwipeDownDoesNothing() {
        XCTAssertEqual(release(press([])), [.dictate, .dictate])
        XCTAssertEqual(release(press([-10, 16, 0])), [.dictate, .dictate])
        XCTAssertEqual(release(press([17])), [.nothing, .nothing])
        XCTAssertEqual(release(press([40, 0])), [.nothing, .nothing], "Coming back does not turn a swipe into a tap")
    }

    func testHoldStartsOnceByTimeOrByMovingUp() {
        var timed = MicPress()
        XCTAssertFalse(timed.move(to: -10))
        XCTAssertTrue(timed.hold())
        XCTAssertFalse(timed.hold())
        XCTAssertFalse(timed.move(to: -30))

        var lifted = MicPress()
        XCTAssertTrue(lifted.move(to: -11))
        XCTAssertFalse(lifted.hold(), "The delay ends after the finger already moved")
        XCTAssertTrue(lifted.isHolding)
    }

    func testCenterCancelsEvenWhilePreparingOrAfterReturningFromUp() {
        XCTAssertEqual(release(press([], heldAfter: 0)), [.cancel, .cancel])
        XCTAssertEqual(release(press([-55, 63], heldAfter: 0)), [.cancel, .cancel])
        XCTAssertEqual(release(press([-80, 0])), [.cancel, .cancel])
        XCTAssertEqual(release(press([30], heldAfter: 1)), [.cancel, .cancel])
    }

    func testUpTranslatesOnlyAfterSpeech() {
        XCTAssertEqual(release(press([-56], heldAfter: 0)), [.keepListening, .translate])
        XCTAssertEqual(release(press([-20, -200])), [.keepListening, .translate], "Early lift, no delay needed")
    }

    func testDownCancelsWithOrWithoutSpeech() {
        XCTAssertEqual(release(press([64], heldAfter: 0)), [.cancel, .cancel])
        XCTAssertEqual(release(press([-80, 90], heldAfter: 0)), [.cancel, .cancel], "Straight from the top")
        XCTAssertEqual(release(press([90], heldAfter: 1)), [.cancel, .cancel], "Already below when the delay ends")
    }

    func testZonesAreEasierToKeepThanToEnter() {
        let cases: [([CGFloat], MicPress.Zone)] = [
            ([-55], .center), ([-56], .up), ([-56, -40], .up), ([-56, -39], .center), ([-56, -39, -55], .center),
            ([63], .center), ([64], .down), ([64, 48], .down), ([64, 47], .center), ([64, 47, 63], .center),
            ([64, -56], .up), ([-56, 64], .down)
        ]
        for (moves, zone) in cases { XCTAssertEqual(press(moves, heldAfter: 0).zone, zone, "\(moves)") }
    }

    func testProgressFollowsTheFingerInSmallSteps() {
        XCTAssertEqual(press([0], heldAfter: 0).upProgress, 0)
        XCTAssertEqual(press([50], heldAfter: 0).upProgress, 0)
        XCTAssertEqual(press([-28], heldAfter: 0).upProgress, 0.5, accuracy: 0.03)
        XCTAssertEqual(press([-300], heldAfter: 0).upProgress, 1)
        XCTAssertEqual(press([-30], heldAfter: 0), press([-31], heldAfter: 0), "Equal values do not redraw")
    }

    func testFinishButtonCancelsOnlyWhenPulledDown() {
        for y: CGFloat in [0, -200, 48] { XCTAssertFalse(MicPress.finishCancels(at: y)) }
        XCTAssertTrue(MicPress.finishCancels(at: 49))
    }

    func testFinishIgnoresDoubleTapOnlyDuringAppStartup() {
        XCTAssertEqual(MicPress.finishAction(cancels: false, appElapsed: .zero), .ignore)
        XCTAssertEqual(MicPress.finishAction(cancels: false, appElapsed: .milliseconds(499)), .ignore)
        XCTAssertEqual(MicPress.finishAction(cancels: false, appElapsed: .milliseconds(500)), .finish)
        XCTAssertEqual(MicPress.finishAction(cancels: false, appElapsed: nil), .finish)
    }

    func testEarlyFinishPressCanStillSlideToCancel() {
        let cancels = MicPress.finishCancels(at: 64)
        XCTAssertEqual(MicPress.finishAction(cancels: cancels, appElapsed: .milliseconds(100)), .cancel)
    }

    func testColumnsFitEveryWidth() throws {
        for width: CGFloat in [320, 393, 466, 599] { XCTAssertNil(KeyboardColumns.widths(for: width)) }
        for width: CGFloat in [600, 669, 852, 951, 1_200] {
            let columns = try XCTUnwrap(KeyboardColumns.widths(for: width))
            XCTAssertEqual(columns.side + 16 + columns.main, width)
            XCTAssertGreaterThanOrEqual(columns.side, 200)
            XCTAssertGreaterThanOrEqual(columns.main, 370, "The arc is 370 wide")
        }
        XCTAssertEqual(try XCTUnwrap(KeyboardColumns.widths(for: 669)).side, 243)
    }
}

/// Two in-process endpoints. No UIKit, microphone, real app group or provider.
final class KeyboardTranslationIPCTests: XCTestCase {
    private typealias Mailbox = RecordingMailbox
    private final class Suite: UserDefaults {
        var afterSet: (() -> Void)?
        override func set(_ value: Any?, forKey key: String) {
            super.set(value, forKey: key)
            afterSet?()
        }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_000_000)
    }

    @MainActor private func withEndpoints(
        _ body: (Mailbox, Mailbox, Suite, Clock) throws -> Void
    ) throws {
        let suite = "KeyboardTranslationIPCTests." + UUID().uuidString
        let store = try XCTUnwrap(Suite(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let keyboard = try XCTUnwrap(UserDefaults(suiteName: suite))
        let clock = Clock()
        try body(Mailbox(role: .service, defaults: store, now: { clock.now }),
                 Mailbox(role: .keyboard, defaults: keyboard, now: { clock.now }), store, clock)
    }

    @MainActor func testBothPublicationOrdersAndWaitingForAcknowledgment() async throws {
        try withEndpoints { service, keyboard, store, _ in
            store.set("Old", forKey: "bg_ipc_payload")
            store.set("error", forKey: "bg_recording_state")
            enum Timing: CaseIterable { case beforeStart, duringProcessing, afterCompletion }
            for timing in Timing.allCases {
                let a = keyboard.request(.selectedTranslation)
                XCTAssertTrue(service.begin(a))
                let b = keyboard.request(.oneShotTranslation)
                XCTAssertNotEqual(a.id, b.id)
                XCTAssertFalse(keyboard.hasStarted(b))
                XCTAssertNil(keyboard.claim(b, targetMatches: true))
                if timing == .beforeStart {
                    XCTAssertEqual(service.publish(.failure("Late"), from: a), .error("Late"))
                    XCTAssertNil(keyboard.claim(a, targetMatches: true))
                }
                XCTAssertTrue(service.begin(b))
                XCTAssertTrue(keyboard.hasStarted(b))
                if timing == .duringProcessing {
                    guard case .error? = service.publish(.empty, from: a) else { return XCTFail() }
                    XCTAssertNil(keyboard.claim(b, targetMatches: true))
                }
                XCTAssertEqual(service.publish(.translated("B"), from: b), .done("B", warning: nil))
                if timing == .afterCompletion {
                    XCTAssertEqual(service.publish(.translated("A"), from: a), .done("A", warning: nil))
                }
                XCTAssertNil(service.publish(.empty, from: a))
                XCTAssertNil(service.publish(.cancelled, from: a))
                XCTAssertNil(keyboard.claim(a, targetMatches: true))
                XCTAssertFalse(keyboard.cancel(a))
                XCTAssertNil(keyboard.claim(b, targetMatches: false))
                XCTAssertEqual(keyboard.claim(b, targetMatches: true), .done("B", warning: nil))
                XCTAssertNil(keyboard.claim(b, targetMatches: true))
            }
            XCTAssertEqual(store.string(forKey: "bg_ipc_payload"), "Old")
            XCTAssertEqual(store.string(forKey: "bg_recording_state"), "error")
        }
    }

    @MainActor func testTransportPreservesTheIntentBoundAtStart() async throws {
        try withEndpoints { service, keyboard, _, _ in
            let source = keyboard.request(.selectedTranslation)
            let data = try JSONEncoder().encode(source)
            let received = try JSONDecoder().decode(Mailbox.Source.self, from: data)
            XCTAssertTrue(service.begin(received))
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            json["intent"] = "dictation"
            let changed = try JSONDecoder().decode(Mailbox.Source.self, from: JSONSerialization.data(withJSONObject: json))
            XCTAssertNil(service.publish(.transcript("Wrong intent"), from: changed))
            XCTAssertNotNil(service.publish(.translated("Right intent"), from: received))
            XCTAssertEqual(keyboard.claim(source, targetMatches: true), .done("Right intent", warning: nil))
        }
    }

    @MainActor func testClaimDuringWriteDoesNotChangeGenerationOrCountTwice() async throws {
        try withEndpoints { service, keyboard, store, clock in
            let source = keyboard.request(.dictation)
            XCTAssertTrue(service.begin(source))
            XCTAssertFalse(service.begin(source))
            let expected = Mailbox.Payload.done("Original", warning: "Polish failed")
            store.afterSet = {
                store.afterSet = nil
                XCTAssertEqual(keyboard.claim(source, targetMatches: true), expected)
                XCTAssertTrue(keyboard.insertionRequested(for: source))
                _ = keyboard.request(.dictation)
            }
            XCTAssertEqual(service.publish(.fallback("Original", warning: "Polish failed"), from: source), expected)
            XCTAssertNil(service.publish(.failure("Duplicate"), from: source))
            var booked: [UUID] = []
            service.account { booked.append($0) }
            XCTAssertEqual(booked, [source.id])
            XCTAssertFalse(service.begin(source))
            XCTAssertNil(service.publish(.transcript("Duplicate"), from: source))
            let restart = Mailbox(role: .service, defaults: store, now: { clock.now })
            restart.account { _ in XCTFail("Already counted") }
            XCTAssertFalse(keyboard.insertionRequested(for: source))
        }
    }

    @MainActor func testBothInterruptionsNeverReplayOrCount() async throws {
        try withEndpoints { service, keyboard, store, clock in
            var simulatedCalls = 0
            for returnedFromInsert in [false, true] {
                let source = keyboard.request(.dictation)
                XCTAssertTrue(service.begin(source))
                XCTAssertFalse(keyboard.insertionRequested(for: source))
                XCTAssertNotNil(service.publish(.transcript("Text"), from: source))
                XCTAssertNotNil(keyboard.claim(source, targetMatches: true))
                if returnedFromInsert { simulatedCalls += 1 }
                let restart = Mailbox(role: .keyboard, defaults: store, now: { clock.now })
                XCTAssertNil(restart.claim(source, targetMatches: true))
                XCTAssertFalse(restart.insertionRequested(for: source))
                service.account { _ in XCTFail("Missing insertion receipt") }
            }
            XCTAssertEqual(simulatedCalls, 1)
        }
    }

    @MainActor func testCancellationAndFirstTerminalWin() async throws {
        try withEndpoints { service, keyboard, _, _ in
            let a = keyboard.request(.dictation)
            XCTAssertNil(service.publish(.transcript("Premature"), from: a))
            XCTAssertTrue(service.begin(a))
            XCTAssertEqual(service.publish(.cancelled, from: a), .cancelled)
            XCTAssertNil(service.publish(.transcript("Late"), from: a))
            XCTAssertEqual(keyboard.claim(a, targetMatches: true), .cancelled)
            XCTAssertFalse(keyboard.insertionRequested(for: a))
            let b = keyboard.request(.dictation)
            XCTAssertTrue(service.begin(b))
            XCTAssertTrue(keyboard.cancel(b))
            XCTAssertNotNil(service.publish(.transcript("In flight"), from: b))
            XCTAssertNil(keyboard.claim(b, targetMatches: true))
            XCTAssertFalse(keyboard.insertionRequested(for: b))
            service.account { _ in XCTFail("Cancelled") }
        }
    }

    @MainActor func testExpiryBeforeCleanupAndIndependentRetention() async throws {
        try withEndpoints { service, keyboard, store, clock in
            let a = keyboard.request(.dictation)
            XCTAssertTrue(service.begin(a))
            XCTAssertNotNil(service.publish(.transcript("Private test text"), from: a))
            XCTAssertNotNil(keyboard.claim(a, targetMatches: true))
            XCTAssertTrue(keyboard.insertionRequested(for: a))
            let b = keyboard.request(.dictation)
            XCTAssertTrue(service.begin(b))
            clock.now.addTimeInterval(60)
            XCTAssertNotNil(service.publish(.transcript("Unclaimed"), from: b))
            clock.now.addTimeInterval(300)
            XCTAssertNil(keyboard.claim(b, targetMatches: true))
            func keys(_ prefix: String) -> [String] {
                store.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }
            }
            XCTAssertEqual(keys("vw2.output.").count, 2)
            let restart = Mailbox(role: .service, defaults: store, now: { clock.now })
            XCTAssertTrue(keys("vw2.output.").isEmpty)
            var ids: [UUID] = []
            restart.account { ids.append($0) }
            XCTAssertEqual(ids, [a.id])
            let receipt = try XCTUnwrap(keys("vw2.receipt.").first)
            let data = try XCTUnwrap(store.data(forKey: receipt))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(json.keys), ["id", "state", "time"])
            clock.now.addTimeInterval(86_400 - 360)
            restart.account { _ in XCTFail("Expired receipt") }
            XCTAssertNotNil(store.data(forKey: receipt))
            _ = Mailbox(role: .keyboard, defaults: store, now: { clock.now })
            XCTAssertNil(store.data(forKey: receipt))
        }
    }

    @MainActor func testNextOperationPurgesOnlyOwnedKeysAndNeverBooksExpiredReceipt() async throws {
        try withEndpoints { service, keyboard, store, clock in
            let a = keyboard.request(.dictation)
            XCTAssertTrue(service.begin(a))
            XCTAssertNotNil(service.publish(.transcript("Test"), from: a))
            clock.now.addTimeInterval(299)
            XCTAssertNotNil(keyboard.claim(a, targetMatches: true))
            XCTAssertTrue(keyboard.insertionRequested(for: a))
            clock.now.addTimeInterval(86_400)
            service.account { _ in XCTFail("Unseen but expired receipt") }
            let key = "vw2.receipt." + a.id.uuidString
            XCTAssertNotNil(store.data(forKey: key))
            XCTAssertNil(store.data(forKey: "vw2.output." + a.id.uuidString))
            _ = keyboard.request(.dictation)
            XCTAssertNil(store.data(forKey: key))
            XCTAssertFalse(service.begin(a))
        }
    }

    @MainActor func testTranslationFailuresNeverInsertRawText() async throws {
        try withEndpoints { service, keyboard, _, _ in
            let failures: [Mailbox.Outcome] = [.missingConfiguration, .failure("Offline"), .empty,
                                               .translated(" \n "), .transcript("明天见"), .fallback("明天见", warning: "Failed")]
            for intent in [Mailbox.Intent.oneShotTranslation, .selectedTranslation] {
                for outcome in failures {
                    let source = keyboard.request(intent)
                    XCTAssertTrue(service.begin(source))
                    guard case .error? = service.publish(outcome, from: source) else { return XCTFail() }
                    XCTAssertNil(service.publish(.translated("Late"), from: source))
                    guard case .error? = keyboard.claim(source, targetMatches: true) else { return XCTFail() }
                    XCTAssertNil(keyboard.claim(source, targetMatches: true))
                    XCTAssertFalse(keyboard.insertionRequested(for: source))
                }
            }
        }
    }

    @MainActor func testFourTranslationDirectionsAndUnchangedNameAreConsumableOnce() async throws {
        let cases = [
            ("zh", "de", "Bis morgen!"), ("de", "zh", "明天见！"),
            ("zh", "en", "See you tomorrow!"), ("en", "zh", "明天见！"),
            ("zh", "en", "Vowrite")
        ]
        try withEndpoints { service, keyboard, _, _ in
            for (source, target, translated) in cases {
                let origin = keyboard.request(.selectedTranslation)
                XCTAssertTrue(service.begin(origin))
                let result = Mailbox.Payload.done(translated, warning: nil)
                XCTAssertEqual(service.publish(.translated(translated), from: origin), result)
                XCTAssertNil(service.publish(.fallback("Duplicate", warning: "Duplicate warning"), from: origin))
                XCTAssertEqual(keyboard.claim(origin, targetMatches: true), result, "\(source) → \(target)")
                XCTAssertNil(keyboard.claim(origin, targetMatches: true))
                XCTAssertTrue(keyboard.insertionRequested(for: origin))
                XCTAssertFalse(keyboard.insertionRequested(for: origin))
            }
        }
    }
}

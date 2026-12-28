import XCTest
@testable import VowriteKit

final class KeyboardMicStartTests: XCTestCase {
    private let id = UUID()

    func testPreparingFinishUsesTouchDownTimeAndAllowsExplicitCancel() {
        let early = Duration.milliseconds(499)
        XCTAssertEqual(MicPress.finishAction(cancels: false, appElapsed: early), .ignore)
        XCTAssertEqual(MicPress.finishAction(cancels: false, appElapsed: .milliseconds(500)), .finish)
        XCTAssertEqual(MicPress.finishAction(cancels: true, appElapsed: early), .cancel)
    }

    func testReleaseWaitsForClosureOrDeadline() {
        var release = KeyboardMicStart.Release()
        XCTAssertFalse(release.ready(activeID: nil, confirmed: false, elapsed: .zero))
        XCTAssertFalse(release.ready(activeID: id.uuidString, confirmed: false, elapsed: .milliseconds(100)))
        XCTAssertTrue(release.ready(activeID: nil, confirmed: false, elapsed: .milliseconds(200)))
        release = KeyboardMicStart.Release()
        XCTAssertTrue(release.ready(activeID: nil, confirmed: true, elapsed: .zero))
        XCTAssertFalse(release.ready(activeID: nil, confirmed: false, elapsed: .milliseconds(299)))
        XCTAssertTrue(release.ready(activeID: id.uuidString, confirmed: false, elapsed: .milliseconds(300)))
    }

    func testOnlyMatchingInputStartsOnce() {
        var gate = KeyboardMicStart.waiting(id, allowDirect: true)
        gate.update(activeID: UUID().uuidString, elapsed: .milliseconds(2299), sameField: true, directAvailable: true)
        XCTAssertEqual(gate, .waiting(id, allowDirect: true))
        gate.update(activeID: id.uuidString, elapsed: .milliseconds(2300), sameField: true, directAvailable: true)
        XCTAssertEqual(gate, .listening)
        gate.update(activeID: nil, elapsed: .seconds(3), sameField: true, directAvailable: true)
        XCTAssertEqual(gate, .listening)
    }

    func testTimeoutAndLateSignals() {
        var gate = KeyboardMicStart.waiting(id, allowDirect: true)
        gate.update(activeID: UUID().uuidString, elapsed: .milliseconds(2300), sameField: true, directAvailable: true)
        XCTAssertEqual(gate, .retrying)
        gate.update(activeID: id.uuidString, elapsed: .seconds(3), sameField: true, directAvailable: true)
        XCTAssertEqual(gate, .retrying)
        gate.update(activeID: nil, elapsed: .seconds(4), sameField: true, directAvailable: unexpectedRetry())
        XCTAssertEqual(gate, .retrying)
    }

    private func unexpectedRetry() -> Bool {
        XCTFail("Should not consider a second retry")
        return false
    }

    func testFailureAndUnavailableRetry() {
        for allowed in [true, false] {
            for available in [true, false] {
                var gate = KeyboardMicStart.waiting(id, allowDirect: allowed)
                gate.update(activeID: nil, elapsed: .zero, failure: "Microphone unavailable",
                            sameField: true, directAvailable: available)
                XCTAssertEqual(gate, allowed && available ? .retrying : .failed)
            }
        }
    }

    func testReleaseCannotResumeAfterCancellationOrFieldChange() {
        var gate = KeyboardMicStart.retrying
        XCTAssertTrue(gate.continueRetry(sameField: true))
        XCTAssertFalse(gate.continueRetry(sameField: false))
        XCTAssertFalse(gate.continueRetry(sameField: true))
        gate = .retrying
        gate.cancel()
        XCTAssertFalse(gate.continueRetry(sameField: true))
    }

    func testStopBeforeAudioOrFailure() {
        var gate = KeyboardMicStart.waiting(id, allowDirect: true)
        gate.cancel()
        gate.update(activeID: id.uuidString, elapsed: .seconds(1), sameField: true, directAvailable: true)
        gate.update(activeID: nil, elapsed: .milliseconds(2300), failure: "Microphone unavailable",
                    sameField: true, directAvailable: true)
        XCTAssertEqual(gate, .cancelled)
    }

    func testChangedFieldPreventsEitherRetry() {
        for failure in [nil, "Microphone unavailable"] {
            var gate = KeyboardMicStart.waiting(id, allowDirect: true)
            gate.update(activeID: nil, elapsed: .milliseconds(2300), failure: failure, sameField: false, directAvailable: true)
            XCTAssertEqual(gate, .cancelled)
        }
    }

    @MainActor func testLateAppResultCannotBeClaimedAfterReplacement() async throws {
        let suite = "KeyboardMicStartTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keyboard = RecordingMailbox(role: .keyboard, defaults: defaults, now: Date.init)
        let service = RecordingMailbox(role: .service, defaults: defaults, now: Date.init)
        let old = keyboard.request(.oneShotTranslation)
        XCTAssertTrue(service.begin(old))
        XCTAssertTrue(keyboard.cancel(old))
        let next = keyboard.request(old.intent)
        XCTAssertNotEqual(old.id, next.id)
        XCTAssertEqual(next.intent, .oneShotTranslation)
        XCTAssertNotNil(service.publish(.translated("late"), from: old))
        XCTAssertNil(keyboard.claim(old, targetMatches: true))
        XCTAssertNil(keyboard.claim(next, targetMatches: true))
        XCTAssertTrue(keyboard.cancel(next))
    }
}

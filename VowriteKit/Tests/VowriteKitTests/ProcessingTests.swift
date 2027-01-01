import SwiftData
import XCTest
@testable import VowriteKit

final class ProcessingTests: XCTestCase {
    typealias Wait = DictationWait

    func testQuotaLimitMessage() {
        let error = VowriteError.limited(.quota, "STT API request failed (HTTP 429).")
        XCTAssertEqual(DictationEngine.processingMessage(error),
                       interfaceText("API 额度不足，请充值或换服务商", "API quota used up. Top up or switch provider."))
    }

    func testMinuteLimitMessage() {
        let error = VowriteError.limited(.minute, "STT API request failed (HTTP 429).")
        XCTAssertEqual(DictationEngine.processingMessage(error),
                       interfaceText("请求过于频繁，请稍后重试", "Too many requests. Try again later."))
    }

    func testProcessingMessageKeepsLegacyHints() {
        let legacy = VowriteError.apiError("insufficient_quota: private details")
        XCTAssertEqual(DictationEngine.processingMessage(legacy),
                       DictationEngine.processingMessage(VowriteError.limited(.quota, "HTTP 429")))
    }

    func testProcessingMessagePreservesCopyFailure() {
        let error = RetryRecording.CopyFailure()
        XCTAssertEqual(DictationEngine.processingMessage(error), error.localizedDescription)
    }

    func testProcessingMessagePreservesHTTPFailureAndRequestID() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid"))
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil,
                                                     headerFields: ["X-Request-ID": "req-123"]))
        let error = ProviderHTTPErrorPolicy.publicError(context: .sttRequest, response: response)
        XCTAssertTrue(error.localizedDescription.contains("HTTP 500"))
        XCTAssertTrue(error.localizedDescription.contains("req-123"))
        XCTAssertEqual(DictationEngine.processingMessage(error), error.localizedDescription)
    }

    func testProcessingMessageTruncatesOnlyBeyondEightyCharacters() {
        let text = String(repeating: "字", count: 80)
        XCTAssertEqual(DictationEngine.processingMessage(VowriteError.apiError(text)), text)
        XCTAssertEqual(DictationEngine.processingMessage(VowriteError.apiError(text + "!")), text + "...")
    }

    func testEscapeOwnershipIsStickyAcrossStagesAndResetsBetweenSessions() {
        for translation in [true, false] {
            var wait = Wait(translation: translation)
            XCTAssertTrue(wait.ownsEscape)
            wait.yieldEscape()
            wait.recognized("first")
            XCTAssertFalse(wait.ownsEscape)
            XCTAssertTrue(wait.busy)
            XCTAssertTrue(wait.handlesEscape(chord: true))
            wait.change(.cancelled)
            XCTAssertFalse(wait.handlesEscape(chord: true))
            XCTAssertFalse(wait.handlesEscape(chord: false))
            wait = Wait(translation: translation)
            XCTAssertEqual(wait.decision(.cancel, id: wait.id), .cancel)
            XCTAssertTrue(Wait(translation: translation).ownsEscape)
        }
    }

    func testTimeAndDoubleClickBoundaries() {
        var wait = Wait(translation: false)
        XCTAssertNil(wait.seconds(at: wait.start.advanced(by: .milliseconds(9999))))
        XCTAssertEqual(wait.seconds(at: wait.start.advanced(by: .seconds(10))), 10)
        XCTAssertEqual(wait.limit, 60)
        XCTAssertEqual(Wait(translation: false, duration: 600).limit, 180)
        XCTAssertEqual(wait.decision(.original, id: wait.id), .ignore)
        let old = wait.id
        wait.recognized("first")
        XCTAssertEqual(wait.limit, 60)
        XCTAssertEqual(wait.decision(.original, id: wait.id, at: wait.start.advanced(by: .milliseconds(499))), .ignore)
        XCTAssertEqual(wait.decision(.original, id: wait.id, at: wait.start.advanced(by: .milliseconds(500))), .original)
        XCTAssertEqual(wait.decision(.timeout, id: old), .ignore)
    }

    func testTimeoutAndRecovery() {
        for translation in [false, true] {
            var wait = Wait(translation: translation)
            XCTAssertEqual(wait.decision(.timeout, id: wait.id, at: wait.start + .milliseconds(59999)), .ignore)
            XCTAssertEqual(wait.decision(.timeout, id: wait.id, at: wait.start + .seconds(60)), .retryAudio)
            wait.recognized("source")
            XCTAssertEqual(wait.decision(.timeout, id: wait.id, at: wait.start + .seconds(60)), translation ? .retryTranslation : .original)
            if translation {
                XCTAssertEqual(wait.decision(.original, id: wait.id, at: wait.start.advanced(by: .seconds(5))), .ignore)
            }
            let old = wait.id
            wait.change(.cancelled)
            XCTAssertFalse(wait.busy)
            XCTAssertFalse(wait.ownsEscape)
            XCTAssertEqual(wait.decision(.cancel, id: old), .ignore)
            XCTAssertEqual(wait.decision(.timeout, id: old), .ignore)
            XCTAssertEqual(wait.decision(.original, id: wait.id, at: wait.start.advanced(by: .milliseconds(7999))), .original)
            XCTAssertEqual(wait.decision(.original, id: wait.id, at: wait.start.advanced(by: .seconds(8))), .ignore)
            XCTAssertFalse(wait.accepts(old))
            XCTAssertFalse(Wait(translation: translation).accepts(old))
        }
    }

    func testCardsOnlyAllowExplicitActions() {
        var wait = Wait(translation: true)
        wait.change(.cancelled)
        XCTAssertEqual(wait.decision(.original, id: wait.id), .ignore)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .retry)
        wait.change(.audioFailed)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .retry)
        wait.recognized("source")
        wait.change(.translationFailed)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .retry)
        XCTAssertEqual(wait.decision(.original, id: wait.id), .original)
        XCTAssertEqual(wait.decision(.here, id: wait.id), .ignore)
        wait.change(.permission)
        XCTAssertTrue(wait.card)
        XCTAssertEqual(wait.decision(.close, id: wait.id), .close)
        XCTAssertEqual(wait.decision(.here, id: wait.id), .ignore)
        wait.change(.moved)
        XCTAssertEqual(wait.decision(.here, id: wait.id), .here)
        XCTAssertEqual(wait.decision(.original, id: wait.id), .ignore)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .ignore)
        XCTAssertEqual(wait.decision(.cancel, id: wait.id), .ignore)
    }

    func testCallbacksFromEarlierStagesOrRecordingsAreRejected() {
        var wait = Wait(translation: false)
        let stt = wait.id
        XCTAssertTrue(wait.accepts(stt))
        wait.recognized("raw")
        let polish = wait.id
        XCTAssertFalse(wait.accepts(stt))
        XCTAssertTrue(wait.accepts(polish))
        XCTAssertEqual(wait.decision(.original, id: polish, at: wait.start + .seconds(1)), .original)
        wait.change(.inserted)
        for action in [Wait.Action.original, .cancel, .here, .timeout, .retry, .close] {
            XCTAssertEqual(wait.decision(action, id: polish, at: wait.start + .seconds(61)), .ignore)
        }
        XCTAssertFalse(wait.accepts(polish))
        XCTAssertEqual(wait.decision(.original, id: wait.id), .ignore)
        let toast = wait.id
        wait = Wait(translation: true)
        XCTAssertFalse(wait.accepts(polish))
        XCTAssertEqual(wait.decision(.close, id: toast), .ignore)
        XCTAssertEqual(wait.decision(.cancel, id: polish), .ignore)
    }

    func testLongAudioGraceIsLimitedToRecognition() {
        var wait = Wait(translation: false, duration: 240)
        XCTAssertEqual(wait.limit, 120)
        XCTAssertFalse(wait.expired(at: wait.start + .seconds(119)))
        XCTAssertTrue(wait.expired(at: wait.start + .seconds(120)))
        wait.recognized("done")
        XCTAssertNil(wait.seconds(at: wait.start))
        XCTAssertEqual(wait.limit, 60)
        XCTAssertTrue(wait.expired(at: wait.start + .seconds(60)))
    }

    func testOnlyAudioSurvivesDismissalOfRecognitionCancellation() {
        var wait = Wait(translation: true)
        let original = wait.id
        wait.change(.cancelled)
        XCTAssertFalse(wait.accepts(original))
        XCTAssertTrue(wait.canRetryAudio)
        wait.change(.retained)
        XCTAssertFalse(wait.busy)
        XCTAssertFalse(wait.ownsEscape)
        XCTAssertTrue(wait.canRetryAudio)
        XCTAssertEqual(wait.decision(.original, id: wait.id), .ignore)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .retry)
        wait.change(.audioTimeout)
        XCTAssertTrue(wait.canRetryAudio)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .retry)
    }

    func testTranslationFailurePersistsAndRetryCannotDeliverOldResults() {
        var wait = Wait(translation: true)
        wait.recognized("raw")
        let inFlight = wait.id
        wait.change(.translationFailed)
        XCTAssertFalse(wait.accepts(inFlight))
        XCTAssertFalse(wait.expired(at: wait.start + .seconds(1000)))
        XCTAssertEqual(wait.decision(.timeout, id: wait.id, at: wait.start + .seconds(1000)), .ignore)
        XCTAssertEqual(wait.decision(.retry, id: wait.id), .retry)
        let card = wait.id
        wait.recognized("raw")
        XCTAssertFalse(wait.accepts(inFlight))
        XCTAssertEqual(wait.decision(.original, id: card), .ignore)
        XCTAssertEqual(wait.decision(.retry, id: card), .ignore)
    }

    func testDismissalClockOnlyRunsForTransientFeedback() {
        var wait = Wait(translation: false)
        XCTAssertEqual(wait.delay, 60)
        wait.change(.cancelled)
        XCTAssertEqual(wait.delay, 8)
        wait.change(.inserted)
        XCTAssertEqual(wait.delay, 3)
        wait.change(.saved)
        XCTAssertEqual(wait.delay, 3)
        for phase in [Wait.Phase.moved, .audioFailed, .audioTimeout, .translationFailed, .retained] {
            wait.change(phase)
            XCTAssertNil(wait.delay)
            XCTAssertEqual(wait.decision(.close, id: wait.id), .close)
        }
    }

    func testFocusMatrix() {
        for first in [1, nil] {
            for last in [1, 2, nil] {
                for sameApp in [true, false] {
                    for sameWindow in [true, false] {
                        for clickOrTab in [true, false] {
                            let result = Wait.match(app: sameApp, window: (1, sameWindow ? 1 : 2),
                                                    field: (first, last), navigated: clickOrTab)
                            if !sameApp || !sameWindow { XCTAssertEqual(result, .unsafe) }
                            else if let first, let last { XCTAssertEqual(result, first == last ? .field : .unsafe) }
                            else { XCTAssertEqual(result, clickOrTab ? .unsafe : .window) }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(Wait.match(app: true, window: (1, nil), field: (nil, nil), navigated: false), .app)
        XCTAssertEqual(Wait.match(app: true, window: (nil, 1), field: (nil, nil), navigated: true), .unsafe)
    }

    @MainActor func testEnginePersistsTranslationOnFailureAndTimeoutThenUpdatesSameRow() throws {
        let store = try ModelContainer(for: DictationRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for timeout in [true, false] {
            for retry in [true, false] {
                let stub = OfflinePlatform()
                let engine = DictationEngine(textOutput: stub, permissions: stub, overlay: stub, feedback: stub)
                var records = [DictationRecord]()
                engine.onSessionRecord = {
                    if $0.modelContext == nil { store.mainContext.insert($0) }
                    records.append($0)
                }
                var wait = Wait(translation: true)
                wait.recognized("source")
                engine.beginWait(wait) { [weak engine] raw in
                    XCTAssertEqual(raw, "source")
                    engine?.saveRecord(raw, "translated", true)
                }
                if timeout { engine.act(.timeout, id: wait.id, at: wait.start + .seconds(60)) }
                else { engine.failStage() }
                XCTAssertEqual(engine.wait?.phase, .translationFailed)
                XCTAssertEqual(records.count, 1)
                XCTAssertEqual(records.first?.polishedText, "source")
                guard let card = engine.wait else { XCTFail(); return }
                if retry {
                    engine.act(.retry, id: card.id)
                    XCTAssertEqual(records.count, 2)
                    XCTAssertTrue(records.first === records.last)
                    XCTAssertEqual(records.first?.polishedText, "translated")
                    XCTAssertEqual(records.first?.wasTranslation, true)
                } else {
                    engine.act(.close, id: card.id)
                    XCTAssertNil(engine.wait)
                    XCTAssertEqual(records.count, 1)
                }
                XCTAssertEqual(records.first?.rawTranscript, "source")
            }
        }
    }

    @MainActor func testDeletedTranslationGetsFreshRecordForRetryOrOriginal() throws {
        for saveDeletion in [false, true] {
            for translated in [false, true] {
                let store = try ModelContainer(for: DictationRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                let context = store.mainContext
                let stub = OfflinePlatform()
                let engine = DictationEngine(textOutput: stub, permissions: stub, overlay: stub, feedback: stub)
                var saved: DictationRecord?
                engine.onSessionRecord = { saved = $0; context.insert($0) }
                engine.saveRecord("source", "source", false)
                try context.save()
                let old = try XCTUnwrap(saved)
                let oldID = old.id
                context.delete(old)
                if saveDeletion { try context.save() }
                let final = translated ? "translated" : "source"
                engine.saveRecord("source", final, translated)
                XCTAssertFalse(saved === old)
                XCTAssertNotEqual(saved?.id, oldID)
                try context.save()
                let rows = try context.fetch(FetchDescriptor<DictationRecord>())
                XCTAssertEqual(rows.map(\.polishedText), [final])
            }
        }
    }
}

private final class OfflinePlatform: InteractiveOutput, PermissionProvider, FeedbackProvider, OverlayProvider {
    var permissionMissing: Bool { false }
    func prepareForOutput() {}
    func output(text: String) async -> Bool { false }
    func insert(_ text: String, atCursor: Bool) -> Bool { XCTFail(); return false }
    nonisolated func hasMicrophoneAccess() -> Bool { false }
    nonisolated func requestMicrophoneAccess() async -> Bool { false }
    nonisolated func hasRequiredPermissions() -> Bool { false }
    nonisolated func playStartSound() {}
    nonisolated func playStopSound() {}
    nonisolated func playErrorSound() {}
    nonisolated func playSuccessSound() {}
    nonisolated func showRecording() {}
    nonisolated func showProcessing() {}
    nonisolated func hide() {}
    nonisolated func updateLevel(_ level: Float) {}
}

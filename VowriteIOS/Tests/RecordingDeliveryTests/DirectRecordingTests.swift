import AVFoundation
import XCTest
@testable import RecordingDelivery
@testable import VowriteKit

/// Offline: a fake microphone, a fake clock and fake STT. The web page itself needs a device.
final class DirectRecordingTests: XCTestCase {
    @MainActor private final class FakeMic: DirectMic {
        var onAudio: ((Data, Double) -> Void)?
        var onFailure: (() -> Void)?
        var opened = 0, beats = 0, closed = 0
        var holdsClose = false
        private var pending: (() -> Void)?

        func open() { opened += 1 }
        func keepAlive() { beats += 1 }
        func close(_ done: @escaping () -> Void) {
            closed += 1
            if holdsClose { pending = done } else { done() }
        }
        func confirmClosed() { pending?(); pending = nil }
    }

    @MainActor private final class Rig {
        let suite = UUID().uuidString
        let directory: URL
        let keyboard: RecordingMailbox
        let mic = FakeMic()
        let recording: DirectRecording
        var events: [DirectRecording.Event] = []
        var time: TimeInterval = 100

        init(_ mode: Mode = Mode.builtinModes[1], oneShot: Bool = false, maxDuration: TimeInterval = 300,
             exercise: VoiceSetup.Exercise? = nil,
             work: @escaping DirectRecording.Work = { _, _ in (.transcript("Hello"), "hello") }) throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let store = try XCTUnwrap(UserDefaults(suiteName: suite))
            exercise?.open(in: store)
            keyboard = RecordingMailbox(role: .keyboard, defaults: store, now: Date.init)
            let request = try XCTUnwrap(RecordingRequest.start(
                keyboard: keyboard, selected: mode, oneShot: oneShot, modes: Mode.builtinModes,
                aiEnabled: true, style: nil, globalLanguage: .auto
            ))
            var clock: () -> TimeInterval = { 0 }
            recording = DirectRecording(
                request: request, mic: mic, maxDuration: maxDuration, directory: directory,
                exerciseStore: store, now: { clock() }, work: work
            )
            clock = { [unowned self] in time }
            recording.onEvent = { [unowned self] in events.append($0) }
            recording.start()
        }

        var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] }

        func speak(_ samples: Int = 1_600) { mic.onAudio?(DirectRecordingTests.tone(samples), 16_000) }

        func pass(_ seconds: TimeInterval, serviceAlive: Bool = false) {
            time += seconds
            recording.tick(serviceAlive: serviceAlive)
        }

        func result() async throws -> DirectRecording.Result? {
            for _ in 0..<500 {
                if let result = recording.takeResult() { return result }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            return nil
        }

        func clean() {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static func data(_ samples: [Int16]) -> Data {
        samples.reduce(into: Data()) { data, sample in withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) } }
    }

    private static func tone(_ count: Int, rate: Double = 16_000) -> Data {
        data((0..<count).map { Int16(8_000 * sin(2 * .pi * 440 * Double($0 + 1) / rate)) })
    }

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: - Switch

    func testSwitchIsOnUntilTurnedOff() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        XCTAssertTrue(DirectRecordingSwitch.isOn(in: store))
        store.set(false, forKey: DirectRecordingSwitch.key)
        XCTAssertFalse(DirectRecordingSwitch.isOn(in: store))
        store.set(true, forKey: DirectRecordingSwitch.key)
        XCTAssertTrue(DirectRecordingSwitch.isOn(in: store))
    }

    func testMicrophoneAccessFollowsTheContainingApp() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        func allowed(_ own: AVAudioApplication.recordPermission) -> Bool {
            MicrophoneAccess.allowsKeyboard(own: own, appGranted: store.bool(forKey: MicrophoneAccess.key))
        }
        XCTAssertFalse(allowed(.undetermined), "Never asked: the containing app must ask first")
        XCTAssertTrue(allowed(.granted))
        XCTAssertFalse(allowed(.denied))
        MicrophoneAccess.publish(.granted, to: store)
        XCTAssertTrue(allowed(.undetermined), "The keyboard's own reading may lag behind")
        XCTAssertFalse(allowed(.denied))
        for withdrawn in [AVAudioApplication.recordPermission.denied, .undetermined] {
            MicrophoneAccess.publish(.granted, to: store)
            MicrophoneAccess.publish(withdrawn, to: store)
            XCTAssertFalse(allowed(.undetermined))
        }
    }

    // MARK: - Start and fallback

    @MainActor func testRecordingStartsWithTheFirstRealSound() async throws {
        let rig = try Rig()
        defer { rig.clean() }
        XCTAssertEqual(rig.mic.opened, 1)
        rig.mic.onAudio?(Data(count: 3_200), 16_000)
        rig.pass(1)
        XCTAssertEqual(rig.events, [], "Exact zeros are not sound")
        XCTAssertTrue(rig.recording.isOpening)
        rig.recording.stop()
        XCTAssertTrue(rig.recording.isOpening, "Nothing to stop yet")
        rig.speak()
        rig.speak()
        XCTAssertEqual(rig.events, [.recording])
        XCTAssertFalse(rig.recording.isOpening)
        XCTAssertEqual(rig.recording.duration, 0.2, accuracy: 0.001)
        XCTAssertGreaterThan(rig.recording.level, 0.1)
        XCTAssertGreaterThan(rig.mic.beats, 0)
        XCTAssertEqual(rig.files, [], "Memory only while recording")
    }

    @MainActor func testFallbackWaitsUntilTheMicrophoneIsOff() async throws {
        enum Cause: CaseIterable { case silence, failure, serviceAlive }
        for cause in Cause.allCases {
            let rig = try Rig()
            defer { rig.clean() }
            rig.mic.holdsClose = true
            rig.pass(1.9)
            XCTAssertEqual(rig.mic.closed, 0)
            switch cause {
            case .silence: rig.pass(0.2)
            case .failure: rig.mic.onFailure?()
            case .serviceAlive: rig.pass(0, serviceAlive: true)
            }
            XCTAssertEqual(rig.mic.closed, 1, "\(cause)")
            XCTAssertEqual(rig.events, [], "\(cause): the microphone may still be on")
            rig.speak()
            rig.pass(5)
            rig.mic.confirmClosed()
            XCTAssertEqual(rig.events, [.unavailable], "\(cause)")
            XCTAssertEqual(rig.mic.closed, 1)
            XCTAssertNil(rig.recording.takeResult())
        }
    }

    @MainActor func testTapsAreIgnoredUntilTheMicrophoneIsOff() async throws {
        XCTAssertTrue(DirectRecording.canStart(after: nil))
        for cancelled in [false, true] {
            let rig = try Rig()
            defer { rig.clean() }
            rig.mic.holdsClose = true
            XCTAssertFalse(DirectRecording.canStart(after: rig.recording), "Opening")
            if cancelled { rig.recording.cancel() } else { rig.pass(2.1) }
            XCTAssertFalse(DirectRecording.canStart(after: cancelled ? nil : rig.recording), "Closing")
            XCTAssertFalse(DirectRecording.canStart(after: nil), "The caller may have let go of it already")
            var atFallback: Bool?
            if !cancelled { rig.recording.onEvent = { rig.events.append($0); atFallback = DirectRecording.canStart(after: nil) } }
            rig.mic.confirmClosed()
            XCTAssertEqual(rig.events, cancelled ? [] : [.unavailable], "The fallback is not skipped")
            XCTAssertEqual(atFallback, cancelled ? nil : true)
            XCTAssertTrue(DirectRecording.canStart(after: nil))
            rig.recording.onEvent = nil
        }
    }

    // MARK: - Ending

    @MainActor func testLostMicrophoneStillUsesTheSpeech() async throws {
        for stalled in [true, false] {
            for audible in [true, false] {
                let rig = try Rig()
                defer { rig.clean() }
                if audible { rig.speak() } else { rig.mic.onAudio?(Self.data(Array(repeating: 20, count: 1_600)), 16_000) }
                if stalled { rig.pass(1.9); rig.pass(0.2) } else { rig.mic.onFailure?() }
                XCTAssertEqual(rig.events, [.recording, audible ? .processing : .interrupted])
                XCTAssertEqual(rig.mic.closed, 1)
                if audible {
                    let result = try await rig.result()
                    XCTAssertEqual(result?.payload, .done("Hello", warning: nil))
                    XCTAssertEqual(result?.record?.duration ?? 0, 0.1, accuracy: 0.001)
                }
                XCTAssertNil(rig.recording.takeResult())
                XCTAssertEqual(rig.files, [])
            }
        }
    }

    @MainActor func testExerciseReceivesMatchingResultOnceAndWaitsForInsertion() async throws {
        for oneShot in [false, true] {
            let exercise = VoiceSetup.Exercise(raw: !oneShot)
            let rig = try Rig(oneShot: oneShot, exercise: exercise) { _, _ in
                (oneShot ? .translated("Hello") : .transcript("Hello"), "hello")
            }
            defer { rig.clean() }
            let store = try XCTUnwrap(UserDefaults(suiteName: rig.suite))
            rig.speak()
            rig.recording.stop()
            rig.pass(0.21)
            let result = try await rig.result()
            XCTAssertEqual(result?.payload, .done("Hello", warning: nil))
            let stage = oneShot ? 1 : 0
            XCTAssertNil(exercise.consume(field: "", before: "", stage: stage, in: store))
            XCTAssertEqual(exercise.consume(field: "Hello", before: "", stage: stage, in: store),
                           oneShot ? "Hello" : "hello")
            XCTAssertNil(rig.recording.takeResult())
            XCTAssertNil(exercise.consume(field: "Hello", before: "", stage: stage, in: store))
        }
    }

    @MainActor func testExerciseIgnoresMismatchedOutcomeAndReplacedSession() async throws {
        for replace in [false, true] {
            let initial = VoiceSetup.Exercise(raw: false)
            let rig = try Rig(oneShot: !replace, exercise: initial)
            defer { rig.clean() }
            let store = try XCTUnwrap(UserDefaults(suiteName: rig.suite))
            let current = replace ? VoiceSetup.Exercise(raw: false) : initial
            if replace { current.open(in: store) }
            rig.speak()
            rig.recording.stop()
            rig.pass(0.21)
            let result = try await rig.result()
            XCTAssertNotNil(result)
            XCTAssertNil(store.object(forKey: "voiceSetup.receipt"))
        }
    }

    @MainActor func testReloadBeforeEditingAnotherModePreservesKeyboardTarget() throws {
        let manager = ModeManager.shared
        let store = VowriteStorage.defaults
        let key = StorageKeys.vowriteModes
        let previousData = store.object(forKey: key)
        let previousModes = manager.modes
        defer {
            manager.modes = previousModes
            store.set(previousData, forKey: key)
        }
        manager.modes = Mode.builtinModes
        var draft = try XCTUnwrap(manager.modes.first { !$0.isTranslation })
        draft.name = "Edited while away"
        var keyboardModes = manager.modes
        let index = try XCTUnwrap(keyboardModes.firstIndex { $0.isTranslation })
        keyboardModes[index].targetLanguage = "de"
        store.set(try JSONEncoder().encode(keyboardModes), forKey: key)
        XCTAssertNotEqual(manager.modes[index].targetLanguage, "de")
        manager.reload()
        manager.updateMode(draft)
        let saved = try JSONDecoder().decode([Mode].self, from: XCTUnwrap(store.data(forKey: key)))
        XCTAssertEqual(saved.first { $0.id == draft.id }?.name, draft.name)
        XCTAssertEqual(saved.first { $0.isTranslation }?.targetLanguage, "de")
    }

    @MainActor func testStopKeepsTheTailAndReturnsTheResultOnce() async throws {
        var lengths: [AVAudioFramePosition] = []
        let rig = try Rig(work: { input, owns in
            let url = input.file
            XCTAssertTrue(owns())
            XCTAssertTrue(url.lastPathComponent.hasPrefix(DirectAudio.filePrefix))
            lengths.append((try? AVAudioFile(forReading: url).length) ?? 0)
            return (.transcript("Hello"), "hello")
        })
        defer { rig.clean() }
        rig.speak()
        rig.recording.stop()
        rig.recording.stop()
        for _ in 0..<3 {
            rig.speak(800)
            rig.pass(0.05)
            XCTAssertEqual(rig.mic.closed, 0, "A block does not end the tail, time does")
        }
        rig.pass(0.06)
        XCTAssertEqual(rig.mic.closed, 1)
        XCTAssertEqual(rig.events, [.recording, .processing])
        let finished = try await rig.result()
        let result = try XCTUnwrap(finished)
        XCTAssertEqual(lengths, [4_000])
        XCTAssertEqual(result.payload, .done("Hello", warning: nil))
        XCTAssertEqual(result.record?.rawTranscript, "hello")
        XCTAssertEqual(result.record?.duration ?? 0, 0.25, accuracy: 0.001)
        XCTAssertNil(rig.recording.takeResult(), "A second look must not insert again")
        XCTAssertEqual(rig.files, [])
    }

    @MainActor func testLimitStopAndActiveAppStillUseTheSpeech() async throws {
        enum Cause: CaseIterable { case limit, serviceAlive, stopWithoutTail, failureAfterStop, serviceAliveAfterStop }
        for cause in Cause.allCases {
            let rig = try Rig(maxDuration: cause == .limit ? 0.15 : 300)
            defer { rig.clean() }
            rig.speak()
            switch cause {
            case .limit: rig.speak()
            case .serviceAlive: rig.pass(0.1, serviceAlive: true)
            case .stopWithoutTail: rig.recording.stop(); rig.pass(0.21)
            case .failureAfterStop: rig.recording.stop(); rig.mic.onFailure?()
            case .serviceAliveAfterStop: rig.recording.stop(); rig.pass(0.01, serviceAlive: true)
            }
            XCTAssertEqual(rig.events, [.recording, .processing], "\(cause)")
            XCTAssertEqual(rig.mic.closed, 1, "\(cause)")
            let result = try await rig.result()
            XCTAssertEqual(result?.payload, .done("Hello", warning: nil), "\(cause)")
            XCTAssertEqual(result?.record?.duration ?? 0, cause == .limit ? 0.15 : 0.1, accuracy: 0.001)
        }
    }

    @MainActor func testNearSilenceIsNotSentToTranscription() async throws {
        let rig = try Rig(work: { _, _ in XCTFail("Silence was sent"); return (.cancelled, "") })
        defer { rig.clean() }
        rig.mic.onAudio?(Self.data(Array(repeating: 20, count: 1_600)), 16_000)
        rig.recording.stop()
        rig.pass(0.2)
        let result = try await rig.result()
        XCTAssertEqual(result?.payload, .cancelled)
        XCTAssertEqual(rig.files, [])
    }

    @MainActor func testCancelAtAnyPointLeavesNothing() async throws {
        enum Point: CaseIterable { case opening, recording, stopping, closing, processing }
        for point in Point.allCases {
            var stillOwned: [Bool] = []
            var started = false
            let rig = try Rig(work: { _, owns in
                started = true
                while owns() { try? await Task.sleep(nanoseconds: 1_000_000) }
                stillOwned.append(owns())
                return (.transcript("Old text"), "old")
            })
            defer { rig.clean() }
            if point != .opening { rig.speak() }
            if point == .closing { rig.mic.holdsClose = true }
            if [.stopping, .closing, .processing].contains(point) { rig.recording.stop() }
            if [.closing, .processing].contains(point) { rig.pass(0.2) }
            if point == .processing {
                while !started { try await Task.sleep(nanoseconds: 1_000_000) }
                XCTAssertEqual(rig.files.count, 1)
            }
            let before = rig.events
            rig.recording.cancel()
            XCTAssertEqual(rig.mic.closed, 1, "\(point)")
            XCTAssertEqual(rig.files, [], "\(point): deleted at once")
            rig.mic.confirmClosed()
            rig.speak()
            rig.mic.onFailure?()
            rig.pass(5)
            try await Task.sleep(nanoseconds: 20_000_000)
            XCTAssertEqual(rig.events, before, "\(point)")
            XCTAssertNil(rig.recording.takeResult(), "\(point)")
            XCTAssertEqual(rig.files, [], "\(point)")
            XCTAssertEqual(stillOwned, point == .processing ? [false] : [])
            XCTAssertEqual(rig.mic.closed, 1)
        }
    }

    // MARK: - Result

    @MainActor func testTranslationFailureNeverYieldsTheTranscript() async throws {
        let cases: [(RecordingMailbox.Outcome, RecordingMailbox.Payload)] = [
            (.translated("Guten Morgen"), .done("Guten Morgen", warning: nil)),
            (.transcript("早上好"), .error("No usable output")), (.fallback("早上好", warning: "w"), .error("No usable output")),
            (.translated(" "), .error("No usable output")), (.empty, .error("No usable output")),
            (.failure("Unknown error"), .error("Unknown error")), (.missingConfiguration, .error("Missing configuration"))
        ]
        for (outcome, payload) in cases {
            let rig = try Rig(oneShot: true, work: { _, _ in (outcome, "早上好") })
            defer { rig.clean() }
            XCTAssertEqual(rig.recording.request.source.intent, .oneShotTranslation)
            rig.speak()
            rig.recording.stop()
            rig.pass(0.2)
            let result = try await rig.result()
            XCTAssertEqual(result?.payload, payload)
            XCTAssertEqual(result?.record?.polishedText, payload == .done("Guten Morgen", warning: nil) ? "Guten Morgen" : nil)
            XCTAssertEqual(rig.files, [])
        }
        XCTAssertEqual(RecordingMailbox.Outcome.fallback("a", warning: "w").payload(for: .dictation), .done("a", warning: "w"))
        XCTAssertEqual(RecordingMailbox.Outcome.translated("a").payload(for: .dictation), .error("No usable output"))
    }

    @MainActor func testKeyboardTextIsInsertedAndBookedOnce() async throws {
        enum Drop: CaseIterable { case none, discarded, newRecording, expired }
        for drop in Drop.allCases {
            let rig = try Rig()
            defer { rig.clean() }
            let source = rig.recording.request.source
            let record = PendingRecord(rawTranscript: "raw", polishedText: "Text", duration: 1)
            let held = HeldResult(source: source, text: "Text", warning: nil, record: record)
            var now = held.taken
            switch drop {
            case .none: break
            case .discarded: XCTAssertTrue(rig.keyboard.cancel(source))
            case .newRecording: _ = rig.keyboard.request(.dictation)
            case .expired: now += HeldResult.lifetime
            }
            var inserts: [String] = [], booked: [UUID] = []
            for attempt in 0..<2 {
                let inserted = held.insert(keyboard: rig.keyboard, now: now, book: { booked.append($0.id) }, into: { inserts.append($0) })
                XCTAssertEqual(inserted, drop == .none && attempt == 0, "\(drop)")
            }
            XCTAssertEqual(inserts, drop == .none ? ["Text"] : [])
            XCTAssertEqual(booked, drop == .none ? [record.id] : [])
        }
    }

    // MARK: - Audio

    func testServicesThatNeedTheWholeFileInJSONGetThreeMinutes() {
        for provider in APIProvider.allCases {
            let short = provider == .qwen || provider == .doubaoSpeech
            XCTAssertEqual(DirectAudio.maxDuration(for: provider), short ? 180 : 300, provider.rawValue)
        }
    }

    func testChunksAreJoinedWithoutGaps() throws {
        let audio = DirectAudio()
        let samples = (0..<5_000).map { Int16(truncatingIfNeeded: $0 * 7 + 1) }
        for start in stride(from: 0, to: samples.count, by: 777) {
            XCTAssertTrue(audio.append(Self.data(Array(samples[start..<min(start + 777, samples.count)])), rate: 16_000))
        }
        audio.finish()
        let url = try audio.write(in: temporaryFolder())
        let written = try Data(contentsOf: url)
        XCTAssertEqual(written.count, 44 + 10_000)
        XCTAssertEqual(written.dropFirst(44), Self.data(samples))
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.length, 5_000)
        XCTAssertEqual(file.fileFormat.sampleRate, 16_000)
        XCTAssertEqual(file.fileFormat.channelCount, 1)
    }

    func testOtherRatesBecome16kHz() throws {
        for rate in [48_000.0, 44_100, 24_000] {
            let audio = DirectAudio()
            let tone = Self.tone(Int(rate), rate: rate)
            for start in stride(from: 0, to: tone.count, by: 4_096) {
                XCTAssertTrue(audio.append(tone.subdata(in: start..<min(start + 4_096, tone.count)), rate: rate))
            }
            audio.finish()
            XCTAssertEqual(audio.duration, 1, accuracy: 0.01, "\(rate)")
            XCTAssertEqual(audio.peak, 8_000 / 32_768, accuracy: 0.02, "\(rate)")
            XCTAssertGreaterThan(audio.voicedDuration ?? 0, 0.5)
        }
    }

    func testInputChangeKeepsBothParts() {
        let audio = DirectAudio()
        audio.append(Self.tone(48_000, rate: 48_000), rate: 48_000)
        audio.append(Self.tone(16_000), rate: 16_000)
        audio.finish()
        XCTAssertEqual(audio.duration, 2, accuracy: 0.02)
    }

    func testUnusableChunksAndFullBufferAreRefused() {
        let audio = DirectAudio(maxDuration: 0.1)
        XCTAssertFalse(audio.append(Data(), rate: 16_000))
        XCTAssertFalse(audio.append(Data([1]), rate: 16_000))
        for rate in [0, -1, Double.nan, .infinity] { XCTAssertFalse(audio.append(Self.tone(10), rate: rate)) }
        XCTAssertEqual(audio.duration, 0)
        XCTAssertTrue(audio.append(Self.tone(4_000), rate: 16_000))
        XCTAssertTrue(audio.isFull)
        XCTAssertEqual(audio.duration, 0.1, accuracy: 0.000_1, "Never past the limit")
        XCTAssertFalse(audio.append(Self.tone(10), rate: 16_000))
    }

    func testSweepRemovesOnlyTheKeyboardsOwnRecordings() throws {
        let folder = try temporaryFolder()
        let audio = DirectAudio()
        audio.append(Self.tone(100), rate: 16_000)
        audio.finish()
        _ = try audio.write(in: folder)
        let others = ["other.wav", "vowrite_1.wav", "vw2-pending.json", "x-vowrite-doubao-1.wav", "x-" + DirectAudio.filePrefix + "1.wav"]
        for name in others + ["vowrite-doubao-1.wav"] { try Data([1]).write(to: folder.appendingPathComponent(name)) }
        DirectAudio.sweep(folder)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), Set(others))
        DirectAudio.sweep(folder.appendingPathComponent("missing"))
    }
}

extension DirectRecordingTests {
    @MainActor func testRetryAfterAdapterDeletesItsUploadThenOnlyRetryTranslation() async throws {
        var speech = 0, translation = 0
        var sources: [UUID] = []
        let rig = try Rig(oneShot: true) { input, owns in
            sources.append(input.request.source.id)
            return await input.request.process(cached: input.raw, recognized: input.recognized,
                owns: owns, configured: { true }, canPolish: { true }, transcribe: {
                    speech += 1
                    let upload = try input.uploadFile()
                    XCTAssertEqual(try Data(contentsOf: upload), try Data(contentsOf: input.file))
                    try FileManager.default.removeItem(at: upload)
                    if speech == 1 { throw URLError(.timedOut) }
                    return "I need a ticket to Berlin"
                }, polish: { text in
                    translation += 1
                    XCTAssertEqual(text, "I need a ticket to Berlin")
                    if translation == 1 { throw VowriteError.limited(.minute, "diagnostic") }
                    return "Ich brauche eine Fahrkarte nach Berlin"
                })
        }
        defer { rig.clean() }
        rig.speak()
        rig.recording.stop()
        rig.pass(0.21)
        let original = rig.recording.request
        for expectedFiles in [1, 0] {
            let result = try await rig.result()
            guard case .error(let code) = result?.payload else { return XCTFail() }
            XCTAssertTrue(RecordingRetry.eligible(code))
            XCTAssertNil(result?.record)
            XCTAssertEqual(rig.files.count, expectedFiles)
            let next = rig.recording.request.retry(with: rig.keyboard.request(original.source.intent))
            XCTAssertTrue(rig.recording.resume(next))
            XCTAssertFalse(rig.recording.resume(next))
        }
        let done = try await rig.result()
        let record = try XCTUnwrap(done?.record)
        XCTAssertEqual(record.rawTranscript, "I need a ticket to Berlin")
        XCTAssertEqual(record.duration, 0.1, accuracy: 0.001)
        XCTAssertEqual(Set(sources).count, 3)
        XCTAssertEqual(speech, 2)
        XCTAssertEqual(translation, 2)
        XCTAssertEqual(rig.mic.opened, 1)
        XCTAssertEqual(rig.files, [])
        var inserted = 0, booked = 0
        let held = HeldResult(source: rig.recording.request.source, text: record.polishedText, warning: nil, record: record)
        for _ in 0..<2 { _ = held.insert(keyboard: rig.keyboard, book: { _ in booked += 1 }) { _ in inserted += 1 } }
        XCTAssertEqual(inserted, 1)
        XCTAssertEqual(booked, 1)
    }

    @MainActor func testDiscardFailedDirectRecording() async throws {
        let rig = try Rig { _, _ in (.failure(RecordingRetry.providerFailure), "") }
        defer { rig.clean() }
        rig.speak()
        rig.recording.stop()
        rig.pass(0.21)
        _ = try await rig.result()
        XCTAssertEqual(rig.files.count, 1)
        rig.recording.cancel()
        XCTAssertEqual(rig.files, [])
        XCTAssertFalse(rig.recording.resume(rig.recording.request.retry(with: rig.keyboard.request(.dictation))))
    }
}

extension DirectRecordingTests {
    @MainActor func testKeyboardThroughDirectStopOrCancel() async throws {
        for translates in [false, true] {
            for cancel in [false, true] {
                let rig = try Rig(oneShot: translates) { input, _ in
                    (input.request.mode.isTranslation ? .translated("T") : .transcript("D"), "D")
                }
                defer { rig.clean() }
                rig.speak()
                XCTAssertEqual(rig.events, [.recording])
                if cancel { rig.recording.cancel() } else { rig.recording.stop() }
                rig.pass(1)
                XCTAssertEqual(rig.mic.closed, 1)
                if cancel {
                    XCTAssertNil(rig.recording.takeResult())
                } else {
                    let result = try await rig.result()
                    XCTAssertEqual(result?.payload, .done(translates ? "T" : "D", warning: nil))
                }
            }
        }
    }
}

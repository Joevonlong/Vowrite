import AVFoundation
import Darwin
import XCTest
@testable import RecordingDelivery
@testable import VowriteKit

final class RecordingDeliveryTests: XCTestCase {
    private final class Store: UserDefaults {
        var duringPublish: (() -> Void)?
        override func set(_ value: Any?, forKey key: String) {
            super.set(value, forKey: key)
            if key.hasPrefix("vw2.output.") { duringPublish?() }
        }
    }

    @MainActor private final class Pair {
        let suite: String
        let store: Store
        let keyboard: RecordingMailbox
        let service: RecordingMailbox
        let file: URL
        var inserts: [String] = []
        var saved: [PendingRecord] = []

        init() throws {
            let name = UUID().uuidString
            let defaults = try XCTUnwrap(Store(suiteName: name))
            suite = name
            store = defaults
            file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            keyboard = RecordingMailbox(role: .keyboard, defaults: try XCTUnwrap(UserDefaults(suiteName: name)), now: Date.init)
            service = RecordingMailbox(role: .service, defaults: defaults, now: Date.init)
        }

        func clean() {
            store.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: file)
        }

        func start(
            _ mode: Mode, oneShot: Bool = false, ai: Bool = true,
            now: UInt64 = DispatchTime.now().uptimeNanoseconds
        ) throws -> RecordingRequest {
            let request = try XCTUnwrap(RecordingRequest.start(
                keyboard: keyboard, selected: mode, oneShot: oneShot, modes: Mode.builtinModes,
                aiEnabled: ai, style: nil, globalLanguage: .auto
            ))
            XCTAssertTrue(request.send(to: store, now: now))
            let received = try XCTUnwrap(RecordingRequest.latest(in: store))
            XCTAssertEqual(received.source, request.source)
            return received
        }

        @discardableResult func poll(_ request: RecordingRequest, matches: Bool = true) -> RecordingMailbox.Payload? {
            request.poll(keyboard: keyboard, targetMatches: matches) { text in
                service.account { _ in XCTFail("Receipt before insert returned") }
                inserts.append(text)
            }
        }
    }

    @MainActor func testDirectionsAndReceiptDuringPublication() async throws {
        for oneShot in [true, false] {
            for (from, to, input, output) in [
                ("zh", "de", "早上好", "Guten Morgen"), ("de", "zh", "Guten Morgen", "早上好"),
                ("zh", "en", "晚上好", "Good evening"), ("en", "zh", "Good evening", "晚上好"),
                ("de", "en", "Berlin", "Berlin")
            ] {
                let pair = try Pair()
                defer { pair.clean() }
                var mode = try XCTUnwrap(Mode.builtinModes.first(where: { $0.isTranslation }))
                mode.language = from
                mode.targetLanguage = to
                let request = try pair.start(mode, oneShot: oneShot)
                XCTAssertEqual(request.mode.targetLanguage, to)
                XCTAssertEqual(request.source.intent, oneShot ? .oneShotTranslation : .selectedTranslation)
                XCTAssertNil(pair.poll(request))
                XCTAssertTrue(pair.service.begin(request.source))
                XCTAssertTrue(request.send(to: pair.store, stop: true))
                XCTAssertEqual(RecordingRequest.latest(in: pair.store)?.stopped, true)
                let (outcome, raw) = await request.process(
                    owns: { true }, configured: { request.ready(stt: true, polish: true) }, canPolish: { true },
                    transcribe: { XCTAssertEqual(request.mode.language, from); return input },
                    polish: { XCTAssertEqual($0, input); return output }
                )
                let ledger = RecordingLedger(file: pair.file)
                pair.store.duringPublish = {
                    pair.store.duringPublish = nil
                    pair.poll(request)
                }
                let stop = try XCTUnwrap(RecordingRequest.latest(in: pair.store)?.stopTime)
                let stamp = request.stamp(in: pair.store, at: stop)
                let published = ledger.publish(outcome, from: request.source, mailbox: pair.service, raw: raw, duration: 1, stamp: stamp)
                XCTAssertEqual(published, .done(output, warning: nil))
                XCTAssertNil(pair.service.publish(.cancelled, from: request.source))
                XCTAssertNil(pair.poll(request))
                XCTAssertEqual(pair.inserts, [output])
                for _ in 0..<2 {
                    RecordingLedger(file: pair.file).account(mailbox: pair.service) { pair.saved.append($0) }
                }
                XCTAssertEqual(pair.saved.map(\.polishedText), [output])
                XCTAssertEqual(pair.saved.first?.stamp?.id, request.source.id)
                XCTAssertEqual(pair.saved.first?.stamp?.day, StatsSnapshot.day())
            }
        }
    }

    @MainActor func testOldTerminalsAndStaleCommands() async throws {
        for oldFirst in [true, false] {
            for old in [RecordingMailbox.Outcome.translated("old"), .failure("old")] {
                let pair = try Pair()
                defer { pair.clean() }
                let x = try pair.start(Mode.builtinModes[1], oneShot: true)
                XCTAssertTrue(pair.service.begin(x.source))
                let y = try pair.start(Mode.builtinModes[1], oneShot: true)
                XCTAssertNotEqual(x.source.id, y.source.id)
                if oldFirst { XCTAssertNotNil(pair.service.publish(old, from: x.source)) }
                XCTAssertNil(pair.poll(y))
                x.clear(in: pair.store)
                XCTAssertFalse(x.send(to: pair.store, stop: true))
                XCTAssertFalse(pair.keyboard.cancel(x.source))
                XCTAssertEqual(RecordingRequest.latest(in: pair.store)?.source, y.source)
                XCTAssertTrue(pair.service.begin(y.source))
                XCTAssertEqual(pair.poll(y), .recording)
                XCTAssertNotNil(pair.service.publish(.translated("new"), from: y.source))
                if !oldFirst { XCTAssertNotNil(pair.service.publish(old, from: x.source)) }
                XCTAssertNil(pair.poll(x))
                pair.poll(y)
                XCTAssertEqual(pair.inserts, ["new"])
            }
        }
    }

    @MainActor func testFailuresAndDictationFallback() async throws {
        enum Failure: CaseIterable { case stt, credential, target, disabled, skipped, empty, offline }
        let pair = try Pair()
        defer { pair.clean() }
        for oneShot in [false, true] {
            for failure in Failure.allCases {
                var mode = try XCTUnwrap(Mode.builtinModes.first(where: { $0.isTranslation }))
                if failure == .target { mode.targetLanguage = "auto" }
                if failure == .disabled { mode.polishEnabled = false }
                let request = try pair.start(mode, oneShot: oneShot)
                XCTAssertTrue(pair.service.begin(request.source))
                var calls = 0
                var warmups = 0
                let ready = request.ready(stt: failure != .stt, polish: failure != .credential) { warmups += 1 }
                let (outcome, _) = await request.process(
                    owns: { true }, configured: { ready },
                    canPolish: { failure != .skipped }, transcribe: { calls += 1; return "original" },
                    polish: { _ in
                        calls += 1
                        if failure == .offline { throw URLError(.notConnectedToInternet) }
                        return "  "
                    }
                )
                let expectedCalls = failure == .skipped ? 1 : ([Failure.empty, .offline].contains(failure) ? 2 : 0)
                XCTAssertEqual(calls, expectedCalls)
                XCTAssertEqual(warmups, expectedCalls > 0 ? 1 : 0)
                guard case .error? = pair.service.publish(outcome, from: request.source) else { return XCTFail() }
                pair.poll(request)
                XCTAssertTrue(pair.inserts.isEmpty)
            }
        }
        let dictation = try pair.start(Mode.builtinModes[1])
        XCTAssertTrue(pair.service.begin(dictation.source))
        let (outcome, _) = await dictation.process(
            owns: { true }, configured: { true }, canPolish: { true },
            transcribe: { "original" }, polish: { _ in throw URLError(.timedOut) }
        )
        XCTAssertNotNil(pair.service.publish(outcome, from: dictation.source))
        XCTAssertEqual(pair.poll(dictation), .done("original", warning: PolishFailureMessage.iosMessage(isTranslation: false)))
        XCTAssertEqual(pair.inserts, ["original"])
    }

    @MainActor func testShortReplyWithEnoughAudioIsDelivered() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1])
        for (voiced, delivered) in [(0.4, true), (0.2, false)] {
            let (outcome, raw) = await request.process(
                voicedDuration: voiced, owns: { true }, configured: { true }, canPolish: { true },
                transcribe: { "谢谢" }, polish: { $0 }
            )
            XCTAssertEqual(raw, delivered ? "谢谢" : "")
            if case .transcript = outcome { XCTAssertTrue(delivered) } else { XCTAssertFalse(delivered) }
        }
    }

    @MainActor func testRetryWhileTranslationIsReturning() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let x = try pair.start(Mode.builtinModes[1], oneShot: true)
        XCTAssertTrue(pair.service.begin(x.source))
        let (late, _) = await x.process(
            owns: { RecordingRequest.latest(in: pair.store)?.source == x.source },
            configured: { true }, canPolish: { true }, transcribe: { "original" },
            polish: { _ in
                x.clear(in: pair.store)
                XCTAssertTrue(pair.keyboard.cancel(x.source))
                let retry = try pair.start(Mode.builtinModes[1], oneShot: true)
                XCTAssertTrue(pair.service.begin(retry.source))
                XCTAssertNotNil(pair.service.publish(.translated("retry"), from: retry.source))
                return "late"
            }
        )
        XCTAssertEqual(pair.service.publish(late, from: x.source), .cancelled)
        x.clear(in: pair.store)
        let retry = try XCTUnwrap(RecordingRequest.latest(in: pair.store))
        pair.poll(retry)
        XCTAssertEqual(pair.inserts, ["retry"])
    }

    @MainActor func testCancelRetryTargetChangeAndInterruptions() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let x = try pair.start(Mode.builtinModes[1])
        XCTAssertTrue(pair.service.begin(x.source))
        var current = true
        let (late, _) = await x.process(owns: { current }, configured: { true }, canPolish: { true }, transcribe: {
            XCTAssertTrue(pair.keyboard.cancel(x.source))
            current = false
            return "late"
        }, polish: { _ in XCTFail(); return "late" })
        XCTAssertEqual(pair.service.publish(late, from: x.source), .cancelled)
        for step in 0...2 {
            let y = try pair.start(Mode.builtinModes[1])
            XCTAssertNotEqual(y.source.id, x.source.id)
            XCTAssertTrue(pair.service.begin(y.source))
            XCTAssertNotNil(pair.service.publish(.transcript("test"), from: y.source))
            if step == 0 {
                XCTAssertEqual(pair.poll(y, matches: false), .cancelled)
                XCTAssertTrue(pair.keyboard.cancel(y.source))
            } else {
                XCTAssertNotNil(pair.keyboard.claim(y.source, targetMatches: true))
                if step == 2 { pair.inserts.append("test") }
            }
            let restart = RecordingMailbox(role: .keyboard, defaults: pair.store, now: Date.init)
            XCTAssertNil(y.poll(keyboard: restart, targetMatches: true) { _ in XCTFail() })
            pair.service.account { _ in XCTFail("Unconfirmed insertion") }
        }
        XCTAssertEqual(pair.inserts, ["test"])
    }

    @MainActor func testStopDuringPreparationAndCloseConfirmation() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1], now: 1)
        XCTAssertTrue(request.canAttach(current: request, running: true))
        XCTAssertFalse(request.canAttach(current: request, running: false))
        XCTAssertTrue(request.send(to: pair.store, stop: true, now: 2))
        XCTAssertTrue(request.send(to: pair.store, stop: true, now: 3))
        let stopped = RecordingRequest.live(in: pair.store, now: 4)
        XCTAssertFalse(request.canAttach(current: stopped, running: true))
        XCTAssertEqual(request.control(current: stopped, recording: true), .stop(2))
        XCTAssertFalse(request.isClosed(in: pair.store))
        request.confirmClosed(in: pair.store)
        XCTAssertTrue(request.isClosed(in: pair.store))
        let retry = try pair.start(Mode.builtinModes[1], now: 5)
        XCTAssertFalse(retry.isClosed(in: pair.store))
        XCTAssertTrue(retry.send(to: pair.store, stop: true, now: 6))
        retry.confirmClosed(in: pair.store)
        request.confirmClosed(in: pair.store)
        XCTAssertTrue(retry.isClosed(in: pair.store))
        XCTAssertFalse(request.canAttach(current: retry, running: true))
    }

    private func pcm(_ length: UInt32, rate: Double = 16_000, marker: Float = 0.125) throws -> AVAudioPCMBuffer {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length))
        buffer.frameLength = length
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        samples.update(repeating: marker, count: Int(length))
        return buffer
    }

    private func stamp(_ seconds: Double, sample: Int64? = nil) -> AVAudioTime {
        let host = AVAudioTime.hostTime(forSeconds: seconds)
        if let sample { return AVAudioTime(hostTime: host, sampleTime: sample, atRate: 16_000) }
        return AVAudioTime(hostTime: host)
    }

    private func readPCM(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let length = Int(file.length)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 24_000))
        var frames: [Float] = []
        var reads: [AVAudioFrameCount] = []
        while frames.count < length {
            let requested = AVAudioFrameCount(min(length - frames.count, Int(buffer.frameCapacity)))
            buffer.frameLength = 0
            do {
                try file.read(into: buffer, frameCount: requested)
            } catch {
                XCTFail("PCM read failed after frame counts \(reads): \(error)")
                throw error
            }
            reads.append(buffer.frameLength)
            guard buffer.frameLength > 0, buffer.frameLength <= requested else { break }
            let samples = try XCTUnwrap(buffer.floatChannelData?[0], "Frame counts \(reads)")
            frames.append(contentsOf: UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
        }
        XCTAssertEqual(frames.count, length, "PCM frame counts \(reads)")
        return frames
    }

    func testLongUnalignedCutPreservesEveryFrameAcrossReads() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let trimmed = input.appendingPathExtension("cut.wav")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: trimmed)
        }
        let count = 120_123
        let range: Range<Int64> = 777..<115_321
        func marker(_ index: Int) -> Float { Float(index) / 131_072 }
        do {
            let buffer = try pcm(UInt32(count))
            let samples = try XCTUnwrap(buffer.floatChannelData?[0])
            for i in 0..<count { samples[i] = marker(i) }
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            try file.write(from: buffer)
        }
        let audio = try await RecordingBoundary.audio(from: input, written: Int64(count), keeping: range, trimmed: trimmed)
        let frames = try readPCM(trimmed)
        XCTAssertEqual(frames.count, range.count)
        XCTAssertEqual(audio.peak, marker(Int(range.upperBound) - 1))
        XCTAssertEqual(audio.duration, Double(range.count) / 16_000)
        for (source, sample) in zip(range, frames) {
            guard sample == marker(Int(source)) else { return XCTFail("Wrong sample at source frame \(source)") }
        }
    }

    @MainActor func testLateShortWordInOneBlockIncludesStartButExcludesStop() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let input = pair.file.appendingPathExtension("wav")
        let trimmed = pair.file.appendingPathExtension("prefix.wav")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: trimmed)
        }
        let request = try pair.start(Mode.builtinModes[1], now: 1)
        let stop: UInt64 = 1_250_000_000
        var boundary = RecordingBoundary()
        boundary.reset(at: 1_125_000_000)
        XCTAssertEqual(boundary.seal(before: stop, now: stop), .waiting)
        do {
            // At 16 kHz, S is frame 2000 and E is frame 4000. Only the middle mark is speech.
            let buffer = try pcm(6_000, marker: 0.75)
            let samples = try XCTUnwrap(buffer.floatChannelData?[0])
            samples.advanced(by: 2_000).update(repeating: -0.125, count: 2_000)
            samples.advanced(by: 4_000).update(repeating: 0.875, count: 2_000)
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            boundary.append(buffer, when: stamp(1), arrival: 1_450_000_000, to: file)
            // Even before the next poll, the tap must ignore the following block.
            boundary.append(try pcm(1_000), when: stamp(1.375), arrival: 1_500_000_000, to: file)
        }
        XCTAssertEqual(boundary.writtenFrames, 6_000)
        let result = boundary.seal(before: stop + 100_000_000, now: 1_500_000_000)
        guard case .ready(let range) = result else { return XCTFail("Missing late word") }
        XCTAssertEqual(range, 2_000..<4_000)
        let audio = try await RecordingBoundary.audio(
            from: input, written: boundary.writtenFrames, keeping: range, trimmed: trimmed
        )
        XCTAssertEqual(audio.peak, 0.125)
        XCTAssertEqual(audio.duration, 0.125)
        let (outcome, _) = await request.process(owns: { true }, configured: { true }, canPolish: { true }, transcribe: {
            let samples = try self.readPCM(trimmed)
            XCTAssertEqual(samples.count, 2_000)
            XCTAssertTrue(samples.allSatisfy { $0 == -0.125 })
            return "safe"
        }, polish: { $0 })
        guard case .transcript("safe") = outcome else { return XCTFail() }
    }

    @MainActor func testLostStopWakeupExcludesMarkedAudioFromTranscription() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1], now: 1)
        let input = pair.file.appendingPathExtension("wav")
        let trimmed = pair.file.appendingPathExtension("prefix.wav")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: trimmed)
        }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        var boundary = RecordingBoundary()
        boundary.reset(at: 1_000_000_000)
        do {
            let file = try AVAudioFile(forWriting: input, settings: format.settings)
            for index in 0..<5 {
                if index == 3 {
                    // Persist the tap but withhold the notification until two more buffers have arrived.
                    XCTAssertTrue(request.send(to: pair.store, stop: true, now: 2_500_000_000))
                }
                let buffer = try pcm(8_000, marker: index < 3 ? 0.125 : 0.875)
                let time = stamp(1 + Double(index) / 2, sample: Int64(index) * 8_000)
                let arrival = 1_500_000_000 + UInt64(index) * 500_000_000
                boundary.append(buffer, when: time, arrival: arrival, to: file)
            }
        }
        XCTAssertTrue(request.send(to: pair.store, stop: true, now: 3_800_000_000))
        let now: UInt64 = 4_400_000_000
        let live = RecordingRequest.live(in: pair.store, now: now)
        guard case .stop(let stop) = request.control(current: live, recording: true) else { return XCTFail() }
        XCTAssertEqual(stop, 2_500_000_000)
        guard case .ready(let range) = boundary.seal(before: stop, now: now) else { return XCTFail() }
        XCTAssertEqual(range, 0..<24_000)
        let written = boundary.writtenFrames
        XCTAssertEqual(written, 40_000)
        do {
            _ = try await RecordingBoundary.audio(from: input, written: written + 1, keeping: range, trimmed: trimmed)
            XCTFail("Unverified file length")
        } catch is CancellationError {}
        let audio = try await RecordingBoundary.audio(from: input, written: written, keeping: range, trimmed: trimmed)
        XCTAssertEqual(audio.peak, 0.125)
        XCTAssertEqual(audio.duration, 1.5)
        let (outcome, _) = await request.process(owns: { true }, configured: { true }, canPolish: { true }, transcribe: {
            let samples = try self.readPCM(trimmed)
            XCTAssertEqual(samples.count, 24_000)
            XCTAssertTrue(samples.allSatisfy { $0 == 0.125 })
            return "safe"
        }, polish: { $0 })
        guard case .transcript("safe") = outcome else { return XCTFail() }
    }

    // Construct an exact tick value independently of the production comparison.
    private func tickStamp(_ ns: UInt64) -> AVAudioTime {
        var clock = mach_timebase_info_data_t()
        mach_timebase_info(&clock)
        let numerator = ns.multipliedFullWidth(by: UInt64(clock.denom))
        let ticks = UInt64(clock.numer).dividingFullWidth(numerator)
        XCTAssertEqual(ticks.remainder, 0)
        return AVAudioTime(hostTime: ticks.quotient)
    }

    func testExactNanosecondStopAndAdjacentMarkersAtLongUptime() async throws {
        let bases: [UInt64] = [1_000_000_000, 10_000_000_000_000_000_000]
        for base in bases {
            for (index, offset) in [(2_077, 129_812_500), (2_452, 153_250_000)] {
                let edge = base + UInt64(offset)
                for stop in [edge - 1, edge, edge + 1] {
                    let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
                    let trimmed = input.appendingPathExtension("cut.wav")
                    defer {
                        try? FileManager.default.removeItem(at: input)
                        try? FileManager.default.removeItem(at: trimmed)
                    }
                    var boundary = RecordingBoundary()
                    boundary.reset(at: base)
                    do {
                        let buffer = try pcm(4_000)
                        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
                        samples[index] = 0.875
                        let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                        boundary.append(buffer, when: tickStamp(base), arrival: base + 250_000_000, to: file)
                    }
                    let seal = boundary.seal(before: stop, now: base + 300_000_000)
                    guard case .ready(let range) = seal else { return XCTFail("Expected coverage at \(stop)") }
                    let count = index + (stop > edge ? 1 : 0)
                    XCTAssertEqual(range, 0..<Int64(count))
                    let audio = try await RecordingBoundary.audio(
                        from: input, written: boundary.writtenFrames, keeping: range, trimmed: trimmed
                    )
                    XCTAssertEqual(audio.peak, stop > edge ? 0.875 : 0.125)
                    XCTAssertEqual(audio.duration, Double(count) / 16_000)
                    let samples = try readPCM(trimmed)
                    XCTAssertEqual(samples.count, count)
                    XCTAssertEqual(samples.contains(0.875), stop > edge)
                }
            }
        }
    }

    func testExactEndOfBlockSealsAndOneMoreNanosecondNeedsTail() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let trimmed = input.appendingPathExtension("cut.wav")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: trimmed)
        }
        for (length, edge) in [(2_077, UInt64(1_129_812_500)), (2_452, UInt64(1_153_250_000))] {
            for stop in [edge - 1, edge, edge + 1] {
                var boundary = RecordingBoundary()
                boundary.reset(at: 1_000_000_000)
                XCTAssertEqual(boundary.seal(before: stop, now: stop), .waiting)
                do {
                    let buffer = try pcm(UInt32(length))
                    let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                    boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: edge + 10, to: file)
                    let seal = boundary.seal(before: stop, now: edge + 11)
                    if stop > edge {
                        XCTAssertEqual(seal, .waiting)
                        var missing = boundary
                        XCTAssertEqual(missing.seal(before: stop, now: stop + RecordingBoundary.tailWait), .invalid)
                    } else {
                        XCTAssertEqual(seal, .ready(0..<Int64(length)))
                    }
                    let tail = try pcm(1, marker: 0.875)
                    boundary.append(tail, when: tickStamp(edge), arrival: edge + 80_000, to: file)
                }
                let count = Int64(length + (stop > edge ? 1 : 0))
                XCTAssertEqual(boundary.writtenFrames, count)
                let seal = boundary.seal(before: stop, now: edge + 90_000)
                guard case .ready(let range) = seal else { return XCTFail("Missing tail") }
                XCTAssertEqual(range, 0..<count)
                let audio = try await RecordingBoundary.audio(
                    from: input, written: count, keeping: range, trimmed: trimmed
                )
                XCTAssertEqual(audio.peak, stop > edge ? 0.875 : 0.125)
            }
        }
    }

    func testStartIsInclusiveToOneNanosecond() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let base: UInt64 = 10_000_000_000_000_000_000
        for (index, offset) in [(2_077, 129_812_500), (2_452, 153_250_000)] {
            let edge = base + UInt64(offset)
            for start in [edge - 1, edge, edge + 1] {
                let buffer = try pcm(4_000)
                let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                var boundary = RecordingBoundary()
                boundary.reset(at: start)
                let stop = base + 250_000_000
                boundary.append(buffer, when: tickStamp(base), arrival: stop, to: file)
                let first = Int64(index + (start > edge ? 1 : 0))
                XCTAssertEqual(boundary.seal(before: stop, now: stop), .ready(first..<4_000))
            }
        }
    }

    func testFirstRealFrameAfterSmallClockJitterExcludesPreStartMarker() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let trimmed = input.appendingPathExtension("cut.wav")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: trimmed)
        }
        let start: UInt64 = 1_249_990_000
        let starts: [UInt64] = [1_249_980_000, 1_249_990_000, 1_250_020_000]
        for second in starts {
            var boundary = RecordingBoundary()
            boundary.reset(at: start)
            do {
                let buffer = try pcm(4_000, marker: 0.875)
                let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: 1_260_000_000, to: file)
                let tail = try pcm(4_000)
                let samples = try XCTUnwrap(tail.floatChannelData?[0])
                samples[0] = 0.75
                boundary.append(tail, when: tickStamp(second), arrival: 1_510_000_000, to: file)
            }
            let seal = boundary.seal(before: second + 250_000_000, now: 1_510_000_000)
            guard case .ready(let range) = seal else { return XCTFail("Unexpected gap") }
            let first: Int64 = second < start ? 4_001 : 4_000
            XCTAssertEqual(range, first..<8_000)
            let audio = try await RecordingBoundary.audio(
                from: input, written: boundary.writtenFrames, keeping: range, trimmed: trimmed
            )
            let samples = try readPCM(trimmed)
            XCTAssertFalse(samples.contains(0.875))
            XCTAssertEqual(samples.contains(0.75), second >= start)
            XCTAssertEqual(audio.peak, second < start ? 0.125 : 0.75)
        }
    }

    func testJitterAcrossStopRequiresActualCoverageWithoutRelaxingSelection() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let buffer = try pcm(4_000)
        // The first block ends at 1.25 s. A 20 us shift is less than half a frame.
        let starts: [UInt64] = [1_249_980_000, 1_250_020_000]
        for second in starts {
            for stop in [second - 1, second, second + 1] {
                var boundary = RecordingBoundary()
                boundary.reset(at: 1_000_000_000)
                let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: 1_260_000_000, to: file)
                if second > 1_250_000_000 {
                    XCTAssertEqual(boundary.seal(before: stop, now: 1_260_000_000), .waiting)
                }
                boundary.append(buffer, when: tickStamp(second), arrival: 1_510_000_000, to: file)
                let count: Int64 = stop > second ? 4_001 : 4_000
                XCTAssertEqual(boundary.seal(before: stop, now: 1_510_000_000), .ready(0..<count))
            }
        }
    }

    func testNoticeWaitingForFileLockRejectsSameRateReplacementTail() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let stop: UInt64 = 1_500_000_000
        for switchBack in [false, true] {
            var uid = "A"
            let route = RecordingBoundary.Route { (uid, 16_000) }
            let buffer = try pcm(4_000)
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            boundary.route = route
            boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: 1_250_000_000, to: file)

            // The observer has entered but cannot invalidate under the file lock yet.
            uid = "B"
            XCTAssertTrue(route.notice(previous: "A"))
            boundary.append(buffer, when: tickStamp(1_250_000_000), arrival: stop + 2, to: file)
            XCTAssertEqual(boundary.writtenFrames, 8_000)
            // Even switching back before the check cannot erase the earlier notice.
            if switchBack {
                uid = "A"
                XCTAssertTrue(route.notice(previous: "B"))
            }
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 30), .invalid)
            boundary.invalidate()
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 40), .invalid)
        }
    }

    func testSameRateReplacementTailWrittenBeforeDelayedNoticeIsRejected() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let stop: UInt64 = 1_500_000_000
        let first = try pcm(4_000)
        let tail = try pcm(4_000, marker: 0.875)
        for switchBack in [false, true] {
            var uid = "A"
            let route = RecordingBoundary.Route { (uid, 16_000) }
            let file = try AVAudioFile(forWriting: input, settings: first.format.settings)
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            boundary.route = route
            boundary.append(first, when: tickStamp(1_000_000_000), arrival: 1_250_000_000, to: file)
            uid = "B"
            boundary.append(tail, when: tickStamp(1_250_000_000), arrival: stop + 10_000_000, to: file)
            XCTAssertEqual(boundary.writtenFrames, 8_000)

            // The input changed before E but the notice arrives only after the tail write.
            XCTAssertTrue(route.notice(previous: "A"))
            if switchBack {
                uid = "A"
                XCTAssertTrue(route.notice(previous: "B"))
                XCTAssertFalse(route.notice(previous: "A"))
            }
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 30_000_000), .invalid)
        }
    }

    func testRateChangeAfterCoverageBeforeSealRejectsRecording() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let stop: UInt64 = 1_250_000_000
        let buffer = try pcm(4_000)
        for restoreRate in [false, true] {
            var rate: Double = 16_000
            let route = RecordingBoundary.Route { ("A", rate) }
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            boundary.route = route
            boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: stop, to: file)
            rate = 48_000
            XCTAssertTrue(route.notice(previous: "A"))
            if restoreRate { rate = 16_000 }
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 10), .invalid)
        }
    }

    func testSealChecksLiveInputAndRateEvenWithoutNotice() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let changes: [RecordingBoundary.Route.Input] = [("B", 16_000), ("A", 48_000), (nil, 16_000)]
        let stop: UInt64 = 1_250_000_000
        for replacement in changes {
            var current: RecordingBoundary.Route.Input = ("A", 16_000)
            let buffer = try pcm(4_000)
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            boundary.route = RecordingBoundary.Route { current }
            XCTAssertEqual(boundary.seal(before: stop, now: stop), .waiting)
            current = replacement
            boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: stop + 1, to: file)
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 2), .invalid)
        }
    }

    func testUnsafeCutoffAndLongRecordingRing() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let buffer = try pcm(125)
        let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
        var boundary = RecordingBoundary()
        let start: UInt64 = 1_000_000_000
        boundary.reset(at: start)
        for index in 0..<2_000 {
            let time = stamp(1 + Double(index) / 128)
            boundary.append(buffer, when: time, arrival: start + UInt64(index + 1) * 7_812_500, to: file)
        }
        let stop = start + 2_000 * 7_812_500
        XCTAssertEqual(boundary.seal(before: start - 1, now: stop), .cancelled)
        XCTAssertEqual(boundary.seal(before: start, now: stop), .cancelled)
        XCTAssertEqual(boundary.seal(before: stop + 1, now: stop), .invalid)
        var overwritten = boundary
        XCTAssertEqual(overwritten.seal(before: start + 7_812_500, now: stop), .invalid)
        XCTAssertEqual(boundary.seal(before: stop, now: stop), .ready(0..<250_000))
    }

    func testOriginalMicCoversStopButSwitchBeforeSealRejectsRecording() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let buffer = try pcm(4_000)
        let stop: UInt64 = 1_250_000_000
        for notified in [true, false] {
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            var uid = "A"
            let route = RecordingBoundary.Route { (uid, 16_000) }
            boundary.route = route
            if notified { XCTAssertEqual(boundary.seal(before: stop, now: stop), .waiting) }
            XCTAssertFalse(route.notice(previous: "A"))
            boundary.append(buffer, when: stamp(1), arrival: stop, to: file)
            uid = "B"
            XCTAssertTrue(route.notice(previous: "A"))
            boundary.invalidate()
            boundary.append(try pcm(4_000, rate: 48_000), when: stamp(1.25), arrival: stop + 100_000_000, to: file)
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 100_000_000), .invalid)
            XCTAssertEqual(boundary.writtenFrames, 4_000)
        }
    }

    @MainActor func testUnchangedInputAndSwitchAfterSealBothDeliverOriginalPCM() async throws {
        for switchAfterSeal in [false, true] {
            let pair = try Pair()
            defer { pair.clean() }
            let input = pair.file.appendingPathExtension("wav")
            let trimmed = pair.file.appendingPathExtension("cut.wav")
            defer {
                try? FileManager.default.removeItem(at: input)
                try? FileManager.default.removeItem(at: trimmed)
            }
            let request = try pair.start(Mode.builtinModes[1], now: 1)
            let stop: UInt64 = 1_250_000_000
            var uid = "A"
            let route = RecordingBoundary.Route { (uid, 16_000) }
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            boundary.route = route
            // An output-only notification must not count as a microphone change.
            XCTAssertFalse(route.notice(previous: "A"))
            XCTAssertEqual(boundary.seal(before: stop, now: stop), .waiting)
            do {
                let buffer = try pcm(4_000)
                let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                boundary.append(buffer, when: tickStamp(1_000_000_000), arrival: stop, to: file)
            }
            let sealed = boundary.seal(before: stop, now: stop + 1)
            guard case .ready(let range) = sealed else { return XCTFail("Missing complete recording") }
            XCTAssertEqual(range, 0..<4_000)
            if switchAfterSeal {
                uid = "B"
                XCTAssertTrue(route.notice(previous: "A"))
                boundary.invalidate()
            }
            XCTAssertEqual(boundary.seal(before: stop, now: stop + 2), sealed)
            _ = try await RecordingBoundary.audio(
                from: input, written: boundary.writtenFrames, keeping: range, trimmed: trimmed
            )
            let (outcome, _) = await request.process(owns: { true }, configured: { true }, canPolish: { true }, transcribe: {
                let samples = try self.readPCM(trimmed)
                XCTAssertEqual(samples.count, 4_000)
                XCTAssertTrue(samples.allSatisfy { $0 == 0.125 })
                return "safe"
            }, polish: { $0 })
            guard case .transcript("safe") = outcome else { return XCTFail("Expected transcription") }
        }
    }

    func testIncompleteWindowRejectsEveryDiscontinuity() throws {
        enum Fault: CaseIterable {
            case invalidHost, zeroHost, backwards, missingFrame, sampleJump, lateStart, route, rate, clockRate, empty, future
        }
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        for fault in Fault.allCases {
            var boundary = RecordingBoundary()
            boundary.reset(at: 1_000_000_000)
            let buffer = try pcm(4_000)
            let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
            let start = fault == .lateStart ? 1.001 : 1
            boundary.append(buffer, when: stamp(start, sample: 0), arrival: 1_300_000_000, to: file)
            var time = stamp(1.25, sample: 4_000)
            var next = buffer
            switch fault {
            case .invalidHost: time = AVAudioTime(sampleTime: 4_000, atRate: 16_000)
            case .zeroHost: time = AVAudioTime(hostTime: 0)
            case .backwards: time = stamp(0.75)
            case .missingFrame: time = stamp(1.25 + 1.0 / 16_000)
            case .sampleJump: time = stamp(1.25, sample: 4_001)
            case .lateStart: break
            case .route:
                let route = RecordingBoundary.Route { ("A", 16_000) }
                boundary.route = route
                XCTAssertTrue(route.notice(previous: "B"))
                boundary.invalidate()
            case .rate: next = try pcm(4_000, rate: 48_000)
            case .clockRate: time = AVAudioTime(hostTime: time.hostTime, sampleTime: 4_000, atRate: 48_000)
            case .empty: next.frameLength = 0
            case .future: time = stamp(2)
            }
            boundary.append(next, when: time, arrival: 1_600_000_000, to: file)
            XCTAssertEqual(boundary.seal(before: 1_500_000_000, now: 1_600_000_000), .invalid, "\(fault)")
            XCTAssertLessThan(boundary.writtenFrames, 8_000, "\(fault)")
        }
    }

    func testRapidRetryIgnoresCallbackThatEnteredBeforeNewAttachment() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let buffer = try pcm(4_000)
        let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
        var boundary = RecordingBoundary()
        boundary.reset(at: 1_000_000_000)
        XCTAssertEqual(boundary.seal(before: 1_250_000_000, now: 1_250_000_000), .waiting)
        let route = RecordingBoundary.Route { ("A", 16_000) }
        boundary.route = route
        XCTAssertTrue(route.notice(previous: "B"))
        boundary.invalidate()
        boundary.reset(at: 1_500_000_000)
        boundary.append(buffer, when: stamp(1), arrival: 1_499_999_999, to: file)
        XCTAssertEqual(boundary.writtenFrames, 0)
        boundary.append(buffer, when: stamp(1.5), arrival: 1_750_000_000, to: file)
        XCTAssertEqual(boundary.seal(before: 1_750_000_000, now: 1_750_000_000), .ready(0..<4_000))
    }

    func testTailDeadlineUsesFirstStopEvenWhenNotificationIsLate() throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: input) }
        let buffer = try pcm(4_000)
        let stop: UInt64 = 1_250_000_000
        let deadline = stop + RecordingBoundary.tailWait
        for notified in [true, false] {
            for arrival in [deadline, deadline + 1] {
                let file = try AVAudioFile(forWriting: input, settings: buffer.format.settings)
                var boundary = RecordingBoundary()
                boundary.reset(at: 1_000_000_000)
                if notified {
                    XCTAssertEqual(boundary.seal(before: stop, now: deadline - 1), .waiting)
                    if arrival > deadline {
                        XCTAssertEqual(boundary.seal(before: stop, now: deadline), .invalid)
                    }
                }
                boundary.append(buffer, when: stamp(1), arrival: arrival, to: file)
                let seal = boundary.seal(before: stop, now: deadline + 2)
                XCTAssertEqual(seal, arrival == deadline ? .ready(0..<4_000) : .invalid)
            }
        }
    }

    @MainActor func testLongRecordingRenewsButLostKeyboardCannotRestartIt() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1], now: 0)
        let ledger = RecordingLedger(file: pair.file)
        XCTAssertTrue(pair.service.begin(request.source))
        let second: UInt64 = 1_000_000_000
        for tick in 1...90 {
            let time = UInt64(tick) * second
            let live = RecordingRequest.live(in: pair.store, renewing: request.source, now: time)
            XCTAssertEqual(request.control(current: live, recording: true), .wait)
        }
        XCTAssertNotNil(RecordingRequest.live(in: pair.store, now: 95 * second - 1))
        let lost = RecordingRequest.live(in: pair.store, renewing: request.source, now: 95 * second)
        XCTAssertEqual(request.control(current: lost, recording: true), .cancel)
        XCTAssertEqual(request.control(current: lost, recording: false), .cancel)
        XCTAssertEqual(ledger.publish(.cancelled, from: request.source, mailbox: pair.service, raw: "", duration: 0), .cancelled)
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: 95 * second))
        XCTAssertFalse(request.send(to: pair.store, stop: true, now: 96 * second))
        let retry = try pair.start(Mode.builtinModes[1], now: 96 * second)
        let current = RecordingRequest.live(in: pair.store, renewing: request.source, now: 100 * second)
        XCTAssertEqual(request.control(current: current, recording: true), .cancel)
        XCTAssertEqual(retry.control(current: current, recording: true), .wait)
        XCTAssertEqual(ledger.graceRequest(in: pair.store, now: 100 * second)?.source.id, retry.source.id)
        XCTAssertNil(RecordingRequest.live(in: pair.store, now: 101 * second))
    }

    @MainActor func testRecoveryTracksEngineAndInterruptionAcrossSessions() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let engine = NSObject()
        let generation = UUID()
        let first = try pair.start(Mode.builtinModes[1])
        let retry = EngineRecovery(generation: generation, engine: ObjectIdentifier(engine))
        first.clear(in: pair.store)
        XCTAssertTrue(retry.canRetry(generation: generation, engine: engine, active: true))
        let next = try pair.start(Mode.builtinModes[1])
        XCTAssertNotEqual(first.source.id, next.source.id)
        XCTAssertTrue(retry.canRetry(generation: generation, engine: engine, active: true))
        XCTAssertFalse(retry.canRetry(generation: UUID(), engine: engine, active: true))
        XCTAssertFalse(retry.canRetry(generation: generation, engine: engine, active: false))
        XCTAssertFalse(retry.canRetry(generation: generation, engine: NSObject(), active: true))
    }

    @MainActor func testSuccessorArrivingDuringCancellationKeepsGraceThroughIdleCheck() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let ledger = RecordingLedger(file: pair.file)
        let x = try pair.start(Mode.builtinModes[1], now: 0)
        XCTAssertTrue(pair.service.begin(x.source))
        let expiry: UInt64 = 5_000_000_000
        XCTAssertNil(RecordingRequest.live(in: pair.store, now: expiry))

        var successor: RecordingRequest?
        pair.store.duringPublish = {
            pair.store.duringPublish = nil
            do { successor = try pair.start(Mode.builtinModes[1], now: expiry + 1) }
            catch { XCTFail("Could not start successor") }
        }
        x.reconcile(in: pair.store, recording: true, now: expiry, stop: { _ in XCTFail() }, finish: { outcome in
            XCTAssertEqual(ledger.publish(outcome, from: x.source, mailbox: pair.service, raw: "", duration: 0), .cancelled)
        })
        let y = try XCTUnwrap(successor)
        let handover = ledger.graceRequest(in: pair.store, now: expiry + 2)
        XCTAssertEqual(handover?.source, y.source)
        let idle = ledger.graceRequest(in: pair.store, now: expiry + 3)
        XCTAssertEqual(idle?.source, y.source)
        XCTAssertTrue(pair.service.begin(y.source))
        XCTAssertTrue(pair.keyboard.hasStarted(y.source))
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: expiry * 2 + 1))
    }

    @MainActor func testExpiredTimerWithoutLiveSuccessorHasNoGrace() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let ledger = RecordingLedger(file: pair.file)
        let x = try pair.start(Mode.builtinModes[1], now: 0)
        XCTAssertTrue(pair.service.begin(x.source))
        XCTAssertEqual(ledger.publish(.failure("offline"), from: x.source, mailbox: pair.service, raw: "", duration: 0),
                       .error("offline"))
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: 1))
        let expiry: UInt64 = 5_000_000_000
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: expiry))
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: expiry + 1))
        let y = try pair.start(Mode.builtinModes[1], now: expiry + 1)
        y.clear(in: pair.store)
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: expiry + 2))
    }

    @MainActor func testIdleExpiryBeforeKeyboardClaimDoesNotExtendFinishedRecording() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let ledger = RecordingLedger(file: pair.file)
        let x = try pair.start(Mode.builtinModes[1], oneShot: true, now: 0)
        XCTAssertTrue(pair.service.begin(x.source))
        XCTAssertTrue(x.send(to: pair.store, stop: true, now: 1_000_000_000))
        XCTAssertEqual(ledger.graceRequest(in: pair.store, now: 1_500_000_000)?.source, x.source)
        XCTAssertEqual(ledger.publish(.translated("Good morning"), from: x.source, mailbox: pair.service,
                                      raw: "早上好", duration: 1), .done("Good morning", warning: nil))

        // The timer fires with no active session and the keyboard still holding a live request.
        let expiry: UInt64 = 2_000_000_000
        XCTAssertEqual(RecordingRequest.live(in: pair.store, now: expiry)?.source, x.source)
        XCTAssertNil(ledger.graceRequest(in: pair.store, now: expiry))
        ledger.account(mailbox: pair.service) { _ in XCTFail("No receipt yet") }
        XCTAssertFalse(ledger.isEmpty)

        XCTAssertEqual(pair.poll(x), .done("Good morning", warning: nil))
        x.clear(in: pair.store)
        XCTAssertNil(RecordingRequest.latest(in: pair.store))
        XCTAssertEqual(pair.inserts, ["Good morning"])
        for _ in 0..<2 {
            ledger.account(mailbox: pair.service) { pair.saved.append($0) }
        }
        XCTAssertEqual(pair.saved.map(\.polishedText), ["Good morning"])
        let y = try pair.start(Mode.builtinModes[1], now: expiry + 1)
        XCTAssertEqual(ledger.graceRequest(in: pair.store, now: expiry + 2)?.source, y.source)
    }

    @MainActor func testInterruptionBeforeStopWakeupUsesStoredTimeExactlyOnce() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1], oneShot: true, now: 0)
        XCTAssertTrue(pair.service.begin(request.source))
        let stop: UInt64 = 1_500_000_000
        XCTAssertTrue(request.send(to: pair.store, stop: true, now: stop))
        var stops: [UInt64] = []
        // The call arrives first, followed by the delayed wakeup and a duplicate interruption.
        for interrupted in [true, false, true] {
            request.reconcile(in: pair.store, recording: !request.isClosed(in: pair.store),
                              interrupted: interrupted, now: stop + 1, stop: { time in
                stops.append(time)
                request.confirmClosed(in: pair.store)
            }, finish: { _ in XCTFail("Lost the saved stop") })
        }
        XCTAssertEqual(stops, [stop])
        var transcriptions = 0
        for _ in stops {
            let (outcome, _) = await request.process(
                owns: { RecordingRequest.live(in: pair.store, now: stop + 2)?.source == request.source },
                configured: { true }, canPolish: { true },
                transcribe: { transcriptions += 1; return "Guten Morgen" }, polish: { _ in "Good morning" }
            )
            XCTAssertEqual(pair.service.publish(outcome, from: request.source), .done("Good morning", warning: nil))
        }
        XCTAssertEqual(transcriptions, 1)
        pair.poll(request)
        XCTAssertEqual(pair.inserts, ["Good morning"])
    }

    @MainActor func testInterruptionWithoutStopFailsOnlyTheCurrentLiveRecording() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1], now: 0)
        XCTAssertTrue(pair.service.begin(request.source))
        request.reconcile(in: pair.store, recording: true, interrupted: true, now: 1,
                          stop: { _ in XCTFail() }, finish: { outcome in
            XCTAssertEqual(pair.service.publish(outcome, from: request.source),
                           .error("Recording interrupted (phone call or other audio)"))
        })
        guard case .error? = pair.poll(request) else { return XCTFail() }
        XCTAssertTrue(pair.inserts.isEmpty)

        let old = try pair.start(Mode.builtinModes[1], now: 2)
        XCTAssertTrue(old.send(to: pair.store, stop: true, now: 3))
        let next = try pair.start(Mode.builtinModes[1], now: 4)
        XCTAssertTrue(next.send(to: pair.store, stop: true, now: 5))
        @MainActor func assertCancelled(_ attempt: RecordingRequest, now: UInt64) {
            var cancellations = 0
            attempt.reconcile(in: pair.store, recording: true, interrupted: true, now: now,
                              stop: { _ in XCTFail() }, finish: { outcome in
                guard case .cancelled = outcome else { return XCTFail() }
                cancellations += 1
            })
            XCTAssertEqual(cancellations, 1)
        }
        assertCancelled(old, now: 6)
        assertCancelled(next, now: 5_000_000_004)
        let cancelled = try pair.start(Mode.builtinModes[1], now: 5_000_000_005)
        XCTAssertTrue(cancelled.send(to: pair.store, stop: true, now: 5_000_000_006))
        cancelled.clear(in: pair.store)
        XCTAssertTrue(pair.keyboard.cancel(cancelled.source))
        assertCancelled(cancelled, now: 5_000_000_007)
    }

    // MARK: - Silent cancellation (#1570)

    /// Stores every value, but synchronize() reports failure.
    private final class PessimisticStore: UserDefaults {
        override func synchronize() -> Bool {
            super.synchronize()
            return false
        }
    }

    /// Drops every write, as a denied shared container would.
    private final class ReadOnlyStore: UserDefaults {
        override func set(_ value: Any?, forKey key: String) {}
    }

    @MainActor func testStoredValuesDeliverOnceWhenSynchronizeReportsFailure() async throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(PessimisticStore(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let keyboard = RecordingMailbox(role: .keyboard, defaults: store, now: Date.init)
        let service = RecordingMailbox(role: .service, defaults: store, now: Date.init)
        let request = try XCTUnwrap(RecordingRequest.start(
            keyboard: keyboard, selected: Mode.builtinModes[1], oneShot: false, modes: Mode.builtinModes,
            aiEnabled: true, style: nil, globalLanguage: .auto
        ))
        XCTAssertTrue(request.send(to: store))
        XCTAssertTrue(service.begin(request.source))
        XCTAssertTrue(request.send(to: store, stop: true))
        XCTAssertEqual(service.publish(.transcript("Once"), from: request.source), .done("Once", warning: nil))
        var inserts: [String] = []
        for _ in 0..<2 { _ = request.poll(keyboard: keyboard, targetMatches: true) { inserts.append($0) } }
        XCTAssertEqual(inserts, ["Once"])
        var booked: [UUID] = []
        for _ in 0..<2 { service.account { booked.append($0) } }
        XCTAssertEqual(booked, [request.source.id])
    }

    @MainActor func testLostWritesAreStillReportedAsFailures() async throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(ReadOnlyStore(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let keyboard = RecordingMailbox(role: .keyboard, defaults: store, now: Date.init)
        let service = RecordingMailbox(role: .service, defaults: store, now: Date.init)
        let request = try XCTUnwrap(RecordingRequest.start(
            keyboard: keyboard, selected: Mode.builtinModes[1], oneShot: false, modes: Mode.builtinModes,
            aiEnabled: true, style: nil, globalLanguage: .auto
        ))
        XCTAssertFalse(request.send(to: store))
        XCTAssertFalse(service.begin(request.source))
        XCTAssertFalse(keyboard.cancel(request.source))
    }

    func testChangedIdentifierAloneIsNotAFieldChange() {
        let target = RecordingTarget(id: UUID(), context: 1)
        for _ in 0..<3 { XCTAssertEqual(target.check(id: UUID()) { 1 }, .same) }
        XCTAssertEqual(target.check(id: nil) { 1 }, .same)
        XCTAssertEqual(RecordingTarget(id: nil, context: 1).check(id: nil) { 1 }, .same)
    }

    func testEmptyFieldWithChangedIdentifierNeedsConfirmation() {
        let id = UUID()
        for start in [nil, 1] as [Int?] {
            for reported in [false, true] {
                var target = RecordingTarget(id: id, context: start)
                if reported { target.noteHostChange() }
                XCTAssertEqual(target.check(id: UUID()) { nil }, .unsure)
                XCTAssertEqual(target.check(id: nil) { nil }, .unsure)
                XCTAssertEqual(target.check(id: id) { nil }, .same, "Same identifier, only the cursor moved")
            }
        }
        XCTAssertEqual(RecordingTarget(id: id, context: nil).check(id: UUID()) { 1 }, .stop(.fieldUnconfirmed))
    }

    @MainActor private func hold(_ text: String, in pair: Pair) throws -> (RecordingLedger, HeldResult) {
        let ledger = RecordingLedger(file: pair.file)
        let request = try pair.start(Mode.builtinModes[1])
        XCTAssertTrue(pair.service.begin(request.source))
        _ = ledger.publish(.transcript(text), from: request.source, mailbox: pair.service, raw: text, duration: 1)
        let payload = request.poll(keyboard: pair.keyboard, targetMatches: true, hold: true) { pair.inserts.append($0) }
        XCTAssertEqual(payload, .done(text, warning: nil))
        pair.poll(request)
        request.clear(in: pair.store)
        XCTAssertEqual(pair.inserts, [], "Nothing is inserted before the tap")
        return (ledger, HeldResult(source: request.source, text: text, warning: nil))
    }

    @MainActor func testHeldResultInsertsOnceAndIsBookedOnlyAfterTheTap() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let (ledger, held) = try hold("Once", in: pair)
        ledger.account(mailbox: pair.service) { _ in XCTFail("Booked before the tap") }
        XCTAssertFalse(ledger.isEmpty, "History entry must survive until the tap")
        let late = held.taken.addingTimeInterval(HeldResult.lifetime - 1)
        XCTAssertTrue(held.insert(keyboard: pair.keyboard, now: late) { pair.inserts.append($0) })
        XCTAssertFalse(held.insert(keyboard: pair.keyboard, now: late) { pair.inserts.append($0) })
        XCTAssertEqual(pair.inserts, ["Once"])
        for _ in 0..<2 { ledger.account(mailbox: pair.service) { pair.saved.append($0) } }
        XCTAssertEqual(pair.saved.map(\.polishedText), ["Once"])
    }

    @MainActor func testDroppedHeldResultIsNeverInsertedOrBooked() async throws {
        enum Drop: CaseIterable { case discarded, newRecording, expired }
        for drop in Drop.allCases {
            let pair = try Pair()
            defer { pair.clean() }
            let (ledger, held) = try hold("Old", in: pair)
            var now = held.taken
            switch drop {
            case .discarded: XCTAssertTrue(pair.keyboard.cancel(held.source))
            case .newRecording: _ = try pair.start(Mode.builtinModes[1])
            case .expired: now += HeldResult.lifetime
            }
            XCTAssertEqual(held.expired(now: now), drop == .expired)
            XCTAssertFalse(held.insert(keyboard: pair.keyboard, now: now) { pair.inserts.append($0) })
            XCTAssertEqual(pair.inserts, [])
            ledger.account(mailbox: pair.service) { _ in XCTFail("Booked a dropped result") }
        }
    }

    @MainActor func testRecentStopIsShownOnceAndExpires() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let now = Date()
        XCTAssertNil(RecordingStop.takeRecent(in: pair.store, now: now))
        RecordingStop.fieldChanged.remember(in: pair.store, at: now)
        RecordingStop.keyboardClosed.remember(in: pair.store, at: now)
        XCTAssertEqual(RecordingStop.takeRecent(in: pair.store, now: now.addingTimeInterval(59)), .keyboardClosed)
        XCTAssertNil(RecordingStop.takeRecent(in: pair.store, now: now.addingTimeInterval(59)), "Shown once")
        for age in [60.0, 3600, -5] {
            RecordingStop.fieldChanged.remember(in: pair.store, at: now)
            XCTAssertNil(RecordingStop.takeRecent(in: pair.store, now: now.addingTimeInterval(age)))
            XCTAssertNil(RecordingStop.takeRecent(in: pair.store, now: now), "An expired note is cleared too")
        }
    }

    @MainActor func testOrphanedRequestIsDatedByItsLastRenewal() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let orphan = try pair.start(Mode.builtinModes[1], now: 1_000_000_000)
        let time = try XCTUnwrap(orphan.lastRenewal(in: pair.store, now: 91_000_000_000))
        XCTAssertEqual(time.timeIntervalSinceNow, -90, accuracy: 5)
        XCTAssertNil(orphan.lastRenewal(in: pair.store, now: 0), "The device restarted")
        orphan.clear(in: pair.store)
        XCTAssertNil(orphan.lastRenewal(in: pair.store))
    }

    func testRealFieldChangeStillStopsTheRecording() {
        let id = UUID()
        var target = RecordingTarget(id: id, context: 1)
        XCTAssertEqual(target.check(id: UUID()) { 2 }, .stop(.fieldUnconfirmed))
        XCTAssertEqual(target.check(id: id) { XCTFail("Field text read without need"); return 2 }, .same)
        target.noteHostChange()
        XCTAssertEqual(target.check(id: id) { 2 }, .same, "Text changed inside the same field")
        // Fields with the same text look alike, so a reported change always wins.
        XCTAssertEqual(target.check(id: UUID()) { 1 }, .stop(.fieldChanged))
        XCTAssertEqual(target.check(id: nil) { 1 }, .stop(.fieldChanged))
        var unknown = RecordingTarget(id: nil, context: 1)
        unknown.noteHostChange()
        XCTAssertEqual(unknown.check(id: nil) { 1 }, .stop(.fieldChanged))
    }

    @MainActor func testEachLostRequestHasItsOwnReason() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let request = try pair.start(Mode.builtinModes[1], now: 0)
        XCTAssertNil(request.interruption(in: pair.store, now: 4_999_999_999))
        XCTAssertNil(request.interruption(in: pair.store, now: 9_999_999_998), "Polling renews the lease")
        XCTAssertEqual(request.interruption(in: pair.store, now: 14_999_999_998), .leaseExpired)
        let next = try pair.start(Mode.builtinModes[1], now: 15_000_000_000)
        XCTAssertEqual(request.interruption(in: pair.store, now: 15_000_000_001), .superseded)
        next.clear(in: pair.store)
        XCTAssertEqual(next.interruption(in: pair.store, now: 15_000_000_002), .requestMissing)
    }

    func testStopCodesAreStableDistinctAndOnScreen() {
        XCTAssertEqual(RecordingStop.allCases.map(\.rawValue), Array(1...17))
        XCTAssertEqual(Set(RecordingStop.allCases.map(\.message)).count, 17)
        for stop in RecordingStop.allCases { XCTAssertTrue(stop.message.hasSuffix("(K\(stop.rawValue))")) }
        XCTAssertEqual(RecordingStop.fieldChanged.rawValue, 4)
        XCTAssertEqual(RecordingStop.noAnswer.rawValue, 13)
    }
}

extension RecordingDeliveryTests {
    @MainActor func testLimitsMatchAcrossBothDeliveryPaths() async throws {
        for kind in [ProviderLimit.quota, .minute] {
            for stage in ["speech", "polish", "translation"] {
                let pair = try Pair()
                defer { pair.clean() }
                let request = try pair.start(Mode.builtinModes[1], oneShot: stage == "translation")
                XCTAssertTrue(pair.service.begin(request.source))
                let error = VowriteError.limited(kind, "private diagnostic")
                let (outcome, _) = await request.process(
                    owns: { true }, configured: { true }, canPolish: { true },
                    transcribe: {
                        if stage == "speech" { throw error }
                        return "original"
                    }, polish: { _ in throw error }
                )
                let direct = outcome.payload(for: request.source.intent)
                XCTAssertEqual(pair.service.publish(outcome, from: request.source), direct)
                XCTAssertEqual(pair.poll(request), direct)
                if stage == "polish" {
                    XCTAssertEqual(direct, .done("original", warning: PolishFailureMessage.iosMessage(isTranslation: false)))
                    XCTAssertEqual(pair.inserts, ["original"])
                } else {
                    XCTAssertTrue(pair.inserts.isEmpty)
                    guard case .error(let code) = direct else { return XCTFail() }
                    let notice = try XCTUnwrap(LimitNotice(code))
                    XCTAssertEqual(notice.kind, kind)
                    XCTAssertEqual(notice.provider, stage == "speech" ? APIConfig.sttProvider : APIConfig.polishProvider)
                    XCTAssertEqual(notice.translation, stage == "translation")
                    XCTAssertFalse(code.contains("private diagnostic"))
                }
            }
        }
    }

    @MainActor func testRawExerciseSkipsPolishOnlyForDictation() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let original = try pair.start(Mode.builtinModes[1])
        XCTAssertTrue(original.forExercise(raw: false).useAI)
        let raw = original.forExercise(raw: true)
        XCTAssertEqual(raw.source, original.source)
        XCTAssertEqual(raw.mode.id, original.mode.id)
        XCTAssertFalse(raw.useAI)
        XCTAssertTrue(raw.ready(stt: true, polish: false))
        XCTAssertTrue(raw.ready(stt: true, polish: true) { XCTFail("Unexpected warmup") })
        let (output, _) = await raw.process(owns: { true }, configured: { true }, canPolish: { XCTFail(); return true },
            transcribe: { "original" }, polish: { _ in XCTFail(); return "" })
        XCTAssertEqual(output.payload(for: .dictation), .done("original", warning: nil))
        let translation = try pair.start(Mode.builtinModes[1], oneShot: true)
        XCTAssertTrue(translation.forExercise(raw: true).useAI)
    }
}

extension RecordingDeliveryTests {
    @MainActor func testDoubleTapEvenWhenOfflineFailureIsImmediate() {
        let first = ContinuousClock.now
        XCTAssertTrue(RecordingRetry.acceptsTap(after: nil, now: first))
        XCTAssertFalse(RecordingRetry.acceptsTap(after: first, now: first + .milliseconds(200)))
        XCTAssertTrue(RecordingRetry.acceptsTap(after: first, now: first + .milliseconds(500)))
    }

    @MainActor func testIflytekFailuresRetainAudioForRetry() async throws {
        for error in [IflytekError.timedOut, .incompleteResult] {
            let pair = try Pair()
            defer { pair.clean() }
            let request = try pair.start(Mode.builtinModes[1])
            let folder = pair.file.appendingPathExtension("audio")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let audio = DirectAudio()
            let file = try audio.write(in: folder)
            let retry = RecordingRetry(request, file: file, audio: audio)
            defer { retry.clear() }
            await withCheckedContinuation { done in
                retry.run({ _, _ in
                    (LimitNotice.failure(error, provider: .iflytek, translation: false), "")
                }, owns: { true }) { _, _, _ in done.resume() }
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
            XCTAssertTrue(retry.resume(request.retry(with: pair.keyboard.request(request.source.intent))))
        }
    }

    @MainActor func testWhichFailuresCanKeepSpeech() {
        for error: Error in [URLError(.notConnectedToInternet), URLError(.timedOut), VowriteError.apiError("private"),
                             VowriteError.limited(.quota, "private"), VowriteError.limited(.minute, "private")] {
            let outcome = LimitNotice.failure(error, provider: .groq, translation: false)
            guard case .failure(let code) = outcome else { return XCTFail() }
            XCTAssertTrue(RecordingRetry.eligible(code))
            XCTAssertFalse(code.contains("private"))
        }
        for error: Error in [CancellationError(), URLError(.cancelled), IflytekError.invalidCredentials,
                             VowriteError.recordingError("interruption")] {
            let outcome = LimitNotice.failure(error, provider: .groq, translation: false)
            if case .failure(let code) = outcome { XCTAssertFalse(RecordingRetry.eligible(code)) }
        }
        for code in ["Missing configuration", "No usable output", "Microphone unavailable", RecordingRetry.gone] {
            XCTAssertFalse(RecordingRetry.eligible(code))
        }
    }

    @MainActor func testRetryLeaseAndPrivateCleanup() async throws {
        enum End: CaseIterable { case discard, keyboardClosed, replaced, restart, expired, success }
        for reason in End.allCases {
            let pair = try Pair()
            defer { pair.clean() }
            var mode = Mode.builtinModes[1]
            mode.language = "de"
            mode.name = "My scene"
            let old = try pair.start(mode)
            let folder = pair.file.appendingPathExtension("audio")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let audio = DirectAudio()
            let file = try audio.write(in: folder)
            let retry = RecordingRetry(old, file: file, audio: audio)
            await withCheckedContinuation { done in
                retry.run({ _, _ in (.failure(RecordingRetry.providerFailure), "") }, owns: { true }) { _, _, _ in done.resume() }
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
            let next = old.retry(with: pair.keyboard.request(old.source.intent))
            XCTAssertEqual(next.mode, mode)
            XCTAssertEqual(next.useAI, old.useAI)
            XCTAssertNotEqual(next.source, old.source)
            switch reason {
            case .discard:
                old.clear(in: pair.store)
                XCTAssertFalse(retry.keep(for: RecordingRequest.live(in: pair.store)))
            case .keyboardClosed:
                XCTAssertFalse(retry.keep(for: RecordingRequest.live(in: pair.store, now: UInt64.max)))
            case .replaced:
                XCTAssertFalse(retry.keep(for: try pair.start(mode)))
            case .restart:
                DirectAudio.sweep(folder)
            case .expired:
                XCTAssertFalse(retry.keep(for: old, now: .now + .seconds(601)))
            case .success:
                XCTAssertTrue(pair.service.begin(old.source))
                XCTAssertTrue(next.send(to: pair.store))
                let live = try XCTUnwrap(RecordingRequest.live(in: pair.store))
                XCTAssertTrue(retry.keep(for: live))
                XCTAssertTrue(retry.resume(live))
                XCTAssertFalse(retry.resume(live))
                XCTAssertTrue(pair.service.begin(live.source))
                let ledger = RecordingLedger(file: pair.file)
                await withCheckedContinuation { done in
                    retry.run({ _, _ in (.transcript("Done"), "original") }, owns: { true }) { outcome, raw, duration in
                        ledger.publish(outcome, from: live.source, mailbox: pair.service, raw: raw, duration: duration, stamp: retry.stamp)
                        done.resume()
                    }
                }
                XCTAssertNotNil(pair.service.publish(.transcript("late"), from: old.source))
                XCTAssertNil(pair.poll(old))
                for _ in 0..<2 {
                    pair.poll(live)
                    ledger.account(mailbox: pair.service) { pair.saved.append($0) }
                }
                XCTAssertEqual(pair.inserts, ["Done"])
                XCTAssertEqual(pair.saved.map(\.rawTranscript), ["original"])
                XCTAssertEqual(pair.saved.first?.stamp?.id, old.source.id)
            }
            XCTAssertFalse(retry.resume(next))
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        }
    }

    @MainActor func testLateCompletionAfterTimeoutCannotDisplaceRetry() async throws {
        let pair = try Pair()
        defer { pair.clean() }
        let old = try pair.start(Mode.builtinModes[1])
        let audio = DirectAudio()
        let file = try audio.write(in: FileManager.default.temporaryDirectory)
        let retry = RecordingRetry(old, file: file, audio: audio)
        defer { retry.clear() }
        var late: CheckedContinuation<Void, Never>?
        var results: [RecordingMailbox.Payload] = []
        await withCheckedContinuation { done in
            retry.run({ _, owns in
                await withCheckedContinuation { late = $0 }
                XCTAssertFalse(owns())
                return (.transcript("late"), "old")
            }, timeout: .milliseconds(50), owns: { true }) { outcome, _, _ in
                results.append(outcome.payload(for: .dictation))
                if results.count == 1 { done.resume() }
            }
        }
        let next = old.retry(with: pair.keyboard.request(.dictation))
        XCTAssertTrue(retry.resume(next))
        late?.resume()
        await withCheckedContinuation { done in
            retry.run({ _, _ in (.transcript("new"), "new") }, owns: { true }) { outcome, _, _ in
                results.append(outcome.payload(for: .dictation))
                done.resume()
            }
        }
        XCTAssertEqual(results, [.error(RecordingRetry.providerFailure), .done("new", warning: nil)])
    }
}

extension RecordingDeliveryTests {
    @MainActor func testStandbyGraceRequiresBothRetainedFailureAndLiveKeyboard() async throws {
        for duration in BGServiceDuration.allCases where duration != .always {
            let pair = try Pair()
            defer { pair.clean() }
            let ledger = RecordingLedger(file: pair.file)
            let expiry = UInt64(duration.rawValue) * 1_000_000_000
            let request = try pair.start(Mode.builtinModes[1], now: expiry - 1_000_000_000)
            XCTAssertTrue(pair.service.begin(request.source))
            let audio = DirectAudio()
            let file = try audio.write(in: FileManager.default.temporaryDirectory)
            let retry = RecordingRetry(request, file: file, audio: audio)
            defer { retry.clear() }
            await withCheckedContinuation { done in
                retry.run({ _, _ in (.failure(RecordingRetry.providerFailure), "") }, owns: { true }) { outcome, raw, length in
                    ledger.publish(outcome, from: request.source, mailbox: pair.service, raw: raw, duration: length)
                    done.resume()
                }
            }
            // A terminal result can already have been claimed by the keyboard.
            XCTAssertEqual(pair.poll(request), .error(RecordingRetry.providerFailure))
            XCTAssertNil(ledger.graceRequest(in: pair.store, now: expiry))
            XCTAssertEqual(ledger.graceRequest(in: pair.store, retry: retry, now: expiry)?.source, request.source)
            XCTAssertFalse(retry.protectsStandby(for: pair.keyboard.request(.dictation)))
            XCTAssertFalse(retry.protectsStandby(for: request.source, now: .now + .seconds(601)))
            XCTAssertNil(ledger.graceRequest(in: pair.store, retry: retry, now: expiry + 5_000_000_000))
            retry.clear()
            XCTAssertNil(ledger.graceRequest(in: pair.store, retry: retry, now: expiry))
        }
    }

    @MainActor func testRetryDuringCallDependsOnHeartbeatAndAcknowledgementOnly() {
        var gate = PiPRecordingGate()
        gate.blocked = true
        XCTAssertFalse(gate.ready(now: 0, busy: false))
        let now = Date()
        func canWait(age: TimeInterval, started: Bool, elapsed: TimeInterval) -> Bool {
            RecordingRetry.canAwaitService(heartbeat: now.addingTimeInterval(-age), acknowledged: started, elapsed: elapsed, now: now)
        }
        XCTAssertTrue(canWait(age: 4.9, started: false, elapsed: 1))
        XCTAssertTrue(canWait(age: 2, started: true, elapsed: 295))
        XCTAssertFalse(canWait(age: 5, started: true, elapsed: 6))
        XCTAssertFalse(canWait(age: 1, started: false, elapsed: 5))
        XCTAssertFalse(canWait(age: 1, started: true, elapsed: 300))
    }

    @MainActor func testTenMinutesLimitsWaitingOnly() {
        let deadline = ContinuousClock.now + .seconds(600)
        XCTAssertFalse(RecordingRetry.expired(nil, running: false))
        XCTAssertFalse(RecordingRetry.expired(deadline, running: false, now: deadline - .milliseconds(1)))
        XCTAssertTrue(RecordingRetry.expired(deadline, running: false, now: deadline))
        XCTAssertFalse(RecordingRetry.expired(deadline, running: true, now: deadline))
        let finished = deadline + .seconds(20)
        XCTAssertFalse(RecordingRetry.expired(deadline, running: true, now: finished))
        XCTAssertTrue(RecordingRetry.expired(deadline, running: false, now: finished))
    }

    @MainActor func testRejectedKeyAndOversizedRecordingNeverOfferRetry() throws {
        func check(_ error: Error, _ rejection: RecordingRejection, translation: Bool = false) {
            let result = LimitNotice.failure(error, provider: .groq, translation: translation)
            guard case .failure(let code) = result else { return XCTFail() }
            XCTAssertEqual(code, rejection.rawValue)
            XCTAssertFalse(RecordingRetry.eligible(code))
        }
        let url = try XCTUnwrap(URL(string: "https://example.invalid"))
        for status in [401, 403, 413] {
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                       headerFields: ["X-Request-ID": "private"]))
            let error = ProviderHTTPErrorPolicy.publicError(context: .sttRequest, response: response)
            check(error, status == 413 ? .tooLong : .invalidKey)
            check(error, status == 413 ? .tooLong : .invalidKey, translation: true)
        }
        check(IflytekError.invalidCredentials, .invalidKey)
        check(VowriteError.apiError("Doubao Speech rejected the APP Key or its service permission."), .invalidKey)
        check(VowriteError.apiError("Qwen ASR supports recordings up to 5 minutes in the synchronous path."), .tooLong)
        check(VowriteError.apiError("Converted Doubao Speech audio exceeds the 100 MB limit."), .tooLong)
        check(VowriteError.apiError("录音文件过大（26.0MB），Whisper 限制 25MB。请缩短录音时间。"), .tooLong)
        XCTAssertNil(RecordingRejection.classify(VowriteError.apiError("STT API request failed (HTTP 503).")))
    }
}

extension RecordingDeliveryTests {
    @MainActor func testKeyboardThroughFirstSoundAndPiPStopOrCancel() throws {
        final class Mic: PiPRecordingMic {
            let state = PiPRecordingState()
            var closes = 0
            func open(into capture: PiPRecordingCapture) throws {}
            func close() { closes += 1 }
        }
        for translates in [false, true] {
            for cancel in [false, true] {
                let pair = try Pair()
                defer { pair.clean() }
                let mic = Mic()
                let core = PiPRecordingCore(mic: mic, log: PiPRecordingLog(store: pair.store))
                let request = try pair.start(Mode.builtinModes[1], oneShot: translates)
                var start = KeyboardMicStart.waiting(request.source.id, allowDirect: true)
                XCTAssertTrue(pair.service.begin(request.source))
                try core.openMic()
                let now = DispatchTime.now().uptimeNanoseconds
                [Float](repeating: 0.3, count: 1600).withUnsafeBufferPointer {
                    core.capture?.append($0, rate: 16000, start: now, now: now)
                }
                XCTAssertEqual(core.tick {
                    start.update(activeID: request.source.id.uuidString, elapsed: .milliseconds(300),
                                 sameField: true, directAvailable: true)
                }, .listening)
                XCTAssertEqual(start, .listening)
                XCTAssertEqual(pair.poll(request), .recording)
                if cancel {
                    request.clear(in: pair.store)
                    XCTAssertTrue(pair.keyboard.cancel(request.source))
                } else {
                    XCTAssertTrue(request.send(to: pair.store, stop: true))
                }
                request.reconcile(in: pair.store, recording: true, stop: { at in
                    XCTAssertNotNil(core.closeMic(since: at)?.take(before: at))
                    request.confirmClosed(in: pair.store)
                    _ = pair.service.publish(translates ? .translated("T") : .transcript("D"), from: request.source)
                }, finish: { outcome in
                    _ = core.closeMic()
                    _ = pair.service.publish(outcome, from: request.source)
                })
                XCTAssertEqual(mic.closes, 1)
                _ = pair.poll(request)
                XCTAssertEqual(pair.inserts, cancel ? [] : [translates ? "T" : "D"])
            }
        }
    }
}

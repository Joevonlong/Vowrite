#if os(macOS)
import AVFoundation
import XCTest
@testable import VowriteKit

final class NoInputTests: XCTestCase {
    func testInputProgressCountsSilenceAndAllowsBluetoothStartup() {
        var clock = InputProgress(start: 0)
        XCTAssertFalse(clock.lost(at: 4))
        XCTAssertTrue(clock.lost(at: 6))
        for second in 4...15 {
            clock.received(at: Double(second))
            XCTAssertFalse(clock.lost(at: Double(second) + 1, running: true))
        }
        XCTAssertFalse(clock.lost(at: 16.9))
        XCTAssertTrue(clock.lost(at: 17))
        clock.configurationChanged = true
        XCTAssertFalse(clock.lost(at: 16, running: true))
        XCTAssertTrue(clock.lost(at: 16, running: false))
    }

    func testRecorderTimeMustAdvance() {
        var clock = InputProgress(start: 0)
        clock.poll(1, at: 1)
        clock.poll(1, at: 2)
        XCTAssertTrue(clock.lost(at: 3))
        clock.poll(2, at: 3)
        XCTAssertFalse(clock.lost(at: 4))
    }

    func testMismatchedRatesAreRejectedBeforeTap() throws {
        let hardware = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        let output = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        XCTAssertThrowsError(try AudioEngine.validateInput(hardware: hardware, output: output))
        XCTAssertNoThrow(try AudioEngine.validateInput(hardware: hardware, output: hardware))
    }

    // Opt in only on a disposable Mac with audio passthrough disabled.
    func testMissingInputDoesNotStartOrCreateAudio() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOWRITE_NO_INPUT_TEST"] == "1")
        try XCTSkipUnless(AVCaptureDevice.default(for: .audio) == nil)
        let engine = AudioEngine()
        func recordings() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())
                .filter { $0.hasPrefix("vowrite_") && $0.hasSuffix(".m4a") })
        }
        let before = try recordings()
        for _ in 0..<2 {
            XCTAssertThrowsError(try engine.startRecording()) { error in
                XCTAssertEqual(error.localizedDescription, interfaceText("没有找到麦克风", "No microphone found"))
            }
            XCTAssertNil(engine.stopRecording())
        }
        XCTAssertEqual(try recordings(), before)
    }
}
#endif

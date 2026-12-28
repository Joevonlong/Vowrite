import AVFoundation
import XCTest
@testable import VowriteKit

final class DictationOutputTests: XCTestCase {
    func testReplacementOnlyRunsAfterOrdinaryPolish() {
        let translated = DictationOutput.finish("Apple", translation: true) { _ in
            XCTFail("Should not replace words in translations")
            return "苹果"
        }
        XCTAssertEqual(translated, "Apple")
        XCTAssertEqual(DictationOutput.finish("Apple", translation: false) {
            $0.replacingOccurrences(of: "Apple", with: "苹果")
        }, "苹果")
    }

    private func recording(voicedSeconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_000))
        buffer.frameLength = buffer.frameCapacity
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        // Sound begins well into the recording and crosses a read boundary.
        for i in 0..<Int(buffer.frameLength) {
            let time = Double(i) / format.sampleRate
            samples[i] = time >= 0.9 && time < 0.9 + voicedSeconds ? Float(0.1 * sin(880 * .pi * time)) : 0
        }
        try file.write(from: buffer)
        return url
    }

    func testVoiceEvidenceRescuesShortRepliesButNotSilenceOrClicks() async throws {
        for seconds in [0.0, 0.05, 0.45] {
            let url = try recording(voicedSeconds: seconds)
            defer { try? FileManager.default.removeItem(at: url) }
            for text in ["谢谢", "OK", "不要。不要。"] {
                let dropped = await HallucinationFilter.isHallucination(text, recording: url)
                XCTAssertEqual(dropped, seconds < 0.3, "\(text), \(seconds)")
            }
            let boilerplate = await HallucinationFilter.isHallucination("thanks for watching", recording: url)
            XCTAssertTrue(boilerplate)
            let ordinary = await HallucinationFilter.isHallucination("明天开会", recording: url)
            XCTAssertFalse(ordinary)
        }
    }

    func testUnreadableRecordingKeepsStrictFilter() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dropped = await HallucinationFilter.isHallucination("谢谢", recording: missing)
        XCTAssertTrue(dropped)
    }
}

import AVFoundation
import Foundation

/// Adds up how long a recording actually carries sound, frame by frame, so a
/// single knock or a long stretch of background noise does not count as speech.
public struct VoiceMeter {
    /// Short enough to isolate a click, long enough for a stable RMS.
    static let frameDuration: TimeInterval = 0.025
    /// -40 dBFS, the level `AudioEngine.wasSilent` already treats as silence;
    /// here it applies to every frame instead of the loudest moment.
    static let voicedRMS: Float = 0.01

    private let sampleRate: Double
    private let frameSize: Int
    private var energy: Float = 0
    private var count = 0
    private var voicedFrames = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        frameSize = Int(sampleRate * Self.frameDuration)
    }

    public mutating func add(_ sample: Float) {
        guard frameSize > 0 else { return }
        energy += sample * sample
        count += 1
        guard count == frameSize else { return }
        if (energy / Float(frameSize)).squareRoot() >= Self.voicedRMS { voicedFrames += 1 }
        energy = 0
        count = 0
    }

    /// `nil` when the sample rate makes measuring impossible.
    public var voicedDuration: TimeInterval? {
        frameSize > 0 ? Double(voicedFrames * frameSize) / sampleRate : nil
    }
}

public enum HallucinationFilter {
    /// Known Whisper hallucination phrases (lowercased, trimmed).
    /// Sources: OpenAI community reports, openai/whisper#1057, production blocklists.
    private static let blocklist: Set<String> = [
        // English
        "thank you", "thank you.", "thank you!", "thank you for watching",
        "thank you for watching.", "thank you for watching!", "thanks for watching",
        "thanks for watching.", "thanks for watching!", "thanks for listening",
        "thanks for listening.",
        // Subtitles boilerplate
        "subtitles by the amara.org community",
        "subtitles by", "subtitles made by",
        // French
        "sous-titres réalisés para la communauté d'amara.org",
        "sous-titres par la communauté d'amara.org",
        "merci.",
        // German
        "untertitel von", "vielen dank.",
        // Common single-word hallucinations
        "you", "the", "bye", "bye.", "bye-bye", "bye-bye.",
        "okay", "okay.", "ok", "ok.",
        "yeah", "yeah.", "yes", "yes.", "no", "no.",
        "hmm", "hmm.", "huh", "huh.",
        "ah", "ah.", "oh", "oh.", "uh", "uh.",
        // Blank audio markers
        "[blank_audio]", "[ blank_audio ]", "[silence]", "[ silence ]",
        // YouTube / podcast boilerplate
        "please subscribe", "please subscribe.", "like and subscribe",
        "like and subscribe.", "please like and subscribe.",
        "subscribe to my channel", "subscribe to my channel.",
        // Chinese/Japanese single-char hallucinations
        "谢谢", "谢谢。", "谢谢！",
        // Korean
        "감사합니다", "감사합니다.",
        // Music markers
        "♪", "♪♪", "♫",
        // Ellipsis / dots
        "...", "…",
    ]

    /// Short replies people really say, though silence also produces them.
    private static let spokenReplies: Set<String> = ["谢谢", "不要", "ok", "okay", "no"]
    /// A short word such as "OK" or "谢谢" is voiced for about 0.3–0.6 s, while
    /// a knock or tap rings for well under 0.2 s.
    private static let minimumVoicedDuration: TimeInterval = 0.3

    /// Returns true if the transcript appears to be a Whisper hallucination
    /// rather than genuine speech.
    /// - Parameter voicedDuration: Time the recording carries sound (`VoiceMeter`).
    ///   Enough of it lets a short reply through (said once or twice). `nil`
    ///   keeps the strict filter.
    public static func isHallucination(_ text: String, voicedDuration: TimeInterval? = nil) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()

        if let voicedDuration, voicedDuration >= minimumVoicedDuration, isSpokenReply(lowered) {
            return false
        }

        // 1. Exact match against known hallucination phrases
        if blocklist.contains(lowered) {
            return true
        }

        // 2. Punctuation/symbol-only transcripts ("!!!", "?!", "。。", "♪♪") are
        //    never real speech. Any letter or digit (incl. CJK/Hangul) counts as
        //    content, so genuine speech in any language is preserved.
        if !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .alphanumerics) == nil {
            return true
        }

        // 3. Repeated-token pattern: same short phrase repeated 2+ times
        //    e.g. "Thank you. Thank you. Thank you."
        if isRepeatedPhrase(lowered) {
            return true
        }

        return false
    }

    private static func isSpokenReply(_ lowered: String) -> Bool {
        let parts = lowered.split(whereSeparator: { "。.！!，, ".contains($0) }).map(String.init)
        guard let first = parts.first, spokenReplies.contains(first) else { return false }
        return parts.count <= 2 && parts.allSatisfy { $0 == first }
    }

    /// The app recorder can use either an engine tap or AVAudioRecorder.
    /// Check the saved audio off the main actor only for ambiguous replies.
    static func isHallucination(_ text: String, recording: URL) async -> Bool {
        guard isHallucination(text) else { return false }
        guard isSpokenReply(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()),
              let input = try? AVAudioFile(forReading: recording),
              let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 16_384)
        else { return true }

        var meter = VoiceMeter(sampleRate: input.processingFormat.sampleRate)
        while !Task.isCancelled {
            do {
                try input.read(into: buffer, frameCount: buffer.frameCapacity)
            } catch {
                return true
            }
            guard buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] else { break }
            for i in 0..<Int(buffer.frameLength) { meter.add(samples[i]) }
            if let duration = meter.voicedDuration, duration >= minimumVoicedDuration {
                return false
            }
        }
        return true
    }

    /// Detects text that is just the same short phrase repeated.
    /// e.g. "thank you. thank you. thank you." or "you you you you"
    private static func isRepeatedPhrase(_ text: String) -> Bool {
        // Split by common sentence delimiters
        let segments = text
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "！", with: ".")
            .replacingOccurrences(of: "!", with: ".")
            .split(separator: ".")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard segments.count >= 2 else {
            // Try space-separated tokens for "you you you you" pattern
            let words = text.split(separator: " ").map(String.init)
            if words.count >= 3, Set(words).count == 1 {
                return true
            }
            return false
        }

        // All segments are the same phrase
        let unique = Set(segments)
        if unique.count == 1 {
            // Check that the repeated phrase is short (likely hallucination, not real speech)
            if let phrase = unique.first, phrase.count <= 30 {
                return true
            }
        }

        return false
    }
}

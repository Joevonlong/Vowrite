import SwiftUI
import Combine
import os

/// Adapters may delete their input. Only the recording owner discards the original.
public struct RetryRecording: Sendable {
    private let source: URL
    public init(_ url: URL) { source = url }
    public func discard() { try? FileManager.default.removeItem(at: source) }

    public struct CopyFailure: LocalizedError {
        public var errorDescription: String? {
            interfaceText("无法复制录音，请检查可用空间后重试。", "Couldn’t copy the recording. Check free space and retry.")
        }
    }

    public func transcribe(_ recognize: (URL) async throws -> String) async throws -> String {
        try await transcribe(copy: FileManager.default.copyItem(at:to:), recognize)
    }

    // Initialize once per process, before any uploads. Originals live outside this directory.
    public static let mobileUploads = prepareUploads(in: FileManager.default.temporaryDirectory)
    static func prepareUploads(in root: URL) -> URL {
        let directory = root.appendingPathComponent("vowrite-transcription-uploads", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func transcribe(copy: (URL, URL) throws -> Void, center: NotificationCenter = .default,
                    _ recognize: (URL) async throws -> String) async throws -> String {
        try Task.checkCancellation()
        #if os(iOS)
        let directory = Self.mobileUploads
        #else
        let directory = source.deletingLastPathComponent()
        #endif
        let input = directory.appendingPathComponent("vowrite_\(UUID())").appendingPathExtension(source.pathExtension)
        #if os(macOS)
        let observer = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            try? FileManager.default.removeItem(at: input)
        }
        defer { center.removeObserver(observer) }
        #endif
        defer { try? FileManager.default.removeItem(at: input) }
        do {
            try copy(source, input)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: input.path)
            #endif
        } catch { throw CopyFailure() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await recognize(input)
        } onCancel: { try? FileManager.default.removeItem(at: input) }
    }
}

public enum VowriteState: Equatable {
    case idle
    case recording
    case processing
    case error(String)
}

/// BUG-017: pure mapping from failure kind to the user-facing message shown
/// when AI polish/translation is attempted, throws, and the pipeline falls
/// back to the raw (or replacement-corrected) transcript. A silent fallback
/// — success sound, no indication anything went wrong — is the exact defect
/// this fixes: the user must always be told when the text on screen isn't
/// what they expected.
///
/// Shared by `DictationEngine` (macOS/in-app iOS) and
/// `BackgroundRecordingService` (iOS keyboard-triggered background
/// recording) so both platforms use identical failure-kind wording, differing
/// only in the verb matching how each platform actually delivers the text —
/// macOS pastes ("output"), the iOS keyboard inserts directly ("input").
public enum PolishFailureMessage {
    /// macOS / in-app iOS wording — text is delivered via paste/clipboard.
    public static func macMessage(isTranslation: Bool) -> String {
        isTranslation ? "翻译失败，已输出原文" : "润色失败，已输出原文"
    }

    /// iOS keyboard wording — text is inserted directly into the text field.
    public static func iosMessage(isTranslation: Bool) -> String {
        isTranslation ? "翻译失败，已输入原文" : "润色失败，已输入原文"
    }
}

struct DictationOutput {
    var text: String
    let translation: Bool
    var warning: String?

    func record(raw: String, duration: TimeInterval, save: ((String, String, TimeInterval, Bool) -> Void)?) {
        save?(raw, text, duration, translation)
    }

    static func finish(
        _ text: String, translation: Bool, replace: (String) -> String = ReplacementManager.apply(to:)
    ) -> String {
        translation ? text : replace(text)
    }

    static func fallback(_ transcript: String, translation: Bool, error: Error) -> Self? {
        guard !Task.isCancelled, !(error is CancellationError) else { return nil }
        return Self(text: transcript, translation: translation,
                    warning: PolishFailureMessage.macMessage(isTranslation: translation))
    }
}

/// Opt-in for the interactive Mac overlay. Each stage has a fresh token so a
/// queued click, timer or provider result can only affect the stage it saw.
public struct DictationWait {
    public enum Phase { case recognizing, polishing, translating, cancelled, audioFailed, audioTimeout, translationFailed, permission, moved, inserted, saved, retained }
    public enum Action { case cancel, original, retry, here, close, timeout }
    enum Decision { case ignore, cancel, original, retry, here, close, retryAudio, retryTranslation }
    static let slow = 10, undo = 8, stop = 60, recognitionCap = 180
    public private(set) var phase: Phase = .recognizing
    public private(set) var id = UUID()
    public private(set) var start = ContinuousClock.now
    public let translation: Bool
    public private(set) var text = ""
    private var yielded = false
    private let duration: Double

    init(translation: Bool, duration: Double = 0) {
        self.translation = translation
        self.duration = duration
    }
    public var busy: Bool { [.recognizing, .polishing, .translating].contains(phase) }
    public var ownsEscape: Bool { handlesEscape(chord: false) }
    public func handlesEscape(chord: Bool) -> Bool { busy && (chord || !yielded) }
    public var card: Bool { phase == .moved || phase == .permission || phase == .translationFailed }
    public var canRetryAudio: Bool { [.retained, .audioFailed, .audioTimeout].contains(phase) || (phase == .cancelled && text.isEmpty) }
    // Allow half the audio duration for long recordings, up to three minutes.
    var limit: Int { phase == .recognizing ? max(Self.stop, min(Self.recognitionCap, Int(duration / 2))) : Self.stop }
    var delay: Int? {
        switch phase {
        case .cancelled: return Self.undo
        case .inserted, .saved: return 3
        default: return busy ? limit : nil
        }
    }
    public func seconds(at time: ContinuousClock.Instant = .now) -> Int? {
        let elapsed = Int((time - start).components.seconds)
        return elapsed >= Self.slow ? elapsed : nil
    }
    mutating func yieldEscape() { yielded = true }
    mutating func recognized(_ raw: String) {
        text = raw
        change(translation ? .translating : .polishing)
    }
    mutating func change(_ next: Phase, text: String? = nil) {
        phase = next
        id = UUID()
        start = .now
        if let text { self.text = text }
    }
    func expired(at time: ContinuousClock.Instant = .now) -> Bool {
        busy && time - start >= .seconds(limit)
    }
    func accepts(_ token: UUID) -> Bool { busy && id == token }
    func decision(_ action: Action, id token: UUID, at time: ContinuousClock.Instant = .now) -> Decision {
        guard token == id else { return .ignore }
        switch action {
        case .cancel: return busy ? .cancel : .ignore
        case .timeout:
            guard expired(at: time) else { return .ignore }
            return phase == .recognizing ? .retryAudio : translation ? .retryTranslation : .original
        case .original:
            switch phase {
            case .polishing: return time - start >= .milliseconds(500) ? .original : .ignore
            case .cancelled: return !text.isEmpty && time - start < .seconds(Self.undo) ? .original : .ignore
            case .translationFailed: return .original
            default: return .ignore
            }
        case .retry: return canRetryAudio || phase == .translationFailed ? .retry : .ignore
        case .here: return phase == .moved ? .here : .ignore
        case .close: return busy ? .ignore : .close
        }
    }

    public enum Match { case field, window, app, unsafe }
    public static func match<T: Equatable>(app: Bool, window: (T?, T?), field: (T?, T?), navigated: Bool) -> Match {
        guard app else { return .unsafe }
        if let a = window.0, let b = window.1, a != b { return .unsafe }
        if let a = field.0, let b = field.1 { return a == b ? .field : .unsafe }
        if navigated { return .unsafe }
        return window.0 != nil && window.1 != nil ? .window : .app
    }
}

@MainActor public protocol InteractiveOutput: TextOutputProvider {
    var permissionMissing: Bool { get }
    func insert(_ text: String, atCursor: Bool) -> Bool
}

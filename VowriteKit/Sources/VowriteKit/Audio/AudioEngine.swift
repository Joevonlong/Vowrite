import AVFoundation
import Foundation
import os
#if os(macOS)
import CoreAudio
#endif

public final class AudioEngine {
    private let logger = Logger(subsystem: "com.vowrite.kit", category: "audio")

    private var audioEngine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var audioRecorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var outputURL: URL?
    private var usingRecorderFallback = false
    public private(set) var currentLevel: Float = 0

    /// Peak RMS audio level observed during the current recording session.
    /// Used to detect silence — if peakRMS < 0.01 after recording, no speech was detected.
    public private(set) var peakRMS: Float = 0

    /// Returns true if the recording session contained no meaningful audio (all silence).
    public var wasSilent: Bool { peakRMS < 0.01 }

    /// Count of `AVAudioFile.write(from:)` failures during the current recording
    /// session. Written from the audio render thread inside `installTap`, read
    /// from the main thread via `hadWriteFailures` — guarded by `writeFailureLock`
    /// since it's a genuine cross-thread counter (unlike `currentLevel`/`peakRMS`
    /// above, a dropped write here must never be silently lost).
    private let writeFailureLock = NSLock()
    private var writeFailureCount = 0

    /// True if one or more audio buffers failed to write to disk during the
    /// current recording session (e.g. disk full, sandbox revoked). The
    /// resulting file may be truncated or empty even though recording appeared
    /// to run normally. Reset by `startRecording()`.
    public var hadWriteFailures: Bool {
        writeFailureLock.lock()
        defer { writeFailureLock.unlock() }
        return writeFailureCount > 0
    }

    /// When false, AudioEngine will NOT configure or deactivate the AVAudioSession.
    /// Set to false when an external caller (e.g. BackgroundRecordingService) manages the session.
    public var manageAudioSession: Bool = true

    #if os(macOS)
    public private(set) var usedDefaultMicrophone = false
    private var preferredUID = ""

    static func needsDefault<Device>(_ uid: String, resolve: (String) -> Device?,
                                     bind: (Device) -> Bool) -> Bool {
        guard !uid.isEmpty else { return false }
        guard let device = resolve(uid) else { return true }
        return !bind(device)
    }

    static func validHardwareFormat(rate: Double, channels: AVAudioChannelCount) -> Bool {
        rate.isFinite && rate > 0 && channels > 0
    }

    private enum InputError: Error { case incompatibleFormat }

    // Some multichannel AAC encoders accept the file settings but fail on the first write.
    static func checkAACWriting(_ settings: [String: Any]) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: settings)
            guard let silence = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)
            else { throw InputError.incompatibleFormat }
            silence.frameLength = silence.frameCapacity
            for buffer in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            try file.write(from: silence)
        }
        guard try AVAudioFile(forReading: url).length > 0 else { throw InputError.incompatibleFormat }
    }

    static func checkedInput<Input>(_ make: () -> Input?) throws -> Input {
        for _ in 0..<2 {
            if let input = make() { return input }
        }
        throw InputError.incompatibleFormat
    }

    private func selectedInput() -> (AVAudioEngine, AVAudioInputNode, AVAudioFormat)? {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        usedDefaultMicrophone = Self.needsDefault(preferredUID, resolve: Self.inputDevice) { device in
            do {
                try node.auAudioUnit.setDeviceID(device)
                return true
            } catch { return false }
        }
        // After setDeviceID the output bus can still describe the previous device.
        // installTap applies the hardware format to this unconnected output bus.
        let hardware = node.inputFormat(forBus: 0)
        guard Self.validHardwareFormat(rate: hardware.sampleRate, channels: hardware.channelCount) else { return nil }
        return (engine, node, hardware)
    }

    private static func inputDevice(_ uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var key = uid as CFString
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        let status = withUnsafePointer(to: &key) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }
    #endif

    public init() {}

    public func startRecording() throws {
        #if os(iOS)
        if manageAudioSession {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.record, mode: .default)
            } catch {
                logger.error("session .record failed (\(error.localizedDescription, privacy: .public)), trying .playAndRecord")
                try session.setCategory(.playAndRecord, mode: .default)
            }
            try session.setActive(true)
            logger.debug("session configured (manageAudioSession=true)")
        } else {
            logger.debug("skipping session setup (manageAudioSession=false)")
        }
        #endif

        #if os(macOS)
        preferredUID = UserDefaults.standard.string(forKey: "selectedMicrophoneID") ?? ""
        #endif
        peakRMS = 0
        writeFailureLock.lock()
        writeFailureCount = 0
        writeFailureLock.unlock()

        // Try AVAudioEngine first; always fall back to AVAudioRecorder on failure.
        // AVAudioEngine can fail even in the main app on some devices/iOS versions.
        do {
            try startWithAudioEngine()
            usingRecorderFallback = false
            logger.debug("AVAudioEngine started successfully")
        } catch {
            logger.error("AVAudioEngine failed (\(error.localizedDescription, privacy: .public)), falling back to AVAudioRecorder")
            try startWithAudioRecorder()
            #if os(macOS)
            usedDefaultMicrophone = !preferredUID.isEmpty
            #endif
            usingRecorderFallback = true
            logger.notice("AVAudioRecorder started successfully (fallback)")
        }
    }

    // MARK: - AVAudioEngine path (macOS + iOS main app)

    private func startWithAudioEngine() throws {
        #if os(macOS)
        let engine: AVAudioEngine
        let inputNode: AVAudioInputNode
        let format: AVAudioFormat
        if preferredUID.isEmpty {
            usedDefaultMicrophone = false
            engine = AVAudioEngine()
            inputNode = engine.inputNode
            format = inputNode.outputFormat(forBus: 0)
        } else {
            (engine, inputNode, format) = try Self.checkedInput(selectedInput)
        }
        #else
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        #endif

        let tempDir = FileManager.default.temporaryDirectory
        let url = tempDir.appendingPathComponent("vowrite_\(UUID().uuidString).m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        #if os(macOS)
        if !preferredUID.isEmpty && format.channelCount > 2 {
            try Self.checkAACWriting(settings)
        }
        #endif
        let file = try AVAudioFile(forWriting: url, settings: settings)

        // Open the file before installing the tap so unsupported AAC layouts can fall back cleanly.
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            do {
                try file.write(from: buffer)
            } catch {
                self?.recordWriteFailure()
            }
            self?.updateLevel(buffer: buffer)
        }

        #if os(macOS)
        do {
            try engine.start()
        } catch {
            if !preferredUID.isEmpty { inputNode.removeTap(onBus: 0) }
            throw error
        }
        #else
        try engine.start()
        #endif
        self.audioEngine = engine
        self.audioFile = file
        self.outputURL = url
    }

    // MARK: - AVAudioRecorder fallback (keyboard extensions)

    private func startWithAudioRecorder() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let url = tempDir.appendingPathComponent("vowrite_\(UUID().uuidString).m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]

        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true

        guard recorder.record() else {
            throw NSError(domain: "com.vowrite.audio", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "AVAudioRecorder.record() returned false"])
        }

        // Poll meters for audio level
        let timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self, weak recorder] _ in
            guard let self, let recorder = recorder, recorder.isRecording else { return }
            recorder.updateMeters()
            let db = recorder.averagePower(forChannel: 0)
            // Convert dB to linear RMS for silence detection (dB is negative, -160 = silence)
            let rms = pow(10.0, db / 20.0)
            self.peakRMS = max(self.peakRMS, rms)
            let output: Float = db > -45 ? Float.random(in: 0.6...1.0) : 0.0
            DispatchQueue.main.async {
                self.currentLevel = output
            }
        }

        self.audioRecorder = recorder
        self.meterTimer = timer
        self.outputURL = url
    }

    public func stopRecording() -> URL? {
        if usingRecorderFallback {
            meterTimer?.invalidate()
            meterTimer = nil
            audioRecorder?.stop()
            audioRecorder = nil
        } else {
            audioEngine?.inputNode.removeTap(onBus: 0)
            audioEngine?.stop()
            audioEngine = nil
            audioFile = nil
        }

        currentLevel = 0

        #if os(iOS)
        if manageAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false)
            logger.debug("session deactivated (manageAudioSession=true)")
        } else {
            logger.debug("skipping session deactivation (manageAudioSession=false)")
        }
        #endif

        return outputURL
    }

    /// Called from the audio render thread (inside the `installTap` closure)
    /// when `AVAudioFile.write(from:)` throws. Thread-safe via `writeFailureLock`.
    /// Internal (not `private`) so tests can exercise the counter directly —
    /// driving the real tap requires live microphone hardware unavailable in CI.
    func recordWriteFailure() {
        writeFailureLock.lock()
        writeFailureCount += 1
        writeFailureLock.unlock()
    }

    private func updateLevel(buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)

        var peak: Float = 0
        var sum: Float = 0
        for i in 0..<count {
            let sample = channelData[i]
            let abs = fabsf(sample)
            if abs > peak { peak = abs }
            sum += sample * sample
        }

        // Track peak RMS across the entire recording session for silence detection
        let rms = count > 0 ? sqrt(sum / Float(count)) : 0
        peakRMS = max(peakRMS, rms)

        // Any sound above noise floor → random high value (0.6-1.0) each frame
        // Silent → 0. This keeps the waveform constantly jumping while speaking.
        let db = 20 * log10f(max(peak, 1e-6))
        let output: Float = db > -45 ? Float.random(in: 0.6...1.0) : 0.0

        DispatchQueue.main.async { [weak self] in
            self?.currentLevel = output
        }
    }
}

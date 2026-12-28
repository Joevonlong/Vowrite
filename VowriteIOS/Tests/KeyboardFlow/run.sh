#!/bin/bash
# bash VowriteIOS/Tests/KeyboardFlow/run.sh [commit] from the repository root.
# Requires XcodeGen and iOS 27.2. Set DUO=1 for the dedicated Duo runtime.
# This builds only for a new simulator. Never install this fixture on a device.
set -euo pipefail
test -d VowriteKeyboard
if xcrun simctl list devices booted | grep -q "(Booted)"; then echo "Another simulator is running"; exit 1; fi
here="$PWD/VowriteIOS/Tests/KeyboardFlow"
work=$(mktemp -d)
id=""
cleanup() {
    if [[ -n "$id" ]]; then xcrun simctl delete "$id"; fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/src"
git archive "${1:-HEAD}" VowriteIOS VowriteKeyboard VowriteKit | tar -xf - -C "$work/src"
cp "$here"/{project.yml,Probe.swift} "$work/"
cd "$work"
# Only replace audio devices and external services in the disposable copy.
cd src
svc=VowriteIOS/Sources/Services
kb=VowriteKeyboard/Sources
sed -i '' '/if hasCompletedOnboarding && setupStep < 0 {/c\
            if CommandLine.arguments.contains("probe") {\
                VStack { TextField("Input", text: $sample).textFieldStyle(.roundedBorder)\
                    Button("Dismiss input") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }\
                    TimelineView(.periodic(from: .now, by: 0.2)) { _ in\
                        Text(VowriteStorage.defaults.string(forKey: "capture") ?? "idle")\
                    }; Spacer()\
                }.onAppear {\
                    VowriteStorage.defaults.set(CommandLine.arguments.contains("silent"), forKey: "silent")\
                    VowriteStorage.defaults.set(CommandLine.arguments.contains("unsure"), forKey: "unsure")\
                    VowriteStorage.defaults.set(CommandLine.arguments.contains("external"), forKey: "external")\
                    if CommandLine.arguments.contains("direct") { BackgroundRecordingIPC.shared.serviceActive = false }\
                    else { appState.backgroundService.activate() }\
                }\
            } else if hasCompletedOnboarding \&\& setupStep < 0 {
    /@State private var selectedTab:/i\
    @State private var sample = CommandLine.arguments.contains("delete") ? "Vowrite" : ""
' VowriteIOS/Sources/App/VowriteApp.swift
sed -i '' 's/switch AVAudioApplication.shared.recordPermission {/switch AVAudioApplication.recordPermission.granted {/
    s/service.ipc.activeSessionId = request.source.id.uuidString/if CommandLine.arguments.contains("lag") { VowriteStorage.defaults.set("heard", forKey: "capture") } else { service.ipc.activeSessionId = request.source.id.uuidString }/
' $svc/PiPTrialService.swift
sed -i '' '/import AVKit/a\
import VowriteKit
    /func start() throws {/a\
        if !CommandLine.arguments.contains("external") { core.standby(true); return }\
        if !AVPictureInPictureController.isPictureInPictureSupported() {\
            VowriteStorage.defaults.set("PiP unsupported", forKey: "capture")\
            assertion = UIApplication.shared.beginBackgroundTask { [weak self] in\
                if let self { UIApplication.shared.endBackgroundTask(self.assertion) }\
            }\
            core.standby(true)\
            return\
        }
    /func open(into capture:/,/^    }/c\
    private var assertion = UIBackgroundTaskIdentifier.invalid\
    private var synthetic: Timer?\
    func open(into capture: PiPRecordingCapture) throws {\
        VowriteStorage.defaults.set("app-open", forKey: "capture")\
        guard !VowriteStorage.defaults.bool(forKey: "silent") else { return }\
        synthetic = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in\
            let now = DispatchTime.now().uptimeNanoseconds\
            [Float](repeating: 0.25, count: 800).withUnsafeBufferPointer { capture.append($0, rate: 16000, start: now - 50000000, now: now) }\
        }\
    }
    /func close() {/a\
        synthetic?.invalidate()\
        VowriteStorage.defaults.set("app-closed", forKey: "capture")
' $svc/PiPTrialSession.swift
sed -i '' '/func isConfigured(warmUp:/,/^    }/c\
    @MainActor func isConfigured(warmUp: () -> Void = {}) -> Bool { true }
' $svc/RecordingDelivery.swift
sed -i '' '/let config = ModeConfig(from: mode)/,/^    }/c\
        return (mode.isTranslation ? .translated("Translated") : .transcript("Dictated"), "Dictated")\
    }
' $svc/DirectRecording.swift
sed -i '' '/private var directAvailable: Bool {/,/^    }/c\
    private var directAvailable: Bool { !VowriteStorage.defaults.bool(forKey: "external") }
    /private static func documentID(_ proxy:/a\
        if VowriteStorage.defaults.bool(forKey: "unsure") { return nil }
    /proxy.perform(#selector/s/^        proxy/        return proxy/
    /let sttConfig = APIConfig.stt/d
    /isConfigured = sttConfig/c\
        isConfigured = true
' $kb/KeyboardState.swift
sed -i '' '/import WebKit/a\
import VowriteKit
    /func open() {/,/^    }/c\
    func open() { VowriteStorage.defaults.set("direct-open", forKey: "capture") }
    /func keepAlive()/c\
    func keepAlive() {\
        if !VowriteStorage.defaults.bool(forKey: "silent") { onAudio?(Data(repeating: 32, count: 3200), 16000) }\
    }
    /func close(_ done:/a\
        VowriteStorage.defaults.set("direct-closed", forKey: "capture")
' $kb/Utilities/WebMic.swift
grep -q 'private var synthetic: Timer?' "$svc/PiPTrialSession.swift"
grep -q 'direct-open' "$kb/Utilities/WebMic.swift"
grep -q 'translated("Translated")' "$svc/DirectRecording.swift"
cd ..
xcodegen generate
device=iPhone-16
runtime=iOS-27-2
if [[ ${DUO:-0} == 1 ]]; then device=iPhone-Duo; runtime=iOS-27-2-iPhone19-4; fi
id=$(xcrun simctl create StopFlow "com.apple.CoreSimulator.SimDeviceType.$device" "com.apple.CoreSimulator.SimRuntime.$runtime")
if [[ -n ${SIM_LITE:-} ]]; then python3 "$SIM_LITE" on "$id"; fi
args=(-project Walk.xcodeproj -scheme Walk -derivedDataPath dd -jobs 4 -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO)
xcodebuild "${args[@]}" build-for-testing
uptime | tee /dev/stderr | awk '{exit !($(NF-2)+0 <= 30)}' || { echo "High load, retry later"; exit 1; }
xcrun simctl bootstatus "$id" -b
xcrun simctl ui "$id" appearance dark
xcodebuild "${args[@]}" test-without-building

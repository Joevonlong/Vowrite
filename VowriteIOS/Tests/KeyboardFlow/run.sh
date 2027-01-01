#!/bin/bash
# bash VowriteIOS/Tests/KeyboardFlow/run.sh [commit] from the repository root.
# Requires XcodeGen and iOS 27.2. Set DUO=1 for the dedicated Duo runtime.
# UPGRADE_DAY=1 runs just setup and the day-of-upgrade history regression.
# This builds only for a new simulator. Never install this fixture on a device.
set -euo pipefail
test -d VowriteKeyboard
if xcrun simctl list devices booted | grep -q "(Booted)"; then echo "Another simulator is running"; exit 1; fi
here="$PWD/VowriteIOS/Tests/KeyboardFlow"
work=$(mktemp -d)
id=""
cleanup() {
    if [[ -n "$id" ]]; then
        xcrun simctl shutdown "$id" || true
        xcrun simctl delete "$id"
    fi
    rm -rf "$work"
}
trap cleanup EXIT
require_probe() {
    local file=$1 marker
    shift
    for marker in "$@"; do
        if ! grep -Fq -- "$marker" "$file"; then
            echo "KeyboardFlow instrumentation missing in $file: $marker" >&2
            exit 1
        fi
    done
}
mkdir "$work/src"
git archive "${1:-HEAD}" VowriteIOS VowriteKeyboard VowriteKit | tar -xf - -C "$work/src"
cp "$here"/{project.yml,Probe.swift} "$work/"
if [[ ${UPGRADE_DAY:-0} == 1 ]]; then
    mkdir "$work/legacy"
    git archive 24db359 VowriteIOS VowriteKeyboard VowriteKit | tar -xf - -C "$work/legacy"
    cat "$here/UpgradeDay.swift" >> "$work/Probe.swift"
    # Add only fixture input to the legacy app, using its own SwiftData schema and store.
    sed -i '' '/_appState = StateObject(wrappedValue: AppState())/c\
        let state = AppState()\
        _appState = StateObject(wrappedValue: state)\
        let context = state.modelContainer.mainContext\
        for text in ["The ferry is blue.", "The pier is quiet.", "The tide is low."] {\
            context.insert(DictationRecord(rawTranscript: text, polishedText: text, duration: 5, detectedLanguage: "en"))\
        }\
        try! context.save()\
        VowriteStorage.defaults.set(true, forKey: "hasCompletedOnboarding")
' "$work/legacy/VowriteIOS/Sources/App/VowriteApp.swift"
    require_probe "$work/legacy/VowriteIOS/Sources/App/VowriteApp.swift" 'The ferry is blue.'
fi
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
                    VowriteStorage.defaults.set(CommandLine.arguments.contains("rejectOnce"), forKey: "rejectOnce")\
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
sed -i '' '/func start() throws {/a\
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
        if VowriteStorage.defaults.bool(forKey: "rejectOnce") {\
            VowriteStorage.defaults.set(false, forKey: "rejectOnce")\
            return (.failure(RecordingRetry.providerFailure), "")\
        }\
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
# Verify every substitution before building, including the offline provider guards.
require_probe VowriteIOS/Sources/App/VowriteApp.swift 'TextField("Input"' '@State private var sample ='
require_probe "$svc/PiPTrialService.swift" 'switch AVAudioApplication.recordPermission.granted' 'arguments.contains("lag")'
require_probe "$svc/PiPTrialSession.swift" 'arguments.contains("external")' '"app-open"' '"app-closed"'
require_probe "$svc/RecordingDelivery.swift" 'func isConfigured(warmUp: () -> Void = {}) -> Bool { true }'
require_probe "$svc/DirectRecording.swift" 'translated("Translated")'
require_probe "$kb/KeyboardState.swift" 'directAvailable: Bool { !VowriteStorage' 'bool(forKey: "unsure")' \
    'return proxy.perform(#selector' 'isConfigured = true'
if grep -Fq 'let sttConfig = APIConfig.stt' "$kb/KeyboardState.swift"; then
    echo "KeyboardFlow failed to remove live STT configuration in KeyboardState.swift" >&2
    exit 1
fi
require_probe "$kb/Utilities/WebMic.swift" 'import VowriteKit' '"direct-open"' 'onAudio?(Data(repeating: 32' '"direct-closed"'
cd ..
xcodegen generate
device=iPhone-16
runtime=iOS-27-2
if [[ ${DUO:-0} == 1 ]]; then device=iPhone-Duo; runtime=iOS-27-2-iPhone19-4; fi
id=$(xcrun simctl create StopFlow "com.apple.CoreSimulator.SimDeviceType.$device" "com.apple.CoreSimulator.SimRuntime.$runtime")
if [[ -n ${SIM_LITE:-} ]]; then python3 "$SIM_LITE" on "$id"; fi
args=(-project Walk.xcodeproj -scheme Walk -derivedDataPath dd -jobs 4 -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO)
if [[ ${DUO_CYCLE:-0} == 1 ]]; then
    [[ ${DUO_POSE:-} == open && ${DUO:-0} == 1 ]] || { echo "Use DUO=1 DUO_POSE=open for DUO_CYCLE"; exit 1; }
    args+=('OTHER_SWIFT_FLAGS=$(inherited) -DDUO_CYCLE')
fi
if [[ ${UPGRADE_DAY:-0} == 1 ]]; then
    xcodebuild -project legacy/VowriteIOS/VowriteIOS.xcodeproj -scheme VowriteIOS -configuration Debug \
        -destination "platform=iOS Simulator,id=$id" -derivedDataPath baseline -jobs 4 -skipPackageUpdates build
fi
xcodebuild "${args[@]}" build-for-testing
uptime | tee /dev/stderr | awk '{exit !($(NF-2)+0 <= 30)}' || { echo "High load, retry later"; exit 1; }
if [[ -n ${DUO_POSE:-} ]]; then
    # bootstatus can finish before the Duo is ready to accept hinge events.
    bash "${DUO_TOOL:?Set DUO_TOOL to duo.sh}" boot "$id"
    bash "$DUO_TOOL" pose "$id" "$DUO_POSE" || bash "$DUO_TOOL" pose "$id" "$DUO_POSE"
else
    xcrun simctl bootstatus "$id" -b
fi
xcrun simctl ui "$id" appearance dark
if [[ ${UPGRADE_DAY:-0} == 1 ]]; then
    xcrun simctl install "$id" baseline/Build/Products/Debug-iphonesimulator/VowriteIOS.app
    xcrun simctl launch "$id" com.vowrite.ios
    sleep 7
    xcrun simctl terminate "$id" com.vowrite.ios
    args+=(-only-testing:Probe/Probe/testAdd -only-testing:Probe/Probe/testUpgradeDay)
fi
if [[ ${DUO_CYCLE:-0} == 1 ]]; then
    xcodebuild "${args[@]}" test-without-building 2>&1 | while IFS= read -r line; do
        echo "$line"
        case "$line" in
            "DUO_POSE closed"|"DUO_POSE open") bash "$DUO_TOOL" pose "$id" "${line##* }" ;;
            "DUO_POSE portrait"|"DUO_POSE landscape") bash "$DUO_TOOL" rotate "$id" "${line##* }" ;;
        esac
    done
else
    xcodebuild "${args[@]}" test-without-building
fi

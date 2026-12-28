import VowriteKit
import SwiftUI
import AVFoundation

/// Native status menu keeps macOS focus, submenu, and keyboard behavior.
struct VowriteMenuView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var modeManager = ModeManager.shared

    private var sessionActive: Bool { appState.isRecording || appState.state == .processing }

    private var autoPaste: Binding<Bool> {
        Binding(
            get: { modeManager.currentMode.autoPaste },
            set: { enabled in
                var mode = modeManager.currentMode
                mode.autoPaste = enabled
                modeManager.updateMode(mode)
            }
        )
    }

    @AppStorage("selectedMicrophoneID") private var mic = ""
    @State private var microphone = ""

    var body: some View {
        let hotkey = appState.hotkeyManager
        if let issue = appState.setup.issue ?? appState.setup.translationIssue {
            Button(issue + interfaceText("，去处理", " — Fix")) { WindowHelper.openMainWindow(destination: .models) }
            Divider()
        }
        if case .error(let message) = appState.state { Text(message) }
        if appState.isRecording {
            Button(interfaceText("完成录音", "Finish recording") + "  " + MacHotkeyManager.dictateHotkeyDisplayString) { appState.stopRecording() }
            Button(interfaceText("取消录音", "Cancel recording")) { appState.cancelRecording() }
        } else if let wait = appState.wait, wait.busy {
            ProcessingActions(wait: wait)
        } else if appState.state != .processing {
            RecoveryActions()
            Button(interfaceText("开始说话", "Start speaking") + "  " + MacHotkeyManager.dictateHotkeyDisplayString) {
                appState.toggleRecording()
            }.disabled(!appState.setup.ready)
            let shortcut = HotkeyDisplay.string(keyCode: hotkey.translateKeyCode, modifiers: hotkey.translateModifiers)
            Button(interfaceText("说话并翻译", "Speak and translate") + "  " + shortcut) { appState.translate() }
                .disabled(!appState.setup.translationReady)
        }
        Button(interfaceText("复制上一次的结果", "Copy last result")) {
            guard let result = appState.lastResult else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
        }.disabled(appState.lastResult == nil)
        Divider()
        Menu(interfaceText("场景：", "Scene: ") + modeManager.currentMode.macTitle) {
            SceneChoices().disabled(sessionActive)
        }
        Menu(interfaceText("麦克风：", "Microphone: ") + microphone) { MicrophoneListView() }
        Toggle(interfaceText("自动输入到光标处", "Insert at the cursor"), isOn: autoPaste).disabled(sessionActive)
        Divider()
        Button(interfaceText("历史", "History")) { WindowHelper.openMainWindow(destination: .history) }
        Button(interfaceText("模型和密钥", "Models and keys")) { WindowHelper.openMainWindow(destination: .models) }
        Button(interfaceText("设置", "Settings")) { WindowHelper.openMainWindow(destination: .general) }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        Text(interfaceText("版本 ", "Version ") + AppVersion.current)
        Button(interfaceText("退出 Vowrite", "Quit Vowrite")) { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
            .onAppear {
                microphone = (AVCaptureDevice(uniqueID: mic) ?? AVCaptureDevice.default(for: .audio))?.localizedName
                    ?? interfaceText("未连接", "Disconnected")
            }
    }
}

struct SceneChoices: View {
    @ObservedObject private var modes = ModeManager.shared
    var body: some View {
        ForEach(Array(modes.modes.enumerated()), id: \.element.id) { index, mode in
            Button {
                modes.select(mode)
                PerAppModeManager.shared.noteManualModeSwitch()
            } label: {
                Label(mode.macTitle + (index < 9 ? "  ⌃\(index + 1)" : ""),
                      systemImage: mode.id == modes.currentModeId ? "checkmark" : mode.icon)
            }
        }
        Divider()
        Button(interfaceText("管理场景", "Manage scenes")) { WindowHelper.openMainWindow(destination: .personalization) }
    }
}

struct ProcessingActions: View {
    @EnvironmentObject var app: AppState
    let wait: DictationWait
    var body: some View {
        Text(wait.title + "…")
        Button(interfaceText("取消", "Cancel") + "  ⌃⇧esc") { app.engine.act(.cancel, id: wait.id) }
        if wait.phase == .polishing {
            Button(interfaceText("用原文", "Use original")) { app.engine.act(.original, id: wait.id) }
        }
    }
}

struct RecoveryActions: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        if let wait = app.wait, !wait.busy,
           wait.canRetryAudio || wait.phase == .translationFailed || wait.phase == .cancelled {
            if !wait.title.isEmpty { Text(wait.title).foregroundStyle(VW.Colors.Status.warning) }
            if wait.canRetryAudio || wait.phase == .translationFailed {
                Button(wait.canRetryAudio ? interfaceText("重试识别", "Retry transcription") : interfaceText("重试", "Retry")) {
                    app.engine.act(.retry, id: wait.id)
                }
            }
            if wait.phase == .translationFailed || (wait.phase == .cancelled && !wait.text.isEmpty) {
                Button(interfaceText("输入原文", "Insert original")) { app.engine.act(.original, id: wait.id) }
            }
        }
    }
}

struct MicrophoneListView: View {
    @State private var devices: [AVCaptureDevice] = []
    @State private var selectedID: String = ""

    var body: some View {
        Group {
            ForEach(devices, id: \.uniqueID) { device in
                Button {
                    selectedID = device.uniqueID
                    UserDefaults.standard.set(device.uniqueID, forKey: "selectedMicrophoneID")
                } label: {
                    HStack {
                        Text(device.localizedName)
                        if device.uniqueID == selectedID {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }

            if devices.isEmpty {
                Text(interfaceText("没有找到麦克风，请检查设备连接", "No microphones found. Check your device connection."))
                    .foregroundColor(.secondary)
            }
        }
        // V-3 perf fix: AVCaptureDevice.DiscoverySession enumerates hardware and is
        // expensive; it used to run in `init()`, which SwiftUI invokes every time
        // the parent menu's body is rebuilt (e.g. 20 Hz while recording), even
        // while this submenu is closed. Discovery now runs only when the submenu
        // actually appears, matching the same "rescan every time it's shown"
        // behavior as before, just without the per-parent-render cost.
        .onAppear {
            let discoverySession = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.microphone, .external],
                mediaType: .audio,
                position: .unspecified
            )
            devices = discoverySession.devices
            selectedID = UserDefaults.standard.string(forKey: "selectedMicrophoneID")
                ?? AVCaptureDevice.default(for: .audio)?.uniqueID ?? ""
        }
    }
}

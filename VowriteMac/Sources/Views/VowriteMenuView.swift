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

    private func refreshMicrophone() {
        let device = mic.isEmpty ? nil : AVCaptureDevice(uniqueID: mic)
        guard let current = device?.isConnected == true ? device : AVCaptureDevice.default(for: .audio) else {
            microphone = interfaceText("未连接", "Disconnected")
            return
        }
        microphone = MicrophoneFallback.visible(current) ? current.localizedName : SystemMicrophoneButton.title
    }

    var body: some View {
        let hotkey = appState.hotkeyManager
        if KeyVault.preferredAuthMethod(for: .openai) == "oauth", let warning = OAuthTokenStore.loginWarning {
            Button(warning) { WindowHelper.openMainWindow(destination: .models) }
        }
        if let issue = appState.setup.issue ?? appState.setup.translationIssue {
            Button(issue + interfaceText("，去处理", " — Fix")) {
                MainWindowNavigation.shared.keyToEdit = appState.setup.refreshProvider
                WindowHelper.openMainWindow(destination: .models)
            }
            Divider()
        }
        if case .error(let message) = appState.state { Text(message) }
        if appState.isRecording {
            if appState.engine.audioEngine.usedDefaultMicrophone {
                Text(interfaceText("这次用的是系统默认麦克风", "Using the system default microphone for this recording"))
            }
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
            .onAppear(perform: refreshMicrophone)
            .onChange(of: mic) { _, _ in refreshMicrophone() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in refreshMicrophone() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in refreshMicrophone() }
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
    @AppStorage("selectedMicrophoneID") private var selectedID = ""

    var body: some View {
        Group {
            Toggle(SystemMicrophoneButton.title, isOn: Binding(
                get: { selectedID.isEmpty },
                set: { if $0 { SystemMicrophoneButton.select() } }
            ))
            MicrophoneFallback(devices: devices, selectedID: selectedID, menu: true)
            ForEach(devices, id: \.uniqueID) { device in
                Toggle(device.localizedName, isOn: Binding(
                    get: { device.uniqueID == selectedID },
                    set: { if $0 { MicrophoneFallback.select(device) } }
                ))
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
        .microphoneDevices($devices)
    }
}

struct SystemMicrophoneButton: View {
    let selected: Bool

    static var title: String { interfaceText("跟随系统", "System default") }

    static func select() {
        UserDefaults.standard.removeObject(forKey: "selectedMicrophoneID")
        UserDefaults.standard.removeObject(forKey: "selectedMicrophoneName")
    }

    var body: some View {
        Button(action: Self.select) {
            HStack {
                Text(Self.title)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(VW.Colors.Action.primary) }
            }.contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct MicrophoneFallback: View {
    let devices: [AVCaptureDevice]
    let selectedID: String
    var menu = false
    @AppStorage("selectedMicrophoneName") private var savedName = ""

    static func visible(_ id: String) -> Bool { !id.hasPrefix("CADefaultDeviceAggregate-") }

    static func visible(_ device: AVCaptureDevice) -> Bool {
        visible(device.uniqueID) && visible(device.localizedName)
    }

    static func select(_ device: AVCaptureDevice) {
        UserDefaults.standard.set(device.localizedName, forKey: "selectedMicrophoneName")
        UserDefaults.standard.set(device.uniqueID, forKey: "selectedMicrophoneID")
    }

    static func name(_ id: String, _ saved: String) -> String {
        if !saved.isEmpty { return saved }
        return AVCaptureDevice(uniqueID: id)?.localizedName
            ?? interfaceText("上次选的麦克风", "Previously selected microphone")
    }

    var body: some View {
        if !selectedID.isEmpty, Self.visible(selectedID), Self.visible(savedName), !devices.contains(where: { $0.uniqueID == selectedID }) {
            let title = Self.name(selectedID, savedName)
            let note = interfaceText("已拔下，先用系统默认", "Disconnected. Using the system default for now.")
            if menu {
                Toggle(isOn: .constant(true)) { Text(title); Text(note).font(.caption) }
            } else {
                HStack {
                    VStack(alignment: .leading) {
                        Text(title)
                        Text(note).font(.caption).foregroundStyle(VW.Colors.Text.secondary)
                    }
                    Spacer()
                    Image(systemName: "checkmark").foregroundStyle(VW.Colors.Action.primary)
                }.accessibilityAddTraits(.isSelected).settingsLine()
            }
        }
    }
}

extension View {
    func microphoneDevices(_ devices: Binding<[AVCaptureDevice]>) -> some View {
        func refresh() {
            devices.wrappedValue = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices.filter(MicrophoneFallback.visible)
        }
        return onAppear(perform: refresh)
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in refresh() }
    }
}

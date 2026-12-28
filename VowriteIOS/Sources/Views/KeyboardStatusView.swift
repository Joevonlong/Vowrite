import AVFoundation
import SwiftUI
import VowriteKit

@MainActor struct KeyboardAccess {
    let added = UITextInputMode.activeInputModes.contains {
        ($0.value(forKey: "identifier") as? String)?.contains("com.vowrite.ios.keyboard") == true
    }
    let allowed = AVAudioApplication.shared.recordPermission == .granted

    static func settings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    static func request(_ finished: @escaping @MainActor () -> Void) {
        if AVAudioApplication.shared.recordPermission == .undetermined {
            AVAudioApplication.requestRecordPermission { _ in Task { @MainActor in finished() } }
        } else { settings() }
    }
}

struct KeyboardStatusView: View {
    @Environment(\.scenePhase) private var phase
    @AppStorage("keyboard_full_access", store: VowriteStorage.defaults) private var fullAccess = false
    @State private var access = KeyboardAccess()
    @State private var sample = ""

    var body: some View {
        Form {
            if !access.allowed {
                Section {
                    Text(interfaceText("先允许麦克风，不然录不了音", "Allow the microphone first, or nothing can be recorded"))
                    Button(interfaceText("允许", "Allow")) { KeyboardAccess.request { access = KeyboardAccess() } }
                }.foregroundStyle(VW.Colors.Status.warning)
            }
            if !access.added || !fullAccess {
                Section {
                    Text(!access.added ? interfaceText("键盘还没有添加", "The keyboard isn’t added yet") :
                            interfaceText("没有完全访问，键盘不能录音", "Without Full Access the keyboard can’t record"))
                    Button(interfaceText("打开系统设置", "Open Settings"), action: KeyboardAccess.settings)
                    KeyboardSetupGuide()
                }
            }
            Section {
                SettingsRow(icon: "keyboard", title: interfaceText("Vowrite 键盘", "Vowrite keyboard"),
                            value: access.added ? interfaceText("已添加", "Added") : interfaceText("没有添加", "Not added"), bad: !access.added, disclosure: false)
                SettingsRow(icon: "lock", title: interfaceText("完全访问", "Full Access"),
                            value: fullAccess ? interfaceText("已打开", "On") : interfaceText("没有打开", "Off"), bad: !fullAccess, disclosure: false)
                SettingsRow(icon: "mic", title: interfaceText("麦克风", "Microphone"),
                            value: access.allowed ? interfaceText("已允许", "Allowed") : interfaceText("没有允许", "Not allowed"), bad: !access.allowed, disclosure: false)
            }
            Section(interfaceText("试一下键盘", "Try the keyboard")) {
                TextField(interfaceText("点这里，切到 Vowrite 键盘说一句", "Tap here, switch to Vowrite and speak"), text: $sample, axis: .vertical)
                    .lineLimit(2...).accessibilityLabel(interfaceText("试一下键盘", "Try the keyboard"))
            }
        }
        .onChange(of: phase) { _, value in if value == .active { access = KeyboardAccess() } }
        .onReceive(NotificationCenter.default.publisher(for: UITextInputMode.currentInputModeDidChangeNotification)) { _ in access = KeyboardAccess() }
    }
}

import AVFoundation
import SwiftUI
import VowriteKit

private typealias Step = VoiceSetup.Step

func copyForSetup(_ zh: String, _ en: String) -> String {
    sceneChinese ? zh : en
}

enum Ink {
    static let text = VW.Colors.Text.primary
    static let muted = VW.Colors.Text.secondary
    static let canvas = VW.Colors.Surface.canvas
    static let panel = VW.Colors.Surface.panel
    static let line = VW.Colors.Border.standard
    static let inverse = VW.Colors.Ink.onFill
    static let translate = VW.Colors.Action.primary
    static let soft = VW.Colors.Action.soft
    static let good = VW.Colors.Status.success
    static let error = VW.Colors.Status.error
}

extension Step {
    var label: String {
        switch self {
        case .microphone: return copyForSetup("允许麦克风", "Allow the microphone")
        case .keys: return copyForSetup("连接服务商", "Connect a provider")
        case .keyboard: return copyForSetup("添加键盘", "Add the keyboard")
        case .practice: return copyForSetup("在键盘里试一次", "Try the keyboard")
        default: return ""
        }
    }
}

extension VoiceSetup {
    static func current() -> VoiceSetup {
        var setup = VoiceSetup()
        setup.microphone = AVAudioApplication.shared.recordPermission == .granted
        let config = APIConfig.current
        setup.check(config) { endpoint in
            endpoint.hasKey && !UserDefaults.standard.bool(forKey: KeyVault.pendingCheckKey(for: endpoint.provider))
        }
        setup.keyboard = UITextInputMode.activeInputModes.contains {
            ($0.value(forKey: "identifier") as? String)?.contains("com.vowrite.ios.keyboard") == true
        }
        setup.fullAccess = VowriteStorage.defaults.object(forKey: "keyboard_full_access") as? Bool
        return setup
    }
}

struct SetupChecklist: View {
    @Environment(\.scenePhase) private var phase
    @AppStorage("voiceSetup.step") private var step = -1
    @AppStorage("voiceSetup.practiceCompleted") private var completed = false
    @AppStorage("keyboard_full_access", store: VowriteStorage.defaults) private var access: Bool?
    @State private var setup = VoiceSetup()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !setup.missing.isEmpty || setup.raw || !completed {
                Text(copyForSetup("设置 Vowrite", "Set up Vowrite")).font(.headline).padding(.bottom, 10)
                ForEach([Step.microphone, .keys, .keyboard, .practice], id: \.self) { item in
                    let raw = item == .keys && setup.raw
                    let done = item == .practice ? completed : !setup.missing.contains(item) && !raw
                    Button { step = item.rawValue } label: {
                        HStack {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? Ink.good : Ink.muted)
                            Text(item.label)
                            Spacer()
                            if raw { Text(copyForSetup("只能听写原文", "Verbatim only")).font(.caption) }
                            if done { Text(copyForSetup("完成", "Done")).font(.caption) }
                            else { Image(systemName: "chevron.right") }
                        }
                        .frame(minHeight: 56).contentShape(Rectangle())
                    }
                    .disabled(done || (item == .practice && !setup.canPractice))
                    .opacity(item == .practice && !setup.canPractice ? 0.45 : 1)
                    Divider()
                }
            }
        }
        .padding(setup.missing.isEmpty && !setup.raw && completed ? 0 : 16)
        .background(Ink.panel, in: RoundedRectangle(cornerRadius: 18))
        .foregroundStyle(Ink.text)
        .onAppear { setup = .current() }
        .onChange(of: phase) { if phase == .active { setup = .current() } }
        .onChange(of: access) { setup = .current() }
    }
}

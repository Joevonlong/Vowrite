import SwiftUI
import VowriteKit

struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("appearanceMode") private var appearanceMode = AppearanceMode.system.rawValue
    @FocusState private var continueFocused: Bool
    @State private var currentStep = 0
    @State private var mic = MacPermissionManager.hasMicrophoneAccess()
    @State private var access = MacPermissionManager.hasAccessibilityAccess()
    @State private var result: String?
    @State private var trying = false
    @State private var connected = false
    let onComplete: () -> Void

    private var shortcut: String { MacHotkeyManager.dictateHotkeyDisplayString }
    private var busy: Bool { appState.state == .recording || appState.state == .processing }
    private var missing: Bool { APIConfig.current.settingsIssue != nil || !APIConfig.current.missingKeys.isEmpty }

    var body: some View {
        VStack(spacing: VW.Spacing.section) {
            HStack {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(i <= currentStep ? VW.Colors.Action.primary : VW.Colors.Border.standard)
                        .frame(height: VW.Spacing.xs)
                }
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel(interfaceText("第 \(currentStep + 1) 步，共 4 步", "Step \(currentStep + 1) of 4"))
            ScrollView {
                VStack(spacing: VW.Spacing.section) {
                    switch currentStep {
                    case 0:
                        Text(interfaceText("说话代替打字", "Speak instead of typing")).font(.title.bold())
                        Text(interfaceText("在任何 App 里按快捷键，说完文字就出现在光标处。", "Press the shortcut in any app. Your words appear at the cursor."))
                        Text(shortcut).font(.largeTitle.monospaced()).padding(VW.Spacing.section)
                            .background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
                        LanguageContent().setupPanel()
                    case 1:
                        Text(interfaceText("允许两项权限", "Allow two permissions")).font(.title.bold())
                        PermissionsContent(onboarding: true) {
                            mic = true
                            access = true
                            continueFocused = true
                        }.setupPanel()
                    case 2:
                        Text(interfaceText("连接服务商", "Connect a provider")).font(.title.bold())
                        ProviderSections(onboarding: true) { connected = $0 }
                    default: practice
                    }
                }.padding(VW.Spacing.md).frame(maxWidth: .infinity)
            }.id(currentStep)
            HStack {
                if currentStep > 0 {
                    Button(interfaceText("上一步", "Back")) { currentStep -= 1 }.disabled(busy)
                }
                Spacer()
                if currentStep == 3 {
                    Button(result == nil ? interfaceText("以后再试", "Try later") : interfaceText("开始使用", "Start using Vowrite")) {
                        OnboardingManager.markComplete()
                        onComplete()
                    }.disabled(busy).buttonStyle(SettingsPrimaryButton(secondary: result == nil))
                } else {
                    let skip = (currentStep == 1 && !(mic && access)) || (currentStep == 2 && !connected)
                    Button(skip ? interfaceText("以后再说", "Not now") : interfaceText("继续", "Continue")) { currentStep += 1 }
                        .focused($continueFocused)
                        .keyboardShortcut(skip ? nil : .defaultAction).buttonStyle(SettingsPrimaryButton(secondary: skip))
                }
            }
        }
        .padding(VW.Spacing.pageLarge).frame(width: 640, height: 600).settingsPageStyle()
        .preferredColorScheme(AppearanceMode(rawValue: appearanceMode)?.colorScheme)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            mic = MacPermissionManager.hasMicrophoneAccess()
            access = MacPermissionManager.hasAccessibilityAccess()
        }
        .onChange(of: appState.state) { _, value in
            if currentStep == 3 && value == .recording { trying = true; result = nil }
        }
        .onReceive(appState.$lastResult) { value in
            if currentStep == 3, trying, let value, !value.isEmpty { result = value; trying = false }
        }
    }

    @ViewBuilder private var practice: some View {
        if let result {
            Text(interfaceText("可以用了", "You’re ready")).font(.title.bold())
            Text(result).textSelection(.enabled).padding(VW.Spacing.section)
                .background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
            Text(interfaceText("在任何 App 里按 \(shortcut) 就能说。", "Press \(shortcut) in any app to speak."))
        } else {
            Text(interfaceText("说一句试试", "Try a sentence")).font(.title.bold())
            if (!mic || missing) && !busy {
                Text(interfaceText("还差下面这些，补上就能试。", "Finish these to try it."))
                if !mic { Button(interfaceText("允许麦克风", "Allow the microphone")) { currentStep = 1 } }
                if missing {
                    let names = APIConfig.current.missingKeys.map(\.settingsName).joined(separator: interfaceText("、", ", "))
                    Button(APIConfig.current.settingsIssue?.message ?? interfaceText("填 \(names) 的密钥", "Add the \(names) key")) { currentStep = 2 }
                }
            } else {
                Text(interfaceText("例如：明天下午三点，不对，四点开会，跟小李说一声", "For example: meeting tomorrow at three, no, four, tell Sam"))
                if case .error(let message) = appState.state { Text(message).foregroundStyle(VW.Colors.Status.error) }
                if appState.state == .processing {
                    ProgressView(interfaceText("正在处理…", "Processing…"))
                } else {
                    Button(shortcut + "  " + (appState.isRecording ? interfaceText("停止录音", "Stop recording") : interfaceText("开始说话", "Start speaking"))) {
                        appState.toggleRecording()
                    }.buttonStyle(SettingsPrimaryButton())
                }
            }
        }
    }
}

// MARK: - Onboarding State Manager

enum OnboardingManager {
    private static let dismissedKey = "onboardingDismissed"

    static func shouldOffer(in defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: completedKey) && !defaults.bool(forKey: dismissedKey)
    }

    static func dismiss(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: dismissedKey)
    }

    private static let completedKey = "onboardingCompleted"

    static var isComplete: Bool {
        UserDefaults.standard.bool(forKey: completedKey)
    }

    static func markComplete() {
        UserDefaults.standard.set(true, forKey: completedKey)
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: dismissedKey)
        UserDefaults.standard.set(false, forKey: completedKey)
    }
}

private extension View {
    func setupPanel() -> some View {
        settingsDividers().padding(VW.Spacing.xxl).background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
    }
}

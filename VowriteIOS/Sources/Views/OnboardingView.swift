import AVFoundation
import SwiftUI
import VowriteKit

private typealias Step = VoiceSetup.Step

private func copyForSetup(_ zh: String, _ en: String) -> String {
    sceneChinese ? zh : en
}

private enum Ink {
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

private extension Step {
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

private extension VoiceSetup {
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

struct OnboardingView: View {
    let reopening: Bool
    var replay = false
    @State private var previewStep = Step.uses
    let finish: () -> Void
    @EnvironmentObject private var appState: AppState
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("voiceSetup.step") private var index = -1
    @AppStorage("keyboard_full_access", store: VowriteStorage.defaults) private var access: Bool?
    @State private var setup = VoiceSetup()
    @State private var repairing = false
    @State private var denied = false
    @State private var recheck = false
    @State private var keyboardSample = ""
    @FocusState private var checkingKeyboard: Bool
    @State private var help = false
    @State private var animate = false
    @State private var checking = false
    @State private var selected = APIConfig.current
    @State private var results: [APIProvider: String] = [:]
    @State private var quota = false
    @State private var replacement: BuiltInAPIPreset?

    private var step: Step { replay ? previewStep : (Step(rawValue: index) ?? .uses) }
    private var nextLabel: String { copyForSetup("继续", "Continue") }
    private var later: String { copyForSetup("以后再说", "Not now") }

    var body: some View {
        VStack(spacing: 8) {
            header
            GeometryReader { proxy in
                let wide = proxy.size.width >= 552
                ScrollView {
                    setupLayout(wide: wide && step != .practice && step != .first, height: proxy.size.height) {
                        switch step {
                        case .uses: uses
                        case .microphone: microphone
                        case .keys: keys
                        case .first where replay:
                            title(copyForSetup("照着念一句", "Read this out loud"))
                            Text(copyForSetup("呃，明天下午三点，不对，四点开会，你跟小李说一声",
                                              "Um, meeting tomorrow at three, no, four, let Xiao Li know"))
                            example("mic.fill", copyForSetup("点一下，听写", "Tap to dictate"))
                            primary(nextLabel, advance)
                        case .practice where replay:
                            title(Step.practice.label)
                            Label(copyForSetup("长按地球，选 Vowrite", "Hold the globe and select Vowrite"), systemImage: "globe")
                            example("mic.fill", copyForSetup("点一下话筒，说一句", "Tap the mic and speak"))
                            example("mic.fill", copyForSetup("按住话筒说一句，再往上滑", "Hold the mic, speak, slide up"), slide: true)
                            primary(copyForSetup("完成", "Done"), finish)
                        case .first: FirstSentence(raw: setup.raw, next: advance, wide: wide, height: proxy.size.height)
                        case .keyboard: keyboard
                        case .practice:
                            KeyboardExercise(raw: setup.raw, addKey: { go(.keys) }, done: advance)
                        case .remaining: remaining
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                }.id(step)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 16).frame(maxWidth: 1100)
        .frame(maxWidth: .infinity).background(Ink.canvas.ignoresSafeArea())
        .foregroundStyle(Ink.text).tint(Ink.text)
        .onAppear {
            _ = RetryRecording.mobileUploads
            repairing = reopening && step != .uses
            refresh()
            animate = !reduced
        }
        .onChange(of: phase) { if phase == .active { refresh() } }
        .alert(copyForSetup("替换当前模型和地址？", "Replace current models and URLs?"),
               isPresented: Binding(get: { replacement != nil }, set: { if !$0 { replacement = nil } }),
               presenting: replacement) { plan in
            Button(copyForSetup("替换", "Replace"), role: .destructive) { apply(plan) }
            Button(copyForSetup("取消", "Cancel"), role: .cancel) {}
        } message: { plan in
            Text(copyForSetup("切换到 ", "Switching to ") + planTitle(plan) +
                 copyForSetup(" 会覆盖自定义模型和服务地址，密钥保留。", " will overwrite custom models and URLs. Keys are kept."))
        }
        .onChange(of: access) { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UITextInputMode.currentInputModeDidChangeNotification)) { _ in
            if step == .practice || step == .keyboard { refresh() }
        }
    }

    private func refresh() {
        denied = AVAudioApplication.shared.recordPermission == .denied
        setup = .current()
        if setup.fullAccess == true { recheck = false }
        guard !replay else { return }
        let safe = setup.resume(step)
        if safe != step { go(safe) }
    }

    private func go(_ target: Step) {
        help = false
        recheck = false
        setup = .current()
        if step == .practice || target == .practice { UserDefaults.standard.removeObject(forKey: "voiceSetup.exerciseStage") }
        index = setup.resume(target).rawValue
    }

    private func advance() {
        if replay {
            previewStep = Step(rawValue: step.rawValue + 1) ?? .uses
            return
        }
        setup = .current()
        if let target = setup.next(after: step, repairing: repairing) { go(target) }
        else { finish() }
    }

    private var header: some View {
        HStack {
            if step == .uses, let badge = VowriteBrand.badge {
                Image(uiImage: badge)
                    .resizable().frame(width: 28, height: 28)
                    .accessibilityLabel("Vowrite")
            }
            if step != .uses && step != .remaining {
                Button {
                    if replay { previewStep = Step(rawValue: step.rawValue - 1) ?? .uses }
                    else { go(setup.back(from: step)) }
                } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.accessibilityLabel(copyForSetup("返回", "Back"))
            }
            Spacer()
            if reopening {
                Button { finish() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel(copyForSetup("关闭", "Close"))
            }
        }.frame(height: 44).disabled(checking)
        .overlay {
            if step != .remaining {
                HStack(spacing: 6) {
                    ForEach(0..<6) { number in
                        Capsule().fill(number <= step.rawValue ? Ink.text : Ink.line).frame(width: 22, height: 4)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(copyForSetup("第 \(step.rawValue + 1) 步，共 6 步", "Step \(step.rawValue + 1) of 6"))
            }
        }
    }

    private var uses: some View {
        Group {
            title(copyForSetup("用说话代替打字", "Speak instead of typing"))
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                example("mic.fill", copyForSetup("点一下，听写", "Tap to dictate"))
                example("mic.fill", copyForSetup("按住说，上滑翻译，直接松手取消", "Hold to speak. Slide up to translate or release in place to cancel."), slide: true)
                example("pencil", copyForSetup("点铅笔，按场景写", "Tap the pencil to write for a scene"))
            }.setupDetail()
            Spacer(minLength: 0)
            primary(replay ? nextLabel : copyForSetup("开始设置", "Start setup"), advance)
        }
    }

    private func example(_ icon: String, _ label: String, slide: Bool = false) -> some View {
        HStack(spacing: 18) {
            ZStack {
                if icon == "pencil" {
                    Image(systemName: icon).frame(width: 48, height: 48).background(Ink.line, in: Circle())
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "translate").foregroundStyle(Ink.translate)
                        Image(systemName: icon).foregroundStyle(Ink.inverse).frame(width: 64, height: 50)
                            .background(VW.Colors.Ink.fill, in: RoundedRectangle(cornerRadius: 15))
                    }
                    .frame(width: 76, height: 88).background(Ink.soft, in: RoundedRectangle(cornerRadius: 20))
                }
                Circle().fill(Ink.muted.opacity(0.65)).overlay(Circle().stroke(Ink.panel, lineWidth: 2))
                    .frame(width: 26, height: 26).scaleEffect(animate ? 0.75 : 1)
                    .offset(y: slide && animate ? -28 : icon == "pencil" ? 6 : 20)
                    .animation(reduced ? nil : .easeInOut(duration: 1.3).repeatForever(), value: animate)
            }.frame(width: 76, height: 88).accessibilityHidden(true)
            Text(label).font(.headline).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }.padding(12).background(Ink.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var microphone: some View {
        Group {
            title(copyForSetup("允许使用麦克风", "Allow the microphone"))
            Text(copyForSetup("在键盘里说话要用麦克风。录音时，屏幕上会出现橙色圆点。",
                              "The keyboard needs the microphone. An orange dot shows while it records.")).foregroundStyle(Ink.muted)
            Spacer(minLength: 0)
            VStack(spacing: 16) {
                Image(systemName: setup.microphone ? "checkmark.circle" : denied ? "exclamationmark.triangle" : "mic")
                    .font(.system(size: 80))
                if setup.microphone { Text(copyForSetup("已允许", "Allowed")) }
                else if denied { Text(copyForSetup("麦克风已关闭", "Microphone is off")) }
            }.foregroundStyle(setup.microphone ? Ink.good : denied ? Ink.error : Ink.text).frame(maxWidth: .infinity).setupDetail()
            Spacer(minLength: 0)
            if replay || setup.microphone { primary(nextLabel, advance) }
            else {
                if denied { primary(copyForSetup("去设置打开", "Open Settings"), settings) }
                else {
                    primary(Step.microphone.label) {
                        Task { _ = await AVAudioApplication.requestRecordPermission(); refresh() }
                    }
                }
                secondary(later, advance)
            }
        }
    }

    private func settings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private var keys: some View {
        Group {
            title(Step.keys.label)
            Text(copyForSetup("密钥存在手机的钥匙串里。", "Keys are stored in the keychain.")).foregroundStyle(Ink.muted)
            VStack(spacing: 8) {
                ForEach(VoiceSetup.plans) { plan in
                    let current = selected == plan.configuration
                    Button {
                        guard !current else { return }
                        if reopening || !VoiceSetup.plans.contains(where: { $0.configuration == selected }) { replacement = plan }
                        else { apply(plan) }
                    } label: {
                        HStack {
                            Text(planTitle(plan)).font(.headline)
                            Spacer(minLength: 8)
                            Text(planDetail(plan)).font(.subheadline).foregroundStyle(Ink.muted).multilineTextAlignment(.trailing)
                            if current { Image(systemName: "checkmark") }
                        }
                        .frame(minHeight: 52).padding(.horizontal, 14)
                        .background(Ink.panel, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(current ? Ink.text : Ink.line, lineWidth: current ? 2 : 1))
                    }
                    .disabled(replay || (quota && plan.configuration.stt.provider == .groq && !current))
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            if !VoiceSetup.plans.contains(where: { $0.configuration == selected }) {
                Text(copyForSetup("当前方案", "Current setup") + " · " + APIPresetStore.summary(for: selected))
                Text(copyForSetup("请在设置中管理自定义方案的密钥。", "Manage custom keys in Settings."))
            }
            if !replay {
                ForEach(KeyVault.requiredProviders(for: selected)) { provider in
                    keyRow(provider).setupDetail()
                }
            }
            Spacer(minLength: 0)
            if replay || (setup.speech && setup.polish) { primary(nextLabel, advance) }
            else if setup.raw { primary(copyForSetup("先只用听写原文", "Use verbatim dictation only"), advance) }
            else { secondary(later, advance) }
        }.disabled(checking)
    }

    private func apply(_ plan: BuiltInAPIPreset) {
        APIConfig.apply(plan.configuration, presetID: plan.id)
        selected = APIConfig.current
        results = [:]
        refresh()
    }

    private func planTitle(_ plan: BuiltInAPIPreset) -> String {
        switch plan {
        case .groqOnly: return "Groq"
        case .openAIAllInOne: return "OpenAI"
        case .recommended: return "Groq + DeepSeek"
        default: return plan.name
        }
    }

    private func planDetail(_ plan: BuiltInAPIPreset) -> String {
        if plan == .groqOnly {
            return quota ? copyForSetup("额度受限", "Quota limited") : copyForSetup("有免费额度，1 个密钥", "Free quota, 1 key")
        }
        if plan == .openAIAllInOne { return copyForSetup("付费，1 个密钥", "Paid, 1 key") }
        if quota && plan == .recommended { return copyForSetup("语音也用 Groq", "Speech uses Groq too") }
        return copyForSetup("2 个密钥", "2 keys")
    }

    private func keyRow(_ provider: APIProvider) -> some View {
        let speech = provider == selected.stt.provider
        let single = selected.stt.provider == selected.polish.provider
        let saved = speech ? selected.stt.hasKey : selected.polish.hasKey
        let ready = speech ? setup.speech : setup.polish
        let role = single ? copyForSetup("语音转文字，整理和翻译", "Speech, polish and translate")
            : speech ? copyForSetup("语音转文字", "Speech to text") : copyForSetup("整理和翻译", "Polish and translate")
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(role).font(.headline)
                Spacer()
                Text(provider.rawValue).font(.subheadline).foregroundStyle(Ink.muted)
            }
            if let message = results[provider] {
                Text(message).foregroundStyle(ready ? Ink.muted : Ink.error)
            } else if ready {
                Label(copyForSetup("已保存", "Saved"), systemImage: "checkmark.circle").foregroundStyle(Ink.good)
            } else if saved {
                Text(copyForSetup("密钥已保留，请重新检查", "Key kept. Check again."))
            }
            HStack {
                if !ready && VoiceSetup.plans.contains(where: { $0.configuration == selected }) {
                    Button {
                        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !key.isEmpty else {
                            results[provider] = copyForSetup("请先复制密钥", "Copy a key first")
                            return
                        }
                        validate(provider, candidate: key)
                    } label: {
                        Label(copyForSetup("粘贴密钥", "Paste key"), systemImage: "doc.on.clipboard")
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.center)
                    }.buttonStyle(.bordered)
                }
                if saved {
                    Button(copyForSetup("重新检查", "Check again")) { validate(provider, candidate: nil) }
                } else if let url = URL(string: provider.keyURL), url.scheme == "https" {
                    Link(copyForSetup("获取密钥 ↗", "Get a key ↗"), destination: url)
                }
            }.frame(minHeight: 44)
        }.padding(14).background(Ink.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func validate(_ provider: APIProvider, candidate: String?) {
        guard !checking else { return }
        let config = selected
        let pending = KeyVault.pendingCheckKey(for: provider)
        let saved = (config.stt.provider == provider ? config.stt : config.polish).hasKey
        checking = true
        results[provider] = copyForSetup("正在检查", "Checking")
        Task {
            defer { checking = false; refresh() }
            var role = copyForSetup("语音", "Speech")
            do {
                if provider == config.stt.provider {
                    try await APIConnectionTester.testSTTConnection(configuration: config.stt, apiKeyOverride: candidate)
                }
                if provider == config.polish.provider {
                    role = copyForSetup("整理和翻译", "Polish and translate")
                    try await APIConnectionTester.testChatCompletion(configuration: config.polish, apiKeyOverride: candidate)
                }
                if let candidate, !KeyVault.saveKey(candidate, for: provider) {
                    results[provider] = copyForSetup("无法保存密钥，请重试", "Could not save the key. Try again.")
                    return
                }
                UserDefaults.standard.removeObject(forKey: pending)
                if provider == .groq { quota = false }
                results[provider] = copyForSetup("✓ 可以用", "✓ Works")
            } catch {
                let reason = error.localizedDescription
                let invalid = reason.contains("HTTP 401") || reason.contains("HTTP 403")
                let limited = reason.contains("HTTP 429")
                if limited && provider == .groq { quota = true }
                let keep = !invalid && !saved && candidate.map { KeyVault.saveKey($0, for: provider) } == true
                if (candidate == nil && invalid) || keep { UserDefaults.standard.set(true, forKey: pending) }
                let message: String
                if invalid { message = checkMessage(error) }
                else if limited { message = copyForSetup("额度受限，请稍后重试", "Rate or quota limit. Retry later.") }
                else if error is URLError { message = copyForSetup("没连上，稍后再查", "Couldn’t connect. Check again later.") }
                else { message = copyForSetup("检查失败，请重试", "Check failed. Try again.") }
                results[provider] = role + " · " + message + (keep || saved ? copyForSetup("。密钥还在", " Key kept.") : "")
            }
        }
    }

    private var keyboard: some View {
        Group {
            title(copyForSetup("添加 Vowrite 键盘", "Add the Vowrite keyboard"))
            if help {
                Text(copyForSetup("1. 从后台关掉“设置”，再点下面的按钮重新打开。", "1. Close Settings in the app switcher and open it again below."))
                Text(copyForSetup("2. 还是没有？设置 → 通用 → 键盘 → 键盘 → 添加新键盘，选 Vowrite。",
                                  "2. Still missing? Settings → General → Keyboard → Keyboards → Add New Keyboard → Vowrite."))
                Text(copyForSetup("3. 点 Vowrite，打开“允许完全访问”。", "3. Tap Vowrite and turn on Allow Full Access."))
            } else {
                Text(copyForSetup("在设置里打开这两个开关，再回到这里。", "Turn on both switches in Settings, then come back."))
                    .foregroundStyle(Ink.muted)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let tick = reduced ? 4 : Int(context.date.timeIntervalSinceReferenceDate) % 5
                    VStack(spacing: 12) {
                        Text(copyForSetup("键盘", "Keyboards")).bold()
                        Toggle("Vowrite", isOn: .constant(setup.keyboard || tick >= 1))
                        Divider()
                        Toggle(copyForSetup("允许完全访问", "Allow Full Access"), isOn: .constant(setup.fullAccess ?? (tick >= 3)))
                            .foregroundStyle(setup.fullAccess == false ? Ink.error : Ink.text)
                    }.animation(reduced ? nil : .easeInOut(duration: 0.3), value: tick)
                }
                .tint(.green).allowsHitTesting(false).accessibilityHidden(true)
                .padding().background(Ink.panel, in: RoundedRectangle(cornerRadius: 20)).setupDetail()
            }
            if setup.keyboard {
                status(copyForSetup("键盘", "Keyboard"), true, copyForSetup("已添加", "Added"))
                let access = setup.fullAccess
                status(copyForSetup("完全访问", "Full Access"), access,
                       access == nil ? copyForSetup("打开键盘后确认", "Open keyboard to check") :
                        access == true ? copyForSetup("已打开", "On") : copyForSetup("还没打开", "Off"))
            }
            Spacer(minLength: 0)
            if replay { primary(nextLabel, advance) }
            else if setup.keyboard && setup.fullAccess != false {
                primary(nextLabel, advance)
                if setup.fullAccess == nil {
                    secondary(copyForSetup("打开设置", "Open Settings"), settings)
                }
            } else {
                primary(copyForSetup("打开设置", "Open Settings"), settings)
            }
            if !replay && setup.keyboard && setup.fullAccess == false && setup.canSpeak {
                if recheck {
                    TextField(copyForSetup("长按地球，选 Vowrite", "Hold the globe and select Vowrite"), text: $keyboardSample)
                        .textFieldStyle(.roundedBorder).focused($checkingKeyboard)
                        .onAppear { checkingKeyboard = true }
                } else {
                    secondary(copyForSetup("打开键盘重新检查", "Open the keyboard to recheck")) { recheck = true }
                }
            }
            if !replay && (!setup.keyboard || setup.fullAccess != true) {
                HStack(spacing: 24) {
                    if !help && (!setup.keyboard || setup.fullAccess == false) {
                        secondary(copyForSetup("找不到“键盘”", "No “Keyboards” row?")) { help = true }
                    }
                    secondary(later) { go(.remaining) }
                }
            }
        }
    }

    private func status(_ name: String, _ ok: Bool?, _ state: String) -> some View {
        HStack {
            Image(systemName: ok == true ? "checkmark.circle" : ok == false ? "exclamationmark.triangle" : "circle")
                .foregroundStyle(ok == true ? Ink.good : ok == false ? Ink.error : Ink.muted)
            Text(name)
            Spacer()
            Text(state).font(.subheadline).foregroundStyle(Ink.muted)
        }.frame(minHeight: 32)
    }

    private var remaining: some View {
        let missing = setup.missing
        return Group {
            if let first = missing.first {
                title(copyForSetup("还差 \(missing.count) 项才能说话", "\(missing.count) left before you can speak"))
                Text(copyForSetup("首页会一直留着这几项。", "They stay on the home screen.")).foregroundStyle(Ink.muted)
                ForEach(missing, id: \.self) { item in
                    Button { repair(item) } label: {
                        HStack {
                            Image(systemName: "circle")
                            Text(item.label)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.padding().background(Ink.panel, in: RoundedRectangle(cornerRadius: 14))
                    }.setupDetail()
                }
                Spacer(minLength: 0)
                primary(first.label) { repair(first) }
            } else {
                title(copyForSetup("可以用了", "You’re ready"))
                Spacer(minLength: 0)
            }
            secondary(copyForSetup("进入 App", "Open the app"), finish)
        }
    }

    private func repair(_ item: Step) {
        repairing = true
        go(item)
    }
}

private func title(_ text: String) -> some View {
    Text(text).font(.title.bold()).accessibilityAddTraits(.isHeader)
}

private func primary(_ text: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(text).font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Ink.inverse).background(VW.Colors.Ink.fill, in: Capsule())
    }
}

private func secondary(_ text: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(text).fontWeight(.medium).frame(maxWidth: .infinity, minHeight: 44) }
}

private struct FirstSentence: View {
    let raw: Bool
    let next: () -> Void
    let wide: Bool
    let height: CGFloat
    @EnvironmentObject private var appState: AppState
    @Environment(\.scenePhase) private var phase
    @State private var audio = AudioEngine()
    @State private var listening = false
    @State private var recording: URL?
    @State private var work: Task<Void, Never>?
    @State private var transcript: String?
    @State private var result: String?
    @State private var failure: String?

    var body: some View {
        setupLayout(wide: wide, height: height) {
            title(copyForSetup("照着念一句", "Read this out loud"))
            Text(copyForSetup("呃，明天下午三点，不对，四点开会，你跟小李说一声",
                              "Um, meeting tomorrow at three, no, four, let Xiao Li know"))
                .font(.title3.weight(.medium)).lineSpacing(6)
            Spacer(minLength: 0)
            Group {
                if let result {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(raw ? copyForSetup("原文，没有整理", "Verbatim, not polished") : copyForSetup("整理后", "Polished"))
                            .font(.subheadline).foregroundStyle(Ink.muted)
                        Text(result).font(.title3)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding().background(Ink.panel, in: RoundedRectangle(cornerRadius: 16))
                } else if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(Ink.error)
                } else if listening {
                    TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                        HStack(spacing: 5) {
                            ForEach(0..<9) { bar in
                                Capsule().frame(width: 6, height: 12 + CGFloat(audio.currentLevel) * CGFloat(8 - abs(bar - 4)) * 8)
                            }
                        }.frame(maxWidth: .infinity).accessibilityLabel(copyForSetup("正在听", "Listening"))
                    }
                } else if work != nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }.setupDetail()
            Spacer(minLength: 0)
            if result != nil { primary(copyForSetup("继续", "Continue"), next) }
            else {
                if failure != nil && recording != nil {
                    primary(copyForSetup("重试", "Retry"), process)
                } else if work == nil {
                    Button(action: toggle) {
                        Image(systemName: listening ? "checkmark" : "mic.fill").font(.largeTitle)
                            .frame(width: 172, height: 84).foregroundStyle(Ink.inverse).background(VW.Colors.Ink.fill, in: Capsule())
                    }.frame(maxWidth: .infinity)
                        .accessibilityLabel(listening ? copyForSetup("完成", "Finish") : copyForSetup("听写", "Dictate"))
                }
                secondary(copyForSetup("跳过", "Skip"), next)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .onDisappear { cleanUp() }
        .onChange(of: phase) { if phase == .background && listening { cleanUp() } }
    }

    private func toggle() {
        failure = nil
        if listening {
            listening = false
            recording = audio.stopRecording()
            guard recording != nil, !audio.wasSilent, !audio.hadWriteFailures else {
                cleanUp()
                failure = copyForSetup("没听清，请再说一次", "Please say that again.")
                return
            }
            process()
        } else {
            guard VoiceSetup.current().canSpeak, !appState.backgroundService.isRecording else {
                failure = copyForSetup("请检查麦克风和语音服务", "Check the microphone and speech service.")
                return
            }
            audio.manageAudioSession = !appState.backgroundService.isActive
            do { try audio.startRecording(); listening = true }
            catch { failure = copyForSetup("无法开始录音，请重试", "Could not record. Try again.") }
        }
    }

    private func process() {
        guard let recording, work == nil else { return }
        failure = nil
        work = Task {
            defer { work = nil }
            do {
                if transcript == nil {
                    let text = try await RetryRecording(recording).transcribe { input in
                        try await WhisperService().transcribe(audioURL: input)
                    }
                    try Task.checkCancellation()
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        cleanUp()
                        failure = copyForSetup("没听清，请再说一次", "Please say that again.")
                        return
                    }
                    transcript = text
                }
                guard let transcript else { return }
                let clean = ModeConfig(from: Mode.builtinModes[1])
                let output = raw ? transcript : try await AIPolishService().polish(text: transcript, modeConfig: clean)
                try Task.checkCancellation()
                guard !output.isEmpty else { throw VowriteError.apiError("Empty result") }
                result = output
                cleanUp()
            } catch {
                guard !Task.isCancelled else { return }
                if error is RetryRecording.CopyFailure { failure = error.localizedDescription; return }
                let provider = transcript == nil ? APIConfig.sttProvider : APIConfig.polishProvider
                let invalid = error.localizedDescription.contains("HTTP 401") || error.localizedDescription.contains("HTTP 403")
                if invalid { UserDefaults.standard.set(true, forKey: KeyVault.pendingCheckKey(for: provider)) }
                if provider == .doubaoSpeech && error.localizedDescription.contains("HTTP 403") {
                    failure = provider.rawValue + " " + checkMessage(error)
                    return
                }
                failure = provider.rawValue + (invalid
                    ? copyForSetup(" 拒绝了密钥，请返回重新粘贴。", " rejected the key. Go back and paste it again.")
                    : copyForSetup(" 没有回应，密钥没有问题。录音还在，可以重试。", " didn’t respond. Your key is fine and the recording is kept."))
            }
        }
    }

    private func cleanUp() {
        work?.cancel()
        if listening { recording = audio.stopRecording(); listening = false }
        if let recording { try? FileManager.default.removeItem(at: recording) }
        recording = nil
        transcript = nil
    }
}

private struct KeyboardExercise: View {
    let raw: Bool
    let addKey: () -> Void
    let done: () -> Void
    @EnvironmentObject private var appState: AppState
    @FocusState private var focused: Bool
    @State private var field = ""
    @State private var expected: String?
    @State private var previousField = ""
    @AppStorage("voiceSetup.practiceCompleted") private var completed = false
    @AppStorage("voiceSetup.exerciseStage") private var stage = 0
    @Environment(\.scenePhase) private var phase
    @State private var startedHere = false

    private var heading: String {
        switch stage {
        case 0: return copyForSetup("点一下话筒，说一句", "Tap the mic and speak")
        case 1: return copyForSetup("按住话筒说一句，再往上滑", "Hold the mic, speak, slide up")
        default: return copyForSetup("可以用了", "You’re ready")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).font(.title2.bold())
            HStack(spacing: 24) {
                Label(copyForSetup("听写", "Dictate"), systemImage: stage > 0 ? "checkmark.circle.fill" : "circle")
                if !raw {
                    Label(copyForSetup("翻译", "Translate"), systemImage: stage > 1 ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(Ink.translate)
                }
            }
            if stage < 2 {
                Label(copyForSetup("长按地球，选 Vowrite", "Hold the globe and select Vowrite"), systemImage: "globe").font(.footnote)
            }
            TextField("", text: $field, axis: .vertical)
                .accessibilityLabel(Step.practice.label).lineLimit(1...3).focused($focused)
                .padding(12).background(Ink.panel, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: field) { old, new in
                    previousField = old
                    if let expected, new.count > old.count, new.contains(expected) { accept() }
                }
            if stage == 2 {
                if raw { secondary(copyForSetup("补上整理和翻译的密钥", "Add the polish key"), addKey) }
                primary(copyForSetup("开始使用", "Start using Vowrite"), done)
            } else {
                if !appState.bgServiceActive {
                    secondary(copyForSetup("打开语音服务", "Enable voice service"), activate)
                }
                secondary(copyForSetup("跳过", "Skip"), done)
            }
        }
        .onAppear {
            if raw && stage == 1 { stage = 0 }
            if stage < 2 { activate(); focused = true }
        }
        .onChange(of: phase) {
            if phase == .background { releaseService() }
            if phase == .active && stage < 2 { activate() }
        }
        .onChange(of: stage) { if stage == 2 { releaseService() } }
        .onChange(of: focused) {
            appState.backgroundService.verbatimExercise = focused && raw && stage < 2
        }
        .task(id: focused && phase == .active && stage < 2) {
            guard focused, phase == .active, stage < 2 else { return }
            let session = VoiceSetup.Exercise(raw: raw)
            session.open()
            defer { session.close() }
            var renewal = Date()
            while !Task.isCancelled {
                if Date().timeIntervalSince(renewal) >= 2 { session.renew(); renewal = Date() }
                if let inserted = session.consume(field: field, before: previousField, stage: stage) {
                    field = inserted
                    accept()
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .onReceive(appState.backgroundService.generated) { intent, text in
            guard focused, (stage == 0 && intent == .dictation) || (stage == 1 && intent == .oneShotTranslation) else { return }
            expected = text
        }
        .onDisappear { releaseService() }
    }

    private func accept() {
        guard focused, stage < 2, VoiceSetup.current().canPractice else { return }
        expected = nil
        stage = raw || stage == 1 ? 2 : 1
        if stage == 2 { completed = true; focused = false }
    }

    private func releaseService() {
        appState.backgroundService.verbatimExercise = false
        if startedHere {
            appState.backgroundService.deactivate()
            VowriteStorage.defaults.removeObject(forKey: "bgServiceActivatedAt")
            startedHere = false
        }
    }

    private func activate() {
        guard VoiceSetup.current().canPractice else { return }
        appState.backgroundService.verbatimExercise = raw
        guard !appState.backgroundService.isActive else { return }
        VowriteStorage.defaults.removeObject(forKey: "bgServiceActivatedAt")
        appState.backgroundService.activate(duration: .fiveMinutes)
        startedHere = appState.backgroundService.isActive
    }
}

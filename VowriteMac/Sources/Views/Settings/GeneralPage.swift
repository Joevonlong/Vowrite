import VowriteKit
import SwiftUI
import ServiceManagement
import AppKit
import AVFoundation
import BuiltinVoiceEffects

// MARK: - General Page

struct GeneralPageView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue

    var body: some View {
        SettingsPage(title: interfaceText("通用", "General")) {
            SettingsSection(icon: "paintpalette", title: "", rows: true) {
                SettingsRow(title: interfaceText("外观", "Appearance"), description: "") {
                    Picker(interfaceText("外观", "Appearance"), selection: $appearanceMode) {
                        Text(interfaceText("跟随系统", "System")).tag(AppearanceMode.system.rawValue)
                        Text(interfaceText("浅色", "Light")).tag(AppearanceMode.light.rawValue)
                        Text(interfaceText("深色", "Dark")).tag(AppearanceMode.dark.rawValue)
                    }.pickerStyle(.segmented).labelsHidden()
                }
                GeneralOptionsContent()
                Button(interfaceText("重新打开使用引导", "Open the setup guide")) {
                    OnboardingPresenter.shared.present(appState)
                }.settingsLine()
            }
            SettingsSection(icon: "lock.shield", title: interfaceText("权限", "Permissions"), rows: true) { PermissionsContent() }
            AboutSections()
        }
    }
}

struct LanguagePageView: View {
    var body: some View {
        SettingsPage(title: interfaceText("语言", "Languages")) {
            SettingsSection(icon: "mic", title: interfaceText("说话", "Speaking")) { LanguageContent() }
            SettingsSection(icon: "globe", title: interfaceText("翻译", "Translation")) { TranslationLanguagesContent() }
        }
    }
}

struct RecordingPageView: View {
    @EnvironmentObject var appState: AppState
    @State private var sound = SoundFeedback.isEnabled
    @State private var revision = 0
    @State private var devices: [AVCaptureDevice] = []
    @AppStorage("selectedMicrophoneID") private var microphone = ""

    var body: some View {
        SettingsPage(title: interfaceText("录音", "Recording")) {
            SettingsSection(icon: "keyboard", title: interfaceText("快捷键", "Keyboard Shortcuts"), rows: true) {
                VStack(spacing: 0) {
                    SettingsRow(title: interfaceText("听写", "Dictate"), description: "") {
                        HotkeyRecorderButton(
                            currentKeyCode: appState.hotkeyManager.keyCode,
                            currentModifiers: appState.hotkeyManager.modifiers
                        ) { code, mods in
                            if let conflict = appState.hotkeyManager.assign(code, mods, translate: false) {
                                showHotkeyConflictAlert(against: conflict)
                            } else { revision += 1 }
                        }.accessibilityLabel(interfaceText("听写快捷键", "Dictate shortcut"))
                    }
                    // F-063: Dedicated translate hotkey row
                    SettingsRow(title: interfaceText("翻译", "Translate"), description: interfaceText("译成", "Into ") + ModeManager.shared.settingsTarget.settingsName) {
                        HotkeyRecorderButton(
                            currentKeyCode: appState.hotkeyManager.translateKeyCode,
                            currentModifiers: appState.hotkeyManager.translateModifiers
                        ) { code, mods in
                            if let conflict = appState.hotkeyManager.assign(code, mods, translate: true) {
                                showHotkeyConflictAlert(against: conflict)
                            } else { revision += 1 }
                        }.accessibilityLabel(interfaceText("翻译快捷键", "Translate shortcut"))
                    }
                    SettingsRow(title: interfaceText("按住说话，松开结束", "Hold to talk, release to stop"), description: "") {
                        Toggle(interfaceText("按住说话", "Hold to talk"), isOn: Binding(
                            get: { appState.hotkeyManager.pushToTalkEnabled },
                            set: { appState.hotkeyManager.pushToTalkEnabled = $0; revision += 1 }
                        ))
                        .labelsHidden().settingsSwitch()
                    }
                    SettingsRow(title: interfaceText("换场景", "Switch scene"), description: "") {
                        Text("⌃1 – ⌃9")
                            .font(.caption)
                            .foregroundColor(VW.Colors.Text.secondary)
                    }
                }.id(revision)
            }
            SettingsSection(icon: "mic", title: interfaceText("麦克风", "Microphone"), rows: true) {
                SystemMicrophoneButton(selected: microphone.isEmpty).buttonStyle(.plain).settingsLine()
                MicrophoneFallback(devices: devices, selectedID: microphone)
                if devices.isEmpty { Text(interfaceText("没找到麦克风，请检查连接。", "No microphones found. Check the connection.")) }
                ForEach(devices, id: \.uniqueID) { device in
                    let selected = device.uniqueID == microphone
                    Button { MicrophoneFallback.select(device) } label: {
                        HStack {
                            Text(device.localizedName)
                            Spacer()
                            if selected { Image(systemName: "checkmark").foregroundStyle(VW.Colors.Action.primary) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : []).settingsLine()
                }
            }.microphoneDevices($devices)
            SettingsSection(icon: "waveform", title: interfaceText("录音时的样子", "While recording")) { RecordingIndicatorPicker() }
            SettingsSection(icon: "speaker", title: "", rows: true) {
                SettingsRow(title: interfaceText("提示音", "Sounds"), description: "") {
                    Toggle(interfaceText("提示音", "Sounds"), isOn: $sound).labelsHidden().settingsSwitch()
                        .onChange(of: sound) { _, value in SoundFeedback.isEnabled = value }
                }
            }
        }
    }
}

// F-063: Reject hotkey assignments that collide with another existing shortcut.
@MainActor
fileprivate func showHotkeyConflictAlert(against conflict: MacHotkeyManager.Conflict) {
    let otherName = switch conflict {
    case .scene: interfaceText("切换场景（⌃1–9）", "scene switching (⌃1–9)")
    case .dictate: interfaceText("听写", "Dictate")
    case .translate: interfaceText("翻译", "Translate")
    case .system: interfaceText("macOS 或其他应用", "macOS or another app")
    }
    let alert = NSAlert()
    alert.messageText = interfaceText("快捷键已被占用", "Shortcut already in use")
    alert.informativeText = interfaceText("这个组合已用于\(otherName)，请换一个。", "Already assigned to \(otherName). Choose another shortcut.")
    alert.alertStyle = .warning
    alert.addButton(withTitle: interfaceText("好", "OK"))
    alert.runModal()
}

// MARK: - Language Content

struct LanguageContent: View {
    @State private var selectedLanguage: SupportedLanguage = LanguageConfig.globalLanguage

    var body: some View {
        VStack(spacing: VW.Spacing.xl) {
            LanguageRegionPicker(selection: $selectedLanguage, rowTitle: interfaceText("我说的语言", "Language I speak"))
                .onChange(of: selectedLanguage) { _, v in LanguageConfig.globalLanguage = v }

            if selectedLanguage != .auto {
                HStack(spacing: VW.Spacing.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(VW.Colors.Status.warning)
                        .font(.caption)
                    Text(interfaceText("只按这一种语言听。会混着说几种语言的话，选自动识别。", "Only this language is recognised. If you mix languages, choose automatic."))
                        .font(.caption)
                        .foregroundColor(VW.Colors.Status.warning)
                    Spacer()
                }
            }
        }
    }
}

// MARK: - Translation Languages Content (F-066)

struct TranslationLanguagesContent: View {
    @ObservedObject private var modeManager = ModeManager.shared

    private var translateIndex: Int? {
        modeManager.modes.firstIndex { $0.isBuiltin && $0.isTranslation }
    }

    @AppStorage(StorageKeys.globalLanguage) private var global = SupportedLanguage.auto.rawValue
    private var source: SupportedLanguage {
        let raw = translateIndex.flatMap { modeManager.modes[$0].language } ?? global
        return SupportedLanguage(rawValue: raw) ?? .auto
    }

    private var target: SupportedLanguage {
        guard let i = translateIndex,
              let raw = modeManager.modes[i].targetLanguage,
              let lang = SupportedLanguage(rawValue: raw),
              lang != .auto else { return .en }
        return lang
    }

    var body: some View {
        VStack(spacing: VW.Spacing.xl) {
            LanguageRegionPicker(selection: Binding(get: { target }, set: setTarget), excludeAuto: true,
                                 rowTitle: interfaceText("译成", "Translate into"))

            LanguageRegionPicker(selection: Binding(get: { source }, set: setSource),
                                 rowTitle: interfaceText("翻译时我说的语言", "Language I speak when translating"))

            HStack(spacing: VW.Spacing.sm) {
                Image(systemName: "info.circle")
                    .foregroundColor(VW.Colors.Text.secondary)
                    .font(.caption)
                Text(interfaceText("仅用于内置翻译场景，自定义场景保留自己的语言。", "Custom translation scenes keep their own languages."))
                    .font(.caption)
                    .foregroundColor(VW.Colors.Text.secondary)
                Spacer()
            }
        }
    }

    private func setSource(_ lang: SupportedLanguage) {
        guard let i = translateIndex else { return }
        var mode = modeManager.modes[i]
        mode.settingsSource = lang
        modeManager.updateMode(mode)
    }

    private func setTarget(_ lang: SupportedLanguage) {
        guard let i = translateIndex, lang != .auto else { return }
        var mode = modeManager.modes[i]
        mode.targetLanguage = lang.rawValue
        modeManager.updateMode(mode)
    }
}

// MARK: - Permissions Content

struct PermissionsContent: View {
    var onboarding = false
    var completed: () -> Void = {}
    private var nextPermission: Int? { micStatus != .authorized ? 1 : (hasAcc ? nil : 2) }
    @FocusState private var focus: Int?
    @State private var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var hasAcc = MacPermissionManager.hasAccessibilityAccess()
    @State private var timer: Timer?

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(title: interfaceText("麦克风", "Microphone"), description: interfaceText("录你说的话", "Required for voice recording")) {
                if micStatus == .authorized {
                    Label(interfaceText("已允许", "Allowed"), systemImage: "checkmark.circle.fill").foregroundColor(VW.Colors.Status.success).font(.caption)
                } else if micStatus == .denied || micStatus == .restricted {
                    Button(interfaceText("打开系统设置", "Open System Settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                    }.buttonStyle(SettingsPrimaryButton(secondary: !onboarding)).focused($focus, equals: 1)
                } else {
                    Button(interfaceText("允许", "Allow")) {
                        MacPermissionManager.requestMicrophoneAccess { _ in Task { @MainActor in micStatus = AVCaptureDevice.authorizationStatus(for: .audio) } }
                    }.buttonStyle(SettingsPrimaryButton(secondary: !onboarding)).focused($focus, equals: 1)
                }
            }
            SettingsRow(title: interfaceText("辅助功能", "Accessibility"), description: interfaceText("把文字输入到别的 App", "Required to paste text into apps")) {
                if hasAcc {
                    Label(interfaceText("已允许", "Allowed"), systemImage: "checkmark.circle.fill").foregroundColor(VW.Colors.Status.success).font(.caption)
                } else {
                    Button(interfaceText("打开系统设置", "Open System Settings")) {
                        DispatchQueue.global().async { MacPermissionManager.requestAccessibilityAccess() }
                    }.buttonStyle(SettingsPrimaryButton(secondary: !onboarding)).focused($focus, equals: 2)
                }
            }
        }
        .onChange(of: nextPermission, initial: true) { _, next in
            guard onboarding else { return }
            if let next { focus = next }
            else { completed() }
        }
        .onAppear {
            timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                Task { @MainActor in micStatus = AVCaptureDevice.authorizationStatus(for: .audio); hasAcc = MacPermissionManager.hasAccessibilityAccess() }
            }
        }
        .onDisappear { timer?.invalidate() }
    }
}

// MARK: - Recording Indicator Picker

struct RecordingIndicatorPicker: View {
    @State private var selectedPreset = IndicatorPreset.current
    @State private var overlayStyle = OverlayStyle.current
    @ObservedObject private var builtinSelection = BuiltinVoiceEffectSelection.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xl) {
            Text(interfaceText("选择录音浮窗的样式。", "Choose the visual style shown while recording."))
                .font(.caption)
                .foregroundColor(VW.Colors.Text.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: VW.Spacing.xl) {
                ForEach(IndicatorPreset.allCases, id: \.rawValue) { preset in
                    Button {
                        withAnimation(reduceMotion ? nil : VW.Anim.easeQuick) {
                            selectedPreset = preset
                            IndicatorPreset.current = preset
                            builtinSelection.select(nil)
                        }
                        MacOverlayController.shared.update()
                    } label: {
                        VStack(spacing: 0) {
                            indicatorPreview(for: preset)
                                .frame(width: 80, height: 48)

                            Text(preset.settingsTitle)
                                .font(.caption)
                                .fontWeight(isSelected(preset) ? .semibold : .regular)
                                .foregroundColor(isSelected(preset) ? VW.Colors.Action.primary : VW.Colors.Text.secondary)
                        }
                        .padding(VW.Spacing.xl)
                        .frame(maxWidth: .infinity, minHeight: 84)
                        .background(
                            isSelected(preset)
                                ? VW.Colors.Action.soft
                                : VW.Colors.Surface.panel
                        )
                        .cornerRadius(VW.Radius.xxxl)
                        .overlay(
                            RoundedRectangle(cornerRadius: VW.Radius.xxxl)
                                .stroke(
                                    isSelected(preset)
                                        ? VW.Colors.Action.primary
                                        : VW.Colors.Border.standard,
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.settingsTitle)
                    .accessibilityAddTraits(isSelected(preset) ? [.isSelected] : [])
                }
            }

            if selectedPreset == .classicBar || builtinSelection.selectedEffect != nil {
                SettingsRow(title: interfaceText("长条大小", "Bar size"), description: "") {
                    Picker(interfaceText("长条大小", "Bar size"), selection: $overlayStyle) {
                        ForEach(OverlayStyle.allCases, id: \.rawValue) { style in
                            Text(style == .compact ? interfaceText("小", "Compact") : interfaceText("大，带时间", "Large, with timer")).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                    .onChange(of: overlayStyle) { _, style in
                        OverlayStyle.current = style
                        MacOverlayController.shared.update()
                    }
                }
            }

            DisclosureGroup {
                RecordingEffects(selection: builtinSelection, size: overlayStyle == .compact ? .compact : .normal)
            } label: {
                HStack {
                    Text(interfaceText("更多动效", "More effects"))
                    Spacer()
                    if let effect = builtinSelection.selectedEffect {
                        Text(interfaceText(effect.name, effect.english)).foregroundStyle(VW.Colors.Text.secondary)
                    }
                }
            }
        }
    }

    private func isSelected(_ preset: IndicatorPreset) -> Bool {
        builtinSelection.selectedID == nil && selectedPreset == preset
    }

    @ViewBuilder
    private func indicatorPreview(for preset: IndicatorPreset) -> some View {
        switch preset {
        case .classicBar:
            HStack(spacing: VW.Spacing.xxs) {
                ForEach(0..<7, id: \.self) { i in
                    let center = 3.0
                    let dist = abs(Double(i) - center) / center
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.white.opacity(1.0 - dist * 0.3))
                        .frame(width: 2, height: CGFloat(6 + (1.0 - dist) * 10))
                }
            }
            .padding(.horizontal, VW.Spacing.lg)
            .padding(.vertical, VW.Spacing.md)
            .background(Capsule().fill(Color.black.opacity(0.85)))

        case .orbPulse:
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.15))
                    .frame(width: 40, height: 40)
                    .blur(radius: 6)
                Circle()
                    .fill(RadialGradient(
                        colors: [.orange, .orange.opacity(0.3), .clear],
                        center: .center, startRadius: 8, endRadius: 20
                    ))
                    .frame(width: 32, height: 32)
                Image(systemName: "mic.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white)
            }

        case .rippleRing:
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Color.cyan.opacity(0.3 - Double(i) * 0.08), lineWidth: 1.5)
                        .frame(width: CGFloat(20 + i * 10), height: CGFloat(20 + i * 10))
                }
                Image(systemName: "mic.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white)
            }

        case .spectrumArc:
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let angle = Angle.degrees(-90 + (180.0 / 7.0) * Double(i))
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color(hue: 0.75 - Double(i) / 7.0 * 0.2, saturation: 0.7, brightness: 0.9))
                        .frame(width: 2.5, height: CGFloat(4 + (i % 3) * 3))
                        .offset(y: -16)
                        .rotationEffect(angle)
                }
                Image(systemName: "mic.fill")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundColor(.white)
            }

        case .minimalDot:
            Circle()
                .fill(Color(hue: 0.55, saturation: 0.8, brightness: 0.95))
                .frame(width: 20, height: 20)
                .shadow(color: Color.cyan.opacity(0.4), radius: 4)
        }
    }
}

// MARK: - General Options Content (Startup + Recording)

struct GeneralOptionsContent: View {
    @State private var launchAtLogin = false
    @State private var launchAtLoginError: String?

    var body: some View {
        VStack(spacing: VW.Spacing.xl) {
            SettingsRow(title: interfaceText("登录时打开", "Launch at login"), description: "") {
                Toggle(interfaceText("登录时打开", "Open at login"), isOn: $launchAtLogin).labelsHidden()
                    .settingsSwitch()
                    .onChange(of: launchAtLogin) { _, v in
                        // Skip the no-op assignment that fires when `.onAppear` seeds
                        // `launchAtLogin` from the real SMAppService status below.
                        guard (SMAppService.mainApp.status == .enabled) != v else { return }
                        do {
                            if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            launchAtLoginError = nil
                        } catch {
                            launchAtLogin = !v
                            launchAtLoginError = error.localizedDescription
                        }
                    }
            }
            if let launchAtLoginError {
                HStack(spacing: VW.Spacing.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(VW.Colors.Status.error)
                        .font(.caption)
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundColor(VW.Colors.Status.error)
                    Spacer()
                }
            }
        }
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private extension IndicatorPreset {
    var settingsTitle: String {
        switch self {
        case .classicBar: interfaceText("经典长条", "Classic bar")
        case .orbPulse: interfaceText("光球", "Orb pulse")
        case .rippleRing: interfaceText("水波", "Ripple ring")
        case .spectrumArc: interfaceText("彩虹弧", "Spectrum arc")
        case .minimalDot: interfaceText("小圆点", "Minimal dot")
        }
    }
}

private struct RecordingEffects: View {
    @ObservedObject var selection: BuiltinVoiceEffectSelection
    let size: BuiltinVoiceEffectCapsuleSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var category = BuiltinVoiceEffectCatalog.categories.first ?? ""
    private let names = ["无框线条": "Lines", "粒子点阵": "Particles", "光带流体": "Light trails",
                         "几何机械": "Geometric", "特殊结构": "Special", "环形轨道": "Orbits"]

    var body: some View {
        if BuiltinVoiceEffectCatalog.all.isEmpty {
            Text(interfaceText("内置动效资源不可用。", "Built-in effects are unavailable."))
        } else {
            Picker(interfaceText("类别", "Category"), selection: $category) {
                ForEach(BuiltinVoiceEffectCatalog.categories, id: \.self) { Text(interfaceText($0, names[$0] ?? $0)).tag($0) }
            }.onAppear { category = selection.selectedEffect?.category ?? category }
            let effects = BuiltinVoiceEffectCatalog.all.filter { $0.category == category }
            Picker(interfaceText("动效", "Effect"), selection: Binding<Int?>(
                get: { selection.selectedEffect?.category == category ? selection.selectedID : nil },
                set: { if let id = $0 { selection.select(id); MacOverlayController.shared.update() } }
            )) {
                Text(interfaceText("选择动效", "Choose an effect")).tag(Int?.none)
                ForEach(effects) { effect in
                    Text(effect.number + "  " + interfaceText(effect.name, effect.english)).tag(Optional(effect.id))
                }
            }
            if let effect = selection.selectedEffect {
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: reduceMotion)) { context in
                    let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                    BuiltinVoiceEffectCapsule(effect: effect, frame: .init(phase: .listening, time: time,
                        level: 0.55 + sin(time * 3.2) * 0.3, reducedMotion: reduceMotion),
                        size: size, durationText: size == .normal ? "0:08" : nil)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }.frame(height: size.dimensions.height)
            }
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers
import VowriteKit

enum SettingsTarget: Equatable { case scenes, voice, keyboard, provider }

private enum Page: Hashable {
    case scenes, preferences, language, voice, keyboard, provider, diagnostics, about

    var title: String {
        switch self {
        case .scenes: interfaceText("写作场景", "Writing scenes")
        case .preferences: interfaceText("写作偏好", "Writing preferences")
        case .language: interfaceText("语言", "Languages")
        case .voice: interfaceText("语音服务", "Voice service")
        case .keyboard: interfaceText("键盘和权限", "Keyboard and access")
        case .provider: interfaceText("模型和密钥", "Models and keys")
        case .diagnostics: interfaceText("录音诊断", "Recording diagnostics")
        case .about: interfaceText("关于", "About")
        }
    }
}

struct SettingsView: View {
    @Binding private var target: SettingsTarget?
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var modes = ModeManager.shared
    @AppStorage("keyboard_full_access", store: VowriteStorage.defaults) private var fullAccess: Bool?
    @State private var path: [Page] = []
    @State private var sound = SoundFeedback.isEnabled
    @State private var access = KeyboardAccess()
    @State private var config = APIConfig.current
    @State private var prompt = PromptConfig.userPrompt

    init(target: Binding<SettingsTarget?> = .constant(nil)) { _target = target }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section(interfaceText("写作", "Writing")) {
                    link(.scenes, "pencil", String(modes.pencilScenes.count))
                    link(.preferences, "note.text", prompt.isEmpty ? interfaceText("未填写", "None") : interfaceText("已填写", "Added"))
                    link(.language, "globe", interfaceText("译成", "To ") + modes.settingsTarget.settingsName)
                }.listRowBackground(VW.Colors.Surface.panel)
                Section(interfaceText("录音", "Recording")) {
                    link(.voice, "waveform", app.bgServiceError != nil ? interfaceText("没有打开", "Not running") :
                         app.bgServiceActive ? BGServiceDuration.persisted(in: VowriteStorage.defaults).settingsLabel : interfaceText("关着", "Off"),
                         app.bgServiceError != nil)
                    let ok = access.added && fullAccess == true && access.allowed
                    link(.keyboard, "keyboard", ok ? interfaceText("正常", "OK") : interfaceText("需要处理", "Needs attention"), !ok)
                    Toggle(isOn: $sound) { SettingsRow(icon: "bell", title: interfaceText("提示音", "Sounds"), disclosure: false) }
                        .onChange(of: sound) { _, value in SoundFeedback.isEnabled = value }
                }.listRowBackground(VW.Colors.Surface.panel)
                Section(interfaceText("服务商", "Provider")) {
                    let missing = config.settingsIssue?.message ?? (config.missingKeys.isEmpty ? nil : interfaceText("缺密钥", "Key missing"))
                    link(.provider, "key", missing ?? config.summary, missing != nil)
                }.listRowBackground(VW.Colors.Surface.panel)
                Section(interfaceText("帮助", "Help")) {
                    link(.about, "info.circle", AppVersion.current)
                    link(.diagnostics, "clock.arrow.circlepath")
                }.listRowBackground(VW.Colors.Surface.panel)
            }
            .onAppear(perform: refresh)
            .textCase(nil).vwIOSForm()
            .navigationTitle(interfaceText("设置", "Settings"))
            .navigationDestination(for: Page.self) { page in
                destination(page).textCase(nil).vwIOSForm().navigationTitle(page.title).navigationBarTitleDisplayMode(.inline)
            }
        }
        .onChange(of: phase) { _, value in if value == .active { refresh() } }
        .onChange(of: target, initial: true) { _, value in
            guard let value else { return }
            switch value {
            case .scenes: path = [.scenes]
            case .voice: path = [.voice]
            case .keyboard: path = [.keyboard]
            case .provider: path = [.provider]
            }
            target = nil
        }
    }

    private func refresh() {
        modes.reload()
        access = KeyboardAccess()
        sound = SoundFeedback.isEnabled
        config = APIConfig.current
        prompt = PromptConfig.userPrompt
    }

    private func link(_ page: Page, _ icon: String, _ value: String = "", _ bad: Bool = false) -> some View {
        NavigationLink(value: page) { SettingsRow(icon: icon, title: page.title, value: value, bad: bad, disclosure: false) }
    }

    private func external(_ title: String, _ detail: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                Text(title).foregroundStyle(VW.Colors.Text.primary)
                Spacer()
                if !detail.isEmpty { Text(detail).foregroundStyle(VW.Colors.Text.secondary).padding(.trailing, VW.Spacing.sm) }
                Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(VW.Colors.Text.secondary)
            }.frame(minHeight: VW.Spacing.section)
        }
    }

    @ViewBuilder private func destination(_ page: Page) -> some View {
        switch page {
        case .scenes: WritingView()
        case .preferences: WritingPreferences()
        case .language: LanguageView()
        case .voice: VoiceServiceView()
        case .keyboard: KeyboardStatusView()
        case .provider: ProvidersView()
        case .diagnostics: RecordingDiagnosticsView(log: app.backgroundService.session.log)
        case .about:
            Form {
                Group {
                    LabeledContent(interfaceText("版本", "Version"), value: AppVersion.current)
                    let repo = "https://github.com/Joevonlong/Vowrite"
                    external(interfaceText("更新记录", "What’s new"), "", repo + "/blob/main/CHANGELOG-IOS.md")
                    external(interfaceText("网站", "Website"), "vowrite.com", "https://vowrite.com")
                    external(interfaceText("源代码和问题反馈", "Source code and issues"), "GitHub", repo)
                    external(interfaceText("许可", "License"), "MIT", repo + "/blob/main/LICENSE")
                }.listRowBackground(VW.Colors.Surface.panel)
            }
        }
    }
}

struct SettingsRow: View {
    let icon: String
    let title: String
    var value = ""
    var bad = false
    var disclosure = true

    var body: some View {
        HStack {
            ViewThatFits(in: .horizontal) {
                HStack { label.fixedSize(); Spacer(); detail.fixedSize() }
                VStack(alignment: .leading, spacing: VW.Spacing.xs) { label; detail }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if disclosure { Image(systemName: "chevron.right").dynamicTypeSize(...DynamicTypeSize.xxxLarge).font(.footnote).foregroundStyle(VW.Colors.Text.secondary).accessibilityHidden(true) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: VW.Spacing.section, alignment: .leading)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private var label: some View {
        HStack(spacing: VW.Spacing.xl) {
            Image(systemName: icon).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(minWidth: VW.Spacing.section).accessibilityHidden(true)
            Text(title)
        }.foregroundStyle(VW.Colors.Text.primary)
    }
    @ViewBuilder private var detail: some View {
        if !value.isEmpty { Text(value).foregroundStyle(bad ? VW.Colors.Status.error : VW.Colors.Text.secondary) }
    }
}

// MARK: - VocabularyCSVDocumentIOS (F-074)

/// FileDocument for vocabulary CSV on iOS (mirrors VocabularyCSVDocument in VowriteMac).
struct VocabularyCSVDocumentIOS: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    static var writableContentTypes: [UTType] { [.commaSeparatedText] }

    var csv: String

    init(csv: String) {
        self.csv = csv
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.csv = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(csv.utf8)
        return FileWrapper(regularFileWithContents: data)
    }
}

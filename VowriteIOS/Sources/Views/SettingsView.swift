import SwiftUI
import UniformTypeIdentifiers
import VowriteKit

enum SettingsTarget: Equatable { case scenes, voice, keyboard, provider }

// Keep the same detail subtree (including any presented editors) across folds.
struct AdaptiveColumns<Item: Hashable, Sidebar: View, Detail: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontal
    @Binding var selection: Item?
    let first: Item?
    var layoutChanged: (Bool) -> Void = { _ in }
    @ViewBuilder let sidebar: (Bool) -> Sidebar
    @ViewBuilder let detail: (Item) -> Detail

    var body: some View {
        GeometryReader { proxy in
            let split = horizontal == .regular && proxy.size.width >= 840
            let column = Binding<NavigationSplitViewColumn>(
                get: { selection == nil ? .sidebar : .detail },
                set: { if !split && $0 == .sidebar { selection = nil } }
            )
            NavigationSplitView(columnVisibility: .constant(.all), preferredCompactColumn: column) {
                sidebar(split)
                    .navigationSplitViewColumnWidth(min: 320, ideal: 391, max: 420)
                    .toolbar(removing: .sidebarToggle)
            } detail: {
                if let selection { detail(selection).id(selection) }
                else { VW.Colors.Surface.canvas }
            }
            .navigationSplitViewStyle(.balanced)
            .environment(\.horizontalSizeClass, split ? .regular : .compact)
            .onChange(of: split, initial: true) { _, wide in
                layoutChanged(wide)
                if wide && selection == nil { selection = first }
            }
        }
    }
}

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
    @State private var selection: Page?
    @State private var sound = SoundFeedback.isEnabled
    @State private var access = KeyboardAccess()
    @State private var config = APIConfig.current
    @State private var prompt = PromptConfig.userPrompt
    @State private var preferenceDraft = PromptConfig.userPrompt
    @State private var split = false
    @State private var showGuide = false
    @State private var providerIssue: String?

    init(target: Binding<SettingsTarget?> = .constant(nil)) { _target = target }

    var body: some View {
        AdaptiveColumns(selection: $selection, first: .scenes, layoutChanged: { split = $0 }) { _ in
            List(selection: $selection) {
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
                    link(.provider, "key", providerIssue ?? config.summary, providerIssue != nil)
                }.listRowBackground(VW.Colors.Surface.panel)
                Section(interfaceText("帮助", "Help")) {
                    Button { showGuide = true } label: {
                        SettingsRow(icon: "book", title: interfaceText("重新打开使用引导", "Open the setup guide"))
                    }
                    link(.about, "info.circle", AppVersion.current)
                    link(.diagnostics, "clock.arrow.circlepath")
                }.listRowBackground(VW.Colors.Surface.panel)
            }
            .listStyle(.insetGrouped)
            .onAppear(perform: refresh)
            .textCase(nil).vwIOSForm()
            .navigationTitle(interfaceText("设置", "Settings"))
        } detail: { page in
            destination(page).textCase(nil).vwIOSForm().navigationTitle(page.title).navigationBarTitleDisplayMode(.inline)
        }
        .fullScreenCover(isPresented: $showGuide) {
            OnboardingView(reopening: true, replay: true) { showGuide = false }
        }
        .onChange(of: phase) { _, value in if value == .active { refresh() } }
        .onReceive(modes.$modes.dropFirst()) { _ in
            Task { @MainActor in refreshProvider() }
        }
        .onChange(of: target, initial: true) { _, value in
            guard let value else { return }
            switch value {
            case .scenes: selection = .scenes
            case .voice: selection = .voice
            case .keyboard: selection = .keyboard
            case .provider: selection = .provider
            }
            target = nil
        }
    }

    private func refresh() {
        modes.reload()
        access = KeyboardAccess()
        sound = SoundFeedback.isEnabled
        refreshProvider()
        let latest = PromptConfig.userPrompt
        if preferenceDraft == prompt { preferenceDraft = latest }
        prompt = latest
    }

    private func refreshProvider() {
        config = APIConfig.current
        let issues = config.keyboardIssues(modes)
        providerIssue = issues.dictation ?? issues.translation
    }

    private func link(_ page: Page, _ icon: String, _ value: String = "", _ bad: Bool = false) -> some View {
        NavigationLink(value: page) {
            SettingsRow(icon: icon, title: page.title, value: value, bad: bad, disclosure: false)
        }
        .listRowBackground(selection == page ? VW.Colors.Action.soft : VW.Colors.Surface.panel)
        .accessibilityAddTraits(selection == page ? .isSelected : [])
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
        case .preferences: WritingPreferences(saved: $prompt, draft: $preferenceDraft, split: split)
        case .language: LanguageView()
        case .voice: VoiceServiceView()
        case .keyboard: KeyboardStatusView(access: $access)
        case .provider: ProvidersView(onUpdate: refreshProvider)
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

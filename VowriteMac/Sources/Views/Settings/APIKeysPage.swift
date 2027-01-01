import SwiftUI
import VowriteKit

struct EndpointControls: View {
    let endpoint: APIEndpointConfiguration
    let speech: Bool
    let update: (Bool, APIEndpointConfiguration) -> Void
    @State private var checking = false
    @State private var checkResult: String?
    @State private var field: SettingsField?
    @State private var draft = ""
    private var choices: [APIProvider] { speech ? APIProvider.availableSTTCases : APIProvider.availablePolishCases }
    private var models: [String] { speech ? endpoint.provider.presetSTTModels : endpoint.provider.presetPolishModels }
    private var value: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validURL: Bool {
        guard let url = URLComponents(string: value),
              url.scheme == "https" || url.scheme == "http",
              url.host?.isEmpty == false, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        return !value.contains(where: \.isWhitespace)
    }

    var body: some View {
        SettingsSection(icon: "cpu", title: speech ? interfaceText("语音识别", "Speech recognition") : interfaceText("整理和翻译", "Polish and translate"), rows: true) {
            SettingsRow(title: interfaceText("服务商", "Provider"), description: "") {
                Picker(interfaceText("服务商", "Provider"), selection: Binding(get: { endpoint.provider }, set: { provider in
                    guard provider != endpoint.provider else { return }
                    update(speech, .selectedEndpoint(provider, speech: speech))
                })) {
                    ForEach(choices) { Text($0.settingsName).tag($0) }
                    if !choices.contains(endpoint.provider) { Text(endpoint.provider.settingsName).tag(endpoint.provider) }
                }.labelsHidden()
            }
            SettingsRow(title: interfaceText("模型", "Model"), description: "") {
                Menu(endpoint.model.isEmpty ? interfaceText("选择模型", "Choose model") : endpoint.model) {
                    ForEach(models, id: \.self) { model in Button(model) { set(.model, model) } }
                    Button(interfaceText("手填模型", "Enter model")) { draft = endpoint.model; field = .model }
                }
            }
            SettingsRow(title: interfaceText("接口地址", "Base URL"), description: "") {
                if [.custom, .ollama].contains(endpoint.provider) {
                    Button(endpoint.baseURL.isEmpty ? interfaceText("填写地址", "Enter URL") : endpoint.baseURL) {
                        draft = endpoint.baseURL
                        field = .url
                    }
                } else { Text(endpoint.resolvedBaseURL).textSelection(.enabled) }
            }
            HStack {
                if let checkResult { Text(checkResult) }
                Spacer()
                Button(interfaceText("检查连接", "Check connection")) { check() }
                    .disabled(checking || (endpoint.requiresAPIKey && !endpoint.hasKey) ||
                              (endpoint.provider == .custom && !["http", "https"].contains(URL(string: endpoint.resolvedBaseURL)?.scheme ?? "")))
            }.settingsLine()
        }
        .onChange(of: endpoint) { _, _ in checkResult = nil }
        .sheet(item: $field) { item in
            VStack(spacing: VW.Spacing.section) {
                TextField(item == .url ? interfaceText("接口地址", "Base URL") : interfaceText("模型", "Model"), text: $draft)
                if item == .url && !validURL {
                    Text(interfaceText("请输入有效的 HTTP 或 HTTPS 地址。", "Enter a valid HTTP or HTTPS URL."))
                }
                HStack {
                    Button(interfaceText("取消", "Cancel")) { field = nil }
                    Button(interfaceText("确定", "Done")) { set(item, value); field = nil }
                        .keyboardShortcut(.defaultAction).disabled(item == .url ? !validURL : value.isEmpty)
                }
            }.padding(VW.Spacing.section).frame(width: 440).interactiveDismissDisabled()
        }
    }

    private func check() {
        guard endpoint.provider != .iflytek else {
            checkResult = interfaceText("讯飞没法自动检查，录一句试试。", "iFlytek can’t be checked automatically. Try a dictation.")
            return
        }
        checking = true
        checkResult = interfaceText("正在检查…", "Checking…")
        Task {
            defer { checking = false }
            let message: String
            do {
                if speech { try await APIConnectionTester.testSTTConnection(configuration: endpoint) }
                else { try await APIConnectionTester.testChatCompletion(configuration: endpoint) }
                message = interfaceText("连接正常", "Connected")
            } catch { message = checkMessage(error) }
            if endpoint == (speech ? APIConfig.current.stt : APIConfig.current.polish) { checkResult = message }
        }
    }

    private func set(_ field: SettingsField, _ value: String) {
        var next = endpoint
        if field == .url { next.baseURL = APIEndpointConfiguration.normalizeBaseURL(value, provider: endpoint.provider) }
        else { next.model = value }
        update(speech, next)
    }
}

struct KeyEditor: View {
    let provider: APIProvider
    @Binding var savedOffline: Bool
    @State private var failedConfig: SplitAPIConfiguration?
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var error: String?
    @State private var checking = false
    @State private var deleting = false
    private var saved: Bool { KeyVault.hasKey(for: provider) }

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xl) {
            Text(provider.settingsName + interfaceText(" 的密钥", " key")).font(.title2)
            VStack(alignment: .leading, spacing: VW.Spacing.md) {
                if provider == .iflytek {
                    Text(interfaceText("讯飞没法自动检查，保存后请录一句试试。", "iFlytek can’t be checked automatically. Try dictating after saving."))
                }
                if !saved {
                    ForEach(provider.keyInstructions, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                }
                if provider == .doubaoSpeech {
                    Text(interfaceText("请用豆包语音控制台的密钥，先开通 BigASR Flash。", "Use a Doubao Speech console key with BigASR Flash enabled."))
                }
                if provider == .minimaxIntl || provider == .minimaxCN {
                    Text(interfaceText("密钥格式：\(provider.keyPlaceholder)。订阅 Token Plan 请用套餐专用密钥。", "Key format: \(provider.keyPlaceholder). Token Plan subscribers need a plan-specific key."))
                } else if provider == .iflytek || provider == .qianfan {
                    Text(interfaceText("密钥格式：\(provider.keyPlaceholder)", "Key format: \(provider.keyPlaceholder)"))
                }
                SecureField(saved ? interfaceText("已保存，粘贴新的会替换", "Saved. Paste a new one to replace it.") : interfaceText("粘贴密钥", "Paste your key"), text: $draft)
                    .privacySensitive().autocorrectionDisabled().accessibilityLabel(interfaceText("密钥", "Key"))
                if let error { Text(error).foregroundStyle(VW.Colors.Status.error) }
                HStack {
                    Button(interfaceText("粘贴", "Paste")) { draft = NSPasteboard.general.string(forType: .string) ?? "" }
                    if let url = URL(string: provider.keyURL), url.scheme == "https" { Link(interfaceText("获取密钥", "Get a key"), destination: url) }
                }
                if let failedConfig {
                    Button(interfaceText("仍然保存", "Save anyway")) { save(override: failedConfig) }
                }
                if saved {
                    Divider()
                    Button(interfaceText("删除密钥", "Delete key"), role: .destructive) { deleting = true }
                        .confirmationDialog(interfaceText("删除密钥？", "Delete this key?"), isPresented: $deleting, titleVisibility: .visible) {
                            Button(interfaceText("删除密钥", "Delete key"), role: .destructive) {
                                if KeyVault.deleteKey(for: provider) { savedOffline = false; dismiss() }
                                else { error = interfaceText("删除失败，请重试。", "Could not delete the key. Try again.") }
                            }
                            Button(interfaceText("取消", "Cancel"), role: .cancel) {}
                        } message: { Text(interfaceText("用到它的功能会停下来，直到重新填写。", "Features that use it stop until you add a new one.")) }
                }
            }.disabled(checking)
            HStack {
                Spacer()
                Button(interfaceText("取消", "Cancel")) { dismiss() }
                    .buttonStyle(SettingsPrimaryButton(secondary: true)).keyboardShortcut(.cancelAction)
                Button(checking ? interfaceText("正在检查…", "Checking…") : provider == .iflytek ? interfaceText("保存", "Save") : interfaceText("检查并保存", "Check and save")) { save() }
                    .buttonStyle(SettingsPrimaryButton()).keyboardShortcut(.defaultAction)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .onChange(of: draft) { _, _ in failedConfig = nil; error = nil }
            }.disabled(checking)
        }.padding(VW.Spacing.section).frame(width: 440).interactiveDismissDisabled(checking || !draft.isEmpty)
    }

    private func save(override: SplitAPIConfiguration? = nil) {
        let candidate = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = APIConfig.current
        failedConfig = nil
        checking = true
        Task {
            defer { checking = false }
            do {

                if let override { guard current == override else { dismiss(); return } }
                else if current.providers.contains(provider) {
                    if provider != .iflytek {
                        if provider == .custom, current.settingsIssue != nil {
                            failedConfig = current
                            error = interfaceText("请先检查自定义接口地址和模型。", "Check the custom URL and model first.")
                            return
                        }
                        try await current.check(provider, candidate: candidate)
                    }
                } else if provider == .custom {
                    failedConfig = current
                    error = interfaceText("请先选用自定义服务并填写接口地址。", "Select the custom service and enter its base URL first.")
                    return
                } else if provider != .iflytek {
                    if provider.hasPolishSupport {
                        try await APIConnectionTester.testChatCompletion(configuration: .init(provider: provider, model: provider.defaultPolishModel), apiKeyOverride: candidate)
                    } else {
                        try await APIConnectionTester.testSTTConnection(configuration: .init(provider: provider, model: provider.defaultSTTModel), apiKeyOverride: candidate)
                    }
                }
                guard current == APIConfig.current, KeyVault.saveKey(candidate, for: provider) else {
                    error = interfaceText("无法保存密钥，请重试。", "Could not save the key. Try again.")
                    return
                }
                savedOffline = provider == .iflytek
                dismiss()
            } catch {
                self.error = provider.keyCheckMessage(error)
                if canKeepUncheckedKey(after: error) { failedConfig = current }
            }
        }
    }
}

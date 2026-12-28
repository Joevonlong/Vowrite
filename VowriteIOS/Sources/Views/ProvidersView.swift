import SwiftUI
import VowriteKit

extension APIProvider {
    var settingsName: String {
        switch self {
        case .custom: interfaceText("自定义服务", "Custom service")
        case .kimi: "Kimi"
        case .volcengine: interfaceText("火山引擎", "Volcengine")
        case .doubaoSpeech: interfaceText("豆包语音", "Doubao Speech")
        case .qwen: interfaceText("通义千问", "Qwen")
        case .zhipu: interfaceText("智谱清言", "Zhipu")
        case .qianfan: interfaceText("百度千帆", "Baidu Qianfan")
        case .iflytek: interfaceText("讯飞", "iFlytek")
        case .siliconflow: interfaceText("硅基流动", "SiliconFlow")
        default: rawValue
        }
    }
}

extension SplitAPIConfiguration {
    var settingsIssue: (speech: Bool, message: String, field: EndpointSettings.Field)? {
        for speech in [true, false] {
            let endpoint = speech ? stt : polish
            let name = endpoint.provider.settingsName
            let choices = speech ? APIProvider.availableSTTCases : APIProvider.availablePolishCases
            guard choices.contains(endpoint.provider) else {
                return (speech, interfaceText("\(name) 不可用", "\(name) unavailable"), .provider)
            }
            let schemes = endpoint.provider == .iflytek ? ["wss"] : endpoint.provider == .custom ? ["https"] : ["https", "http"]
            guard let url = URL(string: endpoint.resolvedBaseURL), url.host?.isEmpty == false, schemes.contains(url.scheme ?? "") else {
                return (speech, interfaceText("\(name) 需要有效的接口地址", "\(name) needs a valid base URL"), endpoint.provider == .custom ? .url : .provider)
            }
            if endpoint.resolvedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (speech, interfaceText("\(name) 缺模型", "\(name) needs a model"), .model)
            }
        }
        return nil
    }
    var providers: [APIProvider] { stt.provider == polish.provider ? [stt.provider] : [stt.provider, polish.provider] }
    var missingKeys: [APIProvider] { providers.filter { $0.requiresAPIKey && ($0 == stt.provider ? !stt.hasKey : !polish.hasKey) } }
    var summary: String { providers.map(\.settingsName).joined(separator: " + ") }

    func check(_ provider: APIProvider? = nil, candidate: String? = nil) async throws {
        if provider == nil || provider == stt.provider {
            try await APIConnectionTester.testSTTConnection(configuration: stt, apiKeyOverride: candidate)
        }
        if provider == nil || provider == polish.provider {
            try await APIConnectionTester.testChatCompletion(configuration: polish, apiKeyOverride: candidate)
        }
    }
}

private func checkMessage(_ error: Error) -> String {
    let reason = error.localizedDescription
    if reason.contains("HTTP 401") || reason.contains("HTTP 403") { return interfaceText("密钥无效，请重新复制", "Invalid key. Copy it again.") }
    if reason.contains("HTTP 429") { return interfaceText("额度受限，请稍后重试", "Rate or quota limit. Retry later.") }
    if case VowriteError.networkError = error { return interfaceText("没连上，稍后再查", "Couldn’t connect. Check again later.") }
    if case VowriteError.limited = error { return interfaceText("额度受限，请稍后重试", "Rate or quota limit. Retry later.") }
    if error is URLError { return interfaceText("没连上，稍后再查", "Couldn’t connect. Check again later.") }
    return interfaceText("检查失败，请重试", "Check failed. Try again.")
}

struct ProvidersView: View {
    @State private var config = APIConfig.current
    @State private var recovery = APIConfig.pendingPresetRecovery
    @State private var key: APIProvider?
    @State private var expanded = false
    @State private var checking = false
    @State private var result: String?
    @State private var savedOffline = false
    private let plans: [BuiltInAPIPreset] = [.groqOnly, .openAIAllInOne, .recommended, .siliconflowKimi]

    var body: some View {
        Form {
            Section {
                if savedOffline {
                    Text(interfaceText("已保存。这家没法自动检查，录一句试试。", "Saved. This one can’t be checked automatically. Try a dictation."))
                }
                if let issue = config.settingsIssue {
                    Label(issue.message, systemImage: "exclamationmark.triangle").foregroundStyle(VW.Colors.Status.warning)
                    EndpointSettings(endpoint: issue.speech ? config.stt : config.polish, speech: issue.speech, reload: reload, repair: issue.field)
                } else if let first = config.missingKeys.first {
                    let names = config.missingKeys.map(\.settingsName).joined(separator: interfaceText("、", ", "))
                    Label(interfaceText("还没填 \(names) 的密钥", "The \(names) key is missing"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(VW.Colors.Status.warning)
                    Button(interfaceText("填密钥", "Add key")) { key = first }
                } else {
                    Text(result ?? interfaceText("密钥都齐了", "All keys are in place"))
                    Button(interfaceText("检查连接", "Check connection"), action: check).disabled(checking)
                }
                if let recovery {
                    Text(interfaceText("\(recovery.name) 方案已不可用", "The \(recovery.name) plan is unavailable."))
                    Button(interfaceText("使用推荐方案", "Use recommended")) { apply(.recommended) }
                    Button(interfaceText("保留当前配置", "Keep current")) {
                        APIConfig.acknowledgePresetRecoveryKeepingCurrentConfiguration()
                        reload()
                    }
                }
            }
            Section(interfaceText("方案", "Plan")) {
                ForEach(plans) { plan in
                    let selected = plan.configuration == config
                    Button { apply(plan) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: VW.Spacing.xs) {
                                Text(plan.configuration.summary).foregroundStyle(VW.Colors.Text.primary)
                                Text(plan == .groqOnly ? interfaceText("有免费额度，1 个密钥", "Free quota, 1 key") :
                                     plan == .openAIAllInOne ? interfaceText("付费，1 个密钥", "Paid, 1 key") : interfaceText("2 个密钥", "2 keys"))
                                    .font(.footnote).foregroundStyle(VW.Colors.Text.secondary)
                            }
                            Spacer()
                            if selected { Image(systemName: "checkmark") }
                        }.frame(minHeight: 44)
                    }.accessibilityAddTraits(selected ? .isSelected : [])
                }
                if !plans.contains(where: { $0.configuration == config }) {
                    SettingsRow(icon: "checkmark", title: interfaceText("自己选的", "Custom"), value: config.summary, disclosure: false)
                }
            }
            Section {
                ForEach(config.providers) { provider in
                    if provider.requiresAPIKey {
                        let missing = config.missingKeys.contains(provider)
                        Button { key = provider } label: {
                            SettingsRow(icon: "key", title: provider.settingsName,
                                        value: missing ? interfaceText("还没填", "Not added") : "••••••••", bad: missing)
                        }.accessibilityValue(missing ? interfaceText("还没填", "Not added") : interfaceText("已保存", "Saved"))
                    } else { Text(provider.settingsName + interfaceText(" 不需要密钥", " needs no key")) }
                }
            } header: { Text(interfaceText("密钥", "Keys")) } footer: {
                Text(interfaceText("密钥只存在这台设备的钥匙串里。", "Keys stay in this device’s keychain."))
            }
            Button { expanded.toggle() } label: {
                SettingsRow(icon: "cpu", title: interfaceText("自己选服务商和模型", "Choose providers and models"), disclosure: false).padding(.trailing, VW.Spacing.section)
                    .overlay(alignment: .trailing) { Image(systemName: expanded ? "chevron.up" : "chevron.down") }
                    .accessibilityValue(expanded ? interfaceText("已展开", "Expanded") : interfaceText("已收起", "Collapsed"))
            }
            if expanded {
                EndpointSettings(endpoint: config.stt, speech: true, reload: reload)
                EndpointSettings(endpoint: config.polish, speech: false, reload: reload)
            }
        }
        .onAppear(perform: reload)
        .sheet(item: $key, onDismiss: reload) { KeyEditor(provider: $0, savedOffline: $savedOffline) }
        .onChange(of: config) { _, _ in savedOffline = false }
    }

    private func reload() {
        config = APIConfig.current
        recovery = APIConfig.pendingPresetRecovery
        result = nil
    }

    private func apply(_ plan: BuiltInAPIPreset) {
        APIConfig.apply(plan.configuration, presetID: plan.id)
        reload()
    }

    private func check() {
        let snapshot = APIConfig.current
        if snapshot.providers.contains(.iflytek) {
            savedOffline = false
            result = interfaceText("讯飞没法自动检查，录一句试试。", "iFlytek can’t be checked automatically. Try a dictation.")
            return
        }
        checking = true
        result = interfaceText("正在检查…", "Checking…")
        Task {
            defer { checking = false }
            do {
                try await snapshot.check()
                guard snapshot == APIConfig.current else { return }
                for provider in snapshot.providers { UserDefaults.standard.removeObject(forKey: KeyVault.pendingCheckKey(for: provider)) }
                result = interfaceText("刚检查过，语音识别和整理都能用", "Just checked. Speech and polish both work.")
            } catch {
                if snapshot == APIConfig.current { result = checkMessage(error) }
            }
        }
    }
}

struct EndpointSettings: View {
    let endpoint: APIEndpointConfiguration
    let speech: Bool
    let reload: () -> Void
    enum Field: String, Identifiable { case provider, model, url; var id: String { rawValue } }
    var repair: Field? = nil
    @State private var field: Field?
    @State private var draft = ""
    private var choices: [APIProvider] { speech ? APIProvider.availableSTTCases : APIProvider.availablePolishCases }
    private var models: [String] { speech ? endpoint.provider.presetSTTModels : endpoint.provider.presetPolishModels }
    private var value: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validURL: Bool {
        guard let url = URLComponents(string: value), url.scheme == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        return !value.contains(where: \.isWhitespace)
    }

    var body: some View {
        if let repair {
            opener(repair) { Text(speech ? interfaceText("修正语音识别", "Fix speech recognition") : interfaceText("修正整理和翻译", "Fix polish and translation")) }
        } else { controls }
    }

    private func opener(_ kind: Field, @ViewBuilder label: () -> some View) -> some View {
        Button { draft = kind == .url ? endpoint.baseURL : ""; field = kind } label: { label() }
            .sheet(isPresented: Binding(get: { field == kind }, set: { if !$0 { field = nil } })) { editor(kind) }
    }

    private var controls: some View {
        Section(speech ? interfaceText("语音识别", "Speech recognition") : interfaceText("整理和翻译", "Polish and translate")) {
            opener(.provider) { SettingsRow(icon: "server.rack", title: interfaceText("服务商", "Provider"), value: endpoint.provider.settingsName) }
            if !choices.contains(endpoint.provider) {
                Text(interfaceText("这个服务商当前不可用，请换一个。", "This provider is unavailable. Choose another."))
            } else {
                opener(.model) { SettingsRow(icon: "cpu", title: interfaceText("模型", "Model"), value: endpoint.model) }
                if endpoint.provider == .custom {
                    opener(.url) {
                        SettingsRow(icon: "link", title: interfaceText("接口地址", "Base URL"),
                                    value: endpoint.baseURL.isEmpty ? interfaceText("还没填，填了才能用", "Not set. It is needed before this works.") : endpoint.baseURL,
                                    bad: endpoint.baseURL.isEmpty)
                    }
                }
            }
        }
    }

    private func editor(_ item: Field) -> some View {
            NavigationStack {
                Form {
                    if item == .provider {
                        ForEach(choices) { provider in
                            Button { update { $0 = .init(provider: provider, model: speech ? provider.defaultSTTModel : provider.defaultPolishModel) } } label: {
                                option(provider.settingsName, provider == endpoint.provider)
                            }.disabled(provider == endpoint.provider)
                        }
                    } else {
                        if item == .model {
                            ForEach(models, id: \.self) { model in
                                Button { update { $0.model = model } } label: { option(model, model == endpoint.model) }
                            }
                        }
                        TextField(item == .url ? "https://example.com/v1" : interfaceText("自己填模型名", "Enter a model name"), text: $draft, axis: .vertical)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityLabel(item == .url ? interfaceText("接口地址", "Base URL") : interfaceText("模型名", "Model name"))
                        if item == .url {
                            Text(interfaceText("只支持 https:// 开头的地址，一般以 /v1 结尾。", "Only https:// addresses are supported, usually ending in /v1."))
                        }
                        Button(item == .url ? interfaceText("保存", "Save") : interfaceText("用这个名字", "Use this name")) {
                            update { if item == .url { $0.baseURL = value } else { $0.model = value } }
                        }.disabled(item == .url ? !validURL : value.isEmpty)
                    }
                }.vwIOSForm().navigationTitle(item == .provider ? interfaceText("服务商", "Provider") :
                    item == .model ? interfaceText("模型", "Model") : interfaceText("接口地址", "Base URL"))
                .navigationBarTitleDisplayMode(.inline).toolbar { Button(interfaceText("取消", "Cancel")) { field = nil } }
            }
    }

    private func option(_ title: String, _ selected: Bool) -> some View {
        HStack { Text(title); Spacer(); if selected { Image(systemName: "checkmark") } }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func update(_ change: (inout APIEndpointConfiguration) -> Void) {
        var current = APIConfig.current
        defer { field = nil; reload() }
        let path: WritableKeyPath<SplitAPIConfiguration, APIEndpointConfiguration> = speech ? \.stt : \.polish
        guard current[keyPath: path].provider == endpoint.provider else { return }
        change(&current[keyPath: path])
        APIConfig.apply(current)
    }
}

private struct KeyEditor: View {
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
        NavigationStack {
            Form {
                if !saved {
                    Text(interfaceText("登录 \(provider.settingsName) 网站，新建并复制密钥，再回到这里粘贴。", "Sign in to \(provider.settingsName), create and copy a key, then paste it here."))
                }
                if provider == .doubaoSpeech {
                    Text(interfaceText("请用豆包语音控制台的密钥，先开通 BigASR Flash。", "Use a Doubao Speech console key with BigASR Flash enabled."))
                }
                SecureField(saved ? interfaceText("已保存，粘贴新的会替换", "Saved. Paste a new one to replace it.") : interfaceText("粘贴密钥", "Paste your key"), text: $draft)
                    .privacySensitive().textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel(interfaceText("密钥", "Key"))
                if let error { Text(error).foregroundStyle(VW.Colors.Status.error) }
                Button(interfaceText("粘贴", "Paste")) { draft = UIPasteboard.general.string ?? "" }
                if let url = URL(string: provider.keyURL), url.scheme == "https" { Link(interfaceText("获取密钥", "Get a key"), destination: url) }
                Button(checking ? interfaceText("正在检查…", "Checking…") : provider == .iflytek ? interfaceText("保存", "Save") : interfaceText("检查并保存", "Check and save")) { save() }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .onChange(of: draft) { _, _ in failedConfig = nil; error = nil }
                if let failedConfig, provider == .custom {
                    Button(interfaceText("仍然保存", "Save anyway")) { save(override: failedConfig) }
                }
                if saved {
                    Button(interfaceText("删除密钥", "Delete key"), role: .destructive) { deleting = true }
                        .confirmationDialog(interfaceText("删除密钥？", "Delete this key?"), isPresented: $deleting, titleVisibility: .visible) {
                            Button(interfaceText("删除密钥", "Delete key"), role: .destructive) {
                                if KeyVault.deleteKey(for: provider) { savedOffline = false; dismiss() }
                                else { error = interfaceText("删除失败，请重试。", "Could not delete the key. Try again.") }
                            }
                        } message: { Text(interfaceText("用到它的功能会停下来，直到重新填写。", "Features that use it stop until you add a new one.")) }
                }
            }.disabled(checking).vwIOSForm().navigationTitle(provider.settingsName + interfaceText(" 的密钥", " key"))
            .navigationBarTitleDisplayMode(.inline).toolbar { Button(interfaceText("取消", "Cancel")) { dismiss() }.disabled(checking) }
            .interactiveDismissDisabled(checking)
        }
    }

    private func save(override: SplitAPIConfiguration? = nil) {
        let candidate = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = APIConfig.current
        failedConfig = nil
        checking = true
        Task {
            defer { checking = false }
            do {
                guard current.providers.contains(provider) else { dismiss(); return }
                if let override { guard current == override else { dismiss(); return } }
                else if provider != .iflytek { try await current.check(provider, candidate: candidate) }
                guard current == APIConfig.current, KeyVault.saveKey(candidate, for: provider) else {
                    error = interfaceText("无法保存密钥，请重试。", "Could not save the key. Try again.")
                    return
                }
                savedOffline = provider == .iflytek
                dismiss()
            } catch {
                self.error = checkMessage(error)
                if provider == .custom { failedConfig = current }
            }
        }
    }
}

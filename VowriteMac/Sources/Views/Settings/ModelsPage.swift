import SwiftUI
import VowriteKit


struct ProviderPageView: View {
    var body: some View {
        SettingsPage(title: interfaceText("模型和密钥", "Models and keys")) { ProviderSections() }
    }
}

struct ProviderSections: View {
    @ObservedObject private var navigation = MainWindowNavigation.shared
    var onboarding = false
    var readiness: (Bool) -> Void = { _ in }
    @State private var config = APIConfig.current
    @State private var keyAvailability: ProviderKeyAvailability?
    @State private var recovery = APIConfig.pendingPresetRecovery
    @State private var plans = APIPresetStore.userPresets
    @State private var selected = APIConfig.activePreset?.id
    @FocusState private var focusedKey: APIProvider?
    @State private var key: APIProvider?
    @State private var refreshMessage: String?
    private let refresh = KeyRefresh.current
    private var showLogin: Bool {
        refreshMessage != nil && missingKeys.first == .openai && refresh.usesLogin(.openai)
    }
    @State private var expanded = false
    @State private var checking = false
    @State private var result: String?
    @State private var savedOffline = false
    @State private var naming = false
    @State private var name = ""
    @State private var deleting: UserAPIPreset?
    private let builtins = VoiceSetup.plans + [.localMLX]

    private var missingKeys: [APIProvider] {
        keyAvailability?.missingProviders(in: config) ?? config.missingKeys
    }

    private func hasKey(_ provider: APIProvider) -> Bool {
        keyAvailability?.hasKey(for: provider) ?? KeyVault.hasKey(for: provider)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.section) {
            if savedOffline {
                Text(interfaceText("讯飞密钥已保存，没法自动检查，录一句试试。", "iFlytek key saved. Try a dictation to check it."))
            }
            if !onboarding { status }
            SettingsSection(icon: "list.bullet", title: interfaceText("方案", "Plan"), rows: true) {
                ForEach(builtins) { preset in
                    plan(preset.id, preset.configuration.summary, detail(preset), preset.configuration)
                }
                if !onboarding { customPlans }
            }
            SettingsSection(icon: "key", title: interfaceText("密钥", "Keys"), rows: true) {
                ForEach(config.providers) { provider in
                    if provider.requiresAPIKey {
                        Button { key = provider } label: {
                            HStack {
                                Text(provider.settingsName)
                                Spacer()
                                Text(keyAvailability?.maskedKey(for: provider) ?? KeyVault.maskedKey(for: provider) ?? (missingKeys.contains(provider)
                                     ? interfaceText("还没填", "Not added") : interfaceText("已登录", "Signed in")))
                                    .accessibilityLabel(missingKeys.contains(provider) ? interfaceText("还没填", "Not added") : interfaceText("已配置", "Configured"))
                                Image(systemName: "chevron.right")
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .focused($focusedKey, equals: provider)
                            .fontWeight(onboarding && missingKeys.first == provider ? .bold : .regular)
                            .settingsLine()
                    } else { Text(provider.settingsName + interfaceText(" 不需要密钥", " needs no key")).settingsLine() }
                }
                if !onboarding {
                    Menu(interfaceText("别的服务商的密钥", "Keys for other providers")) {
                        ForEach(KeyVault.managedProviders.filter { !config.providers.contains($0) }) { provider in
                            Button(provider.settingsName + (hasKey(provider) ? interfaceText("（已存）", " (Saved)") : "")) { key = provider }
                        }
                    }.frame(maxWidth: .infinity, alignment: .trailing).settingsLine()
                }
                Text(interfaceText("密钥只存在这台 Mac 的钥匙串里。", "Keys stay in this Mac’s keychain.")).font(.caption).settingsLine()
            }
            if !onboarding {
                DisclosureGroup(interfaceText("自己选服务商和模型", "Choose providers and models"), isExpanded: $expanded) {
                    EndpointControls(endpoint: config.stt, speech: true, update: update)
                    EndpointControls(endpoint: config.polish, speech: false, update: update)
                }
                if !showLogin {
                    SettingsSection(icon: "person", title: interfaceText("用订阅登录", "Sign in with a subscription")) {
                        OpenAICodexOAuthSection(changed: reload)
                    }
                }
            }
        }
        .disabled(checking)
        .onAppear(perform: reload)
        .onChange(of: navigation.keyToEdit, initial: true) { _, provider in
            guard !onboarding, let provider else { return }
            navigation.keyToEdit = nil
            if missingKeys.contains(provider) { key = provider }
        }
        .task(id: missingKeys.first) {
            if onboarding { focusedKey = missingKeys.first }
        }
        .sheet(item: $key, onDismiss: reload) { KeyEditor(provider: $0, savedOffline: $savedOffline) }
        .alert(interfaceText("存成我的方案", "Save as my plan"), isPresented: $naming) {
            TextField(interfaceText("名称", "Name"), text: $name)
            Button(interfaceText("保存", "Save")) {
                let plan = APIPresetStore.saveUserPreset(name: name, configuration: config)
                apply(config, APIPresetStore.userPresetID(for: plan.id))
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(interfaceText("取消", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(interfaceText("删除方案？", "Delete plan?"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { plan in
            Button(interfaceText("删除", "Delete"), role: .destructive) {
                APIPresetStore.deleteUserPreset(id: plan.id)
                reload()
            }
            Button(interfaceText("取消", "Cancel"), role: .cancel) {}
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.md) {
            if let issue = config.settingsIssue {
                Button(issue.message) { expanded = true }.foregroundStyle(VW.Colors.Status.warning)
            } else if let first = missingKeys.first {
                let names = missingKeys.map(\.settingsName).joined(separator: interfaceText("、", ", "))
                if let refreshMessage {
                    HStack {
                        Label(refreshMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(VW.Colors.Status.warning)
                        Spacer()
                        Button(interfaceText("关闭提示", "Dismiss")) {
                            refresh.dismiss()
                            reload()
                        }
                    }
                } else {
                    Label(interfaceText("还没填 \(names) 的密钥", "Missing keys: \(names)"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(VW.Colors.Status.warning)
                }
                if showLogin {
                    OpenAICodexOAuthSection(changed: reload)
                } else {
                    Button(interfaceText("填密钥", "Add key")) { key = first }.buttonStyle(SettingsPrimaryButton())
                }
            } else {
                Text(result ?? interfaceText("密钥都齐了", "All keys are in place"))
                Button(interfaceText("检查连接", "Check connection"), action: check)
            }
            if let recovery {
                Text(interfaceText("\(recovery.name) 方案已不可用", "The \(recovery.name) plan is unavailable."))
                recommended
                Button(interfaceText("保留当前配置", "Keep current")) {
                    APIConfig.acknowledgePresetRecoveryKeepingCurrentConfiguration()
                    reload()
                }
            }
        }
    }

    private var recommended: some View {
        Button(interfaceText("换回推荐的 Groq + DeepSeek", "Use recommended Groq + DeepSeek")) {
            apply(.recommended, BuiltInAPIPreset.recommended.id)
        }
    }

    @ViewBuilder private var customPlans: some View {
        ForEach(plans) { user in
            HStack {
                plan(APIPresetStore.userPresetID(for: user.id), user.name, user.configuration.summary, user.configuration)
                Button { deleting = user } label: { Image(systemName: "trash") }
                    .accessibilityLabel(interfaceText("删除方案", "Delete plan ") + user.name)
            }
        }
        if selected == nil { LabeledContent(interfaceText("自己选的", "Custom"), value: config.summary) }
        HStack {
            Spacer()
            Button(interfaceText("存成我的方案", "Save as my plan")) {
                name = APIPresetStore.defaultPresetName(for: config)
                naming = true
            }
            if config != .recommended { recommended }
        }.settingsLine()
    }

    private func detail(_ preset: BuiltInAPIPreset) -> String {
        switch preset {
        case .groqOnly: interfaceText("有免费额度，1 个密钥", "Free quota, 1 key")
        case .openAIAllInOne: interfaceText("付费，1 个密钥", "Paid, 1 key")
        case .localMLX: interfaceText("本地整理，1 个密钥", "Local polish, 1 key")
        default: interfaceText("2 个密钥", "2 keys")
        }
    }

    private func plan(_ id: String, _ title: String, _ subtitle: String, _ value: SplitAPIConfiguration) -> some View {
        Button { apply(value, id) } label: {
            HStack {
                if onboarding {
                    Text(title)
                    Text(subtitle).font(.footnote).foregroundStyle(VW.Colors.Text.secondary)
                } else {
                    VStack(alignment: .leading, spacing: VW.Spacing.xs) {
                        Text(title)
                        Text(subtitle).font(.footnote).foregroundStyle(VW.Colors.Text.secondary)
                    }
                }
                Spacer()
                if selected == id { Image(systemName: "checkmark").foregroundStyle(VW.Colors.Action.primary) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected == id ? .isSelected : []).settingsLine()
    }

    private func reload() {
        let current = APIConfig.current
        config = current
        let availability = ProviderKeyAvailability(
            isAvailable: { provider in
                if current.stt.provider == provider { return current.stt.hasKey }
                if current.polish.provider == provider { return current.polish.hasKey }
                return KeyVault.hasKey(for: provider)
            },
            maskedKey: KeyVault.maskedKey
        )
        keyAvailability = availability
        let missing = availability.missingProviders(in: current)
        for provider in current.providers where availability.hasKey(for: provider) { refresh.resolve(provider) }
        refreshMessage = missing.first.flatMap(refresh.message)
        AppStateHolder.shared?.refreshSetup()
        let active = APIConfig.activePreset
        selected = active?.configuration == current ? active?.id : APIPresetStore.matchingPreset(for: current)?.id
        recovery = APIConfig.pendingPresetRecovery
        plans = APIPresetStore.userPresets
        result = nil
        readiness(current.settingsIssue == nil && missing.isEmpty)
    }

    private func apply(_ value: SplitAPIConfiguration, _ id: String?) {
        let current = APIConfig.current
        if current.stt.provider != value.stt.provider { current.stt.rememberEndpoint(speech: true) }
        if current.polish.provider != value.polish.provider { current.polish.rememberEndpoint(speech: false) }
        APIConfig.apply(value, presetID: id)
        AuthManager.shared.setAuthMode(.apiKey)
        savedOffline = false
        reload()
    }

    private func update(_ speech: Bool, _ endpoint: APIEndpointConfiguration) {
        var next = APIConfig.current
        if speech { next.stt = endpoint } else { next.polish = endpoint }
        apply(next, APIPresetStore.matchingPreset(for: next)?.id)
    }

    private func check() {
        let snapshot = APIConfig.current
        if snapshot.providers.contains(.iflytek) {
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
                result = interfaceText("刚检查过，语音识别和整理都能用", "Just checked. Speech and polish both work.")
            } catch {
                if snapshot == APIConfig.current { result = checkMessage(error) }
            }
        }
    }
}

struct ProviderKeyAvailability: Equatable {
    private let availableProviders: Set<APIProvider>
    private let maskedKeys: [APIProvider: String]

    init(isAvailable: (APIProvider) -> Bool, maskedKey: (APIProvider) -> String?) {
        availableProviders = Set(APIProvider.allCases.filter(isAvailable))
        maskedKeys = Dictionary(uniqueKeysWithValues: APIProvider.allCases.compactMap { provider in
            maskedKey(provider).map { (provider, $0) }
        })
    }

    func maskedKey(for provider: APIProvider) -> String? { maskedKeys[provider] }
    func hasKey(for provider: APIProvider) -> Bool { availableProviders.contains(provider) }
    func missingProviders(in configuration: SplitAPIConfiguration) -> [APIProvider] {
        configuration.providers.filter { $0.requiresAPIKey && !hasKey(for: $0) }
    }
}

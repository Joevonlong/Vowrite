import VowriteKit
import SwiftUI

// MARK: - Mode Editor Sheet

struct ModeEditorSheet: View {
    /// Pass an existing mode to edit, or nil to create new.
    let existingMode: Mode?
    let onSave: (Mode) -> Void
    let onDelete: ((Mode) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var styleManager = OutputStyleManager.shared

    @State private var draft: Mode
    /// Snapshot of the mode at sheet open. `draft != baseline` means the user
    /// has unsaved edits; we use this to gate dismissal and to confirm
    /// before discarding via Cancel.
    @State private var baseline: Mode
    @State private var showIconPicker = false
    @State private var showDeleteConfirm = false
    @State private var showCancelConfirm = false

    /// F-077: `template` seeds a new (non-builtin) Mode's name/icon/prompt
    /// from a `ModeTemplate` preset. Ignored when `existingMode` is set.
    init(existingMode: Mode?, template: ModeTemplate? = nil, onSave: @escaping (Mode) -> Void, onDelete: ((Mode) -> Void)? = nil) {
        self.existingMode = existingMode
        self.onSave = onSave
        self.onDelete = onDelete

        let initial: Mode
        if let existingMode {
            initial = existingMode
        } else if let template {
            initial = Mode(
                id: UUID(),
                name: template.name,
                icon: template.icon,
                isBuiltin: false,
                sttModel: nil,
                language: nil,
                polishEnabled: true,
                polishModel: nil,
                systemPrompt: template.systemPrompt,
                userPrompt: "",
                temperature: 0.3,
                autoPaste: true,
                outputStyleId: nil,
                shortcutIndex: nil
            )
        } else {
            initial = Mode(
                id: UUID(),
                name: "",
                icon: "sparkles",
                isBuiltin: false,
                sttModel: nil,
                language: nil,
                polishEnabled: true,
                polishModel: nil,
                systemPrompt: "",
                userPrompt: "",
                temperature: 0.3,
                autoPaste: true,
                outputStyleId: nil,
                shortcutIndex: nil
            )
        }
        _draft = State(initialValue: initial)
        _baseline = State(initialValue: initial)
    }

    private var isDirty: Bool { draft != baseline }

    private var isNew: Bool { existingMode == nil }
    private var tooLong: Bool { draft.name != baseline.name && draft.name.count > 12 }
    private var requiresPrompt: Bool { isNew && !draft.isTranslation && draft.polishEnabled }

    private var canSave: Bool {
        guard !tooLong, !requiresPrompt || !draft.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard !draft.name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        // F-063: translation mode requires a non-empty target language
        if draft.isTranslation {
            guard let target = draft.targetLanguage,
                  !target.isEmpty,
                  SupportedLanguage(rawValue: target) != nil else { return false }
        }
        return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VW.Spacing.section) {
                    Text(isNew ? interfaceText("新建场景", "New Scene") : interfaceText("编辑场景", "Edit Scene"))
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)

                    // ── Basic ──
                    SettingsSection(icon: "square.and.pencil", title: interfaceText("基本信息", "Basic")) {
                        HStack(spacing: VW.Spacing.xxl) {
                            // Icon preview + picker
                            Button { showIconPicker = true } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: VW.Radius.control)
                                        .fill(VW.Colors.Action.soft)
                                        .frame(width: 48, height: 48)
                                    Image(systemName: draft.icon)
                                        .font(.title2)
                                        .foregroundColor(VW.Colors.Action.primary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(interfaceText("换图标", "Choose scene icon"))
                            .popover(isPresented: $showIconPicker) {
                                IconPickerView(selected: $draft.icon)
                            }

                            VStack(alignment: .leading, spacing: VW.Spacing.xs) {
                                Text(interfaceText("名称", "Scene Name"))
                                    .font(.system(size: 13, weight: .medium))
                                TextField(interfaceText("名称", "Scene Name"), text: Binding(
                                    get: { draft.macTitle },
                                    set: { if $0 != draft.macTitle { draft.name = $0 } }
                                ))
                                    .textFieldStyle(.roundedBorder)
                                    .labelsHidden()
                            }
                        }
                    }

                    if tooLong {
                        Text(interfaceText("请缩短到 12 字以内才能保存", "Shorten to 12 characters to save")).foregroundStyle(VW.Colors.Status.error)
                    }
                    if !draft.isTranslation { ScenePolishControl(mode: $draft, opened: baseline, isNew: isNew) }
                    promptEditor(requiresPrompt ? interfaceText("想写成什么样（必填）", "How it should read (required)") : interfaceText("完整提示词", "Full prompt"), text: $draft.systemPrompt)
                    DisclosureGroup(interfaceText("高级", "Advanced")) {
                        SettingsSection(icon: "arrow.triangle.branch", title: interfaceText("场景类型", "Mode Type")) {
                            Toggle(interfaceText("翻译场景", "Translation Mode"), isOn: Binding(
                                get: { draft.isTranslation },
                                set: { newVal in
                                    draft.isTranslation = newVal
                                    // Sensible defaults when flipping the switch on
                                    if newVal {
                                        if draft.targetLanguage == nil || draft.targetLanguage?.isEmpty == true {
                                            draft.targetLanguage = SupportedLanguage.en.rawValue
                                        }
                                        // Translation always requires the LLM step
                                        draft.polishEnabled = true
                                    } else if let level = draft.macPolishLevel {
                                        draft.selectMacLevel(level)
                                    }
                                }
                            ))
                            .animation(reduceMotion ? nil : VW.Anim.easeStandard, value: draft.isTranslation)
                            .disabled(draft.isBuiltin && draft.isTranslation)   // can't disable on builtin Translate

                            if draft.isTranslation {
                                HStack(alignment: .top, spacing: VW.Spacing.md) {
                                    Image(systemName: "info.circle")
                                        .foregroundColor(VW.Colors.Action.primary)
                                    Text(interfaceText("会翻译成指定语言，不使用输出格式和补充要求。", "Speech is translated into your target language. Output Style and User Prompt are not used in this mode."))
                                        .font(.caption)
                                        .foregroundColor(VW.Colors.Text.secondary)
                                }
                            }
                        }

                        if draft.isTranslation {
                            translationSections
                        } else {
                            polishSections
                        }
                    }

                    // ── Danger zone ──
                    if !isNew {
                        SettingsSection(icon: "arrow.counterclockwise", title: interfaceText("场景选项", "Scene Options")) {
                            if draft.isBuiltin {
                                Button(interfaceText("恢复默认", "Reset to Default")) {
                                    resetToDefault()
                                }
                                .foregroundColor(VW.Colors.Status.warning)
                            } else {
                                Button(interfaceText("删除场景", "Delete This Scene")) {
                                    showDeleteConfirm = true
                                }
                                .foregroundColor(VW.Colors.Status.error)
                            }
                        }
                    }
                }
                .padding(VW.Spacing.section)
            }
            .settingsPageStyle()
            .frame(minWidth: 500, idealWidth: 540, minHeight: 560, idealHeight: 660)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(interfaceText("取消", "Cancel")) { requestCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(interfaceText("保存", "Save")) { save() }
                        .buttonStyle(SettingsPrimaryButton())
                        .disabled(!canSave)
                }
            }
            // Block out-of-band sheet dismissal while there are unsaved edits.
            // Cancel is the only path out, and Cancel will prompt if dirty.
            .interactiveDismissDisabled(isDirty)
            .confirmationDialog(
                interfaceText("删除“\(draft.macTitle)”？", "Delete \"\(draft.macTitle)\"?"),
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(interfaceText("删除", "Delete"), role: .destructive) {
                    onDelete?(draft)
                    dismiss()
                }
                Button(interfaceText("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(interfaceText("这个场景和它的设置都会被永久删除。", "This scene and all its settings will be permanently removed."))
            }
            .confirmationDialog(
                interfaceText("放弃更改？", "Discard your changes?"),
                isPresented: $showCancelConfirm,
                titleVisibility: .visible
            ) {
                Button(interfaceText("放弃更改", "Discard Changes"), role: .destructive) { dismiss() }
                Button(interfaceText("继续编辑", "Keep Editing"), role: .cancel) {}
            } message: {
                Text(interfaceText("未保存的场景编辑会丢失。", "Unsaved edits to this scene will be lost."))
            }
        }
    }

    private func requestCancel() {
        if isDirty {
            showCancelConfirm = true
        } else {
            dismiss()
        }
    }

    // MARK: - F-063 Translation Sections

    @ViewBuilder
    private var translationSections: some View {
        SettingsSection(icon: "globe", title: interfaceText("语言", "Languages")) {
            HStack {
                Text(interfaceText("说的语言", "Source Language"))
                Spacer()
                LanguageRegionPicker(selection: Binding(
                    get: { draft.settingsSource },
                    set: { draft.settingsSource = $0 }
                ))
            }

            HStack {
                Text(interfaceText("译成", "Target Language"))
                Spacer()
                // Translation target excludes "Auto-detect" — must be explicit
                LanguageRegionPicker(selection: Binding(
                    get: { SupportedLanguage(rawValue: draft.targetLanguage ?? "") ?? .en },
                    set: { draft.targetLanguage = $0.rawValue }
                ), excludeAuto: true)
            }

        }
        processingOptions
    }

    private func promptEditor(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: VW.Spacing.sm) {
            Text(title)
            TextEditor(text: text).frame(height: 90).accessibilityLabel(title)
        }
    }

    @ViewBuilder private var polishSections: some View {
        processingOptions
        if draft.polishEnabled {
            promptEditor(interfaceText("补充要求，可以不填", "Extra instructions, optional"), text: $draft.userPrompt)
        }
    }

    private var processingOptions: some View {
        VStack(spacing: VW.Spacing.md) {
            Toggle(interfaceText("自动输入到光标处", "Insert at the cursor"), isOn: $draft.autoPaste)
            if draft.polishEnabled {
                Slider(value: $draft.temperature, in: 0...1, step: 0.1) { Text(interfaceText("随机程度", "Temperature")) }
                    .accessibilityValue(String(format: "%.1f", draft.temperature))
                Text(String(format: "%.1f", draft.temperature))
                if !draft.isTranslation {
                    Picker(interfaceText("输出格式", "Output format"), selection: $draft.outputStyleId) {
                        Text(interfaceText("不指定", "None")).tag(UUID?.none)
                        ForEach(styleManager.styles.filter { $0.id != OutputStyle.noneId }) { style in
                            Label(style.macTitle, systemImage: style.icon).tag(Optional(style.id))
                        }
                    }
                }
            }
        }
    }

    private func save() {
        onSave(draft)
        dismiss()
    }

    private func resetToDefault() {
        guard draft.isBuiltin,
              let original = Mode.builtinModes.first(where: { $0.id == draft.id }) else { return }
        draft = original
    }
}

private extension OutputStyle {
    var macTitle: String {
        guard isBuiltin, OutputStyle.builtinStyles.contains(where: { $0.id == id && $0.name == name }) else { return name }
        let labels = ["Bullet List": "项目符号列表", "Numbered List": "编号列表", "Email": "邮件",
                      "Meeting Notes": "会议纪要", "Social Post": "社交媒体帖子", "Technical Doc": "技术文档"]
        return interfaceText(labels[name] ?? name, name)
    }
}

private struct ScenePolishControl: View {
    @Binding var mode: Mode
    let opened: Mode
    let isNew: Bool

    private var caption: String {
        switch mode.macDisplayedLevel {
        case .raw: interfaceText("呃，明天下午三点，不对，四点开会", "um, meeting tomorrow at three, no, four")
        case .light: interfaceText("明天下午四点开会。", "Meeting tomorrow at four.")
        case .smooth: interfaceText("明天下午四点开会，请准时。", "The meeting is tomorrow at 4 pm. Please be on time.")
        case .rewrite: interfaceText("会议定在明天下午四点，请准时参加。", "Our meeting is set for 4 pm tomorrow. Please arrive on time.")
        case nil: isNew ? interfaceText("未选择档位时使用原有润色规则", "Without a level, the original polish rules apply.") : mode.macLevelTitle
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.sm) {
            Text(interfaceText("改动多少", "How much to change"))
            HStack(spacing: VW.Spacing.xs) {
                ForEach(PolishLevel.allCases, id: \.self) { level in
                    let selected = mode.macDisplayedLevel == level
                    Button { mode.selectMacLevel(level) } label: {
                        Text(interfaceText(level.title, level.label(chinese: false)))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, VW.Spacing.sm)
                            .background(selected ? VW.Colors.Ink.fill : Color.clear,
                                        in: RoundedRectangle(cornerRadius: VW.Radius.control))
                            .foregroundStyle(selected ? VW.Colors.Ink.onFill : VW.Colors.Text.primary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(VW.Spacing.xs)
            .background(VW.Colors.Surface.secondary, in: RoundedRectangle(cornerRadius: VW.Radius.control))
            Text(caption).foregroundStyle(VW.Colors.Text.secondary)
            if mode.macPolishLevel != nil {
                Button(interfaceText("改回原来的写法", "Restore previous writing style")) {
                    mode.restoreMacWritingStyle(opened: opened)
                }.buttonStyle(.bordered)
            }
            if mode.hasMacTemplateVariables {
                Label(mode.macPolishLevel == nil
                     ? interfaceText("选一档后，{text} 这类变量不再替换", "Choosing a level stops replacing variables like {text}.")
                     : interfaceText("更改档位后，模板变量会当作普通文字，不再替换。",
                                     "Changing the level will treat template variables as plain text."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(VW.Colors.Status.warning)
            }
        }
    }
}

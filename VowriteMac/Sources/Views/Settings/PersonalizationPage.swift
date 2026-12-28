import SwiftUI
import VowriteKit

typealias PersonalizationPageView = WritingPageView

extension Mode {
    var macTitle: String {
        guard isBuiltin else { return name }
        let names = ["Dictation": "听写", "Clean": "通顺", "Email": "邮件", "Chat": "消息",
                     "Note": "笔记", "Code Comment": "代码注释", "Command": "指令", "Translate": "翻译"]
        return interfaceText(names[name] ?? name, name)
    }
}

struct WritingPageView: View {
    @ObservedObject private var modeManager = ModeManager.shared
    @State private var editingMode: Mode?
    @State private var isCreatingNew = false
    @State private var isPickingTemplate = false
    @State private var selectedTemplate: ModeTemplate?

    var body: some View {
        SettingsPage(title: interfaceText("写作", "Writing")) {
            SettingsSection(icon: "pencil", title: interfaceText("写作场景", "Writing scenes")) {
                ForEach(Array(modeManager.modes.enumerated()), id: \.element.id) { index, mode in
                    scene(mode, index)
                    Divider()
                }
                HStack {
                    Button(interfaceText("新建场景", "New scene")) { isCreatingNew = true }.buttonStyle(SettingsPrimaryButton())
                    Button(interfaceText("从模板新建", "New from template")) { isPickingTemplate = true }
                }
            }
            PerAppModesSectionView()
            WritingPreferencesCard()
        }
        // Edit sheet
        .sheet(item: $editingMode) { mode in
            ModeEditorSheet(
                existingMode: mode,
                onSave: { updated in
                    modeManager.updateMode(updated)
                },
                onDelete: { mode in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        modeManager.deleteMode(mode)
                    }
                }
            )
        }
        // Create sheet
        .sheet(isPresented: $isCreatingNew, onDismiss: { selectedTemplate = nil }) {
            ModeEditorSheet(
                existingMode: nil,
                template: selectedTemplate,
                onSave: { newMode in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        modeManager.addMode(newMode)
                    }
                }
            )
        }
        // F-077: Template picker sheet. Presenting the create sheet in
        // onDismiss (rather than from the picker's own pick action) avoids
        // the two `.sheet` modifiers racing on the same view.
        .sheet(isPresented: $isPickingTemplate, onDismiss: {
            if selectedTemplate != nil {
                isCreatingNew = true
            }
        }) {
            ModeTemplatePickerSheet(onPick: { template in
                selectedTemplate = template
            })
        }
    }

    private func scene(_ mode: Mode, _ index: Int) -> some View {
        let selected = modeManager.currentModeId == mode.id
        return HStack(spacing: VW.Spacing.md) {
            Button {
                modeManager.select(mode)
                PerAppModeManager.shared.noteManualModeSwitch()
            } label: {
                HStack {
                    Image(systemName: "checkmark").opacity(selected ? 1 : 0).foregroundStyle(VW.Colors.Action.primary)
                    Label(mode.macTitle, systemImage: mode.icon)
                    Spacer()
                    if mode.isTranslation {
                        Text(interfaceText("译成", "Into ") + (SupportedLanguage(rawValue: mode.targetLanguage ?? "") ?? .en).settingsName)
                    } else { Text(mode.polishEnabled ? interfaceText("润色", "Polish") : interfaceText("原样", "As is")) }
                    if index < 9 { Text("⌃\(index + 1)").monospaced() }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            Button(interfaceText("编辑", "Edit")) { editingMode = mode }
                .accessibilityLabel(interfaceText("编辑", "Edit ") + mode.macTitle)
            Button { duplicateMode(mode) } label: { Image(systemName: "doc.on.doc") }
                .accessibilityLabel(interfaceText("复制一份", "Duplicate ") + mode.macTitle)
        }
    }

    private func duplicateMode(_ mode: Mode) {
        var copy = Mode(
            id: UUID(),
            name: mode.macTitle + interfaceText(" 副本", " Copy"),
            icon: mode.icon,
            isBuiltin: false,
            sttModel: mode.sttModel,
            language: mode.language,
            polishEnabled: mode.polishEnabled,
            polishModel: mode.polishModel,
            systemPrompt: mode.systemPrompt,
            userPrompt: mode.userPrompt,
            temperature: mode.temperature,
            autoPaste: mode.autoPaste,
            outputStyleId: mode.outputStyleId,
            shortcutIndex: nil, isTranslation: mode.isTranslation, targetLanguage: mode.targetLanguage
        )
        copy.polishLevel = mode.polishLevel
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            modeManager.addMode(copy)
        }
        // Open editor for the copy so user can rename
        editingMode = copy
    }
}

private struct WritingPreferencesCard: View {
    // Keep an uncommitted draft across sidebar changes and window recreation, in memory only.
    @MainActor private static var pending: String?
    @State private var draft = pending ?? PromptConfig.userPrompt
    @State private var saved = PromptConfig.userPrompt
    @State private var clear = false

    var body: some View {
        SettingsSection(icon: "text.alignleft", title: interfaceText("写作偏好，可以套一个模板", "Writing preferences: start from a template")) {
            HStack(spacing: VW.Spacing.xs) {
                ForEach(WritingDefaults.templates, id: \.0) { title, value in
                    Button(title) { draft = value }.controlSize(.small)
                }
            }
            TextField(interfaceText("对所有场景都生效的要求", "Applies to every scene"), text: $draft, axis: .vertical)
                .lineLimit(4...10).textFieldStyle(.roundedBorder)
                .onChange(of: draft) { _, value in Self.pending = value == saved ? nil : value }
            HStack {
                Button(interfaceText("清空", "Clear"), role: .destructive) { clear = true }
                    .confirmationDialog(interfaceText("清空写作偏好？", "Clear writing preferences?"), isPresented: $clear) {
                        Button(interfaceText("清空", "Clear"), role: .destructive) { save("") }
                    }
                Spacer()
                if saved != draft {
                    Button(interfaceText("放弃更改", "Discard")) { draft = saved }
                    Button(interfaceText("保存偏好", "Save preferences")) { save(draft) }.buttonStyle(SettingsPrimaryButton())
                }
            }
        }
    }

    private func save(_ value: String) {
        saved = value.trimmingCharacters(in: .whitespacesAndNewlines)
        PromptConfig.userPrompt = saved
        PromptConfig.isUserPromptLocked = !saved.isEmpty
        draft = saved
        Self.pending = nil
    }
}

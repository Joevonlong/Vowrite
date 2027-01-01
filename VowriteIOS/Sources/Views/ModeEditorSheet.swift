import SwiftUI
import VowriteKit

func sceneIcon(_ name: String) -> String { UIImage(systemName: name) == nil ? "pencil" : name }

let sceneChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
func sceneCopy(_ zh: String, _ en: String) -> String { interfaceText(zh, en) }

struct ModeEditorSheet: View {
    let existingMode: Mode?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var instructions: String
    @State private var level: PolishLevel
    @State private var icon: String
    @State private var showIcons = false
    @State private var confirmChange = false
    @State private var discard = false

    init(existingMode mode: Mode?) {
        existingMode = mode
        _name = State(initialValue: Self.editableName(mode))
        _instructions = State(initialValue: mode?.editableInstructions ?? "")
        _level = State(initialValue: mode?.sceneLevel ?? .smooth)
        _icon = State(initialValue: mode?.icon ?? "pencil")
    }

    // The full English label "Prompt for AI" exceeds the editor's twelve-character limit.
    private static func editableName(_ mode: Mode?) -> String {
        guard let mode else { return "" }
        let title = mode.sceneTitle(chinese: sceneChinese)
        return title.count > 12 ? mode.sceneTitle(chinese: sceneChinese, keyboard: true) : title
    }

    private var instructionsTitle: String {
        existingMode?.usesFactoryPrompt == true ? sceneCopy("补充要求（选填）", "Additional instructions (optional)")
            : sceneCopy("想写成什么样", "How it should read")
    }

    private var valid: Bool {
        name.count <= 12 && instructions.count <= 500 && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (existingMode?.usesFactoryPrompt == true || !instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            existingMode?.editableInstructions == "")
    }

    private var reset: Bool { existingMode?.writingScene != nil }
    private var changeTitle: String {
        reset ? sceneCopy("恢复默认", "Restore defaults") : sceneCopy("删除场景", "Delete scene")
    }

    private var example: String {
        switch level {
        case .raw: interfaceText("呃，明天下午三点，不对，四点开会", "um, meeting tomorrow at three, no, four")
        case .light: interfaceText("明天下午四点开会。", "Meeting tomorrow at four.")
        case .smooth: interfaceText("明天下午四点开会，请准时。", "The meeting is tomorrow at 4 pm. Please be on time.")
        case .rewrite: interfaceText("会议定在明天下午四点，请准时参加。", "Our meeting is set for 4 pm tomorrow. Please arrive on time.")
        }
    }

    private var levels: some View {
        ForEach(PolishLevel.allCases.filter { $0 != .raw || level == .raw }, id: \.self) { value in
            Button { level = value } label: {
                Text(value.label(chinese: sceneChinese)).frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                    .background(value == level ? VW.Colors.Action.soft : VW.Colors.Surface.canvas, in: RoundedRectangle(cornerRadius: VW.Radius.control))
            }.accessibilityAddTraits(value == level ? .isSelected : [])
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Button { showIcons = true } label: {
                            Image(systemName: sceneIcon(icon)).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.borderless).accessibilityLabel(interfaceText("换图标", "Change icon"))
                        TextField(interfaceText("例如：周报", "For example: Weekly report"), text: $name, axis: .vertical)
                            .accessibilityLabel(interfaceText("名称", "Name"))
                    }
                } header: {
                    heading(sceneCopy("名称", "Name"), name.count, 12)
                }
                Section(sceneCopy("改动多少", "How much to change")) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: VW.Spacing.xs) { levels }
                        VStack(spacing: VW.Spacing.xs) { levels }
                    }.buttonStyle(.borderless)
                    Text(example).font(.footnote).foregroundStyle(VW.Colors.Text.secondary)
                    if existingMode?.losesVariables(level: level, instructions: instructions) == true {
                        Text(sceneCopy("更改档位后，模板变量会当作普通文字，不再替换。",
                                       "Changing the level will treat template variables as plain text."))
                            .font(.footnote).foregroundStyle(VW.Colors.Status.warning)
                    }
                }
                Section {
                    TextField(sceneCopy("描述你的要求", "Describe the result"), text: $instructions, axis: .vertical)
                        .lineLimit(5...12)
                        .accessibilityLabel(instructionsTitle)
                } header: {
                    heading(instructionsTitle, instructions.count, 500)
                }
                if let mode = existingMode {
                    Button(changeTitle, role: .destructive) { confirmChange = true }
                        .confirmationDialog(changeTitle, isPresented: $confirmChange, titleVisibility: .visible) {
                            Button(changeTitle, role: .destructive) {
                                let manager = ModeManager.shared
                                manager.reload()
                                if reset { manager.resetBuiltinMode(mode) } else { manager.deleteMode(mode) }
                                dismiss()
                            }
                            Button(sceneCopy("取消", "Cancel"), role: .cancel) {}
                        } message: {
                            if reset {
                                Text(sceneCopy("名称、要求和改动程度都会还原",
                                               "Name, instructions and level go back to the default."))
                            }
                        }
                }
            }
            .textCase(nil)
            .vwIOSForm()
            .navigationTitle(existingMode == nil ? sceneCopy("新建场景", "New scene") : sceneCopy("编辑场景", "Edit scene"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sceneCopy("取消", "Cancel")) {
                        if changed { discard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sceneCopy("完成", "Done"), action: save).disabled(!valid)
                }
            }
            .interactiveDismissDisabled(changed)
            .confirmationDialog(sceneCopy("放弃更改？", "Discard changes?"), isPresented: $discard, titleVisibility: .visible) {
                Button(sceneCopy("放弃更改", "Discard changes"), role: .destructive) { dismiss() }
                Button(sceneCopy("继续编辑", "Keep editing"), role: .cancel) {}
            }
            .sheet(isPresented: $showIcons) { iOSIconPickerView(selected: $icon) }
        }
        .tint(VW.Colors.Action.primary)
    }

    private var changed: Bool {
        name != Self.editableName(existingMode) ||
        instructions != (existingMode?.editableInstructions ?? "") || icon != (existingMode?.icon ?? "pencil") ||
        level != (existingMode?.sceneLevel ?? .smooth)
    }

    @ViewBuilder private func heading(_ title: String, _ count: Int, _ limit: Int) -> some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xs) {
            HStack {
                Text(title)
                Spacer()
                Text("\(count)/\(limit)").monospacedDigit()
                    .foregroundStyle(count > limit ? VW.Colors.Status.error : VW.Colors.Text.secondary)
            }
            if count > limit {
                Text(sceneCopy("请缩短到 \(limit) 字以内才能保存", "Shorten to \(limit) characters to save."))
                    .foregroundStyle(VW.Colors.Status.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }

    private func save() {
        guard valid else { return }
        let manager = ModeManager.shared
        manager.reload()
        if let mode = existingMode {
            guard let latest = manager.modes.first(where: { $0.id == mode.id }) else { dismiss(); return }
            manager.updateMode(latest.editingScene(name: name == Self.editableName(mode) ? latest.name : name,
                                                 instructions: instructions == mode.editableInstructions ? latest.editableInstructions : instructions,
                                                 level: level == mode.sceneLevel ? latest.sceneLevel : level,
                                                 icon: icon == mode.icon ? latest.icon : icon))
        } else if var draft = Mode.customScene(name: name, prompt: instructions, level: level) {
            draft.icon = icon
            manager.addMode(draft)
        }
        dismiss()
    }
}

// MARK: - Icon Picker (iOS)

// swiftlint:disable:next type_name
private struct iOSIconPickerView: View {
    @Binding var selected: String
    @Environment(\.dismiss) private var dismiss

    private static let names = interfaceText(
        "麦克风|闪光|信封|聊天|笔记|代码|文档|列表|人物|公文包|毕业帽|画笔|工具|心形|星星|闪电|地球|音符|相机|书本|铅笔|扩音器|旗帜|标签|书签|报纸|电话|图表|思考|文字气泡",
        "Microphone|Sparkles|Envelope|Chat|Note|Code|Document|List|Person|Briefcase|Graduation cap|Brush|Tools|Heart|Star|Lightning|Globe|" +
        "Music|Camera|Book|Pencil|Megaphone|Flag|Tag|Bookmark|Newspaper|Phone|Chart|Thinking|Text bubble"
    ).components(separatedBy: "|")
    private static let icons = [
        "mic.fill", "sparkles", "envelope", "bubble.left", "note.text",
        "chevron.left.forwardslash.chevron.right", "doc.text", "list.bullet",
        "person.fill", "briefcase.fill", "graduationcap.fill", "paintbrush.fill",
        "wrench.and.screwdriver.fill", "heart.fill", "star.fill", "bolt.fill",
        "globe", "music.note", "camera.fill", "book.fill",
        "pencil", "megaphone.fill", "flag.fill", "tag.fill",
        "bookmark.fill", "newspaper.fill", "phone.fill", "chart.bar.fill",
        "brain.head.profile", "text.bubble.fill",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: VW.Spacing.xl) {
                    ForEach(Self.icons.indices, id: \.self) { index in
                        let icon = Self.icons[index]
                        let isSelected = selected == icon
                        Button {
                            selected = icon
                            dismiss()
                        } label: {
                            Image(systemName: icon)
                                .font(.title2)
                                .frame(width: 52, height: 52)
                                .background(isSelected
                                    ? VW.Colors.Accent.strong
                                    : VW.Colors.Background.elevated)
                                .cornerRadius(VW.Radius.xxl)
                                .overlay(
                                    RoundedRectangle(cornerRadius: VW.Radius.xxl)
                                        .stroke(isSelected ? VW.Colors.Action.primary : Color.clear, lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isSelected ? VW.Colors.Action.primary : VW.Colors.Text.primary)
                        .accessibilityLabel(Self.names[index])
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding()
            }
            .background(VW.Colors.Surface.canvas)
            .tint(VW.Colors.Action.primary)
            .navigationTitle(sceneCopy("选择图标", "Choose icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sceneCopy("完成", "Done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

import SwiftUI
import VowriteKit

struct WritingView: View {
    @ObservedObject private var manager = ModeManager.shared
    @State private var editing: Mode?
    @State private var creating = false

    var body: some View {
        Form {
            Section {
                ForEach(manager.pencilScenes) { mode in
                    Button { editing = mode } label: {
                        SettingsRow(icon: mode.icon, title: mode.sceneTitle(chinese: sceneChinese),
                                    value: mode.sceneLevel.label(chinese: sceneChinese))
                    }.accessibilityHint(interfaceText("编辑场景", "Edit scene"))
                }
                Button { creating = true } label: { Label(interfaceText("新建场景", "New scene"), systemImage: "plus") }
            } footer: { Text(interfaceText("在键盘上按住铅笔换场景。", "Hold the pencil on the keyboard to switch.")) }
        }
        .sheet(item: $editing) { ModeEditorSheet(existingMode: $0) }
        .sheet(isPresented: $creating) { ModeEditorSheet(existingMode: nil) }
    }
}

struct WritingPreferences: View {
    @State private var saved = PromptConfig.userPrompt
    @State private var draft = PromptConfig.userPrompt
    @State private var clear = false
    @State private var discard = false
    @Environment(\.dismiss) private var dismiss
    @State private var leaving = false
    private let templates = [
        (interfaceText("正式", "Formal"), interfaceText("用正式、专业的语气，清楚简洁。", "Use a formal, professional tone. Clear and concise.")),
        (interfaceText("随意", "Casual"), interfaceText("自然口语，放松一点。", "Keep it natural and relaxed.")),
        (interfaceText("学术", "Academic"), interfaceText("用学术写法，术语准确。", "Academic style with precise terms.")),
        (interfaceText("创意", "Creative"), interfaceText("可以有画面感，用词生动。", "Vivid language is welcome.")),
        (interfaceText("技术", "Technical"), interfaceText("技术词原样保留，准确不含糊。", "Keep technical terms exactly as said."))
    ]

    var body: some View {
        Form {
            Section(interfaceText("套一个模板", "Start from a template")) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: VW.Spacing.xs) { chips(templates.indices) }.fixedSize()
                    VStack(alignment: .leading) {
                        HStack { chips(0..<3) }; HStack { chips(3..<5) }
                    }.fixedSize()
                    VStack(alignment: .leading) { chips(templates.indices) }
                }.buttonStyle(.borderless)
            }
            Section(interfaceText("对所有场景都生效的要求", "Applies to every scene")) {
                TextField(interfaceText("例如：称呼用“您”，日期写成 12 月 28 日", "For example: use British spelling, write dates as 28 December"),
                          text: $draft, axis: .vertical).lineLimit(5...).accessibilityLabel(interfaceText("写作偏好", "Writing preferences"))
                if draft != saved {
                    Button(interfaceText("保存偏好", "Save preferences")) { save(draft) }
                    Button(interfaceText("放弃更改", "Discard"), role: .destructive) { discard = true }
                        .confirmationDialog(interfaceText("放弃更改？", "Discard changes?"), isPresented: $discard, titleVisibility: .visible) {
                            Button(interfaceText("放弃更改", "Discard changes"), role: .destructive) { draft = saved }
                        }
                } else if !saved.isEmpty {
                    Label(interfaceText("已保存", "Saved"), systemImage: "checkmark").foregroundStyle(VW.Colors.Status.success)
                    Button(interfaceText("清空", "Clear"), role: .destructive) { clear = true }
                        .confirmationDialog(interfaceText("清空写作偏好？", "Clear your preferences?"), isPresented: $clear, titleVisibility: .visible) {
                            Button(interfaceText("清空偏好", "Clear preferences"), role: .destructive) { save("") }
                        } message: { Text(interfaceText("各个场景自己的要求不受影响。", "Scene instructions are not affected.")) }
                }
            }
        }
        .navigationBarBackButtonHidden(draft != saved)
        .toolbar {
            if draft != saved {
                ToolbarItem(placement: .topBarLeading) {
                    Button { leaving = true } label: {
                        Label(interfaceText("返回", "Back"), systemImage: "chevron.left").labelStyle(.iconOnly)
                    }
                }
            }
        }
        .simultaneousGesture(DragGesture(coordinateSpace: .local).onEnded { drag in
            if draft != saved, drag.startLocation.x < VW.Spacing.pageXL,
               drag.translation.width > max(44, abs(drag.translation.height)) { leaving = true }
        })
        .accessibilityAction(.escape) { if draft != saved { leaving = true } else { dismiss() } }
        .alert(interfaceText("保存写作偏好？", "Save writing preferences?"), isPresented: $leaving) {
            Button(interfaceText("保存", "Save")) { save(draft); dismiss() }
            Button(interfaceText("不保存", "Don’t save"), role: .destructive) { dismiss() }
            Button(interfaceText("继续写", "Keep writing"), role: .cancel) {}
        }
    }

    private func chips(_ range: Range<Int>) -> some View {
        ForEach(range, id: \.self) { i in
            let selected = draft == templates[i].1
            Button { draft = templates[i].1 } label: {
                Text(templates[i].0).font(.subheadline).padding(.horizontal, VW.Spacing.sm).frame(minWidth: 44, minHeight: 44)
                    .background(selected ? VW.Colors.Action.soft : VW.Colors.Surface.canvas, in: Capsule())
            }.accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func save(_ value: String) {
        saved = value.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = saved
        PromptConfig.userPrompt = saved
    }
}

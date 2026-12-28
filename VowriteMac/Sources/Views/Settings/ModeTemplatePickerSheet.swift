import VowriteKit
import SwiftUI

// MARK: - Mode Template Picker Sheet
//
// F-077: Lists the 15 builtin ModeTemplates. Picking one hands the template
// back to the caller, which opens the existing ModeEditorSheet pre-filled —
// this sheet itself never creates a Mode.

struct ModeTemplatePickerSheet: View {
    let onPick: (ModeTemplate) -> Void

    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VW.Spacing.xl) {
                    Text(interfaceText("选择一个模板，保存前可以改名和调整内容。", "Start from a preset — you can rename it and tweak anything before saving."))
                        .font(.system(size: 13))
                        .foregroundColor(VW.Colors.Text.secondary)
                        .padding(.horizontal, VW.Spacing.section)
                        .padding(.top, VW.Spacing.section)

                    LazyVGrid(columns: columns, spacing: VW.Spacing.xl) {
                        ForEach(ModeTemplate.builtins) { template in
                            Button {
                                onPick(template)
                                dismiss()
                            } label: {
                                templateRow(template)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, VW.Spacing.section)
                    .padding(.bottom, VW.Spacing.section)
                }
            }
            .settingsPageStyle()
            .navigationTitle(interfaceText("从模板新建", "From Template"))
            .frame(minWidth: 500, idealWidth: 540, minHeight: 480, idealHeight: 560)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(interfaceText("取消", "Cancel")) { dismiss() }
                }
            }
        }
    }

    private func templateRow(_ template: ModeTemplate) -> some View {
        HStack(spacing: VW.Spacing.xl) {
            ZStack {
                RoundedRectangle(cornerRadius: VW.Radius.panel)
                    .fill(VW.Colors.Action.soft)
                    .frame(width: 40, height: 40)
                Image(systemName: template.icon)
                    .foregroundColor(VW.Colors.Action.primary)
            }
            VStack(alignment: .leading, spacing: VW.Spacing.xxs) {
                Text(template.macTitle)
                    .font(.callout.weight(.medium))
                    .foregroundColor(VW.Colors.Text.primary)
                Text(template.macSummary)
                    .font(.system(size: 13))
                    .foregroundColor(VW.Colors.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(VW.Spacing.xxl)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(VW.Colors.Surface.panel)
        .cornerRadius(VW.Radius.panel)
        .overlay(
            RoundedRectangle(cornerRadius: VW.Radius.panel)
                .stroke(VW.Colors.Border.standard, lineWidth: 1)
        )
    }
}

private extension ModeTemplate {
    var translated: (String, String) {
        switch id {
        case "improve-writing": ("润色文字", "提高表达的清晰度和流畅度")
        case "fix-grammar": ("改语法", "修正语法、拼写和标点")
        case "make-professional": ("更正式", "用商务语气改写")
        case "make-casual": ("更随意", "改成轻松自然的口吻")
        case "make-confident": ("更自信", "去掉犹豫的措辞")
        case "make-friendly": ("更友好", "让语气更亲切")
        case "make-longer": ("写长一点", "补充细节和背景")
        case "make-shorter": ("写短一点", "只留核心意思")
        case "simplify": ("说简单点", "用常用词和短句")
        case "paraphrase": ("换个说法", "保留原意，换种表达")
        case "tldr": ("一句话概括", "用一句话说出重点")
        case "summarize-3-bullets": ("概括成三点", "列出三个要点")
        case "find-action-items": ("列出待办", "提取具体任务")
        case "pros-cons": ("利弊对比", "分两栏列出利弊")
        case "eli5": ("讲给外行听", "用短句解释，不用术语")
        default: (name, summary)
        }
    }

    var macTitle: String { interfaceText(translated.0, name) }
    var macSummary: String { interfaceText(translated.1, summary) }
}

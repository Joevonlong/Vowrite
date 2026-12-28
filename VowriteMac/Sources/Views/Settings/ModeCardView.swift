import VowriteKit
import SwiftUI

// MARK: - Mode Card View

struct ModeCardView: View {
    let mode: Mode
    let isActive: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    var onDelete: (() -> Void)? = nil   // nil for builtin
    var onReset: (() -> Void)? = nil    // non-nil for builtin

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                VStack(alignment: .leading, spacing: VW.Spacing.xl) {
                    HStack {
                        Image(systemName: mode.icon)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(VW.Colors.Action.primary)
                        Spacer()
                        if isActive {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(VW.Colors.Action.primary)
                                .accessibilityHidden(true)
                        }
                    }
                    Text(mode.macTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isActive ? VW.Colors.Action.primary : VW.Colors.Text.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(mode.polishEnabled ? interfaceText("识别并整理", "STT + Polish") : interfaceText("仅识别", "STT Only"))
                        .font(.system(size: 12))
                        .foregroundStyle(VW.Colors.Text.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                .padding(VW.Spacing.xxl)
                .contentShape(Rectangle())
            }
            .onTapGesture(count: 2) { onEdit() }
            .onTapGesture(count: 1) { onSelect() }
            .focusable()
            .onKeyPress(.return) {
                onSelect()
                return .handled
            }
            .onKeyPress(.space) {
                onSelect()
                return .handled
            }
            .accessibilityLabel(mode.macTitle)
            .accessibilityValue(isActive ? interfaceText("当前场景", "Active scene") : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onSelect() }
            .accessibilityAddTraits(isActive ? [.isSelected] : [])

            HStack {
                Button(action: onEdit) {
                    Label(interfaceText("编辑", "Edit"), systemImage: "pencil")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(interfaceText("编辑", "Edit ") + mode.macTitle)
                Spacer()
                Text(isActive ? interfaceText("使用中", "Active") : (mode.isBuiltin ? interfaceText("内置", "Built-in") : interfaceText("自定义", "Custom")))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isActive ? VW.Colors.Action.primary : VW.Colors.Text.secondary)
            }
            .padding(.horizontal, VW.Spacing.xxl)
            .padding(.bottom, VW.Spacing.xxl)
        }
        .background(isActive ? VW.Colors.Action.soft : VW.Colors.Surface.panel)
        .clipShape(RoundedRectangle(cornerRadius: VW.Radius.panel))
        .overlay(
            RoundedRectangle(cornerRadius: VW.Radius.panel)
                .stroke(isActive ? VW.Colors.Action.primary : VW.Colors.Border.standard, lineWidth: 1)
        )
        .contextMenu {
            Button {
                onEdit()
            } label: {
                Label(interfaceText("编辑…", "Edit…"), systemImage: "pencil")
            }

            Button {
                onDuplicate()
            } label: {
                Label(interfaceText("复制一份", "Duplicate"), systemImage: "doc.on.doc")
            }

            Divider()

            if let onReset {
                Button {
                    onReset()
                } label: {
                    Label(interfaceText("恢复默认", "Reset to Default"), systemImage: "arrow.counterclockwise")
                }
            }

            if let onDelete {
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label(interfaceText("删除", "Delete"), systemImage: "trash")
                }
            }
        }
    }
}

// MARK: - New Scene Placeholder Card

struct NewSceneCardView: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: VW.Spacing.xl) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                Text(interfaceText("新建场景", "New Scene"))
                    .font(.system(size: 14, weight: .semibold))
                Text(interfaceText("自定义写作方式。", "Create your own way to write."))
                    .font(.system(size: 12))
            }
            .foregroundStyle(VW.Colors.Text.secondary)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
            .padding(VW.Spacing.xxl)
            .contentShape(Rectangle())
            .background(VW.Colors.Surface.panel)
            .clipShape(RoundedRectangle(cornerRadius: VW.Radius.panel))
            .overlay(
                RoundedRectangle(cornerRadius: VW.Radius.panel)
                    .stroke(VW.Colors.Border.standard, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            )
        }
        .buttonStyle(.plain)
    }
}

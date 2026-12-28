import VowriteKit
import SwiftUI

// MARK: - Icon Picker

struct IconPickerView: View {
    @Binding var selected: String
    @Environment(\.dismiss) private var dismiss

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

    private let names = ["麦克风", "闪光", "邮件", "对话", "笔记", "代码", "文档", "列表", "人物", "公文包",
                         "学位帽", "画笔", "工具", "爱心", "星星", "闪电", "地球", "音乐", "相机", "书",
                         "铅笔", "扩音器", "旗帜", "标签", "书签", "报纸", "电话", "图表", "大脑", "消息"]

    var body: some View {
        VStack(spacing: VW.Spacing.xl) {
            Text(interfaceText("选择图标", "Choose Icon"))
                .font(.headline)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44)), count: 6), spacing: VW.Spacing.md) {
                ForEach(Array(Self.icons.enumerated()), id: \.element) { index, icon in
                    let isSelected = selected == icon
                    Button {
                        selected = icon
                        dismiss()
                    } label: {
                        Image(systemName: icon)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .background(isSelected
                                ? VW.Colors.Action.soft
                                : VW.Colors.Surface.secondary)
                            .cornerRadius(VW.Radius.control)
                            .overlay(
                                RoundedRectangle(cornerRadius: VW.Radius.control)
                                    .stroke(isSelected
                                        ? VW.Colors.Action.primary
                                        : VW.Colors.Border.standard, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(isSelected ? VW.Colors.Action.primary : VW.Colors.Text.primary)
                    .accessibilityLabel(interfaceText(names[index], icon.replacingOccurrences(of: ".", with: " ")))
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
        }
        .padding(VW.Spacing.xxl)
        .frame(width: 344)
        .settingsPageStyle()
    }
}

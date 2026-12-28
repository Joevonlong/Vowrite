import SwiftUI
import VowriteKit

struct KeyboardSetupGuide: View {
    var body: some View {
        let steps = [
            interfaceText("点“打开系统设置”，再点“键盘”", "Tap Open Settings, then Keyboards"),
            interfaceText("打开 Vowrite", "Turn on Vowrite"),
            interfaceText("打开“允许完全访问”，点“允许”", "Turn on Allow Full Access and confirm"),
            interfaceText("在任何输入框切到 Vowrite 键盘一次，再回来，这里会显示“已打开”", "Switch to the Vowrite keyboard once in any text field, then come back. This page will show On.")
        ]
        VStack(alignment: .leading, spacing: VW.Spacing.md) {
            ForEach(steps.indices, id: \.self) { i in Text("\(i + 1). \(steps[i])") }
        }.font(.subheadline).foregroundStyle(VW.Colors.Text.secondary)
    }
}

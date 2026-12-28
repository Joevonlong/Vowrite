import SwiftUI
import VowriteKit

/// The translation target on the left, voice or letters on the right.
struct TopBar: View {
    @ObservedObject var state: KeyboardState
    @Binding var choosesLanguage: Bool

    var body: some View {
        HStack {
            // The choice is saved in shared storage, which needs Full Access.
            if state.hasFullAccess { languageChip }
            Spacer()
            InputModeSwitch(state: state)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var languageChip: some View {
        let language = KeyboardText.name(of: state.targetLanguage)
        return Button { choosesLanguage.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "character.bubble")
                Text(tr("译成\(language)", "To \(language)")).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(VW.Colors.Action.primary)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(VW.Colors.Action.soft, in: Capsule())
        }
        .buttonStyle(KeyStyle())
        .accessibilityLabel(tr("翻译目标：\(language)", "Translate to \(language)"))
        .accessibilityHint(tr("点按更改", "Tap to change"))
    }
}

// MARK: - F-071 Mode Toggle

private struct InputModeSwitch: View {
    @ObservedObject var state: KeyboardState

    var body: some View {
        HStack(spacing: 0) {
            segment(.voice, tr("语音", "Voice")) { Image(systemName: "waveform") }
            segment(.keyboard, tr("字母键盘", "Letters")) { Text("Aa") }
        }
        .padding(2)
        .background(VW.Colors.Key.secondary, in: Capsule())
    }

    private func segment<Content: View>(
        _ mode: KeyboardState.InputMode, _ label: String, @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = state.inputMode == mode
        return Button { if !isActive { state.toggleInputMode() } } label: {
            content()
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(VW.Colors.Text.primary)
                .frame(width: 46, height: 36)
                .background(isActive ? VW.Colors.Key.fill : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(KeyStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

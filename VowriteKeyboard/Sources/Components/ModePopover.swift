import SwiftUI
import VowriteKit

struct ModePopover: View {
    @ObservedObject var state: KeyboardState
    @Binding var isPresented: Bool

    var body: some View {
        ScrollView {
        VStack(spacing: 0) {
            ForEach(state.modes) { mode in
                Button {
                    state.switchMode(to: mode)
                    isPresented = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: mode.icon)
                            .font(.body)
                            .foregroundStyle(KeyboardTheme.chipActiveText)
                        Text(mode.name)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        if mode.id == state.currentMode.id {
                            Image(systemName: "checkmark")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        }
        }
        .frame(width: 260)
        .frame(maxHeight: 240)
        .presentationCompactAdaptation(.popover)
    }
}

/// The same choice, always visible beside the microphone on an unfolded screen.
struct ModePanel: View {
    @ObservedObject var state: KeyboardState

    var body: some View {
        OptionPanel(title: tr("场景", "Scene"), close: nil) {
            ForEach(state.modes) { mode in
                OptionTile(title: mode.name, icon: mode.icon, isSelected: mode.id == state.currentMode.id) {
                    state.switchMode(to: mode)
                }
            }
        }
        .disabled(state.stage != .ready)
    }
}

/// The target of the next translation: the last three, then every language.
struct LanguagePanel: View {
    @ObservedObject var state: KeyboardState
    @Binding var isPresented: Bool
    @State private var showsAll = false

    var body: some View {
        let recent = state.recentTargets
        let others = (SupportedLanguage.familyRoots + [.zhHant]).filter { $0 != .auto && !recent.contains($0) }
        OptionPanel(title: tr("翻译成", "Translate to"), close: { isPresented = false }) {
            ForEach(showsAll ? recent + others : recent) { language in
                OptionTile(title: KeyboardText.name(of: language), isSelected: language == state.targetLanguage) {
                    state.setTarget(language)
                    isPresented = false
                }
            }
            if !showsAll {
                OptionTile(title: tr("全部语言", "All languages"), icon: "ellipsis", isSelected: false) { showsAll = true }
            }
        }
    }
}

private struct OptionPanel<Content: View>: View {
    let title: String
    let close: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(VW.Colors.Text.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let close {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.body.weight(.medium))
                            .foregroundStyle(VW.Colors.Text.primary)
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KeyStyle())
                    .accessibilityLabel(tr("关闭", "Close"))
                }
            }
            .padding(.leading, 4)
            .frame(height: 48)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) { content }
                    .padding(.vertical, 2)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
    }
}

private struct OptionTile: View {
    let title: String
    var icon: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).frame(width: 22) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if isSelected { Image(systemName: "checkmark").font(.footnote.weight(.semibold)) }
            }
            .font(.subheadline.weight(isSelected ? .medium : .regular))
            .foregroundStyle(VW.Colors.Text.primary)
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(VW.Colors.Key.fill, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                if isSelected { RoundedRectangle(cornerRadius: 14).strokeBorder(VW.Colors.Ink.fill, lineWidth: 2) }
            }
        }
        .buttonStyle(KeyStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

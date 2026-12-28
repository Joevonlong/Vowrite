import SwiftUI
import VowriteKit

@Observable final class PencilPanel {
    var presented = false
    var dragging = false
    var highlighted: UUID?
    var frames: [UUID: CGRect] = [:]
    var viewport: CGRect = .zero

    func close() {
        presented = false
        dragging = false
        highlighted = nil
    }

    @MainActor func choose(_ id: UUID, state: KeyboardState) {
        guard state.stage == .ready, let scene = ModeManager.shared.pencilScenes.first(where: { $0.id == id })
        else { return }
        state.switchMode(to: scene)
        close()
    }
}

private struct SceneFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct ModePanel: View {
    @ObservedObject var state: KeyboardState
    let wide: Bool
    @Environment(PencilPanel.self) private var panel
    @ObservedObject private var manager = ModeManager.shared

    var body: some View {
        GeometryReader { geometry in
            let count = Pencil.columns(width: geometry.size.width)
            let compact = count == 2
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Label(tr("铅笔写成", "Pencil writes"), systemImage: "pencil")
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if !wide || panel.presented {
                        Button { panel.close() } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                                .background(Color(uiColor: .keyboardHitArea)).contentShape(Rectangle())
                        }
                        .accessibilityLabel(tr("关闭", "Close"))
                    }
                }
                .frame(height: compact ? 32 : 44)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count),
                              spacing: compact ? 4 : 6) {
                        ForEach(manager.pencilScenes) { scene in
                            let title = scene.sceneTitle(chinese: KeyboardText.isChinese, keyboard: true)
                            let level = scene.sceneLevel.label(chinese: KeyboardText.isChinese)
                            tile(title, selected: scene.id == manager.pencilScene.id, raw: scene.sceneLevel == .raw,
                                 hot: panel.highlighted == scene.id) { panel.choose(scene.id, state: state) }
                                .accessibilityValue(level)
                                .background(GeometryReader { proxy in
                                    Color.clear.preference(key: SceneFrames.self, value: [scene.id: proxy.frame(in: .global)])
                                })
                        }
                        let allowed = Pencil.canCustomize(awaitingInsert: state.viewState == .awaitingInsert)
                        let reason = tr("请先插入文字", "Insert text first")
                        tile(allowed ? tr("自定义", "Customize") : reason, selected: false, more: allowed) {
                            guard state.viewState != .awaitingInsert else { return }
                            panel.close()
                            state.openContainerApp(path: "scenes")
                        }
                        .disabled(!allowed)
                        .accessibilityLabel(allowed ? tr("自定义", "Customize") : tr("自定义，先插入文字", "Customize, insert text first"))
                        .accessibilityHint(allowed ? tr("打开场景设置", "Open scene settings") : reason)
                    }
                }
                .background(GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.frame(in: .global), initial: true) { _, rect in panel.viewport = rect }
                })
                .onPreferenceChange(SceneFrames.self) { panel.frames = $0 }
                .onDisappear { panel.frames = [:] }
                Label(tr("话筒听写：改动多少", "Mic dictation: edits"), systemImage: "mic")
                    .accessibilityAddTraits(.isHeader).frame(height: 32)
                HStack(spacing: 0) {
                    ForEach(PolishLevel.allCases, id: \.self) { level in
                        let selected = manager.polishLevel == level
                        Button { state.changeLevel(level) } label: {
                            Text(level.label(chinese: KeyboardText.isChinese))
                                .font(compact ? .footnote : .subheadline)
                                .fontWeight(selected ? .semibold : .regular)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(selected ? VW.Colors.Key.fill : Color(uiColor: .keyboardHitArea), in: RoundedRectangle(cornerRadius: 12))
                                .overlay { if selected { outline } }
                                .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(2).background(VW.Colors.Key.secondary, in: RoundedRectangle(cornerRadius: 14))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(VW.Colors.Text.primary)
            .lineLimit(1).minimumScaleFactor(0.55)
            .buttonStyle(KeyStyle())
            .padding(.horizontal, compact ? 6 : 12)
            .padding(.vertical, 6)
            .overlay { if wide && panel.dragging { outline.allowsHitTesting(false) } }
            .disabled(state.stage != .ready || panel.dragging)
        }
    }

    private var outline: some View {
        RoundedRectangle(cornerRadius: 12).strokeBorder(VW.Colors.Ink.fill, lineWidth: 2)
    }

    private func tile(_ title: String, selected: Bool, raw: Bool = false, hot: Bool = false,
                      more: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 2) {
                VStack(spacing: 0) {
                    Text(title)
                    if raw { Text(PolishLevel.raw.label(chinese: KeyboardText.isChinese)).font(.caption2) }
                }
                if more { Image(systemName: "chevron.right").font(.caption2) }
            }
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(VW.Colors.Key.fill, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                if hot { RoundedRectangle(cornerRadius: 12).strokeBorder(VW.Colors.Action.primary, lineWidth: 3) }
                else if selected { outline }
            }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                            .background(Color(uiColor: .keyboardHitArea)).contentShape(Rectangle())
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

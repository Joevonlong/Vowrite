import SwiftUI
import VowriteKit

extension SupportedLanguage {
    var settingsName: String {
        if self == .auto { return interfaceText("自动识别", "Automatic") }
        let locale = Locale(identifier: interfaceText("zh-Hans", "en"))
        return locale.localizedString(forIdentifier: rawValue) ?? displayName
    }
}

extension ModeManager {
    var settingsTranslation: Mode? { modes.first { $0.isBuiltin && $0.isTranslation } }
    var settingsTarget: SupportedLanguage {
        guard let raw = settingsTranslation?.targetLanguage, let value = SupportedLanguage(rawValue: raw), value != .auto else { return .en }
        return value
    }
}

struct LanguageView: View {
    private enum Field: String, Identifiable {
        case target, source, speech, add
        var id: String { rawValue }
        var title: String {
            switch self {
            case .target: interfaceText("译成", "Translate into")
            case .source: interfaceText("翻译时我说的语言", "Language I speak when translating")
            case .speech: interfaceText("我说的语言", "Language I speak")
            case .add: interfaceText("加一种语言", "Add a language")
            }
        }
    }

    @ObservedObject private var manager = ModeManager.shared
    @Environment(\.scenePhase) private var phase
    @State private var field: Field?
    @State private var speech = LanguageConfig.globalLanguage
    @State private var shortcuts: [SupportedLanguage] = []
    @State private var undo: Undo?
    @AccessibilityFocusState private var undoFocused: Bool
    private struct Undo {
        let id = UUID()
        let message: String
        let saved: [String]?
        let target: SupportedLanguage
        let expected: SupportedLanguage
        let list: [SupportedLanguage]
    }
    private var source: SupportedLanguage { manager.settingsTranslation?.language.flatMap(SupportedLanguage.init(rawValue:)) ?? speech }

    var body: some View {
        Form {
            Section(interfaceText("翻译", "Translation")) {
                row(.target, "globe", manager.settingsTarget)
                row(.source, "waveform", source)
            }
            Section {
                row(.speech, "mic", speech)
            } header: { Text(interfaceText("说话", "Speaking")) } footer: {
                if speech != .auto {
                    Text(interfaceText("只按这一种语言听。会混着说几种语言的话，选自动识别。", "Only this language is recognised. If you mix languages, choose automatic."))
                }
            }
            Section {
                ForEach(shortcuts) { language in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(language.settingsName)
                            if language == manager.settingsTarget {
                                Text(interfaceText("现在译成这种", "In use now")).font(.caption).foregroundStyle(VW.Colors.Text.secondary)
                            }
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button { edit { list in
                            if let i = list.firstIndex(of: language), i > 0 { list.swapAt(i, i - 1) }
                        } } label: { Image(systemName: "arrow.up").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .disabled(shortcuts.first == language)
                        .accessibilityLabel(interfaceText("把\(language.settingsName)往前移", "Move \(language.settingsName) up"))
                        Button { changeTarget(language, removing: true) } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.disabled(shortcuts.count == 1)
                        .accessibilityLabel(interfaceText("从键盘去掉\(language.settingsName)", "Remove \(language.settingsName)"))
                    }.buttonStyle(.borderless)
                }
                if shortcuts.count < 5 { Button { field = .add } label: { Label(Field.add.title, systemImage: "plus") } }
            } header: { Text(interfaceText("键盘上的翻译语言", "Translation languages on the keyboard")) } footer: {
                Text(interfaceText("前三个在录音时可以直接换，其余在“全部语言”里。", "The first three can be switched while recording. The rest are under All languages."))
            }
        }
        .onAppear(perform: refresh)
        .safeAreaInset(edge: .bottom) {
            if let undo {
                HStack {
                    Text(undo.message).fixedSize(horizontal: false, vertical: true)
                    Button(interfaceText("撤销", "Undo")) { restore(undo) }
                        .frame(minWidth: 44, minHeight: 44).accessibilityFocused($undoFocused)
                }.padding(VW.Spacing.md).background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
                    .task(id: undo.id) {
                        repeat { try? await Task.sleep(for: .seconds(6)) } while undoFocused && !Task.isCancelled
                        if !Task.isCancelled { self.undo = nil }
                    }
            }
        }
        .onChange(of: phase) { _, value in if value == .active { refresh() } }
        .sheet(item: $field) { item in
            NavigationStack {
                List(SupportedLanguage.familyRoots.flatMap { [$0] + $0.regionVariants }.filter {
                    (item == .speech || item == .source || $0 != .auto) && (item != .add || !shortcuts.contains($0))
                }) { language in
                    let selected = item == .target ? manager.settingsTarget : item == .speech ? speech : item == .source ? source : nil
                    Button { choose(item, language) } label: {
                        HStack { Text(language.settingsName); Spacer(); if language == selected { Image(systemName: "checkmark") } }
                    }.accessibilityAddTraits(language == selected ? .isSelected : [])
                }.vwIOSForm().navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(interfaceText("取消", "Cancel")) { field = nil } }
            }
        }
    }

    private func row(_ item: Field, _ icon: String, _ language: SupportedLanguage) -> some View {
        Button { field = item } label: { SettingsRow(icon: icon, title: item.title, value: language.settingsName) }
    }

    private func refresh() {
        manager.reload()
        speech = LanguageConfig.globalLanguage
        shortcuts = KeyboardTranslationTargets.ordered(current: manager.settingsTarget, in: VowriteStorage.defaults)
    }

    private func edit(_ change: (inout [SupportedLanguage]) -> Void) {
        undo = nil
        manager.reload()
        KeyboardTranslationTargets.edit(current: manager.settingsTarget, in: VowriteStorage.defaults, change)
        refresh()
    }

    private func changeTarget(_ language: SupportedLanguage, removing: Bool) {
        refresh()
        let old = manager.settingsTarget
        let saved = VowriteStorage.defaults.stringArray(forKey: StorageKeys.keyboardTranslationTargets)
        var target = language
        var message: String?
        if removing {
            guard shortcuts.count > 1, shortcuts.contains(language) else { return }
            edit { $0.removeAll { $0 == language } }
            target = language == old ? (shortcuts.first ?? old) : old
            message = interfaceText("已去掉\(language.settingsName)", "\(language.settingsName) removed")
        } else if !shortcuts.contains(language) {
            let last = shortcuts.count == 5 ? shortcuts.last : nil
            edit { $0 = Array(([language] + $0).prefix(5)) }
            message = last.map { interfaceText("已加到键盘，最多 5 种，去掉了\($0.settingsName)", "Added. The limit is 5, so \($0.settingsName) was removed") }
                ?? interfaceText("\(language.settingsName)已加到键盘的翻译语言", "\(language.settingsName) added to the keyboard")
        }
        if target != old { setTarget(target) }
        undo = message.map { Undo(message: $0, saved: saved, target: old, expected: target, list: shortcuts) }
    }

    private func setTarget(_ language: SupportedLanguage) {
        manager.reload()
        guard var mode = manager.settingsTranslation else { return }
        mode.targetLanguage = language.rawValue
        manager.updateMode(mode)
        refresh()
    }

    private func restore(_ previous: Undo) {
        undo = nil
        refresh()
        guard shortcuts == previous.list else { return }
        VowriteStorage.defaults.set(previous.saved, forKey: StorageKeys.keyboardTranslationTargets)
        if manager.settingsTarget == previous.expected { setTarget(previous.target) } else { refresh() }
    }

    private func choose(_ item: Field, _ value: SupportedLanguage) {
        field = nil
        switch item {
        case .speech: LanguageConfig.globalLanguage = value
        case .add: edit { $0.append(value) }
        case .target: changeTarget(value, removing: false)
        case .source:
            manager.reload()
            guard var mode = manager.settingsTranslation else { return }
            mode.language = value.rawValue
            manager.updateMode(mode)
        }
        refresh()
    }
}

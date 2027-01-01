import SwiftUI
import UniformTypeIdentifiers
import VowriteKit

struct VocabularyPageView: View {
    @ObservedObject private var vocabulary = VocabularyManager.shared
    @ObservedObject private var replacements = ReplacementManager.shared
    @State private var learn = ReplacementManager.learningEnabled
    @State private var clear = false
    @State var rules = false
    @State private var query = ""
    @State private var editing = false
    @State private var word: String?
    @State private var rule: ReplacementRule?
    @State private var first = ""
    @State private var second = ""
    @State private var importing = false
    @State private var exporting = false
    @State private var message = ""
    @State private var error = ""

    private var addTitle: String {
        rules ? interfaceText("加一条替换", "Add a replacement") : interfaceText("加一个词", "Add a word")
    }
    private var title: String {
        if rule != nil { return interfaceText("改这条替换", "Edit replacement") }
        return word == nil ? addTitle : interfaceText("改这个词", "Edit word")
    }
    var body: some View {
        SettingsPage(title: interfaceText("词典", "Dictionary")) {
            HStack {
                Picker(interfaceText("词典", "Dictionary"), selection: $rules) {
                    Text(interfaceText("词", "Words")).tag(false)
                    Text(interfaceText("替换", "Replacements")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button(interfaceText("导入", "Import")) { importing = true }
                Button(interfaceText("导出", "Export")) { exporting = true }.disabled(vocabulary.words.isEmpty)
                Button(addTitle) { edit() }.buttonStyle(SettingsPrimaryButton())
            }.controlSize(.regular)
            TextField(interfaceText("搜词典", "Search dictionary"), text: $query).textFieldStyle(.roundedBorder)
            if !message.isEmpty { Text(message) }
            LazyVStack(alignment: .leading, spacing: VW.Spacing.xs) { entries }
                .padding(VW.Spacing.xl).background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
            if rules {
                VStack(alignment: .leading, spacing: VW.Spacing.md) {
                    Toggle(interfaceText("从修改中学习", "Learn from corrections"), isOn: $learn).toggleStyle(.switch)
                        .onChange(of: learn) { _, value in ReplacementManager.learningEnabled = value }
                    Text(interfaceText("你改过 Vowrite 输入的字，下次会自动改对。", "When you fix text Vowrite typed, it gets it right next time."))
                    Button(interfaceText("清空自动学到的", "Clear learned replacements") + " (\(replacements.learnedCount))") { clear = true }
                        .disabled(replacements.learnedCount == 0)
                        .confirmationDialog(interfaceText("只删除自动学到的替换？", "Delete only learned replacements?"), isPresented: $clear) {
                            Button(interfaceText("清空", "Clear"), role: .destructive) { replacements.clearLearned() }
                            Button(interfaceText("取消", "Cancel"), role: .cancel) {}
                        }
                }.padding(VW.Spacing.xl)
            }
        }
        .sheet(isPresented: $editing) { editor }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let imported = vocabulary.importCSV(try String(contentsOf: url, encoding: .utf8))
                    let n = imported.imported, d = imported.duplicates
                    message = interfaceText("导入了 \(n) 个词，跳过 \(d) 个重复的", "Imported \(n) \(n == 1 ? "word" : "words"), skipped \(d) \(d == 1 ? "duplicate" : "duplicates")")
                } catch { self.error = interfaceText("导入失败", "Import failed") }
            }
            .fileExporter(isPresented: $exporting, document: VocabularyCSVDocument(csv: vocabulary.exportCSV()),
                          contentType: .commaSeparatedText, defaultFilename: "vowrite-vocabulary-\(Date().ISO8601Format().prefix(10)).csv") {
                if case .failure = $0 { error = interfaceText("导出失败", "Export failed") }
            }
            .alert(error, isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
                Button(interfaceText("好", "OK"), role: .cancel) {}
            }
            .task(id: message) {
                guard !message.isEmpty else { return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { message = "" }
            }
    }

    @ViewBuilder private var entries: some View {
        let words = vocabulary.words.filter { query.isEmpty || $0.localizedStandardContains(query) }
        let matches = replacements.rules.filter { query.isEmpty || $0.trigger.localizedStandardContains(query) || $0.replacement.localizedStandardContains(query) }
        if rules ? replacements.rules.isEmpty : vocabulary.words.isEmpty {
            ContentUnavailableView {
                Label(rules ? interfaceText("还没有替换", "No replacements yet") : interfaceText("还没有词", "No words yet"),
                      systemImage: rules ? "arrow.right" : "book")
            } description: {
                Text(rules ? interfaceText("听错的词自动改对，或者用一个短词换出一整段。", "Fix words that are misheard, or expand a short phrase into a long one.") :
                        interfaceText("加上人名、公司名、专业词，识别会更准。", "Add names, companies and terms so they are recognised correctly."))
            } actions: { Button(addTitle) { edit() }.buttonStyle(SettingsPrimaryButton()).controlSize(.large) }
        } else if rules ? matches.isEmpty : words.isEmpty {
            Text(interfaceText("没有找到", "Nothing found"))
        } else if rules {
            ForEach(matches) { item in
                row(item.trigger + " → " + item.replacement + (item.source == .learned ? interfaceText("（自动学到的）", " (learned)") : "")) { edit(rule: item) }
                    .accessibilityLabel(interfaceText("\(item.trigger)，替换为 \(item.replacement)，编辑", "\(item.trigger), replaced with \(item.replacement), edit"))
            }
        } else {
            ForEach(words, id: \.self) { item in
                row(item) { edit(word: item) }
            }
        }
    }

    private func row(_ text: String, edit: @escaping () -> Void) -> some View {
        Button(action: edit) {
            HStack {
                Text(text).foregroundStyle(VW.Colors.Text.primary)
                Spacer()
                Image(systemName: "pencil").foregroundStyle(VW.Colors.Text.secondary).accessibilityHidden(true)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint(interfaceText("编辑", "Edit"))
    }

    private func edit(word: String? = nil, rule: ReplacementRule? = nil) {
        self.word = word
        self.rule = rule
        first = word ?? rule?.trigger ?? ""
        second = rule?.replacement ?? ""
        editing = true
    }

    static func split(_ input: String) -> [String] { DictionaryInput.split(input) }
    private var trigger: String { first.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
    private var replacement: String { second.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
    private var valid: Bool {
        if rules {
            return !trigger.isEmpty && !replacement.isEmpty && !replacements.rules.contains {
                $0.id != rule?.id && $0.trigger.lowercased() == trigger.lowercased()
            }
        }
        let items = Self.split(first)
        guard let value = items.first else { return false }
        return word == nil || (items.count == 1 && (word == value || !vocabulary.words.contains(value)))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xl) {
            Text(title).font(.title2)
            TextField(rules ? interfaceText("听到", "When it hears") : interfaceText("词", "Word"), text: $first, axis: .vertical)
            if rules { TextField(interfaceText("写成", "Write"), text: $second, axis: .vertical) }
            else if word == nil { Text(interfaceText("用逗号隔开，可以一次加几个。", "Separate several with commas.")) }
            HStack {
                if let word {
                    Button(interfaceText("删除这个词", "Delete this word"), role: .destructive) { vocabulary.remove(word); finish(true) }
                } else if let rule {
                    Button(interfaceText("删除这条替换", "Delete this replacement"), role: .destructive) { replacements.remove(rule); finish(true) }
                }
                Spacer()
                Button(interfaceText("取消", "Cancel")) { editing = false }
                Button(interfaceText("保存", "Save"), action: save).keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.lineLimit(1...6).textFieldStyle(.roundedBorder).padding(VW.Spacing.section).frame(width: 460).interactiveDismissDisabled()
    }

    private func save() {
        guard valid else { return }
        if var rule {
            rule.trigger = trigger
            rule.replacement = replacement
            replacements.update(rule)
        } else if rules { replacements.add(trigger: trigger, replacement: replacement) }
        else if let word, let index = vocabulary.words.firstIndex(of: word), let value = Self.split(first).first {
            vocabulary.words[index] = value
        } else {
            let items = Self.split(first), before = vocabulary.words.count
            vocabulary.addBulk(items.joined(separator: ","))
            let added = vocabulary.words.count - before, skipped = items.count - added
            if skipped > 0 {
                editing = false
                message = items.count == 1 ? interfaceText("已经有这个词了", "Already in your dictionary") :
                    interfaceText("新增 \(added) 个词，跳过 \(skipped) 个重复的", "Added \(added), skipped \(skipped) \(skipped == 1 ? "duplicate" : "duplicates")")
                return
            }
        }
        finish(false)
    }

    private func finish(_ removed: Bool) {
        editing = false
        message = removed ? interfaceText("已删除", "Deleted") : interfaceText("已保存", "Saved")
    }
}

/// A SwiftUI FileDocument wrapping vocabulary CSV text.
/// Shared type: also used by VowriteIOS (PersonalizationView imports VowriteKit which provides
/// VocabularyManager, but FileDocument itself is SwiftUI — both platform apps import this type
/// independently since FileDocument is a protocol, not a class).
struct VocabularyCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    static var writableContentTypes: [UTType] { [.commaSeparatedText] }

    var csv: String

    init(csv: String) {
        self.csv = csv
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.csv = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(csv.utf8)
        return FileWrapper(regularFileWithContents: data)
    }
}
import SwiftUI
import UniformTypeIdentifiers
import VowriteKit

struct DictionaryView: View {
    @ObservedObject private var vocabulary = VocabularyManager.shared
    @ObservedObject private var replacements = ReplacementManager.shared
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.horizontalSizeClass) private var horizontal
    @State private var wide = false
    private var split: Bool { wide && horizontal == .regular }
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
    private var manual: [ReplacementRule] { replacements.rules.filter { $0.source == .manual } }

    var body: some View {
        NavigationStack {
            Group {
                if split {
                    VStack {
                        search.padding(.horizontal, VW.Spacing.xxxl)
                        HStack(spacing: VW.Spacing.xxxl) {
                            column(false)
                            column(true)
                        }
                    }
                } else {
                    List {
                        Section { segments.listRowInsets(EdgeInsets()).listRowBackground(VW.Colors.Surface.secondary) }
                        search
                        Section { entries(rules) }.listRowBackground(VW.Colors.Surface.panel)
                    }
                }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width >= 840 } action: { wide = $0 }
            .listSectionSpacing(VW.Spacing.xxl)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden).background(VW.Colors.Surface.canvas)
            .navigationTitle(interfaceText("词典", "Dictionary"))
            .toolbar {
                Menu {
                    Button(interfaceText("导入 CSV", "Import CSV"), systemImage: "square.and.arrow.down") { importing = true }
                    Button(interfaceText("导出 CSV", "Export CSV"), systemImage: "square.and.arrow.up") { exporting = true }
                        .disabled(vocabulary.words.isEmpty)
                } label: { Label(interfaceText("导入和导出", "Import and export"), systemImage: "ellipsis") }
                Button(split ? interfaceText("加一个词", "Add a word") : addTitle, systemImage: "plus") {
                    edit(asRule: split ? false : rules)
                }
            }
            .sheet(isPresented: $editing) { [title, valid] in editor(title: title, valid: valid) }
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
            .fileExporter(isPresented: $exporting, document: VocabularyCSVDocumentIOS(csv: vocabulary.exportCSV()),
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
        }.tint(VW.Colors.Action.primary)
    }

    private var segments: some View {
        (size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())) {
            ForEach([false, true], id: \.self) { value in
                Button { rules = value } label: {
                    Text(value ? interfaceText("替换", "Replacements") : interfaceText("词", "Words"))
                        .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(rules == value ? VW.Colors.Action.primary : VW.Colors.Text.secondary)
                        .background(rules == value ? VW.Colors.Surface.panel : VW.Colors.Surface.secondary,
                                    in: RoundedRectangle(cornerRadius: VW.Radius.control))
                }.buttonStyle(.borderless).accessibilityAddTraits(rules == value ? .isSelected : [])
            }
        }.padding(VW.Spacing.xs)
    }

    @ViewBuilder private var search: some View {
        if !vocabulary.words.isEmpty || !manual.isEmpty || !query.isEmpty {
            let field = HistorySearch(text: $query, hint: interfaceText("搜词典", "Search dictionary"))
            if split {
                field.padding(.horizontal, VW.Spacing.xxl).padding(.vertical, VW.Spacing.md)
                    .background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.overlay))
            } else {
                Section { field }.listRowBackground(VW.Colors.Surface.panel)
            }
        }
        if !message.isEmpty { Text(message).foregroundStyle(VW.Colors.Text.secondary) }
    }

    private func column(_ rules: Bool) -> some View {
        List {
            Section { entries(rules) } header: {
                HStack {
                    Text(rules ? interfaceText("替换", "Replacements") : interfaceText("词", "Words"))
                    Spacer()
                    if rules {
                        Button(interfaceText("加一条", "Add")) { edit(asRule: true) }.frame(minHeight: 44)
                    }
                }.frame(minHeight: 44).textCase(nil)
            }.listRowBackground(VW.Colors.Surface.panel)
        }
    }

    @ViewBuilder private func entries(_ rules: Bool) -> some View {
        let words = vocabulary.words.filter { query.isEmpty || $0.localizedStandardContains(query) }
        let matches = manual.filter { query.isEmpty || $0.trigger.localizedStandardContains(query) || $0.replacement.localizedStandardContains(query) }
        if rules ? manual.isEmpty : vocabulary.words.isEmpty {
            ContentUnavailableView {
                Label(rules ? interfaceText("还没有替换", "No replacements yet") : interfaceText("还没有词", "No words yet"),
                      systemImage: rules ? "arrow.right" : "book")
            } description: {
                Text(rules ? interfaceText("听错的词自动改对，或者用一个短词换出一整段。", "Fix words that are misheard, or expand a short phrase into a long one.") :
                        interfaceText("加上人名、公司名、专业词，识别会更准。", "Add names, companies and terms so they are recognised correctly."))
            } actions: {
                Button(rules ? interfaceText("加一条替换", "Add a replacement") : interfaceText("加一个词", "Add a word")) {
                    edit(asRule: rules)
                }.buttonStyle(.borderedProminent).tint(VW.Colors.Ink.fill).controlSize(.large)
            }
        } else if rules ? matches.isEmpty : words.isEmpty {
            Text(interfaceText("没有找到", "Nothing found"))
        } else if rules {
            ForEach(matches) { item in
                row(item.trigger + " → " + item.replacement) { edit(rule: item) }
                    .accessibilityLabel(interfaceText("\(item.trigger)，替换为 \(item.replacement)，编辑", "\(item.trigger), replaced with \(item.replacement), edit"))
                    .swipeActions { Button(interfaceText("删除", "Delete"), role: .destructive) { replacements.remove(item) } }
            }
        } else {
            ForEach(words, id: \.self) { item in
                row(item) { edit(word: item) }
                    .swipeActions { Button(interfaceText("删除", "Delete"), role: .destructive) { vocabulary.remove(item) } }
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

    private func edit(word: String? = nil, rule: ReplacementRule? = nil, asRule: Bool = false) {
        rules = rule != nil || asRule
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

    private func editor(title: String, valid: Bool) -> some View {
        NavigationStack {
            Form {
                Section {
                    if rules {
                        Text(interfaceText("听到", "When it hears")).font(.headline)
                        wrappingField(interfaceText("例如：伏莱特", "For example: vow right"), $first)
                            .accessibilityLabel(interfaceText("听到", "When it hears"))
                        Text(interfaceText("写成", "Write")).font(.headline)
                        wrappingField(interfaceText("例如：Vowrite", "For example: Vowrite"), $second)
                            .accessibilityLabel(interfaceText("写成", "Write"))
                    } else {
                        wrappingField(interfaceText("人名、公司名、专业词", "Name, company or term"), $first)
                            .accessibilityLabel(interfaceText("词", "Word"))
                    }
                } footer: {
                    if !rules && word == nil { Text(interfaceText("用逗号隔开，可以一次加几个。", "Separate several with commas.")) }
                }
                if let word {
                    Button(interfaceText("删除这个词", "Delete this word"), role: .destructive) { vocabulary.remove(word); finish(true) }
                } else if let rule {
                    Button(interfaceText("删除这条替换", "Delete this replacement"), role: .destructive) { replacements.remove(rule); finish(true) }
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(interfaceText("取消", "Cancel")) { editing = false } }
                ToolbarItem(placement: .confirmationAction) { Button(interfaceText("保存", "Save"), action: save).disabled(!valid) }
            }
        }.presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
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

import SwiftUI
import SwiftData
import VowriteKit
struct HistoryView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var size
    @Binding private var target: HistoryTarget?
    @State private var filter = HistoryFilter()
    @State private var loaded: HistoryFilter?
    @State private var groups = [[HistoryEntry]]()
    @State private var visible = Set<UUID>()
    @State private var expanded = Set<Int>()
    @State private var current: UUID?
    @State private var automatic = true
    @State private var split = false
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var pending = Set<UUID>()
    @State private var failure: String?
    @State private var copied: UUID?
    @State private var deleted = [String: Int]()
    init(target: Binding<HistoryTarget?> = .constant(nil)) { _target = target }
    var body: some View {
        AdaptiveColumns(selection: $current, first: groups.first?.first?.id, layoutChanged: layoutChanged) { wide in
            List {
                if app.historyUnavailable {
                    Label(interfaceText("历史暂时存不了，新说的话不会留下记录。重新打开 App 试试。",
                                        "History can’t be saved right now. New dictations won’t be kept. Reopen the app."),
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(VW.Colors.Status.warning)
                }
                if !visible.isEmpty || filter.day != nil || !filter.query.isEmpty || selecting || loaded?.query.isEmpty == false {
                    HistorySearch(text: $filter.query, hint: interfaceText("搜原文和整理后的文字", "Search original and polished text"))
                        .listRowBackground(VW.Colors.Surface.panel)
                    if let day = filter.day {
                        Button { filter.day = nil } label: {
                            Label(interfaceText("只看 ", "Only ") + dateLabel(day), systemImage: "xmark.circle")
                                .frame(minHeight: 44)
                        }.accessibilityLabel(interfaceText("不再只看这天", "Show all days"))
                            .listRowBackground(VW.Colors.Surface.panel)
                    }
                }
                if groups.isEmpty && loaded == filter { Section { empty } }
                let firstOld = groups.first { ($0.first?.day ?? Int.max) < (app.stats.startDay ?? Int.max) }?.first?.day
                ForEach(groups, id: \.first?.day) { rows in
                    if let first = rows.first {
                        Section {
                            let shown = displayed(rows)
                            ForEach(shown) { row in
                                entry(row).listRowBackground(wide && row.id == current ? VW.Colors.Action.soft : VW.Colors.Surface.panel)
                            }
                            let more = rows.count - shown.count
                            if more > 0 {
                                Button(interfaceText("再显示这天的 \(more) 条", "Show \(more) more from this day")) {
                                    expanded.insert(first.day)
                                    visible.formUnion(rows.map(\.id))
                                }.frame(maxWidth: .infinity, minHeight: 44).disabled(loaded != filter)
                                    .listRowBackground(VW.Colors.Surface.panel)
                            }
                        } header: { heading(first, rows.count, first.day == firstOld) }.textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top) { failureNotice }
            .scrollContentBackground(.hidden).background(VW.Colors.Surface.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(interfaceText("历史", "History"))
            .toolbar {
                if selecting || !visible.isEmpty {
                    Button(selecting ? interfaceText("完成", "Done") : interfaceText("选择", "Select")) {
                        selected.removeAll()
                        selecting.toggle()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { if selecting { selectionBar } }
            .historyConfirmation(pending: $pending, multiple: selecting) { ids in
                if !selecting || ids == selected { delete(ids) }
            }
        } detail: { id in
            if let row = groups.lazy.flatMap({ $0 }).first(where: { $0.id == id }) {
                ResultView(rawTranscript: row.raw, polishedText: row.text, duration: row.duration,
                           createdAt: row.date, translation: row.translation, recordID: id) { delete([id]) }
                    .safeAreaInset(edge: .top) { if !split { failureNotice } }
                    .disabled(loaded != filter || selecting)
            }
        }
        .tint(VW.Colors.Action.primary)
        .onChange(of: target, initial: true) { _, value in
            guard let value else { return }
            current = nil
            automatic = true
            selecting = false
            selected = []
            pending = []
            expanded = []
            filter = HistoryFilter(revision: filter.revision + 1)
            if case .day(let day) = value { filter.day = day }
            if case .search(let text) = value { filter.query = text }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in filter.revision += 1 }
        .task(id: filter) {
            let request = filter
            do {
                let result = try await request.load(context.container)
                guard !Task.isCancelled, request == filter else { return }
                failure = nil
                let newQuery = groups.isEmpty || loaded?.query != request.query || loaded?.day != request.day || target != nil
                groups = result
                if case .entry(let id) = target { current = id; automatic = false }
                if let current, let rows = result.first(where: { $0.contains(where: { $0.id == current }) }),
                   let day = rows.first?.day, !displayed(rows).contains(where: { $0.id == current }) {
                    expanded.insert(day)
                }
                visible = Set(result.lazy.flatMap { displayed($0) }.map(\.id))
                selected.formIntersection(visible)
                deleted = UserDefaults.standard.dictionary(forKey: HistoryFilter.deletionKey) as? [String: Int] ?? [:]
                loaded = request
                if current.map(visible.contains) == false || (current == nil && newQuery) {
                    current = split ? result.first?.first?.id : nil
                    automatic = true
                }
                target = nil
            } catch {
                if !Task.isCancelled && request == filter {
                    failure = interfaceText("历史没读出来，重新打开 App 试试。", "Couldn’t load history. Try reopening the app.")
                }
            }
        }
    }
    private func layoutChanged(_ wide: Bool) {
        split = wide
        if wide && current == nil { automatic = true }
        if !wide && (automatic || selecting) { current = nil }
    }

    @ViewBuilder private var failureNotice: some View {
        if let failure {
            Label(failure, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(VW.Colors.Status.error).padding(VW.Spacing.md)
                .frame(maxWidth: .infinity).background(VW.Colors.Surface.canvas)
        }
    }
    private func displayed(_ rows: [HistoryEntry]) -> ArraySlice<HistoryEntry> {
        rows.prefix(filter.query.isEmpty && !expanded.contains(rows.first?.day ?? 0) ? 3 : rows.count)
    }
    private func delete(_ ids: Set<UUID>) {
        let allowed = split ? visible : current.map { Set([$0]) } ?? visible
        guard loaded == filter, (try? HistoryFilter.remove(ids, visible: allowed, container: context.container,
                                         start: app.stats.startDay)) == true else {
            failure = interfaceText("没删掉。现在存不了，重新打开 App 再试。", "Couldn’t delete. Changes can’t be saved right now. Reopen the app and try again.")
            return
        }
        failure = nil
        if let current, ids.contains(current) {
            let rows = groups.joined()
            let next = rows.drop(while: { $0.id != current }).first { !ids.contains($0.id) }
            self.current = split ? (next ?? groups.reversed().lazy.flatMap { $0.reversed() }
                .first { !ids.contains($0.id) })?.id : nil
            automatic = true
        }
        selected = []
        selecting = false
        filter.revision += 1
    }
    private func dateLabel(_ day: Int) -> String {
        let parts = DateComponents(year: day / 10000, month: day / 100 % 100, day: day % 100)
        return Calendar(identifier: .gregorian).date(from: parts)?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: historyLocale)) ?? String(day)
    }
    private var empty: some View {
        let gone = filter.day.map { deleted[String($0)] != nil } == true && filter.query.isEmpty
        let fresh = filter.day == nil && filter.query.isEmpty
        return ContentUnavailableView {
            if fresh { Label(interfaceText("还没有记录", "No history yet"), systemImage: "clock") }
            else { Text(gone ? interfaceText("这天的记录已删除", "This day’s history was deleted") : interfaceText("没有找到", "Nothing found")) }
        } description: {
            if fresh { Text(interfaceText("说过的话会存在这台设备上，可以回来复制。", "What you say is kept on this device, ready to copy.")) }
        } actions: {
            if !filter.query.isEmpty { Button(interfaceText("清掉搜索", "Clear search")) { filter.query = "" } }
            else if !fresh { Button(interfaceText("看全部日期", "Show all days")) { filter.day = nil } }
        }.listRowBackground(VW.Colors.Surface.canvas)
    }
    private func heading(_ row: HistoryEntry, _ count: Int, _ firstOld: Bool) -> some View {
        let day = row.day, totals = app.stats.day(day), start = app.stats.startDay ?? Int.max
        let gone = deleted[String(day), default: 0]
        var summary = interfaceText("\(count) 条", count == 1 ? "1 entry" : "\(count) entries")
        if !filter.query.isEmpty { summary = interfaceText("找到 \(count) 条", "\(count) found") }
        else if day > start && totals.dictations > 0 {
            let n = totals.dictations, w = totals.words.formatted()
            summary = interfaceText("\(n) 次，\(w) 字", "\(n) \(n == 1 ? "dictation" : "dictations"), \(w) \(totals.words == 1 ? "word" : "words")")
            if gone > 0 { summary += interfaceText("，已删 \(gone) 条", ", \(gone) deleted") }
        }
        return VStack(alignment: .leading, spacing: VW.Spacing.md) {
            if filter.query.isEmpty, firstOld, app.stats.startDay != nil {
                Text(interfaceText("下面是升级前的记录，不计入统计。", "From before the update. Not included in your statistics."))
                    .font(.footnote.weight(.regular)).padding(.bottom, VW.Spacing.sm)
            }
            (size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())) {
                Text(Calendar.current.isDateInToday(row.date) ? interfaceText("今天", "Today")
                    : Calendar.current.isDateInYesterday(row.date) ? interfaceText("昨天", "Yesterday") : row.dayTitle).fontWeight(.semibold)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                if !size.isAccessibilitySize { Spacer() }
                Text(summary)
            }
        }.foregroundStyle(VW.Colors.Text.secondary)
    }
    private func entry(_ row: HistoryEntry) -> some View {
        HStack(spacing: VW.Spacing.md) {
            Button {
                if !selecting { current = row.id; automatic = false }
                else if !selected.insert(row.id).inserted { selected.remove(row.id) }
            } label: {
                HStack {
                    if selecting { Image(systemName: selected.contains(row.id) ? "checkmark.square.fill" : "square") }
                    HistoryRow(row: row).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.accessibilityAddTraits((selecting ? selected.contains(row.id) : split && current == row.id) ? .isSelected : [])
            if !selecting {
                Button {
                    UIPasteboard.general.string = row.text
                    copied = row.id
                } label: { Image(systemName: copied == row.id ? "checkmark" : "doc.on.doc").frame(width: 44, height: 44) }
                .accessibilityLabel(copied == row.id ? interfaceText("已复制", "Copied") : interfaceText("复制", "Copy"))
                .task(id: copied == row.id) {
                    if copied == row.id { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { copied = nil } }
                }
            }
        }.buttonStyle(.borderless).disabled(loaded != filter)
        .swipeActions {
            if !selecting { Button(interfaceText("删除", "Delete"), role: .destructive) { pending = [row.id] } }
        }
    }
    private var selectionBar: some View {
        let all = visible == selected && !visible.isEmpty
        return (size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: VW.Spacing.xs)) : AnyLayout(HStackLayout())) {
            Button(all ? interfaceText("全不选", "Deselect all") : interfaceText("全选", "Select all")) {
                selected = all ? [] : visible
            }.frame(minHeight: 44)
            if !size.isAccessibilitySize { Spacer() }
            Text(interfaceText("选了 \(selected.count) 条", "\(selected.count) selected"))
            if !size.isAccessibilitySize { Spacer() }
            Button(interfaceText("删除", "Delete"), role: .destructive) { pending = selected }
                .frame(minHeight: 44).disabled(selected.isEmpty)
        }.padding(.horizontal, VW.Spacing.xxl).background(VW.Colors.Surface.panel).disabled(loaded != filter)
    }
}
struct HistoryRow: View {
    let row: HistoryEntry
    @Environment(\.dynamicTypeSize) private var size
    init(record: DictationRecord) { row = HistoryEntry(record) }
    init(row: HistoryEntry) { self.row = row }
    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.sm) {
            Text(row.text).lineLimit(size.isAccessibilitySize ? nil : 2).foregroundStyle(VW.Colors.Text.primary)
            Text(historyMetadata(row.date, row.duration, row.translation, full: false))
                .font(.footnote).foregroundStyle(VW.Colors.Text.secondary)
        }
    }
}
struct HistorySearch: View {
    @FocusState private var focused: Bool
    @Binding var text: String
    let hint: String
    var body: some View {
        HStack(spacing: VW.Spacing.md) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            wrappingField(hint, Binding(get: { text }, set: { text = $0.filter { !$0.isNewline } }), axis: .horizontal)
                .focused($focused).onSubmit { focused = false }.accessibilityLabel(hint).autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                    .accessibilityLabel(interfaceText("清掉搜索", "Clear search")).buttonStyle(.borderless)
            }
        }.foregroundStyle(VW.Colors.Text.secondary).frame(minHeight: 44)
    }
}

func wrappingField(_ hint: String, _ text: Binding<String>, axis: Axis = .vertical) -> some View {
    ZStack(alignment: .leading) {
        if text.wrappedValue.isEmpty {
            Text(hint).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(VW.Colors.Text.secondary).allowsHitTesting(false).accessibilityHidden(true)
        }
        TextField("", text: text, axis: axis).frame(minHeight: 44)
    }
}

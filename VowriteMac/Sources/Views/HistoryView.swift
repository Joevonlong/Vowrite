import SwiftUI
import SwiftData
import VowriteKit

private typealias S = VW.Spacing
private typealias C = VW.Colors

struct HistoryPageView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var navigation = MainWindowNavigation.shared
    @State private var filter = HistoryFilter()
    @State private var loaded: HistoryFilter?
    @State private var groups = [[HistoryEntry]]()
    @State private var expanded = Set<Int>()
    @State private var selected = Set<UUID>()
    @State private var selecting = false
    @State private var focus: UUID?
    @State private var scrollID: UUID?
    private var sameSearch: Bool { loaded?.day == filter.day && loaded?.query == filter.query }
    @State private var pending = Set<UUID>()
    @State private var failure: String?
    @State private var deleted = [String: Int]()

    private func shown(_ rows: [HistoryEntry]) -> ArraySlice<HistoryEntry> {
        rows.prefix(filter.query.isEmpty && !expanded.contains(rows.first?.day ?? 0) ? 3 : rows.count)
    }

    private var visible: Set<UUID> { Set(groups.flatMap { shown($0).map(\.id) }) }
    private var detail: HistoryEntry? {
        groups.lazy.flatMap { shown($0) }.first { $0.id == focus } ?? groups.first?.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: S.xxl) {
            HStack {
                Text(interfaceText("历史", "History")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if selecting {
                    Text(interfaceText("选了 \(selected.count) 条", "\(selected.count) selected"))
                    let all = selected == visible
                    Button(all ? interfaceText("全不选", "Deselect all") : interfaceText("全选", "Select all")) {
                        selected = all ? [] : visible
                    }
                    Button(interfaceText("删除", "Delete"), role: .destructive) { pending = selected }.disabled(selected.isEmpty)
                }
                if selecting || !groups.isEmpty {
                    Button(selecting ? interfaceText("完成", "Done") : interfaceText("选择", "Select")) {
                        selected = []
                        selecting.toggle()
                    }
                }
            }.disabled(!sameSearch)
            if app.historyUnavailable {
                Text(interfaceText("历史暂时存不了，新说的话不会留下记录。重新打开 App 试试。",
                                   "History can’t be saved right now. New dictations won’t be kept. Reopen the app."))
                    .foregroundStyle(C.Status.warning)
            }
            if let failure { Text(failure).foregroundStyle(C.Status.error) }
            GeometryReader { proxy in
                HStack(alignment: .top, spacing: S.xxl) {
                    VStack(alignment: .leading, spacing: S.xl) {
                        HStack {
                            Image(systemName: "magnifyingglass").accessibilityHidden(true)
                            TextField(interfaceText("搜原文和整理后的文字", "Search original and polished text"), text: $filter.query)
                                .textFieldStyle(.plain)
                            if !filter.query.isEmpty {
                                Button(interfaceText("清掉搜索", "Clear search"), systemImage: "xmark.circle") { filter.query = "" }
                                    .labelStyle(.iconOnly)
                            }
                        }.padding(S.md).shellPanel()
                        if let day = filter.day {
                            Button(interfaceText("只看 ", "Only ") + DayGrid.startLabel(day) + " ×") { filter.day = nil }
                                .accessibilityLabel(interfaceText("看全部日期", "Show all days"))
                        }
                        if sameSearch {
                            if groups.isEmpty { empty }
                            else { entries }
                        } else if failure == nil { ProgressView() }
                    }.frame(width: selecting ? proxy.size.width : proxy.size.width * 0.41)
                    if !selecting {
                        Divider()
                        if sameSearch, let detail { details(detail).id(detail.id) }
                    }
                }
            }
        }.padding(S.section)
        .onChange(of: navigation.target, initial: true) { _, target in
            guard let target else { return }
            loaded = nil
            filter = HistoryFilter(revision: filter.revision + 1)
            selecting = false
            selected = []
            expanded = []
            focus = nil
            switch target {
            case .entry(let id): focus = id
            case .day(let day): filter.day = day
            case .search(let query): filter.query = query
            case .all: break
            }
            navigation.target = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in
            filter.revision += 1
        }
        .task(id: filter) {
            let request = filter
            if !sameSearch { pending = []; scrollID = nil }
            failure = nil
            do {
                let rows = try await request.load(app.modelContainer)
                guard !Task.isCancelled, request == filter else { return }
                if !pending.isEmpty, !selecting { focus = pending.first }
                groups = rows
                if let row = rows.joined().first(where: { $0.id == focus }) { expanded.insert(row.day) }
                else { focus = nil }
                selected.formIntersection(visible)
                deleted = UserDefaults.standard.dictionary(forKey: HistoryFilter.deletionKey) as? [String: Int] ?? [:]
                loaded = request
            } catch {
                if !Task.isCancelled { failure = interfaceText("历史没读出来，重新打开 App 试试。", "Couldn’t load history. Try reopening the app.") }
            }
        }
        .alert(interfaceText("删除 \(pending.count) 条记录？", pending.count == 1 ? "Delete this entry?" : "Delete \(pending.count) entries?"),
               isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }), presenting: pending) { ids in
            Button(interfaceText("取消", "Cancel"), role: .cancel) {}
            Button(interfaceText("删除", "Delete"), role: .destructive) { delete(ids) }
        } message: { _ in Text(interfaceText("删除后无法恢复，统计不会改变。", "This can’t be undone. Statistics stay the same.")) }
    }

    private func delete(_ ids: Set<UUID>) {
        guard sameSearch, ids == (selecting ? selected : Set([detail?.id].compactMap { $0 })),
              (try? HistoryFilter.remove(ids, visible: visible, container: app.modelContainer, start: app.stats.startDay)) == true else {
            failure = interfaceText("没删掉，再试一次。", "Couldn’t delete. Try again.")
            return
        }
        for id in ids { UserDefaults.standard.removeObject(forKey: "cancelled.\(id)") }
        selected = []
        selecting = false
        filter.revision += 1
    }

    private var empty: some View {
        let gone = filter.day.map { deleted[String($0)] != nil } == true && filter.query.isEmpty
        return VStack {
            if filter.query.isEmpty && filter.day == nil {
                Text(interfaceText("还没有记录", "No history yet")).font(.headline)
                Text(interfaceText("说过的话会存在这台设备上，可以回来复制。", "What you say is kept on this device, ready to copy."))
                Button(interfaceText("回首页", "Home")) { navigation.selectedItem = .overview }
            } else {
                Text(gone ? interfaceText("这天的记录已删除", "This day’s history was deleted") : interfaceText("没有找到", "Nothing found"))
            }
        }
    }

    private var entries: some View {
        ScrollViewReader { reader in
            let firstOld = groups.first { ($0.first?.day ?? Int.max) < (app.stats.startDay ?? Int.max) }?.first?.day
            ScrollView {
                LazyVStack(alignment: .leading, spacing: S.xs) {
                    ForEach(groups, id: \.first?.day) { rows in
                        if let row = rows.first {
                            heading(row, rows.count, firstOld: row.day == firstOld)
                            let list = shown(rows)
                            ForEach(list) { item in
                                let active = selecting ? selected.contains(item.id) : (focus ?? groups.first?.first?.id) == item.id
                                EntryLine(row: item, checked: selecting ? active : nil) {
                                    if !selecting { focus = item.id }
                                    else if !selected.insert(item.id).inserted { selected.remove(item.id) }
                                }.shellPanel(active).id(item.id)
                            }
                            if rows.count > list.count {
                                let more = rows.count - list.count
                                Button(interfaceText("再显示这天的 \(more) 条", "Show \(more) more from this day")) {
                                    expanded.insert(row.day)
                                }.buttonStyle(.link).frame(maxWidth: .infinity).padding(S.md)
                            }
                        }
                    }
                }.scrollTargetLayout()
            }.scrollPosition(id: $scrollID).onAppear { if let focus { reader.scrollTo(focus, anchor: .center) } }
        }
    }

    private func heading(_ row: HistoryEntry, _ count: Int, firstOld: Bool) -> some View {
        let day = row.day, totals = app.stats.day(day), start = app.stats.startDay ?? Int.max
        let gone = deleted[String(day), default: 0]
        var summary = interfaceText("\(count) 条", count == 1 ? "1 entry" : "\(count) entries")
        if !filter.query.isEmpty { summary = interfaceText("找到 \(count) 条", "\(count) found") }
        else if day > start && totals.dictations > 0 {
            let n = totals.dictations, w = totals.words.formatted()
            summary = interfaceText("\(n) 次，\(w) 字", "\(n) dictations, \(w) words")
            if gone > 0 { summary += interfaceText("，已删 \(gone) 条", ", \(gone) deleted") }
        }
        return VStack(alignment: .leading) {
            if filter.query.isEmpty, firstOld, app.stats.startDay != nil {
                Text(interfaceText("下面是升级前的记录，不计入统计。", "From before the update. Not included in your statistics."))
                    .font(.footnote.weight(.regular)).padding(.bottom, S.sm)
            }
            HStack {
                Text(Calendar.current.isDateInToday(row.date) ? interfaceText("今天", "Today") : row.dayTitle).bold()
                Spacer()
                Text(summary)
            }
        }.font(.callout).foregroundStyle(C.Text.secondary).padding(.top, S.xl)
    }

    private func details(_ row: HistoryEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: S.xxl) {
                Text(DayGrid.startLabel(row.day) + " " + row.metadata).foregroundStyle(C.Text.secondary)
                Text(row.text).font(.title3).textSelection(.enabled).padding(S.xxl).shellPanel()
                HStack {
                    CopyAction(value: row.text, title: interfaceText("复制", "Copy")).buttonStyle(.borderedProminent)
                    ShareLink(item: row.text) { Label(interfaceText("分享", "Share"), systemImage: "square.and.arrow.up") }
                }
                HStack {
                    Text(interfaceText("说的原话", "What you said")).bold()
                    Spacer()
                    CopyAction(value: row.raw, title: interfaceText("复制原话", "Copy original")).buttonStyle(.link)
                }
                Text(row.raw).textSelection(.enabled).foregroundStyle(C.Text.secondary).padding(S.xxl).shellPanel()
                Button(interfaceText("删除这条", "Delete this entry"), role: .destructive) { pending = [row.id] }
                    .buttonStyle(.plain).foregroundStyle(C.Status.error).padding(S.xl).shellPanel()
            }
        }
    }
}

extension View {
    func shellPanel(_ active: Bool = false) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? C.Action.soft : C.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
    }
}

private extension HistoryEntry {
    var metadata: String {
        var value = date.formatted(date: .omitted, time: .shortened) + " · " + DayGrid.duration(duration)
        if translation { value += interfaceText(" · 翻译", " · Translation") }
        if UserDefaults.standard.bool(forKey: "cancelled.\(id)") { value += interfaceText(" · 已取消", " · Cancelled") }
        return value
    }
}

struct EntryLine: View {
    let row: HistoryEntry
    var checked: Bool?
    let open: () -> Void
    var body: some View {
        HStack {
            Button(action: open) {
                HStack {
                    if let checked { Image(systemName: checked ? "checkmark.square.fill" : "square").accessibilityHidden(true) }
                    VStack(alignment: .leading, spacing: S.xs) {
                        Text(row.text).lineLimit(2)
                        Text(row.metadata).font(.callout).foregroundStyle(C.Text.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.accessibilityAddTraits(checked == true ? .isSelected : [])
            if checked == nil {
                CopyAction(value: row.text, title: interfaceText("复制", "Copy")).labelStyle(.iconOnly)
            }
        }.buttonStyle(.plain).padding(S.xl)
    }
}

private struct CopyAction: View {
    let value, title: String
    @State private var copied = false
    var body: some View {
        Button(copied ? interfaceText("已复制", "Copied") : title, systemImage: copied ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString(value, forType: .string)
        }.task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}

extension DictationRecord {
    // Mac-only metadata, without changing the shared SwiftData schema.
    var cancelledOnMac: Bool {
        get { UserDefaults.standard.bool(forKey: "cancelled.\(id)") }
        set {
            if newValue { UserDefaults.standard.set(true, forKey: "cancelled.\(id)") }
            else { UserDefaults.standard.removeObject(forKey: "cancelled.\(id)") }
        }
    }
}

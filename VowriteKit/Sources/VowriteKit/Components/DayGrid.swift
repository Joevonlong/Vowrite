import SwiftUI

extension VW {
    enum DayTile {
        static let radius: CGFloat = 5
        static let light = [0xD6DBE3, 0xBCD0FB, 0x86A9F5, 0x4C7BEA, 0x1B45BE]
        static let dark = [0x353C48, 0x2F4C88, 0x4467B4, 0x7299EE, 0xBCD2FF]

        static func color(_ level: Int, _ scheme: ColorScheme) -> Color {
            let rgb = (scheme == .dark ? dark : light)[level]
            return Color(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
                         blue: Double(rgb & 255) / 255)
        }
    }
}

struct DayScale {
    let cuts: [Int]

    init(_ counts: [Int]) {
        let active = counts.filter { $0 > 0 }.sorted()
        cuts = active.count < 14 ? [500, 1000, 1500] : (1...3).map { active[active.count * $0 / 4] }
    }

    func level(_ count: Int) -> Int {
        count > 0 ? 1 + cuts.filter { count >= $0 }.count : 0
    }
}

// Calendar keys represent wall dates. Never add 86,400 seconds across a DST change.
struct GridDays {
    let calendar = Calendar(identifier: .gregorian)
    let start: Date
    let today: Date

    init(startDay: Int?, now: Date) {
        today = calendar.startOfDay(for: now)
        let key = startDay ?? StatsSnapshot.day(now)
        let parts = DateComponents(year: key / 10000, month: key / 100 % 100, day: key % 100)
        start = min(today, calendar.date(from: parts) ?? today)
    }

    func adding(_ n: Int, to day: Date) -> Date {
        calendar.date(byAdding: .day, value: n, to: day)!
    }

    var monday: Date { adding(-((calendar.component(.weekday, from: start) + 5) % 7), to: start) }
    func week(_ day: Date) -> Int { (calendar.dateComponents([.day], from: monday, to: day).day ?? 0) / 7 }

    // Week zero always contains the start date. Negative weeks are visual padding only.
    func columns(visible: Int) -> ClosedRange<Int> {
        let last = week(today)
        return min(0, last + 1 - visible)...last
    }

    func rows(in column: Int) -> Int {
        column == week(today) ? (calendar.component(.weekday, from: today) + 5) % 7 + 1 : 7
    }

    func trailingWeek(for selection: Date, visible: Int) -> Int {
        min(week(today), week(selection) + visible - 1)
    }

    func labelsMonth(at week: Int, in columns: ClosedRange<Int>) -> Bool {
        guard week < columns.upperBound else { return false }
        let date = adding(week * 7, to: monday)
        if week == columns.lowerBound {
            return calendar.isDate(date, equalTo: adding(14, to: date), toGranularity: .month)
        }
        return calendar.component(.day, from: date) <= 7
    }

    var months: [Date] {
        let first = calendar.dateInterval(of: .month, for: start)!.start
        let n = calendar.dateComponents([.month], from: first, to: today).month ?? 0
        return (0...n).reversed().compactMap { calendar.date(byAdding: .month, value: $0, to: first) }
    }

    func selection(for month: Date) -> Date {
        calendar.isDate(month, equalTo: today, toGranularity: .month) ? today : max(start, month)
    }
}

#if os(macOS)
enum MacGrid {
    static let pitch: CGFloat = 24
    static func weeks(_ width: CGFloat) -> Int { max(1, Int(width / pitch) - 1) }
    static let steps: [KeyEquivalent: Int] = [.leftArrow: -7, .rightArrow: 7, .upArrow: -1, .downArrow: 1]
}
#endif

public struct DayGrid: View {
    #if os(macOS)
    @FocusState private var gridFocused: Bool
    @State private var hoveredMonth: Date?
    #endif
    private let stats: StatsSnapshot
    private let hasHistory: Bool
    private let earlierHistory: Bool
    private let history: (Int) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    @State private var picked: Date?
    @State private var choosing = false
    private typealias S = VW.Spacing
    private typealias C = VW.Colors

    public init(stats: StatsSnapshot, hasHistory: Bool, earlierHistory: Bool, history: @escaping (Int) -> Void) {
        self.stats = stats
        self.hasHistory = hasHistory
        self.earlierHistory = earlierHistory
        self.history = history
    }

    private static var dateStyle: Date.FormatStyle {
        .dateTime.locale(Locale(identifier: interfaceText("zh_CN", "en_US")))
    }

    public static func startLabel(_ key: Int) -> String {
        GridDays(startDay: key, now: Date()).start.formatted(Self.dateStyle.year().month().day())
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let t = Int(seconds.rounded()), h = t / 3600, m = t % 3600 / 60, s = t % 60
        if h > 0 { return interfaceText("\(h) 小时 \(m) 分", "\(h) hr \(m) min") }
        if m == 0 { return interfaceText("\(s) 秒", "\(s) s") }
        if s > 0 && m < 10 { return interfaceText("\(m) 分 \(s) 秒", "\(m) min \(s) s") }
        return interfaceText("\(m) 分钟", "\(m) min")
    }

    private func words(_ n: Int) -> String {
        interfaceText("\(n.formatted()) 字", "\(n.formatted()) " + (n == 1 ? "word" : "words"))
    }

    private func times(_ n: Int) -> String {
        interfaceText("\(n) 次", "\(n) " + (n == 1 ? "dictation" : "dictations"))
    }

    public var body: some View {
        TimelineView(.everyMinute) { tick in
            let days = GridDays(startDay: stats.startDay, now: tick.date)
            let day = min(days.today, max(days.start, picked ?? days.today))
            let value = stats.day(StatsSnapshot.day(day))
            VStack(alignment: .leading, spacing: S.xl) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top) {
                        summary(days, day, value).fixedSize(horizontal: true, vertical: false)
                        Spacer()
                        arrows(days, day).fixedSize().padding(.top, -S.md)
                    }
                    VStack(alignment: .leading) {
                        summary(days, day, value)
                        arrows(days, day)
                    }
                }
                grid(days, day)
                    #if os(macOS)
                    .focusable()
                    .focused($gridFocused)
                    .focusEffectDisabled()
                    .overlay {
                        if gridFocused {
                            RoundedRectangle(cornerRadius: VW.DayTile.radius)
                                .strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
                        }
                    }
                    .onKeyPress(keys: Set(MacGrid.steps.keys)) { press in
                        guard let step = MacGrid.steps[press.key] else { return .ignored }
                        move(step, days, day)
                        return .handled
                    }
                    #endif
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(interfaceText("每天说了多少字", "Words per day"))
                    .accessibilityValue([day.formatted(Self.dateStyle.year().month().day().weekday()),
                                         words(value.words), times(value.dictations)].joined(separator: ", "))
                    .accessibilityAdjustableAction { direction in
                        move(direction == .increment ? 1 : -1, days, day)
                    }
                ViewThatFits(in: .horizontal) {
                    HStack { link(day, value).fixedSize(); Spacer(); legend.fixedSize() }
                    VStack(alignment: .leading) { link(day, value); legend }
                }
                .padding(.vertical, size.isAccessibilitySize || value.words == 0 ? 0 : -S.md)
                if days.week(days.today) < 3 && (hasHistory || stats.total.dictations > 0) {
                    let date = days.start.formatted(Self.dateStyle.year().month().day())
                    Text(interfaceText("从 \(date)起统计，每天填一格。", "Counting since \(date), one square a day.")
                         + (earlierHistory ? interfaceText("以前的记录都还在历史里。", " Your earlier dictations are still in History.") : ""))
                        .font(.footnote)
                }
            }
            .sheet(isPresented: $choosing) { months(days, day) }
        }
        .font(.subheadline)
        .foregroundStyle(C.Text.secondary)
        .buttonStyle(.plain)
        .padding(S.xxl)
        .background(C.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.overlay))
    }

    private func summary(_ days: GridDays, _ day: Date, _ value: StatsSnapshot.Totals) -> some View {
        let label = day == days.today ? interfaceText("今天", "Today") :
            day == days.adding(-1, to: days.today) ? interfaceText("昨天", "Yesterday") :
            day.formatted(Self.dateStyle.month().day().weekday())
        return VStack(alignment: .leading, spacing: S.xxs) {
            if days.months.count > 1 {
                Button { choosing = true } label: {
                    HStack(spacing: S.xxs) { Text(label); Image(systemName: "chevron.down") }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.padding(.vertical, size.isAccessibilitySize ? 0 : -S.lg)
                .accessibilityLabel(label + interfaceText("，换个月份", ", choose a month"))
            } else { Text(label) }
            HStack(alignment: .firstTextBaseline, spacing: S.xs) {
                Text(value.words.formatted()).font(.largeTitle.bold()).monospacedDigit()
                Text(interfaceText("字", value.words == 1 ? "word" : "words")).font(.body)
            }.foregroundStyle(C.Text.primary).accessibilityElement(children: .combine)
            if value.words > 0 {
                Text(times(value.dictations) + interfaceText("，", ", ") + Self.duration(value.seconds))
            } else if !hasHistory && stats.total.dictations == 0 {
                Text(interfaceText("说第一句后，这里开始记", "Starts with your first dictation"))
            } else { Text(interfaceText("这天没有听写", "No dictation this day")) }
        }
    }

    private func move(_ step: Int, _ days: GridDays, _ day: Date) {
        let next = max(days.start, days.adding(step, to: day))
        picked = next >= days.today ? nil : next
    }

    private func arrows(_ days: GridDays, _ day: Date) -> some View {
        HStack(spacing: 0) {
            if day != days.today {
                Button { picked = nil } label: {
                    Text(interfaceText("回到今天", "Today")).frame(minWidth: 44, minHeight: 44)
                }.foregroundStyle(C.Action.primary)
            }
            ForEach([-1, 1], id: \.self) { step in
                Button { move(step, days, day) } label: {
                    Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(step < 0 ? interfaceText("前一天", "Previous day") : interfaceText("后一天", "Next day"))
                .disabled(step < 0 ? day == days.start : day == days.today)
            }
        }
    }

    private func months(_ days: GridDays, _ day: Date) -> some View {
        NavigationStack {
            let rows = ForEach(days.months, id: \.self) { month in
                Button {
                    let target = days.selection(for: month)
                    picked = target == days.today ? nil : target
                    choosing = false
                } label: {
                    HStack {
                        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                        layout {
                            Text(month.formatted(Self.dateStyle.year().month(.wide)))
                            if !size.isAccessibilitySize { Spacer() }
                            Text(words(stats.month(containing: StatsSnapshot.day(month)).words))
                        }
                        if days.calendar.isDate(month, equalTo: day, toGranularity: .month) {
                            Image(systemName: "checkmark").accessibilityLabel(interfaceText("已选", "Selected"))
                        }
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                #if os(macOS)
                .background(hoveredMonth == month ? Color.accentColor.opacity(0.12) : .clear).onHover { hoveredMonth = $0 ? month : nil }
                #endif
            }
            #if os(macOS)
            let list = ScrollViewReader { reader in
                ScrollView { VStack(spacing: 0) { rows }.padding(.horizontal).buttonStyle(.plain) }.frame(width: 320, height: 270)
                    .onAppear { reader.scrollTo(days.calendar.dateInterval(of: .month, for: day)?.start ?? day, anchor: .center) }
            }
            #else
            let list = List { rows }
            #endif
            list.navigationTitle(interfaceText("看哪个月", "Choose a month"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(interfaceText("关闭", "Close")) { choosing = false }
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .presentationBackground(Color(uiColor: .systemGroupedBackground))
            .presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
            #endif
        }
    }

    @ViewBuilder private func link(_ day: Date, _ value: StatsSnapshot.Totals) -> some View {
        if value.words > 0 {
            Button { history(StatsSnapshot.day(day)) } label: {
                HStack(spacing: S.xxs) {
                    Text(interfaceText("看这天的记录", "View this day"))
                    Image(systemName: "chevron.right")
                }.frame(minHeight: 44)
            }.foregroundStyle(C.Action.primary)
        }
    }

    private var legend: some View {
        HStack(spacing: S.xs) {
            Text(interfaceText("少", "Less"))
            ForEach(1...4, id: \.self) { level in
                RoundedRectangle(cornerRadius: VW.DayTile.radius)
                    .fill(VW.DayTile.color(level, scheme)).frame(width: S.xl, height: S.xl)
            }
            Text(interfaceText("多", "More"))
        }.font(.caption).accessibilityHidden(true)
    }

    @ViewBuilder private func monthLabel(_ days: GridDays, _ week: Int, _ columns: ClosedRange<Int>,
                                         _ monday: Date, _ side: CGFloat, _ visible: Int) -> some View {
        let regular = days.labelsMonth(at: week, in: columns)
        let leading = days.labelsMonth(at: week, in: week...columns.upperBound)
        if regular || leading {
            let span = min(3, columns.upperBound - week + 1)
            ViewThatFits(in: .horizontal) {
                Text(monday.formatted(Self.dateStyle.month(.abbreviated))).fixedSize()
                    .visualEffect { text, geometry in
                        let rect = geometry.frame(in: .scrollView(axis: .horizontal))
                        let fits = rect.minX >= -0.5 && rect.maxX <= CGFloat(visible) * side + 0.5
                        let show = rect.minX < side - 0.5 ? leading : regular
                        return text.opacity(fits && show ? 1 : 0)
                    }
                Color.clear
            }.frame(width: side * CGFloat(span), alignment: .leading)
        }
    }

    private func grid(_ days: GridDays, _ day: Date) -> some View {
        let scale = DayScale(stats.days(in: StatsSnapshot.day(days.start)...StatsSnapshot.day(days.today)).values.map(\.words))
        #if !os(macOS)
        let visible = size.isAccessibilitySize ? 7 : 12
        #endif
        let labels = Array(interfaceText("一二三四五六日", "MTWTFSS"))
        return GeometryReader { proxy in
            #if os(macOS)
            let visible = MacGrid.weeks(proxy.size.width)
            let side = MacGrid.pitch
            #else
            let side = proxy.size.width / CGFloat(visible + 1)
            #endif
            let columns = days.columns(visible: visible)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Color.clear.frame(width: side, height: side)
                    ForEach(0..<7, id: \.self) { i in
                        Text(i.isMultiple(of: 2) ? String(labels[i]) : "").frame(width: side, height: side)
                    }
                }
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 0) {
                            ForEach(columns, id: \.self) { week in
                                let monday = days.adding(week * 7, to: days.monday)
                                VStack(spacing: 0) {
                                    Color.clear.frame(width: side, height: side)
                                        .overlay(alignment: .leading) {
                                            monthLabel(days, week, columns, monday, side, visible)
                                        }
                                    ForEach(0..<days.rows(in: week), id: \.self) { row in
                                        tile(days.adding(row, to: monday), days, day, scale)
                                            .frame(width: side, height: side)
                                    }
                                }.id(week)
                            }
                        }
                    }
                    .defaultScrollAnchor(.trailing)
                    #if os(macOS)
                    .frame(width: CGFloat(visible) * side)
                    #endif
                    .onChange(of: day) { _, selection in
                        if selection == days.today {
                            reader.scrollTo(columns.upperBound, anchor: .trailing)
                        } else {
                            reader.scrollTo(days.week(selection))
                        }
                    }
                    .onChange(of: [visible, StatsSnapshot.day(days.today)], initial: true) { _, _ in
                        let last = days.trailingWeek(for: day, visible: visible)
                        reader.scrollTo(last, anchor: .trailing)
                    }
                }
                #if os(iOS)
                // A fold or type-size change invalidates the lazy stack’s cached column widths.
                .id(side)
                #endif
            }
        }
        #if os(macOS)
        .frame(height: MacGrid.pitch * 8)
        #else
        .aspectRatio(CGFloat(visible + 1) / 8, contentMode: .fit)
        #endif
        .font(.caption).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder private func tile(_ date: Date, _ days: GridDays, _ day: Date, _ scale: DayScale) -> some View {
        let shape = RoundedRectangle(cornerRadius: VW.DayTile.radius)
        if date < days.start {
            shape.fill(VW.DayTile.color(0, scheme)).padding(S.xxs)
                .allowsHitTesting(false).accessibilityHidden(true)
        } else {
            let count = stats.day(StatsSnapshot.day(date)).words
            let level = scale.level(count)
            shape.fill(VW.DayTile.color(level, scheme))
                .overlay {
                    if date == days.today {
                        Circle().fill(level >= 3 ? C.Surface.panel : C.Text.primary).frame(width: S.sm, height: S.sm)
                    }
                }
                .overlay {
                    if date == day {
                        shape.strokeBorder(C.Surface.panel, lineWidth: S.xs)
                        shape.strokeBorder(C.Text.primary, lineWidth: S.xxs)
                    }
                }
                .padding(S.xxs).contentShape(Rectangle())
                .onTapGesture {
                    #if os(macOS)
                    gridFocused = true
                    #endif
                    picked = date == days.today ? nil : date
                }
                .help(date.formatted(date: .abbreviated, time: .omitted) + ", " + words(count))
        }
    }
}

import SwiftData
import SwiftUI
import VowriteKit

private typealias S = VW.Spacing
private typealias C = VW.Colors

struct HomeView: View {
    let history: (HistoryTarget) -> Void
    let settings: (SettingsTarget) -> Void
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @AppStorage("keyboard_full_access", store: VowriteStorage.defaults) private var fullAccess = false
    @Environment(\.modelContext) private var context
    @Query(Self.historyQuery(.reverse, limit: 2)) private var records: [DictationRecord]
    @Query(Self.historyQuery(.forward, limit: 1)) private var first: [DictationRecord]
    @State private var count = 0
    @State private var returning = false
    @State private var requests: AsyncStream<Void>.Continuation?
    @State private var access = KeyboardAccess()
    @State private var issue: String?
    @State private var copied: UUID?
    @State private var frequent: [(word: String, count: Int)] = []

    private var fresh: Bool { records.isEmpty && app.stats.total.dictations == 0 }
    private var ready: Bool { access.allowed && access.added && fullAccess && issue == nil }
    private var earlier: Bool {
        guard let start = app.stats.startDay, let oldest = first.first else { return false }
        return StatsSnapshot.day(oldest.createdAt) < start
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: S.xxl) {
                    Text(interfaceText("首页", "Home")).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    notices
                    if proxy.size.width > 600 && !size.isAccessibilitySize && !fresh {
                        HStack(alignment: .top, spacing: S.xxl) {
                            VStack(alignment: .leading, spacing: S.xxl) { activity }
                            VStack(alignment: .leading, spacing: S.xxl) { lifetime }
                        }
                    } else {
                        activity
                        if !fresh { lifetime }
                    }
                }
                .padding(S.xxl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(C.Surface.canvas)
        }
        .buttonStyle(.plain)
        .foregroundStyle(C.Text.primary)
        .onChange(of: records.isEmpty) { _, _ in
            if requests != nil { reloadHistory() }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in
            if requests != nil { reloadHistory() }
        }
        .onChange(of: phase) { _, value in
            if value == .background { returning = true }
            if value == .active, requests != nil {
                refresh()
                reloadHistory(force: returning)
                returning = false
            }
        }
        .onDisappear { requests?.finish(); requests = nil }
        .task {
            let stream = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            requests = stream.continuation
            returning = false
            refresh()
            reloadHistory(force: true)
            // One reader serializes scans. A burst of saves queues just one follow-up.
            for await _ in stream.stream {
                guard !Task.isCancelled else { break }
                let version = count
                let words = try? await DictationStats.frequentWords(in: app.modelContainer)
                if !Task.isCancelled && count == version { frequent = words ?? [] }
            }
        }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = nil }
        }
    }

    private static func historyQuery(_ order: SortOrder, limit: Int) -> FetchDescriptor<DictationRecord> {
        var query = FetchDescriptor<DictationRecord>(sortBy: [SortDescriptor(\.createdAt, order: order)])
        query.fetchLimit = limit
        return query
    }

    private func reloadHistory(force: Bool = false) {
        do {
            let total = try context.fetchCount(FetchDescriptor<DictationRecord>())
            guard force || count != total else { return }
            count = total
            frequent = []
            if total > 0 { requests?.yield(()) }
        } catch { app.historyUnavailable = true }
    }

    private func refresh() {
        access = KeyboardAccess()
        let config = APIConfig.current
        let names = config.missingKeys.map(\.settingsName).joined(separator: interfaceText("、", ", "))
        issue = config.settingsIssue?.message ?? (names.isEmpty ? nil :
            interfaceText("还没填 \(names) 的密钥，现在说话不会出字", "Missing API key for \(names). Dictation won’t work."))
    }

    private var keyboardHint: String {
        interfaceText("在任何输入框切到 Vowrite 键盘一次，再回来",
                      "Switch to the Vowrite keyboard once in any text field, then come back.")
    }

    @ViewBuilder private var notices: some View {
        if fresh {
            heading(ready ? interfaceText("说第一句", "Your first dictation") :
                interfaceText("还差几步就能开始", "A few steps before you can speak"))
            VStack(spacing: S.md) {
                if ready {
                    setupRow("keyboard", interfaceText("试着说一句", "Try a sentence"), false, .keyboard,
                             interfaceText("在能打字的地方按住地球键，选 Vowrite，再点话筒",
                                           "Where you can type, hold the globe key, choose Vowrite and tap the mic"))
                } else {
                    setupRow("mic", interfaceText("允许麦克风", "Allow the microphone"), access.allowed, .keyboard)
                    Divider()
                    setupRow("keyboard", interfaceText("添加键盘", "Add the keyboard"), access.added && fullAccess, .keyboard,
                             fullAccess ? nil : keyboardHint)
                    Divider()
                    setupRow("key", interfaceText("连接服务商", "Connect a provider"), issue == nil, .provider, issue)
                }
            }.homePanel()
        } else {
            if !access.allowed {
                warning(interfaceText("没有麦克风权限，不能录音", "No microphone access, so recording is off")) { settings(.keyboard) }
            }
            if !access.added || !fullAccess {
                warning(access.added ? keyboardHint : interfaceText("还没有添加键盘，不能录音",
                                                                     "Add the keyboard to record.")) { settings(.keyboard) }
            }
            if let issue { warning(issue) { settings(.provider) } }
        }
        if app.historyUnavailable {
            warning(interfaceText("历史暂时存不了，新说的话不会留下记录",
                                  "History can’t be saved right now. New dictations won’t be kept.")) { history(.all) }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.medium)).foregroundStyle(C.Text.secondary).accessibilityAddTraits(.isHeader)
    }

    private func setupRow(_ icon: String, _ title: String, _ done: Bool, _ target: SettingsTarget,
                          _ detail: String? = nil) -> some View {
        Button { settings(target) } label: {
            HStack {
                Image(systemName: icon)
                VStack(alignment: .leading) {
                    Text(title)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(C.Text.secondary) }
                }
                Spacer()
                if done { Text(interfaceText("完成", "Done")).foregroundStyle(C.Text.secondary) }
                else { Image(systemName: "chevron.right") }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.disabled(done)
    }

    private func warning(_ text: String, fix: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            Text(text)
            Spacer()
            Button(action: fix) {
                Text(interfaceText("去处理", "Fix")).frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel(interfaceText("去处理，", "Fix, ") + text)
        }.font(.subheadline).foregroundStyle(C.Status.warning).homePanel()
    }

    @ViewBuilder private var activity: some View {
        DayGrid(stats: app.stats, hasHistory: !records.isEmpty, earlierHistory: earlier) { history(.day($0)) }
        if !records.isEmpty {
            VStack(spacing: 0) {
                HStack {
                    heading(interfaceText("最近", "Recent"))
                    Spacer()
                    Button { history(.all) } label: {
                        Text(interfaceText("全部历史", "All history")).font(.subheadline).frame(minHeight: 44)
                    }.foregroundStyle(C.Action.primary)
                }
                VStack(spacing: S.md) {
                    ForEach(records.prefix(2)) { record in
                        if record.id != records.first?.id { Divider() }
                        recent(record)
                    }
                }.homePanel()
            }
        }
        if !fresh || ready { service }
    }

    private func recent(_ record: DictationRecord) -> some View {
        let text = record.polishedText.isEmpty ? record.rawTranscript : record.polishedText
        let time = record.createdAt.formatted(date: .omitted, time: .shortened)
        let separator = interfaceText("，", ", ")
        return HStack {
            Button { history(.entry(record.id)) } label: {
                VStack(alignment: .leading, spacing: S.xs) {
                    Text(text).lineLimit(size.isAccessibilitySize ? nil : 2)
                    Text(time + separator + DayGrid.duration(record.duration)
                         + (record.wasTranslation == true ? separator + interfaceText("翻译", "translation") : ""))
                        .font(.footnote).foregroundStyle(C.Text.secondary)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            Button {
                UIPasteboard.general.string = text
                copied = record.id
            } label: {
                Image(systemName: copied == record.id ? "checkmark" : "doc.on.doc")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel((copied == record.id ? interfaceText("已复制", "Copied") : interfaceText("复制", "Copy")) + separator + time)
        }
    }

    private var serviceDetail: String {
        if app.bgServiceError != nil { return interfaceText("没有打开，点这里看原因", "Not running. Tap to see why.") }
        guard app.bgServiceActive else { return interfaceText("关着，开始录音会慢一点", "Off. Recording starts a little slower.") }
        guard let remaining = app.bgServiceRemainingTime else { return interfaceText("一直开着", "Always on") }
        let left = DayGrid.duration(remaining)
        let end = Date().addingTimeInterval(remaining).formatted(date: .omitted, time: .shortened)
        return interfaceText("还剩 \(left)，到 \(end)", "\(left) left, until \(end)")
    }

    private var service: some View {
        let title = interfaceText("语音服务", "Voice service")
        return HStack {
            Button { settings(.voice) } label: {
                HStack {
                    Image(systemName: "waveform")
                    VStack(alignment: .leading, spacing: S.xs) {
                        Text(title)
                        Text(serviceDetail).font(.footnote)
                            .foregroundStyle(app.bgServiceError == nil ? C.Text.secondary : C.Status.error)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            Toggle(title, isOn: Binding(get: { app.bgServiceActive }, set: { enabled in
                let defaults = VowriteStorage.defaults
                if enabled {
                    let duration = BGServiceDuration.persisted(in: defaults)
                    app.backgroundService.activate(duration: duration)
                    defaults.set(duration.rawValue, forKey: "bgServiceDuration")
                } else {
                    app.backgroundService.deactivate()
                    defaults.removeObject(forKey: "bgServiceActivatedAt")
                }
                defaults.set(enabled, forKey: "bgServiceEnabled")
            })).labelsHidden().frame(minHeight: 44).accessibilityLabel(title)
        }.homePanel()
    }

    @ViewBuilder private var lifetime: some View {
        let total = app.stats.total
        let saved = DayGrid.duration(max(0, (Double(total.words) / 40 - total.seconds / 60).rounded() * 60))
        let speed = total.seconds > 0 ? (Double(total.words) * 60 / total.seconds).rounded() : 0
        VStack(alignment: .leading, spacing: S.xxl) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading),
                                     count: size.isAccessibilitySize ? 1 : 2), spacing: S.xxl) {
                metric(interfaceText("累计字数", "Words in total"), total.words.formatted())
                metric(interfaceText("听写次数", "Dictations"), total.dictations.formatted())
                metric(interfaceText("录音时长", "Recording time"), DayGrid.duration(total.seconds))
                metric(interfaceText("平均每分钟字数", "Words per minute"), speed.formatted())
            }
            Divider()
            VStack(alignment: .leading, spacing: S.xxs) {
                Text(interfaceText("比打字省下约 \(saved)，按每分钟打 40 字估算",
                                   "About \(saved) saved, compared with typing 40 words a minute"))
                if let key = app.stats.startDay {
                    let date = DayGrid.startLabel(key)
                    Text(interfaceText("从 \(date)开始计", "Counted since \(date)"))
                }
            }.font(.footnote).foregroundStyle(C.Text.secondary)
        }.homePanel()
        if !frequent.isEmpty {
            heading(interfaceText("常说的词", "Words you say often"))
            WordFlow {
                ForEach(frequent, id: \.word) { item in
                    Button { history(.search(item.word)) } label: {
                        HStack(spacing: S.sm) {
                            Text(item.word)
                            Text(item.count.formatted()).font(.footnote).foregroundStyle(C.Text.secondary)
                        }.padding(.horizontal, S.xl).frame(minWidth: 44, minHeight: 44)
                            .background(C.Surface.secondary, in: Capsule())
                    }.accessibilityLabel(interfaceText("\(item.word)，\(item.count) 次", "\(item.word), \(item.count) times"))
                }
            }.homePanel()
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: S.xxs) {
            Text(title).font(.footnote).foregroundStyle(C.Text.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
}

private extension View {
    func homePanel() -> some View {
        padding(S.xxl).frame(maxWidth: .infinity, alignment: .leading)
            .background(C.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.overlay))
    }
}

private struct WordFlow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(proposal.replacingUnspecifiedDimensions().width, subviews, nil)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = layout(bounds.width, subviews, bounds.origin)
    }

    private func layout(_ width: CGFloat, _ views: Subviews, _ origin: CGPoint?) -> CGSize {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        for view in views {
            let fit = ProposedViewSize(width: width, height: nil)
            let size = view.sizeThatFits(fit)
            if x > 0 && x + size.width > width { x = 0; y += height + S.md; height = 0 }
            if let origin { view.place(at: CGPoint(x: origin.x + x, y: origin.y + y), proposal: fit) }
            height = max(height, size.height)
            x += size.width + S.md
        }
        return CGSize(width: width, height: y + height)
    }
}

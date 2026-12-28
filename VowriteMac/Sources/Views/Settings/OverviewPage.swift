import SwiftUI
import SwiftData
import VowriteKit

private typealias S = VW.Spacing
private typealias C = VW.Colors

struct OverviewPageView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var app: AppState
    @ObservedObject private var modes = ModeManager.shared
    @Query(Self.historyQuery(.reverse, limit: 3)) private var records: [DictationRecord]
    @Query(Self.historyQuery(.forward, limit: 1)) private var first: [DictationRecord]
    @State private var frequent: [(word: String, count: Int)] = []
    @State private var revision = 0
    private let navigation = MainWindowNavigation.shared
    private var fresh: Bool { records.isEmpty && app.stats.total.dictations == 0 }
    private var shortcut: String { MacHotkeyManager.dictateHotkeyDisplayString }

    private static func historyQuery(_ order: SortOrder, limit: Int) -> FetchDescriptor<DictationRecord> {
        var query = FetchDescriptor<DictationRecord>(sortBy: [SortDescriptor(\.createdAt, order: order)])
        query.fetchLimit = limit
        return query
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    dashboard
                } header: {
                    HStack {
                        Text(interfaceText("首页", "Home")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        actions
                    }.padding(.bottom, S.xxl).background(C.Surface.canvas)
                }
            }.padding(.horizontal, S.section)
        }.padding(.vertical, S.section)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in
            revision += 1
        }
        .task(id: revision) {
            let words = try? await DictationStats.frequentWords(in: app.modelContainer)
            if !Task.isCancelled { frequent = words ?? [] }
        }
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: S.xxl) {
            notices
            HStack(alignment: .top, spacing: S.xxxl) {
                VStack(spacing: S.xxl) {
                    let oldest = first.first.map { StatsSnapshot.day($0.createdAt) } ?? Int.max
                    DayGrid(stats: app.stats, hasHistory: !records.isEmpty,
                            earlierHistory: oldest < (app.stats.startDay ?? 0)) { navigation.history(.day($0)) }
                    if !records.isEmpty {
                        HStack {
                            Text(interfaceText("最近", "Recent")).bold()
                            Spacer()
                            Button(interfaceText("全部历史", "All history")) { navigation.history(.all) }.buttonStyle(.link)
                        }
                        VStack(spacing: 0) {
                            ForEach(records) { record in
                                EntryLine(row: HistoryEntry(record)) { navigation.history(.entry(record.id)) }
                                if record.id != records.last?.id { Divider() }
                            }
                        }.shellPanel()
                    }
                }.frame(maxWidth: .infinity)
                if !fresh { lifetime.frame(minWidth: 218, idealWidth: 268, maxWidth: 270) }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if app.isRecording {
            Label(interfaceText("正在录音 ", "Recording ") + DayGrid.duration(app.recordingDuration), systemImage: "mic.fill")
                .foregroundStyle(C.Status.recording)
            Button(interfaceText("取消", "Cancel")) { app.cancelRecording() }
            Button(interfaceText("完成", "Finish")) { app.stopRecording() }.buttonStyle(.borderedProminent)
        } else if let wait = app.wait, wait.busy {
            ProcessingActions(wait: wait)
        } else {
            Menu { SceneChoices() } label: {
                Label(modes.currentMode.macTitle, systemImage: modes.currentMode.icon).lineLimit(1)
            }.frame(maxWidth: 152).accessibilityLabel(interfaceText("当前场景", "Current scene") + " " + modes.currentMode.macTitle)
            Button {
                app.toggleRecording()
            } label: {
                Label(interfaceText("开始说话", "Start speaking") + "  " + shortcut, systemImage: "mic")
                    .padding(.horizontal, S.xl).padding(.vertical, S.md)
                    .foregroundStyle(C.Ink.onFill).background(C.Ink.fill, in: RoundedRectangle(cornerRadius: VW.Radius.control))
            }.buttonStyle(.plain).disabled(!app.setup.ready || app.state == .processing)
        }
    }

    @ViewBuilder private var notices: some View {
        let setup = app.setup
        if case .error(let message) = app.state { Text(message).foregroundStyle(C.Status.error) }
        HStack { RecoveryActions() }
        if fresh && setup.ready && setup.access {
            Text(interfaceText("说第一句", "Your first dictation")).bold()
            Button(interfaceText("按 \(shortcut)，说一句。在任何能打字的地方都可以。",
                                 "Press \(shortcut) and speak anywhere you can type.")) { app.toggleRecording() }
                .disabled(app.isRecording || app.state == .processing).padding(S.xl).shellPanel()
        } else if fresh {
            Text(interfaceText("还差几步就能开始", "A few steps before you can speak")).bold()
        }
        if !setup.mic || (fresh && (!setup.ready || !setup.access)) { warning(interfaceText("允许麦克风", "Allow microphone access"), .general, setup.mic) }
        if !setup.access || (fresh && !setup.ready) {
            warning(interfaceText("允许输入到别的 App", "Allow typing into other apps"), .general, setup.access)
        }
        if let issue = setup.issue { warning(issue, .models) }
        else if fresh && (!setup.ready || !setup.access) { warning(interfaceText("连接服务商", "Connect a provider"), .models, true) }
        if app.historyUnavailable {
            Text(interfaceText("历史暂时存不了，新说的话不会留下记录。重新打开 App 试试。",
                               "History can’t be saved right now. New dictations won’t be kept. Reopen the app."))
                .font(.subheadline).foregroundStyle(C.Text.primary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(S.md)
                .background(scheme == .dark ? Color(red: 58/255, green: 47/255, blue: 18/255)
                                            : Color(red: 1, green: 244/255, blue: 214/255),
                            in: RoundedRectangle(cornerRadius: VW.Radius.overlay))
        }
    }

    @ViewBuilder private func warning(_ title: String, _ page: SidebarItem, _ done: Bool = false) -> some View {
        if done {
            HStack {
                Label(title, systemImage: "checkmark").foregroundStyle(C.Status.success)
                Spacer()
                Text(interfaceText("完成", "Done"))
            }.padding(S.xl).shellPanel()
        } else {
            WarningBanner(title, button: interfaceText("去处理", "Fix")) {
                navigation.showAbout = false
                navigation.selectedItem = page
            }
        }
    }

    private var lifetime: some View {
        let total = app.stats.total
        let minutesSaved = (Double(total.words) / 40 - total.seconds / 60).rounded()
        let speed = total.seconds > 0 ? (Double(total.words) * 60 / total.seconds).rounded() : 0
        return VStack(alignment: .leading, spacing: S.xxl) {
            VStack(alignment: .leading, spacing: S.xl) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 2), spacing: S.xxl) {
                    metric(interfaceText("累计字数", "Words in total"), total.words.formatted())
                    metric(interfaceText("听写次数", "Dictations"), total.dictations.formatted())
                    metric(interfaceText("录音时长", "Recording time"), DayGrid.duration(total.seconds))
                    metric(interfaceText("平均每分钟字数", "Words per minute"), speed.formatted())
                }
                Divider()
                if minutesSaved > 0 {
                    let saved = DayGrid.duration(minutesSaved * 60)
                    Text(interfaceText("比打字省下约 \(saved)，按每分钟打 40 字估算",
                                       "About \(saved) saved, compared with typing 40 words a minute"))
                }
                if let key = app.stats.startDay {
                    let date = DayGrid.startLabel(key)
                    Text(interfaceText("从 \(date)开始计", "Counted since \(date)"))
                }
            }.font(.callout).foregroundStyle(C.Text.secondary).padding(S.xxl).shellPanel()
            if !frequent.isEmpty {
                Text(interfaceText("常说的词", "Words you say often")).bold()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: S.md) {
                    ForEach(frequent, id: \.word) { item in
                        Button { navigation.history(.search(item.word)) } label: {
                            Text(item.word + "  " + item.count.formatted()).padding(S.sm)
                                .background(C.Surface.secondary, in: RoundedRectangle(cornerRadius: VW.Radius.control))
                        }.buttonStyle(.plain).accessibilityLabel(interfaceText("\(item.word)，\(item.count) 次", "\(item.word), \(item.count) times"))
                    }
                }.padding(S.xl).shellPanel()
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: S.xxs) {
            Text(title)
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(C.Text.primary).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
}

import VowriteKit
import SwiftUI

private typealias S = VW.Spacing
private typealias C = VW.Colors

enum SidebarItem: CaseIterable, Identifiable {
    case overview, history, vocabulary, personalization, language, recording, models, general
    var id: Self { self }

    var label: (String, String) {
        switch self {
        case .overview: (interfaceText("首页", "Home"), "house")
        case .history: (interfaceText("历史", "History"), "clock")
        case .vocabulary: (interfaceText("词典", "Dictionary"), "book")
        case .personalization: (interfaceText("写作", "Writing"), "pencil")
        case .language: (interfaceText("语言", "Languages"), "globe")
        case .recording: (interfaceText("录音", "Recording"), "mic")
        case .models: (interfaceText("模型和密钥", "Models and keys"), "key")
        case .general: (interfaceText("通用", "General"), "slider.horizontal.3")
        }
    }
}

final class MainWindowNavigation: ObservableObject {
    static let shared = MainWindowNavigation()
    @Published var selectedItem: SidebarItem = .overview
    @Published var showAbout = false
    @Published var keyToEdit: APIProvider?
    @Published var target: HistoryTarget?
    func history(_ value: HistoryTarget) {
        target = value
        selectedItem = .history
    }
}

struct MainWindowView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var navigation = MainWindowNavigation.shared
    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue

    @FocusState private var focused: SidebarItem?
    @State private var keyboard = false
    @State private var monitor: Any?

    private func select(_ item: SidebarItem) {
        focused = item
        navigation.showAbout = false
        if item == .history { navigation.history(.all) }
        else { navigation.selectedItem = item }
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: S.xs) {
                    ForEach(SidebarItem.allCases) { item in
                        if item == .personalization {
                            Text(interfaceText("设置", "Settings")).font(.caption).foregroundStyle(C.Text.secondary)
                                .padding(.leading, S.xl).padding(.top, S.xxl)
                        }
                        let active = navigation.selectedItem == item
                        Button {
                            select(item)
                        } label: {
                            HStack {
                                Image(systemName: item.label.1).frame(width: S.xxxl).accessibilityHidden(true)
                                Text(item.label.0)
                                Spacer()
                                if item == .general && (!appState.setup.mic || !appState.setup.access)
                                    || item == .models && appState.setup.issue != nil {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(C.Status.warning)
                                        .accessibilityLabel(interfaceText("需要处理", "Needs attention"))
                                }
                            }.padding(S.md).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(active ? C.Action.primary : C.Text.primary)
                            .background(active ? C.Surface.panel : .clear, in: RoundedRectangle(cornerRadius: VW.Radius.control))
                            .focused($focused, equals: item)
                            .focusEffectDisabled()
                            .overlay {
                                if keyboard && focused == item {
                                    RoundedRectangle(cornerRadius: VW.Radius.control)
                                        .stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
                                        .allowsHitTesting(false)
                                }
                            }
                            .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.padding(S.lg)
                .onMoveCommand { direction in
                    guard direction == .up || direction == .down,
                          let focused, let index = SidebarItem.allCases.firstIndex(of: focused) else { return }
                    let next = index + (direction == .up ? -1 : 1)
                    if SidebarItem.allCases.indices.contains(next) { select(SidebarItem.allCases[next]) }
                }
            }.frame(width: 202).background(C.Surface.secondary)
            detailView.frame(maxWidth: .infinity, maxHeight: .infinity).background(C.Surface.canvas)
        }
        .frame(minWidth: 860, minHeight: 560)
        .tint(C.Action.primary).foregroundStyle(C.Text.primary)
        .preferredColorScheme(AppearanceMode(rawValue: appearanceMode)?.colorScheme)
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
        .onAppear {
            focused = navigation.selectedItem
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { event in
                if event.type == .leftMouseDown { keyboard = false }
                else if [48, 123, 124, 125, 126].contains(event.keyCode) { keyboard = true }
                return event
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        .onChange(of: navigation.selectedItem, initial: true) { _, item in
            if focused != nil { focused = item }
            WindowHelper.updateTitle(item)
            appState.refreshSetup()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in appState.refreshSetup() }
    }

    @ViewBuilder private var detailView: some View {
        switch navigation.selectedItem {
        case .overview: OverviewPageView()
        case .history: HistoryPageView()
        case .vocabulary: VocabularyPageView()
        case .personalization: WritingPageView()
        case .language: LanguagePageView()
        case .recording: RecordingPageView()
        case .models: ProviderPageView()
        case .general:
            GeneralPageView().defaultScrollAnchor(navigation.showAbout ? .bottom : .top)
                .id(navigation.showAbout)
        }
    }
}

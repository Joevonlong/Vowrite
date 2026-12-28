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
                            navigation.showAbout = false
                            if item == .history { navigation.history(.all) }
                            else { navigation.selectedItem = item }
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
                            .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.padding(S.lg)
            }.frame(width: 202).background(C.Surface.secondary)
            detailView.frame(maxWidth: .infinity, maxHeight: .infinity).background(C.Surface.canvas)
        }
        .frame(minWidth: 860, minHeight: 560)
        .tint(C.Action.primary).foregroundStyle(C.Text.primary)
        .preferredColorScheme(AppearanceMode(rawValue: appearanceMode)?.colorScheme)
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
        .onChange(of: navigation.selectedItem, initial: true) { _, item in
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

import SwiftUI
import SwiftData
import VowriteKit

@main
struct VowriteApp: App {
    @StateObject private var appState: AppState

    @AppStorage("hasCompletedOnboarding", store: UserDefaults(suiteName: VowriteStorage.appGroupID))
    private var hasCompletedOnboarding = false

    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("voiceSetup.step") private var setupStep = -1
    @State private var selectedTab: Tab = .home
    @State private var pendingDeepLink: String?
    @State private var showActivationOverlay = false

    enum Tab {
        case home, history, dictionary, settings
    }

    init() {
        // 1. Configure shared storage (must be first)
        VowriteStorage.configure(suiteName: VowriteStorage.appGroupID)
        VoiceSetup.Exercise.reset() // Discard any undelivered exercise left by process termination.

        // 2. Migrate old data (UserDefaults.standard -> App Group)
        StorageMigration.runIfNeeded()

        // 3. Migrate old Keychain (no access group -> with access group)
        #if os(iOS)
        KeychainHelper.migrateToAccessGroup()
        #endif

        // 4. MiniMax provider split (must run before APIConfigMigration —
        //    rewrites legacy "MiniMax" rawValue to "MiniMax (CN)" so it can be
        //    decoded by APIProvider after the split)
        MiniMaxMigration.runIfNeeded()

        // 5. Purge residual MiniMax OAuth state (the OAuth flow was never functional).
        MiniMaxOAuthPurge.runIfNeeded()

        // 6. Run v0.1.x legacy migration (if needed)
        let freshInstall = VoiceSetup.isNewInstallation(shared: VowriteStorage.defaults, legacy: .standard)
        APIConfigMigration.runIfNeeded()
        if freshInstall {
            let plan = BuiltInAPIPreset.groqOnly
            APIConfig.apply(plan.configuration, presetID: plan.id)
        }
        APIConfig.migratePresetIDs()

        // 7. Repair APIConfig entries corrupted by the pre-fix setters persisting
        //    the OAuth-resolved (not plain) base URL (see KimiBaseURLRepairMigration).
        KimiBaseURLRepairMigration.runIfNeeded()

        // 8. Provider-scoped compatibility migration. Modes are validation-only
        //    and remain byte-for-byte unchanged; request boundaries protect them.
        ProviderModelMigration202608.runIfNeeded()

        // Pre-generate sound feedback tones
        SoundFeedback.warmUp()

        // Initialize AppState after all migrations
        _appState = StateObject(wrappedValue: AppState())
    }

    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding && setupStep < 0 {
                contentView
                    .environmentObject(appState)
                    .modelContainer(appState.modelContainer)
                    .onOpenURL { url in
                        handleDeepLink(url)
                    }
                    .onAppear {
                        ModeManager.shared.reload()
                        appState.importPendingRecords()
                        // Auto-activate background recording service with saved duration
                        autoActivateIfNeeded()
                    }
                    .onChange(of: pendingDeepLink) { _, link in
                        if let link, link == "activate" {
                            // Deep link from keyboard extension: activate bg service with saved duration
                            if !appState.backgroundService.isActive {
                                let duration = savedBGServiceDuration
                                appState.backgroundService.activate(duration: duration)
                                VowriteStorage.defaults.set(true, forKey: "bgServiceEnabled")
                                VowriteStorage.defaults.set(duration.rawValue, forKey: "bgServiceDuration")
                            }
                            pendingDeepLink = nil
                        }
                    }
                    .onChange(of: scenePhase) { _, newPhase in
                        if newPhase == .active {
                            // App returned to foreground: import pending records & re-activate service if needed
                            appState.importPendingRecords()
                            if !appState.backgroundService.isActive {
                                autoActivateIfNeeded()
                            }
                        }
                    }
                    .overlay {
                        if showActivationOverlay {
                            ActivationOverlay()
                                .transition(.opacity)
                                .zIndex(100)
                        }
                    }
            } else {
                OnboardingView(reopening: hasCompletedOnboarding) {
                    UserDefaults.standard.removeObject(forKey: "voiceSetup.exerciseStage")
                    setupStep = -1
                    hasCompletedOnboarding = true
                }
                .environmentObject(appState)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { ModeManager.shared.reload() }
        }
    }

    private var contentView: some View {
        TabView(selection: $selectedTab) {
            HomeView(history: { target in
                appState.historyTarget = target
                selectedTab = .history
            }, settings: { target in
                appState.settingsTarget = target
                selectedTab = .settings
            })
            .tabItem { Label(interfaceText("首页", "Home"), systemImage: "house") }
            .tag(Tab.home)

            HistoryView(target: $appState.historyTarget)
                .tabItem { Label(interfaceText("历史", "History"), systemImage: "clock") }
                .tag(Tab.history)

            DictionaryView()
                .tabItem { Label(interfaceText("词典", "Dictionary"), systemImage: "book") }
                .tag(Tab.dictionary)

            SettingsView(target: $appState.settingsTarget)
                .tabItem { Label(interfaceText("设置", "Settings"), systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(VW.Colors.Action.primary)
        .accentColor(VW.Colors.Action.primary)
    }

    /// Auto-activate background service if enabled, respecting saved duration and checking for expiry.
    private func autoActivateIfNeeded() {
        guard VowriteStorage.defaults.bool(forKey: "bgServiceEnabled") else { return }

        let duration = BGServiceDuration.persisted(in: VowriteStorage.defaults)

        // For finite durations, check if the timer has already expired
        if let seconds = duration.seconds {
            let activatedAt = VowriteStorage.defaults.double(forKey: "bgServiceActivatedAt")
            if activatedAt > 0 {
                let elapsed = Date().timeIntervalSince1970 - activatedAt
                if elapsed >= seconds {
                    // Timer expired while app was not running — don't reactivate
                    VowriteStorage.defaults.set(false, forKey: "bgServiceEnabled")
                    VowriteStorage.defaults.removeObject(forKey: "bgServiceActivatedAt")
                    return
                }
            }
        }

        appState.backgroundService.activate(duration: duration)
    }

    /// Reads user's saved duration preference, defaulting to 5 minutes for session-based approach.
    private var savedBGServiceDuration: BGServiceDuration {
        BGServiceDuration.persisted(in: VowriteStorage.defaults)
    }

    /// Try to return to the host app by opening its URL scheme.
    /// The keyboard extension stores the host bundle ID via IPC.
    /// Falls back to the `fallback` closure if the host app is unknown.
    private static func returnToHostApp(fallback: @escaping () -> Void) {
        guard let bundleID = VowriteStorage.defaults.string(forKey: "lastHostBundleID"),
              let scheme = hostAppURLScheme(for: bundleID),
              let url = URL(string: scheme) else {
            DispatchQueue.main.async { fallback() }
            return
        }
        UIApplication.shared.open(url, options: [:]) { success in
            if !success {
                DispatchQueue.main.async { fallback() }
            }
        }
    }

    /// Lookup table: bundle ID → URL scheme for common apps.
    /// This is the same approach used by KeyboardKit Pro and Wispr Flow.
    private static func hostAppURLScheme(for bundleID: String) -> String? {
        let table: [String: String] = [
            // Apple
            "com.apple.MobileSMS":          "sms://",
            "com.apple.mobilemail":         "mailto:",
            "com.apple.mobilenotes":        "mobilenotes://",
            "com.apple.reminders":          "x-apple-reminderkit://",
            "com.apple.mobilesafari":       "x-web-search://",
            // WeChat / QQ
            "com.tencent.xin":             "weixin://",
            "com.tencent.mqq":             "mqq://",
            // Messaging
            "net.whatsapp.WhatsApp":       "whatsapp://",
            "org.whatsapp.WhatsApp":       "whatsapp://",
            "ph.telegra.Telegraph":        "tg://",
            "org.telegram.Telegram-iOS":   "tg://",
            "com.facebook.Messenger":      "fb-messenger://",
            "com.slack.Slack":             "slack://",
            "com.discord.Discord":         "discord://",
            "com.microsoft.teams":         "msteams://",
            "com.skype.skype":             "skype://",
            "com.viber":                   "viber://",
            "jp.naver.line":               "line://",
            "com.kakao.KakaoTalk":         "kakaotalk://",
            // Email
            "com.google.Gmail":            "googlegmail://",
            "com.microsoft.Office.Outlook": "ms-outlook://",
            // Social
            "com.atebits.Tweetie2":        "twitter://",
            "com.burbn.instagram":         "instagram://",
            "com.zhiliaoapp.musically":    "snssdk1128://",
            "com.linkedin.LinkedIn":       "linkedin://",
            "com.reddit.Reddit":           "reddit://",
            "com.ss.iphone.ugc.Aweme":     "snssdk1128://",
            "com.sina.weibo":              "sinaweibo://",
            "com.xiaomi.mico.discover":    "xiaomidiscover://",
            // Productivity
            "com.notion.Notion":           "notion://",
            "md.obsidian":                 "obsidian://",
            "com.lark.Lark":               "lark://",
            "com.ss.iphone.lark":          "lark://",
            "com.DingTalk":                "dingtalk://",
            // Browsers
            "com.google.chrome.ios":       "googlechrome://",
            "org.mozilla.ios.Firefox":     "firefox://",
            "com.aspect-ratio.iCab-Mobile": "icabmobile://",
        ]
        return table[bundleID]
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "vowrite" else { return }
        #if DEBUG
        print("[Vowrite App] Deep link received: \(url.absoluteString)")
        #endif
        switch url.host {
        case "scenes":
            appState.settingsTarget = .scenes
            selectedTab = .settings
        case "settings":
            selectedTab = .settings
        case "setup":
            setupStep = VoiceSetup.Step.uses.rawValue
        case "activate":
            // Keyboard extension requested bg service activation
            selectedTab = .home
            if !appState.backgroundService.isActive {
                let duration = savedBGServiceDuration
                appState.backgroundService.activate(duration: duration)
                VowriteStorage.defaults.set(true, forKey: "bgServiceEnabled")
                VowriteStorage.defaults.set(duration.rawValue, forKey: "bgServiceDuration")
            }
            pendingDeepLink = "activate"
            // Try to auto-return to the host app after a brief delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                Self.returnToHostApp { [self] in
                    // Fallback: show overlay with instructions
                    withAnimation(.easeInOut(duration: 0.3)) {
                        showActivationOverlay = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                        withAnimation(.easeOut(duration: 0.5)) {
                            showActivationOverlay = false
                        }
                    }
                }
            }
        default:
            break
        }
    }
}

// MARK: - Activation Overlay

/// Full-screen overlay shown briefly after the keyboard extension activates the background service.
/// Instructs the user to tap iOS's "Back to" button to return to the previous app.
private struct ActivationOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var checkmarkScale: CGFloat = 0.3
    @State private var checkmarkOpacity: CGFloat = 0

    var body: some View {
        ZStack {
            // Semi-transparent background
            Color.black.opacity(0.85)
                .ignoresSafeArea()

            VStack(spacing: 24) {
                // Animated checkmark
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.15))
                        .frame(width: 100, height: 100)

                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.green)
                        .scaleEffect(checkmarkScale)
                        .opacity(checkmarkOpacity)
                }

                Text("Service Activated")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)

                // Return instruction
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.blue)
                        Text("Tap the back button at the top left")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    Text("to return to your keyboard")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.top, 8)
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.6)) {
                checkmarkScale = 1.0
                checkmarkOpacity = 1.0
            }
        }
    }
}

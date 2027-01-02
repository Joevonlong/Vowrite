import SwiftUI
import SwiftData
import Sparkle
import VowriteKit

@main
struct VowriteApp: App {
    @StateObject private var appState: AppState
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        // Configuration compatibility migrations must finish before AppState
        // creates services that read APIConfig.
        let upgrading = !VoiceSetup.isNewInstallation(shared: .standard, legacy: .standard)
            || !OnboardingManager.shouldOffer()
        ModeManager.seedMacScenes(in: VowriteStorage.defaults)
        MiniMaxMigration.runIfNeeded()
        MiniMaxOAuthPurge.runIfNeeded()
        APIConfigMigration.runIfNeeded()
        APIConfig.migratePresetIDs()
        KimiBaseURLRepairMigration.runIfNeeded()
        ProviderModelMigration202608.runIfNeeded()
        KeyRefresh.current.begin(upgrading: upgrading, providers: APIConfig.current.providers)
        let state = AppState()
        _appState = StateObject(wrappedValue: state)
    }

    var body: some Scene {
        MenuBarExtra {
            VowriteMenuView()
                .environmentObject(appState)
                .onAppear { appState.refreshSetup() }
        } label: {
            if appState.engine.state == .idle {
                Image(nsImage: MenuBarLogo.image)
                    .accessibilityLabel("Vowrite")
            } else {
                Image(systemName: appState.menuBarIcon)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityLabel("Vowrite")
            }
        }
        .menuBarExtraStyle(.menu)

        // F-025: Commands for the menu bar when the window is active
        .commands {
            // Vowrite menu: About
            CommandGroup(replacing: .appInfo) {
                Button(interfaceText("关于 Vowrite", "About Vowrite")) {
                    WindowHelper.openMainWindow(destination: .general, about: true)
                }
            }
            // Vowrite menu: Check for Updates
            CommandGroup(after: .appInfo) {
                Button(interfaceText("检查更新…", "Check for Updates…")) {
                    WindowHelper.openMainWindow(destination: .general, about: true)
                    appDelegate.checkForUpdates()
                }
            }
            // ⌘, opens our custom settings window
            CommandGroup(replacing: .appSettings) {
                Button(interfaceText("设置…", "Settings…")) {
                    WindowHelper.openMainWindow(destination: .general)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }

}

@MainActor
final class OnboardingPresenter: NSObject, NSWindowDelegate {
    static let shared = OnboardingPresenter()
    private var window: NSWindow?

    func present(_ appState: AppState) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let onboardingView = OnboardingView { [weak self] in
            self?.window?.close()
        }.environmentObject(appState)

        let hosting = NSHostingController(rootView: onboardingView)
        let window = NSWindow(contentViewController: hosting)
        self.window = window
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.title = interfaceText("欢迎使用 Vowrite", "Welcome to Vowrite")
        window.setContentSize(NSSize(width: 640, height: 600))
        window.styleMask = [.titled, .closable]
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        OnboardingManager.dismiss()
        window = nil
        DispatchQueue.main.async { WindowHelper.openMainWindow(destination: .overview) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let updateManager = MacUpdateManager.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        SoundFeedback.warmUp()
        // Clean up any legacy user-modified system prompt from UserDefaults
        PromptConfig.migrateLegacySystemPrompt()

        // MenuBarExtra may build its contents only when the user opens the menu.
        DispatchQueue.main.async {
            guard let state = AppStateHolder.shared, OnboardingManager.shouldOffer() else { return }
            OnboardingPresenter.shared.present(state)
        }

        // F-025: Monitor window lifecycle for activation policy switching
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeMainNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivationPolicy()
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Delay so the window has finished closing before we re-check
            DispatchQueue.main.async {
                self?.updateActivationPolicy()
            }
        }
    }

    // F-026: Public method to trigger update check
    func checkForUpdates() {
        updateManager.checkForUpdates()
    }

    // F-025: Switch activation policy based on visible windows
    private func updateActivationPolicy() {
        // Don't switch back to .accessory while WindowHelper is in the middle
        // of opening a window — the Settings window may not be visible yet.
        if WindowHelper.isOpeningWindow { return }

        let hasVisibleWindows = NSApp.windows.contains {
            $0.isVisible && $0.styleMask.contains(.titled)
        }

        if hasVisibleWindows {
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
            }
        } else {
            if NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

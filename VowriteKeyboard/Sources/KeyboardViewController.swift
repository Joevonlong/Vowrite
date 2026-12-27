import UIKit
import SwiftUI
import VowriteKit

class KeyboardViewController: UIInputViewController {
    private var keyboardState: KeyboardState!

    override func viewDidLoad() {
        super.viewDidLoad()

        // F-076: clear root background — let the system keyboard backdrop show
        // through for ONE uniform tone (matching Typeless). A custom opaque
        // fill caused a two-tone seam vs. the system dock band. Mic is handled
        // by the Info.plist declaration, not by painting over the dock.
        view.backgroundColor = .clear

        // 1. Configure shared storage
        VowriteStorage.configure(suiteName: VowriteStorage.appGroupID)

        // 2. Keyboard-first upgrades must complete the same provider-scoped,
        // journaled migration before KeyboardState reads APIConfig.
        ProviderModelMigration202608.runIfNeeded()

        // 3. Keychain migration (if needed)
        KeychainHelper.migrateToAccessGroup()

        _ = Self.sweepOnce

        // 4. Create state
        keyboardState = KeyboardState(
            inputViewController: self
        )

        // 5. SwiftUI keyboard view
        let keyboardView = KeyboardView(state: keyboardState)
        let hosting = UIHostingController(rootView: keyboardView)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        // F-076: clear hosting background (see above) — one uniform system tone.
        hosting.view.backgroundColor = .clear

        addChild(hosting)
        self.view.addSubview(hosting.view)
        hosting.didMove(toParent: self)

        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: self.view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
        ])

        // 6. Write status for Container App detection
        VowriteStorage.defaults.set(true, forKey: "keyboard_active")
        VowriteStorage.defaults.set(hasFullAccess, forKey: "keyboard_full_access")

        NotificationCenter.default.addObserver(
            self, selector: #selector(hostDidEnterBackground), name: .NSExtensionHostDidEnterBackground, object: nil
        )
    }

    /// Once per keyboard process, before it can write a recording of its own.
    private static let sweepOnce: Void = DirectAudio.sweep(FileManager.default.temporaryDirectory)

    @objc private func hostDidEnterBackground() { keyboardState.hostDidEnterBackground() }

    private var heightConstraint: NSLayoutConstraint?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if heightConstraint == nil {
            let constraint = view.heightAnchor.constraint(equalToConstant: 280)
            constraint.priority = .defaultHigh
            constraint.isActive = true
            heightConstraint = constraint
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Reload config each time keyboard appears (user may have changed settings)
        keyboardState.reloadConfiguration(appearing: true)
        VowriteStorage.defaults.set(hasFullAccess, forKey: "keyboard_full_access")
        // Detect host app for return-to-app flow
        detectHostBundleID()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // The keyboard UI is going away (dismissed, or the user switched to
        // another field/app). There is no legitimate "keep recording with
        // the keyboard closed" flow, so cancel an in-flight recording rather
        // than leave the mic hot indefinitely.
        keyboardState.viewWillDisappear()
    }

    /// Detect the host app's bundle ID via private API and store it for the
    /// containing app to use when returning after activation.
    private func detectHostBundleID() {
        let sel = NSSelectorFromString("_hostBundleID")
        // Try self (UIInputViewController)
        if responds(to: sel),
           let val = perform(sel)?.takeUnretainedValue() as? String,
           !val.isEmpty, !val.hasPrefix("com.vowrite") {
            VowriteStorage.defaults.set(val, forKey: "lastHostBundleID")
            return
        }
        // Walk parent view controllers
        var vc: UIViewController? = parent
        while let p = vc {
            if p.responds(to: sel),
               let val = p.perform(sel)?.takeUnretainedValue() as? String,
               !val.isEmpty, !val.hasPrefix("com.vowrite") {
                VowriteStorage.defaults.set(val, forKey: "lastHostBundleID")
                return
            }
            vc = p.parent
        }
    }

    // Hosts differ in which of these they send when the user moves to another field.
    override func textWillChange(_ textInput: (any UITextInput)?) { hostChanged() }
    override func textDidChange(_ textInput: (any UITextInput)?) { hostChanged() }
    override func selectionWillChange(_ textInput: (any UITextInput)?) { hostChanged() }
    override func selectionDidChange(_ textInput: (any UITextInput)?) { hostChanged() }

    private func hostChanged() { keyboardState?.updateProxy(textDocumentProxy) }
}

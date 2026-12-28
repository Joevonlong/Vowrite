import VowriteKit
import SwiftUI
import AppKit
import Carbon.HIToolbox
import Combine

struct HotkeyRecorderButton: View {
    @EnvironmentObject private var appState: AppState
    let translate: Bool
    private var manager: MacHotkeyManager { appState.hotkeyManager }
    private var currentKeyCode: UInt32 { translate ? manager.translateKeyCode : manager.keyCode }
    private var currentModifiers: UInt32 { translate ? manager.translateModifiers : manager.modifiers }

    var body: some View {
        Button {
            showCapturePanel()
        } label: {
            Text(HotkeyDisplay.string(keyCode: currentKeyCode, modifiers: currentModifiers))
                .font(.system(.body, design: .monospaced, weight: .medium))
                .padding(.horizontal, VW.Spacing.xl)
                .padding(.vertical, VW.Spacing.lg)
                .frame(minWidth: 120)
                .background(VW.Colors.Surface.secondary)
                .cornerRadius(VW.Radius.control)
                .overlay(
                    RoundedRectangle(cornerRadius: VW.Radius.control)
                        .stroke(VW.Colors.Border.standard, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(interfaceText("点击更改快捷键", "Click to change shortcut"))
        .accessibilityLabel(translate
            ? interfaceText("翻译快捷键", "Translate shortcut")
            : interfaceText("听写快捷键", "Dictate shortcut"))
        .accessibilityValue(HotkeyDisplay.string(keyCode: currentKeyCode, modifiers: currentModifiers))
    }

    private func showCapturePanel() {
        let panel = HotkeyCapturePanel(translate: translate) { code, mods in
            if let conflict = manager.assign(code, mods, translate: translate) {
                showHotkeyConflictAlert(against: conflict)
            } else {
                appState.objectWillChange.send()
            }
        }
        panel.showCapture()
    }
}

// MARK: - Capture Panel (dedicated NSPanel for reliable key capture)

final class HotkeyCapturePanel: NSPanel {
    private let captureView: HotkeyCaptureView
    private static var active: HotkeyCapturePanel?
    private var keyMonitor: Any?
    private var activationObservers = Set<AnyCancellable>()

    init(translate: Bool, onComplete: @escaping (UInt32, UInt32) -> Void) {

        let viewFrame = NSRect(x: 0, y: 0, width: 440, height: 220)
        self.captureView = HotkeyCaptureView(frame: viewFrame)

        super.init(
            contentRect: viewFrame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        self.title = translate
            ? interfaceText("翻译快捷键", "Translate shortcut")
            : interfaceText("听写快捷键", "Dictate shortcut")
        let appearanceMode = AppearanceMode(rawValue: UserDefaults.standard.string(forKey: "appearanceMode") ?? "System") ?? .system
        switch appearanceMode {
        case .system: self.appearance = nil
        case .light: self.appearance = NSAppearance(named: .aqua)
        case .dark: self.appearance = NSAppearance(named: .darkAqua)
        }
        self.isFloatingPanel = true
        self.level = .modalPanel
        self.contentView = captureView
        self.isReleasedWhenClosed = false
        self.becomesKeyOnlyIfNeeded = false
        self.hidesOnDeactivate = false

        captureView.onCapture = { [weak self] code, mods in
            guard let self, self === Self.active else { return }
            self.close()
            onComplete(code, mods)
        }
        captureView.onReset = { [weak self] in
            let (code, mods) = MacHotkeyManager.defaultShortcut(translate: translate)
            self?.captureView.onCapture?(code, mods)
        }
        captureView.onCancel = { [weak self] in
            self?.close()
        }
    }

    func showCapture() {
        Self.active?.close()
        Self.active = self
        center()
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(captureView)
        // Status and hotkey capture follow the app, not this panel: any Vowrite window's keys count.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.publisher(for: name).sink { [weak self] note in
                self?.listen(note.name == NSApplication.didBecomeActiveNotification)
            }.store(in: &activationObservers)
        }
        listen(NSApp.isActive)
        // Every key sent to this app is recorded, before a field editor or input method.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self === Self.active else { return event }
            if event.type == .flagsChanged {
                self.captureView.showModifiers(event.modifierFlags)
                return event
            }
            self.captureView.keyDown(with: event)
            return nil
        }
    }

    override func close() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        activationObservers.removeAll()
        if Self.active === self {
            MacHotkeyManager.capture = nil
            Self.active = nil
        }
        super.close()
    }

    private func listen(_ appIsActive: Bool) {
        MacHotkeyManager.capture = appIsActive ? captureView.onCapture : nil
        if appIsActive { captureView.showWaiting() } else { captureView.showInterruption() }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Capture View (NSView that actually catches keyDown)

final class HotkeyCaptureView: NSView {
    var onCapture: ((UInt32, UInt32) -> Void)?
    var onCancel: (() -> Void)?
    var onReset: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let sublabel = NSTextField(labelWithString: "")
    private let currentLabel = NSTextField(labelWithString: "")
    @objc private func reset() { onReset?() }
    @objc private func cancel() { onCancel?() }

    func showWaiting() {
        currentLabel.stringValue = interfaceText("等待按键…", "Waiting for your shortcut…")
        currentLabel.textColor = .secondaryLabelColor
    }

    func showInterruption() {
        currentLabel.stringValue = interfaceText("点这里再按键", "Click here, then press your shortcut.")
        currentLabel.textColor = .secondaryLabelColor
    }

    override func mouseDown(with event: NSEvent) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
    }

    func showModifiers(_ flags: NSEvent.ModifierFlags) {
        let modifiers = carbonModifiers(flags)
        showWaiting()
        if modifiers != 0 { currentLabel.stringValue = HotkeyDisplay.modifierString(modifiers) }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true

        // Main instruction
        label.stringValue = interfaceText("按下新的组合", "Press your shortcut now")
        label.font = .systemFont(ofSize: 20, weight: .semibold)
        label.alignment = .center
        label.isEditable = false
        label.isBezeled = false
        label.drawsBackground = false
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        // Sub instruction
        sublabel.stringValue = interfaceText(
            "请加上 ⌘、⌥ 或 ⌃。按 Esc 取消。\n没有反应？macOS 或其他应用可能已占用这个组合。",
            "Include ⌘, ⌥ or ⌃. Press Esc to cancel.\nNo response? macOS or another app may use these keys.")
        sublabel.lineBreakMode = .byWordWrapping
        sublabel.font = .systemFont(ofSize: 14)
        sublabel.textColor = .secondaryLabelColor
        sublabel.alignment = .center
        sublabel.maximumNumberOfLines = 3
        sublabel.isEditable = false
        sublabel.isBezeled = false
        sublabel.drawsBackground = false
        sublabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sublabel)

        // Waiting indicator
        showWaiting()
        currentLabel.font = .systemFont(ofSize: 14, weight: .medium)
        currentLabel.alignment = .center
        currentLabel.isEditable = false
        currentLabel.isBezeled = false
        currentLabel.drawsBackground = false
        currentLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(currentLabel)

        let actions = NSStackView(views: [
            NSButton(title: interfaceText("恢复默认", "Restore default"), target: self, action: #selector(reset)),
            NSButton(title: interfaceText("取消", "Cancel"), target: self, action: #selector(cancel))
        ])
        actions.translatesAutoresizingMaskIntoConstraints = false
        addSubview(actions)
        NSLayoutConstraint.activate([
            actions.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            actions.centerXAnchor.constraint(equalTo: centerXAnchor),
            sublabel.widthAnchor.constraint(equalTo: widthAnchor, constant: -32),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),

            currentLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            currentLabel.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 16),

            sublabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            sublabel.topAnchor.constraint(equalTo: currentLabel.bottomAnchor, constant: 16),
            sublabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
        ])
    }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }

    override func keyDown(with event: NSEvent) {
        guard !event.isARepeat else { return }
        let code = UInt32(event.keyCode)

        // Escape = cancel
        if code == UInt32(kVK_Escape) {
            onCancel?()
            return
        }

        // Ignore modifier-only key codes
        let modifierKeys: Set<UInt16> = [54, 55, 56, 58, 59, 60, 61, 62]
        if modifierKeys.contains(event.keyCode) { return }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Must have at least one modifier
        guard flags.contains(.command) || flags.contains(.option) ||
              flags.contains(.control) else {
            currentLabel.stringValue = interfaceText("请加上 ⌘、⌥ 或 ⌃", "Include ⌘, ⌥ or ⌃")
            currentLabel.textColor = .systemRed
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, self.currentLabel.textColor == .systemRed else { return }
                self.showWaiting()
            }
            return
        }

        onCapture?(code, carbonModifiers(flags))
    }

    private func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbonMods: UInt32 = 0
        if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }
        if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
        if flags.contains(.control) { carbonMods |= UInt32(controlKey) }
        if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }

        return carbonMods
    }

    // Prevent the "bonk" system sound for unhandled keys
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown { keyDown(with: event) }
        return true
    }
}

// MARK: - Display helpers

enum HotkeyDisplay {
    static func string(keyCode: UInt32, modifiers: UInt32) -> String {
        modifierString(modifiers) + keyName(for: keyCode)
    }

    static func modifierString(_ modifiers: UInt32) -> String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        return parts.joined()
    }

    static func keyName(for keyCode: UInt32) -> String {
        let names: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
            kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
            kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
            kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
            kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8",
            kVK_ANSI_9: "9", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
            kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
            kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
            kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`"
        ]
        return names[Int(keyCode)] ?? interfaceText("键码 \(keyCode)", "Key\(keyCode)")
    }
}

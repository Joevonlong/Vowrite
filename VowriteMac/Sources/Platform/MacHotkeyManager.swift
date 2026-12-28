import Carbon.HIToolbox
import AppKit
import Combine
import VowriteKit

final class MacHotkeyManager: HotkeyProvider {
    var onToggle: (() -> Void)?
    var onModeSwitch: ((Int) -> Void)?  // F-018: mode index callback
    var onTranslateToggle: (() -> Void)?  // F-063: dedicated translate hotkey
    private var hotkeyRef: EventHotKeyRef?
    private var translateHotkeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var modeHotkeyRefs: [EventHotKeyRef] = []

    static var capture: ((UInt32, UInt32) -> Void)?
    private static var shared: MacHotkeyManager?

    // Default: Control+Shift+Space. ⌥Space collides with the Claude and ChatGPT
    // desktop apps' global shortcuts, and ⌃Space / ⌃⌥Space are macOS input-source
    // shortcuts, so none of those ever reach Vowrite.
    private static let defaultKeyCode: UInt32 = UInt32(kVK_Space)
    private static let defaultModifiers: UInt32 = UInt32(controlKey | shiftKey)

    // F-063 default: Control+Option+Shift+Space (main hotkey + ⌥).
    private static let defaultTranslateKeyCode: UInt32 = UInt32(kVK_Space)
    private static let defaultTranslateModifiers: UInt32 = UInt32(controlKey | optionKey | shiftKey)

    // UserDefaults keys
    private static let keyCodeKey = "hotkeyKeyCode"
    private static let modifiersKey = "hotkeyModifiers"
    private static let pushToTalkKey = "pushToTalkEnabled"
    private static let translateKeyCodeKey = "translateHotkeyKeyCode"        // F-063
    private static let translateModifiersKey = "translateHotkeyModifiers"    // F-063

    /// Push to Talk: hold to record, release to stop
    var pushToTalkEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.pushToTalkKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.pushToTalkKey) }
    }

    private static var storedKeyCode: UInt32 {
        // `integer(forKey:)` returns 0 both when nothing is stored and when the
        // stored value legitimately is 0 (kVK_ANSI_A). Check presence explicitly
        // so a user bound to ⌥A doesn't get reset to the Space default on relaunch.
        guard UserDefaults.standard.object(forKey: keyCodeKey) != nil else {
            return defaultKeyCode
        }
        return UInt32(UserDefaults.standard.integer(forKey: keyCodeKey))
    }

    private static var storedModifiers: UInt32 {
        let stored = UserDefaults.standard.integer(forKey: modifiersKey)
        return stored == 0 ? defaultModifiers : UInt32(stored)
    }

    /// Display string for the current dictate hotkey (e.g. "⌃⇧Space"), for UI
    /// copy that must not hard-code the default.
    static var dictateHotkeyDisplayString: String {
        HotkeyDisplay.string(keyCode: storedKeyCode, modifiers: storedModifiers)
    }

    var keyCode: UInt32 {
        get { Self.storedKeyCode }
        set { UserDefaults.standard.set(Int(newValue), forKey: Self.keyCodeKey) }
    }

    var modifiers: UInt32 {
        get { Self.storedModifiers }
        set { UserDefaults.standard.set(Int(newValue), forKey: Self.modifiersKey) }
    }

    // MARK: - F-063 Translate hotkey

    var translateKeyCode: UInt32 {
        get {
            // Same unset-vs-legitimate-zero fix as `keyCode` above.
            guard UserDefaults.standard.object(forKey: Self.translateKeyCodeKey) != nil else {
                return Self.defaultTranslateKeyCode
            }
            return UInt32(UserDefaults.standard.integer(forKey: Self.translateKeyCodeKey))
        }
        set { UserDefaults.standard.set(Int(newValue), forKey: Self.translateKeyCodeKey) }
    }

    var translateModifiers: UInt32 {
        get {
            let stored = UserDefaults.standard.integer(forKey: Self.translateModifiersKey)
            return stored == 0 ? Self.defaultTranslateModifiers : UInt32(stored)
        }
        set { UserDefaults.standard.set(Int(newValue), forKey: Self.translateModifiersKey) }
    }

    /// Returns true if the given (keyCode, modifiers) combo collides with the
    /// main dictate hotkey. Settings UI calls this to refuse conflicting
    /// translate hotkey assignments.
    func translateConflictsWithDictate(keyCode: UInt32, modifiers: UInt32) -> Bool {
        return self.keyCode == keyCode && self.modifiers == modifiers
    }

    /// Inverse check used when the user changes the main hotkey: refuse if it
    /// would collide with the translate hotkey already on file.
    func dictateConflictsWithTranslate(keyCode: UInt32, modifiers: UInt32) -> Bool {
        return self.translateKeyCode == keyCode && self.translateModifiers == modifiers
    }

    private var escapeRef: EventHotKeyRef?
    private var chordRef: EventHotKeyRef?
    private var cancelID: UInt32 = 200
    private var dictateHeld = false
    var chordRegistered: Bool { chordRef != nil }
    private var heldCancel: UInt32?
    private var requestedEscape = false
    private var suspended = Set<Notification.Name>()
    private var observers = Set<AnyCancellable>()
    private var cancelWait: (() -> Void)?

    init() {
        let workspace = NSWorkspace.shared.notificationCenter
        func watch(_ center: NotificationCenter, _ off: Notification.Name, _ on: Notification.Name) {
            for name in [off, on] {
                center.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                    guard let self else { return }
                    if name == off {
                        self.suspended.insert(off)
                        self.heldCancel = nil // key-up can be lost when the session changes
                    } else { self.suspended.remove(off) }
                    self.refreshCancellation()
                }.store(in: &observers)
            }
        }
        watch(workspace, NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification)
        watch(workspace, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)
        watch(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked"), .init("com.apple.screenIsUnlocked"))
    }

    func setCancellation(escape: Bool, handler: (() -> Void)?) -> Bool {
        requestedEscape = escape
        cancelWait = handler
        if heldCancel == nil { refreshCancellation() }
        return escapeRef != nil
    }

    /// Generation-specific Carbon IDs reject queued events from a previous wait.
    private func refreshCancellation() {
        if let escapeRef { UnregisterEventHotKey(escapeRef); self.escapeRef = nil }
        if let chordRef { UnregisterEventHotKey(chordRef); self.chordRef = nil }
        cancelID &+= 2
        guard suspended.isEmpty, cancelWait != nil else { return }
        func bind(_ modifiers: UInt32, _ id: UInt32, _ ref: inout EventHotKeyRef?) -> Bool {
            let key = EventHotKeyID(signature: 0x564F5841, id: id)
            return RegisterEventHotKey(UInt32(kVK_Escape), modifiers, key, GetApplicationEventTarget(), 0, &ref) == noErr
        }
        if !bind(UInt32(controlKey | shiftKey), cancelID, &chordRef) {
            Log.hotkey.error("Unable to register processing cancellation shortcut")
        }
        if requestedEscape { _ = bind(0, cancelID + 1, &escapeRef) }
    }

    func register() {
        MacHotkeyManager.shared = self

        if handlerRef == nil {
            var eventTypes = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
            ]
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ -> OSStatus in
                    guard let event = event else { return OSStatus(eventNotHandledErr) }
                    var hotkeyID = EventHotKeyID()
                    GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &hotkeyID)

                    let kind = Int(GetEventKind(event))

                    if kind == kEventHotKeyPressed, hotkeyID.signature == 0x564F5841,
                       let manager = MacHotkeyManager.shared, let capture = MacHotkeyManager.capture {
                        switch hotkeyID.id {
                        case 1: capture(manager.keyCode, manager.modifiers)
                        case 2: capture(manager.translateKeyCode, manager.translateModifiers)
                        case 100...108: capture(MacHotkeyManager.sceneKeys[Int(hotkeyID.id - 100)], UInt32(controlKey))
                        default: break
                        }
                        return noErr
                    }
                    if let manager = MacHotkeyManager.shared, hotkeyID.signature == 0x564F5841,
                       hotkeyID.id == manager.cancelID || hotkeyID.id == manager.cancelID + 1 {
                        if kind == kEventHotKeyPressed, manager.heldCancel == nil {
                            manager.heldCancel = hotkeyID.id
                            manager.cancelWait?()
                        } else if kind == kEventHotKeyReleased, manager.heldCancel == hotkeyID.id {
                            manager.heldCancel = nil
                            manager.refreshCancellation()
                        }
                    } else if hotkeyID.id == 1 {
                        // Main recording hotkey
                        if kind == kEventHotKeyPressed {
                            guard let manager = MacHotkeyManager.shared, !manager.dictateHeld else { return noErr }
                            manager.dictateHeld = true
                            manager.onToggle?()
                        } else if kind == kEventHotKeyReleased {
                            guard MacHotkeyManager.shared?.dictateHeld == true else { return noErr }
                            MacHotkeyManager.shared?.dictateHeld = false
                            // Push to Talk: release stops recording
                            if MacHotkeyManager.shared?.pushToTalkEnabled == true {
                                MacHotkeyManager.shared?.onPushToTalkRelease?()
                            }
                        }
                    } else if hotkeyID.id == 2 {
                        // F-063: Translate hotkey (toggle-only; release ignored in v1)
                        if kind == kEventHotKeyPressed {
                            MacHotkeyManager.shared?.onTranslateToggle?()
                        }
                    } else if hotkeyID.id >= 100 && hotkeyID.id < 110, kind == kEventHotKeyPressed {
                        // Mode switch hotkeys (⌃1 through ⌃9)
                        let modeIndex = Int(hotkeyID.id - 100)
                        MacHotkeyManager.shared?.onModeSwitch?(modeIndex)
                    }

                    return noErr
                },
                2, &eventTypes, nil, &handlerRef
            )
        }

        registerHotKey()
        registerTranslateHotKey()
        registerModeHotkeys()
    }

    /// Callback for Push to Talk release
    var onPushToTalkRelease: (() -> Void)?

    enum Conflict { case scene, dictate, translate, system }

    func assign(_ code: UInt32, _ mods: UInt32, translate: Bool) -> Conflict? {
        if mods == UInt32(controlKey), Self.sceneKeys.contains(code) { return .scene }
        if translate && translateConflictsWithDictate(keyCode: code, modifiers: mods) { return .dictate }
        if !translate && dictateConflictsWithTranslate(keyCode: code, modifiers: mods) { return .translate }
        if code == (translate ? translateKeyCode : keyCode), mods == (translate ? translateModifiers : modifiers),
           (translate ? translateHotkeyRef : hotkeyRef) != nil { return nil }

        // Keep the previous binding live until Carbon accepts its replacement.
        let id = EventHotKeyID(signature: 0x564F5841, id: translate ? 2 : 1)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(code, mods, id, GetApplicationEventTarget(), 0, &ref) == noErr,
              let ref else { return .system }
        if translate {
            unregisterTranslateHotKey()
            translateHotkeyRef = ref
            translateKeyCode = code
            translateModifiers = mods
        } else {
            unregisterHotKey()
            hotkeyRef = ref
            keyCode = code
            modifiers = mods
        }
        return nil
    }

    private func registerHotKey() {
        let hotkeyID = EventHotKeyID(signature: OSType(0x564F5841), id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, hotkeyID, GetApplicationEventTarget(), 0, &hotkeyRef)
        if status != noErr {
            Log.hotkey.error("RegisterEventHotKey failed for main hotkey (keyCode: \(self.keyCode, privacy: .public), status: \(status, privacy: .public))")
        }
    }

    private func unregisterHotKey() {
        dictateHeld = false
        if let ref = hotkeyRef {
            UnregisterEventHotKey(ref)
            hotkeyRef = nil
        }
    }

    // MARK: - F-063 Translate hotkey registration

    private func registerTranslateHotKey() {
        let hotkeyID = EventHotKeyID(signature: OSType(0x564F5841), id: 2)
        let status = RegisterEventHotKey(translateKeyCode, translateModifiers, hotkeyID, GetApplicationEventTarget(), 0, &translateHotkeyRef)
        if status != noErr {
            Log.hotkey.error("RegisterEventHotKey failed for translate hotkey (keyCode: \(self.translateKeyCode, privacy: .public), status: \(status, privacy: .public))")
        }
    }

    private func unregisterTranslateHotKey() {
        if let ref = translateHotkeyRef {
            UnregisterEventHotKey(ref)
            translateHotkeyRef = nil
        }
    }

    private static let sceneKeys: [UInt32] = [
            UInt32(kVK_ANSI_1), UInt32(kVK_ANSI_2), UInt32(kVK_ANSI_3),
            UInt32(kVK_ANSI_4), UInt32(kVK_ANSI_5), UInt32(kVK_ANSI_6),
            UInt32(kVK_ANSI_7), UInt32(kVK_ANSI_8), UInt32(kVK_ANSI_9)
        ]

    func registerModeHotkeys() {
        unregisterModeHotkeys()
        for (i, kc) in Self.sceneKeys.enumerated() {
            var ref: EventHotKeyRef?
            let hotkeyID = EventHotKeyID(signature: OSType(0x564F5841), id: UInt32(100 + i))
            let status = RegisterEventHotKey(kc, UInt32(controlKey), hotkeyID, GetApplicationEventTarget(), 0, &ref)
            if status != noErr {
                Log.hotkey.error("RegisterEventHotKey failed for mode hotkey ⌃\(i + 1, privacy: .public) (status: \(status, privacy: .public))")
            }
            if let ref = ref { modeHotkeyRefs.append(ref) }
        }
    }

    private func unregisterModeHotkeys() {
        for ref in modeHotkeyRefs {
            UnregisterEventHotKey(ref)
        }
        modeHotkeyRefs.removeAll()
    }

    func unregister() {
        heldCancel = nil
        _ = setCancellation(escape: false, handler: nil)
        unregisterHotKey()
        unregisterTranslateHotKey()
        unregisterModeHotkeys()
        if let ref = handlerRef {
            RemoveEventHandler(ref)
            handlerRef = nil
        }
    }

    deinit { unregister() }
}

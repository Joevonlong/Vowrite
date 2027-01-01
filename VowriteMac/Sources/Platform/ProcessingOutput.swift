import AppKit
import Carbon.HIToolbox
import VowriteKit

/// Never reactivate another app. Compare AX identities, not labels, text or
/// selection ranges (moving the caret in the same field is allowed).
@MainActor final class ProcessingOutput: InteractiveOutput {
    private struct Focus {
        let pid: pid_t
        let window: AXUIElement?
        let field: AXUIElement?
        init?() {
            guard let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier != getpid(), AXIsProcessTrusted() else { return nil }
            pid = app.processIdentifier
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.15)
            func focused(_ element: AXUIElement, _ name: String) -> AXUIElement? {
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
                      let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
                return unsafeDowncast(value, to: AXUIElement.self)
            }
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.15)
            // Interleave reads so a transient miss can recover without sleeping the UI thread.
            let firstWindow = focused(element, kAXFocusedWindowAttribute)
            let firstField = focused(system, kAXFocusedUIElementAttribute)
            window = firstWindow ?? focused(element, kAXFocusedWindowAttribute)
            let current = firstField ?? focused(system, kAXFocusedUIElementAttribute)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return nil }
            // Web content can be hosted out of process. Only the focused app
            // identifies a different foreground owner (e.g. Spotlight).
            if let focusedApp = focused(system, kAXFocusedApplicationAttribute) {
                var owner: pid_t = 0
                if AXUIElementGetPid(focusedApp, &owner) == .success, owner != pid { return nil }
            }
            field = current
        }
        func matches(_ other: Focus?, navigated: Bool) -> Bool {
            guard let other else { return false }
            return DictationWait.match(app: pid == other.pid, window: (window, other.window),
                                       field: (field, other.field), navigated: navigated) != .unsafe
        }
    }

    var permissionMissing: Bool { !MacPermissionManager.hasAccessibilityAccess() }
    var navigated = false
    init() {
        guard Bundle.main.bundleIdentifier != nil,
              !NSWorkspace.shared.runningApplications.contains(where: {
                  $0.processIdentifier != getpid() && $0.bundleIdentifier?.hasPrefix("com.vowrite") == true
              }) else { return }
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        for url in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? [] {
            let name = url.lastPathComponent
            guard name.hasPrefix("vowrite_"), name.hasSuffix(".m4a"),
                  let uuid = UUID(uuidString: String(name.dropFirst(8).dropLast(4))),
                  name == "vowrite_\(uuid.uuidString).m4a",
                  let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                  info.isSymbolicLink == false else { continue }
            try? fm.removeItem(at: url)
        }
    }

    private var target: Focus?
    private var pendingRestore: (count: Int, items: [NSPasteboardItem])?
    func prepareForOutput() { navigated = false; target = Focus() }
    func output(text: String) async -> Bool { insert(text, atCursor: false) }

    func insert(_ text: String, atCursor: Bool) -> Bool {
        guard let expected = atCursor ? Focus() : target,
              let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        else { return false }
        let board = NSPasteboard.general
        let count = board.changeCount
        // Two recordings can finish within the two-second restore interval.
        // Carry forward the user's clipboard, never a previous injection.
        let saved: [NSPasteboardItem]
        if let pendingRestore, pendingRestore.count == count {
            saved = pendingRestore.items
        } else {
            saved = (board.pasteboardItems ?? []).map { item in
                let copy = NSPasteboardItem()
                for type in item.types {
                    if let data = item.data(forType: type) { copy.setData(data, forType: type) }
                }
                return copy
            }
        }
        let element = CorrectionMonitor.shared.captureElement()
        guard expected.matches(Focus(), navigated: !atCursor && navigated), board.changeCount == count else { return false }
        func restore() {
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        board.clearContents()
        guard board.setString(text, forType: .string) else { restore(); return false }
        let written = board.changeCount
        pendingRestore = (written, saved)
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval
        )
        for event in [down, up] {
            event.flags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x000008)
            event.post(tap: .cgSessionEventTap)
        }
        if let element { CorrectionMonitor.shared.start(element: element, injectedText: text) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.pendingRestore?.count == written { self?.pendingRestore = nil }
            if ClipboardRestoreDecision.shouldRestore(currentChangeCount: board.changeCount, recordedChangeCount: written) { restore() }
        }
        return true
    }
}

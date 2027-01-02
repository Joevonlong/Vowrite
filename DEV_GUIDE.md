# Vowrite Development Guide

## Build on a Mac

For a read-only checkout, start in an empty parent directory.

```bash
git clone https://github.com/Joevonlong/Vowrite.git
cd Vowrite
```

To submit changes use the [fork workflow](CONTRIBUTING.md). Run each build block from the repository root. SwiftPM builds the executable without packaging an app.

```bash
cd VowriteMac
swift build
# The packaging script also uses this option. Newer SwiftPM versions warn that it is deprecated.
swift build --build-system native
```

For an interactive test, save any active session first. This command builds, embeds resources and Sparkle, signs the bundle, then restarts Vowrite.

```bash
cd VowriteMac
./build.sh
```

Check the output for missing frameworks. Copying a binary alone misses bundle resources. An ad hoc signature may invalidate Accessibility grants after a rebuild. Check [signing](ops/SIGNING.md) and re-add the app in System Settings if needed.

## Build the iPhone app and keyboard

The deployment target is iOS 17. Open `VowriteIOS/VowriteIOS.xcodeproj` in Xcode. Select your Team under **Signing & Capabilities** for both VowriteIOS and VowriteKeyboard. Use unique bundle IDs with the keyboard under the host, for example `com.example.vowrite` and `com.example.vowrite.keyboard`.

1. Choose an App Group you control. Match it in `VowriteIOS/Entitlements/VowriteIOS.entitlements`, `VowriteKeyboard/Entitlements/VowriteKeyboard.entitlements` and `VowriteStorage.appGroupID`.
2. Match both Keychain Sharing entitlements to the signed access group. In your local build, check the iOS group strings in `KeychainHelper.swift` and `OAuthTokenStore.swift` against the expanded App Identifier Prefix and group suffix. Changing the App Group alone does not change Keychain access.
3. Run the host on an iPhone, grant microphone access, then add the keyboard in **Settings → General → Keyboard → Keyboards**. Check [Full Access and data flow](SECURITY.md) before enabling network features. Test in a normal text field.

See [provider integration](docs/PROVIDER_GUIDE.md) and [testing](TESTING.md).

## Text Injection Approach (Core Feature)

### Final Approach: Clipboard + Cmd+V (Maccy Approach)

`MacTextInjector.swift` remembers the destination, checks Accessibility trust and tries to reactivate the target. It snapshots pasteboard items and restores them after two seconds only if the change count still matches. Event delivery cannot prove that the receiving app accepted the text.

**Key Parameters (Do Not Change!)**:

| Parameter | Correct Value | Incorrect Value (Previous Pitfall) |
|-----------|---------------|-------------------------------------|
| CGEventSource | `.combinedSessionState` | ~~`.hidSystemState`~~ |
| Event tap | `.cgSessionEventTap` | ~~`.cghidEventTap`~~ |
| Modifier flags | `.maskCommand \| 0x000008` | ~~Only `.maskCommand`~~ |
| Local event suppression | `setLocalEventsFilterDuringSuppressionState` | ~~None~~ |

### Core Code
```swift
let source = CGEventSource(stateID: .combinedSessionState)
source?.setLocalEventsFilterDuringSuppressionState(
    [.permitLocalMouseEvents, .permitSystemDefinedEvents],
    state: .eventSuppressionStateSuppressionInterval
)
let cmdFlag = CGEventFlags(rawValue: UInt64(CGEventFlags.maskCommand.rawValue) | 0x000008)
let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
keyDown?.flags = cmdFlag
keyUp?.flags = cmdFlag
keyDown?.post(tap: .cgSessionEventTap)
keyUp?.post(tap: .cgSessionEventTap)
```

### Previously Attempted but Unreliable Approaches

| Approach | Issue |
|----------|-------|
| AX API direct insertion (`kAXSelectedTextAttribute`) | Works for native apps, but some Electron editors may ignore it |
| `postToPid()` | Unreliable, events often fail to reach the target process |
| `.cghidEventTap` | Unreliable for cross-process on macOS 14+ |
| Unicode character-by-character input | Too slow, Chinese support uncertain |

---

## Permissions and focus

Grant Microphone for recording and Accessibility for simulated paste. Check `AXIsProcessTrusted()` in the running process. The nonactivating overlay avoids taking keyboard focus. See [indicator rendering](docs/THEME_GUIDE.md).

## Troubleshooting

### Text Cannot Be Inserted Into Target App

1. Check if `AXIsProcessTrusted()` is `true`
2. Check if the binary was replaced without re-signing
3. Check if Accessibility permissions include Vowrite
4. Check console logs: `log show --predicate 'process == "Vowrite"' --last 5m | grep TextInjector`

### Cannot Paste in Specific Apps

- Compare a native text field and an Electron editor. Try manual Cmd+V and check focus. Secure fields can reject automated input.
- Check History before trying again. Avoid sharing raw logs or clipboard content.

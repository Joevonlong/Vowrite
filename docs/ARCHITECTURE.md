# Vowrite architecture

For downloadable builds and default shortcuts see [the Mac guide](../README.md). This page describes the source tree.

The shared package has no external package dependencies. Under `VowriteKit/Sources/VowriteKit/`, follow `Audio/` for capture, `Engine/` for session state, `Services/` for requests, `Config/` for settings and `Models/` for records and scenes. Mac platform integrations live in `VowriteMac/Sources/Platform/`. See [customization](CUSTOMIZATION.md) for user controls.

## From speech to text

1. On Mac, `MacHotkeyManager` dispatches shortcuts to `AppState`. Toggle mode starts and stops a session. Hold to Talk ends it on release. The translation shortcut can finish its own session without interrupting ordinary dictation. The overlay's Finish recording control also calls `stopRecording()`.
2. [DictationEngine](../VowriteKit/Sources/VowriteKit/Engine/DictationEngine.swift) coordinates capture, processing, cancellation and output. Audio level updates drive the [recording indicator](THEME_GUIDE.md).
3. `WhisperService` selects a speech adapter using the [provider registry](PROVIDER_GUIDE.md). The selected text service can differ from the speech service. Recognition language, vocabulary hints and request formats depend on the adapter.
4. Writing modes determine how the transcript is edited. `ReplacementManager` handles substitutions. See [prompt resources](../VowriteKit/Sources/VowriteKit/Resources/README.md) for user preferences, scene rules and translation.
5. [MacTextInjector](../VowriteMac/Sources/Platform/MacTextInjector.swift) checks trust and focus before sending Cmd+V. History keeps the original and processed text. Daily totals and word frequencies have different counting windows.

## iPhone

The host app manages settings, microphone access and Picture in Picture standby. The keyboard presents recording controls and inserts text through the host field's text document proxy. Follow `KeyboardState.swift`, `PiPTrialSession.swift` and `RecordingDelivery.swift` for availability, session transitions and delivery. Shared preferences and Keychain credentials require separate entitlements. See [build instructions](../DEV_GUIDE.md).

## Failure paths

Esc can cancel recording or processing on Mac. Recognition can retry from retained audio. A failed translation waits for a decision before insertion. Check `DictationOutput.swift` for available actions and [security](../SECURITY.md) for retention, clipboard and permission boundaries. Verify these paths with [manual tests](../TESTING.md).

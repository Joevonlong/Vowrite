# Changelog — iOS

All notable iOS-relevant changes are tracked here.

The format is based on [Keep a Changelog](https://keepachangelog.com).

> **Status:** iOS does not yet have a public distribution channel. Entries
> accumulate under `[Unreleased]` until the first iOS release ships (TestFlight
> or App Store). At that point the section will be promoted to a versioned
> entry and this file will become a regular per-release changelog.
>
> See `CHANGELOG.md` for macOS releases.
> See `docs/superpowers/specs/2026-05-04-platform-release-separation-design.md`
> in the workspace repo for the routing policy.

## [Unreleased]

### Changed

- Recording retries briefly when the microphone is not ready during input changes.
- The new app icon shows a dot and a single curved stroke on white, with dark and tinted variants. The same badge identifies the app during setup and on the keyboard before Full Access is enabled.
- On an unfolded iPhone Duo in landscape, History and Settings show the list and details side by side, and Dictionary shows words alongside replacements.
- **Home** shows one square per day with today in the last square, all-time totals, words you say often and recent dictations. Totals count new dictations from the date shown, while older entries stay in History and contribute to word frequency.
- **History** groups entries by day. Open a day from Home, search original and polished text, or select several entries to delete together.
- **Settings** now has separate pages for writing scenes, writing preferences, languages, voice service, and keyboard permissions. Check microphone and Full Access status and try the keyboard in place.
- **Models and keys** opens a sheet to check and save a key, and you can test both speech recognition and polish. Custom service addresses must use HTTPS.
- **Voice service** uses Picture in Picture for standby and opens the microphone only while recording. When you turn it on, choose Always on or a 5-minute, 10-minute, 1-hour or 24-hour timer (the old 1-minute option becomes 5 minutes).
- **New voice keyboard**: tap the microphone to dictate. Hold to speak, then slide up and release to translate. Releasing in place or sliding down cancels. Slide up before speaking to start a translation recording, then tap Finish. "Recording" appears only once the microphone actually hears something.
- **New first-run setup**: follow the steps to set up a key, add the keyboard and practice dictation and translation. Groq is the suggested provider, and one key covers speech, polish and translation. Setup follows the phone's language.
- **F-092 Provider model maintenance**: Shared provider metadata now keeps saved legacy model choices recoverable while showing only documented curated model choices. OpenRouter and Sherpa STT are unavailable until their runtime contracts are validated, and DeepSeek's fresh default is `deepseek-flash`.

### Added

- Replay the setup guide from Settings → Help without changing keys, history or preferences. Close it at any step to return to Settings.

- **Recording diagnostics** now combine the app and keyboard timeline on this device. Copy up to 2,000 events from the past seven days, without speech, typed text or credentials.
- **Writing scenes on the pencil key**: X post, message, email, instructions for AI and notes, plus your own, each with a polish level (as is, light, smooth, rewrite). Existing scenes are kept. Long X posts are split into a numbered thread that you insert one post at a time.
- **Retry with the same recording**: when speech recognition or translation fails, Retry uses the recording you already made. It is kept for up to ten minutes in a protected temporary file and deleted when it is used, discarded, or you leave the keyboard.
- The keyboard tells a used-up quota from a short-term limit, and says when a key is rejected or a recording is too long.
- **Recording inside the keyboard** takes over when standby is unavailable or no sound arrives within about two seconds. Recordings stop after five minutes (three with Qwen or Doubao Speech) or when a call interrupts them.
- **F-093 Doubao Speech transcription**: iOS and the keyboard can select Doubao Speech BigASR Flash with its separate Speech console API Key. Shared transcription converts recordings to bounded 16 kHz mono WAV and uses the native Flash request contract; asynchronous standard, idle, and streaming APIs remain unavailable.

### Fixed

- On iPhone Duo, the voice keyboard keeps the microphone hint clear of the bottom keys.

- Dictation distinguishes an exhausted API quota from a temporary rate limit, and common processing errors follow the interface language.

- Deepgram handles invalid URLs and cleans up failed recordings, and iFlytek stops waiting for missing final results.
- Retrying the first sentence during setup now keeps the recording available after a failed transcription.
- A rejected Doubao Speech key now prompts you to correct it and no longer offers Save anyway.

- **Finish and cancel** now respond in the recording keyboard, including while the microphone opens. Finish keeps speech captured before the tap, even if the keyboard still says it is getting ready. A quick double tap starts just one recording.
- Polishing has an overall time limit, so a slow provider no longer leaves the keyboard waiting.

### Build

- The Xcode project no longer presets a development team. Select your own Team under Signing & Capabilities for both the VowriteIOS and VowriteKeyboard targets; if Xcode reports that the bundle identifier is unavailable, change `com.vowrite.ios` and `com.vowrite.ios.keyboard` to identifiers you own and keep the keyboard ID as a child of the app ID.

### Reliability

- The keyboard no longer skips polish silently when its own memory is high.
- Short replies such as "OK" or "谢谢" are kept when the recording carries at least 0.3 seconds of sound.
- Polish output is cleaned of echoed markers, stock opening lines and wrapping quotes; cut-off or empty answers fall back with a notice. Replacements no longer stack, and private snippets are not sent to the model as vocabulary.

- Keyboard translations use the selected target and never substitute the original transcript on failure. Retries and input changes discard stale results. History and totals update only after the keyboard requests insertion, which does not guarantee that the host kept the text.
- The keyboard always shows its own next-keyboard key, so you can switch away on devices without a system one. Recording no longer stops because an app changes a field's identifier or a storage call misreports a failure, and any recording you did not cancel yourself now ends with a short reason and code. The reason stays until you dismiss it, and shows again if the keyboard was closed in the meantime.
- When the keyboard cannot tell whether an empty text field is still the one you started in, it keeps the finished text and shows "Tap to insert" instead of inserting it. Closing the keyboard, discarding, starting a new recording or waiting four minutes drops the text.
- The next-keyboard key now also appears while recording and processing. A touch the system interrupts no longer leaves the microphone or the bottom row stuck.

- Pending keyboard history remains available until import/save completes and duplicate imports are deduplicated. Expired OAuth falls back to the regular provider endpoint, and unavailable Sherpa download controls stay hidden until runtime support is ready.
- Switching an iOS provider now resets its endpoint to that provider's registry URL, so a new provider key cannot be sent to a previous provider's custom host. Saved unavailable and legacy model choices remain visible as saved selections until changed.

### Added

- **F-082 Model catalog refresh + new providers**: The iOS Settings provider/model pickers gain the same 2026-07 refresh as macOS — Claude Sonnet 5, GPT-5.6, Gemini 3.x, Qwen 3.7, GLM-5.2, MiniMax M3, Doubao Seed 2.1 — plus new providers xAI (Grok), Cerebras (free tier), and Baidu Qianfan, and OpenRouter speech-to-text. All shared-catalog changes (thinking pre-disabled, retired IDs removed) apply identically to the keyboard's dictation pipeline.
- **F-077 Command template library**: The Modes section gains a "From Template" entry offering the same 15 built-in command templates as macOS, pre-filling the Mode editor. Note: iOS cannot capture the host app's selected text today, so selection-based commands only reach full value on macOS until Speak-to-Edit lands (I-030).

- **F-079 Language region variants**: Language pickers in Settings, Personalization, and the Mode editor gain a second-level region choice (中文 简体/繁體台灣/繁體香港, English US/UK/AU, Español, Português, Français variants), matching macOS. Traditional-Chinese variants bias recognition and polish output accordingly.

- **F-080 Personalization visibility**: Personalization gains a Learning section mirroring macOS — learned-rule/vocabulary counts, the three most recent learned corrections, the learning master toggle, and Clear Learned Data. Counts are per-device; auto-learning itself currently runs on macOS only (corrections learned there don't sync to iOS).

- **F-078 Markdown output style**: The shared style catalog gains a built-in "Markdown" output style (GitHub-flavored: headings, lists, bold, inline code, fenced code blocks from spoken cues). It appears automatically in the iOS style picker and the keyboard picks it up like any other style.

- **Voice/Keyboard Mode Toggle (F-075)**: A two-segment pill toggle in the top-right corner of the keyboard extension switches between voice dictation and a full custom QWERTY keyboard. Voice mode preserves all existing behavior (dictation, translation, long-press chip selection). Keyboard mode supports letters, numbers, and symbols with shift/caps-lock state, continuous delete, and a globe key in the bottom row for input method switching. The delete button is relocated to a new bottom row (voice idle state) alongside a return key, preserving the full long-press bulk-delete behavior (F-067).

- **F-074 Vocabulary CSV import/export**: Personalization → Personal Vocabulary now has Import (↓) and Export (↑) toolbar buttons in the section header. Exported files share the same single-column CSV format as macOS, so vocabulary maintained on either platform round-trips cleanly. Imported words sync to the iOS keyboard extension via the existing App Group reload path — no app restart required.

### Changed

- **F-091 Open Design interface refresh**: A new Home layout brings voice service controls, existing usage statistics, scene selection, and recent expressions together. Settings separates models, API keys, and language/feedback; Personalization groups vocabulary and corrections in a dedicated page. History, result details, onboarding, and editors share adaptive surfaces, clearer hierarchy, and readable native controls.
- **F-091 Voice keyboard presentation**: The keyboard keeps its transparent system background while adopting an adaptive inverted recording control, a visible scene picker, recording duration, and an `Aa` letter-keyboard switch. Backspace moves beside the scene controls with its existing hold/slide deletion gestures intact; the centered Return row also exposes text editing actions. Existing recording, translation, cancellation, provider configuration, storage, and cross-app output behavior are retained.

- **F-072 Polish output style is more assertive (Typeless-inspired)**: The shared polish prompt now treats your dictation as a rough draft. Output is more concise and structured — short paragraphs by default, bullets when you enumerate two or more items, the main point surfaced first when you buried it. Mixed-language preservation (中英混合) is unchanged. If you want a near-passthrough record, the iOS keyboard's Dictation mode disables polish entirely.

### Performance

- **F-073 Polish skips reasoning on thinking-by-default models**: Same shared improvement as macOS — polish requests to reasoning models (DeepSeek V4-pro, Qwen 3.5/3.6, GPT-5.5, Gemini 2.5, Kimi K2.6, Doubao thinking, GLM-5 family, MiniMax M2/M2.5/M2.7, etc.) skip chain-of-thought, typically saving 5–30 seconds per polish on the iOS keyboard.

### Fixed

- **F-084 Model request compatibility**: The iOS app and keyboard now apply the shared provider-scoped model safeguards and run the same locked, journaled migration even when the keyboard launches first, while preserving provider-less Mode overrides.

- **Stored DeepSeek legacy aliases migrate automatically before the upstream shutdown**: same one-time migration as macOS (`deepseek-chat` / `deepseek-reasoner` → `deepseek-v4-flash`, upstream sunset 2026-07-24), registered in the iOS app entry point so keyboard dictation keeps working without touching settings.
- **A failed AI polish or translation now shows a warning banner instead of silently typing the raw transcript**: If the polish/translate provider fails (e.g. an API key with no remaining credit), the keyboard still inserts the raw transcription as a fallback — but previously gave zero indication, so a "translation" that was actually the untranslated original looked like a success. The keyboard now shows a transient orange banner ("润色失败，已输入原文" / "翻译失败，已输入原文") for ~3 seconds after inserting the fallback text. Distinct from the red error state, which still means nothing was inserted. The failure is also logged visibly (os.Logger) instead of a debug-only print.

- **Stale dictation can no longer be typed into the wrong app**: the keyboard and the background recording service now tag every recording with a session id. Dismissing the keyboard while a dictation is finishing (or failing) up used to leave that result sitting around; the next time you tapped the mic, the very first status check could catch the *old* result and paste it into whatever app you'd since switched to, while silently dropping the new recording. Mismatched sessions are now discarded instead of inserted. Dismissing the keyboard while actively recording also stops the microphone immediately instead of leaving it running in the background.

- **Keyboard UI matches the Typeless reference layout, with full light/dark adaptation**: Voice mode now shows a compact dark "换行" pill plus a rounded-rect delete key (no more edge-to-edge white bar); keyboard mode gives the return key a prominent inverted accent treatment, trims the space bar, and adds the `拼` input-method hint. The record pill and return key now use an inverting accent (white-on-dark in dark mode, black-on-white in light mode) so no element is ever an invisible white-on-white or black-on-black; all key fills and text ride the system gray/label ramp and follow the system appearance. Keys adopt a softer continuous-corner squircle. (Previously the record pill and return key were hardcoded dark and went unreadable in light mode.)

- **Voice-mode "换行" is now truly centered under the mic**: it is a fixed-width pill horizontally centered on screen so it lines up with the record pill directly above it, with the delete key pinned independently to the right. (Previously it was an HStack centered as a group, which pushed 换行 left-of-center — matching the Typeless reference, 换行 must be screen-centered and delete must not shift it.)

- **System dictation microphone hidden (F-076)**: the bottom-right system dictation mic is suppressed by declaring the keyboard multilingual + ASCII-capable in `Info.plist` (`PrimaryLanguage = mul`, `IsASCIICapable = YES`) — the same approach Typeless uses; iOS then renders only the next-keyboard globe in its system dock, no dictation mic. The keyboard backdrop stays clear so the system keyboard backdrop shows through as **one uniform tone edge-to-edge** (no custom opaque override, no two-tone seam), and the keyboard draws **no globe of its own** (the system dock already provides one — drawing our own duplicated it). A build-time guard (`ops/scripts/test.sh`) fails the suite if the plist declaration is reverted. Note: changing `Info.plist` extension attributes requires removing and re-adding the keyboard in iOS Settings for the change to take effect.

- **Translate-mode override no longer leaks into the next dictation**: if the recording file failed to open right after starting a one-shot translate recording, the one-shot Mode override wasn't cleared, so the *next* plain dictation could silently run as a translation. That failure path now clears the override, matching every other recording exit.

- **Background recording now defaults to a 5-minute session on first activation, not an indefinite one**: a first-time user (or a fresh install) previously got an "Always on" mic session because the unset duration preference and the explicit "Always" duration shared the same stored value (0). Users who have explicitly chosen "Always" keep that setting.

- **Keyboard no longer hangs forever if Vowrite is killed in the background**: if the main app process dies while a dictation is recording or processing, the keyboard now detects the lost service heartbeat and shows "Vowrite stopped in background" instead of freezing on the recording/processing screen indefinitely.

- **API keys save once you're done typing, not on every keystroke**: Settings no longer writes a partial key to Keychain on each character typed or pasted. Keys now save when you submit, move to another field, or leave the Settings screen.

### Removed

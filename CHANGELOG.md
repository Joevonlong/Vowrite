# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com),
and this project uses [4-segment versioning](ops/VERSIONING.md) (`MAJOR.MINOR.PATCH.BUILD`).

## [Unreleased]

### Important

- **Vowrite for Mac now uses Developer ID signing and Apple notarization.** When upgrading from any earlier version, re-enter your API keys or sign in again once. Allow Microphone and Accessibility access again if macOS asks. Your settings and history are preserved.
- If you see **Update Error** on your first attempt to update from beta.3, choose **Check for Updates** again or download the update from [Releases](https://github.com/Joevonlong/Vowrite/releases).
- If the Dock still shows the old icon, quit Vowrite, remove its icon from the Dock, then reopen Vowrite from Applications.
- If you use Vowrite 0.2.3.0 or earlier, download and install this update manually once from the [Releases page](https://github.com/Joevonlong/Vowrite/releases).

### Added

- Choose As is, Light, Smooth, or Rewrite for each Mac writing scene. Existing scenes keep their current prompts until you choose a level.
- **Home** shows daily activity with today in the last square, totals, frequently used words and recent dictations. Counting starts on the date shown, and earlier history stays available for search and word frequency analysis.
- **History** groups dictations by day and lets you search original and polished text or delete several entries at once.
- **Cancel while processing**: Esc now cancels transcription, polish or translation as well as recording. Vowrite takes over Esc only while it is working and returns it afterwards.
- If a translation fails, Vowrite pastes nothing by itself and offers two buttons: Retry, and Insert original.
- A "Groq only" preset covers speech and polish with one key.
- **F-094 Built-in Voice Bar effects**: General settings now offer the original 80 Open Design effects alongside all five existing recording indicators. The selected effect responds to live microphone level and recording state inside the same compact Voice Bar, while keeping the native timer, session badge, and recording controls.

### Changed

- Model and key settings now refresh key status immediately after saving or deleting a provider key.
- New Mac installations start Chat at Light and Clean, Email, Note and Code Comment at Smooth. Command keeps its template variables. Existing scenes keep their previous behavior.

- First launch now opens setup directly.
- Improved Mac keyboard navigation, microphone status, onboarding, settings and recording overlay clarity.
- General settings can reopen the first-run guide; the Chinese interface now includes the missing scene names and recording overlay text.
- **Navigation and setup** now use a redesigned sidebar, menu bar controls and first-run guide. Settings are organized by task, and Dictionary brings vocabulary and replacements together.
- **Custom services** let you save a key offline, even before you finish entering the URL and model. A rejected key must be corrected before saving.

- The app and installer now show a dark dot and a single curved dark stroke on white. The idle menu bar uses an adaptive monochrome version at 16 points. Recording, processing, and error indicators retain their existing status symbols.
- Reduced the classic recording bar's compact and normal sizes, including its controls and waveform. All five indicator styles remain available in General settings, with bar size alongside the style picker; changing either immediately updates an active overlay without moving its bottom-center anchor.
- **New default hotkeys**: Dictation now defaults to ⌃⇧Space and Translate to ⌃⌥⇧Space. The previous ⌥Space default collided with the Claude and ChatGPT desktop apps, so Vowrite never received it. Hotkeys you have customized are kept; you can rebind either one in Settings → Recording → Keyboard Shortcuts.

### Fixed

- Dictation distinguishes an exhausted API quota from a temporary rate limit, and common processing errors follow the interface language.
- The Cancel button follows the Mac app’s language when deleting keys or plans and clearing learned replacements or writing preferences.

- Change or reset either Mac shortcut in Recording settings, or change Dictate during setup. The recorder explains unavailable shortcuts and keeps the previous binding on conflict.

- Press Translate again to finish translating, or release it in Hold to Talk mode. Holding a shortcut no longer triggers repeated actions.

- Deepgram handles invalid URLs and cleans up failed recordings, and iFlytek stops waiting for missing final results.
- Deepgram now allows up to three minutes for long recordings.
- Transcription retries now use the original recording even if a failed request removed its upload. Short replies can still be checked against the audio.
- Mac transcription requests through the OpenAI-compatible audio endpoint now allow up to three minutes for long recordings.

- If Keychain cannot save a refreshed ChatGPT login, keep it in memory, show a warning and retry saving on the next credential check.

- Hide internal CADefaultDeviceAggregate inputs in the menu and microphone settings. User-created aggregate inputs remain available.

- Starting without a microphone now shows a message, so you can reconnect and try again without restarting. If the microphone disconnects while recording, Vowrite transcribes what it captured and lets you know.
- **Microphone selection now controls recording**: If the selected microphone is unplugged or unavailable, Vowrite uses the system default and reports the fallback in the menu. The microphone list can also switch back to System default.
- **ChatGPT sign-in and hotkey conflicts are safer**: If a refreshed ChatGPT sign-in can’t be saved, Vowrite keeps the existing one. When a shortcut conflicts with another shortcut, Vowrite explains the conflict and keeps the existing shortcut.
- A rejected Doubao Speech key now prompts you to correct it and no longer offers Save anyway.

- Vowrite checks that the field you started in still has focus before pasting, as far as macOS reports it. If focus moved, nothing is pasted and you can insert the text at the cursor or copy it.
- Polishing has an overall time limit, including with Claude and backup providers.
- **Cleaner polish output**: Echoed transcript markers, stock opening lines and quotes or code fences wrapped around the whole answer are removed. An answer cut off at the model's output limit, or left empty, now falls back with the usual failure notice instead of being pasted.
- A replacement whose new text contains its trigger (such as "AI" → "AI assistant") no longer stacks. Snippets holding addresses, links, long numbers or long text are no longer sent to the model as vocabulary.
- **Accessibility-aware text delivery**: When macOS Accessibility permission is missing for the running Vowrite build, dictation now stays recoverable in History and reports paste failure instead of silently claiming that a blocked Cmd+V succeeded.

## [0.2.3.0] — 2026-09-19

### Changed

- **F-091 Unified interface refresh**: The main window, overview, history, settings, onboarding, and status menu now use adaptive light and dark surfaces with clearer navigation. Five recording indicators and the compact voice capsule make recording state easier to read while voice controls, scenes, history, and API settings remain easier to scan.
- **F-092 Provider and resource maintenance**: Settings now present curated, capability-appropriate provider and model choices while retaining saved legacy choices for recovery. Packaged builds use their bundled provider and prompt resources, and OpenAI, Qwen, and other shared request paths follow their documented contracts. OpenRouter and Sherpa speech-to-text remain unavailable until their runtime contracts are validated.

### Added

- **F-093 Doubao Speech transcription**: You can select the dedicated BigASR Flash recording-file service with a separate Doubao Speech console API Key. Vowrite converts recordings to bounded 16 kHz mono WAV and uses the native request contract. Standard asynchronous, idle, and streaming services stay unavailable because they require different workflows. Local contract tests do not validate account access, quota, or live recognition quality.

### Fixed

- **Scene editor no longer renames the main window**: Closing New Scene or Edit Scene now restores the main window title instead of leaving it as the sheet title.
- **Reliable provider configuration**: Expired OAuth falls back to the configured provider endpoint, and unavailable provider selections stay visible with an explanation instead of silently changing.
- **F-084 Model request compatibility**: Corrected invalid catalog parameters and retired tier-agnostic rows, added provider-scoped fallbacks, and safely migrates provider-qualified saved selections without rewriting provider-less Mode overrides. Claude speculative polish uses its native Messages API path.

## [0.2.2.0] — 2026-07-17

### Added

- **F-082 Model catalog refresh (2026-07) + three new providers**: Model pickers now offer each provider's newest generation — Claude Sonnet 5 (new Claude default), GPT-5.6 (luna/sol), Gemini 3.5 Flash + 3.1 Flash-Lite, Qwen 3.7, GLM-5.2, MiniMax M3, Doubao Seed 2.1 — with reasoning/thinking pre-disabled wherever the provider allows it, so polish stays fast. Three new polish providers join: xAI (Grok 4.3/4.5), Cerebras (free tier, ~3000 tok/s — the fastest polish backend available), and Baidu Qianfan (ERNIE 4.5 Turbo). OpenRouter can now also be used for speech-to-text (hosted Whisper large-v3 at aggregator pricing, plus Qwen3-ASR with strong Chinese support). Retired upstream IDs were removed — most notably DeepSeek's legacy `deepseek-chat` / `deepseek-reasoner` aliases, which DeepSeek shuts down on 2026-07-24: if one is still selected in your settings, re-pick a DeepSeek V4 model.
- **F-077 Command template library**: Creating a Mode no longer starts from a blank prompt — a new "From Template…" option in Personalization offers 15 built-in commands (Improve Writing, Fix Grammar, Make Professional/Casual/Confident/Friendly, Make Longer/Shorter, Simplify, Paraphrase, TL;DR, Summarize in 3 Bullets, Find Action Items, Pros & Cons, Explain Like I'm 5). Each operates on your selected text, with what you speak as extra guidance; the picked template pre-fills the normal Mode editor, so the result is a regular Mode you can rename, edit, and bind to ⌃1–9.
- **F-081 Per-app auto Mode**: Settings → Personalization → Per-App Modes lets you map apps to Modes (e.g. Mail → Email, VS Code → Code) — when you start dictating, the mapped Mode is applied for that session automatically, shown as a badge on the recording overlay. Off by default, and your manual choices always win: explicitly switching Modes pins your pick, translation hotkey sessions are never affected, and the global current Mode is never silently changed. Add mappings by picking from running apps or entering a bundle ID.
- **F-079 Language region variants**: Language pickers (default language, translation source/target, per-Mode) now offer a second-level region choice — 中文 简体/繁體（台灣）/繁體（香港）, English US/UK/AU, Español ES/MX, Português BR/PT, Français FR/CA. Picking 繁體 biases speech recognition toward Traditional characters and instructs the AI polish/translation to use that region's conventions (e.g. British spelling, Taiwan Traditional Chinese). Existing settings are untouched; leaving the region as default behaves exactly as before.
- **F-080 Personalization is now visible and controllable**: Settings → Personalization gains a Learning section showing what Vowrite has learned from your corrections — learned-rule and vocabulary counts plus the three most recent learned corrections (e.g. "语音识别 → Vowrite"). A master toggle turns auto-learning off entirely (replacing the old General → "Auto-learn corrections" toggle — same setting, new home), and "Clear Learned Data" deletes everything learned (your manually created rules are never touched). Learned corrections are now stored as full replacement rules, so they're applied to future dictations, not just used as recognition hints.
- **F-078 Markdown output style**: A new built-in "Markdown" output style produces GitHub-flavored Markdown — spoken structure cues become real syntax (named sections → headings, enumerations → lists, emphasis → bold, commands/filenames → inline code, spoken code → fenced blocks with a language tag). Short unstructured dictation stays a plain paragraph; headings are never invented. Pick it like any other style, per Mode or globally.
- **F-074 Vocabulary CSV import/export**: Personal vocabulary now has Import / Export buttons in the Vocabulary settings page. Export produces a single-column CSV (one word per line, sorted alphabetically, UTF-8 with BOM for Excel compatibility); import accepts the same format and skips blank lines and `#`-prefixed comments. Round-trips through Excel without corruption. Imports dedupe automatically against your existing list and surface a brief `Imported N, skipped M duplicates` status.

### Changed

- **F-072 Polish output style is more assertive (Typeless-inspired)**: The default polish prompt now treats your dictation as a rough draft to be edited, not a transcript to preserve. Output is more concise and structured — short paragraphs by default, bullets when you enumerate two or more items, the main point surfaced first when you buried it. Language preservation across mixed-language speech (e.g. 中英混合) is unchanged. If you prefer a near-passthrough record of what you said, switch to `Dictation` mode (Cmd+1).

### Fixed

- **Stored DeepSeek legacy aliases migrate automatically before the upstream shutdown**: DeepSeek retires `deepseek-chat` / `deepseek-reasoner` on 2026-07-24. A one-time migration rewrites any stored alias to `deepseek-v4-flash` — in the split polish config, per-mode model overrides, and saved API presets — and the fresh-install default was updated, so dictation keeps working through the sunset without touching settings.
- **Polish no longer waits on hidden "thinking" with several providers**: DeepSeek V4 Flash (the DeepSeek default) was running with chain-of-thought enabled — DeepSeek's documented default — adding seconds of latency to every polish; it is now explicitly disabled. MiniMax M2.x models turn out to ignore the thinking-off parameter upstream (officially documented), so those entries are now labeled honestly and MiniMax M3 — the only MiniMax model that can skip thinking — is the new MiniMax default. Zhipu GLM-4.6 and Doubao Seed entries also gained explicit thinking-off parameters, and Claude Sonnet 5 / Opus 4.8 requests omit `temperature` (those models reject non-default values outright).
- **A failed AI polish or translation is now clearly announced instead of silently pasting the raw transcript**: If the polish/translate provider fails (expired key, no credit, network error), Vowrite still outputs the raw transcription as a fallback — but previously it played the *success* sound and gave no indication anything went wrong (only a translation failure left a note buried in the menu-bar dropdown). Now any polish or translation failure plays the error sound and shows a visible toast ("润色失败，已输出原文" / "翻译失败，已输出原文"), so you always know when what you got was the unpolished transcript.
- **Text injection no longer destroys your clipboard's images, files, or rich text**: Pasting the transcribed/polished text at your cursor used to save only the clipboard's plain-text string before overwriting it — anything else you had copied (an image, a file, rich formatting) was silently lost forever once the dictation finished pasting. The full clipboard — every item, with all of its original data types — is now snapshotted and restored after the paste completes. The restore is also now guarded against a race: if you copy something new while the paste is still in flight, Vowrite detects that and leaves your new clipboard content alone instead of clobbering it a couple seconds later.
- **A failed paste now shows an error instead of silently doing nothing**: If Vowrite couldn't confirm your previous app regained focus, it would abort the paste to avoid typing into the wrong window — correctly — but gave no indication anything had gone wrong, so a dictation could just vanish with no output and no error. This now surfaces a clear "粘贴失败，请手动复制文本" error, and the transcribed text stays available in the app (Last Result / History) for a manual copy.
- **A failed audio write no longer produces a silent, unexplained empty recording**: If the audio engine failed to write a buffer to the temporary recording file (e.g. disk full), that failure was previously swallowed entirely — you'd get a truncated/empty recording with no error message. Write failures are now tracked and surfaced as a distinct "录音写入失败，请重试" error when you stop recording, instead of silently sending a broken file to transcription.
- **OAuth sign-in no longer silently drops on a transient server hiccup**: A background token refresh (Kimi Code or OpenAI Codex OAuth) used to delete your stored credentials on ANY failure to parse the response — including a temporary 500 error or an HTML error page from a proxy — forcing a full re-sign-in for something that would have worked on retry. The token is now only deleted when the server explicitly reports the refresh token itself as invalid/expired/revoked; anything else is treated as transient and retried next cycle.
- **Recording no longer stalls up to a minute waiting on a hung OAuth token refresh**: The 3-second timeout that's supposed to bound the pre-recording credential refresh wasn't actually enforced — a slow/hung refresh request could stall the start of recording for up to 60 seconds (the network default). The wait is now genuinely capped at 3 seconds; the refresh keeps running in the background afterward so the token is still up to date for next time. OAuth refresh requests also now carry a 15-second network timeout instead of the unbounded default.
- **Kimi Code sign-out no longer leaves API-key requests routed to the coding-plan endpoint**: Saving settings while signed into Kimi Code (OAuth) could persist the session-scoped coding endpoint (`api.kimi.com/coding/v1`) as your regular STT/Polish base URL. After signing out, plain API-key requests kept hitting that endpoint and were rejected with a 403. Settings writes now always store the plain configured URL; a one-time repair also resets any base URL already corrupted by this bug back to the provider's default.
- **Reasoning-model thinking no longer leaks into polished text**: When polishing with a reasoning model (e.g. DeepSeek-R1), the model's internal chain-of-thought could occasionally appear in your output. Two cases the previous filter missed are now stripped: output that begins with reasoning followed only by a closing `</think>` tag — a known DeepSeek-R1 chat-template behaviour where the opening tag is dropped — and tags emitted in uppercase. Polished output stays clean across providers — including the live streaming preview, which previously flashed the raw `<think>` reasoning token-by-token before the final text was cleaned.
- **No more crash on a malformed custom endpoint URL**: If a custom base URL was malformed — for example a pasted address with a stray space inside the host — the app could crash while building the request. It now surfaces a clear "Invalid … URL" error instead, so a typo in settings never takes the app down. Covers the polish path and the OpenAI-compatible and Qwen (DashScope) speech-to-text paths. A trailing slash on a custom base URL (e.g. `…/v1/`) is also normalized away, so request endpoints no longer end up with a double slash that some servers reject.
- **Punctuation-only noise no longer dictated**: On silence or background noise, speech-to-text sometimes emits a punctuation- or symbol-only fragment (e.g. `!!!` or `。。`). The hallucination filter now drops these, alongside the existing "Thank you for watching" / `[BLANK_AUDIO]` filtering. Real speech in any language (including digits and CJK) is untouched.
- **Recording temp files always cleaned up**: A failed transcription (network error, oversized file, bad endpoint) no longer leaves the temporary audio recording behind in the system temp directory — cleanup now runs on every path, not just on success.
- **Excel/Windows vocabulary CSV import now works**: Importing a vocabulary CSV saved by Excel (or any Windows editor that uses CRLF line endings) previously collapsed every line into one giant entry, because the CRLF pair wasn't recognized as a line break. Line endings are now normalized, so CRLF, LF, and old-Mac CR files all import correctly — matching the Excel-friendly BOM the export already wrote.
- **OAuth sign-in is more reliable**: Token-exchange request bodies now percent-encode their values, so an authorization code containing a character like `+` (which some providers emit) is no longer corrupted in transit and rejected. Applies to the OpenAI Codex and Google sign-in flows; the Kimi flow (already correct) was consolidated onto the same shared, unit-tested encoder.
- **Custom hotkey bound to the "A" key no longer resets to the default on relaunch**: The Dictate and Translate hotkey settings stored "no shortcut set" the same way as "bound to the A key," so relaunching the app silently reverted a shortcut like ⌥A back to the ⌥Space default. Your assigned shortcut is now preserved correctly, including A.
- **"Launch at login" toggle now reflects reality**: The setting previously always showed off on launch regardless of the actual state, and a failure to enable/disable it (e.g. a system permission issue) was silently swallowed. The toggle now loads the real status on open, and any failure reverts the toggle and shows a brief inline error explaining what went wrong.
- **Paste-target activation permission prompt no longer silently denied**: macOS requires an Automation usage description for Vowrite's fallback app-activation step (used when the primary activation path fails before pasting). Without it, the system auto-denied the request instead of asking you. The app now declares this permission properly.
- **Personalization page showed the wrong shortcut for scene switching**: The tip under Scenes said "⌘1–⌘9"; scene-switch shortcuts actually use Control, so it now correctly reads "⌃1–⌃9" (matching the Keyboard Shortcuts page).
- **Keychain save failures and model download failures no longer silent**: Saving or clearing a provider API key in Settings or during onboarding could fail (e.g. Keychain access denied) with no indication anything went wrong. The existing "Keys saved" confirmation now shows a red "Couldn't save to Keychain" variant on failure instead of quietly discarding the result. Likewise, downloading or deleting an offline Sherpa speech model now shows an inline error message on the row if it fails, instead of failing silently.

### Performance

- **F-073 Polish skips reasoning on thinking-by-default models**: Reasoning models (DeepSeek V4-pro, Qwen 3.5/3.6, GPT-5.5, Gemini 2.5, Kimi K2.6, Doubao thinking, GLM-5/4.7-flash/4.5-air, MiniMax M2/M2.5/M2.7, Together hybrid, SiliconFlow GLM/Qwen3, Groq qwen3-32b, Cerebras GLM, OpenRouter routed) now skip chain-of-thought during polish. Polish is a 200–500 token short task that doesn't benefit from reasoning, so this typically saves 5–30 seconds per polish call with no loss of output quality. The toggle is per-model and lives entirely in `providers.json` — no UI, no settings to fiddle with. Models that can't disable thinking (Kimi `k2-thinking-turbo`, Groq `gpt-oss-*`) now show `(thinking on, slower)` in their picker description so the trade-off is visible when you choose them.
- **Recording overlay does dramatically less work per frame**: The floating recording indicator was rebuilding and reassigning its entire SwiftUI view on every 20 Hz audio-level tick, even though the view already observes those changes reactively — that manual rebuild is now gone. The History list no longer allocates a new `DateFormatter` per row on every redraw. The menu bar's microphone submenu no longer re-enumerates audio hardware on every unrelated menu bar refresh — only when the submenu is actually opened. The waveform in the overlay now drives its 60 Hz animation and its target refresh off a single timer instead of two. No visible change to how recording, processing, history, or the menu bar look or behave.

## [0.2.1.2] — 2026-05-04

### Added

- **F-070 iOS keyboard zone-based long-press mode picker**: Long-press on the keyboard mic pill now reveals a zone-based selection layout (matching the mockup) instead of the dual-arc menu. Slide into a zone and release to commit; layout is overlap-free and easier to discover.
- **F-071 Polish prompt externalization + user-prompt edit-lock hardening**: Base polish prompts moved out of `PromptConfig` into external resource files for easier iteration without recompiling. User-prompt editing is now locked while a recording is in flight to prevent the prompt from changing mid-pipeline.

### Fixed

- **Translate banner overlap (recording circle)**: The translate banner no longer overlaps the recording circle glow on the keyboard.
- **Keyboard translate banner locale + hint overlap**: Translate banner now respects the user's locale and no longer overlaps the hint label.
- **Long-press mode picker gesture**: "松开以取消" no longer overlaps the gesture target; gesture handling tightened.
- **iOS keyboard silent reset**: When no speech is detected, the keyboard silently resets to standby instead of surfacing a confusing error state.

## [0.2.1.1] — 2026-05-02

### Added

- **VowriteKitTests target**: First automated test target. Six XCTest files covering `Mode` Codable roundtrip + F-063 backward-compat decode, `ModeConfig` field mapping and `withStyleOverride` behaviour, `OutputStyle` Codable roundtrip, `ReplacementRule` Codable roundtrip + ID uniqueness, builtin data integrity (Clean mode UUID stability, builtin shortcut index uniqueness, `OutputStyle.noneId` resolution), and the empty-rules early-return path of `ReplacementManager.apply`. `ops/scripts/test.sh` now invokes `swift test` between the Kit build and the Mac build.

### Changed

- **WindowHelper**: dropped redundant `openSettings()` / `openHistory()` wrappers that only delegated to `openMainWindow()`. Five call sites (`VowriteApp` Settings command, `MenuBarView` History/Settings buttons, `VowriteMenuView` Settings/History entries) now call `openMainWindow()` directly.

### Fixed

- **ModelContainer init failure no longer crashes the app**: `AppState.init` on Mac and iOS now falls back to an in-memory store and surfaces a "history temporarily unavailable" banner in `HistoryView` instead of `fatalError`. iOS banner additionally calls out that keyboard extension records are also affected because the keyboard extension reads the App Group SwiftData store directly.
- **About page shows the real app icon** instead of the SF Symbol `mic.circle.fill` placeholder. Pulled directly from `NSApp.applicationIconImage` so it always matches the bundled `AppIcon.icns`. `build.sh` icon regeneration logic also tightened: `.icns` is now rebuilt whenever `Resources/AppIcon-source.png` is newer than the existing `.icns` (previously only ran on first generation), so brand refreshes propagate without a manual clean.

### Removed

- **MiniMax OAuth flow**: removed `MiniMaxOAuthService`, `MiniMaxOAuthCard`, and the `minimax_intl`/`minimax_cn` cases in `OAuthRefreshManager.performRefresh`. `clientID` was never obtained from MiniMax developer support, so the flow was never functional. `MiniMaxOAuthCard` was also a 100% orphan (zero instantiation sites). `PresentationContextBridge` was extracted to its own file because `OpenAICodexOAuthService` still uses it. New `MiniMaxOAuthPurge.runIfNeeded()` one-shot clears stale OAuth tokens and `auth.method.minimax_*` keys on next launch.

## [0.2.1.0] — 2026-05-02

### Added — Translation Suite

- **F-063 Translate Mode (macOS)**: Dedicated global hotkey (default `⇧⌥ Space`) starts a translation recording without disturbing the user's current Mode. New `Mode.isTranslation` / `Mode.targetLanguage` fields with custom `Codable` decoding for backward compatibility. `DictationEngine.sessionModeOverride` injects an isolated Translate Mode for the single recording. Translation prompt replaces the polish prompt (`PromptConfig.translationSystemPrompt`); fallback emits the source transcript with a warning if translation fails. Settings shows a second hotkey row with conflict validation, the Mode editor lays out dynamically based on Translate vs Dictation, and the recording overlay shows a target-language badge.
- **F-064 iOS Translation Parity**: `VowriteKeyboard` long-press on the mic pill reveals a dual-arc menu (Dictate / Translate); slide-up to choose, release to commit. Translation recordings show a "Translating to {target}" banner across the keyboard top. `BackgroundRecordingIPC.sessionModeOverrideId` mirrors macOS; `BackgroundRecordingService.effectiveModeConfig` is wired through 14 lifecycle points so the override survives across IPC boundaries. iOS `ModeEditorSheet` mirrors macOS layout (Mode Type toggle, Source/Target Language pickers, collapsible Advanced systemPrompt).
- **F-066 Translation Language Quick Settings**: New "Translation" section in macOS `GeneralPage` and iOS `SettingsView` exposes Source / Target Language pickers bound directly to the built-in Translate mode (`Mode.language` / `Mode.targetLanguage`). No new UserDefaults key — single source of truth shared with the Mode editor and the translation pipeline.
- **F-067 iOS Keyboard Bulk Delete**: TopBar delete key long-press (0.4s) opens a dark popup beneath the button. Dragging onto the popup escalates tier (word → line → paragraph → all) using accumulated dwell time; `TimelineView` updates the label live. Release commits the batch by re-scanning `documentContextBeforeInput` for the appropriate boundary and calling `deleteBackward` per grapheme. Tier transitions emit a selection haptic; commit emits a success haptic. Reuses the F-064 `DragGesture(0)` + `DispatchWorkItem` + named coordinate-space skeleton.

### Added — Website

- **Dedicated Translation feature page** (`docs/translate.html`): Full-page explainer covering the multilingual recognition + translation flow — hero with rotating live translation demo, end-to-end pipeline diagram, dual-trigger explanation (Mac hotkey + iOS arc menu), Source/Target quick-settings showcase, language matrix, real-world use cases, and a comparison vs Apple Translate / Google Translate / DeepL Voice. Top nav gains a "Translate" entry across all pages. Index page Features grid adds a 🌐 Translation card linking to the new page. Full EN / ZH / DE i18n coverage.

## [0.2.0.1] — 2026-05-01

### Added — Local & Customization

- **F-048 Sherpa local ASR (scaffold + Settings UI)**: `SherpaSTTAdapter`, `SherpaModelManager`, `SherpaEngine` C wrapper, 3 model definitions, macOS + iOS Local Models settings panel, tar.bz2 download/extract. Full runtime still pending sherpa-onnx XCFramework.
- **F-051 Text Replacement & Correction**: `ReplacementManager` with trigger→replacement rules, Chinese/English flex pattern matching, dual-position replacement (post-STT + post-LLM), LLM vocabulary injection, macOS and iOS UI.
- **F-052 Recording Indicator (3 new presets)**: Ripple Ring / Spectrum Arc / Minimal Dot — 5 themes total including Classic Bar and Orb Pulse.
- **F-053 Auto-learn Vocabulary**: DictationEngine extracts hotwords after recording and writes them to VocabularyManager.
- **F-054 Correction Monitor**: Detects Cmd+Z undo and records the correction into DictationRecord.
- **F-055 Long-text optimization**: 16kHz mono audio upload, SpeculativePolish SSE streaming with `onPartial` callback, STT 60s timeout for long sessions.
- **F-056 User docs**: `docs/CUSTOMIZATION.md`, `docs/PROVIDER_GUIDE.md`, `docs/THEME_GUIDE.md`; README adds Customization section.
- **F-057 iOS keyboard UI redesign**: 3-state UI (idle / recording / processing), SwiftUI Link for iOS 18 keyboard activation, URL Scheme auto-return to host app, ActivationOverlay fallback.

### Added — OAuth (macOS only)

- **F-058 Provider OAuth infrastructure**: Shared `PKCEHelper` / `OAuthTokenStore` / `OAuthRefreshManager` / `CredentialManager` + MiniMax Coding Plan login + 4-state Settings UI on macOS.
- **F-059 OpenAI Codex OAuth**: `OpenAICodexOAuthService` (PKCE S256) + ChatGPT Plus/Pro subscription login.
- **F-060 Kimi Code OAuth**: `KimiCodeOAuthService` (RFC 8628 Device Flow) + Device Flow Sheet UI + transparent base URL switching.

### Changed

- **F-062 Provider catalog refresh**: 19 providers reviewed, 14 updated. `providers.json` schema bumped v1 → v2. Fixes: MiniMax baseURL `api.minimax.chat` → `api.minimax.io` (old domain dead); Volcengine model ID format (`.` → `-`) and removal of fictional `2-0-mini`/`lite` IDs; Groq `qwen-qwq-32b` retired; Kimi standardized on `kimi-k2.6` (dot-form ID). Additions: DeepSeek V4-flash/V4-pro, GPT-5.4-mini/5.5/5.4-nano, Claude 4-6/4-7/haiku-4-5, Gemini 2.5-pro/flash-lite, Doubao Seed 1.6/1.8/2.0-pro, Kimi K2.6, MiniMax M2.7, Qwen 3.6 series, GLM-4.6/5/5.1. Volcengine STT temporarily disabled (`capabilities.stt = false`) pending F-063.

### Fixed

- **macOS 26 SIGSEGV crash on AVAudioFile create**: F-055's 16kHz forced installTap format triggered a system-frame SIGSEGV on macOS 26. Reverted to native input format; also fixed `onPartial` `@Published` data race (commit `2201409`).
- **BUG-010: OAuth credentials wired into request paths**: F-058/F-059/F-060 OAuth tokens were stored but never used by polish/STT call sites. `APIEndpointConfiguration.key` / `resolvedBaseURL` / `hasKey` switched to OAuth-aware fields; new `resolvedModel` rewrites Kimi → `kimi-for-coding` on coding-plan paths; Kimi coding-plan User-Agent + `X-Msh-*` headers now injected (commit `627eaa5`).
- **BUG-012: macOS post-paste path hardening**: `CorrectionMonitor.captureElement` now guards AX `CFTypeRef` with `CFGetTypeID` instead of force-cast (avoids trap on Electron/Catalyst hosts); `showToast` `NSPanel` styleMask gains `.borderless` for macOS 26 stricter validation (commit `c316482`).
- **deepseek-v4 model ID correction**: F-062 introduced a non-existent bare `deepseek-v4` ID (404 on call). Removed; `deepseek-v4-flash` and `deepseek-v4-pro` retained (commit `75a9ff7`).
- **iOS keyboard fixes**: System light/dark appearance now followed; broken suspend trick replaced with activation overlay; IPC first-tap race condition gets a grace period; mic tap with empty config no longer crashes.
- **iOS build warnings**: Deprecated API and actor isolation warnings cleared.

### Removed

- **iOS OAuth UI**: F-058/F-059/F-060 OAuth ships macOS-only; iOS-side OAuth Card views were not shipped (commit `5619912`).

## [0.2.0.0] — 2026-03-29

### Added

**STT Providers (4 new):**
- **STT Adapter Architecture** (F-039): `STTAdapter` protocol with OpenAI, Volcengine, and Qwen adapters — WhisperService refactored from monolithic service to pluggable router.
- **Deepgram STT** (F-040): Nova-3 and Nova-2 models with native Deepgram protocol (Token auth + raw binary upload), 36+ language support.
- **Sherpa Offline ASR** (F-048): Scaffold with `SherpaSTTAdapter`, `SherpaModelManager`, and 3 model definitions — pending sherpa-onnx XCFramework integration for fully offline speech recognition.
- **iFlytek STT** (F-049): WebSocket streaming with HMAC-SHA256 authentication, PCM 16kHz framed upload, 23 Chinese dialect support.

**Polish Providers (4 new):**
- **Gemini Polish** (F-043): Google Gemini integration with gemini-2.0-flash default and 3 preset models.
- **Claude Polish** (F-044): Anthropic native Messages API with SSE streaming and x-api-key authentication.
- **Zhipu GLM Polish** (F-047): glm-4-flash default with 3 preset models, OpenAI-compatible API.
- **MLX Server** (F-050): Local inference via oMLX/mlx-lm/vllm-mlx on localhost:8010/v1 — no API key required, 4 preset models with RAM usage hints.

**Core Capabilities (5 new):**
- **Provider Registry** (F-041): `providers.json` + `ProviderDefinition` + `ProviderRegistry` — adding a new provider is now a JSON edit. APIProvider reduced from 329 to 135 lines.
- **Prompt Context Variables** (F-045): `{selected}` and `{clipboard}` placeholders in prompts with AX API 200ms timeout protection, plus built-in Command mode.
- **Think Tag Cleanup** (F-046): `strippingThinkTags()` String extension — automatically removes `<think>...</think>` blocks from LLM output.
- **Text Replacement & Dictionary Correction** (F-051): `ReplacementManager` with trigger→replacement rules, flex pattern matching for Chinese/English, dual-position replacement (post-STT + post-LLM), LLM vocabulary injection, macOS and iOS UI.
- **Auto Dictionary Learning** (F-053): macOS only — paste-then-AX two-snapshot comparison detects user corrections and auto-adds them to Replacement dictionary with Toast notification.

**Speed:**
- **Speculative LLM** (F-033): Pre-warms HTTP connections during recording and pre-builds STT requests — saves ~200–500ms per dictation cycle.
- **ASR Hotword Boosting** (F-034): Tag cloud UI (`WrappingHStack`) for managing hotwords, single/batch add, 8 seed examples on first install.

**UI/UX (5 new):**
- **Scene Management UI** (F-029 Phase 2): Card grid layout with edit sheet and full CRUD for managing scenes.
- **Sound Feedback System** (F-035): Pure-code WAV generation for start/success/error sounds, `warmUp()` preload, and General settings toggle.
- **Design Tokens** (F-036): `VW` enum with `Spacing`, `Radius`, `Anim`, and `Colors` — migrated SettingsComponents and RecordingOverlay.
- **Recording Indicator Engine** (F-052): Orb Pulse breathing light orb with declarative SwiftUI animation.
- **Enhanced Overview** (F-038): 2×2 stats grid with time saved and words-per-minute metrics.

**Platform:**
- **Multi-platform architecture**: Refactored into VowriteKit (shared core) + VowriteMac + VowriteIOS — all three targets build independently.
- **iOS Keyboard Extension** (F-032): Complete keyboard extension with voice input, mode/style switching, and text insertion via `textDocumentProxy`.
- **iOS Container App**: Dashboard, Settings, Personalization, History, Onboarding, and Keyboard Setup Guide views.
- **iOS Parity**: F-029, F-033, F-035, F-038, F-045 ported to iOS keyboard extension.
- **Settings Reorganization** (F-037): Sidebar expanded from 6 to 7 pages (Overview, General, History, API Keys, Models, Personalization, About).
- **Volcengine & Qwen providers** (F-038): Full STT + Polish support with KeyVault integration.

### Changed
- **WhisperService** refactored from monolithic service to adapter-based router pattern (F-039).
- **APIProvider** reduced from 329 to 135 lines via `providers.json` data-driven registry (F-041).
- **README** updated for multi-platform architecture and 15+ providers.

### Removed
- **VowriteApp (legacy) deleted**: All 38 Swift files (6795 lines) fully superseded by VowriteKit (37 files) + VowriteMac (24 files). VowriteKit also added 12 new files (Protocols, DictationEngine, IPC, etc.) that VowriteApp never had. Freed ~370MB including build cache.
- **ops scripts migrated**: `clean.sh`, `beta-build.sh`, `test.sh` now reference VowriteKit/VowriteMac instead of VowriteApp.

### Fixed
- Rebuilt iOS xcodeproj (resolved ID conflicts and missing build phases).
- Restored Sparkle auto-update toggle in macOS Settings after refactor.
- Fixed iOS voice input (`AVAudioRecorder.record()` returning false).
- Fixed iOS input UI — empty input handling, duplicate bottom bar, setting button active/inactive states.
- Fixed keyboard extension compile errors and Xcode build errors.

## [0.1.9.2] — 2026-03-25

### Fixed
- **Sparkle auto-update toggle**: Fixed "Automatic Updates" toggle not responding in About page — `MacUpdateManager` refactored to `ObservableObject` with Combine KVO bindings for proper SwiftUI reactivity.
- **Updater not starting**: Changed `startingUpdater: false` → `true` so Sparkle performs background update checks on app launch.
- **"Check Now" button**: Now disables during an active check to prevent duplicate requests.

### Added
- **Auto-update infrastructure complete** (F-026): EdDSA-signed appcast.xml with v0.1.9.1 entry, enabling end-to-end Sparkle updates via GitHub Releases + GitHub Pages.
- **release.sh automation**: Automatic EdDSA DMG signing, appcast.xml generation, CFBundleVersion auto-increment, and interactive GitHub Release creation.

## [0.1.9.1] — 2026-03-24

### Added
- **New Providers** (F-030): Added SiliconFlow, Kimi, and MiniMax support:
  - **SiliconFlow (硅基流动)** — STT (SenseVoice) + Polish (Qwen/DeepSeek/GLM)
  - **Kimi (月之暗面)** — Polish only (kimi-k2.5, moonshot series)
  - **MiniMax** — Polish only (MiniMax-Text-02)
- **SiliconFlow + Kimi preset**: One-click setup with SiliconFlow SenseVoice STT + Kimi kimi-k2.5 Polish.
- Model descriptions for all new provider models in the settings UI.

### Changed
- **Provider header logic centralized**: Extracted provider-specific HTTP headers into `APIProvider.applyHeaders(to:)` — cleaner code, easier to extend.
- Added `isOpenAICompatible` marker on `APIProvider` for future non-OpenAI protocol support.

### Removed
- **F-031 (Provider Protocol Abstraction) cancelled**: After evaluation, all current and planned providers use OpenAI-compatible APIs. Protocol abstraction is over-engineering at this stage — will be introduced when a non-OpenAI protocol (e.g. 讯飞 WebSocket) is actually needed.

## [0.1.9.0] — 2026-03-18

### Added
- **Key Vault** (F-028): API keys are now stored per-provider in macOS Keychain. Enter once, reuse everywhere — no more duplicate key entries for STT and Polish.
- **Unified Split Config** (F-028): STT and Polish always have independent provider/model selection. Removed the confusing "single provider" vs "dual provider" toggle.
- **API Presets** (F-028): 3 built-in presets (⭐ Recommended: Groq STT + DeepSeek Polish, OpenAI All-in-One, Local Ollama) for one-click API setup.
- **Personalization Quick Presets** (F-029): 5 preference presets (Business, Casual, Academic, Creative, Technical) that fill your custom prompt with one click.
- **Save/Edit/Lock for Preferences** (F-029): Your custom preferences now have clear save/edit/lock states — no more wondering if changes took effect.
- **"How it works" guide** (F-029): Inline explanation of how preferences and modes work together.

### Changed
- **Settings UI redesign** (F-029): Card-based sections, adaptive layout, improved dark/light mode support.
- **Onboarding updated** for new API config flow.

### Removed
- **Scene system removed** (F-029): Output Scene was redundant with the Mode system. Replaced by Quick Presets for preferences + Mode for output formatting.
- **DualAPIConfig removed** (F-028): Superseded by the cleaner Unified Split Config.
- **Old SettingsView removed**: Replaced by integrated MainWindowView settings pages.

## [0.1.8.3] — 2026-03-15

### Fixed
- **Custom model picker**: Selecting "Custom..." in model pickers now correctly shows a text input field. Previously the picker would revert selection due to a missing tag binding.

## [0.1.8.2] — 2026-03-15

### Fixed
- **Settings window not opening**: Clicking "Settings..." in the menu bar now reliably opens the settings window. Replaced unreliable `showSettingsWindow:` selector with direct `NSWindow` creation, fixing a race condition where the activation policy check would hide the window before it appeared.

## [0.1.8.1] — 2026-03-15

### Added
- **F-024**: Stable code signing with self-signed certificate + dedicated keychain (permissions persist across updates)
- **F-025**: macOS standard menu bar when Settings window is open + sidebar navigation redesign
- **F-027**: STT model expansion — gpt-4o-transcribe support, Groq as default STT, DeepSeek as default polish
- **Ollama**: Local LLM provider support for AI polish (on-device processing)

### Changed
- Default STT provider changed to Groq (faster, free tier)
- Default AI polish provider changed to DeepSeek (cost-effective)
- Model config UX improvements for STT provider selection

### Partial
- **F-026**: Sparkle auto-update framework integrated (code + UI ready, EdDSA key + appcast.xml pending)

## [0.1.8.0] — 2026-03-13

### Added
- **F-002**: Output Style templates system — customizable text formatting presets (formal, casual, bullet points, etc.)

### Fixed
- Prevent AI polish from responding conversationally to transcripts (treats all input as text to polish, not questions to answer)

## [0.1.7.2] — 2026-03-12

### Fixed
- **App launch failure**: Code signing now includes entitlements (microphone, network access) — fixes "network error" on all API calls
- **Long recordings timeout**: STT timeout 60s→180s, AI polish timeout 30s→120s — long dictations no longer fail
- **Misleading error messages**: Show actual error instead of generic "network error" for all failure types
- **STT provider check**: Warn before recording if provider doesn't support Whisper API (e.g. OpenRouter, DeepSeek)

### Added
- **Install script in DMG**: Double-click `Install Vowrite.command` to auto-quit → replace → relaunch (no need to manually quit first)
- **Applications symlink in DMG**: Standard macOS drag-to-install experience
- **25MB file size check**: Clear error message when recording exceeds Whisper API limit
- **Self-signed certificate support**: `release.sh` auto-detects "Vowrite Developer" cert for consistent signing identity
- **Standardized release pipeline**: `scripts/release.sh` — one-command build, sign, package, tag, push, GitHub Release

### Changed
- Release DMG now contains: `Vowrite.app` + `Applications` shortcut + `Install Vowrite.command`
- Error messages show specific failure reason (404, timeout, quota, invalid key, etc.)

## [0.1.7.1] — 2026-03-11

### Added
- **Smart formatting**: AI automatically adapts output format based on content structure — lists become bullet points, steps become numbered lists, casual speech stays as paragraphs
- **Language picker in Settings**: Language selection now accessible in the main Settings page (was previously missing from new UI)
- Warning displayed when a specific language is selected, recommending Auto-detect for multilingual users

### Fixed
- **System prompt protection**: System prompt is now read-only and hidden from user UI — prevents accidental deletion of core rules (language preservation, dictation behavior)
- **Chinese→English translation bug**: Fixed issue where speaking Chinese would output English text, caused by:
  - Language setting missing from new Settings UI (couldn't change back after onboarding)
  - Conflicting language rule in AI polish pipeline removed
- Legacy user-modified system prompts cleaned from UserDefaults on app launch

### Changed
- System prompt enhanced with smart formatting rules and stronger language preservation (final reminder pattern)
- AI polish language handling now solely controlled by system prompt (removed redundant inline rule from AIPolishService)

## [0.1.7.0] — 2026-03-11

### Added
- **F-001**: Stronger multilingual preservation in AI polish prompt (Chinese + English mixed text)
- **F-005**: Scene-aware smart formatting with 6 presets (email, code, chat, etc.)
- **F-010**: System prompt & user prompt configuration in Settings UI
- **F-011**: Multi-provider API configuration enhancement (easier setup for 6+ providers)
- **F-013**: Language settings with global default and Whisper API integration
- **F-014**: Personal dictionary for improved speech recognition (custom vocabulary)
- **F-016**: Input modes (Dictation / AI Polish / Translation)
- **F-017**: First-launch onboarding flow
- **F-018**: Redesigned recording overlay with mode indicator
- **F-019**: Quick settings panel accessible from menu bar
- **F-022**: About page with version info and links
- Sidebar navigation for Settings: Account / Settings / Personalization / About
- Account page redesign: card-based login UX, API key inline setup

### Changed
- Settings UI completely redesigned with sidebar navigation
- System prompt hidden from user settings (enforced internally)
- Model selection enforced via dropdown (no free-text input)

### Fixed
- Version display now uses compiled `AppVersion.current` (fixes SwiftPM builds)
- Google Sign-In session retention fix
- JSON-LD version corrected, Twitter Card upgraded to `summary_large_image`

### Removed
- F-020 file transcription (reverted — not ready for release)
- Google Sign-In UI temporarily hidden (pending backend OAuth)

## [0.1.6.0] — 2026-02-28

### Fixed
- Text injection engine rewritten using Maccy-proven paste approach (combinedSessionState + cgSessionEventTap)
- Fixed text insertion in Electron apps (Discord, VS Code, Slack)
- Fixed version number inconsistency across all UI locations

### Added
- ESC key to cancel recording instantly
- History view redesign: single-column scrollable layout with time display and date grouping
- Waveform animation: 13 bars, bell-curve distribution, 60fps smooth rendering
- DEV_GUIDE.md with build/deploy/troubleshooting documentation
- All version displays now read from Bundle.main (single source of truth)

### Changed
- Recording overlay: more compact design with proportional buttons
- Audio level detection: binary voice-activity mode for clearer visual feedback

## [0.1.5.0] — 2026-02-28

### Added
- German README (`README_DE.md`)
- Language switcher in all README files (EN/CN/DE)
- GitHub badges (version, downloads, license, stars, platform, Swift)

### Changed
- Restructured version line — all development consolidated under v0.1.x.x
- Adopted 4-segment versioning (MAJOR.MINOR.PATCH.BUILD) across the project
- Translated all documentation and scripts to English
- Redesigned README to match top-tier open source standards
- Updated Info.plist, SettingsView, and all ops docs to new version format
- Replaced `RELEASE_NOTES.md` with `CHANGELOG.md` (Keep a Changelog standard)
- Release script now validates 4-segment version format

### Removed
- Legacy `VoxaApp/` directory
- Old release DMGs (Voxa-v0.2, v0.3, v0.4)

## [0.1.4.0] — 2026-02-26

### Changed
- **Rebranded** Voxa → Vowrite (all code, docs, config)
- Bundle Identifier: `com.voxa.app` → `com.vowrite.app`
- Migrated to new GitHub repository

### ⚠️ Upgrade Notes
- Re-add Vowrite in System Settings → Accessibility (Bundle ID changed)
- Re-enter API keys in settings (Keychain item name changed)

## [0.1.3.0] — 2026-02-23

### Added
- ESC to cancel recording instantly
- Developer guide (`DEV_GUIDE.md`)

### Fixed
- Rewrote text injection engine (based on Maccy's proven paste approach)
- Fixed text insertion in Discord, VS Code, and other Electron apps
- Fixed target app activation timing issues

### Changed
- Waveform animation redesign: 13 bars, bell-curve distribution, 60fps rendering
- Recording overlay layout: more compact, larger buttons, centered waveform
- Audio level detection changed to binary mode (above noise floor = sound)
- Simplified injection from multi-fallback to single reliable clipboard+Cmd+V approach

## [0.1.2.0] — 2026-02-23

### Added
- Official app icon (waveform ring + text cursor, coral-pink to amber-orange gradient)
- Icon automation script (`scripts/generate-icon.sh`)
- Icon guide (`docs/APP_ICON_GUIDE.md`)

### Changed
- Build script auto-detects new icon and converts
- Added `CFBundleIconFile` to Info.plist

## [0.1.1.0] — 2026-02-22

### Changed
- All debug logs wrapped with `#if DEBUG` for release builds
- User-facing error messages rewritten for clarity

## [0.1.0.0] — 2026-02-20

### Added
- Voice-to-text via OpenAI Whisper API (Chinese, English, mixed)
- AI text polishing via GPT (filler word removal, grammar, punctuation)
- Smart cursor injection (clipboard paste or Unicode fallback)
- macOS menu bar app with floating recording overlay + waveform animation
- Customizable global hotkey (default: `⌥ Space`)
- Multi-provider support (OpenAI, OpenRouter, Groq, Together AI, DeepSeek, custom)
- Dictation history with SwiftData
- Microphone selection and Launch at Login
- API key storage via Keychain

[Unreleased]: https://github.com/Joevonlong/Vowrite/compare/v0.2.3.0...HEAD
[0.2.3.0]: https://github.com/Joevonlong/Vowrite/compare/v0.2.2.0...v0.2.3.0
[0.2.2.0]: https://github.com/Joevonlong/Vowrite/compare/v0.2.1.2...v0.2.2.0
[0.2.1.2]: https://github.com/Joevonlong/Vowrite/compare/v0.2.1.1...v0.2.1.2
[0.2.1.1]: https://github.com/Joevonlong/Vowrite/compare/v0.2.1.0...v0.2.1.1
[0.2.1.0]: https://github.com/Joevonlong/Vowrite/compare/v0.2.0.1...v0.2.1.0
[0.2.0.1]: https://github.com/Joevonlong/Vowrite/compare/v0.2.0.0...v0.2.0.1
[0.2.0.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.9.2...v0.2.0.0
[0.1.9.2]: https://github.com/Joevonlong/Vowrite/compare/v0.1.9.1...v0.1.9.2
[0.1.9.1]: https://github.com/Joevonlong/Vowrite/compare/v0.1.9.0...v0.1.9.1
[0.1.9.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.8.3...v0.1.9.0
[0.1.8.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.7.2...v0.1.8.0
[0.1.7.2]: https://github.com/Joevonlong/Vowrite/compare/v0.1.7.1...v0.1.7.2
[0.1.7.1]: https://github.com/Joevonlong/Vowrite/compare/v0.1.7.0...v0.1.7.1
[0.1.7.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.6.0...v0.1.7.0
[0.1.6.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.5.0...v0.1.6.0
[0.1.5.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.4.0...v0.1.5.0
[0.1.4.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.3.0...v0.1.4.0
[0.1.3.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.2.0...v0.1.3.0
[0.1.2.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.1.0...v0.1.2.0
[0.1.1.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.0.0...v0.1.1.0
[0.1.0.0]: https://github.com/Joevonlong/Vowrite/releases/tag/v0.1.0.0

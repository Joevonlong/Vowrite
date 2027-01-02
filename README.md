<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/reverse.svg">
    <img src="docs/brand/wordmark.svg" alt="Vowrite" width="260">
  </picture>
</h1>

[English](README.md) · [中文](README_CN.md) · [Deutsch](README_DE.md)

Vowrite is a menu bar app for people who prefer speaking to typing on a Mac. Dictate a reply, draft an email or translate a sentence at the cursor. Vowrite is free and open source. Download it for Mac or build the iPhone app and keyboard yourself.

[![Vowrite menu bar demo](docs/media/H-01/H-01.readme.webp)](https://vowrite.com)

## Install on macOS 14 or later

Both downloads require a Mac with Apple silicon.

Download the **v0.2.3.0** DMG from [Releases](https://github.com/Joevonlong/Vowrite/releases), open it and drag Vowrite to Applications. To try **v0.3.0.0-beta.3**, choose the entry marked **Pre-release**.

Vowrite is signed with a self-signed certificate and is not notarized by Apple. On macOS 14, right-click the app and choose **Open** the first time. On macOS 15 and later, right-click → Open no longer bypasses Gatekeeper: open the app once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. After that it launches normally.

**Upgrade note:** the beta is signed with a new code-signing identity and a new Sparkle update key. Vowrite 0.2.3.0 and earlier cannot update to it automatically — download it once manually from the Releases page. macOS will then ask again for Microphone and Accessibility permission. Later updates install automatically.

## Your first dictation

Choose a speech service in Settings and add its key if required. Choose a text model for editing or translation. Grant Microphone and Accessibility access. Click in a text field, press Dictate, speak and press Dictate again.

| Mac | Dictate | Translate |
|---|---|---|
| v0.2.3.0 | `⌥Space` | `⌥⇧Space` |
| v0.3.0.0-beta.3 | `⌃⇧Space` | `⌃⌥⇧Space` |

In both downloads, press **Dictate** to finish either recording in toggle mode. Change shortcuts in **Settings → General → Keyboard Shortcuts**. The beta keeps saved shortcuts and adds Voice Bar effects.

## What you can do

- Switch between plain dictation and writing modes such as Chat, Email and Note. Translate speech into your chosen language.
- Add names to your vocabulary and replacement rules for recurring mistakes. Find past dictations in History.
- Choose speech and text services separately. Cloud services receive the audio or text they process and may charge for use. See [privacy and security](SECURITY.md) (in Chinese).

For speech recognition, options include OpenAI, Groq and Deepgram. For editing, try OpenAI, DeepSeek, Claude or Gemini. See the [provider guide](docs/PROVIDER_GUIDE.md).

## Next release · Mac source only

Choose **As is**, **Light**, **Smooth** or **Rewrite** for each writing scene. Existing prompts stay in place until you select a level. Home shows daily activity, totals, frequent words and recent dictations. Dictionary brings vocabulary and replacements together.

Press Translate again to finish. In Hold to Talk mode, release either shortcut. Change shortcuts in **Settings → Recording → Keyboard Shortcuts**. Esc cancels processing. If translation fails, choose Retry or Insert original.

## iPhone · build from source

The app and keyboard are not on the App Store. [Build both targets in Xcode](DEV_GUIDE.md). Tap the microphone, speak and tap **Finish**. For translation, hold while speaking, slide up and release. Release in place to cancel. Tap the pencil to record with the current scene or the scene name to choose another. For troubleshooting, open **Settings → Recording diagnostics**.

[Website](https://vowrite.com) · [Mac changes](CHANGELOG.md) · [iPhone changes](CHANGELOG-IOS.md) · [Contributing](CONTRIBUTING.md) · [License](LICENSE)

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/hero-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/hero-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/hero-dark.webp">
  <img src="docs/media/github/hero-light.webp" alt="Vowrite turns a spoken correction into a reply for 7:30." width="1400">
</picture>

<p align="center"><a href="https://github.com/Joevonlong/Vowrite/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/github/download-dark.webp"><img src="docs/media/github/download-light.webp" width="160" alt="Download for Mac"></picture></a> <a href="https://vowrite.com/"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/github/site-dark.webp"><img src="docs/media/github/site-light.webp" width="88" alt="Website"></picture></a></p>

<p align="center"><strong>Dictate or translate right where you type. Free and open source for Mac and iPhone.</strong></p>

<p align="center"><a href="README.md">English</a> · <a href="README_CN.md">中文</a> · <a href="README_DE.md">Deutsch</a></p>

### From speech to a draft

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/features-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/features-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/features-dark.webp">
  <img src="docs/media/github/features-light.webp" alt="Correct a time, draft an email, translate, switch scenes, choose models and save names." width="1400">
</picture>

“Seven… actually, seven thirty.” Keep the correction, draft an email or translate. Choose a writing scene, pair models and teach Vowrite names.

### Speak Chinese, reply in English

<picture>
  <source media="(max-width: 600px) and (prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/media/github/guide-mobile-dark.webp">
  <source media="(max-width: 600px) and (prefers-reduced-motion: reduce)" srcset="docs/media/github/guide-mobile-light.webp">
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/translate-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/translate-mobile-light.webp">
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/media/github/guide-dark.webp">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/github/guide-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/translate-dark.webp">
  <img src="docs/media/github/translate-light.webp" alt="Hold the mic, slide up to Translate, then release to insert English text." width="1400">
</picture>

On iPhone, hold the mic, slide up and release. Check “I’ll be home after six tomorrow” before sending.

### Choose your models

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/numbers-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/numbers-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/numbers-dark.webp">
  <img src="docs/media/github/numbers-light.webp" alt="Translation targets, cloud providers and model presets across both platforms." width="1400">
</picture>

18 target languages · 19 cloud providers · 45 presets across both platforms.

<details>
<summary><strong>Install or upgrade on Mac · API keys</strong></summary>

Apple silicon, macOS 14+. On [Releases](https://github.com/Joevonlong/Vowrite/releases), choose v0.3.0.0-beta.4 marked **Pre-release** instead of **Latest**. Open the DMG and drag Vowrite to Applications. Vowrite is signed with a Developer ID and notarized by Apple. Open it from Applications.

**All upgrades, including v0.3.0.0-beta.3** — The signature changed. Re-enter API keys or sign in again. Reauthorize Microphone and Accessibility when prompted. Only v0.2.3.0 and earlier require one manual download (new Sparkle key).

If the first update from beta.3 shows **Update Error**, choose **Check for Updates** again or download the DMG from Releases. If the Dock still shows the old icon, quit Vowrite, remove its icon from the Dock, then reopen it from Applications.

</details>

<details>
<summary><strong>Mac shortcuts and editing</strong></summary>

Allow Microphone and Accessibility. Focus a text field. Press `⌃ ⇧ Space`, speak and press again. For translation, select **Languages → Translation** and use `⌃ ⌥ ⇧ Space` instead. **Hold to talk** ends on release. Esc cancels.

[Shortcuts, scenes, history and retries](docs/voice-guide.md#en)

</details>

<details>
<summary><strong>iPhone · build and allow full access</strong></summary>

iOS 17+. [Build the app and keyboard from source in Xcode](DEV_GUIDE.md#build-the-iphone-app-and-keyboard). Allow microphone access. Add Vowrite in Settings → General → Keyboard → Keyboards. Recording requires [Allow Full Access](SECURITY.md#iphone-键盘).

Tap the mic, then **Finish**. To translate, choose **To English**. Hold the mic while you speak, then slide up and release to insert the translation. Release in place to cancel.

</details>

<details>
<summary><strong>Providers, privacy and cost</strong></summary>

Speech recognition (8 providers, 14 presets) determines input languages. Editing and translation (16 providers, 31 presets) use the transcript. Providers overlap.

Cloud services receive audio or text and may charge. [Models](https://vowrite.com/#models) · [Data flow](SECURITY.md)

</details>

[Build](DEV_GUIDE.md) · [Contribute](CONTRIBUTING.md) · [Mac changes](CHANGELOG.md) · [iPhone changes](CHANGELOG-IOS.md) · [MIT](LICENSE)

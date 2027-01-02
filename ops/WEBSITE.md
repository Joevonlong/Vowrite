# Vowrite website

GitHub Pages serves the committed files in `docs/` at https://vowrite.com/. Keep the fourth design revision approved on 2027-01-02. Edit the three language columns and templates in `scripts/website/render.cjs`. Shared metadata, download feeds and sitemap output live in `scripts/website/pages.cjs`. Run `node scripts/website/render.cjs` and commit the static output. The site and generator use no third-party runtime packages.

## Release boundary

**Keep the redesign local until the beta.4 publication push.** That push also exposes the feed and may deploy Pages before the DMG is available. Follow [the beta.4 runbook](RELEASE.md) and sync the download links only after verifying the public DMG. The examples describe the new shortcuts, recording behavior and iPhone gestures at product baseline 9341a334. The current download targets come from the public stable and beta feeds. The homepage names Mac and iOS. Only Help and Download explain that iPhone has no public download. Leave the source link available without an install button or a promised date.

On release day follow [the checklist](CHECKLIST_WEBSITE.md). The release transaction updates one feed. Its guarded commit cannot include HTML. In a separate website worktree based on that publication, run `ops/scripts/release.sh --sync-website`. This offline command reads both feeds without building, signing, tagging or publishing. A stable update refreshes the three homepages’ SoftwareApplication data and three download pages. A beta update changes only the secondary links on the three download pages. Use the enclosure URL and length in decimal MB. Never infer the public version from the development build.

Keep signing and notarization claims out of existing releases. Only after verifying the newly published package, add any verified signing and notarization sentence to the three download translations next to the corresponding version, explicitly scoped to that version. Verify the default shortcuts (Control + Shift + Space for dictation, Control + Option + Shift + Space for translation), the iPhone slide-up gesture and the iPhone distribution status again before publishing.

## Product facts

`scripts/website/facts.json` pins the reviewed sources and lists. Count SupportedLanguage cases except auto, grouping regional codes by the first subtag. The 30 explicit choices represent 18 targets. The language of speech recognition depends on the selected model. The site’s German translation does not imply German app UI.

Use enabled stt/polish capabilities in providers.json. Exclude custom, sherpa, ollama and mlxServer. Merge MiniMax regions and keep Doubao Speech separate from Volcengine. Count OpenRouter as a service despite its empty text list. Ignore hidden models and deduplicate visible IDs after the final slash per capability. The resulting 19 cloud services cover 8 speech services with 14 presets and 16 text services with 31 presets. Keep local Mac connections separate. A source fingerprint change requires human review even when counts are unchanged.

## Compatibility and artwork

`docs/routes.js` handles bookmarks before rendering. The historical groups in `scripts/website/legacy.json` use the actual fourth-draft destinations. Results go to the dual-device demo, dictation and cleanup to the reply, writing to mail and provider selection to models. Old app, translation and pricing bookmarks go to the relevant download, help or pricing sections. Keep both extensionless and .html entries. Query parameters survive redirects. Language precedence is the requested lang or language parameter, explicit localized path, then saved vowrite-lang or draft preference. Without scripting each old page links to all three translations.

The three READMEs use WebP files in `docs/media/github/`. Each has light and dark artwork for the hero, features, translation, reduced-motion guide, numbers and both buttons. The five content panels also have mobile variants. Run `scripts/check-brand.sh` to verify all 24 assets and their references in each README. The brand exporter and checksum checks own the full `docs/brand/` set, app-icon PNGs, favicon files and Apple touch icon. The website owns `og-image.png`. Capture the English result state with C2 using `scripts/website/capture.cjs` and review the 1200×630 PNG before updating its checksum. Removed video, comparison and price archives remain in Git history.

# Release Process

> **Canonical pipeline:** `ops/scripts/release.sh` (platform-aware, Sparkle appcast + EdDSA signing).
> The legacy `scripts/release.sh` was removed 2026-07 — it skipped the appcast and CFBundleVersion bump and auto-pushed without confirmation.

## Commands

```bash
# Beta (updates appcast-beta.xml)
ops/scripts/release.sh --beta v0.2.2.0-beta.1 "Beta description"

# Stable (updates appcast.xml)
ops/scripts/release.sh v0.2.2.0 "Release description"

scripts/publish-release.sh --tag v0.2.2.0
```

## What the script does (in order)

1. **Preflight** — lists commits since last tag, classifies per platform (mac/ios/shared/mixed/meta), asks 3 confirmation gates (see "Changelog routing" in `AGENTS.md`)
2. **CHANGELOG** — stable releases promote `[Unreleased]` to the new version section
3. **Version bump** — `Resources/Info.plist` (CFBundleShortVersionString + CFBundleVersion) and `VowriteKit/Sources/VowriteKit/Version.swift`
4. **Build** — `swift build -c release`, assemble `Vowrite.app`
5. **Sign** — require Developer ID and the notary profile, re-sign inside out with hardened runtime and secure timestamps, notarize via ZIP, staple and verify the app
6. **Package** — put the stapled app, Applications symlink in a signed DMG, notarize, staple and verify the image
7. **Sparkle** — EdDSA-sign and measure the final stapled DMG, update `docs/appcast.xml` (or `appcast-beta.xml`)
8. **Git** — commit, annotated tag
9. **Publication intent** — `release.sh` records the exact `main` + tag to publish, pinning the release commit, tag, DMG, and notes outside the worktree
10. **Publication** — `scripts/publish-release.sh` pushes `main` + tag atomically and creates or resumes the GitHub Release

Details on gates: `ops/CHECKLIST_RELEASE.md`. CHANGELOG routing: `AGENTS.md`.

## Version format

`MAJOR.MINOR.PATCH.BUILD` — see [VERSIONING.md](VERSIONING.md). Stable releases get a tag and a changelog entry, including a BUILD-segment release. Beta releases keep the pending entries for stable.

## Code signing

See [SIGNING.md](SIGNING.md) for setup, offline rehearsal, local-only testing and migration. Both stable and beta preparation contact Apple before the separate GitHub publication gate.

## Mac beta.4 runbook

Run each block separately from the product root. Stop on any failure or unexpected output. Keep other integrations and pushes paused through public verification.

### 1. Review the outgoing changes

Use the clean main integration checkout. Review [the checklist](CHECKLIST_RELEASE.md) and [signing prerequisites](SIGNING.md). Confirm approval for Apple submissions before preparation. Reserve a quiet publication window with an operator available to recover an upload.

```bash
tag=v0.3.0.0-beta.4
git fetch --tags origin
git status -sb
git merge-base --is-ancestor origin/main HEAD
previous=$(git rev-parse origin/main)
git log --oneline "$previous"..HEAD
git ls-remote origin "refs/tags/$tag"
gh auth status
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' VowriteMac/Resources/Info.plist
```

Expect clean main, the reviewed local changes including the site and READMEs, no remote tag and a working GitHub login. The source build is 13. A normal increment would produce 14, below private candidate 16. For this beta the script uses the larger of 17 and the previous build plus one. Leave both plists to the script.

### 2. Prepare and inspect locally

```bash
ops/scripts/release.sh --beta "$tag" "Writing levels, searchable history and a new Mac setup"
intent="$(git rev-parse --git-common-dir)/vowrite-release/release-intent.json"
jq '{status,tag,commit,prerelease,title,notes,asset,asset_sha256}' "$intent"
git rev-parse HEAD "$tag^{commit}"
git status -sb
git diff HEAD^ HEAD --stat
cat docs/appcast-beta.xml
dmg="releases/Vowrite-$tag.dmg"
shasum -a 256 "$dmg"
wc -c < "$dmg"
xcrun stapler validate "$dmg"
hdiutil attach -readonly -nobrowse "$dmg"
```

Review each prompt. Expect a clean tree, matching commit IDs, a prepared prerelease with the body below, matching digest and enclosure length, correct download URL, an EdDSA signature and no stable feed change. Use the actual mount point printed above for the next block.

```bash
volume="/Volumes/Vowrite"
app="$volume/Vowrite.app"
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv --verbose=4 "$app"
xcrun stapler validate "$app"
spctl -a -vv -t execute "$app"
hdiutil detach "$volume"
```

Require Developer ID, successful notarization checks and the same build ≥17 in the mounted app and beta feed. Complete the install and upgrade checks before approving publication. If preparation fails, inspect status, HEAD, tag and intent. Before commit the script attempts to restore metadata. Retry only from the verified clean starting state. After commit, preserve the artifacts and review recovery separately if the tag or intent is missing.

### 3. Publish only with explicit approval

```bash
scripts/publish-release.sh --tag "$tag"
```

The wrapper pushes main and the annotated tag atomically, verifies both remote refs, then creates the GitHub prerelease or uploads its missing DMG. Pages can expose the new homepage and beta feed tens of seconds to several minutes before the asset is available. The static download pages still point to beta.3. Hold announcements and link updates until verification succeeds.

```bash
jq -r .status "$intent"
git ls-remote origin refs/heads/main "refs/tags/$tag" "refs/tags/$tag^{}"
gh release view "$tag" --repo Joevonlong/Vowrite --json isDraft,isPrerelease,assets,url
curl -fsSL -o /dev/null -w "%{http_code} %{size_download}\n" "https://github.com/Joevonlong/Vowrite/releases/download/$tag/Vowrite-$tag.dmg"
curl -fsSL https://vowrite.com/appcast-beta.xml
```

Expect published status (the wrapper downloads and hashes the asset), matching main and peeled tag, a public prerelease, and the same live enclosure, build and byte count. Check a quarantined browser download and a real beta-channel update. Allow for Pages propagation.

**Recovery.** If the push failed, check both refs before retrying. With neither updated and status prepared, fix the cause and rerun the wrapper. With both refs verified and status git_published, keep main frozen and rerun the same wrapper to resume a missing upload. If the push succeeded but status is still prepared, refs diverge, metadata conflicts, the release stays draft or the hash differs, stop for incident review. Never edit the intent, force-push, move a tag or overwrite a public asset. If recovery will take time, obtain approval for a separate forward fix restoring the previous public beta feed and affected links from the pre-push remote commit (`$previous`). This changes main and ends the normal resume path. Prepare a higher build under a new tag for a faulty published package.

### 4. Sync the website after verification

In a separate registered website worktree based on the published commit, run the offline sync. Follow [the website checklist](CHECKLIST_WEBSITE.md) for browser checks and separate approval.

```bash
ops/scripts/release.sh --sync-website
git diff --stat
git diff -- docs/download.html docs/zh-download.html docs/de-download.html
```

Check all three download pages and homepage metadata. Feature the beta only when its four-part version exceeds stable. Otherwise feature stable. After the approved site update, run `ops/scripts/website-check.sh --live` and check all three downloads. Revert only the sync change through a reviewed follow-up if it breaks links.

## GitHub prerelease body for v0.3.0.0-beta.4

The preparation script reads the Markdown between these markers. Keep the command description short for the release title and Sparkle summary.

<!-- beta.4 notes begin -->
### Before you update

- **From v0.2.3.0 or earlier**, download the beta.4 DMG from this release and install it manually once. The Sparkle update key changed.
- **From beta.3**, if your first attempt shows **Update Error**, choose **Check for Updates** again. You can also install the DMG below.
- **After upgrading from any earlier version**, re-enter your API keys or sign in again. Vowrite now uses Developer ID signing and Apple notarization. Allow Microphone and Accessibility again if prompted. Your settings and history are preserved.
- If the Dock shows the old icon, quit Vowrite, remove its Dock icon and reopen it from Applications.

### Choose how much Vowrite edits

Keep messages close to your own words and give email a smoother finish. Choose As is, Light, Smooth or Rewrite for each writing scene. Existing scenes keep their prompts until you choose a level.

### Find an earlier dictation

Home shows daily activity, frequent words and recent dictations. Totals start on the date shown. In History, search older entries, compare original and edited text, or delete several entries at once.

### Control recording and translation

- The default shortcuts are ⌃⇧Space for dictation and ⌃⌥⇧Space for translation. Custom shortcuts are preserved. Change either in Settings → Recording → Keyboard Shortcuts.
- Press Translate again to finish, or release the shortcut in Hold to Talk. Esc cancels recording or processing. If translation fails, choose Retry or Insert original. Nothing is pasted automatically.
- Retry transcription with the original recording. Deepgram and OpenAI-compatible speech services now allow up to three minutes for a request.

### Set up your Mac

Setup opens on first launch. The Groq only preset uses one key for speech and editing. Key status refreshes as soon as you save or delete a key. Dictionary brings vocabulary and replacements together. In General settings, try the new Voice Bar effects or adjust the classic bar size.
<!-- beta.4 notes end -->

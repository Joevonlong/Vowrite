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
6. **Package** — put the stapled app, Applications symlink and installer in a signed DMG, notarize, staple and verify the image
7. **Sparkle** — EdDSA-sign and measure the final stapled DMG, update `docs/appcast.xml` (or `appcast-beta.xml`)
8. **Git** — commit, annotated tag
9. **Publication intent** — `release.sh` records the exact `main` + tag to publish, pinning the release commit, tag, DMG, and notes outside the worktree
10. **Publication** — `scripts/publish-release.sh` pushes `main` + tag atomically and creates or resumes the GitHub Release

Details on gates: `ops/CHECKLIST_RELEASE.md`. CHANGELOG routing: `AGENTS.md`.

## Version format

`MAJOR.MINOR.PATCH.BUILD` — see [VERSIONING.md](VERSIONING.md). Stable releases get a tag and a changelog entry, including a BUILD-segment release. Beta releases keep the pending entries for stable.

## Code signing

See [SIGNING.md](SIGNING.md) for setup, offline rehearsal, local-only testing and migration. Both stable and beta preparation contact Apple before the separate GitHub publication gate.

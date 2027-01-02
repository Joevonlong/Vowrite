# Pre-Release Checklist

**Every item must be confirmed before each release.** Do not release until all items pass.

Version: __________ Date: __________

---

## Code Quality

- [ ] All functional tests pass (see test matrix in PROCESS.md)
- [ ] `swift build -c release` compiles with no warnings (or warnings have been assessed)
- [ ] No TODO/FIXME remaining on critical paths
- [ ] New code has necessary comments

## Security

- [ ] Review `CHECKLIST_SECURITY.md`
- [ ] No sensitive information leaked in Git history
- [ ] Debug logs are downgraded in release builds

## Version Information

- [ ] `CFBundleShortVersionString` updated in `Info.plist`
- [ ] Version number updated in `AboutTab`
- [ ] `CHANGELOG.md` updated
- [ ] `README.md` version history updated
- [ ] Git tag created and matches version number

## Build & Packaging

- [ ] `ops/scripts/release.sh` executed successfully
- [ ] Mount a quarantined DMG and confirm it contains only `Vowrite.app` and an `Applications` shortcut pointing to `/Applications`
- [ ] Drag the app into Applications for a fresh install and repeat with the previous version installed and closed. Choose Replace and verify the new build launches.
- [ ] First launch after installation works properly
- [ ] Permission request flow works correctly after installation

## Signing & Notarization (stable and beta)

- [ ] Before preparation, confirm Apple upload approval, Developer ID Application for 68PX2R726L and the vowrite-notary profile (see SIGNING.md)
- [ ] Both submissions accepted. App inside mounted DMG and final DMG pass strict codesign verification, stapler validate and Gatekeeper assessment
- [ ] Verify EdDSA signature, enclosure length and pinned SHA-256 against the unchanged stapled DMG
- [ ] Test upgrade from previous channel build, microphone, shortcuts, paste, Keychain access and Sparkle. Document any permission prompts
- [ ] Users can double-click to open after download (no "unidentified developer" warning)

## Language Check

- [ ] Commit messages are in English
- [ ] Release notes / description are in English
- [ ] README updates are in English
- [ ] New code comments are in English
- [ ] GitHub Issue descriptions are in English

## Release

- [ ] GitHub Release created with DMG attached
- [ ] Release Notes content is accurate
- [ ] Website download link updated (if applicable)
- [ ] Previous version downloads remain accessible

---

**Sign-off:** __________ **Date:** __________

# Signing and notarizing Vowrite for macOS

## Operator setup

Joe installs one valid **Developer ID Application** identity with its private key for team
`68PX2R726L` on the release Mac. Joe stores notarization credentials interactively using
`xcrun notarytool store-credentials vowrite-notary` in Keychain. Keep the existing Sparkle
EdDSA key and `SUPublicEDKey` unchanged. Never put secrets into command arguments or logs.

Release, release beta and dev DMG builds stop if identity selection is ambiguous or
`notarytool history` cannot authenticate. Check the Keychain profile, certificate validity
and connectivity. The distribution scripts do not unlock Keychain or fall back to ad hoc
signing. The separate debug launcher `VowriteMac/build.sh` still uses its legacy local policy.

## Verify without publishing

Run `ops/scripts/test.sh --mac-signing-only` on macOS for the offline regression
suite. It uses fake signing and notarization tools and a local Git remote.
The full `ops/scripts/test.sh` runs the same checks before building.

Use an assembled release app from a trusted build, with its resources and Sparkle 2.9
already embedded. Run from the repository root. None of these commands bumps a version,
tags, generates a feed or publishes a release.

```bash
# Offline layout check and plan. No signing or Apple requests.
ops/scripts/sign-mac.sh --dry-run VowriteMac/Vowrite.app releases/Vowrite-check.dmg

# Online after approval. Uploads a ZIP and a DMG to Apple and writes a verified DMG.
ops/scripts/sign-mac.sh VowriteMac/Vowrite.app releases/Vowrite-check.dmg

# Explicit local-only build with an already accessible Vowrite Developer identity.
ops/scripts/beta-build.sh --local-self-signed
```

With a DMG argument the signer works on a private copy. Without one it signs and staples
the input app in place, so use a disposable copy. The local-only option on the signer or
beta builder omits secure timestamps, notarization and Gatekeeper assessment. Never ship
`Vowrite-local-only.dmg`. Release preparation has no self-signed override.

Follow [Sparkle's manual re-signing order](https://sparkle-project.org/documentation/sandboxing/#code-signing).
Only Downloader preserves its embedded entitlements. Only the main executable receives
audio input for hardened runtime. Distribution builds run outside App Sandbox with library validation
enabled. Sign nested code before containers, including the framework before Vowrite.

Local self-signed builds lack an Apple Team ID. Only the explicit local option creates a
temporary entitlement file with the [library validation exception](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation)
so dyld can load Sparkle. Never add that exception to the release entitlements.

[Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)
allows nested tickets. We submit twice so the app **inside** the image already carries its
own ticket. Each submission must return Accepted. Verify strict signatures, tickets and
Gatekeeper for both artifacts. A 30-minute wait timeout does not cancel processing.
Use `xcrun notarytool history --keychain-profile vowrite-notary` to locate a missing ID
and `xcrun notarytool log ID --keychain-profile vowrite-notary` if diagnostics were unavailable.
Do not reuse a previous output after failure. Restart from the original assembled app.

## First update from self-signed builds

- [Sparkle key rotation](https://sparkle-project.org/documentation/#rotating-signing-keys)
  and the pinned [2.9 validator](https://github.com/sparkle-project/Sparkle/blob/2.9.0/Sparkle/SUUpdateValidator.m)
  support a change of signing identity for an app update when the final archive verifies
  against the installed EdDSA key and the new app signature is valid. Keep the bundle ID,
  increment the build and sign the final stapled DMG with the existing key. Test the actual
  old client before rollout. Offer a manual install of the verified DMG if needed.
- Switching from our self-signed certificate to Developer ID changes the designated
  requirement. Users may need to grant permissions again after updating.
  Recheck Microphone and Accessibility
  in System Settings → Privacy & Security. Reauthorize the installed app if asked, replace
  a stale Accessibility entry if needed and relaunch. Without Accessibility, automatic paste
  stops before modifying the clipboard. Do not reset all privacy permissions.

### Keychain services

After upgrading from any previous release, re-enter API keys or sign in again once.
The Mac app now appends `.developer-id` to all three service names.

| Previous service | Current Mac service |
|---|---|
| `com.vowrite.api-key` | `com.vowrite.api-key.developer-id` |
| `com.vowrite.google-oauth` | `com.vowrite.google-oauth.developer-id` |
| `com.vowrite.oauth` | `com.vowrite.oauth.developer-id` |

Vowrite for Mac never reads, changes or deletes the previous entries. Removing a
key or signing out in the app leaves them intact. Optional cleanup is manual.
In Keychain Access, search for the previous service names and check the exact
service and account before deleting anything. Older builds may still need them.

Local self-signed builds use the current Mac names too. If you save credentials
in one and then run a Developer ID build on the same Mac, Keychain may prompt
for access because the signing identity changed. iOS service names and the
Keychain access group are unchanged.

## Verification boundary (2027-01-02)

The DMG staging directory contains only `Vowrite.app` and the `Applications`
symlink. Quit Vowrite before dragging a replacement into Applications.
Gatekeeper blocked the previous shell installer on both online and offline
first installs even though Apple had notarized the disk image.

In disposable macOS VMs, the offline fake-tool tests passed after failing on the old
pipeline. The release rollback test also passed. With temporary self-signed identities,
strict runtime signing verified on disk but dyld rejected Sparkle at launch for mismatched
Team IDs. With the local-only exception, the release build launched and the local DMG
verified. A diagnostic build showed Settings, successful Carbon hotkey registration,
a loaded SPUUpdater and the microphone consent dialog. Without Accessibility, paste
returned false and left the clipboard unchanged. After switching temporary certificates,
the app launched again but failed the first certificate's designated requirement.

On macOS 27.2, the Developer ID build from `9341a33` passed Apple notarization.
Safari downloads opened online and offline after drag installation. Manually
replacing beta.3 preserved preferences and history but required microphone
consent again. Denying Keychain access triggered repeated prompts for one
provider. Re-entering the same test value did not restore silent access.

Still pending: a fresh check of the simplified image, the old client's EdDSA
update, microphone capture after consent, physical shortcut activation and
authorized cross-app paste.

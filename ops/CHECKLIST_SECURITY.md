# Security Cleanup Checklist

**Must be executed before each release or when security-related changes are involved.**

---

## API Key / Credentials

- [ ] Verify Keychain storage, failures, deletion and iOS access groups against [data handling](../SECURITY.md)
- [ ] No hardcoded API Keys, Tokens, or passwords in code
- [ ] Verify ignore rules before creating local `.env` or `Secrets.swift` files
- [ ] Scan history with redaction using the [review procedure](../REVIEW.md)

## Logging

- [ ] Debug logs like `NSLog("[TextInjector]...")` in release builds have been assessed
  - Do not output user voice content
  - Do not output API Keys
  - Do not output full request/response bodies
- [ ] Check adapter upload cleanup separately from session audio retained for retries. Test success, cancellation, failure and discard.

## Network

- [ ] Remote requests use HTTPS or secure WebSockets
- [ ] Inspect loopback and custom endpoints separately for unintended remote exposure
- [ ] Requests do not carry unnecessary user information

## Permissions

- [ ] Check microphone and Mac Accessibility permissions, keyboard Full Access and revocation
- [ ] Permission usage descriptions are accurate (`Usage Description` in `Info.plist`)
- [ ] Features degrade gracefully when permissions are not granted

## Clipboard

- [ ] Original clipboard content is restored after pasting
- [ ] Verify the two-second restoration guard in `MacTextInjector`. A newer clipboard write must survive.

## Data Storage

- [ ] SwiftData history records are stored locally, not uploaded
- [ ] No sensitive information stored in UserDefaults
- [ ] Temporary audio files are deleted after use

## Dependencies

- [ ] Check the resolved Sparkle dependency and embedded framework against the Mac package
- [ ] If dependencies are introduced, their security must be reviewed

---

## Quick checks

From the repository root, keep output private and redact findings before sharing.

```bash
gitleaks detect --no-banner --redact --config .gitleaks.toml
bash ops/scripts/review-scan.sh --rule L8
```

Check the system temporary directory and the application container for residual audio from a controlled test. A clean directory listing alone cannot prove cleanup on every path.

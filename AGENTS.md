# AGENTS.md — Vowrite product repository

Build & run:

    cd VowriteMac && ./build.sh      # build, sign, launch
    cd VowriteMac && swift build     # build only

Test:

    ops/scripts/test.sh              # Kit tests + build/quality/security/bundle checks
    cd VowriteKit && swift test      # shared library tests
    cd VowriteMac && swift test      # Mac and built-in effect tests
    cd VowriteIOS && swift test      # delivery harness on macOS

Layout: `VowriteKit/` (shared macOS+iOS library) · `VowriteMac/` (macOS menu-bar app) · `VowriteIOS/` (iOS app) · `VowriteKeyboard/` (iOS keyboard extension) · `ops/` (test/release automation) · `scripts/` (`check-parity.sh`, `check-mac-bundle.sh`) · `docs/` (website).

Conventions:

- Commits: `<type>: <description>` (feat, fix, docs, refactor, chore, security, style, test). No AI authorship trailers.
- Branches: `feature/F-XXX-slug` or `fix/slug`; pull requests target `main`; never push to `main` directly.
- macOS feature changes: run `scripts/check-parity.sh` and evaluate iOS parity before opening a PR.
- AI coding agents follow the same branch + PR rules as everyone else.

## Changelog routing

Vowrite ships macOS today; iOS has no public distribution channel yet, so the two changelogs stay separate. `ops/scripts/release.sh` promotes `[Unreleased]` in `CHANGELOG.md` only for stable releases. Beta builds leave that section in place.

| Change scope | Goes to |
|---|---|
| `VowriteMac/` only | `CHANGELOG.md` |
| `VowriteIOS/` or `VowriteKeyboard/` only | `CHANGELOG-IOS.md` |
| `VowriteKit/` — macOS users see a behavioral difference | `CHANGELOG.md` |
| `VowriteKit/` — macOS users see no difference | `CHANGELOG-IOS.md` |
| Cross-platform | Both, with per-platform prose |
| `docs/`, `ops/`, `scripts/`, root `*.md` | Neither |

When uncertain whether macOS users perceive a shared-code change, prefer `CHANGELOG.md`. `AppVersion.current` and every `v*` tag track macOS only; iOS-only changes bump no version.

See CONTRIBUTING.md for the contribution workflow, DEV_GUIDE.md for local builds and platform setup, and docs/PROVIDER_GUIDE.md for the provider registry contract.

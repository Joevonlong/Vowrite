# Versioning, Changelog & Commit Standards

This document defines **all** versioning, changelog, and commit conventions for Vowrite.
All contributors and automation scripts must follow these rules.

---

## 1. Version Number Format

**4-segment:** `MAJOR.MINOR.PATCH.BUILD`

| Segment | Name | When to Increment | Git Tag | Changelog Entry |
|---------|------|-------------------|---------|-----------------|
| 1st | MAJOR | Product era change, fundamental redesign, 1.0 launch | ✅ | ✅ |
| 2nd | MINOR | Product stage milestone (MVP→Beta→RC) | ✅ | ✅ |
| 3rd | PATCH | Accumulated batch of user-facing features | ✅ | ✅ |
| 4th | BUILD | Bugfixes, infra improvements, provider additions, polish | ✅ | ✅ |

> **Note:** This scheme follows the maintainer's cross-project versioning convention.

### Rules

1. **BUILD** — Bugfixes, infrastructure, provider additions, polish. Create tag + changelog entry.
2. **PATCH** — Bump when shipping a meaningful batch of user-facing features. A PATCH bump should feel like "this is a noticeable update worth announcing". Don't bump for every single feature. Reset BUILD to 0.
3. **MINOR** — Only when reaching a defined product milestone (0.1=MVP, 0.2=Beta, etc.). Reset PATCH and BUILD to 0.
4. **MAJOR** — Reserve for a product era change. Reset all other segments to 0. Stable and beta tracks both exist within 0.x.

### Anti-patterns

- ❌ Bumping PATCH for a single feature addition (use BUILD)
- ❌ Bumping MINOR just because PATCH reached .9
- ❌ Skipping BUILD for small changes and going straight to next PATCH

### Published versions

See [Mac downloads](../README.md) for public stable and beta versions. The source version can include unreleased code. iOS-only changes do not advance the Mac version.

## 2. Commit Message Convention

All commit messages **must be in English**.

See [commit types and examples](../CONTRIBUTING.md#commit-messages). Do not add AI authorship trailers.

### Version Release Commits

When creating any stable release, the commit message format is:

```
v0.1.6.0: <short summary of the release>
```

This makes version releases clearly identifiable in `git log`.

---

## 3. Changelog Standard

### File: `CHANGELOG.md` (repository root)

Format follows [Keep a Changelog](https://keepachangelog.com).

### Categories (use only these 6)

| Category | When to Use |
|----------|-------------|
| `Added` | New features |
| `Changed` | Changes to existing features |
| `Fixed` | Bug fixes |
| `Removed` | Removed features |
| `Deprecated` | Soon-to-be-removed features |
| `Security` | Security fixes |

### Workflow

**During development (before a release):**
1. Write clear commit messages following the convention above
2. Apply [platform routing](../AGENTS.md#changelog-routing) to notable changes. Documentation alone needs no changelog entry.

**Stable releases** promote the Mac `[Unreleased]` entries and open a fresh section. **Betas** leave the entries in place. The release script prepares the build, DMG, appcast, release commit, annotated tag and pinned intent locally. With explicit authorization, the publisher pushes the pinned refs atomically and then creates or resumes the GitHub Release. Check both steps independently.

### Entry Format

```markdown
## [0.1.6.0] — 2026-03-15

### Added
- Real-time streaming transcription via WebSocket

### Fixed
- Clipboard paste failing in Safari 18.2

### Changed
- Reduced audio buffer size for lower latency
```

### Bottom Links

Always maintain comparison links at the bottom of `CHANGELOG.md`:

```markdown
[Unreleased]: https://github.com/Joevonlong/Vowrite/compare/v0.1.6.0...HEAD
[0.1.6.0]: https://github.com/Joevonlong/Vowrite/compare/v0.1.5.0...v0.1.6.0
```

---

## 4. Version Number Update Locations

Verify the following outputs of `ops/scripts/release.sh` and the separate publication step.

| Location | Field |
|----------|-------|
| `VowriteMac/Resources/Info.plist` | `CFBundleShortVersionString` without beta suffix and incremented `CFBundleVersion` |
| `VowriteKit/Sources/VowriteKit/Version.swift` | `AppVersion.current` including any beta suffix |
| `CHANGELOG.md` | Stable releases only |
| Git tag | `vX.Y.Z.W` or `vX.Y.Z.W-beta.N` |
| GitHub Release | Created with changelog content |

Ordinary development commits do not change the version. A BUILD-segment increment is a real release and therefore uses the same version, changelog, tag, appcast, and artifact transaction.

---

## 5. Git Tag Standard

- **Every release is tagged**, including BUILD-segment and beta releases
- **Annotated tags:** the release script runs the equivalent of `git tag -a v0.1.6.0 -m "v0.1.6.0 — Short description"`. Do not create a second tag manually.
- **Tag on the release commit** (the `v0.1.6.0:` commit), not on intermediate commits
- **Publish the pinned release:** `scripts/publish-release.sh --tag v0.1.6.0` (only after explicit publication authorization)

---

## 6. GitHub Release Standard

- Created for every published release
- **Title:** `Vowrite v0.1.6.0 — Short Description`
- **Body:** Verify the prepared notes against the stable changelog entry or the beta delta.
- **Assets:** Attach the DMG file
- `release.sh` prepares a pinned local intent; `scripts/publish-release.sh` creates or resumes the GitHub Release after the atomic ref push

---

## 7. Beta Versions

### Format

```
X.Y.Z.W-beta.N
```

Where `N` is the beta iteration number (1, 2, 3...).

### Examples

```
v0.1.9.0-beta.1   First beta of 0.1.9.0
v0.1.9.0-beta.2   Second beta (bugfixes from beta.1 feedback)
v0.1.9.0           Stable tag after validation
```

### Beta vs Stable

| | Beta | Stable |
|---|---|---|
| **Purpose** | Early testing, gathering feedback | Production-ready release |
| **Audience** | Testers, power users | All users |
| **Appcast** | `docs/appcast-beta.xml` | `docs/appcast.xml` |
| **GitHub Release** | `--prerelease` flag | Normal release |
| **CHANGELOG** | Optional (entries kept in [Unreleased]) | Required |
| **Git tag** | `v0.1.9.0-beta.1` | `v0.1.9.0` |

### Beta → Stable Promotion

Use the same four numeric segments after validation. The parser accepts an optional `-beta.N` suffix only. Examples below illustrate separate operations. Substitute an unused version and follow the [release checklist](CHECKLIST_RELEASE.md) first. Each publish command requires explicit authorization.

```bash
ops/scripts/release.sh --beta v0.1.9.0-beta.1 "Beta description"
scripts/publish-release.sh --tag v0.1.9.0-beta.1

# Only after beta validation and stable approval
ops/scripts/release.sh v0.1.9.0 "Release description"
scripts/publish-release.sh --tag v0.1.9.0
```

## 8. Branch Strategy

Use the [contribution workflow](../CONTRIBUTING.md) for branches, verification and pull requests. Tags identify releases. Never push development commits directly to `main`.

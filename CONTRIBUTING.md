# Contributing to Vowrite

Thank you for your interest in contributing to Vowrite! 🎤✨

## Getting Started

### Prerequisites

- **macOS 14+ (Sonoma)** on Apple Silicon
- **Xcode 16+** with Swift 5.10+
- **Git** with SSH access to GitHub

### Fork and Clone

1. Click **Fork** on [the Vowrite repository](https://github.com/Joevonlong/Vowrite) to create your own copy.
2. Clone your fork locally:

```bash
git clone "git@github.com:${GITHUB_USER:?Set GITHUB_USER to your GitHub username}/Vowrite.git"
cd Vowrite
```

3. Add the upstream remote so you can keep your fork up to date:

```bash
git remote add upstream git@github.com:Joevonlong/Vowrite.git
git fetch upstream
```

### Build from Source

See the [development guide](DEV_GUIDE.md) for SwiftPM builds, app packaging and iPhone signing. Run each command block below from the repository root.

### Submitting a Pull Request

1. **Create a feature branch** from `main` in your fork checkout:
   ```bash
   git switch main
   git pull --ff-only upstream main
   git switch -c feature/F-XXX-slug
   ```
2. **Make your changes** following the conventions below.
3. **Verify the build:**
   ```bash
   (cd VowriteMac && swift build)
   ```
4. **Run the test suite** (especially if core modules changed):
   ```bash
   ops/scripts/test.sh
   ```
   For Mac features, run `scripts/check-parity.sh` and explain the iOS impact. Check [test coverage and manual steps](TESTING.md) and [changelog routing](AGENTS.md).
5. **Commit** with a clear message (see [Commit Messages](#commit-messages)):
   ```bash
   git add -- path/to/changed-file
   git commit -m "feat: describe your change"
   ```
6. **Push** your branch to your fork:
   ```bash
   git push origin feature/F-XXX-slug
   ```
7. **Open a Pull Request** against the `main` branch of the upstream repository. Include a description of what changed and why.

AI coding agents follow the same workflow: work on a branch, open a pull request, never push to `main` directly.

### Project Structure

```
Vowrite/
├── VowriteKit/       # Shared cross-platform code (models, services, utilities)
├── VowriteMac/       # macOS app (menu bar, settings, overlay)
├── VowriteIOS/       # iOS container app
├── VowriteKeyboard/  # iOS keyboard extension
├── scripts/          # Packaging, parity and asset checks
├── docs/             # Landing page (GitHub Pages)
└── ops/              # Scripts (release, test, clean)
```

## How to Contribute

### Reporting Bugs

Open an [issue](https://github.com/Joevonlong/Vowrite/issues) with:

- macOS version and chip (Intel/Apple Silicon)
- Steps to reproduce
- Expected vs actual behavior
- Redacted Console logs if available (`Console.app` → filter "Vowrite")

### Suggesting Features

Open an issue tagged `enhancement`. Describe:

- The problem you're solving
- Your proposed solution
- Any alternatives you've considered

### Adding a New AI Provider

Follow the [provider contract](docs/PROVIDER_GUIDE.md).

1. Verify endpoint, auth, models, region, data handling, and license against first-party documentation
2. Add the registry entry and `APIProvider` mapping
3. Run registry/adapter tests and the full suite
4. Test with an authorized real API key, then state exactly which live paths were exercised

## Conventions

### Commit Messages

Format: `<type>: <description>`

| Type | Use for |
|------|---------|
| `feat` | New features |
| `fix` | Bug fixes |
| `docs` | Documentation only |
| `refactor` | Code restructuring (no behavior change) |
| `chore` | Build, tooling, dependencies |
| `security` | Security fixes |
| `style` | Formatting, whitespace |
| `test` | Test additions or fixes |

Examples:
```
feat: add Deepgram STT provider support
fix: resolve Settings window not opening from menu bar
docs: update README with new provider list
```

### Code Style

- **Swift 5.10+** idioms — prefer `async/await`, structured concurrency
- Prefer system frameworks. Review dependency changes, including Sparkle in the Mac package.
- **Cross-platform code** goes in `VowriteKit/`; platform-specific in `VowriteMac/` or `VowriteIOS/`
- Use `VW` design tokens (`VW.Spacing`, `VW.Radius`, `VW.Colors`) for UI constants

### Versioning

Follow [versioning and release tracks](ops/VERSIONING.md). Ordinary commits do not bump the version.

### Branch Model

- `main` — development trunk (all feature PRs target main; NOT auto-deployed to users)
- `feature/F-{ID}-{slug}` — feature work (squash merge back to main)
- `fix/slug` — bug fixes
- `hotfix/vX.Y.Z.W` — temporary, only for emergency fixes on released versions (created from stable tag)
- No `develop` branch. Releases are tag-based, not branch-based.

See [release commands](ops/VERSIONING.md) and the [release checklist](ops/CHECKLIST_RELEASE.md). Publication requires explicit authorization.

### Hotfix (Emergency)

If a critical bug is found in the stable release but `main` has untested features:

1. Create a hotfix branch from the stable tag: `git checkout -b hotfix/vX.Y.Z.W <stable-tag>`
2. Fix the bug, tag, and release
3. Cherry-pick the fix back to `main`
4. Delete the hotfix branch

See [architecture](docs/ARCHITECTURE.md) for the data flow and [security](SECURITY.md) for permissions and private reporting.

## License

By contributing, you agree that your contributions will be licensed under the [MIT License](LICENSE).

---

Questions? Open an issue or reach out. We appreciate every contribution! 🎵

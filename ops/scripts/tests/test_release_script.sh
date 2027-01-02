#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
RELEASE_SCRIPT="$SOURCE_ROOT/ops/scripts/release.sh"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

fixture="$(mktemp -d "${TMPDIR:-/tmp}/vowrite-release-test.XXXXXX")"
trap 'rm -rf "$fixture"' EXIT

git -C "$fixture" init -q
git -C "$fixture" config user.name "Release test"
git -C "$fixture" config user.email "release-test@example.invalid"

transaction_files=(
    "CHANGELOG.md"
    "VowriteMac/Resources/Info.plist"
    "VowriteMac/Vowrite.app/Contents/Info.plist"
    "VowriteKit/Sources/VowriteKit/Version.swift"
    "docs/appcast.xml"
    "docs/appcast-beta.xml"
)
for file in "${transaction_files[@]}"; do
    mkdir -p "$(dirname "$fixture/$file")"
    printf 'original %s\n' "$file" > "$fixture/$file"
done
git -C "$fixture" add "${transaction_files[@]}"
git -C "$fixture" commit -qm "initial stable"
git -C "$fixture" tag v0.2.2.0
printf 'beta\n' >> "$fixture/CHANGELOG.md"
git -C "$fixture" commit -am "beta candidate" -q
git -C "$fixture" tag v0.2.3.0-beta.1

# Load only pure helper functions. Test mode returns before the release script
# installs its ERR trap, parses arguments, fetches, signs, or changes a tree.
trap - ERR
VOWRITE_RELEASE_TEST_MODE=1 VOWRITE_RELEASE_PROJECT_ROOT="$fixture" source "$RELEASE_SCRIPT"
[[ -z "$(trap -p ERR)" ]] || fail "test-mode source installed an ERR trap"

for feed in appcast-beta.xml appcast.xml; do
    { appcast_header "$SOURCE_ROOT/docs/$feed"; echo '</channel></rss>'; } > "$fixture/header.xml"
    python3 -c 'import sys, xml.etree.ElementTree as ET
channel = ET.parse(sys.argv[1]).find("channel")
assert channel.findtext("title") and channel.find("item") is None' "$fixture/header.xml" \
        || fail "invalid or stale header for $feed"
done

[[ "$(next_build 13 0.3.0.0-beta.4)" == 17 ]] || fail "beta.4 must outrank local candidates"
[[ "$(next_build 16 0.3.0.0-beta.4)" == 17 ]] || fail "candidate boundary"
[[ "$(next_build 19 0.3.0.0-beta.4)" == 20 ]] || fail "never lower a newer build"
[[ "$(next_build 13 0.3.0.0)" == 14 ]] || fail "stable increment changed"
[[ "$(next_build 17 0.3.0.0-beta.5)" == 18 ]] || fail "next beta increment changed"
[[ "$(beta_notes 0.3.0.0-beta.5 short)" == short ]] || fail "other beta notes changed"
notes=$(PROJECT_ROOT="$SOURCE_ROOT" beta_notes 0.3.0.0-beta.4 short)
for term in 'API keys' 'Check for Updates' Dock '0.2.3.0'; do
    [[ "$notes" == *"$term"* ]] || fail "missing upgrade advice: $term"
done
[[ "$notes" != *'<!--'* ]] || fail "notes include operator instructions"
mkdir -p "$fixture/ops"
echo '<!-- beta.4 notes begin -->' > "$fixture/ops/RELEASE.md"
if PROJECT_ROOT="$fixture" beta_notes 0.3.0.0-beta.4 short; then
    fail "accepted unterminated beta notes"
fi

[[ "$(last_stable_tag "$fixture")" == "v0.2.2.0" ]] \
    || fail "stable preflight selected a beta tag"
[[ -z "$(git -C "$fixture" log --format=%H v0.2.3.0-beta.1..HEAD)" ]] \
    || fail "fixture must have zero commits since its beta tag"
[[ -n "$(git -C "$fixture" log --format=%H "$(last_stable_tag "$fixture")"..HEAD)" ]] \
    || fail "stable comparison must include the beta commit"

release_transaction_paths | grep -Fx "$BUNDLED_INFO_PLIST" >/dev/null \
    || fail "tracked bundled Info.plist is absent from transactional rollback paths"

for file in "${transaction_files[@]}"; do
    printf 'mutated %s\n' "$file" > "$fixture/$file"
done
git -C "$fixture" add "${transaction_files[@]}"
rollback_mutated_files
git -C "$fixture" diff --quiet -- "${transaction_files[@]}" \
    || fail "rollback left unstaged release metadata"
git -C "$fixture" diff --cached --quiet -- "${transaction_files[@]}" \
    || fail "rollback left staged release metadata"

echo "PASS: stable preflight ignores a zero-commit beta tag; source and bundled plists roll back"

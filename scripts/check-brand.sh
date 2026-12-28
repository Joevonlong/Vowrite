#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    --rebuild)
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        mkdir -p "$tmp/scripts" "$tmp/VowriteMac/scripts"
        cp -R brand "$tmp/"
        cp scripts/export-brand.py "$tmp/scripts/"
        cp VowriteMac/scripts/generate-icon.sh "$tmp/VowriteMac/scripts/"
        python3 "$tmp/scripts/export-brand.py"
        diff -u brand/assets.sha256 "$tmp/brand/assets.sha256"
        ;;
    "") ;;
    *) echo "Usage: $0 [--rebuild]" >&2; exit 2 ;;
esac
test -s VowriteKit/Sources/VowriteKit/Resources/Brand/VowriteTemplate.png
shasum -a 256 -c brand/assets.sha256
for svg in brand/*.svg docs/brand/*.svg docs/favicon.svg; do
    xmllint --noout "$svg"
done
for page in docs/*.html; do
    grep -q 'favicon.svg' "$page"
    grep -q 'og-image.png' "$page"
done
for readme in README*.md; do
    grep -q 'docs/brand/wordmark.svg' "$readme"
    grep -q 'docs/brand/reverse.svg' "$readme"
done

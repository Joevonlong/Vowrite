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
echo "e9fcb4410cc7cfd26b5af4368dc355481e04dfe097c9ec62125e2649a2ed92d0  brand/app.svg" | shasum -a 256 -c -
cmp brand/app.svg docs/favicon.svg
for asset in mono wordmark reverse; do
    cmp "brand/$asset.svg" "docs/brand/$asset.svg"
done
test -s VowriteKit/Sources/VowriteKit/Resources/Brand/VowriteTemplate.png
shasum -a 256 -c brand/assets.sha256
for svg in brand/*.svg docs/brand/*.svg docs/favicon.svg; do
    xmllint --noout "$svg"
done
for page in docs/*.html; do
    grep -q 'favicon.svg' "$page"
    grep -q 'og-image.png' "$page"
done
# Require the complete picture set even if a file and its references vanish together.
for panel in hero features guide translate numbers download site; do
    sizes=("")
    case "$panel" in
        download|site) ;;
        *) sizes+=("-mobile") ;;
    esac
    for size in "${sizes[@]}"; do
        for theme in light dark; do
            asset="docs/media/github/$panel$size-$theme.webp"
            test -s "$asset" || { echo "Missing or empty: $asset" >&2; exit 1; }
            attr=srcset
            if [[ -z "$size" && "$theme" == light && "$panel" != guide ]]; then
                attr=src
            fi
            for readme in README.md README_CN.md README_DE.md; do
                grep -Fq " $attr=\"$asset\"" "$readme" || {
                    echo "$readme: missing $attr for $asset" >&2
                    exit 1
                }
            done
        done
    done
done

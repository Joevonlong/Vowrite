#!/bin/bash
#
# Vowrite Beta Build Script
# Usage: ./ops/scripts/beta-build.sh
#
# Quick release-config build for cross-device testing.
# Outputs: releases/Vowrite-dev.dmg (overwritten each time)
#
# Does NOT commit, tag, or push.
#
set -e

# --- Config ---
PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MAC_DIR="$PROJECT_ROOT/VowriteMac"
APP_BUNDLE="$MAC_DIR/Vowrite.app"
DMG_OUTPUT_DIR="$PROJECT_ROOT/releases"
DMG_PATH="$DMG_OUTPUT_DIR/Vowrite-dev.dmg"

echo "═══════════════════════════════════════"
echo "  Vowrite Beta Build (dev DMG)"
echo "═══════════════════════════════════════"

case "$#:${1:-}" in
    0:) ;;
    1:--local-self-signed) DMG_PATH="$DMG_OUTPUT_DIR/Vowrite-local-only.dmg" ;;
    *) echo "Usage: $0 [--local-self-signed]" >&2; exit 2 ;;
esac
"$PROJECT_ROOT/ops/scripts/sign-mac.sh" "$@" --preflight

# --- Step 1: Release build ---
echo ""
echo "▶ Step 1: Building (release config)..."
cd "$MAC_DIR"
# Packaging below uses the native SwiftPM output and resource bundle layout.
swift build -c release --build-system native 2>&1
echo "  ✓ Release build complete"

# --- Step 2: Copy binary + resources ---
echo ""
echo "▶ Step 2: Copying binary to app bundle..."
mkdir -p "$APP_BUNDLE/Contents/MacOS"
# VowriteMac produces a binary named "VowriteMac", rename to "Vowrite"
cp .build/arm64-apple-macosx/release/VowriteMac "$APP_BUNDLE/Contents/MacOS/Vowrite"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
echo "  ✓ Binary and Info.plist copied"

"$PROJECT_ROOT/ops/scripts/embed-kit-resources.sh" \
    "$MAC_DIR/.build/arm64-apple-macosx/release/VowriteKit_VowriteKit.bundle" \
    "$APP_BUNDLE"

"$PROJECT_ROOT/ops/scripts/embed-builtin-voice-effects.sh" \
    "$MAC_DIR/.build/arm64-apple-macosx/release/VowriteMac_BuiltinVoiceEffects.bundle" \
    "$APP_BUNDLE"

# --- Step 3: Embed Sparkle ---
echo ""
echo "▶ Step 3: Embedding Sparkle.framework..."
mkdir -p "$APP_BUNDLE/Contents/Frameworks"
SPARKLE_SRC=".build/arm64-apple-macosx/release/Sparkle.framework"
if [ -d "$SPARKLE_SRC" ]; then
    rm -rf "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
    cp -a "$SPARKLE_SRC" "$APP_BUNDLE/Contents/Frameworks/"
    install_name_tool -add_rpath @executable_path/../Frameworks \
        "$APP_BUNDLE/Contents/MacOS/Vowrite" 2>/dev/null || true
    echo "  ✓ Sparkle.framework embedded"
else
    echo "Missing Sparkle.framework" >&2; exit 1
fi

# --- Steps 4–5: sign and package a private copy ---
"$PROJECT_ROOT/ops/scripts/sign-mac.sh" "$@" "$APP_BUNDLE" "$DMG_PATH"
echo "Beta build complete: $DMG_PATH"

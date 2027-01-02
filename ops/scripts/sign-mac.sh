#!/bin/bash
# Sign an assembled app in place, or sign a private copy and produce a DMG.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
profile=vowrite-notary
local_only=false
dry=false
die() { echo "Signing stopped: $*" >&2; exit 1; }
case ${1:-} in
    --local-self-signed) local_only=true; shift ;;
    --dry-run) dry=true; shift ;;
esac
if [[ ${1:-} != --preflight ]]; then
    [[ $# == 1 || ( $# == 2 && $2 == *.dmg ) ]] || die "usage: $0 [--dry-run|--local-self-signed] Vowrite.app [output.dmg]"
    "$root/scripts/check-mac-bundle.sh" --app "$1"
    input=$(cd "$1" && pwd -P)
    [[ $input == *.app ]] || die "Expected an app bundle"
    sparkle=Contents/Frameworks/Sparkle.framework
    helpers=$sparkle/Versions/B
    for part in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do
        [[ -e "$input/$helpers/$part" ]] || die "Missing Sparkle $part"
    done
    if $dry; then
        echo "Offline plan only: Developer ID, runtime + timestamp, Sparkle XPCs → Autoupdate → Updater.app → framework → embedded code → app"
        echo "Submit ZIP, staple app, verify signature, ticket and Gatekeeper."
        if [[ $# == 2 ]]; then echo "Package stapled app, sign and submit DMG, staple and verify DMG."; fi
        exit 0
    fi
fi

if [[ $1 == --preflight && ( $# != 1 || $dry == true ) ]]; then die "Invalid preflight options"; fi
if $local_only; then
    echo "LOCAL TEST ONLY: self-signed, no Apple timestamp, notarization or Gatekeeper assessment." >&2
    identity="Vowrite Developer"
    flags=(--timestamp=none --keychain "$HOME/Library/Keychains/vowrite-signing.keychain-db")
    security find-identity -p codesigning "${flags[2]}" | grep -F '"Vowrite Developer"' >/dev/null \
        || die "Local Vowrite Developer identity unavailable"
else
    command -v jq >/dev/null || die "jq is required for notarytool responses"
    identity=$(security find-identity -v -p codesigning |
        awk '/"Developer ID Application: .* \(68PX2R726L\)"/ { print $2 }') || die "Cannot query signing identities"
    [[ $identity =~ ^[[:xdigit:]]{40}$ ]] || die "Expected one valid Developer ID Application identity for team 68PX2R726L with private key"
    flags=(--timestamp)
    xcrun notarytool history --keychain-profile "$profile" >/dev/null \
        || die "Cannot access Apple notary service with Keychain profile $profile. Check credentials and connectivity."
fi
if [[ $1 == --preflight ]]; then exit 0; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app=$input
if [[ $# == 2 ]]; then
    stage="$work/stage"
    mkdir "$stage"
    app="$stage/Vowrite.app"
    ditto "$input" "$app"
fi
sign() {
    codesign --force --sign "$identity" --options runtime "${flags[@]}" "$@"
}
notarize() {
    local result status id rc=0
    result=$(xcrun notarytool submit "$1" --wait --timeout 30m --keychain-profile "$profile" --output-format json) || rc=$?
    status=$(jq -er '.status // empty' <<<"$result") || status=
    id=$(jq -er '.id // empty' <<<"$result") || id=
    echo "Notarization: ${id:-no submission ID} ${status:-no status}"
    if [[ $rc != 0 || $status != Accepted || -z $id ]]; then
        if [[ -n $id ]]; then
            xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || echo "Log unavailable. Retry with submission ID $id." >&2
        fi
        die "Notarization failed or timed out for $1. Check notarytool history before resubmitting."
    fi
    # An accepted ticket can take a few seconds to propagate.
    local retries=3
    until xcrun stapler staple "$2"; do
        [[ $retries -gt 0 ]] || die "Could not staple $2 after four attempts (submission $id)"
        echo "Stapling failed for $2. Retrying in 5 seconds ($retries remaining)." >&2
        sleep 5
        retries=$((retries - 1))
    done
    codesign --verify --deep --strict "$2"
    xcrun stapler validate "$2"
    if [[ $2 == *.app ]]; then
        spctl --assess --type execute "$2"
    else
        spctl --assess --type open --context context:primary-signature "$2"
    fi
}

sign "$app/$helpers/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$app/$helpers/XPCServices/Downloader.xpc"
sign "$app/$helpers/Autoupdate"
sign "$app/$helpers/Updater.app"
sign "$app/$sparkle"

# Visit other code in physical postorder. Resource-only bundles have no executable.
find "$app/Contents" -depth ! -path "$app/$sparkle" ! -path "$app/$sparkle/*" \
    \( -type d -o -type f \) -print0 >"$work/paths"
while IFS= read -r -d '' path; do
    case "$path" in
        "$app/Contents/MacOS/Vowrite") continue ;;
        *.app|*.xpc|*.appex|*.framework|*.dylib|*.so) sign "$path" ;;
        *.bundle) if [[ -d "$path/Contents/MacOS" ]]; then sign "$path"; fi ;;
        *) if [[ -f $path && -x $path && $(file -b "$path") == *Mach-O* ]]; then sign "$path"; fi ;;
    esac
done <"$work/paths"
entitlements="$root/VowriteMac/Resources/Vowrite.entitlements"
if $local_only; then
    # A self-signed framework has no Apple Team ID for library validation.
    cp "$entitlements" "$work/local.plist"
    entitlements="$work/local.plist"
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$entitlements"
fi
sign --entitlements "$entitlements" "$app"
codesign --verify --deep --strict "$app"
if ! $local_only; then
    ditto -c -k --keepParent "$app" "$work/app.zip"
    notarize "$work/app.zip" "$app"
fi

if [[ $# == 2 ]]; then
    ln -s /Applications "$stage/Applications"
    install -m 755 "$root/scripts/install.sh" "$stage/Install Vowrite.command"
    dmg="$work/Vowrite.dmg"
    hdiutil create -volname Vowrite -srcfolder "$stage" -format UDZO "$dmg"
    sign "$dmg"
    codesign --verify --deep --strict "$dmg"
    if ! $local_only; then notarize "$dmg" "$dmg"; fi
    mkdir -p "$(dirname "$2")"
    mv "$dmg" "$2"
fi

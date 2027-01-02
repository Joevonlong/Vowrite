#!/bin/bash
# macOS: use real ditto, plist validation and BSD find, never a real identity or upload.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
sign="$root/ops/scripts/sign-mac.sh"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cd "$temp"
export TRACE="$temp/trace" PATH="$temp:$PATH"
app="$temp/Test Build.app"
fw="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
mkdir -p "$fw"/XPCServices/{Installer,Downloader}.xpc "$fw/Updater.app" "$app/Contents/MacOS"
cp "$root/VowriteMac/Resources/Info.plist" "$app/Contents/"
cp /usr/bin/true "$app/Contents/MacOS/Vowrite"
cp /usr/bin/true "$fw/Autoupdate"
cp /usr/bin/true "$app/Contents/Frameworks/Extra.dylib"
cat > fake <<'FAKE'
#!/bin/bash
set -eu
name=${0##*/}
echo "$name $*" >> "$TRACE"
case "$name $1" in
    "security find-identity")
        if [[ $FAIL == local ]]; then echo '"Vowrite Developer"'; exit; fi
        [[ $FAIL == cert ]] || echo '1) 0123456789ABCDEF0123456789ABCDEF01234567 "Developer ID Application: Example (68PX2R726L)"' ;;
    "xcrun notarytool")
        case $2 in
            history) [[ $FAIL != profile ]] ;;
            submit)
                [[ $* == *"--wait"* && $* == *"--keychain-profile vowrite-notary"* && $* == *"--timeout"* ]] || exit 3
                case "$FAIL:$3" in
                    INT:*.zip|TERM:*.zip)
                        kill -s "$FAIL" "$RELEASE_PID"
                        echo '{"id":"job","status":"Accepted"}' ;;
                    reject:*.dmg|zip:*.zip) echo '{"id":"job","status":"Invalid"}' ;;
                    timeout:*) echo '{"id":"job","status":"In Progress"}'; exit 1 ;;
                    *) echo '{"id":"job","status":"Accepted"}' ;;
                esac ;;
            log) echo "diagnostic for $3" ;;
            *) exit 3 ;;
        esac ;;
    "xcrun stapler")
        case "$FAIL:$2:$3" in
            staple:staple:*.dmg|app:staple:*.app) exit 1 ;;
            delayed:staple:*) [[ $(grep -Fc "stapler staple $3" "$TRACE") -ge 3 ]] ;;
        esac ;;
    "sleep "*) [[ $1 -ge 2 ]] ;;
    "swift build"|"install_name_tool -add_rpath") exit 0 ;;
    "sign_update "*) exit 11 ;; # Stop before any release commit or tag.
    "hdiutil create")
        image=${!#}
        while [[ $# -gt 1 && $1 != -srcfolder ]]; do shift; done
        [[ $1 == -srcfolder && -d $2/Vowrite.app ]]
        [[ -L $2/Applications && $(readlink "$2/Applications") == /Applications ]]
        shopt -s dotglob nullglob
        entries=("$2"/*)
        [[ ${#entries[@]} == 2 ]] || { echo "Unexpected DMG contents: ${entries[*]}" >&2; exit 1; }
        touch "$image" ;;
    "codesign --force")
        [[ $* != *--deep* && $* == *"--options runtime"* ]]
        if [[ $FAIL == local ]]; then
            [[ $* == *"--timestamp=none"* && $* == *"--sign Vowrite Developer"* ]]
        else
            [[ " $* " == *" --timestamp "* && $* != *--timestamp=* ]]
        fi
        while (( $# )); do
            if [[ $1 == --entitlements ]]; then
                if [[ $FAIL == local ]]; then
                    grep -q 'cs.disable-library-validation' "$2"
                else
                    plutil -convert xml1 -o - "$2" > "$TRACE.plist"
                    if grep -Eq 'disable-library-validation|get-task-allow' "$TRACE.plist"; then exit 3; fi
                fi
            fi
            shift
        done ;;
    "codesign --verify") [[ $* == *"--deep --strict"* ]] ;;
    "spctl --assess") [[ $FAIL != assess ]] ;;
    *) exit 3 ;;
esac
FAKE
chmod +x fake
for tool in codesign xcrun security spctl hdiutil sleep swift install_name_tool; do ln -s fake "$tool"; done
fail() { cat output "$TRACE"; echo "FAIL $*" >&2; exit 1; }
run() {
    : > "$TRACE"
    FAIL=$1 "$sign" "$app" "$temp/$1.dmg" >output 2>&1
}
run ok || fail success
last=0
for pattern in 'Installer.xpc$' 'preserve-metadata=entitlements .*Downloader.xpc$' 'Autoupdate$' \
    'Updater.app$' 'Sparkle.framework$' 'codesign --force .*--entitlements .*Vowrite.app$' \
    'submit .*zip ' 'staple .*app$' 'validate .*app$' 'spctl .*execute .*app$' 'hdiutil create' \
    'codesign --force .*dmg$' 'submit .*dmg ' 'staple .*dmg$' 'validate .*dmg$' 'spctl .*open .*dmg$'; do
    line=$(grep -nE "$pattern" "$TRACE" | cut -d: -f1) || fail "$pattern"
    [[ $line -gt $last ]] || fail "order $pattern"
    last=$line
done
grep -q 'codesign --force .*Extra.dylib' "$TRACE" || fail dylib
[[ $(grep -c 'codesign --force .*--entitlements ' "$TRACE") == 1 ]] || fail entitlements
[[ $(grep -c 'codesign --verify' "$TRACE") -ge 2 && -f ok.dmg ]] || fail verification
for error in cert profile timeout reject zip app staple assess; do
    if run "$error"; then fail "$error accepted"; fi
    [[ ! -e $error.dmg ]] || fail "published $error"
    case $error in
        cert|profile) if grep -q '^codesign ' "$TRACE"; then fail preflight; fi ;;
        timeout|reject|zip) grep -q 'diagnostic for job' output || fail log ;;
        app) if grep -Eq 'validate .*app|hdiutil create' "$TRACE"; then fail app; fi ;;
        staple) if grep -q 'validate .*dmg' "$TRACE"; then fail staple; fi ;;
    esac
done
: > "$TRACE"
"$sign" --dry-run "$app" >output
[[ ! -s $TRACE ]] || fail offline
FAIL=local "$sign" --local-self-signed "$app" "$temp/local.dmg" >output 2>&1 || fail local
[[ -f local.dmg ]] && grep -q 'LOCAL TEST ONLY' output || fail warning
if grep -Eq '^(xcrun|spctl) ' "$TRACE"; then fail 'local contacted Apple'; fi

# Exercise the real release transaction against a disposable repo with a local origin.
repo="$temp/repo"
mac="$repo/VowriteMac"
build="$mac/.build/arm64-apple-macosx/release"
sparkle="$mac/.build/artifacts/sparkle/Sparkle/bin"
kit="$repo/VowriteKit/Sources/VowriteKit"
mkdir -p "$mac/Resources" "$build" "$sparkle" "$kit" "$repo/docs" "$repo/ops/scripts" "$repo/scripts"
cp "$root"/ops/scripts/{release,sign-mac}.sh "$repo/ops/scripts/"
cp "$root/scripts/check-mac-bundle.sh" "$repo/scripts/"
cp "$root"/VowriteMac/Resources/{Info.plist,Vowrite.entitlements} "$mac/Resources/"
for stub in embed-kit-resources embed-builtin-voice-effects release-git-commit; do
    printf '#!/bin/bash\nexit 0\n' > "$repo/ops/scripts/$stub.sh"
done
chmod +x "$repo"/ops/scripts/*.sh
cp -R "$app" "$mac/Vowrite.app"
cp -R "$app/Contents/Frameworks/Sparkle.framework" "$build/"
cp /usr/bin/true "$build/VowriteMac"
cp fake "$sparkle/sign_update"
echo 'static let current = "0.0.0.1"' > "$kit/Version.swift"
touch "$repo/CHANGELOG.md" "$repo"/docs/appcast{,-beta}.xml
# Keep the fixture local even when a developer signs commits or rewrites Git URLs.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
git init -q -b main "$repo"
echo '/releases/' >> "$repo/.git/info/exclude"
git init -q --bare "$temp/origin"
git -C "$repo" remote add origin "$temp/origin"
git -C "$repo" add .
git -C "$repo" -c user.name=Fixture -c user.email=test@example.invalid commit -qm fixture
failed=0
for scenario in INT TERM order; do
    : > "$TRACE"
    rc=0
    FAIL=$scenario bash -c 'export RELEASE_PID=$$; exec "$1" --beta v1.2.3.4-beta.1' \
        _ "$repo/ops/scripts/release.sh" <<<y >output 2>&1 || rc=$?
    grep -q 'submit .*zip' "$TRACE" || fail fixture
    if [[ $scenario == order ]]; then
        awk '/stapler validate .*dmg$/{v=NR} /^spctl .*open .*dmg$/{g=NR} /^sign_update .*dmg$/{s=NR}
             END {exit !(v && v<g && g<s)}' "$TRACE" || fail EdDSA
    else
        expected=130
        if [[ $scenario == TERM ]]; then expected=143; fi
        if [[ $rc != "$expected" ]] || grep -q '^sign_update ' "$TRACE" ||
            ! git -C "$repo" diff --quiet || ! git -C "$repo" diff --cached --quiet; then
            echo "FAIL: $scenario interrupted release (exit $rc)"
            failed=1
            git -C "$repo" restore --source=HEAD --staged --worktree .
        fi
    fi
done
if ! run delayed || [[ $(grep -c '^sleep ' "$TRACE") != 4 ]]; then echo 'FAIL: delayed tickets'; failed=1; fi
for target in app staple; do
    if run "$target" || [[ $(grep -c '^sleep ' "$TRACE") != 3 ]]; then fail "retry limit $target"; fi
done
[[ $failed == 0 ]] || exit 1
echo 'PASS: drag-only DMG, offline/local, release order, INT/TERM rollback, missing credentials, timeout, rejection, staple retries and assessment'

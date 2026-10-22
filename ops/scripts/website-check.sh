#!/bin/bash
#
# Vowrite Website Validation
# Checks docs/ consistency before/after Track A/B/C commits.
# See ops/CHECKLIST_WEBSITE.md for the maintenance workflow.
#
# Usage: website-check.sh [--strict]
#
# Exit codes:
#   0 — no failures (soft warnings, e.g. >60 days stale, are printed and
#       counted but do not change the exit code)
#   1 — version or local navigation drift (must fix)
#   2 — live URL broken (must fix)
#   3 — soft warnings only, and only with --strict
#
set -u

STRICT=0
for arg in "$@"; do
    case "$arg" in
        --strict) STRICT=1 ;;
        *) echo "Usage: $(basename "$0") [--strict]" >&2; exit 64 ;;
    esac
done

PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DOCS="$PROJECT_ROOT/docs"
KIT_VERSION_FILE="$PROJECT_ROOT/VowriteKit/Sources/VowriteKit/Version.swift"
INFO_PLIST="$PROJECT_ROOT/VowriteMac/Resources/Info.plist"
PRICING_HTML="$DOCS/pricing.html"
INDEX_HTML="$DOCS/index.html"

PASS=0
FAIL=0
WARN=0
EXIT_DRIFT=0
EXIT_LINK=0
EXIT_SOFT=0

pass() { printf "  \033[32m✅\033[0m %s\n" "$1"; PASS=$((PASS+1)); }
fail() { printf "  \033[31m❌\033[0m %s\n" "$1"; FAIL=$((FAIL+1)); }
warn() { printf "  \033[33m⚠️\033[0m  %s\n" "$1"; WARN=$((WARN+1)); }

echo "═══════════════════════════════════════"
echo "  Vowrite Website Check"
echo "═══════════════════════════════════════"

# ─────────────────────────────────────────────
# 1. Version-string consistency
# ─────────────────────────────────────────────
echo ""
echo "▶ Version-string consistency"

KIT_VER=$(grep -E 'static let current\s*=' "$KIT_VERSION_FILE" 2>/dev/null | sed -E 's/.*"([^"]+)".*/\1/')
PLIST_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST" 2>/dev/null)
JSONLD_VER=$(grep -E '"softwareVersion"' "$INDEX_HTML" 2>/dev/null | sed -E 's/.*"([0-9.]+)".*/\1/')
INDEX_FOOTER_VER=$(grep -E 'class="version[^"]*">v[0-9]' "$INDEX_HTML" 2>/dev/null | sed -E 's/.*v([0-9.]+).*/\1/' | head -1)
PRICING_FOOTER_VER=$(grep -E 'Last updated:.*v[0-9]' "$PRICING_HTML" 2>/dev/null | sed -E 's/.*v([0-9.]+).*/\1/')

echo "  VowriteKit/Version.swift     : ${KIT_VER:-MISSING}"
echo "  Info.plist CFBundleShort     : ${PLIST_VER:-MISSING}"
echo "  index.html JSON-LD           : ${JSONLD_VER:-MISSING}"
echo "  index.html visible footer    : ${INDEX_FOOTER_VER:-MISSING}"
echo "  pricing.html footer          : ${PRICING_FOOTER_VER:-MISSING}"

if [[ -z "$KIT_VER" ]]; then
    fail "Version.swift missing 'current' constant"
    EXIT_DRIFT=1
fi

# Truth, by source:
#   Info.plist  = Version.swift without any pre-release suffix (-beta.N).
#   Website     = latest stable release in docs/appcast.xml, so a beta in
#                 Version.swift does not advertise itself on the site.
# A Version.swift without a suffix is a stable build and must equal the
# latest stable release too.
check_match() {
    local label="$1" actual="$2" expected="$3" source="$4"
    if [[ -z "$actual" ]]; then
        fail "$label is missing"
        EXIT_DRIFT=1
    elif [[ "$actual" == "$expected" ]]; then
        pass "$label matches $source ($expected)"
    else
        fail "$label = $actual but $source = $expected"
        EXIT_DRIFT=1
    fi
}

if [[ -n "$KIT_VER" ]]; then
    BASE_VER="${KIT_VER%%-*}"
    STABLE_VER=$(grep -oE '<sparkle:shortVersionString>[0-9][0-9.]*</sparkle:shortVersionString>' "$DOCS/appcast.xml" 2>/dev/null | sed -E 's/<[^>]+>//g' | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | tail -1)
    echo "  appcast.xml latest stable    : ${STABLE_VER:-MISSING}"

    check_match "Info.plist" "$PLIST_VER" "$BASE_VER" "Version.swift without pre-release suffix"

    if [[ -z "$STABLE_VER" ]]; then
        fail "docs/appcast.xml has no sparkle:shortVersionString"
        EXIT_DRIFT=1
    else
        check_match "index.html JSON-LD" "$JSONLD_VER" "$STABLE_VER" "appcast.xml latest stable"
        check_match "index.html footer" "$INDEX_FOOTER_VER" "$STABLE_VER" "appcast.xml latest stable"
        check_match "pricing.html footer" "$PRICING_FOOTER_VER" "$STABLE_VER" "appcast.xml latest stable"
        if [[ "$KIT_VER" == "$BASE_VER" ]]; then
            check_match "Version.swift (stable build)" "$KIT_VER" "$STABLE_VER" "appcast.xml latest stable"
        fi
    fi
fi

# ─────────────────────────────────────────────
# 2. Live URL availability
# ─────────────────────────────────────────────
echo ""
echo "▶ Live URL check (vowrite.com)"

check_url() {
    local url="$1" label="$2"
    local code
    code=$(curl -s -o /dev/null -w "%{http_code}" -L --max-time 8 "$url" 2>/dev/null)
    if [[ "$code" == "200" ]]; then
        pass "$label → 200"
    else
        fail "$label → $code"
        EXIT_LINK=2
    fi
}

if command -v curl >/dev/null 2>&1; then
    check_url "https://vowrite.com/"            "/"
    check_url "https://vowrite.com/why"         "/why"
    check_url "https://vowrite.com/pricing"     "/pricing"
    check_url "https://vowrite.com/appcast.xml" "/appcast.xml"
else
    warn "curl unavailable — skipping live URL check"
fi

# ─────────────────────────────────────────────
# 3. Pricing freshness (>60 days warn)
# ─────────────────────────────────────────────
echo ""
echo "▶ Pricing freshness"

LAST_UPDATED_LINE=$(grep -E "Last updated:" "$PRICING_HTML" 2>/dev/null | head -1)
if [[ -z "$LAST_UPDATED_LINE" ]]; then
    fail "pricing.html has no 'Last updated:' footer"
    EXIT_DRIFT=1
else
    LAST_UPDATED_TEXT=$(echo "$LAST_UPDATED_LINE" | sed -E 's/.*Last updated: ([A-Za-z]+ [0-9]{4}).*/\1/')
    LAST_UPDATED_EPOCH=$(date -j -f "%B %Y" "$LAST_UPDATED_TEXT" "+%s" 2>/dev/null || echo 0)
    NOW_EPOCH=$(date "+%s")
    if [[ "$LAST_UPDATED_EPOCH" == "0" ]]; then
        warn "pricing.html: cannot parse 'Last updated' date '$LAST_UPDATED_TEXT'"
    else
        AGE_DAYS=$(( (NOW_EPOCH - LAST_UPDATED_EPOCH) / 86400 ))
        if [[ $AGE_DAYS -gt 60 ]]; then
            warn "pricing.html last audit was $AGE_DAYS days ago ($LAST_UPDATED_TEXT) — schedule Track A"
            EXIT_SOFT=3
        else
            pass "pricing.html audited $AGE_DAYS days ago ($LAST_UPDATED_TEXT)"
        fi
    fi
fi

# ─────────────────────────────────────────────
# 4. Nav consistency
# ─────────────────────────────────────────────
echo ""
echo "▶ Nav consistency"

for page in "$INDEX_HTML" "$PRICING_HTML"; do
    name=$(basename "$page")
    for route in pricing platforms; do
        if [[ "$route" == "pricing" ]]; then
            pattern='href="(\./|/)?pricing(\.html)?([?#][^"]*)?"'
        else
            pattern='href="(\./|/)?index.html#platforms"'
        fi
        if grep -qE "$pattern" "$page" 2>/dev/null; then
            pass "$name has a local $route nav link"
        else
            fail "$name missing a local $route nav link"
            EXIT_DRIFT=1
        fi
    done
done

if python3 "$PROJECT_ROOT/scripts/check-website.py"; then
    pass "Canonical content, consolidation mapping and compatibility entries are valid"
else
    fail "Website content or compatibility entries drifted"
    EXIT_DRIFT=1
fi

# ─────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════"
echo "  Pass: $PASS · Fail: $FAIL · Warn: $WARN"
echo "═══════════════════════════════════════"

# Priority of exit codes: drift > link > soft (soft only with --strict).
if [[ $EXIT_DRIFT -ne 0 ]]; then
    exit 1
fi
if [[ $EXIT_LINK -ne 0 ]]; then
    exit 2
fi
if [[ $EXIT_SOFT -ne 0 && $STRICT -eq 1 ]]; then
    exit 3
fi
exit 0

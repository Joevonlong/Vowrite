#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 scripts/check-website.py
case "${1:-}" in
    ""|--strict) ;;
    --live)
        for route in / /pricing /download /help /why /apps /translate /demo /appcast.xml /appcast-beta.xml; do
            curl -fsSL --max-time 15 -o /dev/null "https://vowrite.com$route" || exit 2
        done ;;
    *) echo "Usage: $0 [--strict|--live]" >&2; exit 64 ;;
esac

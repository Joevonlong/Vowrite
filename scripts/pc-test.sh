#!/usr/bin/env bash
# Run the website checks and the iOS/macOS parity check on the PC test machine (maintainers only).
# Only committed changes are tested; the run is limited to 5 minutes in the container.
#   scripts/pc-test.sh
# Allowed skips: 0. These checks have no skip mechanism; instead each one must print its completion line.
# Swift builds and unit tests are not covered (they need macOS).
set -euo pipefail
if [ "${1:-}" != --inside ] && [ "${1:-}" != --user ]; then
  [ $# -eq 0 ] || { echo "usage: scripts/pc-test.sh" >&2; exit 2; }
  cd "$(dirname "$0")/.."
  # HOME_DEVBOX, or a home-devbox checkout next to any parent of the main checkout.
  devbox="${HOME_DEVBOX:-}"
  if [ -z "$devbox" ]; then
    d="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)"
    while [ "$d" != / ]; do
      d="$(dirname "$d")"
      if [ -x "$d/home-devbox/mac/ci-run" ]; then devbox="$d/home-devbox"; break; fi
    done
  fi
  [ -x "$devbox/mac/ci-run" ] || { echo "pc-test: home-devbox (mac/ci-run) not found; set HOME_DEVBOX=<path>. Nothing was run locally." >&2; exit 2; }
  rc=0
  "$devbox/mac/ci-run" --name vowrite-pc-test --image 'mcr.microsoft.com/playwright:v1.62.0-noble@sha256:baed2032d533817f3dbe6425de795788430ba345e819a1201337009ba17c9d07' \
    --cmd 'timeout -k 10 300 bash scripts/pc-test.sh --inside' || rc=$?
  [ "$rc" -ne 255 ] || echo "pc-test: cannot reach the PC test machine (exit 255). Nothing was run locally." >&2
  exit "$rc"
fi

if [ "$1" = --inside ]; then  # root: copy the tree and drop to an ordinary user
  mkdir -p /tmp/work /tmp/home /cache/npm
  cp -a /workspace/. /tmp/work
  chown -R pwuser:pwuser /tmp/work /tmp/home /cache
  cd /tmp/work
  exec setpriv --reuid=pwuser --regid=pwuser --init-groups env HOME=/tmp/home bash scripts/pc-test.sh --user
fi

# Keep the Playwright version equal to the image tag.
npm install --prefix /tmp/deps --no-audit --no-fund --no-save playwright@1.62.0 axe-core@4.14.1
export WEBSITE_NODE_PATH=/tmp/deps/node_modules

# Run all three even if one fails; return the first failing exit code.
rc=0
step() {
  local done_line="$1" r=0; shift
  echo "=== $*"
  "$@" 2>&1 | tee /tmp/step.log || r=$?
  if [ "$r" -eq 0 ] && ! grep -q -- "$done_line" /tmp/step.log; then
    echo "pc-test: completion line missing: $done_line" >&2; r=1
  fi
  echo "pc-test: $* -> exit $r"
  [ "$rc" -ne 0 ] || rc=$r
}
step 'Website checks:' python3 scripts/check-website.py
step '"interactions":' bash scripts/check-website-browser.sh
step 'No parity gaps found' bash scripts/check-parity.sh
exit "$rc"

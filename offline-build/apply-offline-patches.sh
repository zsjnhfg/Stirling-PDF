#!/usr/bin/env bash
# Re-applies the offline-build patch series onto a freshly synced upstream tree.
#
# Usage:
#   git fetch upstream && git reset --hard upstream/main     # or rebase
#   bash offline-build/apply-offline-patches.sh
#
# Each patch is applied with `git apply -3` so conflicts keep both sides in the
# index (look for <<<<<<< markers), which is what you want when upstream has
# rewritten one of the files. Resolve by keeping upstream's new logic and
# re-doing the offline treatment described in OFFLINE_BUILD.md section 3/4.
set -uo pipefail

cd "$(dirname "$0")/.."
DIR="offline-build/patches"
FAILED=0

for patch in "$DIR"/*.patch; do
  [ -e "$patch" ] || { echo "no patches found in $DIR"; exit 1; }
  printf '== %s\n' "$(basename "$patch")"
  if git apply -3 --verbose "$patch" 2>&1 | tail -5; then
    echo "   applied"
  else
    echo "   CONFLICT - resolve manually, then: git add -A && git apply --continue is NOT needed"
    FAILED=1
  fi
done

if [ "$FAILED" -ne 0 ]; then
  echo
  echo "Some patches did not apply cleanly. Read OFFLINE_BUILD.md section 8.3 and re-do those"
  echo "items by hand; the guard rail is that the build must still come up with"
  echo "'OFFLINE MODE active' and verify-offline.mjs must report zero external requests."
  exit 1
fi

echo
echo "All patches applied. Next:"
echo "  gradle -PSTIRLING_FLAVOR=core -PbuildWithFrontend=true :stirling-pdf:bootJar"
echo "  node offline-build/verify-offline.mjs"

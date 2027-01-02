#!/bin/bash
# Measures what a running focus timer takes, in another version and in this one, turn by turn.
#   scripts/compare-focus.sh <commit> [rounds]
# It opens the drawer for about half a minute each time. Leave the Mac alone meanwhile.
set -euo pipefail
cd "$(dirname "$0")/.."
OTHER="${1:?Give a commit to compare with}" ROUNDS="${2:-2}"
WORK="$(mktemp -d)"
trap 'git worktree remove --force "$WORK/other"; rm -rf "$WORK"' EXIT
git worktree add --detach "$WORK/other" "$OTHER" > /dev/null
# The other version may be older than the measurement.
cp Sources/CaptureMemory/* "$WORK/other/Sources/CaptureMemory/"
for folder in "$WORK/other" .; do (cd "$folder" && swift build -c release --product CaptureMemory 2>&1 | tail -1); done
OLD="$(cd "$WORK/other" && swift build -c release --show-bin-path)" NEW="$(swift build -c release --show-bin-path)"
for round in $(seq "$ROUNDS"); do
  for version in "$OLD" "$NEW"; do
    [ "$version" = "$OLD" ] && echo "== round $round, $(git rev-parse --short "$OTHER")" || echo "== round $round, this version"
    MallocLargeCache=0 MallocSpaceEfficient=1 "$version/CaptureMemory" focus
  done
done

#!/bin/bash
# Prints what the update window shows for a version: its own notes, and below them those of every version that somebody
# may have skipped, the newest first. The app leaves out what the person has already.
#   scripts/release-notes.sh 0.11.0
set -euo pipefail
cd "$(dirname "$0")/../docs/releases"
VERSION="${1:?Give the version, such as 0.11.0}"
[ -f "$VERSION.md" ] || { echo "docs/releases/$VERSION.md is missing." >&2; exit 1; }
# These tell everything since the release before them, so nothing older is needed.
COMPLETE=" 0.6.0 0.10.4 "

FOUND=""
for name in $(ls -- *.md | sed 's/\.md$//' | sort -t. -k1,1nr -k2,2nr -k3,3nr); do
  if [ "$name" = "$VERSION" ]; then FOUND=1; elif [ -n "$FOUND" ]; then echo; fi
  [ -n "$FOUND" ] || continue
  printf '## %s\n\n' "$name"
  cat "$name.md"
  case "$COMPLETE" in *" $name "*) break ;; esac
done

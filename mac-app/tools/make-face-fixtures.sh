#!/bin/bash
# Records the Node deck's faces in both key themes. Run from anywhere.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/mac-app/Tests/DeckKitTests/Fixtures"
for theme in light dark; do
  home="$(mktemp -d)"
  mkdir -p "$home/Library/Application Support/ClaudeDeck"
  echo "{\"keyTheme\":\"$theme\"}" > "$home/Library/Application Support/ClaudeDeck/config.json"
  HOME="$home" node "$ROOT/mac-app/tools/make-face-fixtures.js" > "$OUT/faces-$theme.json"
  rm -rf "$home"
done
echo "wrote $OUT/faces-light.json and faces-dark.json"

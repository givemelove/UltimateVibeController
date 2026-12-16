#!/bin/bash
# Builds N1 Deck.app into mac-app/build and signs it.
#
#   ./build.sh                 release build, signed with your "Apple Development" identity
#   SIGN_IDENTITY=- ./build.sh ad-hoc signature (Accessibility must then be granted again after each build)
#
# A stable signing identity matters: macOS ties the Accessibility grant to it, so a
# rebuild signed the same way keeps the grant.
set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="${SIGN_IDENTITY:-Apple Development}"
APP="build/N1 Deck.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/N1Deck"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
# The Claude Code hook, which Setup and health installs into ~/.claude/hooks.
mkdir -p "$APP/Contents/Resources"
cp ../hooks/claude-deck-hook.mjs "$APP/Contents/Resources/"
cp "$BIN" "$APP/Contents/MacOS/N1Deck"
codesign --force --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $PWD/$APP"

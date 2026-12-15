#!/bin/bash
# Builds N1 Deck.app and installs it in ~/Applications. No admin rights needed.
#
#   ./install.sh               build, sign and install (does not start it)
#
# The Node deck's LaunchAgent is left alone. Only one driver can hold the pad: the app waits
# while the Node deck runs and takes the pad as soon as it stops. To switch over:
#
#   launchctl bootout "gui/$(id -u)/com.vibecontroller.deck"     # stop the Node deck
#   open "$HOME/Applications/N1 Deck.app"                         # start the app, then turn on Start at Login in its menu
#
# To go back to the Node deck: quit N1 Deck from its menu (and turn Start at Login off), then
#
#   launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.vibecontroller.deck.plist"
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
DEST="$HOME/Applications/N1 Deck.app"
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "build/N1 Deck.app" "$DEST"
echo "Installed $DEST"
echo "On first start, allow N1 Deck in System Settings > Privacy & Security > Accessibility."

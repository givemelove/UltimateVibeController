#!/bin/bash
# Builds N1 Deck.app and installs it in ~/Applications. No admin rights needed.
#
#   ./install.sh               build, sign and install (does not start it)
#
# The Node deck's LaunchAgent is left alone. Only one driver can hold the pad: the app waits
# while the Node deck runs and takes the pad as soon as it stops. The switch-over steps are
# printed at the end.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
DEST="$HOME/Applications/N1 Deck.app"
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "build/N1 Deck.app" "$DEST"
REPO="$(cd .. && pwd)"
cat <<MSG
Installed $DEST

To switch from the Node deck to the app:
  "$REPO/install.sh" --uninstall      stops the Node deck and removes its login item
  open "$DEST"                        then turn on Start at Login in the app's menu
On first start, allow N1 Deck in System Settings > Privacy & Security > Accessibility.

To go back to the Node deck: quit N1 Deck from its menu (turn Start at Login off first), then
  "$REPO/install.sh"
MSG

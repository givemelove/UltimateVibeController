# N1 Deck (menu bar app)

A native macOS menu bar app that drives the VSD N1 pad, replacing the Node deck in `src/`.
The Node deck stays in the repo unchanged. The Claude Code hook (`hooks/claude-deck-hook.mjs`)
is shared: Claude Code runs it, and both decks read the state files it writes.

Status: every Node deck feature that works on macOS is ported and tested without the pad
(slots, paging, the action keys, Model, Needs you, Project, Voice, Stop, the effort knob and
its strip screens). It still needs a check on the real pad before it replaces the Node deck.
Remote PCs, Remote Desktop following and the Ship key are not carried over.

## Config file and orientation

Everything the app uses lives in one file, `~/Library/Application Support/ClaudeDeck/deck.json`:
a list of devices (how the pad sits, brightness, the active profile), a list of profiles (key
theme and pages of bindings) and the settings. The first run builds it from v0.1's `layout.json`
(or the v0.1 default) and `config.json`. It only reads those two files, so the Node deck keeps
working from `config.json` and you can go back.

Bindings are stored per physical control, as the pad sits upright (knob at the top right): `keys`
lists the 15 keys row by row from the top left, `round` the two round buttons in the order the pad
reports them, `strip` the three bar regions left to right, then the `knob`. A key can carry its
own shortcut: `{"action": "approve", "keys": "#{ENTER}"}`. Settings the file leaves out take their
defaults, and `shortcuts` holds only the ones you change (SendKeys form: # Cmd, ^ Ctrl, % Option, + Shift).

Settings… (Cmd+,) in the menu opens the settings window. The Pad pane draws the pad turned the way
it sits, with the faces the pad shows. Click a control to see and change its action and shortcut,
drag a key onto another to swap them, and switch to Press to try the keys, round buttons and knob
from the window, with or without the pad plugged in (presses act on Claude exactly like the pad).
Every change shows on the pad at once and can be undone. The other panes hold the general,
session, voice and effort settings, Claude's shortcuts, and a Setup and health check list.

Pick the orientation from the menu bar (Orientation) or the General pane. It changes only the device's orientation,
never the bindings, and slots stay numbered in reading order as you see the pad. The window is the
way to change the file, but it stays plain JSON: a change saved by hand is picked up within a couple
of seconds, and a broken file keeps the last good config while the menu says what is wrong and where.

`N1Deck --preview out.png` draws the pad as you see it, without touching the pad.
`N1Deck --settings-png out.png [pane]` draws the settings window to a file and quits.

The plan and tickets are in the maintainer's issue tracker (spec "Native macOS menu bar app for the deck").

## Build and test

Needs Xcode (Swift 6) and macOS 15 or later.

```bash
swift test          # protocol golden tests and the rest, no pad needed
./build.sh          # builds and signs build/N1 Deck.app
```

`build.sh` signs with your "Apple Development" identity, so the Accessibility grant survives
rebuilds. Set `SIGN_IDENTITY=-` for an ad-hoc signature.

## Install and switch over

```bash
./install.sh
```

It builds, signs and copies the app to `~/Applications`, and prints the switch-over steps:
the repo's own `./install.sh --uninstall` stops the Node deck and removes its login item (a plain
`launchctl bootout` would bring it back at the next login), and `./install.sh` puts it back. Turn on **Start at Login** in the app's menu
once it runs. Allow N1 Deck under Privacy & Security > Accessibility, or the action keys cannot
press keys in Claude (the menu offers a shortcut to that setting while access is missing).

## One driver at a time

The app and the Node deck share `~/Library/Application Support/ClaudeDeck/deck.pid`. Whichever
starts second waits; the app keeps checking and takes the pad as soon as the other one stops.
Its log is `deck-app.log` in the same folder.

## Device safety

Same rules as the Node deck: never send `LOG` (there is no builder for it, and a test checks
that), send `CONNECT` before `MOD`, and do not install the vendor software.

## Fixtures from the Node deck

The tests compare the app with the Node deck: `protocol.json` holds the bytes `src/protocol.js`
sends, and `faces-light.json` / `faces-dark.json` the SVG `src/render.js` draws. Regenerate them
after changing those files:

```bash
mac-app/tools/make-face-fixtures.sh
HOME="$(mktemp -d)" node mac-app/tools/make-fixtures.js > mac-app/Tests/DeckKitTests/Fixtures/protocol.json
```

Run the second from the repo root. The empty `HOME` keeps your own `config.json` out of the fixtures.

## Trying a build without touching your config

`N1DECK_DIR` points the app at another folder instead of `ClaudeDeck`, for example a copy of it:

```bash
N1DECK_DIR=/tmp/deck "$(swift build --show-bin-path)/N1Deck" --preview /tmp/deck/pad.png
```

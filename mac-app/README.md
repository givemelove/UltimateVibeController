# N1 Deck (menu bar app)

A native macOS menu bar app that drives the VSD N1 pad, replacing the Node deck in `src/`.
The Node deck stays in the repo unchanged. The Claude Code hook (`hooks/claude-deck-hook.mjs`)
is shared: Claude Code runs it, and both decks read the state files it writes.

Status: every Node deck feature that works on macOS is ported and tested without the pad
(slots, paging, the action keys, Model, Needs you, Project, Voice, Stop, the effort knob and
its strip screens). It still needs a check on the real pad before it replaces the Node deck.
Remote PCs, Remote Desktop following and the Ship key are not carried over.

## Layout and orientation

The layout lives in `~/Library/Application Support/ClaudeDeck/layout.json`, written the way you
see the pad: one line per row. The first run writes today's Node deck layout, turned the way
config.json `rotate` says the pad sits (rotate and slotOrder are not used by the app). Slots are
numbered in reading order. A key can carry its own shortcut: `{"action": "approve", "keys": "#{ENTER}"}`.

Pick the orientation from the menu bar (Orientation). The keys stay on the same buttons and the
file is rewritten for the new view. Reload Layout picks up edits; a broken file keeps the last
good layout and shows the problem in the menu.

`N1Deck --preview out.png` draws the pad as you see it, without touching the pad.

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

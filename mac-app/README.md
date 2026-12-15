# N1 Deck (menu bar app)

A native macOS menu bar app that drives the VSD N1 pad, replacing the Node deck in `src/`.
The Node deck stays in the repo unchanged. The Claude Code hook (`hooks/claude-deck-hook.mjs`)
is shared: Claude Code runs it, and both decks read the state files it writes.

Status: work in progress. Today the app opens the pad and draws a test face on every key.
The plan and tickets are in the maintainer's issue tracker (spec "Native macOS menu bar app for the deck").

## Build and test

Needs Xcode (Swift 6) and macOS 15 or later.

```bash
swift test          # protocol golden tests and the rest, no pad needed
./build.sh          # builds and signs build/N1 Deck.app
```

`build.sh` signs with your "Apple Development" identity, so the Accessibility grant survives
rebuilds. Set `SIGN_IDENTITY=-` for an ad-hoc signature.

## One driver at a time

The app and the Node deck share `~/Library/Application Support/ClaudeDeck/deck.pid`. Whichever
starts second waits; the app keeps checking and takes the pad as soon as the other one stops.
Its log is `deck-app.log` in the same folder.

## Device safety

Same rules as the Node deck: never send `LOG` (there is no builder for it, and a test checks
that), send `CONNECT` before `MOD`, and do not install the vendor software.

## Protocol fixtures

`Tests/DeckKitTests/Fixtures/protocol.json` holds the bytes the Node protocol module sends.
Regenerate it after changing `src/protocol.js`:

```bash
HOME="$(mktemp -d)" node mac-app/tools/make-fixtures.js > mac-app/Tests/DeckKitTests/Fixtures/protocol.json
```

Run it from the repo root. The empty `HOME` keeps your own `config.json` out of the fixtures.

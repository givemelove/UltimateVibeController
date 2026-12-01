# Review: UltimateVibeController (Windows reference)

Source: https://github.com/DandanITman/UltimateVibeController (MIT). Reviewed 2026-11-30.

## What it does
Shows every Claude Code session (desktop app + interactive CLI) on the N1 pad. Six of the 15 LCD keys
are session slots colour-coded by state (working / needs you / done / seen / error / empty). Tap a slot to
jump to that session in the Claude desktop app. The other nine keys plus two round buttons and the knob
send actions: new session, approve (Ctrl+Enter), reject (Esc), ship ("push"), jump to whoever waited
longest, cycle project, cycle model (`/model`), `/plan`, page slots 1-6 / 7-12, voice dictation, stop,
and knob = `/effort` low..max.

## How it talks to the device
Plain Node on `node-hid` 3.1.2, opening the vendor collection (usage page 0xFFA0) of USB 5548:1002.
- Writes: 1025 bytes (report id 0 + payload + zero pad). Commands are `CRT\0\0` + tag (`CONNECT`, `MOD`,
  `DIS`, `LIG`, `CLE`, `BAT`, `STP`, ...).
- Init: CONNECT, CONNECT, MOD 0x33, DIS/LIG/CLE, STP, then CONNECT every 2 s. CONNECT before MOD or the
  pad stays in calculator mode.
- Images: 96x96 baseline JPEG <= 9000 bytes; BAT header, 1024-byte chunks, STP commit. Slots 1-15
  row-major from top-left; 16-18 are the strip screens.
- Input: 512-byte reports, `ACK..OK`, byte 9 = control id (0x01-0x0F keys, 0x1E/0x1F round buttons,
  0x23 knob press, 0x32/0x33 knob turn), byte 10 = press/release (always 0 on knob turn).
- Never send `LOG` (writes boot logo to ROM, can brick).
Rendering: SVG -> PNG via `@resvg/resvg-js` -> JPEG via `jpeg-js`.

## How it knows session state
A Claude Code hook (`hooks/claude-deck-hook.mjs`) writes one JSON state file per session on
SessionStart/UserPromptSubmit/Pre/PostToolUse/PermissionRequest/Stop/SessionEnd/Notification.
`store.js` merges those with the desktop app's `claude-code-sessions` records.

## Portability to macOS
| Part | Portable? |
|---|---|
| protocol.js, device.js, render.js, keymap.js | Yes, pure Node |
| hook | Yes, only the state dir path (`%LOCALAPPDATA%`) changes |
| store.js | Paths change: `~/Library/Application Support/Claude/claude-code-sessions` exists on this Mac |
| Session jump / new session | `claude://code/continue?session=...` deep links; `open` replaces it on macOS |
| Key sender (`sendkeys.ps1`) | Windows only. Needs a macOS replacement (AppleScript/osascript or CGEvent), plus Accessibility permission |
| Autostart (`install.ps1`) | Windows only. Replace with a LaunchAgent |
| Remote PCs over RDP | Windows-centric, optional |

## Confirmed on this Mac (read-only)
`hidutil list`: 5548:1002 "HOTSPOTEKUSB HID DEMO", interfaces at usage page 0xFFA0 (65440) and a
keyboard (page 1 usage 6). bcdDevice 2. Node 24.21 is installed.

## Mac Claude app shortcuts (found in Claude.app 7.37095.0, ion-dist.asar, 2026-12-01)
| Action | Mac shortcut | Notes |
|---|---|---|
| Allow tool card once | Cmd+Enter | Ignored while the message box has a draft, during dictation, within 400 ms of focus or card appearing, and the first press after the card appears without user input |
| Deny tool card | Cmd+. | Esc does not deny tool cards |
| Stop the turn | Esc | |
| Dictation | Cmd+D | Same key starts and stops |
| Clear message box | Cmd+A, Backspace | No dedicated shortcut |
| Plan card | Cmd+Enter accept, Cmd+Shift+Enter accept in default mode, Esc reject | |
| Question card | digits 1-9 | |
No menu item or URL approves or denies. `claude://code/needs-input` opens the waiting session.

# n1_controller

macOS controller for the VSD Inside N1 macro pad (USB `5548:1002`) that drives Claude Code sessions.
Based on DandanITman/UltimateVibeController (Windows). See `docs/reference-review.md`.

## Device safety

- Never send the `LOG` command. It writes the boot logo to ROM and can brick the pad.
- Do not install the VSD Inside vendor software.
- Send `CONNECT` before `MOD`, or the pad stays in calculator mode.

## Agent skills

### Issue tracker

Issues live in the maintainer's Plane project, reached through a locally configured `plane` MCP server. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

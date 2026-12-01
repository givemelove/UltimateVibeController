# Issue tracker: Plane

Issues for this repo live in the maintainer's private Plane project. The workspace and project are
configured locally in the `plane` MCP server, not in this repo; ask the maintainer if it is not set up.

## Conventions

- One work item per ticket. Specs that span several tickets are a parent work item with child items
  (`workitem update` with `parent=<id>`), or a Plane page linked from the parent.
- Triage state is a Plane label. The label names are in `triage-labels.md`; all five exist in the project.
- Conversation goes in work item comments (`workitem_comment`).

## When a skill says "publish to the issue tracker"

Create a work item with `workitem create` in the configured project, apply `needs-triage` unless the skill sets a
different triage role, and report its identifier.

## When a skill says "fetch the relevant ticket"

`workitem retrieve` by identifier or id, then read its comments with `workitem_comment list`.

## Wayfinding operations

Used by `/wayfinder`.

- **Map**: a parent work item named `Map: <effort>` whose description holds Notes / Decisions so far / Fog.
- **Child ticket**: a child work item of the map. Put the ticket type (`research`/`prototype`/`grilling`/`task`)
  on the first line of the description as `Type: <type>`.
- **Blocking**: a `blocked_by` work item relation.
- **Frontier**: open, unblocked, unassigned children of the map; lowest sequence number wins.
- **Claim**: assign it and move it to the In Progress state before any work.
- **Resolve**: add the answer as a comment headed `Answer`, move it to Done, and append a one-line pointer
  to the map's Decisions so far.

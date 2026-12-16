// Builds a fake home folder of Claude app records, hook state files and transcripts, runs the
// Node deck's session store over it, and records both the files and what the store made of
// them. The Swift store is tested against the same files. Run from anywhere:
//
//   node mac-app/tools/make-store-fixtures.js > mac-app/Tests/DeckKitTests/Fixtures/store.json
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const NOW = 1_800_000_000_000;
const MIN = 60_000, HOUR = 60 * MIN, DAY = 24 * HOUR;
const home = fs.mkdtempSync(path.join(os.tmpdir(), 'deck-store-'));
process.env.HOME = home;
Date.now = () => NOW;

const files = [];
function put(rel, obj, mtimeMs = NOW - MIN) {
  const file = path.join(home, rel);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const text = typeof obj === 'string' ? obj : JSON.stringify(obj);
  fs.writeFileSync(file, text);
  fs.utimesSync(file, mtimeMs / 1000, mtimeMs / 1000);
  files.push({ path: rel, text, mtimeMs });
}

const REC = 'Library/Application Support/Claude/claude-code-sessions/acct/org';
const STATE = 'Library/Application Support/ClaudeDeck/state';
const GIT = '/Users/x/git';
function rec(id, o) {
  const j = { sessionId: id, cliSessionId: `cli-${id}`, title: `Title ${id}`, cwd: `${GIT}/alpha`, createdAt: NOW - DAY, ...o };
  put(`${REC}/${id}.json`, j, o.mtimeMs || j.lastActivityAt || NOW - MIN);
}
function hook(key, o) {
  put(`${STATE}/${key}.json`, { key, hostSessionId: key.startsWith('local_') ? key : '', cliSessionId: `cli-${key}`, cwd: `${GIT}/alpha`, detail: '', firstPrompt: '', ...o });
}
function transcript(cwd, cli, mtimeMs) {
  put(`.claude/projects/${cwd.replace(/[^A-Za-z0-9]/g, '-')}/${cli}.jsonl`, '{}\n', mtimeMs);
}

put('Library/Application Support/ClaudeDeck/config.json', { slotCount: 6, windowHours: 12, projectCount: 3 });
put('Library/Application Support/ClaudeDeck/slots.json', {
  slots: ['local_B', 'local_gone', 'local_A', null, null, null],
  hidden: { local_C: NOW - 40 * MIN, local_old: NOW - 9 * DAY },
  project: null,
});

// Working, from the hook.
rec('local_A', { lastActivityAt: NOW - 30 * MIN, lastFocusedAt: NOW - 31 * MIN, model: 'claude-opus-5', effort: 'high' });
hook('local_A', { state: 'working', at: NOW - 30_000 });
// Needs you: a permission prompt.
rec('local_B', { cwd: `${GIT}/beta`, lastActivityAt: NOW - 50 * MIN, lastFocusedAt: NOW - 51 * MIN });
hook('local_B', { state: 'input', detail: 'Allow Bash?', cwd: `${GIT}/beta`, at: NOW - 5 * MIN });
// Done and looked at since: seen. Hidden in slots.json with no new activity, so it stays hidden.
rec('local_C', { lastActivityAt: NOW - 40 * MIN, lastFocusedAt: NOW - 1 * MIN, completedTurns: 3,
  postTurnSummary: { status_category: 'completed', status_detail: 'all done' }, postTurnSummaryFor: 'u1', lastAssistantUuid: 'u1' });
// Needs input from the app's own summary, no hook.
rec('local_D', { cwd: `${GIT}/beta`, lastActivityAt: NOW - 70 * MIN, lastFocusedAt: NOW - 2 * HOUR,
  postTurnSummary: { status_category: 'needs_input', status_detail: 'which one?', needs_action: 'Pick an option' } });
// Blocked, with a stopped hook and a fresh summary.
rec('local_E', { cwd: `${GIT}/gamma`, lastActivityAt: NOW - 80 * MIN, lastFocusedAt: NOW - 3 * HOUR,
  postTurnSummary: { status_category: 'blocked', status_detail: 'waiting' }, postTurnSummaryFor: 'u9', lastAssistantUuid: 'u9' });
hook('local_E', { state: 'stopped', cwd: `${GIT}/gamma`, at: NOW - 81 * MIN });
// Archived: never shown.
rec('local_F', { lastActivityAt: NOW - 10 * MIN, lastFocusedAt: NOW - 9 * MIN, isArchived: true });
// Old: outside the 12 h window, but its project still counts.
rec('local_G', { cwd: `${GIT}/delta`, lastActivityAt: NOW - 3 * DAY, lastFocusedAt: NOW - 3 * DAY });
// No hook, but the transcript was written 5 s ago: working.
rec('local_H', { cwd: `${GIT}/beta`, lastActivityAt: NOW - 90 * MIN, latestUserFrameAt: NOW - 45_000, lastFocusedAt: NOW - 4 * HOUR });
transcript(`${GIT}/beta`, 'cli-local_H', NOW - 5_000);
// A terminal session in a worktree: only the hook knows it.
hook('cli_I', { state: 'working', cwd: `${GIT}/gamma/.claude/worktrees/feature`, firstPrompt: 'Refactor the parser', at: NOW - 2 * MIN });
// Ended: gone.
rec('local_J', { lastActivityAt: NOW - 100 * MIN, lastFocusedAt: NOW - 5 * HOUR });
hook('local_J', { state: 'ended', at: NOW - 99 * MIN });
// A terminal session whose working state went stale 20 minutes ago.
hook('cli_K', { state: 'working', cwd: `${GIT}/epsilon`, at: NOW - 20 * MIN });
// A worktree session: the project is the main repo.
rec('local_L', { cwd: `${GIT}/alpha/.claude/worktrees/x`, gitAnchors: { commonDir: `${GIT}/alpha/.git` },
  lastActivityAt: NOW - 110 * MIN, lastFocusedAt: NOW - 6 * HOUR, completedTurns: 1 });
// An API error.
rec('local_M', { cwd: `${GIT}/gamma`, lastActivityAt: NOW - 120 * MIN, lastFocusedAt: NOW - 7 * HOUR });
hook('local_M', { state: 'error', detail: 'overloaded', cwd: `${GIT}/gamma`, at: NOW - 3 * MIN });
// Idle: a fresh session with no turns.
rec('local_N', { cwd: `${GIT}/beta`, lastActivityAt: NOW - 130 * MIN, lastFocusedAt: NOW - 8 * HOUR });

const { Store, snapshot, loadConfig } = require('../../src/store');

function dump(st) {
  const session = s => ({ key: s.key, hostId: s.hostId, cliSessionId: s.cliSessionId || '', title: s.title, project: s.project,
    root: s.root || '', effort: s.effort || '', model: s.model || '', lastActivity: s.lastActivity, state: s.state, since: s.since, detail: s.detail });
  return {
    slots: [...st.slots], hidden: { ...st.hidden }, project: st.project, overflow: st.overflow,
    projects: st.projects, focused: st.focused ? st.focused.id : null,
    sessions: [...st.sessions.values()].map(session), all: [...st.all.keys()],
    needsMe: st.needsMe().map(s => s.key), needsElsewhere: st.needsMe(false).map(s => s.key),
    projectFolder: st.projectFolder(),
  };
}

const st = new Store(() => {});
const steps = [];
const step = (action, fn) => { fn(); st.apply(snapshot(loadConfig())); steps.push({ action, state: dump(st) }); };
step('apply', () => {});
step('hide first slot', () => st.hide(st.slots[0]));
step('cycle project', () => st.cycleProject());
step('cycle project', () => st.cycleProject());
step('clear project', () => st.clearProject());

process.stdout.write(JSON.stringify({ now: NOW, files, steps }, null, 1) + '\n');
fs.rmSync(home, { recursive: true, force: true });

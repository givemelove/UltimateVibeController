// Records the SVG the Node deck draws for a set of faces, so the Swift faces can be tested
// against it string for string. render.js reads keyTheme once at load, so run it once per
// theme, each with a throwaway HOME (from the repo root):
//
//   mac-app/tools/make-face-fixtures.sh
//
// Every face is drawn at 96 px. "now" is fixed so the slot ages are stable.
const NOW = 1_800_000_000_000;
Date.now = () => NOW;
const R = require('../../src/render');
R.setKeySize(96);

const cases = [];
const add = (face, args, svg) => cases.push({ face, args, svg });

for (const [name, label] of [['new', 'New'], ['approve', 'Approve'], ['reject', 'Reject'], ['archive', 'Archive'],
  ['compact', 'Compact'], ['voice', 'Voice'], ['stop', 'Stop'], ['next', 'All clear']]) {
  add('command', { name, label }, R.commandFace(name, label));
}
add('command', { name: 'next', label: 'Needs you', accent: R.COLORS.input, badge: '3' },
  R.commandFace('next', 'Needs you', { accent: R.COLORS.input, badge: '3' }));
add('command', { name: 'next', label: 'Needs you', accent: R.COLORS.error, badge: '12' },
  R.commandFace('next', 'Needs you', { accent: R.COLORS.error, badge: '12' }));
add('command', { name: 'approve', label: 'Approve', dim: true }, R.commandFace('approve', 'Approve', { dim: true }));

add('slot', null, R.slotFace(null, 0));
const titles = ['Fix the login bug', 'Refactor the very long session title that wraps over lines', 'Supercalifragilisticexpialidocious word', 'Tom & Jerry <tag> "q"', ''];
const ages = [0, 59_000, 90_000, 3 * 3600_000, 50 * 3600_000];
let k = 0;
for (const state of ['idle', 'working', 'done', 'input', 'error', 'seen']) {
  for (const tick of [0, 1, 2]) {
    const title = titles[k % titles.length];
    const age = ages[k % ages.length];
    const slot = { state, title, project: k % 2 ? 'n1_controller' : 'a-very-long-project-name', since: NOW - age, index: k % 7 };
    add('slot', { state, title, project: slot.project, ageMs: age, index: slot.index, tick }, R.slotFace(slot, tick));
    k++;
  }
}

for (const level of [...R.EFFORTS, 'bogus', '']) {
  for (const pending of [false, true]) {
    for (const tick of [0, 1]) add('effort', { level, pending, tick }, R.effortFace(level, pending, tick));
  }
}

const here = { label: 'THIS PC', remote: false, forced: false, online: true };
for (const [page, pages, overflow] of [[0, 1, 0], [0, 2, 0], [1, 3, 4], [7, 8, 0]]) {
  add('page', { page, pages, overflow }, R.pageFace(page, pages, overflow, here, 6));
}

for (const [name, index, total, needsHere, needsElsewhere] of [['', 0, 0, 0, 0], ['', 0, 3, 2, 1], ['n1', 0, 5, 0, 0],
  ['n1_controller', 1, 5, 3, 2], ['strategic-knowledge-base', 4, 5, 0, 7], ['abcdefghi', 2, 3, 1, 0]]) {
  add('project', { name, index, total, needsHere, needsElsewhere }, R.projectFace(name, index, total, needsHere, needsElsewhere));
}

for (const model of ['claude-opus-5', 'claude-sonnet-5-5', 'claude-haiku-5-5', 'claude-fable-5-2', 'opus', 'gpt-something-long', '']) {
  for (const pending of [false, true]) add('model', { model, pending }, R.modelFace(model, pending));
}

for (const level of R.EFFORTS) {
  for (const pending of [false, true]) add('strip', { action: 'effort', level, pending }, R.stripFace('effort', { level, pending }));
}
add('strip', { action: 'effort' }, R.stripFace('effort', {}));
for (const tick of [0, 1]) add('strip', { action: 'voice', listening: true, tick }, R.stripFace('voice', { listening: true, tick }));
add('strip', { action: 'voice', listening: false }, R.stripFace('voice', { listening: false }));
add('strip', { action: 'stop' }, R.stripFace('stop'));

add('blank', {}, R.frame(''));

process.stdout.write(JSON.stringify({ now: NOW, cases }, null, 1) + '\n');

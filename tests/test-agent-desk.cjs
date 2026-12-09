const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const nodes = new Map();
const classes = new Set();
const document = {
  getElementById(id) {
    if (!nodes.has(id)) nodes.set(id, { textContent: '', innerHTML: '', addEventListener() {} });
    return nodes.get(id);
  },
  body: { classList: {
    toggle(name, on) { if (on) classes.add(name); else classes.delete(name); },
    contains(name) { return classes.has(name); }
  } },
  querySelectorAll() { return []; }
};
const context = { window: {}, document };
vm.runInNewContext(fs.readFileSync('web/display/agents.js', 'utf8'), context);
const desk = context.window.AgentDesk;
const now = Date.now();
desk.render({ updatedAt: now, sessions: [
  { id: 'one', runner: 'claude', project: '<script>bad()</script>', state: 'running', updatedAt: now, startedAt: now - 60000, source: 'report' },
  { id: 'two', runner: 'claude', project: 'Needs approval', state: 'waiting', updatedAt: now, source: 'report' },
  { id: 'three', runner: 'codex', project: 'Old waiting', state: 'stale', reportedState: 'waiting', updatedAt: now - 300000 }
], recent: [] });
assert.equal(nodes.get('agent-live').textContent, '1 working');
assert.match(nodes.get('agent-attention').textContent, /^2 need attention/);
assert.match(nodes.get('agent-rows').innerHTML, /Needs approval/);
assert.doesNotMatch(desk.detail('claude'), /<script>/);
assert.match(desk.detail('claude'), /&lt;script&gt;/);
assert.match(nodes.get('agent-rows').innerHTML, /Not connected/);
// One row per session (three here) plus a quiet row for the desk with no session.
assert.equal((nodes.get('agent-rows').innerHTML.match(/class="agent-row"/g) || []).length, 4);
assert.doesNotMatch(nodes.get('agent-rows').innerHTML, /\+\d+ sessions?/);
// Attention seekers sort above running work.
assert.ok(nodes.get('agent-rows').innerHTML.indexOf('Needs approval') < nodes.get('agent-rows').innerHTML.indexOf('&lt;script&gt;'));
desk.render({ updatedAt: now, sessions: [{ id: 'deep', runner: 'claude', model: 'deepseek-flash', project: 'Coordinator', state: 'observed', updatedAt: now }], recent: [] });
assert.match(nodes.get('agent-rows').innerHTML, /deepseek-flash via Claude Code/);
assert.match(desk.detail('deepseek'), /Coordinator/);
assert.doesNotMatch(desk.detail('claude'), /Coordinator/);
// A failed turn from yesterday is history, not a current blocker: #610's old
// ipad-610 session must not outrank live work, count as attention, or keep a live row.
desk.render({ updatedAt: now, sessions: [
  { id: 'oldfail', runner: 'claude', project: 'ipad-610', state: 'failed', updatedAt: now - 22 * 3600 * 1000, source: 'report' },
  { id: 'live', runner: 'claude', project: 'matchbox-dashboard', state: 'running', updatedAt: now, startedAt: now - 60000, source: 'report' }
], recent: [] });
assert.equal(nodes.get('agent-attention').textContent, 'No reported blockers');
assert.doesNotMatch(nodes.get('agent-rows').innerHTML, /ipad-610/);
assert.match(nodes.get('agent-rows').innerHTML, /matchbox-dashboard/);
assert.doesNotMatch(nodes.get('agent-attention').textContent, /need attention/);
// A fresh failure is still a current blocker and sorts above running work.
desk.render({ updatedAt: now, sessions: [
  { id: 'newfail', runner: 'codex', project: 'sync-broke', state: 'failed', updatedAt: now - 60000, source: 'report' },
  { id: 'live', runner: 'claude', project: 'matchbox-dashboard', state: 'running', updatedAt: now, source: 'report' }
], recent: [] });
assert.match(nodes.get('agent-attention').textContent, /^1 need attention/);
assert.ok(nodes.get('agent-rows').innerHTML.indexOf('sync-broke') < nodes.get('agent-rows').innerHTML.indexOf('matchbox-dashboard'));
desk.disconnected();
assert.equal(nodes.get('agent-live').textContent, 'Connection lost');
desk.render(null);
assert.equal(classes.has('agent-mode'), false);
console.log('Agent renderer: attention priority, stale alerts, escaping, empty state, offline and disabled states passed');

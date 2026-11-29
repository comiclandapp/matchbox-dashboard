const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const nodes = new Map(), classes = new Set(), requests = [];
const document = {
  getElementById(id) {
    if (!nodes.has(id)) nodes.set(id, { innerHTML: '', textContent: '', hidden: false, events: {}, addEventListener(k, fn) { this.events[k] = fn; } });
    return nodes.get(id);
  },
  body: { classList: { toggle(name, on) { if (on) classes.add(name); else classes.delete(name); } } }
};
class Request {
  constructor() { requests.push(this); }
  open() {}
  send() {}
}
const context = { window: {}, document, XMLHttpRequest: Request, setTimeout() { return 1; }, clearTimeout() {}, Date };
vm.runInNewContext(fs.readFileSync('web/display/board.js', 'utf8'), context);
const board = context.window.BoardDesk;
board.enable(true);
const request = requests[0];
request.status = 200;
request.responseText = JSON.stringify({ total: 196, checkedAt: Date.now(), counts: { doing: 3, blocked: 1 }, cards: [
  { id: '10', title: '<img src=x onerror=bad()>', status: 'doing', owner: 'claude-ios', platform: 'iOS', branch: '-', notes: '<script>secret</script>' },
  { id: '11', title: 'Waiting for API', status: 'blocked', owner: 'codex', platform: 'Server', branch: '-', notes: 'Reason' },
  { id: '12', title: 'Resume after credits', status: 'doing', owner: 'codex', platform: 'Android', branch: '-', notes: 'Waiting', startAfter: new Date(Date.now() + 42 * 60000).toISOString(), hold: 'codex credits' },
  { id: '13', title: 'Overdue start', status: 'doing', owner: 'codex', platform: 'Android', branch: '-', notes: 'Waiting', startAfter: new Date(Date.now() - 60000).toISOString(), hold: 'needs a person' }
] });
request.onload();
assert.match(nodes.get('board-tasks').innerHTML, /&lt;img/);
assert.doesNotMatch(nodes.get('board-tasks').innerHTML, /<img/);
assert.match(nodes.get('board-tasks').innerHTML, /in 4[12]m · codex credits/);
assert.match(nodes.get('board-tasks').innerHTML, /⚠ due/);
assert.match(board.detail('12'), /Earliest start/);
assert.match(board.detail('13'), /Due/);
assert.match(board.detail('10'), /&lt;script&gt;/);
nodes.get('board-tabs').events.click({ target: { closest() { return { getAttribute() { return 'blocked'; } }; } } });
assert.match(nodes.get('board-tasks').innerHTML, /Waiting for API/);
assert.doesNotMatch(nodes.get('board-tasks').innerHTML, /onerror/);
board.disconnected();
assert.match(nodes.get('board-message').textContent, /unreachable/);
assert.match(nodes.get('board-tasks').innerHTML, /Waiting for API/);
board.enable(false);
assert.equal(classes.has('board-mode'), false);
// The agent desk owns the left half of the stage; the task board sits under the clock in the right column.
const page = fs.readFileSync('web/display/index.html', 'utf8');
const stage = page.slice(page.indexOf('id="stage"'), page.indexOf('</main>'));
const info = stage.slice(stage.indexOf('id="info"'));
assert.ok(stage.indexOf('id="agent-desk"') < stage.indexOf('id="info"'), 'agent desk is left of the info column');
assert.ok(info.indexOf('id="task-board"') > info.indexOf('id="clock"'), 'task board sits below the clock');
console.log('Task board: status filters, metadata escaping, task details, cached offline view, disabled state and agent-desk left placement passed');

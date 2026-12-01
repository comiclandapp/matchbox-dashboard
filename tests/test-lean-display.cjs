const assert = require('node:assert/strict');
const fs = require('node:fs');

const manager = fs.readFileSync('web/manager/index.html', 'utf8');
const managerCss = fs.readFileSync('web/manager/manager.css', 'utf8');
const agentsCss = fs.readFileSync('web/display/agents.css', 'utf8');
const app = fs.readFileSync('web/display/app.js', 'utf8');
const main = fs.readFileSync('mac/Sources/Plinth/main.swift', 'utf8');
const presence = fs.readFileSync('mac/Sources/Plinth/Presence.swift', 'utf8');
const displayIndex = fs.readFileSync('web/display/index.html', 'utf8');

const retired = ['sports', 'news', 'youtube', 'anime', 'bluesky', 'steam', 'exchange', 'kanji', 'radar', 'slickdeals'];

for (const name of retired) {
  assert.doesNotMatch(manager, new RegExp(`<a href="#${name}"`), `nav link to retired ${name}`);
  assert.match(manager, new RegExp(`<section id="${name}" class="retired">`), `retired section ${name}`);
}
assert.match(managerCss, /\.retired \{ display: none !important; \}/);

// The clock still needs its weather, and the world clock stays.
assert.match(manager, /<section id="weather">/);
assert.match(manager, /<section id="worldclock">/);

// Card settings and their preview controls are gone; the desk is always on.
assert.doesNotMatch(manager, /data-key="cards\./);
assert.doesNotMatch(manager, /id="btn-next"/);
assert.doesNotMatch(manager, /data-key="agents\.enabled"/);
assert.doesNotMatch(manager, /data-key="cycleSeconds"/);

// Away mode is the clock and weather, never the retired card stack. The stage collapses
// to one column so the clock fills it.
assert.doesNotMatch(agentsCss, /body\.agent-mode\.standby #card/);
assert.match(agentsCss, /body\.agent-mode\.standby #stage \{ grid-template-columns: 1fr; grid-template-rows: 1fr; \}/);
// A locked Mac is still up, so only real sleep or logout raises standby (row #375).
assert.match(app, /presence === "sleeping" \|\| presence === "loggedOut" \|\| presence === "quitting"/);
assert.match(displayIndex, /<body class="day agent-mode">/);
assert.doesNotMatch(app, /directSports/);
assert.match(app, /function buildSlides\(\) \{\n    \/\/ This build shows the agent desk/);

// The Mac only fetches weather; the card feed services stay off.
assert.doesNotMatch(main, /MediaFeeds\.shared\.start/);
assert.doesNotMatch(main, /ExtraFeeds\.shared\.start/);
assert.doesNotMatch(main, /MoreFeeds\.shared\.start/);
for (const file of [main, presence]) {
  assert.doesNotMatch(file, /MediaFeeds\.shared\.refreshAll/);
  assert.doesNotMatch(file, /ExtraFeeds\.shared\.refreshAll/);
  assert.doesNotMatch(file, /MoreFeeds\.shared\.refreshAll/);
}
assert.doesNotMatch(main, /agents\.enabled/);
assert.match(main, /body\["agents"\] = AgentMonitor\.shared\.snapshot/);

console.log('Lean dashboard: retired card sections and settings are hidden, away mode is clock and weather, and the unused feed services are not started');

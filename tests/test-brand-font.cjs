const assert = require('node:assert/strict');
const fs = require('node:fs');

const display = fs.readFileSync('web/display/index.html', 'utf8');
const manager = fs.readFileSync('web/manager/index.html', 'utf8');

assert.match(display, /<title>ComicLand Workspace<\/title>/);
assert.match(manager, /<title>ComicLand Workspace<\/title>/);
assert.ok(manager.includes('<div class="brand-name">ComicLand Workspace</div>'));
assert.ok(manager.includes('Agent workspace manager'));
assert.doesNotMatch(display + manager, /Matchbox Dashboard/, 'the visible product name is gone');

for (const face of ['regular', 'bold']) {
  const file = `web/fonts/giraud-p9-${face}.ttf`;
  assert.ok(fs.statSync(file).size > 100000, `${file} is a real font file`);
}

const style = fs.readFileSync('web/display/style.css', 'utf8');
assert.match(style, /font-family: "Giraud"; src: url\("\/fonts\/giraud-p9-regular\.ttf"\)/);
assert.match(style, /font-family: "Giraud"; src: url\("\/fonts\/giraud-p9-bold\.ttf"\)/);

const board = fs.readFileSync('web/display/board.css', 'utf8');
assert.match(board, /\.board-heading h2 \{ font-family: "Giraud"/);
assert.match(board, /#task-board \.agent-eyebrow \{ font-family: "Giraud"/);
assert.ok(board.includes('--b-blue: #067ab5'), 'ComicLand blue');
assert.ok(board.includes('--b-page: #f4f8fb'), 'board page neutral');
assert.equal((board.match(/--b-deep: #033752/g) || []).length, 2, 'day and night bands use the app navy #033752');
assert.ok(board.includes('--b-light: #a9d7f0'), 'LAND accent stays #a9d7f0');
assert.ok(board.includes('.board-task {') && board.includes('background: var(--b-surface)'), 'board cards use the surface token');

const agents = fs.readFileSync('web/display/agents.css', 'utf8');
assert.match(agents, /\.agent-heading h1 \{ font-family: "Giraud"/);
assert.match(agents, /#agent-desk \.agent-eyebrow \{ font-family: "Giraud"/);

const managerCss = fs.readFileSync('web/manager/manager.css', 'utf8');
assert.match(managerCss, /\.brand-name \{ font-family: "Giraud"/);

const main = fs.readFileSync('mac/Sources/Plinth/main.swift', 'utf8');
assert.ok(main.includes('name.hasPrefix("giraud-p9-")'));

const build = fs.readFileSync('scripts/build-agent-dashboard.sh', 'utf8');
assert.ok(build.includes('<key>CFBundleName</key><string>ComicLand Workspace</string>'));

// The ComicLand app icon replaces the Matchbox/Plinth icon everywhere.
const png = fs.readFileSync('web/manager/icon.png');
assert.equal(png.readUInt32BE(16), 128);
assert.equal(png.readUInt32BE(20), 128);
assert.ok(manager.includes('<link rel="icon" href="icon.png?v=comicland">'));
assert.ok(manager.includes('<img class="logo" src="icon.png?v=comicland" alt="">'));
assert.ok(fs.statSync('mac/AppIcon.icns').size > 50000, 'AppIcon.icns is a real icon');
assert.ok(build.includes('cp "$ROOT/mac/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"'));
assert.ok(build.includes('<key>CFBundleIconFile</key><string>AppIcon</string>'));
assert.ok(main.includes('NSImage(named: NSImage.applicationIconName)'));
assert.ok(main.includes('rel.hasPrefix("/fonts/") ? "public, max-age=604800" : "no-cache"'));
assert.match(main, /"Cache-Control": cache/);

console.log('Brand: ComicLand Workspace, Giraud headings and the ComicLand app icon on the manager, bundle and menu bar');

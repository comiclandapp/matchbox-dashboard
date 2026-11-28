const assert = require('node:assert/strict');
const fs = require('node:fs');

const version = fs.readFileSync('VERSION', 'utf8').trim();
assert.match(version, /^\d+\.\d+$/, 'VERSION is a marketing version such as 1.0');

const script = fs.readFileSync('scripts/build-agent-dashboard.sh', 'utf8');
assert.match(script, /VERSION="\$\(tr -d '\[:space:\]' < "\$ROOT\/VERSION"\)"/);
assert.match(script, /BUILD_NUMBER="\$\(date \+%Y%m%d%H%M\)"/);
assert.ok(script.includes('<key>CFBundleShortVersionString</key><string>$VERSION</string>'));
assert.ok(script.includes('<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>'));
assert.doesNotMatch(script, /1\.3\.0/, 'the old hard-coded version is gone');

const updater = fs.readFileSync('mac/Sources/Plinth/Updater.swift', 'utf8');
assert.ok(updater.includes('static var versionBuild'));
assert.ok(updater.includes('"v\\(current) (\\(build))"'), 'iOS-style v1.0 (build)');
assert.match(updater, /"versionBuild": Updater\.versionBuild/);

const manager = fs.readFileSync('web/manager/manager.js', 'utf8');
assert.match(manager, /var current = u\.versionBuild \|\| u\.current/);
assert.ok(manager.includes('$("#ver-pill").textContent = current + (avail ? " · update" : "")'));
assert.ok(manager.includes('$("#config-path").textContent = "Settings file: " + s.configPath + "  ·  ComicLand Workspace " + (s.versionBuild || s.version)'));

const main = fs.readFileSync('mac/Sources/Plinth/main.swift', 'utf8');
assert.ok(main.includes('var appVersionBuild: String { Updater.versionBuild }'));
assert.ok(main.includes('versionItem.title = appVersionBuild'));
assert.ok(main.includes('"versionBuild": appVersionBuild'));

console.log(`Version: v${version} (build timestamp from date +%Y%m%d%H%M), shown as v${version} (202611281434)`);

# Agent desk

ComicLand Workspace shows one row per active Claude Code, Codex and DeepSeek session
in the left-hand panel. It is always on in this build; there is no toggle. The clock
and the ComicLand task board share the right column, with the board below the clock.
The list scrolls when more sessions are running than fit, with the latest results
pinned beneath it; a desk with no session keeps a quiet row. Tap any row to see that
desk's recent sessions. Away mode shows the clock and its weather glance only.

ComicLand Workspace is the product name in the manager and the menu. The bundle is
`Agent Dashboard.app` and the ID stays `com.plinth.agents.mac`, which is what the
custom-build update guard checks. Renaming the bundle means re-adding the login item,
since it points at the old bundle path.

## Brand and font

The board eyebrow, **Task board**, **Agent desk** and the manager brand use Giraud
Prototype 9, the current iOS brand face. The two faces were split from the iOS
`giraud-study-cyrillic-prototype-9.ttc` collection into
`web/fonts/giraud-p9-regular.ttf` and `web/fonts/giraud-p9-bold.ttf`. The Mac serves
them from the web root, so they load whether or not the SF Pro setting is on. The rest
of the display keeps SF Pro.

The manager logo and favicon use `web/manager/icon.png`, and the Mac app icon uses
`mac/AppIcon.icns` through `CFBundleIconFile`; both are made from ComicLand's 1024
app icon, rounded and margined for macOS. The menu bar status item uses the same app
icon instead of the old flame. The tablet's launcher icon is unchanged — the Fire
kiosk never shows it.

## Lean build

This fork retires the original cycling cards. The feed settings are hidden from the
manager (Weather and World Clock remain for the clock), and the manager's Tablet
section no longer offers **Next card**. The Mac fetches weather only: the sports,
headlines, YouTube, anime, Bluesky, Steam, exchange, kanji, radar and Slickdeals
services are not started, and their code stays in the tree for the upstream
dashboard.

When the Mac is asleep, logged out or unreachable, the display keeps the clock, the
away message and the weather glance; it does not fall back to the cards. A locked Mac
is still up, so it deliberately does **not** raise standby: the agent desk and task
board stay visible on the tablet while the screen is locked (Tony's call, privacy
tradeoff accepted). The Mac's lock settings are untouched. The card code is
still shipped and hidden behind `agent-mode` so an upstream merge remains possible,
but nothing in this build can turn it back on.

The manager keeps Tablet, Agent desk, Display, Weather, World Clock, Network,
Updates and Connection. Display still holds the theme, metrics, font, brightness,
screen and board settings.

## Build and launch

```sh
./scripts/build-agent-dashboard.sh --open
```

This Mac-only build needs Xcode command-line tools and a JDK 17–21 for the tablet
app. It rebuilds `MatchboxDashboard.apk` from `android/`, bundles it inside
`build/Agent Dashboard.app` and installs it to `/Applications/Agent Dashboard.app`.
Quit the
original before launching this copy: both use port 8787 and the existing Plinth
settings. Your installed Android WebView continues to work; no new APK is needed.
The custom bundle disables upstream updates so installing a release cannot erase
these changes. The original build script remains available for Android builds.

Versioning follows the iOS app. `VERSION` holds the marketing version (`1.0`);
each build stamps `CFBundleVersion` with `date +%Y%m%d%H%M`. The manager sidebar,
the menu item and the update panel show the combined form, for example
`v1.0 (202611281434)`. The updater still compares the marketing version, so the
build number never affects update checks.

## Automatic observations

Every five seconds the Mac checks Claude Code's `~/.claude/projects` and Codex's
`~/.codex/sessions` for logs modified in the last day. It reads the latest 24 files
per runner, retains offsets, and limits each file read to 512 KiB plus its metadata
header. Subagent logs are excluded. A cold start can miss older metadata outside
that tail; unavailable fields stay unavailable.

Sessions whose recorded model identifies DeepSeek appear in the DeepSeek row,
with their actual runner shown (for example, “deepseek-flash via Claude Code”).
Other sessions stay under their runner. Unknown model identities are not guessed.

Only session id, project basename, model, timestamp and lifecycle state leave the
collector. Prompts, assistant text, tool arguments, full paths and credentials are
never sent to the display. Log metadata is parsed locally; arbitrary transcript
text is not copied into reports. Keep your dashboard on a trusted network: like
the existing metrics feed, this metadata can be viewed by devices with access to
the dashboard server when network access is enabled.

- **Observed:** Claude activity was seen; logs alone do not establish task state.
- **Working / Completed / Stopped:** Codex emitted a corresponding lifecycle event.
  Completed means a **turn** ended, not that tests passed or the overall task succeeded.
- **Stale:** a running/waiting report has had no activity for two minutes. It is
  not proof of a crash. Long thinking/tool calls can legitimately go quiet.
- **Not connected:** no recent telemetry, including when DeepSeek has no reporter.

The results strip shows the latest terminal state per session, not a complete
turn history. Sessions expire after 24 hours. No cost or progress estimates are
invented; the original Claude usage tile is available when Agent desk is disabled.

## Claude Code hooks

Install the reporter into your Mac's application-support folder and merge its hooks
into your user-level Claude settings:

```sh
python3 scripts/agent-report.py install-claude-hooks
```

The installer preserves all existing hooks and other settings, saves a private
backup before changing settings, and can be rerun without duplicating entries.
The installed reporter lives at
`~/Library/Application Support/Plinth/tools/agent-report.py`; hooks use an absolute
Python path and shell-quoted paths, so they do not depend on your checkout's
location or the worker's PATH. Reinstall after updating the reporter.

To remove only Matchbox's entries while retaining your other hooks:

```sh
python3 scripts/agent-report.py uninstall-claude-hooks
```

New Claude Code sessions load the hooks. An existing session may need its hook
configuration reloaded or to be resumed in a fresh process. Project-level settings
can disable hooks; the installer does not change those settings or enable globally
disabled hooks.

The reporter handles prompt submission, tool start/result, permission requests,
user questions, turn completion/failure and session end. A failed tool call is
still a working turn because the agent may recover; only a turn failure becomes
Failed. Routine idle notifications do not create attention alerts. Hook commands
emit no decisions or context, and never approve or deny tools. Each has a three-second
timeout; reporter input is bounded at 4 MiB, and malformed input/write failures are
ignored rather than blocking the agent.

Only allowlisted event metadata is copied. Prompt text, tool arguments/results,
notification text and transcripts stay out of reports. A newer transcript append
cannot erase an explicit permission/completion signal for the same Claude turn.
A newer actual user prompt supersedes an older turn's report; tool-result messages
are not mistaken for user prompts. Running-state freshness may advance with
same-turn activity, while waiting/completion timestamps retain their event time.

Hook names and payloads follow the
[Claude Code hooks reference](https://code.claude.com/docs/en/hooks).

## DeepSeek and other command runners

DeepSeek is a model/provider rather than a single CLI, so wrap your actual command:

```sh
python3 scripts/agent-report.py run \
  --runner deepseek --model deepseek-chat --task 'Review authentication' \
  -- your-runner its-arguments
```

The wrapper emits a heartbeat every 15 seconds, forwards termination signals and
returns the command's exit status. It reports **process** success/failure, not test
results. An interactive CLI that remains open will remain Working; use explicit
reports from your orchestrator for turn/task granularity. Runner and model are
separate; `--runner codex --model deepseek-chat` is valid too.

Custom orchestrators can send exact state transitions:

```sh
python3 scripts/agent-report.py report --runner deepseek --session review-42 \
  --state waiting --project my-project --task 'Review ready for approval'
```

States: `running`, `waiting`, `completed`, `failed`, `stopped`. Reuse the same session
id for updates. Task text is explicitly supplied metadata visible to the tablet;
do not put private prompt text in it. No API key is required. Reports are atomically
written with owner-only file permissions under
`~/Library/Application Support/Plinth/agents/`. Historical files are ignored after
24 hours; the helper does not delete your reports.

## Verification

```sh
swift test --package-path mac
python3 -m unittest discover -s tests -v
node --check web/display/agents.js
```

## ComicLand task board

Enable **Manager → Agent desk → Show ComicLand task board** to show tasks in the right
column below the clock. The agent desk owns the left half. Away mode hands the full
screen back to the clock.

The Mac reads `http://127.0.0.1:8094/data.json` every minute and revalidates
with the board's ETag. That is the tunnel's loopback address on the Mac: Cloudflare
Access fronts the public `board.comicland.net` host, so the dashboard asks the local
tunnel directly and the board login never crosses the network. The tunnel serves the
canonical NAS service, not the older checked-in
`website/dist/data.json` snapshot. Configure **Board login file** with the existing
`~/comicland-coord/work/board-nas-login.txt` file. Its `Username: ` and `Password: `
lines are read only by the Mac process. No credentials are written to config,
returned by an API or passed to the tablet. The credential file path is omitted
from config responses to other network devices. Redirects are rejected rather
than forwarding authentication.

The tablet shows In progress, Review, Blocked and To do, with owner and platform.
Tap a task for branch and up to 1,800 characters of notes. Source counts include
completed work; only active cards are sent to the tablet. The widget retains its
last good tasks during a refresh failure and labels errors/stale data. The refresh
button reloads the Mac's current snapshot; the remote service is polled once a
minute. Task display is read-only and never edits the board or changes an agent's
state based on task status.

Additional verification: `node tests/test-task-board.cjs`,
`node tests/test-agent-desk.cjs`, `node tests/test-lean-display.cjs`,
`node tests/test-version.cjs` and `node tests/test-brand-font.cjs`.

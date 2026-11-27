# Agent desk

The custom dashboard replaces the left-hand system metrics with three agent rows.
Enable/disable it in **Manager → Agent desk**. The clock and feed cards remain on
the right. Tap any agent row to see all its recent sessions. Away mode still expands the clock and cards.

## Build and launch

```sh
./scripts/build-agent-dashboard.sh --open
```

This Mac-only build needs Xcode command-line tools. It creates
`build/Matchbox Agent Dashboard.app` without replacing your original app. Quit the
original before launching this copy: both use port 8787 and the existing Plinth
settings. Your installed Android WebView continues to work; no new APK is needed.
The custom bundle disables upstream updates so installing a release cannot erase
these changes. The original build script remains available for Android builds.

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

## Claude Code hooks (optional, accurate attention/turn state)

Python 3 is required for the reporting helper. Merge the following hook entries
into your Claude Code settings (project `.claude/settings.local.json`, or user
`~/.claude/settings.json`). Preserve any existing hooks. Substitute the absolute
path to your checkout if it differs. New sessions pick up the settings.

```json
{
  "hooks": {
    "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "PostToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "PermissionRequest": [{"matcher": "*", "hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "Notification": [{"matcher": "permission_prompt|idle_prompt|elicitation_dialog", "hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "Stop": [{"hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "StopFailure": [{"hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}],
    "SessionEnd": [{"hooks": [{"type": "command", "command": "python3 /Users/tony/matchbox-dashboard/scripts/agent-report.py claude-hook"}]}]
  }
}
```

Hook names and payloads follow the [Claude Code hooks reference](https://code.claude.com/docs/en/hooks).

The helper reads only allowlisted metadata from hook stdin. Dashboard write failures
never fail the hook. Hook reports do not prevent or approve any tool action.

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

Enable **Manager → Agent desk → Show ComicLand task board** to replace the right-hand
feed carousel with tasks while retaining the clock. The normal feed cards return
when the board is disabled or the Mac enters away mode.

The Mac reads `https://board.comicland.net/data.json` every minute and revalidates
with the board's ETag. This is the canonical NAS service, not the older checked-in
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

Additional verification: `node tests/test-task-board.cjs` and
`node tests/test-agent-desk.cjs`.

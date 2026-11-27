#!/usr/bin/env python3
"""Local Matchbox telemetry. No network, API keys, transcript reads or shell execution."""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import shlex
import signal
import stat
import subprocess
import sys
import tempfile
import time
import uuid

ROOT = Path.home() / "Library/Application Support/Plinth/agents"
HOOK_EVENTS = {
    "UserPromptSubmit": None,
    "PreToolUse": "*",
    "PostToolUse": "*",
    "PostToolUseFailure": "*",
    "PermissionRequest": "*",
    "Notification": "permission_prompt|elicitation_dialog",
    "Stop": None,
    "StopFailure": None,
    "SessionEnd": None,
}
TOOLS = {"Bash", "Read", "Write", "Edit", "Grep", "Glob", "Agent", "Task", "WebFetch", "WebSearch", "TodoWrite", "NotebookEdit"}
RUNNERS = ("claude", "codex", "deepseek")
STATES = ("running", "waiting", "completed", "failed", "stopped")


def report(runner, session, state, project="", task="Agent activity", model="", root=ROOT, now=None, event=""):
    now = time.time() if now is None else now
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    path = root / (hashlib.sha256((runner + ":" + session).encode()).hexdigest() + ".json")
    try:
        old = json.loads(path.read_text())
    except (OSError, ValueError):
        old = {}
    if not isinstance(old, dict):
        old = {}
    # Heartbeats preserve the turn start; a new turn resets it.
    start = old.get("startedAt", now) if old.get("state") in ("running", "waiting") and event != "UserPromptSubmit" else now
    data = dict(id=session[:200], runner=runner, state=state, project=Path(project).name,
                task=task[:160], model=(model or old.get("model", ""))[:160], updatedAt=now, startedAt=start, event=event)
    fd, tmp = tempfile.mkstemp(dir=root, suffix=".tmp")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def hook(payload):
    if not isinstance(payload, dict):
        return
    event = payload.get("hook_event_name", "")
    state = {"UserPromptSubmit": "running", "PreToolUse": "running", "PostToolUse": "running",
             "PostToolUseFailure": "running", "PermissionRequest": "waiting", "Stop": "completed",
             "StopFailure": "failed", "SessionEnd": "stopped"}.get(event)
    if event == "Notification" and payload.get("notification_type") in ("permission_prompt", "elicitation_dialog"):
        state = "waiting"
    if event == "PreToolUse" and payload.get("tool_name") == "AskUserQuestion":
        state = "waiting"
    session = payload.get("session_id")
    if state is None or not isinstance(session, str) or not session or len(session) > 200:
        return
    task = {"running": "Working on a turn", "waiting": "Input or permission requested",
            "completed": "Turn completed", "failed": "Turn failed", "stopped": "Session ended"}[state]
    if event == "PreToolUse" and state == "running":
        tool = payload.get("tool_name")
        task = "Using " + tool if tool in TOOLS else "Using a tool"
    if event == "PostToolUseFailure":
        task = "Tool failed · agent may retry"
    cwd = payload.get("cwd") if isinstance(payload.get("cwd"), str) else ""
    model = payload.get("model") if isinstance(payload.get("model"), str) else ""
    # Never copy prompt, tool_input, tool_response, notification message or transcript_path.
    report("claude", session, state, cwd, task, model, event=event)


def atomic_write(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, temp = tempfile.mkstemp(dir=path.parent, suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(data)
            os.fchmod(output.fileno(), mode)
        os.replace(temp, path)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)


def configure_hooks(settings, tools, uninstall=False):
    """Merge only our exact reporter entries, retaining every unrelated hook and setting."""
    settings, tools = Path(settings).expanduser(), Path(tools).expanduser()
    script = tools / "agent-report.py"
    original = settings.read_bytes() if settings.exists() else None
    config = json.loads(original) if original is not None else {}
    if not isinstance(config, dict) or not isinstance(config.get("hooks", {}), dict):
        raise ValueError("Unsupported settings format; no settings changed")
    if config.get("disableAllHooks") and not uninstall:
        raise ValueError("Claude hooks are disabled in settings; no settings changed")
    updated = copy.deepcopy(config)
    hooks = updated.setdefault("hooks", {})
    command = shlex.join([sys.executable, str(script), "claude-hook"])
    def ours(entry):
        if not isinstance(entry, dict) or entry.get("type") != "command":
            return False
        try:
            parts = shlex.split(entry.get("command", ""))
        except (ValueError, TypeError):
            return False
        return len(parts) == 3 and parts[-2:] == [str(script), "claude-hook"]
    for event in dict.fromkeys([*hooks, *HOOK_EVENTS]):
        if event in hooks and not isinstance(hooks[event], list):
            raise ValueError("Unsupported hook format; no settings changed")
        groups = []
        for group in hooks.get(event, []):
            if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
                raise ValueError("Unsupported hook group; no settings changed")
            filtered = [h for h in group["hooks"] if not ours(h)]
            if filtered:
                group["hooks"] = filtered
                groups.append(group)
        if not uninstall and event in HOOK_EVENTS:
            group = {"hooks": [{"type": "command", "command": command, "timeout": 3}]}
            if HOOK_EVENTS[event] is not None:
                group["matcher"] = HOOK_EVENTS[event]
            groups.append(group)
        if groups:
            hooks[event] = groups
        else:
            hooks.pop(event, None)
    if uninstall and not hooks and "hooks" not in config:
        updated.pop("hooks", None)
    # Always refresh the reporter on reinstall, even if its settings entries are unchanged.
    if not uninstall:
        atomic_write(script, Path(__file__).read_bytes(), 0o700)
    if updated == config:
        return None, False
    # Do not overwrite concurrent user or agent changes to this shared settings file.
    current = settings.read_bytes() if settings.exists() else None
    if current != original:
        raise ValueError("Claude settings changed during installation; rerun to merge again")
    backup = None
    if original is not None:
        backup = settings.with_name(settings.name + ".matchbox-backup-" + str(time.time_ns()))
        atomic_write(backup, original)
    mode = stat.S_IMODE(settings.stat().st_mode) if settings.exists() else 0o600
    atomic_write(settings, (json.dumps(updated, indent=2, ensure_ascii=False) + "\n").encode(), mode)
    return backup, True


def run_command(args):
    command = args.command
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        raise ValueError("Provide a command after --")
    session = args.session or str(uuid.uuid4())
    def emit(state):
        report(args.runner, session, state, args.project, args.task, args.model)
    emit("running")
    process = None
    previous = {}
    def forward(sig, _frame):
        if process is not None:
            try:
                os.killpg(process.pid, sig)
            except ProcessLookupError:
                pass
    try:
        for sig in (signal.SIGTERM, signal.SIGINT):
            previous[sig] = signal.signal(sig, forward)
        process = subprocess.Popen(command, start_new_session=True)
        while True:
            try:
                code = process.wait(timeout=15)
                break
            except subprocess.TimeoutExpired:
                emit("running")
        emit("completed" if code == 0 else "stopped" if code < 0 else "failed")
        return code if code >= 0 else 128 - code
    except OSError:
        emit("failed")
        raise
    finally:
        for sig, handler in previous.items():
            signal.signal(sig, handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="mode", required=True)
    sub.add_parser("claude-hook", help="Read a Claude Code hook JSON payload on stdin")
    for mode in ("install-claude-hooks", "uninstall-claude-hooks"):
        p = sub.add_parser(mode, help="Add/remove only Matchbox hooks, preserving existing settings")
        p.add_argument("--settings", default=str(Path.home() / ".claude/settings.json"))
        p.add_argument("--tools-dir", default=str(ROOT.parent / "tools"))
    for mode in ("report", "run"):
        p = sub.add_parser(mode)
        p.add_argument("--runner", choices=RUNNERS, required=True)
        p.add_argument("--session", default="", required=(mode == "report"))
        p.add_argument("--project", default=os.getcwd())
        p.add_argument("--task", default="Agent command" if mode == "run" else "Agent activity")
        p.add_argument("--model", default="")
        if mode == "report":
            p.add_argument("--state", choices=STATES, required=True)
        else:
            p.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    try:
        if args.mode == "claude-hook":
            # Hooks must never block the agent on a dashboard failure.
            payload = sys.stdin.read(4 * 1024 * 1024 + 1)
            if len(payload) <= 4 * 1024 * 1024:
                hook(json.loads(payload))
        elif args.mode in ("install-claude-hooks", "uninstall-claude-hooks"):
            backup, changed = configure_hooks(args.settings, args.tools_dir, args.mode == "uninstall-claude-hooks")
            print("Matchbox hooks " + ("removed" if args.mode.startswith("uninstall") else "installed") + ("; settings updated." if changed else "; settings unchanged."))
            if backup:
                print("Settings backup: " + str(backup))
        elif args.mode == "report":
            if not args.session or len(args.session) > 200:
                raise ValueError("Session id must be 1–200 characters")
            report(args.runner, args.session, args.state, args.project, args.task, args.model)
        else:
            return run_command(args)
    except (OSError, ValueError, TypeError) as exc:
        if args.mode != "claude-hook":
            parser.exit(1, str(exc) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())

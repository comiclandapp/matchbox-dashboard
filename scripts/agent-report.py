#!/usr/bin/env python3
"""Local Matchbox telemetry. No network, API keys, transcript reads or shell execution."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import uuid

ROOT = Path.home() / "Library/Application Support/Plinth/agents"
RUNNERS = ("claude", "codex", "deepseek")
STATES = ("running", "waiting", "completed", "failed", "stopped")


def report(runner, session, state, project="", task="Agent activity", model="", root=ROOT, now=None):
    now = time.time() if now is None else now
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    path = root / (hashlib.sha256((runner + ":" + session).encode()).hexdigest() + ".json")
    try:
        old = json.loads(path.read_text())
    except (OSError, ValueError):
        old = {}
    # Heartbeats preserve the turn start; a new turn resets it.
    start = old.get("startedAt", now) if old.get("state") in ("running", "waiting") else now
    data = dict(id=session[:200], runner=runner, state=state, project=Path(project).name,
                task=task[:160], model=model[:160], updatedAt=now, startedAt=start)
    fd, tmp = tempfile.mkstemp(dir=root, suffix=".tmp")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def hook(payload):
    event = payload.get("hook_event_name", "")
    state = {"UserPromptSubmit": "running", "PreToolUse": "running", "PostToolUse": "running",
             "PermissionRequest": "waiting", "Stop": "completed", "StopFailure": "failed", "SessionEnd": "stopped"}.get(event)
    if event == "Notification" and payload.get("notification_type") in ("permission_prompt", "elicitation_dialog", "idle_prompt"):
        state = "waiting"
    session = payload.get("session_id")
    if state is None or not isinstance(session, str) or not session:
        return
    task = {"running": "Working on a turn", "waiting": "Input or permission requested",
            "completed": "Turn completed", "failed": "Turn failed", "stopped": "Session ended"}[state]
    # Never copy prompt, tool_input, notification message or transcript_path.
    report("claude", session, state, payload.get("cwd", ""), task)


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
            hook(json.loads(sys.stdin.read(65536)))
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

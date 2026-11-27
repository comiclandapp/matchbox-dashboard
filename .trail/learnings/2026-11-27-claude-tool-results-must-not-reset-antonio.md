---
title: Claude tool results must not reset lifecycle state
author: Antonio
date: 2026-11-27
branch: feat/agent-dashboard
id: l-29a80bbe
scope: repo
status: active
src: agent
touches:
  - docs/agent-desk.md
  - mac/Sources/Plinth/AgentMonitor.swift
  - mac/Tests/PlinthTests/AgentMonitorTests.swift
  - scripts/agent-report.py
  - tests/test_agent_report.py
  - web/display/agents.js
---

## Decided
Keep explicit Claude lifecycle reports authoritative within the same turn. A newer genuine user prompt supersedes an older report, but a tool-result transcript append does not. Without enough cold-start metadata to identify the turn, display Observed rather than carrying old completion into unknown work.

## Tried and ruled out
Choosing whichever of the report and transcript had the newest timestamp. Subsequent progress or tool-result writes erased permission/completion signals. Treating every user-role transcript entry as a new prompt also fails because Claude records tool results under the user role.

## Watch out
UserPromptSubmit can run just before the prompt is appended, so allow a small timestamp tolerance for that event. A tool failure can be recovered within a working turn; it is not a task failure. Normal idle notifications should not create permission alerts. Preserve preexisting user hooks when adding telemetry.

In the code: AgentMonitor.merge uses lastPromptAt and report event metadata; AgentMonitor.apply excludes tool_result content from new-prompt detection. scripts/agent-report.py installs only its own hook entries, keeps a private settings backup, and can remove its entries without reverting unrelated settings.

---
title: Agent status needs lifecycle events rather than recent log writes
author: Antonio
date: 2026-11-27
branch: feat/agent-dashboard
id: l-f787ca03
scope: repo
status: active
src: agent
touches:
  - README.md
  - mac/Package.swift
  - mac/Sources/Plinth/Config.swift
  - mac/Sources/Plinth/Updater.swift
  - mac/Sources/Plinth/main.swift
  - web/display/app.js
  - web/display/index.html
  - web/display/sheets.js
  - web/manager/index.html
  - web/manager/manager.js
---

## Decided
Use explicit lifecycle events or reporter states for working, waiting and completed. Label other transcript activity Observed and silence Stale. A completed turn or successful CLI exit does not establish that the user's overall task succeeded.

## Tried and ruled out
Treating fresh Claude transcript writes as evidence that an agent is currently working. Real local logs contain progress, repeated assistant blocks and long turns; a bounded cold-start tail can omit the turn-start event. Guessing would display false progress or false completion.

## Watch out
DeepSeek is a model/provider that can run inside different tools, so keep runner and model separate. The original Matchbox process can still own port 8787 after launching the custom bundle; an apparently unchanged dashboard may be the old server, not a cache issue. Custom bundles must not install upstream releases over local changes.

In the code: AgentMonitor.swift reads bounded log tails and atomic reporter files; scripts/agent-report.py supplies explicit lifecycle reports. The custom com.plinth.agents.mac bundle disables upstream replacement updates. Build with ./scripts/build-agent-dashboard.sh.

---
title: The dashboard reads tasks from the live NAS board rather than local exports
author: Antonio
date: 2026-11-27
branch: feat/agent-dashboard
id: l-8495d27f
scope: repo
status: active
src: agent
touches:
  - docs/agent-desk.md
  - mac/Sources/Plinth/Config.swift
  - mac/Sources/Plinth/main.swift
  - scripts/build-agent-dashboard.sh
  - web/display/app.js
  - web/display/index.html
  - web/display/sheets.js
  - web/manager/index.html
---

## Decided
Use the protected canonical board JSON endpoint for the Matchbox task panel. The NAS follows the shared board source independently of this Mac, so the display should revalidate that service rather than depend on a local checkout or generated website snapshot.

## Tried and ruled out
Local board exports: multiple copies exist and are not equally fresh. The checked-in website snapshot had fewer cards than the current board, so silently using it would show outdated work. Task-board status is planning data, not proof that a runtime agent is active.

## Watch out
The Mac reads the existing board login file and sends credentials only to the fixed HTTPS board origin; the tablet gets task data only. Reject redirects, retain the last good response on failure, and label refresh failures. In progress, review and blocked counts must remain separate from agent runtime health.

In the code: TaskBoard.swift fetches https://board.comicland.net/data.json with ETag revalidation every 60 seconds. Manager settings enable the feature and locate the existing ~/comicland-coord/work/board-nas-login.txt file. Source exports in ~/comicland-coord/website/dist/data.json are not the live NAS data.

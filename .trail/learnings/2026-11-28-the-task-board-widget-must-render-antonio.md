---
title: The task board widget must render every status the Mac sends
author: Antonio
date: 2026-11-28
branch: feat/agent-dashboard
cost: { minutes: 16, tokens: 167927 }
id: l-5d366f5e
scope: repo
status: active
src: agent
touches:
  - web/display/index.html
  - web/display/agents.css
  - web/display/board.css
  - web/display/style.css
  - docs/agent-desk.md
  - web/manager/index.html
  - web/display/app.js
  - web/display/board.js
  - tests/test-task-board.cjs
  - web/display/agents.js
---

## Decided
Render a tab (or fold into To do) for every status that survives the Mac's filter. The tablet's `groups` list builds tabs for doing, review, blocked and todo only, so a card whose status buckets to `next` or `postponed` is sent by the Mac and then shown nowhere. The panel looks empty of it while the board holds it.

## Tried and ruled out
- Assuming the Mac's active filter is the only place cards disappear. It drops only done and deployed; every other status reaches the tablet payload.
- Trusting the footnote's "N tasks" total as the visible count. It counts done and deployed too, so it runs far ahead of the sum of the tabs.

## Watch out
When a card is missing from the tablet, it is one of three things: not on the NAS board, bucketed done/deployed on the Mac, or in a status with no tab. Check which before touching the data source.

In the code: TaskBoard.swift bucket() maps merged/complete/completed to done, deferred/paused to postponed, backlog to todo, ready to next; TaskBoard.swift build filters out done and deployed. web/display/board.js groups defines the four tabs, while labels already names next and postponed.

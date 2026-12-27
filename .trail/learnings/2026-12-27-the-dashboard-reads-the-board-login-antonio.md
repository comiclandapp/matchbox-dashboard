---
title: The dashboard reads the board login by its section name in the shared credentials file
author: Antonio
date: 2026-12-27
branch: main
cost: { minutes: 18, tokens: 129043 }
id: l-1cb5445d
scope: repo
status: active
src: agent
touches:
  - mac/Sources/Plinth/TaskBoard.swift
  - mac/Tests/PlinthTests/TaskBoardTests.swift
---

## Decided
The board login comes only from the "board NAS login" section of the one shared credentials file, never from whichever username and password appears first. If the file has sections but none with that name, the dashboard gives no login instead of guessing, so it can never send another account's password (for example a production one) to the board. A plain file with no section headers still works by taking its first username and password.

## Tried and ruled out
Pointing the dashboard at the shared file and relying on the board section staying first. It worked, but it depended on the order of a file another session edits, and a reordering would have sent the wrong account's password to the board.

## Watch out
On 2026-12-25 the coordinator merged every login into ~/.comicland/credentials.txt and deleted the separate board login file, which broke the board panel ("Board login file unavailable"). Don't recreate per-account files; the coordinator's rules allow only the one file. The header text must stay exactly as written, and every section must start with "# === ".

In the code: TaskBoard.credentials(at:) in mac/Sources/Plinth/TaskBoard.swift, boardSection = "# === board NAS login ===", maxCredentialBytes = 256 KiB (was 16 KiB). The setting is board.credentialsFile = ~/.comicland/credentials.txt in ~/Library/Application Support/Plinth/config.json. Tests: testCredentialsComeFromTheBoardSectionWhateverItsPosition, testASectionedFileWithoutTheBoardSectionGivesNoLogin.

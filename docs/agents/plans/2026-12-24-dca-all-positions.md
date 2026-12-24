# Implementation Plan: DCA simulator for every open position

Status: EXECUTING (approved by the user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-24
Tier: M
Plan ID: PLAN-20261224-dca-all-positions-r1
Specification: `docs/agents/specs/2026-12-24-dca-all-positions-design.md` (Revision 1)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: one Flutter client feature; no backend or wire change)
Writer: Claude (D-5), no Codex dispatch. The audit is by the same session, so it is not independent.

## Tasks (serial, one local commit per task after PASS)

| Task | Content | REQ | AC | Depends |
|---|---|---|---|---|
| T179 | Calculator for long and short, margin and futures; paths and stored prices for every coin | 7–10, 12–14 | 1, 2, 6 | — |
| T180 | Reading and mapping all positions of both exchanges | 1, 3–6, 9, 11 | 3–5 | T179 |
| T181 | Position list, labels per kind, tool card text | 2, 15–17 | 6, 7 | T180 |

Every task leaves the app buildable: T179 and T180 keep the current SOL screen working.

## Files

`lib/features/dca_simulator/**`, `test/features/dca_simulator/**`; T181 also `lib/features/tools/tools_screen.dart` (one text) and `test/features/tools/tools_screen_test.dart`. Shared exchange code is only called. Any other file: stop and ask.

## Verification

Per task: RED, GREEN, `flutter analyze --no-pub`, `flutter build web --no-pub`. At the end: whole suite in parallel groups, a browser check with made-up positions at phone and desktop width, light and dark.
Not covered on this machine: real accounts, a phone, iOS.

## Rollback

Revert the task commits. Stored data: an older version ignores the new format and uses its defaults.

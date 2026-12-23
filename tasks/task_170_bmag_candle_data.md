# Task 170 — BMAG candle data

Status: PASS (coordinator, 2026-12-23)
Plan: `docs/agents/plans/2026-12-23-bmag-upgrade.md` (Revision 1, PLAN-20261223-bmag-upgrade-r1)
Specification: `docs/agents/specs/2026-12-23-bmag-upgrade-design.md` (Revision 1)
Agent Role: coordinator (task-specific override, spec D-4); no Codex dispatch
Requirements: REQ-1..REQ-3
Acceptance Criteria: AC-1..AC-3
Depends on: none

## Scope
The files listed for this task in the plan, and their tests. Everything else is forbidden, protected configuration included.

## Verification
RED on the old code, then GREEN, for each listed AC; `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Stop Conditions
A file outside the scope, a new dependency or an unresolved product decision is needed.

## Result
RED: all 6 new behaviour tests fail on the old sources. GREEN: 51/51 in the related files. Analyzer clean; web build exit 0.
Public endpoints probed: both OKX candle routes return 300 rows per page; an unknown pair is code 51001 (OKX) and -1121 (Binance).
OKX hides the code behind `okx_api_error`, so a missing pair is confirmed against the instrument list.

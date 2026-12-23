# Task 171 — BMAG refresh and live price

Status: PASS (coordinator, 2026-12-23)
Plan: `docs/agents/plans/2026-12-23-bmag-upgrade.md` (Revision 1, PLAN-20261223-bmag-upgrade-r1)
Specification: `docs/agents/specs/2026-12-23-bmag-upgrade-design.md` (Revision 1)
Agent Role: coordinator (task-specific override, spec D-4); no Codex dispatch
Requirements: REQ-4..REQ-9, REQ-11, REQ-12
Acceptance Criteria: AC-4..AC-6, AC-8
Depends on: T170 PASS

## Scope
The files listed for this task in the plan, and their tests. Everything else is forbidden, protected configuration included.

## Verification
RED on the old code, then GREEN, for each listed AC; `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Stop Conditions
A file outside the scope, a new dependency or an unresolved product decision is needed.

## Result
RED on the old sources: 40 candle reads in 10 s, 12 while hidden, one failing frame hides the page.
GREEN: 36/36 BMAG tests, 248/248 core and settings tests, adapter and tools tests. Analyzer clean. Leaving the page stops the timer.
`MarketSource.spotPrice` was added; it wraps the existing `getTicker` of both adapters.

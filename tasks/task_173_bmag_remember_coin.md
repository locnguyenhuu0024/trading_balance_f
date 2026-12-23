# Task 173 — BMAG remembers the coin

Status: PASS (coordinator, 2026-12-23)
Plan: `docs/agents/plans/2026-12-23-bmag-upgrade.md` (Revision 1, PLAN-20261223-bmag-upgrade-r1)
Specification: `docs/agents/specs/2026-12-23-bmag-upgrade-design.md` (Revision 1)
Agent Role: coordinator (task-specific override, spec D-4); no Codex dispatch
Requirements: REQ-15
Acceptance Criteria: AC-11
Depends on: T172 PASS

## Scope
The files listed for this task in the plan, and their tests. Everything else is forbidden, protected configuration included.

## Verification
RED on the old code, then GREEN, for each listed AC; `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Stop Conditions
A file outside the scope, a new dependency or an unresolved product decision is needed.

## Result
GREEN: 4/4 new tests (native and web restart, one coin per connection, unreadable and invalid data). The key `FRACTAL_COINS` is new, so there is no old behaviour to fail beyond the coin always resetting to BTC.
Analyzer clean; web build exit 0.

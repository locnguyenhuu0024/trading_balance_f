# Task 171 — BMAG refresh and live price

Status: APPROVED (user, chat, 2026-12-23, "Duyệt, làm luôn")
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

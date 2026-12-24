# Task 183 — DCA simulator: choose and compare the ways of handling

Status: PENDING
Specification: `docs/agents/specs/2026-12-24-dca-protection-design.md` (Revision 1)
Plan: PLAN-20261224-dca-protection-r1
Agent Role: coordinator (task-specific override, spec D-5); no Codex dispatch
Requirements: REQ-6 to REQ-11. Acceptance: AC-5
Depends on: T182 PASS

## Contract
- One card for the choice, the level, the reserve and the 5 x 5 table; one card for today; actions in details and month table.
- Neutral wording: amounts that reach the level set by the user, no recommendation, no order.

## Scope
Allowed: `lib/features/dca_simulator/**`, `test/features/dca_simulator/**`. Everything else is forbidden, protected configuration included.

## Verification
- RED: the table ignores the kind of position; a hidden balance leaks today's amounts; the choice does not reach the month table.
- GREEN: AC-5; at the end the whole suite.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
PENDING

# Task 183 — DCA simulator: choose and compare the ways of handling

Status: PASS (coordinator, 2026-12-24)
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
RED: with every way computed as the chosen one and hidden balances leaking, two tests failed; without the actions in the month table, one.
GREEN: whole suite 939 of 939 in three groups (248 + 332 + 359). The first start of one group stopped on a cache file that all three copied at once (Flutter tool, "PathExistsException"); it was run again alone. Analyzer clean. `flutter build web --no-pub` exit 0.
Browser check with made-up positions at 1280 px light and 390 px dark: today's card, the five ways and the fields fine, no console errors; one cut label shortened.
Small change in the calculator: nothing is reported for the start day when the reserve is empty.
Amounts for today are rounded up to the digits shown. Closing 99% or more is not offered as a way to keep the position.
Not checked: real accounts, a phone, iOS. Audit by the same session that wrote the code.

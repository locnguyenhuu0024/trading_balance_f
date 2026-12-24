# Task 175 — DCA simulator: calculator

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-dca-simulator-design.md` (Revision 2)
Plan: PLAN-20261224-dca-simulator-r2
Agent Role: coordinator (task-specific override, spec D-4); no Codex dispatch
Requirements: REQ-5 to REQ-9. Acceptance: AC-1 to AC-4
Depends on: none

## Contract
- `lib/features/dca_simulator/domain/`: immutable inputs, monthly row, result with an optional liquidation; one pure function from inputs and 12 prices to a result; one for the hold figures; the five paths scaled by the live price; validation per spec section 4.
- No Flutter, provider or network import in the calculator. Dates are UTC dates.

## Scope
Allowed: `lib/features/dca_simulator/domain/**`, `test/features/dca_simulator/**`. Everything else is forbidden, protected configuration included.

## Verification
Position P0 of spec section 6, prices of the file.
- RED: D stops before month 9 (threshold 43.989954, capital 2000, 8 rows) and E before month 11 (18.452300, capital 2400, 10 rows); a price equal to the threshold stops; run first against a calculator without the threshold check, which must fail.
- GREEN, to 1e-6:

| | Q | entry | threshold | net assets | profit | ROI % | leverage |
|---|---|---|---|---|---|---|---|
| A | 100.811175 | 54.557444 | 29.587759 | 9256.601263 | 6456.601263 | 230.592902 | 1.306888 |
| B | 56.808798 | 96.815990 | 52.505542 | 8521.019815 | 5721.019815 | 204.322136 | 1.333380 |
| C | 93.603955 | 58.758201 | 31.865926 | 2588.289689 | -211.710311 | -7.561083 | 2.097535 |

  First row of A: 14 days of interest, I 3.150685, threshold before 31.830822, after 30.586265.
  Debt after 12 months 2840.739726. AC-2 to AC-4.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: without the threshold check, the five tests that depend on it failed and the other 12 passed.
GREEN: 17 of 17 after the check was added. Analyzer clean. `flutter build web --no-pub` exit 0 after the last change.
Section 7 of the user's file was reproduced in full by a throwaway test outside the tracked files.
`entry` is optional in the calculator: without it only entry, capital, profit and ROI are unknown.
Audit by the same session that wrote the code.

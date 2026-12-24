# Task 182 — DCA simulator: ways to handle a position near liquidation

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-dca-protection-design.md` (Revision 1)
Plan: PLAN-20261224-dca-protection-r1
Agent Role: coordinator (task-specific override, spec D-5); no Codex dispatch
Requirements: REQ-1 to REQ-5, REQ-8, REQ-10. Acceptance: AC-1 to AC-4

## Reference figures (level 30%, reserve 1000, 200 + 200 a month, start 2027-01-01)
SOL margin long (Q 10, entry 70, debt 300 + 2, live 57.98):
- A: stop loan net 8721.669756; protect 8185.776343, Q 88.311175.
- D: none, stop loan and protect liquidated in month 9 (thresholds 43.989954, 41.328855, 37.526147); reduce net 1571.220997, Q 38.730418, closed 9.679839; add net 1920.486291, capital 3006.631229, added 206.631229.
- E: none liquidated in month 11; stop loan net 644.915083; protect 663.257049.

Q 2, entry 2500, live 2400 (futures margin 500, m 0.5%, funding 10.95% long and 0 short; margin short assets 5500, rate 10%):
- Futures long, reduce: start day closes 1.588138; A net 7766.567032; D net 1797.735926, closed 2.093326; E net 614.859329. Add: B net 18747.630031, capital 3900; A liquidated in month 3.
- Futures short, reduce: C net 1801.135372, closed 2.349451; E net 6754.558471. Add: E net 9347.555970, added 771.2.
- Margin short, reduce: C net 1537.928628, closed 2.582820; E net 6223.577508.
- Today: futures long close 1.588138 or add 1156.8; futures short 1.048396 or 771.2; margin short 1.200913 or 1052; SOL long is safe at 45.31%, level reached at 45.30.

## Scope
Allowed: `lib/features/dca_simulator/**`, `test/features/dca_simulator/**`. Everything else is forbidden, protected configuration included.

## Verification
- RED: without the start-day action, with a sale that changes net assets, and with an unlimited reserve, the new figures fail.
- GREEN: all figures above and every current test unchanged.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: without the start-day action, with a sale that loses 1% and with a reserve that never ends, the reference test failed each time.
GREEN: simulator tests 76 of 76, every earlier figure unchanged; all reference figures of the separate Python run hold. Analyzer clean. `flutter build web --no-pub` exit 0.
`DcaPosition.threshold` now uses the opening figures of `DcaInputs` instead of its own copy of the formula.
Audit by the same session that wrote the code.

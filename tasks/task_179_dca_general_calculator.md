# Task 179 — DCA simulator: calculator for every kind of position

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-dca-all-positions-design.md` (Revision 1)
Plan: PLAN-20261224-dca-all-positions-r1
Agent Role: coordinator (task-specific override, spec D-5); no Codex dispatch
Requirements: REQ-7 to REQ-10, REQ-12 to REQ-14. Acceptance: AC-1, AC-2, AC-6

## Contract
- Inputs gain direction, kind (margin, futures), margin or other assets, and `m`. The current constructor values stay the defaults, so existing callers compile.
- Own capital at the start: net assets at the entry price, without interest already counted.
- Terms: typed prices per coin, funding rate; the old JSON is read as SOL.

## Reference figures
Quantity 2, entry 2500, live 2400, start 2027-01-01, 200 + 200 a month, paths scaled to 2400 with 2 decimals.
- Futures long, margin 500, funding 10.95%, m 0.5%. B: Q 3.130823, threshold 2623.156472, net assets 17747.630031, profit 14847.630031, funding 1271.574717. A stops in month 2 (threshold 2201.674741), C in 2 (2232.972694), D in 8 (2445.695075, capital 1900), E in 1 (2271.437186, capital 500).
- Futures short, margin 500, funding 0. E: Q 6.226248, threshold 2029.603701, net assets 8576.355970, profit 5676.355970. A stops in 7 (2665.477571), B in 2 (2824.845460), C in 3 (2846.650807), D in 1 (2736.318408).
- Margin short, assets 5500, rate 10%, ratio 1.05. E: threshold 1873.942453, net assets 8148.748266, profit 5248.748266, interest 427.607703. A stops in 6 (2438.890276), B, C and D in 1 (2609.842140).

## Scope
Allowed: `lib/features/dca_simulator/domain/**`, `lib/features/dca_simulator/data/**` and `lib/features/dca_simulator/presentation/**` only as needed to compile, `test/features/dca_simulator/**`. Everything else is forbidden, protected configuration included.

## Verification
- RED: with the long rule applied to shorts, and the margin rule to futures, the new figures fail; old JSON without a coin fails before the migration.
- GREEN: all figures above and every current test with unchanged figures.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: with the long rule for shorts, the margin rule for futures and no migration, the new tests failed.
GREEN: 54 of 54 simulator tests; every SOL figure unchanged; all reference figures above met. Analyzer clean. `flutter build web --no-pub` exit 0 after the last product change.
Rounding clarified in REQ-13: 2 decimals from 10 USDT up, 5 significant digits below, because REQ-12 comes first.
Audit by the same session that wrote the code.

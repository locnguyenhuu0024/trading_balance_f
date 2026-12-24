# Task 180 — DCA simulator: read every open position

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-dca-all-positions-design.md` (Revision 1)
Plan: PLAN-20261224-dca-all-positions-r1
Agent Role: coordinator (task-specific override, spec D-5); no Codex dispatch
Requirements: REQ-1, REQ-3 to REQ-6, REQ-9, REQ-11. Acceptance: AC-3 to AC-5
Depends on: T179 PASS

## Contract
- One read per configured connection, independent of the selected connection and of the Orders filter; GET only, through the existing clients, gates and credential checks.
- Pure mapping functions per kind, from raw rows to a position or a reason. Quantity in coins: OKX contracts x contract size.
- Margin entry on Binance from the existing estimated cost; futures and OKX entry from the exchange.
- Failures are reported per exchange and wallet.

## Scope
Allowed: `lib/features/dca_simulator/data/**`, `lib/features/dca_simulator/presentation/providers/**`, the current screen only as needed to compile, `test/features/dca_simulator/**`. Everything else is forbidden, protected configuration included.

## Verification
- RED: a contract size of 1 for every OKX contract, a coin-margined contract, an active `SPOT` filter and one failing exchange each break a test before their handling exists.
- GREEN: a fixture for each kind, long and short; today's threshold equals the exchange's price.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: with a contract size of 1, no check for coin-margined contracts, the Orders filter applied and no handling of a failing part, six of the new tests failed.
GREEN: 71 of 71 simulator tests. Fixtures of every kind, long and short: today's threshold equals the liquidation price of the exchange. Analyzer clean. `flutter build web --no-pub` exit 0 after the last product change.
Cross margin on Binance is taken from the real account figures (all assets and debts, level 1.1), checked against the margin level, not from a liquidation price: Binance gives none.
Limits: Binance COIN-M is not a path of this app, so those positions are not even listed. Margin rows carry no value to compare with, so REQ-6 applies there only to the cross margin level and to OKX.
The current screen keeps its SOL lookup until task 181. Audit by the same session that wrote the code.

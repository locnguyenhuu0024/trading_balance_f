# Task 176 — DCA simulator: live position and stored terms

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-dca-simulator-design.md` (Revision 2)
Plan: PLAN-20261224-dca-simulator-r2
Agent Role: coordinator (task-specific override, spec D-4); no Codex dispatch
Requirements: REQ-1 to REQ-4, REQ-10 and REQ-11 (state). Acceptance: AC-5, AC-6
Depends on: T175 PASS

## Contract
- A pure function maps `MarginAccountRow` and estimate to inputs, or to a typed reason of REQ-3.
- The controller reads the account anew through `scopedAccountProvider` for each request, one at a time, runs the existing cost controller for the entry, and drops a result whose connection is no longer selected. Quantity, debt and price are available before the entry is.
- Typed prices are kept apart from the scaled paths, so that a new live price moves only the others.
- One storage key `DCA_SIMULATION`, native and web, holding typed prices, cash, loan and rate only. A failed write does not lose the values in use.

## Scope
Allowed: `lib/features/dca_simulator/data/**`, `lib/features/dca_simulator/presentation/providers/**`, `lib/core/security/secure_storage_helper.dart` (one key), `lib/main.dart` (`WebStorageHelper`, one key), `test/features/dca_simulator/**`. Everything else is forbidden, protected configuration included.

## Verification
- RED: short, missing and failed reads give their reason and no result; a cached account value is not used for a second request; a late result of another connection is dropped; damaged JSON gives the defaults; no write contains quantity, entry or debt.
- GREEN: a row with net 10, borrowed 300, interest 2, liquidation 31.71 and index price 57.98 gives P0 with ratio 1.05; typed terms survive on both storages.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: without the short/empty/plausibility checks and without dropping a value held by another screen, 4 of 14 tests failed.
GREEN: 14 of 14; the BMAG storage and security tests also pass. Analyzer clean. `flutter build web --no-pub` exit 0 after the last product change (only one test line changed later).
The reader has no cache of its own, so invalidating the account provider gives a new network read.
Stored JSON holds cash, loan, rate and typed prices only; a test proves that the position is absent.
Reading a real Binance account was not checked. Audit by the same session that wrote the code.

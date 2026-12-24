# Implementation Plan: DCA x2 simulator on the live position

Status: COMPLETE (T175 to T177 PASS, 2026-12-24)
Revision: 2 (replaces revision 1, never approved)
Date: 2026-12-24
Tier: M
Approval: user, chat, 2026-12-24: "Duyệt, làm luôn" (revision 2)
Plan ID: PLAN-20261224-dca-simulator-r2
Specification: `docs/agents/specs/2026-12-24-dca-simulator-design.md` (Revision 2)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: one Flutter client feature; no backend or wire change)
Writer: Claude (D-4), no Codex dispatch. The audit is by the same session, so it is not independent; host tests against externally computed figures are the main evidence.

## Tasks (serial, one local commit per task after PASS)

| Task | Content | REQ | AC | Depends |
|---|---|---|---|---|
| T175 | Calculator, scenario paths, input validation | 5–9 | 1–4 | — |
| T176 | Live position reader, stored terms and prices | 1–4, 10, 11 (state) | 5, 6 | T175 |
| T177 | Screen, charts, table, tool card, hidden balances | 1, 3, 4, 10, 12–14 (screen) | 7–9 | T176 |

Each boundary builds: T175 and T176 add code that nothing opens yet; T177 connects it.

## Files

New, under `lib/features/dca_simulator/`:
- T175: `domain/dca_models.dart`, `domain/dca_calculator.dart`, `domain/dca_scenarios.dart`
- T176: `data/dca_position_source.dart`, `presentation/providers/dca_simulator_provider.dart`
- T177: `presentation/dca_simulator_screen.dart`, `presentation/widgets/dca_inputs.dart`, `dca_results.dart`, `dca_charts.dart`

Changed:
- T176: `lib/core/security/secure_storage_helper.dart` and `WebStorageHelper` in `lib/main.dart` (one key, read and write)
- T177: `lib/features/tools/tools_screen.dart` (one card)

Tests: `test/features/dca_simulator/**`, `test/features/tools/tools_screen_test.dart`.

Any other file: stop and ask.

Reuse: `scopedAccountProvider`, `estimatedMargin`, `BinanceCostController.run`, `NavigationContentFrame`, `ScopeBar`, `AppPalette`, `resolvePnlColor`, `hideBalanceProvider`, `formatAdaptiveNumber`. No new dependency.

## Verification

Per task: RED then GREEN, `flutter analyze --no-pub`, `flutter build web --no-pub`.
Final: whole Flutter suite, format check, web build, and a browser check with a faked account at phone and desktop width, light and dark, with a screenshot for the user. The figures of section 7 of the user's file are checked once outside the repository.
Verification ceiling: V3 per task; V4 once at the end, because `tools_screen`, the storage helper and `main.dart` are shared.
Not covered here: iOS build (Windows host), phone check, and a read of the user's real Binance position; the user checks these.

## Rollback

Revert the task commits. Older builds ignore the stored key.

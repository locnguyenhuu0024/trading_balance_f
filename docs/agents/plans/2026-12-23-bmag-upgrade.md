# Implementation Plan: BMAG page upgrade

Status: COMPLETE (2026-12-23)
Revision: 1
Date: 2026-12-23
Tier: M
Plan ID: PLAN-20261223-bmag-upgrade-r1
Specification: `docs/agents/specs/2026-12-23-bmag-upgrade-design.md` (Revision 1)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: one Flutter client feature; no backend, wire or data migration)
Writer: Claude (D-4). No Codex dispatch. Audit is by the same session, so it is not independent; host tests are the main evidence.

## Tasks (serial, one local commit per task after PASS)

| Task | Content | REQ | AC | Depends |
|---|---|---|---|---|
| T170 | Candle data: 1H bars, paging, local-day aggregation, Y1 calendar quarters, error semantics | 1–3 | 1–3 | — |
| T171 | Refresh: keyed frames, ticker, cache, lifecycle, backoff, button and badge state | 4–9, 11, 12 | 4–6, 8 | T170 |
| T172 | UI: split widgets, painter, open-price line, empty period, labels | 9, 10, 13, 14, 16 | 7, 9, 10 | T171 |
| T173 | Remember the coin per connection | 15 | 11 | T172 |

## Files

- T170: `lib/features/fractal_tracker/data/`, `.../providers/fractal_provider.dart`, `lib/features/support_resistance/data/market_repository.dart` and `lib/exchanges/binance/binance_market.dart` (`fractalCandles` only), `lib/core/exchange/market_source.dart`.
- T171: `lib/features/fractal_tracker/**`, `lib/features/settings/presentation/settings_screen.dart` (the `fractalDataProvider` invalidation only).
- T172: `lib/features/fractal_tracker/presentation/**`.
- T173: `lib/core/security/secure_storage_helper.dart`, `lib/main.dart`, `lib/features/fractal_tracker/**`.
- Tests: `test/features/fractal_tracker/**`, and existing tests that use these APIs: `test/exchanges/binance/binance_market_test.dart`, `test/core/widgets/app_motion_screens_test.dart`, `test/core/widgets/app_startup_test.dart`, `test/features/connections/design_layout_test.dart`, `test/features/tools/tools_screen_test.dart`, `test/features/support_resistance/**`.

Any other file: stop and ask.

## Verification

Per task: new tests RED on the old code, GREEN after; `flutter analyze --no-pub`; `flutter build web --no-pub`.
Final: full Flutter suite, format check, web build, and a browser check of all four cards on OKX and Binance with public data, with a screenshot of the open-price line for the user.
Not covered here: iOS build (Windows host); phone check by the user.

## Rollback

Revert the task commits. The stored coin key is ignored by older builds.

## Final verification
- Whole Flutter suite passed, run in parts. Three strategy widget tests failed in a loaded parallel run, failed the same way on the code from before T170, and passed when run alone.
- Analyzer clean. `flutter build web` exit 0. `dart format` reports only `test/features/avatar/avatar_colors_test.dart`, which this plan does not touch.
- Web build with live OKX data: open, high and low of all four frames equal the values computed separately from daily candles; only the ticker is read each second; the coin survives a reload.
- Binance: the app's adapter against the live public API gives the same values as daily candles for all four frames. The Binance screen itself was not opened, because it needs an account connection.
- Not done: iOS build, phone check, independent audit (same session wrote and audited).

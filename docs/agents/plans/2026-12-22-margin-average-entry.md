# Small Change Plan: Average entry price on Binance margin cards

Status: COMPLETE (T164 PASS; live check by the user pending)
Approval: "Duyệt cả hai" (user, chat, 2026-12-22): revision 1 and a separate worktree for T164
Revision: 1
Date: 2026-12-22
Tier: S
Plan ID: PLAN-20261222-margin-average-entry
Domain: mobile (Flutter)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: client display only)

## Objective

In `Lệnh` → `Vị thế`, each Binance margin card shows a readable average entry price, or says why it is missing.

## User input

- Request: the average price of the current Binance holding cannot be seen.
- Clarification (2026-12-22): it is the average entry price on the order screen. The exact card and message were not stated.

## Evidence

- OBS-001: the USDⓈ-M card has a `Giá vào` field from `entryPrice` (`orders_screen.dart:1008`). It is unaffected.
- OBS-002: Binance returns no entry price for margin accounts. The app computes one from trade history and shows it only as `Giá vốn TB` in a 12 px muted line (`margin_account_card.dart:155`).
- REP-001: average 0.00000812 renders as `0.00`, because of `toStringAsFixed(2)`.
- REP-002: in VNĐ mode an average of 100 USDT renders as `2540000.00`, beside an index price of `110.00` in USDT.
- REP-003: with balances hidden, the average disappears. The futures card still shows `Giá vào`.
- REP-004: a failed history request shows `Chưa đủ dữ liệu giá vốn`, the same text as having no matching trades.
- OBS-003: the web proxy forwards both `myTrades` routes (400 with a dummy key, as for `account`), so a missing route is not the cause.
- Which of REP-001 to REP-004 the user met is not confirmed. All four are fixed.

## Decisions (confirmed by approving this revision)

- D-001: a margin card with an estimate row shows a line `Giá vào TB` with the value at 14 w700 in `palette.ink`. No figure: `—`, with the existing message kept.
- D-002: this value is always in the quote currency (USDT), like `Giá chỉ số` and the futures `Giá vào`. Profit still follows the selected currency.
- D-003: hiding balances hides profit and its percentage, but not `Giá vào TB`. This amends AC-208 of the 2026-11-07 spec for margin cards only. Assets keeps hiding the whole line.
- D-004: no figure and a failed request: `Không tải được lịch sử giao dịch`. This applies to margin cards and Assets.
- D-005: the Assets line keeps its wording and currency; only its average uses `formatAdaptiveNumber`.

## Scope

Allowed files:
- `lib/features/orders/presentation/widgets/margin_account_card.dart`
- `lib/features/orders/presentation/orders_screen.dart` (the `MarginAccountCard` call only)
- `lib/exchanges/binance/binance_estimated_pnl.dart`
- `test/features/orders/orders_binance_view_test.dart`
- `test/exchanges/binance/binance_estimated_pnl_test.dart`
- `test/features/portfolio/portfolio_scope_test.dart` (only if an expectation changes through D-004 or D-005)

Out of scope: estimate math, history reading, Convert and non-USDT pairs, manual cost entry, futures, pending and history cards, OKX.

## Implementation Step — P01

1. `_row`: when there is no usable figure and `entry.stale`, use the D-004 message, ahead of the other messages.
2. `estimatedPnlText`: format the average with the existing `formatAdaptiveNumber`.
3. `MarginAccountCard`: add `hidden` (default false) and the D-001 line. Drop `Giá vốn TB …` from the muted line, keep coverage, `chưa cập nhật` and message there, and omit that line when empty.
4. `orders_screen.dart`: pass the estimate even when balances are hidden, with `hidden: isBalanceHidden`.

Worked figures:

| ID | Input | Expected |
|---|---|---|
| W1 | quantity 1e7, cost 81.2 | `Giá vào TB`, `0.00000812` |
| W2 | quantity 1, cost 100, rate 25400 | `100.00`, and profit in đ |
| W3 | as W2, hidden | `100.00`, no profit, no percentage |
| W4 | empty cost, stale | `—` and `Không tải được lịch sử giao dịch` |
| W5 | empty cost, not stale | `—` and `Chưa đủ dữ liệu giá vốn` |
| W6 | short: quantity -2, cost 199.8 | `99.90` |

RED: W1 to W4 fail on the current code (see REP-001 to REP-004).
GREEN: W1 to W6 pass, then the four test files in T164.
Verification ceiling: V2.
Task buildability gate: YES, `flutter build web --no-pub`.
Stop if: a file outside the list or a change to estimate math is needed.

External verification: after release, the user checks one real margin card.
External configuration: none.

## Task

T164 implements P01. Executor Class E2, `gpt-6.2-sol` / `low`.

## Approval Gate

- [x] scope bounded, RED and GREEN defined, build command defined
- [x] user approval of revision 1
- [x] clean writer checkout: separate worktree at `2256403`; the main one has an unrelated change in `macos/Flutter/GeneratedPluginRegistrant.swift`

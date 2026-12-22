# Task 164 — Average entry price on Binance margin cards

Status: PASS
Plan: `docs/agents/plans/2026-12-22-margin-average-entry.md` revision 1, P01
Agent Role: implementation_executor
Executor Class: E2
Target Model: gpt-6.2-sol
Target Effort: low
Target Route: gpt-6.2-sol / low
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Dispatch Route Status: UNVERIFIABLE
Predecessors: none

## Dispatch compliance

The CCB dispatcher passes `--model gpt-6.2-sol` and `model_reasoning_effort=low` on the command line. This is the explicit binding. The runtime does not expose the effective route, so `UNVERIFIABLE` is a valid state; do not stop for it. Stop only if the runtime reports a different model or effort.

## Objective

A margin card shows `Giá vào TB` as plan decisions D-001 to D-005 define, or the reason it is missing.

## Scope

Allowed: only the files in the plan's Scope section, with its limits.
Forbidden: everything else, including estimate math, dependencies, and reading or changing protected configuration.

## Approved plan excerpt (verbatim, revision 1)

The plan file is not in the writer checkout. This excerpt is complete; do not look for the plan.

### Decisions (confirmed by approving this revision)

- D-001: a margin card with an estimate row shows a line `Giá vào TB` with the value at 14 w700 in `palette.ink`. No figure: `—`, with the existing message kept.
- D-002: this value is always in the quote currency (USDT), like `Giá chỉ số` and the futures `Giá vào`. Profit still follows the selected currency.
- D-003: hiding balances hides profit and its percentage, but not `Giá vào TB`. This amends AC-208 of the 2026-11-07 spec for margin cards only. Assets keeps hiding the whole line.
- D-004: no figure and a failed request: `Không tải được lịch sử giao dịch`. This applies to margin cards and Assets.
- D-005: the Assets line keeps its wording and currency; only its average uses `formatAdaptiveNumber`.

### Scope

Allowed files:
- `lib/features/orders/presentation/widgets/margin_account_card.dart`
- `lib/features/orders/presentation/orders_screen.dart` (the `MarginAccountCard` call only)
- `lib/exchanges/binance/binance_estimated_pnl.dart`
- `test/features/orders/orders_binance_view_test.dart`
- `test/exchanges/binance/binance_estimated_pnl_test.dart`
- `test/features/portfolio/portfolio_scope_test.dart` (only if an expectation changes through D-004 or D-005)

Out of scope: estimate math, history reading, Convert and non-USDT pairs, manual cost entry, futures, pending and history cards, OKX.

### Implementation Step — P01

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

## Execute

1. Add widget tests for W1 to W6 and text tests for D-004 and D-005. Run them and record RED.
2. Apply P01 steps 1 to 4.
3. Update existing expectations only where D-001, D-003, D-004 or D-005 changes them.

Preserve: profit amounts, percentages and colors; the Assets wording and hide rule; one history run per screen opening; null-safe sparse rows; no overflow at width 320 with text scale 2.0; a row without an estimate (USDT, loading) shows no `Giá vào TB`.

## Executor environment

The executor sandbox cannot run Flutter. Write the complete change and tests. Report `red` and `green` as `NOT_RUN` with the tests named in RED then GREEN order, `buildability` as `BLOCKED` with that reason, and `status` as `COMPLETED`. Return a valid structured report. Do not run `flutter pub get`. The coordinator runs everything under Verify on the host.

## Verify

RED first: W1 to W4 on the current code; expected to fail.
GREEN second: W1 to W6; expected to pass.

The test files are independent, so run them in one parallel invocation, with the analyzer at the same time:

- `flutter test --no-pub -j 4 test/exchanges/binance/binance_estimated_pnl_test.dart test/features/orders/orders_binance_view_test.dart test/features/orders/presentation/orders_screen_position_layout_test.dart test/features/portfolio/portfolio_scope_test.dart`
- `flutter analyze --no-pub` on the changed files

Verification ceiling: V2.

### Task Buildability Gate

Required: YES. Unit: the Flutter app.
Command: `flutter build web --no-pub`, alone, after the tests.

External Verification: NO.
External Configuration: none.

## Stop Conditions

Return `BLOCKED` on a design decision, missing information, or a write outside scope. Do not self-escalate; report `ROUTE_MISMATCH` on a different route.

## Remediation R01 (done by the coordinator)

Not dispatched: the user granted a task-specific override (chat, 2026-12-22, "Cho Claude tự sửa"). Only the two items below were changed.

Product code behavior is accepted. Fix only:

- AUD-164-01: in `orders_binance_view_test.dart`, the W1/W4/W5/W6 loop uses `find.text(average)`. For `—` it matches several cells, so W4 and W5 fail with `Bad state: Too many elements`. Scope the finder to the `Wrap` that contains `Giá vào TB`. Weaken no assertion.
- AUD-164-02: run `dart format` on `orders_screen.dart`, `margin_account_card.dart`, `binance_estimated_pnl_test.dart` and `orders_binance_view_test.dart`. No other change.

## Coordinator Audit

Attempts: 3. Attempts 1 and 2 (`01b9969c…`, `b61adcaa…`) stopped on coordinator contract gaps (plan absent from the checkout, route status left `PENDING`) and changed nothing. Attempt 3 is `2f9b206c…`.
Acceptance/scope: PASS. Five allowed files changed; D-001 to D-005 reviewed in the diff.
RED (host, new tests on original code): W1 to W6, D-004 and D-005 fail, as expected.
GREEN (host, after R01): the four T164 test files pass, 67 of 67. RED was rerun first with the final tests on the original code: W1 to W6, D-004 and D-005 fail.
Before R01, W4 and W5 failed through AUD-164-01.
Extra probe: no overflow at width 320 with text scale 2.0, for a figure, hidden and failed.
Analyzer: no issues in the changed areas. Format: clean.
Task buildability and final build: PASS. `flutter build web --no-pub` exit 0 after the last change.
Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / low).
Not verified: a real Binance margin account; native iOS and Android builds.
Verdict: PASS

# Task 165 — Binance position side and filled price

Status: PASS
Plan: `docs/agents/plans/2026-12-22-binance-side-fill-price.md` revision 1, P01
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

Binance one-way positions show the correct side, and orders without a limit price show the average filled price or `--`.

## Scope

Allowed: only the files in the excerpt's Scope section, with its limits.
Forbidden: everything else, including dependencies, and reading or changing protected configuration.

## Plan excerpt (verbatim, revision 1)

The plan file is not in the writer checkout. This excerpt is complete; do not look for the plan.

### Decisions (confirmed by approving this revision)

- D-001: `readPositions` maps `positionSide` LONG and SHORT as they are. Any other value (one-way `BOTH`, or missing) becomes `LONG` when `positionAmt` is above 0 and `SHORT` when it is below 0. The match against `/fapi/v2/account` keeps using the raw `positionSide`.
- D-002: `readHistory` fills `ExchangeOrder.average`. SWAP uses `avgPrice`. SPOT and MARGIN use `cummulativeQuoteQty / executedQty`. It stays null unless every number used is finite and above 0 (Binance returns a negative quote quantity when the data is unavailable).
- D-003: a history card with a price above 0 keeps `Giá: <price>`. Otherwise, with an average above 0, it shows `Giá khớp TB: <average>`. Otherwise it shows `Giá: --`. The card is shared, so OKX market orders follow the same rule.
- D-004: a pending card with no price above 0 shows `--` instead of `0.00`.
- D-005: in `resolveOrderNotional`, the Spot/Margin price-times-size fallback returns null for a Binance symbol that does not end in USDT, USDC or FDUSD. Without this, D-002 would show a BTC amount as dollars. It also corrects limit orders on those pairs.

### Scope

Allowed files:
- `lib/exchanges/binance/binance_reader.dart` (`readPositions` and `readHistory` only)
- `lib/features/orders/presentation/orders_screen.dart` (the price text of the pending and history cards only)
- `lib/features/orders/presentation/widgets/order_notional.dart`
- `test/exchanges/binance/binance_reader_test.dart`
- `test/exchanges/binance/binance_history_test.dart`
- `test/features/orders/presentation/orders_screen_history_layout_test.dart`
- `test/features/orders/presentation/orders_screen_mobile_layout_test.dart`
- `test/features/orders/presentation/widgets/order_notional_test.dart`

Out of scope: `readOrders`, `formatAdaptiveNumber`, trigger prices, OKX mapping, margin cards, position profit, new requests.

### Implementation Step — P01

1. `binance_reader.dart`: D-001 and D-002.
2. `orders_screen.dart`: D-003 and D-004.
3. `order_notional.dart`: D-005.

Worked figures:

| ID | Input | Expected |
|---|---|---|
| W1 | `BOTH`, amount 0.5 | side `LONG` |
| W2 | `BOTH`, amount -0.5 | side `SHORT` |
| W3 | hedge `LONG` 1 and `SHORT` -1 | unchanged |
| W4 | SWAP MARKET, price 0, avgPrice 55.1 | average 55.1 |
| W5 | SPOT and MARGIN MARKET, price 0, quote 110.2, executed 2 | average 55.1 |
| W6 | quote -1, or executed 0, or avgPrice 0 | average null |
| W7 | history card, price 0, average 55.1 | `Giá khớp TB: 55.10`, no `Giá: 0.00` |
| W8 | history card, price 100, average 99 | `Giá: 100.00` |
| W9 | history card, price 0, no average | `Giá: --` |
| W10 | pending card, price 0 | price row `--` |
| W11 | Binance SPOT `ETHBTC`, average 0.05, filled 1 | notional null |
| W12 | Binance SPOT `SOLUSDT`, average 55.1, filled 2 | notional 110.2 |

## Execute

1. Add tests for W1 to W12.
2. Apply P01 steps 1 to 3.
3. Update an existing expectation only where D-001 to D-005 change it.

Preserve: newest-first history, partial-failure issues, null-safe sparse rows, OKX sides and limit prices, no overflow at width 320 with text scale 2.0. Format changed files as `dart format` would.

## Executor environment

The executor sandbox cannot run Flutter. Write the complete change and tests. Report `red` and `green` as `NOT_RUN` with the tests named in RED then GREEN order, `buildability` as `BLOCKED` with that reason, and `status` as `COMPLETED`. Return a valid structured report. Do not run `flutter pub get`. The coordinator runs everything under Verify on the host.

## Verify

RED first: W1, W4, W5, W7, W9, W10 and W11 on the current code; expected to fail.
GREEN second: W1 to W12; expected to pass.

Run together, then format check:

- `flutter test --no-pub -j 6 test/exchanges/binance test/features/orders test/features/portfolio`
- `dart analyze lib test`

Verification ceiling: V2.

### Task Buildability Gate

Required: YES. Unit: the Flutter app.
Command: `flutter build web --no-pub`, alone, after the tests.

External Verification: NO.
External Configuration: none.

## Stop Conditions

Return `BLOCKED` on a design decision, missing information, or a write outside scope. Do not self-escalate; report `ROUTE_MISMATCH` on a different route.

## Coordinator Audit

Attempts: 1 (`fc1876b7…`). The dispatcher returned BLOCKED only because the sandbox cannot run Flutter, as the contract expects.
Dispatch note: the plan files were in a temporary plan root during the run, to keep the writer checkout clean. The attempt is therefore recorded in the ledger of that plan root.
Acceptance/scope: PASS. Eight allowed files changed; D-001 to D-005 reviewed in the diff.
RED (host, new tests on the original code): the tests for W1, W4, W5, W7, W9, W10 and W11 fail, as expected.
GREEN (host): Binance, orders and portfolio tests pass, 280 of 280. The remaining tests of the suite pass.
Analyzer: no issues. Format: clean.
Task buildability and final build: PASS. `flutter build web --no-pub` exit 0, written outside the repository.
Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / low).
Not verified: a real Binance account, including the margin `cummulativeQuoteQty` field; native iOS and Android builds.
Verdict: PASS

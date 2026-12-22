# Small Change Plan: Binance position side and filled price

Status: COMPLETE (T165 PASS; live check by the user pending)
Approval: "chỉ cần checkout nhánh mới, khỏi cần dùng worktree." (user, chat, 2026-12-22): revision 1, on a new branch in the main checkout instead of a worktree
Revision: 1
Date: 2026-12-22
Tier: S
Plan ID: PLAN-20261222-binance-side-fill-price
Domain: mobile (Flutter)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: client mapping and display only)

## Objective

On `Lệnh`, Binance one-way futures positions show the correct side, and orders without a limit price never show `Giá: 0.00`.

## User input

Request (2026-12-22): plan the fix for the SHORT label and the 0.00 price.

## Evidence

- REP-001: `positionSide` `BOTH` with amount 0.5 reaches the card as `BOTH`. The card prints `SHORT` in red for anything other than LONG or NET (`orders_screen.dart:781`, `binance_reader.dart:216`).
- REP-002: a filled MARKET order with price 0 has average null for SWAP, SPOT and MARGIN (`binance_reader.dart:322`). The card prints only the price, so `Giá: 0.00`.
- DOC-001 (Binance docs): one-way mode uses `BOTH`; futures `allOrders` has `avgPrice`; Spot `allOrders` has `cummulativeQuoteQty`, below 0 when unavailable.
- Not read in the docs: the signed `positionAmt` of `positionRisk`, and the margin `allOrders` fields. The app and its tests already treat short amounts as negative. If the margin field is absent, the card shows `--`.
- REP-001 and REP-002 were run with fake responses, not a real account.

## Approved content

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

RED: W1, W4, W5, W7, W9, W10 and W11 fail on the current code.
GREEN: W1 to W12 pass, then the Binance, orders and portfolio tests.
Verification ceiling: V2.
Task buildability gate: YES, `flutter build web --no-pub`.
Stop if: a file outside the list is needed.

External verification: after release, the user compares one market order with Binance.
External configuration: none.

## Task

T165 implements P01. Executor Class E2, `gpt-6.2-sol` / `low`.

## Approval Gate

- [x] scope bounded, RED and GREEN defined, build command defined
- [x] user approval of revision 1
- [x] writer checkout: the main folder on branch `fix/binance-side-fill-price` from `main`; no worktree

# Design Specification: DCA simulator for every open position

Status: APPROVED (user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-24
Tier: M
Source: user, chat, 2026-12-24: "làm cho mọi vị thế đang có trên mọi nền tảng (chủ yếu là OKX và Binance)"
Extends: `2026-12-24-dca-simulator-design.md` (Revision 2), which stays valid unless changed here

## 1. Goal

Choose any open leveraged position on OKX or Binance and run the five price scenarios from its live figures.

## 2. Observed facts

- OBS-1: the simulator accepts only the Binance isolated SOLUSDT long (`dca_position_source.dart`), and only when Binance is the selected connection.
- OBS-2: `scopedPositionsProvider` follows the filter of the Orders screen: with `SPOT` or `MARGIN` it returns nothing on Binance, with `SPOT` nothing on OKX. The simulator therefore needs its own reads.
- OBS-3: Binance futures come from `/fapi/v3/positionRisk`; the raw row is kept in `native`. Isolated and cross margin come from the account snapshot. All these paths are already allowed.
- OBS-4: `OkxPosition` leaves out `margin`, `mmr`, `liab`, `liabCcy`, `interest`, `ccy`. `/account/positions` and `/public/instruments` (contract size) are allowed paths of the OKX client.
- OBS-5: the OKX documentation (read 2026-12-24) says: `pos` counts contracts for SWAP and FUTURES; for MARGIN `posCcy` gives the direction; `margin` exists only for isolated positions; `liqPx` is an estimate from current equity.
- OBS-6: the Binance documentation could not be read (automated access refused). Its field names come from the running code and general knowledge.

## 3. Requirements

Positions
- REQ-1: opening the screen reads every configured connection, not only the selected one, and lists all open positions by exchange: pair, direction, type (isolated, cross, futures), value, and distance to liquidation. `Cập nhật vị thế` reads all again. No polling, no write request.
- REQ-2: the largest position that can be simulated is chosen first; the user can choose another. The choice lasts until the screen closes. No position figure is stored.
- REQ-3: supported: Binance isolated margin, cross margin and USDⓈ-M futures; OKX margin, perpetual and expiry futures. Long and short. Quote in USDT, USDC or another USD stablecoin.
- REQ-4: other positions (coin-margined contracts, options, pairs quoted in a coin) are listed with the reason why they cannot be simulated.
- REQ-5: one exchange or wallet that fails does not hide the others; the screen names what could not be read.
- REQ-6: a position is used only if quantity x price agrees with the value given by the exchange within 2%. Otherwise it is listed as not usable. This guards against a misread contract size or unit.

Model
- REQ-7: one calculator serves all kinds. Net assets are `E = K + s x Q x P` (`s` +1 long, -1 short; `K` the cash side). Each month: costs are taken from `K`, the threshold is checked, then `(cash + added) / P` is added to `Q`.
- REQ-8: thresholds. Margin: assets / debt at the ratio, for a long `P = (ratio x debt - other assets) / Q`, for a short `P = (assets / ratio - other debt) / Q`. Futures: net assets equal maintenance `m x Q x P`, for a long `P = -K / (Q x (1 - m))`, for a short `P = K / (Q x (1 + m))`. A long is touched at or below, a short at or above.
- REQ-9: ratio and `m` are taken so that today's threshold equals the liquidation price of the exchange when that is plausible, otherwise from the maintenance margin, otherwise the defaults 1.05 (isolated), 1.10 (cross) and 0.5%. The screen says which one is used, and it can be changed.
- REQ-10: costs. Margin: interest at the typed rate on the borrowed amount. Futures: funding at a typed yearly rate on the position value; default 10.95% for longs (0.01% every 8 hours) and 0 for shorts, whose possible income is not counted.
- REQ-11: cross positions: everything else in the account stays at today's prices, and the assets that protect the position are taken from the exchange's liquidation price. If there is none, the initial margin is used and the user can type the amount. The screen says so.
- REQ-12: results for the SOL isolated long stay exactly as they are.

Paths
- REQ-13: the five paths keep their relative shape for every coin: file price x live price / 57.98. Prices keep 2 decimals for coins from 10 USDT up (so SOL results stay unchanged, REQ-12) and 5 significant digits for cheaper coins. The hold prices scale in the same way for other coins than SOL.
- REQ-14: typed prices are kept per coin. Data stored by the current version is read as SOL data. Monthly cash, added amount and loan rate stay common; the funding rate is stored separately.

Screen
- REQ-15: the list stands at the top; choosing a position changes everything below. Labels follow the kind: loan and interest for margin, added exposure and funding for futures, `Bán khống` for shorts.
- REQ-16: profit, loss and ROI are colored everywhere, the list included. Hidden balances leave no amount, no quantity and no pair value on the screen or in its semantics.
- REQ-17: the tool card reads `Thử 5 kịch bản giá với vị thế đang có`.

## 4. Edge cases

- EDGE-1: both exchanges hold the same pair, or a hedge-mode account holds long and short of one pair: separate entries.
- EDGE-2: no liquidation price or `0`: REQ-9 and REQ-11 fallbacks; a long with enough cash has threshold 0.
- EDGE-3: a connection changes or credentials rotate during a read: late results are dropped.
- EDGE-4: no configured connection: the screen offers to add one. No open position: the screen says so.
- EDGE-5: cross margin with several debts: the debts stay at today's prices.

## 5. Acceptance

Expected figures come from a separate Python run (task 179).
- AC-1: all current simulator tests pass with unchanged figures. (REQ-12)
- AC-2: the reference figures of task 179 hold for futures long, futures short and margin short. (REQ-7, 8, 10)
- AC-3: fixtures of every kind in REQ-3 give the expected inputs; today's threshold equals the exchange's liquidation price. (REQ-3, 9, 11)
- AC-4: a wrong contract size, a coin-margined contract and an option are listed with a reason and never simulated. (REQ-4, 6)
- AC-5: with the Orders filter on `SPOT` and OKX selected, both exchanges are still read; one failing exchange leaves the other usable. (REQ-1, 5)
- AC-6: stored data of the current version is still read; no write contains a position figure. (REQ-2, 14)
- AC-7: choosing another position changes results, labels and prices; hidden balances leave no amount; no overflow at 320 px with 2x text and at 1280 px, light and dark. (REQ-15, 16)

## 6. Decisions (confirmed by approving this revision)

- D-1: one position is simulated at a time; no total over all positions.
- D-2: spot holdings are not positions here: they have no liquidation.
- D-3: coin-margined contracts and options are listed but not simulated.
- D-4: the monthly plan stays 200 own + 200 added by default for every position.
- D-5: Claude writes the code (task-specific override of the Codex route); one local commit per task; no push.

## 7. Risks

- RISK-1: cross liquidation depends on the whole account; the simulation is a simplification and says so.
- RISK-2: maintenance margin rises with position size (tiers). `m` is kept constant, so a much larger position would be liquidated earlier than shown.
- RISK-3: OBS-6. REQ-6 and the comparison with the exchange's liquidation price catch a misread field; the user's check against a real account remains necessary.

## 8. Out of scope

Orders of any kind, polling, other exchanges, fees, price moves within a month, dependencies, protected configuration, backend.

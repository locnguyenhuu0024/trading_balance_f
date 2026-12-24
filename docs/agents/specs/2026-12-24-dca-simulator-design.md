# Design Specification: DCA x2 simulator on the live position

Status: APPROVED (user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 2
Date: 2026-12-24
Tier: M
Domain: mobile (Flutter client, all platforms)

## 1. Request

User (chat, 2026-12-24): turn the SOL DCA x2 simulation into a real feature. Then, on revision 1: "Tốt nhất là lấy được dữ liệu của tôi ngay lúc tôi cần tính toán mô phỏng, sau đó mô phỏng các trường hợp với dữ liệu đó." The live position is therefore the starting point of every simulation, not a stored or built-in one.

The model is the user's file `Mo_ta_mo_phong_DCA_x2_SOL_2027.txt` (sections 3 to 7), run once in chat on 2026-12-24 with the results of its section 7.

## 2. Evidence

- OBS-1: `ToolsScreen` lists tools as `_ToolCard`s; each opens its own screen.
- OBS-2: `scopedAccountProvider` already gives `MarginAccountRow` with net, borrowed, interest, liquidation and index price of an isolated pair. No new endpoint is needed.
- OBS-3: `estimatedMargin` gives the average entry once `BinanceCostController.run` has read the trade history; `OrdersScreen._startCost` is the existing caller.
- OBS-4: `SecureStorageHelper` and `WebStorageHelper` keep small settings as one JSON value each (`FRACTAL_COINS`).
- OBS-5: charts are `CustomPainter`s; there is no chart package. The palette is grayscale; only PnL has color (`resolvePnlColor`).
- OBS-6: `hideBalanceProvider` hides amounts on the other screens.
- OBS-7: the threshold ratio 1.05 of the file is Binance's liquidation price x quantity / debt on the user's screenshot, so it can be read from the live row.
- OBS-8: the five paths of the file were written for a SOL price of 57.98.

## 3. Requirements

Live position
- REQ-1: opening the screen on a Binance connection reads the account anew (never a cached value) and simulates with it. `Cập nhật vị thế` reads again. There is no polling and no write request. The screen shows the time of the read.
- REQ-2: from the isolated SOLUSDT row: quantity from base net, principal and interest from the quote side, current price from the index price, start date today (UTC), entry from the estimated cost. The liquidation ratio is liquidation price x quantity / debt when that lies from 1.00 to 1.50, otherwise 1.05, and the screen says which one it is.
- REQ-3: every case without a usable position says why and offers the next step: OKX connection (choose a Binance one), no SOLUSDT position, short position, failed read (try again). No results are shown from example or old figures. If only the entry is missing, the other fields are filled and the entry is asked for. An entry computed on part of the quantity, and free USDT above 1% of the debt, are mentioned. A result that arrives after a connection change is dropped.
- REQ-4: the filled fields can be changed for a what-if; they are then marked as changed by hand, and `Cập nhật vị thế` brings the live values back. The position is never stored.

Model
- REQ-5: a pure Dart calculator applies section 5 of the file to 12 monthly prices. DCA dates are the first twelve 15ths after the start date. Interest is simple, on principal, by actual days / 365. Nothing is rounded before display.
- REQ-6: if the price is at or below the threshold before a DCA, the run stops: no cash is added for that month and nothing is reopened. The capital paid in is reported; the remaining assets are reported as not determined, never as 0.
- REQ-7: each month yields every output of section 6 of the file: date, price, quantity, entry, break-even with interest, threshold before and after, capital, debt, interest, net assets, profit, ROI, leverage, margin level, distance to liquidation, state.
- REQ-8: after the last DCA of an open position, net assets are given at 60, 100, 150, 200, 250, 300, 400 and 500 USDT, without further interest. A price at or below the threshold reads `Thanh lý`.

Scenarios
- REQ-9: the five paths A to E keep the shape of the file and follow the live price: file price x live price / 57.98, rounded to 2 decimals, before the calculation. At 57.98 they equal the file.
- REQ-10: the user can type any monthly price, monthly cash and loan, rate and ratio; results follow at once. A typed price stays as typed on later reads. An invalid value shows an error on its field, and the last valid results stay. `Về mặc định` restores paths and terms after a confirmation.
- REQ-11: typed prices, cash, loan and rate are stored on the device in one JSON value and restored when the screen opens. Damaged or out-of-range data falls back to the defaults.

Screen
- REQ-12: `Công cụ` gets a card `Mô phỏng DCA`. The first view after a read is a comparison of all five scenarios on the live position: final net assets, profit, ROI, or the month that touches the threshold. Choosing one shows its key figures with capital and net assets apart, the 12-month table, and the charts of section 6 of the file: all price paths (selected one emphasised, the others labelled), price with entry and threshold, capital against net assets, final comparison. Touch or hover shows the values of a month. Identity never depends on color alone.
- REQ-13: a permanent line says that prices are assumed, that moves within a month and fees are not modelled, and that a real position may be liquidated earlier.
- REQ-14: with balances hidden, the screen shows a notice and a button that shows balances, instead of any amount.

## 4. Input limits

Prices, quantity, entry: above 0. Principal, interest, cash, loan: 0 or more. Rate 0 to 100%. Ratio 1.00 to 2.00. Entry x quantity must exceed the principal, otherwise capital is not positive and ROI has no meaning; the screen then says so and leaves out ROI. Comma and dot are both accepted as decimal separator.

## 5. Edge cases

- EDGE-1: a loan so large that the threshold after a DCA is at or above the price: the month is kept in the table and the position is marked as touching the threshold at once. The file does not cover this case.
- EDGE-2: no debt: threshold 0, margin level shown as `—`, no division by zero.
- EDGE-3: threshold touched before the first DCA: no month row, capital is the initial capital.
- EDGE-4: price exactly equal to the threshold counts as touched.
- EDGE-5: a start date on a 15th gives a first DCA in the next month.

## 6. Acceptance

Test figures use a made-up position P0: quantity 10, entry 70, principal 300, interest 2, start 2027-01-01, ratio 1.05. Expected results come from a separate Python run of the same formulas, which also reproduces section 7 of the user's file.

- AC-1: P0 at price 57.98 gives the figures in task 175 for A, B, C; D stops before month 9 and E before month 11. (REQ-5 to 7)
- AC-2: hold figures; A at 500 USDT: 47,564.85. (REQ-8)
- AC-3: at a live price of 69.576, path A starts 66, 54, 38.4 and ends with net assets 9,496.60. (REQ-9)
- AC-4: with loan 0, D completes 12 months with profit -200.82; with ratio 1.10, D stops at month 8 and E at month 10. EDGE-1 to EDGE-5 behave as written.
- AC-5: a fixture account row gives the inputs of REQ-2; each case of REQ-3 has a test; each opening and each tap makes one new account read, and no write request is made. (REQ-1 to 3)
- AC-6: no storage write contains the position. Typed prices and terms survive reopening on native and web storage. (REQ-4, REQ-11)
- AC-7: the card opens the screen; changing one price changes the results; an invalid value keeps the last results and shows an error; a new read keeps typed prices and moves the others. (REQ-9, REQ-10, REQ-12)
- AC-8: no overflow at 320 px with 2x text and at desktop width, light and dark; the table scrolls sideways inside its own area. (REQ-12)
- AC-9: hidden balances leave no amount on the screen or in its semantics. (REQ-14)

## 7. Decisions (confirmed by approving this revision)

- D-1: SOL/USDT isolated long only, because the five paths are shaped for SOL.
- D-2: the live position is read at each opening and each tap; it is never stored, and the user's real figures appear in no repository file. (from the user's request)
- D-3: the paths follow the live price (REQ-9). Without this, the first month could jump far from the current price when SOL has moved since the file was written.
- D-4: Claude writes the code (task-specific override of the Codex executor route), as for the BMAG work.
- D-5: everything runs on the device; no backend.

## 8. Out of scope

Placing or scheduling orders, price forecasts, prices within a month, fees, slippage, other coins, short positions, PDF or image export, dependencies, protected configuration.

## 9. Risks

- RISK-1: the threshold follows one account reading; Binance may change it as the debt grows. The screen says so and the ratio can be changed.
- RISK-2: the estimated entry depends on the available trade history, so it can differ from Binance's figure, and the first computation can take a while. The threshold and net assets do not depend on it; profit, ROI and capital do.

## 10. Change log

| Revision | Change | Reason |
|---|---|---|
| 2 | Live position is the starting point; paths follow the live price; position not stored; made-up test figures | User, 2026-12-24 |

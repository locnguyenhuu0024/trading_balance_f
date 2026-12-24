# Design Specification: DCA simulator, handling a position near liquidation

Status: APPROVED (user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-24
Tier: M
Source: user, chat, 2026-12-24: "bây giờ mới đến giải pháp để xử lý các tình huống xấu", then "Làm kết hợp A & B". Read as directions 1 and 2 of the options offered: try ways of handling in the simulation, and show what the live position needs today.
Extends: `2026-12-24-dca-all-positions-design.md` (Revision 1), which stays valid unless changed here

## 1. Goal

Compare, for any supported position, what each way of handling a price that nears liquidation gives over the five paths; and show the amounts that bring today's position to a chosen safety level.

## 2. Observed facts

- OBS-1: the simulation always adds the same amount each month until the threshold is touched.
- OBS-2: with the made-up SOL long and a level of 30%, stopping the loan or using the cash for the debt avoids liquidation on path E but not on path D; reducing the position or adding money avoids both. At 20% nothing avoids D.
- OBS-3: contracts close to liquidation (6% to 14% away) are touched in the first month, before a monthly rule can act. Handling must also run on the start day.

## 3. Requirements

Rule
- REQ-1: the safety level `g` is the wanted distance to liquidation, 30% by default, from 5% to 80%.
- REQ-2: each month, after costs and the check of the threshold, the usual purchase is made if the distance after it is at least `g`. Otherwise the chosen way applies:
  - `Không xử lý`: the usual purchase (default, today's behavior).
  - `Ngừng vay thêm`: only the own cash buys (or sells short).
  - `Tăng bảo vệ`: the own cash repays the debt of a margin long, interest first, or is added as margin for the other kinds; no new exposure. Cash left after the last debt buys coins.
  - `Giảm vị thế`: as `Tăng bảo vệ`; if the distance is still below `g`, the smallest part of the position is closed at that price that reaches `g`.
  - `Nạp thêm tiền`: as `Tăng bảo vệ`; if still below `g`, the smallest amount that reaches `g` is added, up to the reserve in total (default 1,000). Added money counts as paid-in capital.
- REQ-3: `Giảm vị thế` and `Nạp thêm tiền` also act on the start day at today's price, before the first month.
- REQ-4: closing a part leaves net assets unchanged at that price; the average entry stays. Break-even is the price at which net assets equal the paid-in capital, so realized results are in it.
- REQ-5: the rule holds for margin and futures, long and short. Results with `Không xử lý` stay exactly as they are.

Results
- REQ-6: a table compares all five ways on all five paths: ROI in its color, or the month of liquidation. The chosen way applies to the whole screen: paths, charts, months.
- REQ-7: details show how many months were handled, how much was closed and how much was added; the month table names the action of each month; the start-day action is shown on its own.

Today
- REQ-8: a card on the live (or edited) position shows the distance today and, below `g`, two alternatives: the amount of money to add (margin long: debt to repay) or the coins to close with their value. At or above `g` it says so and gives the price at which `g` is reached.
- REQ-9: the wording states what reaches the level the user set. It does not recommend a way, and the app places no order.

Common
- REQ-10: way, level and reserve are stored with the monthly terms; stored data of the current version stays readable. No position figure is stored. `Về mặc định` resets them too.
- REQ-11: profit, loss and ROI are colored; hidden balances leave no amount; no overflow at 320 px with 2x text.

## 4. Edge cases

- EDGE-1: the price jumps past the threshold between two months: liquidation, whatever the way. The note says that the check is monthly.
- EDGE-2: the reserve is used up: the rest is added, then the position goes on without more.
- EDGE-3: no debt or threshold 0: always safe.
- EDGE-4: entry unknown: ROI is unknown; the table shows liquidation or `—`.

## 5. Acceptance

- AC-1: every current figure and test stays with `Không xử lý`. (REQ-5)
- AC-2: the reference figures of task 182 hold; they come from a separate Python run that searches by bisection instead of using formulas. (REQ-2 to 4)
- AC-3: after closing or adding the amount of the card, the distance is `g` for each kind and direction; one percent less does not reach it. (REQ-8)
- AC-4: older stored terms are read; new ones survive a restart. (REQ-10)
- AC-5: choosing a way changes the whole screen; the table, colors, hidden state and sizes as in REQ-6, 7 and 11.

## 6. Decisions (confirmed by approving this revision)

- D-1: `Không xử lý` stays the default; the user turns handling on.
- D-2: one way at a time; no mix beyond what `Giảm vị thế` and `Nạp thêm tiền` already contain.
- D-3: trading fees and price moves within a month are still not counted.
- D-4: no alerts and no orders in this plan.
- D-5: Claude writes the code (task-specific override of the Codex route); one local commit per task; no push.

## 7. Risks

- RISK-1: a fast fall within a month can liquidate before any of these ways acts; real results can be worse.
- RISK-2: cross positions keep the simplification of the earlier design, so today's amounts are approximate there. The card says so.

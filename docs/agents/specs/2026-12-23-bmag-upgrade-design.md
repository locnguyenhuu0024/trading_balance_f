# Design Specification: BMAG page upgrade

Status: APPROVED (user, chat, 2026-12-23, "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-23
Tier: M
Domain: mobile (Flutter client, all platforms)

## 1. Request

User (chat, 2026-12-23): do all four review groups (display bugs, request volume, candle accuracy, UI/code) and add one horizontal line marking the open price on every timeframe. The user asked for Claude to do the work.

## 2. Evidence

- OBS-1: an empty candle list returns `null` and drops the card with its month/year arrows (`fractal_provider.dart:228`, `:191`).
- OBS-2: coin and period are provider dependencies, not keys; with `skipLoadingOnReload` the old values show under the new title (`fractal_screen.dart:151`).
- OBS-3: `Future.wait` plus `AsyncValue.when`: one failed frame replaces all content.
- OBS-4: the refresh button is busy during each automatic reload (`fractal_screen.dart:125`).
- OBS-5: a 1 s timer reloads all four frames, closed periods included, with no lifecycle handling.
- OBS-6: OKX `fractalCandles` bypasses the request coordinator, so there is no 429 backoff. An OKX error envelope is swallowed as "no data".
- OBS-7: W1 quarters are 42 h but use 4H bars; M1 quarters are 6 h x days but use UTC daily bars.
- OBS-8: Y1 monthly bars are UTC. In zones behind UTC, January is dropped and labels shift by one. The bars are grouped by calendar quarter, while the card shows four equal spans.
- OBS-9: day labels are 7.5 px, times 9 px; `LIVE` is a constant; the coin is not stored.
- `getTicker` already exists on both adapters and uses the coordinator.

## 3. Requirements

Data
- REQ-1: D1, W1 and M1 are computed from 1H bars, paged until the period start is covered. M1 daily candles are aggregated by local day. Residual error exists only in half-hour zones (Kolkata), at most 30 minutes.
- REQ-2: Y1 keeps UTC monthly bars, selected and labelled by UTC month. Quarters are calendar quarters, and the card shows their real dates.
- REQ-3: OKX candle reads use the shared public lane. An unknown instrument means "no such pair"; any other error is an error, never empty data. The same applies to Binance.

Refresh
- REQ-4: each frame loads independently, keyed by connection, coin, period and time zone. Values of another key are never shown.
- REQ-5: one ticker read per second feeds the price of the current-period cards, and extends the running candle's close, high and low. Candles reload every 60 s (D1, W1) or 5 min (M1, Y1), and at period rollover. M1 reloads only the newest page.
- REQ-6: closed periods are read once and kept in a bounded in-memory cache; only manual refresh reloads them. Their cards show the closing price of the period.
- REQ-7: polling stops when the app is hidden or paused and resumes at once on return. An unfocused but visible desktop window keeps polling.
- REQ-8: automatic retries back off 1, 2, 4 … 30 s and respect the coordinator's `retryAt`.

UI
- REQ-9: a failed reload keeps the last values. A failed first load shows an error and `Thử lại` on that card only.
- REQ-10: a period without candles keeps its card, arrows, a message and `Về hiện tại`. The next arrow is disabled at the current period.
- REQ-11: the refresh button is busy only during a manual refresh.
- REQ-12: the badge reads `LIVE` while the last price is at most 10 s old, otherwise `Mất kết nối · HH:mm:ss` (time of the last price).
- REQ-13 (new): each card (D1, W1, M1, Y1) draws one dashed horizontal line at the period's open price, across the full width of the four-quarter chart, empty quarters included. The daily/monthly chart in M1 and Y1 draws the same line. The line is labelled `Mở`, is explained in the legend and has a semantics label. No candles: no line.
- REQ-14: chart labels are at least 10 px before text scaling. M1 labels days 1, 5, 10, 15, 20, 25 and the last day. No overflow at 320 px with 2x text.
- REQ-15: the selected coin is stored per connection and restored at start. Invalid stored data falls back to BTC.
- REQ-16: the screen is split into typed widgets, with no `dynamic`; candles are drawn by a `CustomPainter`.

## 4. Acceptance

- AC-1: with fixed 1H fixtures in UTC, Ho Chi Minh and New York, quarter and daily OHLC match hand-computed figures, including a candle on each side of a W1 and M1 quarter boundary. (REQ-1)
- AC-2: in New York, Y1 shows January to December labelled 1 to 12. (REQ-2)
- AC-3: a 429 closes the lane; an unknown pair and a transport error give different results on both exchanges. (REQ-3)
- AC-4: after a coin or month change, no frame shows a value of the old key. (REQ-4)
- AC-5: with a fake clock, 60 s on current periods makes at most 60 ticker reads, plus one reload each for D1 and W1; a closed month makes no further candle read. (REQ-5, REQ-6)
- AC-6: no read while paused; one immediate read on resume. Backoff steps are observed. (REQ-7, REQ-8)
- AC-7: one failing frame leaves the other three and its own last values visible. Going to an empty period and back works. (REQ-9, REQ-10)
- AC-8: automatic reads never disable the refresh button; the badge changes after 10 s. (REQ-11, REQ-12)
- AC-9: the line is at the open price's y position in all four cards, and in the small charts. (REQ-13)
- AC-10: no overflow at 320 px with 2x text; label rules hold. (REQ-14)
- AC-11: the coin survives a restart, separately per connection, native and web. (REQ-15)

## 5. Decisions (confirmed by approving this revision)

- D-1: the open line is the open of the whole period, not of each quarter.
- D-2: Y1 quarters are calendar quarters (Jan–Mar …), which is how the data is already grouped.
- D-3: a coin change keeps the chosen month and year.
- D-4: Claude writes the code (task-specific override of the Codex executor route, user, 2026-12-23).

## 6. Out of scope

Websocket prices, new timeframes, backend, dependencies, other screens, protected configuration.

## 7. Risks

- Opening M1 on OKX needs about 3 reads for the current month and up to 8 for an old one, spaced 250 ms, so an old month can take a few seconds the first time.
- A wick between two ticker reads appears only at the next candle reload.

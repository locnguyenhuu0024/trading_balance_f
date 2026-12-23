# Task 174 — BMAG in UTC, with the change since the open

Status: PASS (coordinator, 2026-12-23)
Plan: this file (tier S, compact plan). PLAN-20261223-bmag-utc-change-r1
Approval: user, chat, 2026-12-23: "Khóa UTC đi, ghi rõ trên trang", the percent change per frame, and "Claude làm đi"
Agent Role: coordinator writes the code (user override); no Codex dispatch
Depends on: T173 PASS

## Requirements
- REQ-1: every BMAG frame uses UTC, whatever time zone the settings hold. This replaces the local periods of REQ-1 in the 2026-12-23 BMAG upgrade specification.
- REQ-2: the page says that its candles are in UTC, and the settings text says that BMAG is the exception.
- REQ-3: each frame shows the percent change of its price against its own open. A past period uses its close. No open or a zero open shows nothing.

## Scope
`lib/features/fractal_tracker/**`, the time-zone description in `settings_screen.dart`, and their tests. Everything else is forbidden, protected configuration included.

## Verification
RED on the old code, then GREEN; analyzer; the whole Flutter suite; web build; the page with live data.

## Result
RED: on the old code, with the setting on Ho Chi Minh City, the 17:00 UTC candle fell on the next day. The percent change did not exist there.
GREEN: 55 BMAG tests and every other test group; the strategy group ran out of time beside the other groups and passed when split (167 tests).
Analyzer clean; web build exit 0. On the built page with live OKX data (ETH), the four changes equal the shown price against the shown open.
Audit by the same session that wrote the code. Not checked: iOS build, phone, the Binance page.

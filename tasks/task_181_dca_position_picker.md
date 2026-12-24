# Task 181 — DCA simulator: choose a position

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-dca-all-positions-design.md` (Revision 1)
Plan: PLAN-20261224-dca-all-positions-r1
Agent Role: coordinator (task-specific override, spec D-5); no Codex dispatch
Requirements: REQ-2, REQ-15 to REQ-17. Acceptance: AC-6, AC-7
Depends on: T180 PASS

## Contract
- The list by exchange at the top; the chosen entry is marked by more than color; entries that cannot be simulated show their reason and cannot be chosen.
- Labels, inputs and notes per kind; `Bán khống` for shorts; the cross simplification is named.
- Profit, loss and ROI colored; hidden balances show the notice instead of the list.

## Scope
Allowed: `lib/features/dca_simulator/presentation/**`, `lib/features/tools/tools_screen.dart` (card text), `test/features/dca_simulator/**`, `test/features/tools/tools_screen_test.dart`. Everything else is forbidden, protected configuration included.

## Verification
- RED: a hidden balance leaks an amount through the list; an unusable entry can be chosen; a short is touched from the wrong side.
- GREEN: choosing changes results, labels and prices; nothing of the position is stored; no overflow at 320 px with 2x text and at 1280 px, light and dark.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`; at the end the whole suite.

## Result
RED: with hidden balances showing the list, unusable entries open to a tap and a short touched from below, three of the new tests failed.
GREEN: whole suite 928 of 928 in three parallel groups (237 + 332 + 359). Analyzer clean. `flutter build web --no-pub` exit 0 after the last product change.
Browser check with made-up positions at 1280 px light and 390 px dark: list, choice, colors and labels fine, no console errors. One cut label shortened afterwards ("Đòn bẩy thêm").
Differs from REQ-13: for a short the hold prices are the same steps mirrored below today's price; above it nearly every one would read "Thanh lý".
The exchange switch was removed from this screen, because it reads all connections. The SOL-only lookup and its tests are gone; their cases moved to the new tests.
Not checked: real accounts, a phone, iOS. Audit by the same session that wrote the code.

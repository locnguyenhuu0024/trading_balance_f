# Task 177 — DCA simulator: screen

Status: PENDING
Specification: `docs/agents/specs/2026-12-24-dca-simulator-design.md` (Revision 2)
Plan: PLAN-20261224-dca-simulator-r2
Agent Role: coordinator (task-specific override, spec D-4); no Codex dispatch
Requirements: REQ-1, REQ-3, REQ-4, REQ-10, REQ-12 to REQ-14. Acceptance: AC-7 to AC-9
Depends on: T176 PASS

## Contract
- Card `Mô phỏng DCA`, subtitle `Tích lũy SOL x2 từ vị thế hiện tại`, after `Hỗ trợ / kháng cự`.
- Order on the screen: live position with its read time and `Cập nhật vị thế`, comparison of the five scenarios, details of the selected one (key figures, charts, table, hold figures), inputs (monthly terms, 12 prices), assumptions line. On wide windows the inputs stand beside the results.
- While reading: a skeleton, no figures. Each reason of REQ-3 has its own text and action.
- Charts: selected path in ink, others gray with their letter at the line end; threshold dotted, entry dashed, both named in a legend; a stopped position ends its lines at the month it touches; its bar in the comparison shows capital only and reads `Thanh lý` with the month. Every chart has a semantics label with its key numbers.
- Text in Vietnamese; prices and amounts formatted like the rest of the app.

## Scope
Allowed: `lib/features/dca_simulator/presentation/**`, `lib/features/tools/tools_screen.dart` (one card), `test/features/dca_simulator/**`, `test/features/tools/tools_screen_test.dart`. Everything else is forbidden, protected configuration included.

## Verification
- RED: no position shows its reason and no figure; an invalid price keeps the last results and shows an error; hidden balances leave no amount in text or semantics; D shows the touch and no net assets figure.
- GREEN: the card opens the screen and reads at once; P0 shows its AC-1 figures; one changed price changes them; reset restores them; no overflow at 320 px with 2x text and at 1280 px, light and dark.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
PENDING

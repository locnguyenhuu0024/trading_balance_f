# Task 184 — Screen arrangement: model, storage, bar and `Thêm`

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-screen-layout-design.md` (Revision 1)
Plan: PLAN-20261224-screen-layout-r1
Agent Role: coordinator (task-specific override, see plan); no Codex dispatch
Requirements: REQ-1 to REQ-5, REQ-8 to REQ-10. Acceptance: AC-1 to AC-4, AC-6
Depends on: none

## Contract
- One screen list and one stored arrangement drive the bar and `Thêm`; without stored data both look as today.
- Unreadable, unknown, repeated, missing and surplus entries follow EDGE-1 to EDGE-3; `Cài đặt` is always visible.
- First tab on start and after a change of exchange; EDGE-4 when the open tab leaves the bar.
- `Tài sản`, `Lệnh`, `Thị trường`: back button as a page. `Sàn & tài khoản`: room for the bar as a tab.

## Scope
Allowed: the plan's files except the two Settings files, with their tests. Everything else is forbidden, protected configuration included.

## Verification
- RED: stored data hides `Cài đặt`; five visible screens in the bar; damaged JSON; the open tab disappears.
- GREEN: AC-1, AC-2, AC-3, AC-6 (model).
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: with temporary faults (Settings can be hidden, no limit for the bar, damaged JSON not caught, no reset after a change of exchange) five tests failed. Faults removed.
Found on the way and fixed: `Tài sản` as a page overflowed by 10 px at 320 px with 2x text; the back button appeared on a tab when it was rebuilt under an open sheet (five tests failed before the fix). The screens now ask their own route (`ModalRoute.canPopOf`).
Open: `BMAG`, `Hỗ trợ / kháng cự` and `Mô phỏng DCA` have the same back button fault as tabs. Their files are outside the approved list; the user decides.
GREEN: navigation, start-up, `Thêm`, connections, switch of exchange and backend gate tests pass (two groups, no failure). Analyzer clean. `flutter build web --no-pub` exit 0.
Audit by the same session that wrote the code.

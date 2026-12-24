# Task 185 — Screen arrangement: the page in Settings

Status: PASS (coordinator, 2026-12-24)
Specification: `docs/agents/specs/2026-12-24-screen-layout-design.md` (Revision 1)
Plan: PLAN-20261224-screen-layout-r1
Agent Role: coordinator (task-specific override, see plan); no Codex dispatch
Requirements: REQ-3 to REQ-7, REQ-10. Acceptance: AC-4 to AC-8
Depends on: T184 PASS

## Contract
- Row `Sắp xếp màn hình` under `HIỂN THỊ & GIAO DIỆN`; page with two groups, drag handles, switches, fixed `Thêm`, `Về mặc định`.
- Changes apply at once; a failed write returns to the last stored arrangement with a message.
- A fifth visible screen in the bar is refused with a message, by drag and by switch.

## Scope
Allowed: `settings_screen.dart`, `settings_screen_layout_page.dart`, `lib/core/navigation/**`, their tests. Everything else is forbidden, protected configuration included.

## Verification
- RED: a fifth screen by drag and by switch; a failed write; an attempt to hide `Cài đặt`.
- GREEN: AC-6, AC-8, drag across groups; at the end the whole suite.
- Gate: `flutter analyze --no-pub`; `flutter build web --no-pub`.

## Result
RED: with temporary faults (no message for a full bar or a failed write, wrong group next to the fixed row, a working switch for Settings) four tests failed. Faults removed.
GREEN: 9 of 9 page tests; whole suite 972 of 972 in three groups (390 + 172 + 410). Analyzer clean. `flutter build web --no-pub` exit 0.
Browser check without an account at 390 px dark and 1280 px light: drag within and across groups, refusal of a fifth screen, hiding, restart, `Tài sản` as a page with a way back. No console errors.
Seen there: `BMAG` as a tab shows a back arrow while the exchange picker is open; it goes with the next refresh (see task 184, open point).
Not checked: `Tài sản` as a page with the 3D figure (needs an account), a phone, iOS. Audit by the same session that wrote the code.

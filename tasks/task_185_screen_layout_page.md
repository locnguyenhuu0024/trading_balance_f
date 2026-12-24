# Task 185 — Screen arrangement: the page in Settings

Status: READY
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

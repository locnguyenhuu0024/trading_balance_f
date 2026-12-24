# Task 186 — Back button of BMAG, Hỗ trợ / kháng cự and Mô phỏng DCA as tabs

Status: PASS (coordinator, 2026-12-24; approved by the user, chat, 2026-12-24: "Sửa luôn")
Specification: `docs/agents/specs/2026-12-24-screen-layout-design.md` (Revision 1)
Plan: PLAN-20261224-screen-layout-r1, follow-up to the open point of T184
Agent Role: coordinator (task-specific override, see plan); no Codex dispatch
Requirements: REQ-9
Depends on: T185 PASS

## Contract
A back button only when the screen itself was opened as a page; none on a tab, also while a sheet is open above it.

## Scope
Allowed: the back button line in `fractal_screen.dart`, `support_resistance_screen.dart`, `dca_simulator_screen.dart`; `test/core/navigation/arranged_navigation_test.dart`.

## Verification
- RED: each of the three as a tab, rebuilt under an open sheet, before the fix.
- GREEN: the same after the fix; `Thêm`, connections and the tests of the three screens.
- Gate: analyzer; `flutter build web --no-pub`.

## Result
RED: before the fix the test failed for all three screens, each with a back button found on the tab.
GREEN: navigation, `Thêm`, connections and shared widgets (+114 -1; the one failure was a timer left by the new BMAG test itself, which then disposed its providers and passed with its whole file, 16 of 16); BMAG, support and resistance, DCA (+160, no failure). The rest of the suite was not run again.
Analyzer clean. `flutter build web --no-pub` exit 0. Not looked at in the browser again. Audit by the same session that wrote the code.

# Implementation Plan: Arrange and hide the app's screens

Status: DONE (approved by the user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-24
Tier: M
Plan ID: PLAN-20261224-screen-layout-r1
Specification: `docs/agents/specs/2026-12-24-screen-layout-design.md` (Revision 1)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: one Flutter client feature; no backend or wire change)
Writer: Claude (task-specific override of the default E3 Codex route, takes effect only with approval of this plan). The audit is then by the same session, so it is not independent.
Git: new branch `feature/screen-layout` from `main` (e74e309), one local commit per task, no push.

| Task | Content | REQ | AC | Depends |
|---|---|---|---|---|
| T184 | Arrangement model, storage, start-up, shell and `Thêm` built from it, screens usable as tab and as page | 1–5, 8–10 | 1–4, 6 | — |
| T185 | Page `Sắp xếp màn hình` and its row in Settings | 3–7, 10 | 4–8 | T184 |

## Approach

- One list of screens (name, short label, icon, description, builder) feeds bar, `Thêm` and the new page, in place of two hand-written lists.
- The arrangement is a plain value with pure functions for reading, moving and hiding; it is stored as JSON under the new key `SCREEN_LAYOUT`, the way the other settings are.
- Flutter's own `ReorderableListView`; no new dependency. The code removed on 2026-11-07 serves as reference only: it knew no groups and mixed in the floating bar.

## Files

`lib/core/navigation/**`, `lib/features/tools/tools_screen.dart`, `lib/features/settings/presentation/settings_screen.dart`, new `lib/features/settings/presentation/settings_screen_layout_page.dart`, `lib/core/security/secure_storage_helper.dart`, `lib/main.dart` (start-up and web storage); page heading or frame only: `portfolio_screen.dart`, `orders_screen.dart`, `market_screen.dart`, `connections_screen.dart`. Matching tests under `test/`. Any other file: stop and ask.

## Verification

Per task: RED, GREEN, `flutter analyze --no-pub`, `flutter build web --no-pub`. At the end: whole suite and a browser check at phone and desktop width, light and dark. Not covered here: a phone, iOS.

## Rollback

Revert the task commits. An older version ignores the new key.

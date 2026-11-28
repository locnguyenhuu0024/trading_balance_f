# Task 162 — Avatar Flutter: motion level setting, try-dance button, renderer wiring

Status: READY
Agent Role: implementation_executor
Executor Class: E3
Target Model: gpt-6.2-sol
Target Effort: medium
Target Route: gpt-6.2-sol / medium
Routing Policy: EXECUTOR_ROUTING_POLICY.json v3 (OptCodex v1.5.1)
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Specification: `docs/agents/specs/2026-11-22-pnl-avatar-3d-design.md` (Revision 6)
Plan: `docs/agents/plans/2026-11-22-pnl-avatar-3d.md` (Revision 6, PLAN-20261128-pnl-avatar-3d-r6)
Requirements: REQ-243
Acceptance Criteria: AC-242
Decisions: D-050, D-051, CD-24, CD-25

## 1. Dispatch Compliance
The CCB dispatcher passes `--model gpt-6.2-sol` and `model_reasoning_effort=medium`. `UNVERIFIABLE` is a valid state.

## 2. Objective
Users pick "Chuyển động" Tĩnh / Vừa phải / Sôi động in Settings and try dances in the customize preview; the choice persists and reaches the runtime.

## 3. Preconditions
T158 and T161 PASS (bundle understands the new messages; otherwise they are fatal `protocol` errors). Executor sandbox cannot run Flutter: write complete code, report RED/GREEN `NOT_RUN`, buildability `BLOCKED` with that reason.

## 4. Allowed Scope (exact files)
New: `lib/features/avatar/domain/avatar_motion.dart`, `test/features/avatar/avatar_motion_test.dart`.
Modify: `lib/core/security/secure_storage_helper.dart`, `lib/main.dart`, `lib/features/avatar/presentation/avatar_renderer.dart`, `lib/features/avatar/presentation/avatar_renderer_native.dart`, `lib/features/avatar/presentation/avatar_renderer_web.dart`, `lib/features/avatar/presentation/avatar_view.dart`, `lib/features/avatar/presentation/floating_avatar.dart`, `lib/features/settings/presentation/settings_screen.dart`, `lib/features/settings/presentation/settings_avatar_customize_page.dart`, `lib/features/portfolio/presentation/portfolio_screen.dart`, `test/features/avatar/floating_avatar_test.dart`, `test/features/settings/settings_avatar_toggle_test.dart`, `test/features/settings/settings_avatar_customize_page_test.dart`, `test/features/portfolio/portfolio_avatar_test.dart`, `test/core/widgets/app_startup_test.dart`.

## 5. Forbidden Scope
Protected files (incl. `pubspec.yaml`); `assets/**`, `tools/**`; PnL math; unrelated settings.

## 6. Executor Contract
1. `avatar_motion.dart`: `enum AvatarMotionLevel {still('still','Tĩnh'), moderate('moderate','Vừa phải'), lively('lively','Sôi động')}` with `wireName`, `label`, `static fromWire(String?)` (null/unknown → moderate); `const avatarTryClips = [('dance','Nhảy'), ('cheer','Cổ vũ'), ('wave','Vẫy tay'), ('clap','Vỗ tay')]` (ids must equal runtime ids); `avatarMotionLevelProvider` (default moderate).
2. Storage: key `AVATAR_MOTION`, `getAvatarMotion`/`saveAvatarMotion(String)`; `WebStorageHelper` overrides (`StateError` on failed save); `AppStartupData.avatarMotionLevel` preloaded in its own try/catch (failure → moderate); provider override. Mirror `AVATAR_FRAMING` at every touchpoint.
3. Renderer: `void setMotionLevel(AvatarMotionLevel)` → `{'type':'setMotionLevel','level':wireName}` — native: stored and in the initial messages; web: stored, replayed on ready after `setFraming`. `void playMotion(String id)` → `{'type':'playMotion','id':id}`, one-shot, never replayed; dropped before ready.
4. Shared `bool isFatalAvatarError(String code)` (non-fatal: `outfit`, `motion`) used in native, web and `AvatarView`. `decodeAvatarEvent` accepts interaction kind `doubleTap`; `{type:'motion',…}` events stay ignored (null).
5. `AvatarView`: `motionLevel` param (default moderate), sent on init and only on change; `motionRequest` param `({String id, int serial})?` sent when the serial changes, held until `AvatarModelLoaded` if not loaded yet. `FloatingAvatar` passes `motionLevel`; home passes `avatarMotionLevelProvider`.
6. Settings: in the avatar display group, after "Khung hình" and before the size slider, "Chuyển động" with `SegmentedButton<AvatarMotionLevel>` (key `settings-avatar-motion`, 48 dp, same style as framing); disabled when the avatar is off; optimistic provider, save, failure → restore + SnackBar "Không lưu được cài đặt". When `MediaQuery.disableAnimationsOf(context)` is true show helper text "Đang tắt do cài đặt giảm chuyển động của hệ thống".
7. Customize page: `FilledButton.tonalIcon` "Thử điệu nhảy" (key `customize-try-motion`, min height 48) between the preview and the tabs (or above the colour section when there are no tabs); each press sends the next `avatarTryClips` id to the preview via `motionRequest` (serial++); Semantics label `Thử điệu nhảy: <label>` of the clip it will play; preview gets `motionLevel` from the provider; disabled under `disableAnimationsOf`; does not mark the page dirty.
8. Tests (`RED-162`/`GREEN-162`): fromWire/round trip; startup restore + read failure → moderate; renderer/FakeAvatarRenderer records `motionLevels` and `playedMotions` (do not reuse the existing `motion` field); AvatarView sends level once on init and only on change, motion request only on serial change and after model load; `motion` error keeps the view; `doubleTap` decodes; settings row disabled when off, save + failure rollback, reduced-motion hint; try button cycles ids, disabled under reduced motion, not dirty; home passes the saved level.

## 9. Mandatory Verification (host, coordinator)
### RED — RED-162
`flutter test --no-pub test/features/avatar/avatar_motion_test.dart test/features/avatar/floating_avatar_test.dart test/features/settings/settings_avatar_toggle_test.dart test/core/widgets/app_startup_test.dart --plain-name "RED-162"`.
### GREEN — GREEN-162
Same files plus `test/features/settings/settings_avatar_customize_page_test.dart`, `test/features/portfolio/portfolio_avatar_test.dart`, `--plain-name "GREEN-162"`; V4 `flutter test --no-pub`.
### Task Buildability Gate
Command: `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings && flutter build web --no-pub`; coordinator also builds apk debug and iOS simulator and walks through levels, double-tap, try button, reduced motion, relaunch.
Result: pending

## 13. Remediation R01 (coordinator audit attempt 1 → REWORK)

Attempt `5b140893…` committed as the starting point. Host evidence: analyze No issues; V4 791 pass / 1 fail. Product code reviewed and accepted (domain, storage, renderers, non-fatal `motion`, `doubleTap`, AvatarView change-only sends and queued request, settings row with rollback and reduced-motion hint, try button cycling clips).
AUD-162-1 (Must; test defect, same as AUD-154-1) in "GREEN-162 tries each clip in order without a dirty change": "A SemanticsHandle was active at the end of the test" — `addTearDown(semantics.dispose)` runs after Flutter's end-of-test check. Remove it and call `semantics.dispose();` as the last statement of that test body. Nothing else.
Allowed write files (exact): `test/features/settings/settings_avatar_customize_page_test.dart`.
RED-162-R01: record `grep -n "addTearDown(semantics.dispose)" test/features/settings/settings_avatar_customize_page_test.dart` (matches) before editing.
GREEN-162-R01: coordinator reruns GREEN-162 and V4 on host.

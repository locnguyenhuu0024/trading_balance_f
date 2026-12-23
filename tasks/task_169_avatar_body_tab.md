# Task 169 — Avatar customize: "Cơ thể" tab, storage and wiring

Status: PASS (coordinator audit, 2026-12-23)
Agent Role: implementation_executor
Executor Class: E3
Target Model: gpt-6.2-sol
Target Effort: medium
Target Route: gpt-6.2-sol / medium
Routing Policy: EXECUTOR_ROUTING_POLICY.json v3 (OptCodex v1.5.1)
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Specification: `docs/agents/specs/2026-11-22-pnl-avatar-3d-design.md` (Revision 8)
Plan: `docs/agents/plans/2026-11-22-pnl-avatar-3d.md` (Revision 8, PLAN-20261223-pnl-avatar-3d-r8)
Requirements: REQ-251, REQ-253
Acceptance Criteria: AC-253
Decisions: CD-35

## 1. Objective
Users shape each avatar with five sliders or a preset; the shape previews live, persists per model and appears on the home avatar.

## 2. Preconditions
T168 PASS. If the sandbox cannot run Flutter, write complete code and report RED/GREEN `NOT_RUN` and buildability `BLOCKED` with that reason; the coordinator runs them on the host.

## 3. Allowed Scope (exact files)
New: `lib/features/avatar/domain/avatar_body.dart`, `test/features/avatar/avatar_body_test.dart`.
Modify: `lib/features/avatar/presentation/avatar_renderer.dart`, `lib/features/avatar/presentation/avatar_renderer_native.dart`, `lib/features/avatar/presentation/avatar_renderer_web.dart`, `lib/features/avatar/presentation/avatar_view.dart`, `lib/features/avatar/presentation/floating_avatar.dart`, `lib/features/portfolio/presentation/portfolio_screen.dart`, `lib/features/settings/presentation/settings_avatar_customize_page.dart`, `lib/core/security/secure_storage_helper.dart`, `lib/main.dart`, `test/features/avatar/floating_avatar_test.dart`, `test/features/settings/settings_avatar_customize_page_test.dart`, `test/features/settings/settings_avatar_model_picker_test.dart`, `test/features/portfolio/portfolio_avatar_test.dart`, `test/core/widgets/app_startup_test.dart`.

## 4. Forbidden Scope
Protected files; `assets/**`, `tools/**`; PnL math; unrelated settings. No bust- or hip-specific control.

## 5. Executor Contract
1. `avatar_body.dart`: enum `AvatarBodyPart {build('Vóc dáng',85,120), legs('Chân',88,112), arms('Tay',90,112), shoulders('Vai',90,115), head('Đầu',85,115)}`; immutable `AvatarBody` of integer percents, default 100, clamped, with `==`/`hashCode`, `withPart`, and `toJson` that always holds all five keys. Presets: Mặc định (all 100); Thon (build 90, legs 104); Đầy đặn (build 115); Chân dài (legs 110, head 95); Chibi (legs 88, arms 92, shoulders 92, head 115). Codec `decodeAvatarBodies`/`encodeAvatarBodies` per known model id: never throws, ignores wrong types, clamps numbers, drops default bodies. `avatarBodiesProvider`.
2. Storage key `AVATAR_BODIES`, `getAvatarBodiesJson`/`saveAvatarBodiesJson` (native and `WebStorageHelper`, `StateError` on failed save); startup restore in its own try/catch; provider override.
3. Renderer `setBody(AvatarBody)`: store, replay on ready, send `{'type':'setBody','body':body.toJson()}`. `AvatarView` and `FloatingAvatar` take `body`; send on init and only on change. Home passes the selected model's body.
4. Customize page: tabs from an enum list: `Màu sắc`, `Phối đồ` only when the model has items, `Cơ thể` always; switch on the enum, not the index. The body tab shows preset chips (selected on exact match), five sliders with 1% steps, label and value, and `Khôi phục dáng gốc` (confirm; body only). While that tab is open the preview uses full framing; leaving it restores the user's framing. Keep the preview visible while the controls scroll.
5. Sliders and presets update a draft through the existing 100 ms trailing throttle (one shared timer). All controls are disabled while saving. Use `SliderInteraction.slideOnly`. Follow the slider accessibility pattern in `settings_screen.dart` (48 dp, `Semantics`, `semanticFormatterCallback`); presets are 48 dp. No overflow at 320 dp width with 2x text; tabs may scroll.
6. `Lưu`: optimistic providers; write outfits, colours, then body; skip body when unchanged. On any failure restore this model in all three providers, re-save the already written changed stores in reverse order, each in its own try/catch, and show the existing SnackBar. `_dirty` covers body.
7. Tests `RED-169`/`GREEN-169`: codec cases; presets in range; startup restore native and web, with a body read failure leaving the rest intact; send on init and on change only; Donut-Chan shows exactly `Màu sắc` and `Cơ thể` (update the two tests that expect no tabs); one trailing send per 100 ms; reset sends all 100 and keeps colours and outfit; one save writes all three; failure at each store rolls back; body-only change triggers the discard dialog; full framing on the tab; 320 dp at 2x text; home receives the saved body.

## 6. Mandatory Verification (host, coordinator)
RED-169: new tests against the old sources fail. GREEN-169: the listed test files, then the full Flutter suite.
Task Buildability Gate: `flutter analyze --no-pub` and `flutter build web --no-pub`.

## 7. Stop Conditions
A needed file is outside §3, or the wire contract differs from T168: BLOCKED.

## 8. Remediation R01 (coordinator, 2026-12-23)

Attempt `ce6737f2…` was verified on the host: RED fails on the old sources, 91/91 focused tests, analyze clean, web build OK; sliders, presets and saving work in the browser. One regression: the pinned preview was applied to every tab. At 390x800 the colour tab now has about 260 px for its controls, so the hue ring can never be seen whole; before, the entire page scrolled. §5.4 asks for the pinned preview on the body tab only.

The checkout already contains the attempt's work. Keep it. Files in scope for R01: `lib/features/settings/presentation/settings_avatar_customize_page.dart`, `test/features/settings/settings_avatar_customize_page_test.dart`.

1. `Màu sắc` and `Phối đồ`: the whole page scrolls as one, with the original preview height (no 180 px reserve), as before this task.
2. `Cơ thể`: unchanged from the attempt (preview pinned, only the controls scroll).
3. The preview must stay the same mounted widget across tab changes: same position in the tree, no renderer recreation or reparenting. Suggested: one outer scroll view for all tabs; on the body tab the controls sit in a box of exactly the remaining height with their own scroll view. Opening the body tab after scrolling must show the preview.
4. Tests (`RED-169-R01` / `GREEN-169-R01`) at 390x800: on the colour tab, scrolling makes the whole `HueRingPicker` fit inside the viewport and moves the preview; on the body tab, scrolling the controls leaves the preview in place, also when the colour tab was scrolled first; switching through all tabs creates exactly one renderer and disposes none. Keep the 320 dp test.

Flutter cannot run in the sandbox: report `NOT_RUN`/`BLOCKED` as in §2; the coordinator verifies on the host.

## 9. Coordinator Audit (2026-12-23) — PASS

Attempts: `ce6737f2…` REWORK (hue ring no longer fully visible, R01), `2afdf6b9…` PASS. Both reported BLOCKED only because Flutter cannot run in the sandbox. Effective route: UNVERIFIABLE.

- Scope exact. RED-169 fails on the T168 sources (missing `avatar_body.dart`); RED-169-R01 fails 2 tests on attempt 1; GREEN passes.
- Host: `flutter analyze` clean; full suite 821/821 (110 files in two file groups); `flutter build web` OK.
- Browser at 390x800 (Pixiv): presets, slider drag, save, restore after reload; the whole hue ring is reachable again. Home wiring is covered by widget tests only, because the test build had no exchange account.
- Do not use `--total-shards` on this suite: it separates order-dependent tests in the Strategy and Fractal files; the Fractal case also fails that way on the pre-T169 code.
- Not verified: Android and iOS builds, and a real device.

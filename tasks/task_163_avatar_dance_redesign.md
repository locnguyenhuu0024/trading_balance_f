# Task 163 — Avatar dance redesign: grounded step-touch groove

Status: PASS
Agent Role: implementation_executor
Executor Class: E4
Target Model: gpt-6.2-sol
Target Effort: high
Target Route: gpt-6.2-sol / high
Routing Policy: EXECUTOR_ROUTING_POLICY.json v3 (OptCodex v1.5.1)
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Specification: `docs/agents/specs/2026-11-22-pnl-avatar-3d-design.md` (Revision 6.1)
Plan: `docs/agents/plans/2026-11-22-pnl-avatar-3d.md` (Revision 6.1, PLAN-20261128-pnl-avatar-3d-r6b)
Requirements: REQ-244, REQ-245
Acceptance Criteria: AC-243, AC-244
Decisions: CD-27, CD-28

## 1. Dispatch Compliance
The CCB dispatcher passes `--model gpt-6.2-sol` and `model_reasoning_effort=high`. `UNVERIFIABLE` is a valid state.

## 2. Objective
Replace the floaty, swaying dance with a grounded step-touch groove: feet planted, knees bouncing, arms low and bent.

## 3. Preconditions
T162 PASS. The executor cannot run Blender: write the script completely, report Blender steps NOT_RUN. The coordinator runs `/Applications/Blender.app/Contents/MacOS/Blender --background --python tools/avatar/motions/author_clips.py -- --model assets/avatar/pixiv-sample.vrm --out tools/avatar/motions` (VRM extension installed), then rebuilds the bundle with `python3 -I -B tools/avatar/build.py --deps /private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/avatar-deps` and runs node tests with `DEPS_NODE_MODULES=/private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/avatar-deps/node_modules NODE_OPTIONS="--import /private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/deps-hook.mjs" node --test tools/avatar/test/`.

## 4. Allowed Scope (exact files)
Executor: `tools/avatar/motions/author_clips.py`. Coordinator-generated with the attempt: `tools/avatar/motions/dance.vrma`, `assets/avatar/avatar.bundle.js`.

## 5. Forbidden Scope
Protected files; other clips' tables (cheer, clap, wave, stretch, think, shrug, headInHands must export byte-identically); `tools/avatar/src/**`, tests, `lib/**`.

## 6. Executor Contract
1. Replace `dance_step` and the `dance` table. Choreography (6.0 s, beat 0.6 s, 10 beats): beats 1–8 step-touch alternating right/left — the stepping leg abducts ≤ 12° and touches back while the other leg stays straight; both knees bend 12–20° on every downbeat and straighten on the upbeat; torso yaw follows the step ≤ ±15°; hips roll ≤ ±3°; head nods ≤ 6° on the downbeat. Arms: elbows bent 70–100° with forearms in front of the body, swinging alternately (opposite to the stepping leg), upper arms within 45° of `REST`. Beats 9–10: a small finishing pose (e.g. both hands together in front of the chest, slight head tilt) then back to `REST`.
2. Foot-plant pass (dance only): after keying rotations, step through every frame, evaluate the pose with hips Y at rest, measure both feet's world height above their rest height, and key hips location Y = −(min of the two foot rises) so the lower foot touches the floor (normalized-up axis, converted with the existing hips `basis`). Bezier/auto-clamped like the other keys.
3. Guards for the dance (raise `RuntimeError` naming clip, rule and frame), checked at half-frames after the foot-plant pass: lower foot within 0.01 m of rest height; higher foot ≤ 0.06 m above rest; wrists below the shoulder bones' height; hips roll ≤ 3°. Keep the existing wrist-above-head check for all clips.
4. Do not change other clips' tables, `FPS`, export settings or output order (their files must stay byte-identical).
5. Tests: none new (node validation already covers format, duration and size); RED/GREEN are the script guards and the coordinator review.

## 9. Mandatory Verification (coordinator, host)
### RED — RED-163
Before editing, record `grep -n "def dance_step" -A18 tools/avatar/motions/author_clips.py` showing both upper legs and both knees keyed on every beat with no hips drop (OBS-257).
### GREEN — GREEN-163
Blender exit 0 with the new guards passing; two runs byte-identical; the other 7 clips byte-identical to HEAD; `REQUIRE_MOTIONS=1` validation 9/9; bundle rebuilt twice identical; node suite passes; Chromium frame strip (Pixiv, Donut) shows planted feet, low bent arms, no whole-body sway; user approves the strip.
### Task Buildability Gate
Command: the Blender run + `python3 -I -B tools/avatar/build.py --deps "$DEPS"` + node tests above.
Result: PASS (coordinator, host)

## 12. Coordinator Audit

Attempt `d67146bc…` (1 attempt; first dispatch refused by the gate for fan-out status `NOT_REQUIRED`, corrected to `EXCEPTION`/`SINGLE_MATERIAL_WORKSTREAM` before any executor ran). Executor status BLOCKED only because it cannot run Blender. Scope: exact allowlist.
Environment: the user's Blender had the VRM extension disabled again (likely prefs overwritten by the running GUI session); coordinator re-enabled it persistently (`addon_utils.enable(..., persistent=True)` + `save_userpref`), within the user's earlier install approval.
Review: new step-touch `dance` table (10 beats of 0.6 s), one leg abducts per beat, knee bounce, torso yaw ≤ 15°, hips roll ≤ 3°, bent forearms in front alternating with the step, finishing pose with hands together; foot-plant pass keys hips Y per frame from both feet's rise; guards for planted foot, lifted foot, wrists below shoulders and hips roll raise on violation. Other clip tables untouched.
Host evidence: RED-163 recorded pre-change (both legs/knees keyed every beat, no hips drop). Blender exit 0 with guards passing; `dance.vrma` 92,068 B, two runs identical; the other 7 clips byte-identical to HEAD; strict validation + node suite 95/95 (0 skipped); bundle rebuilt twice identical (cb20bd1e…). Chromium frame strip (Pixiv, Donut): feet planted, arms low and bent, no whole-body sway — user approved ("Ổn, chốt"). iOS simulator: double-tap on the home avatar plays the new dance.
Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / high). Buildability: PASS.
Verdict: PASS

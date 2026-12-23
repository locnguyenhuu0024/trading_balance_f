# Task 167 — Avatar motion: even pacing, smoothing and easing

Status: PASS (user device check of AC-249 pending)
Agent Role: implementation_executor
Executor Class: E4
Target Model: gpt-6.2-sol
Target Effort: high
Target Route: gpt-6.2-sol / high
Routing Policy: EXECUTOR_ROUTING_POLICY.json v3 (OptCodex v1.5.1)
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Specification: `docs/agents/specs/2026-11-22-pnl-avatar-3d-design.md` (Revision 7)
Plan: `docs/agents/plans/2026-11-22-pnl-avatar-3d.md` (Revision 7, PLAN-20261223-pnl-avatar-3d-r7)
Requirements: REQ-248, REQ-249, REQ-250
Acceptance Criteria: AC-247, AC-248 (automated), AC-249 (automated + user)
Decisions: CD-31, CD-32

## 1. Objective
Gestures, reactions and idle motion play smoothly, with even frame timing and no one-frame jumps.

## 2. Preconditions
T166 PASS. Clean checkout. `$DEPS` staged by the coordinator; no network.

Host commands (Windows, Git Bash): `DEPS=D:/ClaudeData/tmp/claude/s/883860061581/scratchpad/deps`; tests: `DEPS_NODE_MODULES=$DEPS/node_modules NODE_OPTIONS="--import file:///D:/ClaudeData/tmp/claude/s/883860061581/scratchpad/deps-hook.mjs" node --test tools/avatar/test/*.test.js`; bundle: `python -I -B tools/avatar/build.py --deps $DEPS`.

## 3. Allowed Scope (exact files)
New: `tools/avatar/src/pacing.js`, `tools/avatar/src/smooth.js`, `tools/avatar/test/pacing.test.js`, `tools/avatar/test/smooth.test.js`.
Modify: `tools/avatar/src/main.js`, `tools/avatar/src/blend.js`, `tools/avatar/test/blend.test.js`, `tools/avatar/README.md`, `assets/avatar/avatar.bundle.js`.

## 4. Forbidden Scope
Protected files, Dart, models, `.vrma` files, `author_clips.py`, wire protocol, scheduler rules, network, Git history.

## 5. Executor Contract
1. `pacing.js`: `createPacer()` with `tick(time, targetFps)` → `null` (skip) or `dt` seconds since the last render, and `reset()`. Keep the median of the last 20 callback intervals (assume 60 Hz until 5 samples). Render every `n = max(1, floor(targetInterval / median + 0.1))` callbacks. `dt` is capped at 1/15 s. The first tick renders.
2. `main.js` `frame`: use the pacer, reset it in `syncLoop`. Target 60 while `playingMotion`, `pendingMotion`, `reaction`, `petting`, `pointer` or an unsettled spring is active, else 30. Reduced motion always uses 30.
3. `smooth.js`: pure `smoothRotations(times, values, {rate = 60, sigma = 0.03, lag = 0})` → `{times, values}`. Align quaternion signs, resample, Gaussian filter (±3σ, clamped at the ends), normalize. Blend toward the source pose over the first and last 0.1 s so the first and last keys equal the source endpoints exactly; keep the duration. A scalar variant serves hips Y.
4. `prepareClip`: smooth every rotation track and hips Y once per clip. Lag: head and neck 0.03 s, lower arms 0.02 s, hands 0.04 s, all others 0 (legs, feet, hips, spine, chest, shoulders and upper arms). For `clap` and `headInHands` use lag 0 everywhere so the hands still meet. Bounds guards run on the smoothed clip.
5. `blend.js`: fade in 0.45 s, fade out 0.55 s; add a pure critically damped `spring(state, target, dt, halfLife)` that is stable for `dt ≤ 1/15` and reports settled.
6. `main.js` `poseBody`: drive head pitch, pat tilt, petting-sway amplitude, bounce amplitude and swipe yaw through springs (half-life 0.10 s; yaw 0.06 s while dragging, 0.15 s on return). Reduced motion snaps to targets as today. Add chest breathing at 40% amplitude after the clip blend, scaled by clip weight, with no double-count of the procedural chest.
7. Rebuild the bundle; update the README playback paragraph.

## 6. Mandatory Verification
### RED — RED-167
Before the source edits, record failing tests: (a) ±0.3 ms jittered 60/90/120/144 Hz timestamps must give one interval after warm-up; also run the old gate in the test and assert it gives several; (b) on the real `.vrma` files the largest speed step must drop ≥ 50%; (c) spring step-response limits.
### GREEN — GREEN-167
Full node suite passes, including AC-248 (deviation ≤ 12°, exact endpoints and duration, unit quaternions, dance foot height ≤ 0.015 m by forward kinematics on the Pixiv skeleton). `build.py --deps "$DEPS"` exits 0.
### Task Buildability Gate
`python -I -B tools/avatar/build.py --deps "$DEPS"` and the node suite.

## 7. Stop Conditions
AC-248 cannot hold with the constants in §5 → BLOCKED with measurements; do not retune silently.

## 8. Remediation R01 (coordinator, 2026-12-23)

Attempt `20e6af4c…` stopped correctly under §7: the §5 constants gave 20.758° on the dance left lower arm at 0.100 s. Requirements and acceptance thresholds are unchanged (≤ 12°, ≥ 50%). The coordinator measured the values below on a scratch copy; they replace the matching constants in §5 items 3 and 4:

1. The lag ramps in and out: the effective lag at time `t` is `lag * smoothstep(min(1, (t - start) / 0.3, (end - t) / 0.3))`, applied where the source is resampled.
2. For `dance`, the lower-arm lag is 0. Head, neck and hand lags stay as in §5.
3. The endpoint blend toward the source pose is 0.05 s instead of 0.1 s.

Expected maximum deviation per clip: cheer 4.9°, dance 9.8°, clap 4.6°, wave 10.6°, stretch 7.7°, think 9.0°, shrug 11.4°, headInHands 0.7°. Largest speed step 853.5 → about 190°/s.

The checkout already contains the first attempt's `pacing.js`, `smooth.js`, `blend.js` and their tests. Keep that work, apply R01, then complete the rest of §5 (items 2, 4, 5 integration, 6 and 7) and §6 in full. RED-167 (a), (b) and (c) are already recorded; for R01 record the failing dance deviation test before editing `smooth.js`. All paths in §3 stay in scope. §7 still applies.

## 9. Coordinator Audit

Attempts: `20e6af4c…` REWORK (contract constants, see §8), `f9e70cc6…` accepted. Scope: exact allowlist. Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / high).
RED-167: recorded by the executor for pacing, speed steps and springs; R01 recorded the 20.758° dance failure before the fix. GREEN-167: 114/114, 0 skipped. Bundle rebuild byte-identical (81a582af…). Buildability: PASS.
AC-247: node tests, plus the real bundle driven with ±0.3 ms jittered callbacks: one render interval each at 60, 90 and 120 Hz, idle and dance. Render cost median 1.5 ms, p95 3 ms on the development PC.
AC-248: maximum deviation 11.365° (shrug); largest speed step 853.5 → 190.4°/s; dance foot error 0.0006 m.
AC-249: spring tests pass; all 8 clips start and finish; petting, drag and reduced motion checked in Chromium. Live frame timing was not measurable because the browser pane was throttled. User check on a device: PENDING.
Final integration: Flutter avatar tests 81/81, `flutter build web` PASS with this bundle. iOS and Android were not built.
Verdict: PASS

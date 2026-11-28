# Task 159 — Avatar runtime: motion scheduler, double-tap, protocol, blend (pure modules)

Status: PASS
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
Requirements: REQ-237, REQ-238, REQ-239, REQ-240
Acceptance Criteria: AC-239
Decisions: D-050, D-051, CD-23, CD-24, CD-25

## 1. Dispatch Compliance
The CCB dispatcher passes `--model gpt-6.2-sol` and `model_reasoning_effort=medium`. `UNVERIFIABLE` is a valid state.

## 2. Objective
Pure, unit-tested building blocks for avatar motions; no rendering change yet.

## 3. Preconditions
T157 PASS. Offline deps: `DEPS=/private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/avatar-deps`; run tests with `DEPS_NODE_MODULES=/private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/avatar-deps/node_modules NODE_OPTIONS="--import /private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/deps-hook.mjs" node --test tools/avatar/test/` (ESM resolver hook; NODE_PATH is ignored by ESM). No network.

## 4. Allowed Scope (exact files)
New: `tools/avatar/src/motion.js`, `tools/avatar/src/blend.js`, `tools/avatar/test/motion.test.js`, `tools/avatar/test/blend.test.js`.
Modify: `tools/avatar/src/gesture.js`, `tools/avatar/src/protocol.js`, `tools/avatar/test/gesture.test.js`, `tools/avatar/test/protocol.test.js`, `tools/avatar/README.md`.

## 5. Forbidden Scope
Protected files; `main.js`, `build.py`, `assets/**`, `lib/**`, `test/**` (Flutter).

## 6. Executor Contract
1. `motion.js`: frozen `LEVELS = ['still','moderate','lively']`; frozen `CLIPS` map id → `{duration, kind, expression}`:
   cheer 2.5 s mood {happy:1}; dance 6 s dance {happy:1}; clap 2 s mood {happy:0.6}; wave 2 s idle null; stretch 3 s idle {relaxed:0.6}; think 3 s idle null; shrug 2 s mood {sad:0.4}; headInHands 3.5 s mood {sad:1}.
   Pools: strongHappy → cheer; mildHappy → clap; mildSad → shrug (or think); strongSad → headInHands; idle by mood: happy {clap, wave} (+dance at lively), neutral {wave, stretch, think}, sad {think}.
   `createMotionScheduler({random = Math.random} = {})` → `{update, request, finished}`:
   - `update({t, level, mood, reducedMotion, busy})` returns `{play: id}`, `{stop: true}` or `undefined`; `t` seconds (monotonic, injected).
   - reducedMotion → stop the active clip, play nothing (including requests). level `still` → stop the active autonomous clip; only a `try` request plays. Petting/busy → nothing starts; pending idle/mood timers are pushed back.
   - moderate: idle every U(20,30) s; strong mood change → its clip after U(0.8,1.5) s; mild change p 0.5. lively: idle U(12,20) s; mild change p 1; dance joins the happy idle pool.
   - Cooldowns: ≥ 8 s between clip starts (requests exempt), 45 s before the same id auto-repeats, 90 s between strong-mood clips and at most one per mood change.
   - `request(id, source)` with source `'doubleTap'` (ignored at still) or `'try'`; unknown id → false. Returns whether accepted; delivered on the next `update`.
   - `finished(id)` clears the active clip.
2. `gesture.js`: a body tap whose up is ≤ 350 ms and ≤ 30 px from the previous body tap's up emits `doubleTap` instead of a second `poke`; bypasses `DEBOUNCE_MS`; resets the sequence (triple tap → one `doubleTap` + leading `poke`); head taps unchanged (`pat`).
3. `protocol.js`: `setMotionLevel {level}` (∈ LEVELS) and `playMotion {id}` (own key of CLIPS), one field each.
4. `blend.js`: `weightAt(phase, elapsed)` fade-in 0.3 s / fade-out 0.4 s smoothstep, clamped [0,1]; `blendQuat(out, a, b, w)` (slerp, w = 0 → copy a exactly, w = 1 → b); `clampHips(y, restY, span)` to [restY − 0.35·span, restY + 0.08·span]. Plain-object quaternions {x,y,z,w} or three's Quaternion-like (no three import needed).
5. README: document the new messages, levels, clip ids and events `{type:'motion', state, id}`, interaction `doubleTap`, error code `motion` (implemented in T161).
6. Tests named `RED-159 …` / `GREEN-159 …` with a seeded random.

## 9. Mandatory Verification
### RED — RED-159
Before implementation: scheduler idle at moderate in [20,30] s, never at still, nothing under reducedMotion, try plays at still, doubleTap ignored at still; double-tap emits `doubleTap`; protocol accepts `setMotionLevel`/`playMotion`; blend w = 0 identity. Must fail on the base commit.
### GREEN — GREEN-159
`DEPS_NODE_MODULES=/private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/avatar-deps/node_modules NODE_OPTIONS="--import /private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/deps-hook.mjs" node --test tools/avatar/test/` all pass (existing tests unchanged).
### Task Buildability Gate
Command: `node --check` on every changed/new `tools/avatar/src/*.js` and `python3 tools/avatar/build.py --deps "$DEPS"` producing a byte-identical `assets/avatar/avatar.bundle.js` (new modules are not imported by `main.js` yet).
Result: PASS with coordinator amendment (see §12)

## 12. Coordinator Audit

Attempt `9e106512…` (1 attempt). Executor status BLOCKED only on the byte-identity gate. Scope: exact allowlist, no unexpected paths, bundle untouched.
Contract defect (coordinator): `gesture.js` and `protocol.js` are already bundled, so the required changes cannot keep the bundle byte-identical. Amended gate: build succeeds from the changed sources (coordinator temp copy: exit 0, 789,012 bytes) and the checked-in bundle stays unchanged; T161 rebuilds and commits the bundle (its allowlist has it). Until T161 the committed bundle predates these sources; nothing ships in between.
Review: `motion.js` catalogue/pools per §6.1; scheduler: reduced motion stops and drops requests, still keeps only `try` clips, busy pushes timers back and holds requests, 8 s/45 s/90 s cooldowns, one strong clip per mood change (held until the 90 s window passes), first update does not fire a mood clip. `gesture.js` second nearby body tap → `doubleTap` bypassing debounce, triple tap swallowed, head unchanged. `protocol.js` accepts `setMotionLevel`/`playMotion` with exact field counts. `blend.js` w = 0 exact copy, shortest-arc slerp, hips clamp.
Host evidence: RED-159 on base sources (temp copy + new tests) 6 fail / 8 pass; full suite on base 14 fail; GREEN full suite 86/86; `node --check` all sources.
Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / medium). Buildability: PASS (amended).
Verdict: PASS

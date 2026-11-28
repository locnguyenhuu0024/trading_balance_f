# Task 161 — Avatar runtime: VRMA playback, layering and bounds guard

Status: READY
Agent Role: implementation_executor
Executor Class: E4
Target Model: gpt-6.2-sol
Target Effort: high
Target Route: gpt-6.2-sol / high
Routing Policy: EXECUTOR_ROUTING_POLICY.json v3 (OptCodex v1.5.1)
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Specification: `docs/agents/specs/2026-11-22-pnl-avatar-3d-design.md` (Revision 6)
Plan: `docs/agents/plans/2026-11-22-pnl-avatar-3d.md` (Revision 6, PLAN-20261128-pnl-avatar-3d-r6)
Requirements: REQ-242
Acceptance Criteria: AC-241
Decisions: CD-22, CD-23, CD-24

## 1. Dispatch Compliance
The CCB dispatcher passes `--model gpt-6.2-sol` and `model_reasoning_effort=high`. `UNVERIFIABLE` is a valid state.

## 2. Objective
The runtime plays the inlined clips via the scheduler, blended with today's procedural motion, without cropping; Tĩnh renders as today.

## 3. Preconditions
T159 and T160 PASS. Coordinator re-stages `DEPS=/private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/avatar-deps` with `@pixiv/three-vrm-animation@3.5.5` added (done). Node tests: `DEPS_NODE_MODULES=$DEPS/node_modules NODE_OPTIONS="--import /private/tmp/claude-501/-Users-locnguyen-projects-trading-balance-f/02dda968-4471-429d-89b5-19ee52747604/scratchpad/deps-hook.mjs" node --test tools/avatar/test/`. Clips exist in `tools/avatar/motions/*.vrma` (T160, 20 fps, arms-down rest at start/end). No network.

## 4. Allowed Scope (exact files)
New: `tools/avatar/src/clips.js`.
Modify: `tools/avatar/src/main.js`, `tools/avatar/build.py`, `tools/avatar/README.md`, `assets/avatar/avatar.bundle.js`, `assets/avatar/LICENSES.md` (three-vrm-animation MIT notice).

## 5. Forbidden Scope
Protected files; other `tools/avatar/src/*` (T159 modules are consumed, not changed — a needed change is a REWORK note), clips, `lib/**`, `test/**`.

## 6. Executor Contract
1. `build.py`: pin `THREE_VRM_ANIMATION = "3.5.5"` (install list + docstring), esbuild `--loader:.vrma=binary`; output stays reproducible.
2. `clips.js`: `import` the 8 `.vrma` files from `../motions/` and export `CLIP_BYTES` id → Uint8Array (only `main.js` imports it, so node tests never load binaries).
3. `main.js`:
   - Register `VRMAnimationLoaderPlugin`; on first play per model, parse bytes with the same GLTFLoader (`parse` of the ArrayBuffer), `createVRMAnimationClip(anim, vrm)`, strip expression and lookAt tracks, strip hips position X/Z, cache per model (drop cache on model change). Add a `VRMLookAtQuaternionProxy` only if needed to avoid the library warning.
   - One `AnimationMixer` per VRM. `pose()` computes procedural rotations into a cache; while a clip weight w > 0: `mixer.update(dt)`, then per animated bone `blendQuat(procedural, clip, w)` (T159), hips y via `clampHips`; procedural sway/breath/bounce/arm rest scaled by 1 − w. When w = 0 the mixer is not updated and the code path equals today's (Tĩnh pixel-identical).
   - Keep blink, mood expression (clip `expression` overrides during the clip), lookAt, swipe yaw, pat/poke expressions.
   - Scheduler (T159) driven each frame with `elapsed`, level, mood, reduced motion (host or OS), busy = pointer down || petting || reaction || !loaded. `{play}` → fade in, `{stop}` → fade out; clip end → fade out then `finished`.
   - Messages: `setMotionLevel` (stored before load), `playMotion` → `scheduler.request(id,'try')`; `doubleTap` interaction → `request('dance','doubleTap')` and forwarded as `{type:'interaction', kind:'doubleTap'}`. Emit `{v:1,type:'motion',state,id}` on started/finished/cancelled.
   - Bounds guard: on first prepare per model+framing, sample the clip at 10 Hz on the posed skeleton (restore pose after); if max world Y of hands/head + 0.08 exceeds the camera top (or |x| of hands exceeds the half width at aspect 0.5), scale arm/shoulder track rotations toward rest (factor ≥ 0.3) until it fits and send `{type:'error', code:'motion'}` once. Never change the camera during a clip.
   - Any clip failure → `code:'motion'` error, keep rendering (never `fail()`).
4. README: deps list, clip pipeline, events.

## 9. Mandatory Verification
### RED — RED-161
On the base bundle, the coordinator harness sends `playMotion {id:'dance'}` → protocol error (unknown type).
### GREEN — GREEN-161
Node tests all pass; two builds byte-identical; coordinator Chromium harness: each clip × {pixiv, Donut, pixiv+Donut outfit} × {full, half} × {aspect 0.5, 1.0}: no NaN, top/side not cropped, started/finished events, rest arms within 1e-3 after fade; level still with no request = same frames as before; double-tap dance; reduced motion blocks clips.
### Task Buildability Gate
Command: `python3 tools/avatar/build.py --deps "$DEPS"` twice (same SHA-256) + `node --test`.
Result: pending

## 13. Remediation R01 (coordinator audit attempt 1 → REWORK)

Attempt `45004fca…` committed as the starting point. Executor evidence: two builds identical (SHA-256 8fcdc1f4…), node 95/95, still-level frames pixel-identical to base, double-tap/reduced-motion/non-fatal errors PASS; 48/48 full-body cases PASS; 46 half-body cases cancelled by the guard.
Root cause is a coordinator contract defect: §6.3 fixed the side check at aspect 0.5, but the app boxes are half 160×220 (aspect 0.727) and full 150×300 (0.5); at 0.5 even the half-body rest wrists are outside.
- AUD-161-1 (Must): the side check uses the live camera half-width (`camera.right`) minus a 0.05 m hand margin instead of `halfHeight * 0.5`; the top check keeps `+0.08`. Guard variants are cached per framing and live half-width (rounded to 1e-3); a resize clears the cache entries of the old width only when a clip next starts (no re-guard mid-clip).
- AUD-161-2 (Nit, accepted): dress/hair silhouette beyond the joint margin at the sides is acceptable.
Nothing else.
Allowed write files (exact): `tools/avatar/src/main.js`, `assets/avatar/avatar.bundle.js`.
RED-161-R01: record `grep -n "halfHeight \* 0.5" tools/avatar/src/main.js` (matches) before editing.
GREEN-161-R01: two identical builds, node tests; coordinator Chromium matrix with half at 160×220 and full at 150×300 (plus a wide 1:1 case) — all clips play with no top crop and hands inside.

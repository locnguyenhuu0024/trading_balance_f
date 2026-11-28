# Task 161 — Avatar runtime: VRMA playback, layering and bounds guard

Status: PASS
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
Result: PASS (coordinator, host)

## 12. Coordinator Audit

Attempts `45004fca…` (REWORK, AUD-161-1/2, coordinator contract defect: fixed 0.5 aspect), R01 `4f19812d…` (REWORK, CD-26: attenuation erased wide gestures) and R02 `d6a00141…`. Scope: exact allowlists every time.
Review: `build.py` pins three-vrm-animation 3.5.5 and the `.vrma` binary loader; `clips.js` inlines the 8 clips; `main.js` parses clips lazily per model with lookAt proxy, strips expression/lookAt tracks and hips X/Z, blends clip and procedural pose per bone with T159 `blendQuat`/`clampHips`, mixer untouched at w = 0, scheduler driven per frame (busy = pointer/petting/reaction/not loaded), `setMotionLevel`/`playMotion`/`doubleTap` wired, `motion` events and non-fatal `motion` errors. R02: per clip × framing × live width the needed half-height is sampled; the camera eases out with the clip weight up to 1.35× (sides only in full framing), attenuation only beyond that, bounds never cancel; base projection restored on finish/cancel; deferred framing change applied after the clip.
Host evidence after R02: two builds identical (SHA-256 fb2fe70b…; bundle 1.50 MB), node 95/95. Executor headless Chromium 48/48 (8 clips × pixiv/Donut/pixiv+outfit × full 150×300 / half 160×220), still frames pixel-identical to base (R00). Coordinator Playwright Chromium: wave and dance play on all five frames (zoom-out visible in full), started → finished events, reduced motion blocks `playMotion`.
Nit: in full framing at 150 dp the fingertips can touch the side edge during dance (margin is measured from the wrist joint).
Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / high). Buildability: PASS.
Verdict: PASS

## 13. Remediation R01 (coordinator audit attempt 1 → REWORK)

Attempt `45004fca…` committed as the starting point. Executor evidence: two builds identical (SHA-256 8fcdc1f4…), node 95/95, still-level frames pixel-identical to base, double-tap/reduced-motion/non-fatal errors PASS; 48/48 full-body cases PASS; 46 half-body cases cancelled by the guard.
Root cause is a coordinator contract defect: §6.3 fixed the side check at aspect 0.5, but the app boxes are half 160×220 (aspect 0.727) and full 150×300 (0.5); at 0.5 even the half-body rest wrists are outside.
- AUD-161-1 (Must): the side check uses the live camera half-width (`camera.right`) minus a 0.05 m hand margin instead of `halfHeight * 0.5`; the top check keeps `+0.08`. Guard variants are cached per framing and live half-width (rounded to 1e-3); a resize clears the cache entries of the old width only when a clip next starts (no re-guard mid-clip).
- AUD-161-2 (Nit, accepted): dress/hair silhouette beyond the joint margin at the sides is acceptable.
Nothing else.
Allowed write files (exact): `tools/avatar/src/main.js`, `assets/avatar/avatar.bundle.js`.
RED-161-R01: record `grep -n "halfHeight \* 0.5" tools/avatar/src/main.js` (matches) before editing.
GREEN-161-R01: two identical builds, node tests; coordinator Chromium matrix with half at 160×220 and full at 150×300 (plus a wide 1:1 case) — all clips play with no top crop and hands inside.

## 14. Remediation R02 (coordinator audit attempt 2 → REWORK; design change CD-26)

Attempt `4f19812d…` committed as the starting point (implements R01 exactly; builds identical f9597b0b…, node 95/95). Executor measurement: in the app boxes the arm-wide clips (wave, dance) only fit at attenuation 0.20 (full) / 0.05 (half), i.e. the gesture disappears. Attenuation is the wrong tool.
CD-26 (coordinator): during a clip the camera eases out instead of shrinking the gesture.
- AUD-161-3 (Must): per prepared clip × framing × live width (same cache key as R01), sample the clip (as `clipFits` does) and compute the needed half-height h: top `h ≥ maxY(head, hands) + 0.08 − camera centre Y`; sides (full framing only) `h ≥ (max|x hands| + 0.05) · height / width`. Half framing has no side check (hands may leave the sides like a bust shot). `zoom = clamp(h / baseHalfHeight, 1, 1.35)`.
- Each frame while a clip plays, set the effective half-height to `baseHalfHeight · (1 + (zoom − 1) · weight)` (top/bottom and left/right via the existing aspect logic, projection updated); restore exactly the base framing when the clip finishes or is cancelled. A framing change during a clip still applies after it (existing deferral).
- Only if `h / baseHalfHeight > 1.35`: keep zoom 1.35 and attenuate arm tracks with the existing loop (floor 0.3); if still not fitting, play the floor variant anyway and send one `motion` error. Bounds never cancel a clip.
- `clipFits` / attenuation helpers may be reused; keep still-level frames identical (no camera change when no clip plays).
Allowed write files (exact): `tools/avatar/src/main.js`, `assets/avatar/avatar.bundle.js`.
RED-161-R02: record `grep -n "does not fit" tools/avatar/src/main.js` (matches the cancel path) before editing.
GREEN-161-R02: two identical builds; node tests; coordinator Chromium at 150×300 full and 160×220 half, all 8 clips on pixiv, Donut and pixiv+Donut outfit: every clip plays (no bounds cancellation), no head/hand crop at the top, hands inside the sides in full framing, camera back to the base frame after each clip.

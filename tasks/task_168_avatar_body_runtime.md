# Task 168 — Avatar page: body proportions

Status: PASS (coordinator audit, 2026-12-23)
Agent Role: implementation_executor
Executor Class: E4
Target Model: gpt-6.2-sol
Target Effort: high
Target Route: gpt-6.2-sol / high
Routing Policy: EXECUTOR_ROUTING_POLICY.json v3 (OptCodex v1.5.1)
Route Binding: EXPLICIT
Parent Route Inheritance: FORBIDDEN
Specification: `docs/agents/specs/2026-11-22-pnl-avatar-3d-design.md` (Revision 8)
Plan: `docs/agents/plans/2026-11-22-pnl-avatar-3d.md` (Revision 8, PLAN-20261223-pnl-avatar-3d-r8)
Requirements: REQ-251, REQ-252
Acceptance Criteria: AC-250, AC-251 (automated), AC-252 (coordinator)
Decisions: CD-33, CD-34

## 1. Objective
`setBody` reshapes the avatar live, with clothes, hair, physics, clips, framing and hit tests following.

## 2. Preconditions
T167 PASS. Clean checkout. No network.
Host commands (Git Bash): `DEPS=D:/ClaudeData/tmp/claude/s/883860061581/scratchpad/deps`; tests: `DEPS_NODE_MODULES=$DEPS/node_modules NODE_OPTIONS="--import file:///D:/ClaudeData/tmp/claude/s/883860061581/scratchpad/deps-hook.mjs" node --test tools/avatar/test/*.test.js` (add `--experimental-test-isolation=none` if worker spawn is denied); bundle: `python -I -B tools/avatar/build.py --deps $DEPS`.

## 3. Allowed Scope (exact files)
New: `tools/avatar/src/body.js`, `tools/avatar/test/body.test.js`.
Modify: `tools/avatar/src/main.js`, `tools/avatar/src/protocol.js`, `tools/avatar/src/framing.js`, `tools/avatar/src/hit.js`, `tools/avatar/test/protocol.test.js`, `tools/avatar/test/framing.test.js`, `tools/avatar/test/rebind.test.js`, `tools/avatar/README.md`, `assets/avatar/avatar.bundle.js`.

## 4. Forbidden Scope
Protected files, Dart, models, `.vrma` files, network, Git history. No bust- or hip-specific parameter.

## 5. Executor Contract
1. Protocol: `setBody` with `body` holding exactly the own enumerable keys `build, legs, arms, shoulders, head`, integers in 85-120, 88-112, 90-112, 90-115, 85-115. Export the ranges from `body.js`.
2. Scale per bone in world axes at bind pose, `g=build, l=legs, a=arms, w=shoulders, h=head` as factors, `t=1+(g-1)*0.8`, `e=1+(g-1)*0.3`:
   hips/spine/chest/upperChest `[g,1,g]`; neck `[t,1,t]`; head, eyes, jaw `[h,h,h]`; shoulder `[w*g,1,g]`; upper/lower arm `[a,t,t]`; hand and fingers `[e,e,e]`; upper/lower leg `[t,l,t]`; foot and toes `[e,e,e]`. Other bones take the class of the nearest humanoid ancestor, except: (a) the destination of an aim node constraint, and its descendants, takes the class of the human parent of the constraint's source bone; (b) skirt bones (name contains `Skirt`, including `donor:` copies) take `[g,l,g]`.
3. With pristine rest `J` (rotation `R`) and scale `S`: `inverse' = R^-1 * S * R * inverse` and `child' = parent' + S_parent * (child - parent)`, then lift everything so the soles stay on the floor: `lift = ankleRest.y * e - ankleNew.y`. Rest rotations are unchanged. No node scale.
4. Capture pristine data (rest matrices, inverses, local positions, collider shapes, hit radii, look-at offset, bounds, crown height = highest mesh point above the head joint) once in `loadModel` after `combineSkeletons`, before posing. Always recompute from pristine values, so A then B equals B and all-100 restores the originals exactly.
5. Update the normalized rig node positions and the public `humanoid.normalizedRestPose` so clips, hit tests and bounds use the new shape.
6. Donor: `transferDonor` and the body mask use pristine target rests, never scaled inverses. Register donor clone bones and skeletons as pristine, then apply the current body synchronously. Body before or after outfit gives identical inverses and local positions.
7. Springs: scale collider `offset` and `tail` by the conjugated bone scale; collider radius and joint `hitRadius` by the class girth (head `h`, torso `g`, limbs `t`). Preserve each joint's pose, tail direction and velocity across a change, so a slider step does not make hair jump. Tail access uses private fields: feature-detect and fall back to `setInitState`. Refresh world matrices before `setInitState`.
8. Runtime: `setBody` stores the value and a dirty flag; apply at the start of the next `pose()` (coalesces slider steps), or during `loadModel` when it arrived earlier. Never cancel or re-parse a clip: rebase hips values and `restY` from stored base values for cached, pending and playing clips, including guarded clones; add a body revision to the guard staleness check; the pacer treats a pending change as active.
9. Framing: `frame()` keeps today's result at 100. Full: original bounds as reference, expand the top only as needed so the crown plus margin fits. Half: move the centre by the hips delta, keep the half-height, expand only for the crown. If a clip is playing, reframe when it finishes. Scale the head margin in `requiredHalfHeight` by `h`.
10. Hit test radii: head by `h`, body by `g`. Scale `lookAt.offsetFromHeadBone` by `h`.
11. Rebuild the bundle; document `setBody` in the README.

## 6. Mandatory Verification
### RED — RED-168
Before source edits, record failing tests for the protocol message and `body.js`.
### GREEN — GREEN-168
Full node suite. Tests cover: protocol bounds, floats, missing and extra keys; classes including helper and skirt bones; identity at 100; A→B = B; donor order independence; at rest `bone.matrixWorld * inverse' * v` equals the scaled position; collider scaling; hips rebasing seen by a live interpolant; framing unchanged at 100 and crown inside at extremes. Both real `.vrm` files (parse GLB JSON and BIN, no textures) at every extreme: finite, soles within 1 mm, left/right symmetric, `J_Aim_*_UpperLeg` scaled like `J_Bip_*_UpperLeg`.
### Task Buildability Gate
The bundle command and the node suite.

## 7. Stop Conditions
Any §5 invariant or AC-250/251 cannot hold: BLOCKED with measurements. Do not change ranges or formulas silently.

## 8. Remediation R01 (coordinator, 2026-12-23)

Attempt `3e1e5972…` stopped correctly under §7: with the §5.3 lift, Pixiv soles sat 1.536 mm below the floor at build 85 + legs 112, because sole vertices are partly weighted to the lower leg. The 1 mm tolerance is unchanged. Replacement for the lift formula in §5.3:

`lift = pristineSoleY - shapedSoleY`, where each value is the lowest skinned bind-pose vertex height of the base model (not borrowed items, so the outfit order cannot matter), before and after scaling. At load, precompute the candidate vertices once: base-model vertices weighted to a foot or toe bone and within 0.05 m of the lowest one, with their bones and weights. At each change evaluate only those candidates. The result must be exactly 0 at 100.

The checkout already contains the RED tests from the first attempt; keep them, then complete all of §5 and §6. RED-168 is already recorded. All paths in §3 stay in scope. For any other measured conflict between a §5 formula and a tolerance, §7 still applies; collect all such conflicts in one report instead of stopping at the first.

## 9. Remediation R02 (coordinator, 2026-12-23)

Attempt `6ed6cbde…` met AC-250 and AC-251 (125/125 node tests, identical bundle rebuild), but AC-252 failed in one case: with `legs` 112 the raised hand in `wave` is cropped at the top edge for 10 to 27 frames, in full and half framing. Cause: `requiredHalfHeight` samples only the wrist plus 0.08 m, a gap in §5.9, not an executor error.

The checkout already contains the attempt's work. Keep it. Only files in scope for R02: `tools/avatar/src/main.js` and `assets/avatar/avatar.bundle.js`.

1. In `requiredHalfHeight`, when `shapedFraming` is set, also sample the normalized `leftMiddleDistal` and `rightMiddleDistal` nodes (skip missing ones). Each sample requires `node world y + 0.05 - camera.position.y`, vertical only. Keep the existing head and wrist rules, including the horizontal rule.
2. With no shape set, sampling and results stay exactly as today.
3. Rebuild the bundle.

RED evidence for R02 is the coordinator's browser measurement above; no node test can load `main.js` in a browser context, so none is required. GREEN: full node suite and bundle command. The coordinator repeats AC-252 in Chromium.

## 10. Coordinator Audit (2026-12-23) — PASS

Attempts: `3e1e5972…` BLOCKED (lift formula, R01), `6ed6cbde…` REWORK (raised hand cropped, R02), `ac2b161c…` PASS. Effective route: UNVERIFIABLE.

- Scope exact on every attempt. 125/125 node tests; bundle rebuild identical (sha256 `0526af6a…`, 1517546 bytes).
- AC-250/251: 32 extremes per model, floor drift 0.000 mm, A→B equals B, donor order independent.
- AC-252, Chromium: five presets and extremes on both models, dress on and off (Pixiv). Clips driven at 60 Hz with no top crop at maximum shape: all 8 on Donut-Chan and `wave`/`cheer` on Pixiv with this build; the other 6 on Pixiv with the coordinator's equivalent prototype. Changing the shape mid-clip leaves clip length within one frame of the control (Pixiv).
- Known, by contract: a shape change during a clip reframes only when the clip ends, so the top may be cropped briefly in that case.
- Pre-existing: half framing crops arms at the sides in 600x700 at default shape too; Pixiv sleeves flare for the first seconds after load (also in the T167 build).

# Task 166 — Avatar outfit: correct rebind and body mask

Status: PASS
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
Requirements: REQ-246, REQ-247
Acceptance Criteria: AC-245 (automated), AC-246 (coordinator visual)
Decisions: CD-29, CD-30

## 1. Objective
Pixiv Sample wearing Donut-Chan items keeps a full chest and correct collar, with no body skin or black gap showing through.

## 2. Preconditions
Clean checkout. `$DEPS` is a coordinator-staged directory with the pinned `node_modules`; no network.

Host commands (Windows, Git Bash): `DEPS=D:/ClaudeData/tmp/claude/s/883860061581/scratchpad/deps`; tests: `DEPS_NODE_MODULES=$DEPS/node_modules NODE_OPTIONS="--import file:///D:/ClaudeData/tmp/claude/s/883860061581/scratchpad/deps-hook.mjs" node --test tools/avatar/test/*.test.js`; bundle: `python -I -B tools/avatar/build.py --deps $DEPS`.

## 3. Allowed Scope (exact files)
New: `tools/avatar/src/bodymask.js`, `tools/avatar/test/bodymask.test.js`.
Modify: `tools/avatar/src/rebind.js`, `tools/avatar/src/items.js`, `tools/avatar/src/main.js`, `tools/avatar/test/rebind.test.js`, `tools/avatar/test/items.test.js`, `tools/avatar/README.md`, `assets/avatar/avatar.bundle.js`.

## 4. Forbidden Scope
Protected files, Dart, models, `.vrma` files, wire protocol, network, Git history.

## 5. Executor Contract
Notation: `F` flip; `D` donor bone rest world; `T` target bone rest = inverse of its bind inverse; `Trans` translation matrix.
1. `rebind.js`, pure functions:
   - donor rest in target space `E = F·D·F`.
   - shift `S = Trans(pos(T) − pos(E))` for a mapped `J_Bip*` bone; a donor-only bone uses the shift of its nearest mapped ancestor, or identity without one.
   - clone rest `C = S·E`; its local matrix is `parentRest⁻¹·C`.
   - rebound inverse `rest⁻¹·S·F`, where `rest` is `T` for mapped bones and `C` for clones.
   Remove `flipLocal` and `rebindInverse` with their tests once unused.
2. `main.js` `transferDonor`: collect `T` from every target `SkinnedMesh` skeleton (`boneInverses`), never from live target matrices. Keep the shared bone map, `donor:` names, identity bind matrix and hidden groups. Set `copy.matrixAutoUpdate = true` on each clone. A mapped bone needed by a borrowed mesh but without a bind inverse throws (handled by `failOutfit`).
3. `items.js`: `donut-chan:outfit` gains `coversBody: true`; `resolveOutfit` also returns `coversBody` (false for an unknown target).
4. `bodymask.js`: pure `maskIndex(positions, index, {minY, maxY, maxAbsX})` drops triangles whose three vertices all satisfy `minY < y < maxY` and `|x| < maxAbsX`; it keeps order and does not mutate input. Bounds from bind positions: `minY = spine.y + 0.1·(chest.y − spine.y)`, `maxY = neck.y`, `maxAbsX = upperArm.x + 0.55·(lowerArm.x − upperArm.x)`.
5. `main.js` `applyOutfit`: for target meshes named `/^Body_00_SKIN/`, swap between the original index and a mask computed once; keep every geometry group's `count` consistent so the outline pass is masked too. `failOutfit` restores the original index. Dispose nothing still in use.
6. Rebuild the bundle; add one README sentence on the body mask.

## 6. Mandatory Verification
### RED — RED-166
Before the source edits, add tests and record failure: (a) a target bone with a 16° rest rotation: the rebound bone must map a bind vertex to `S·F·v` (1e-6); (b) a donor-only child under a rotated parent satisfies the same; (c) a clone of a source with `matrixAutoUpdate = false` updates its world matrix; (d) `maskIndex` cases: inside, straddling, outside.
### GREEN — GREEN-166
The full node suite passes; equal-orientation cases match the previous formula. `build.py --deps "$DEPS"` exits 0.
### Task Buildability Gate
`python -I -B tools/avatar/build.py --deps "$DEPS"` and the node suite.

## 7. Stop Conditions
A needed change outside §3, or a missing three/three-vrm API → BLOCKED with evidence. Do not tune mask bounds beyond §5.

## 8. Coordinator Audit

Attempt `2f6bc583…` (1 attempt), run in a temporary clone of `a555c31`; the accepted files were copied to this checkout. Scope: exact allowlist.
Review: rests come from bind inverses; the shift is inherited down donor-only chains; clones re-enable `matrixAutoUpdate`; a missing bind inverse throws into `failOutfit`; the mask swaps index buffers, updates both MToon groups and is restored on failure or removal.
RED-166: the new tests against the old sources fail in 5 cases (rotated rest, donor-only child, static clone, mask, coverage flag). GREEN-166: 98/98, 0 skipped. Bundle rebuild byte-identical (e9e841eb…).
AC-246 (local Chromium): front, 57°, 90° and back, half and full framing, plus `cheer`, `stretch` and `dance`: full chest, no skin poke-through, no black gap; dress recolour works; removing the outfit restores the original clothes.
Dispatch route: UNVERIFIABLE (explicit gpt-6.2-sol / high). Buildability: PASS.
Verdict: PASS

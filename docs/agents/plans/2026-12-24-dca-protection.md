# Implementation Plan: DCA simulator, handling a position near liquidation

Status: EXECUTING (approved by the user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-24
Tier: M
Plan ID: PLAN-20261224-dca-protection-r1
Specification: `docs/agents/specs/2026-12-24-dca-protection-design.md` (Revision 1)
Fan-out Required: NO (`SINGLE_MATERIAL_WORKSTREAM`: one Flutter client feature; no backend or wire change)
Writer: Claude (D-5), no Codex dispatch. The audit is by the same session, so it is not independent.

| Task | Content | REQ | AC | Depends |
|---|---|---|---|---|
| T182 | The five ways in the calculator, today's amounts, stored settings | 1–5, 8, 10 | 1–4 | — |
| T183 | Choice, comparison table, today's card, actions in the details | 6–11 | 5 | T182 |

## Files

`lib/features/dca_simulator/**`, `test/features/dca_simulator/**`. Any other file: stop and ask.

## Verification

Per task: RED, GREEN, `flutter analyze --no-pub`, `flutter build web --no-pub`. At the end: whole suite in parallel groups, a browser check with made-up positions at phone and desktop width, light and dark. Not covered here: real accounts, a phone, iOS.

## Rollback

Revert the task commits. An older version falls back to its defaults if it cannot read the stored terms.

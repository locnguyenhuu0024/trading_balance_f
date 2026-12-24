# Design Specification: Arrange and hide the app's screens

Status: APPROVED (user, chat, 2026-12-24: "Duyệt, làm luôn")
Revision: 1
Date: 2026-12-24
Tier: M
Source: user, chat, 2026-12-24: adjust the Settings page so that the order and visibility of the feature screens can be changed.
Supersedes: D-007 of `2026-11-07-multi-platform-view-only-decisions.md` and REQ-003 of its design, only for order and visibility. The floating bar does not come back.

## 1. Goal

One page in Settings where the user orders the screens, hides them, and moves them between the bottom bar and `Thêm`.

## 2. Observed facts

- OBS-1: the bar is fixed: `Tài sản`, `Lệnh`, `Thị trường`, `Thêm`, plus `Chiến thuật` when the backend gate is on (now off). `Thêm` lists five fixed cards.
- OBS-2: Settings is reached only through `Thêm`. `Sàn & tài khoản` is also reached through the exchange picker, so hiding it does not lock the user out.
- OBS-3: `Tài sản`, `Lệnh` and `Thị trường` have no back button, because they were never opened as a page. `Sàn & tài khoản` does not reserve room for the bar, because it was never a tab.
- OBS-4: after start and after a change of exchange the shell selects `Tài sản`.

## 3. User decisions (chat, 2026-12-24)

- D-1: one combined arrangement with two groups, `Thanh dưới` and `Trong mục Thêm`; screens move between them.
- D-2: the app opens the first tab of the bar, also after a change of exchange.

## 4. Requirements

- REQ-1: nine screens can be arranged: `Tài sản`, `Lệnh`, `Thị trường`, `BMAG`, `Hỗ trợ / kháng cự`, `Mô phỏng DCA`, `Sàn & tài khoản`, `Cài đặt`, and `Chiến thuật` only while the backend gate is on.
- REQ-2: `Thêm` is always last in the bar and cannot be moved or hidden by hand. It disappears only when nothing visible is left in it.
- REQ-3: `Cài đặt` can be moved but never hidden, so the page can always be reached again.
- REQ-4: at most four visible screens in the bar next to `Thêm`. A move or a switch that would exceed this is refused with a message; nothing changes.
- REQ-5: a hidden screen keeps its place and returns to it. Hiding removes only the entry in the bar or in `Thêm`; no data is deleted.
- REQ-6: `Cài đặt` has a row `Sắp xếp màn hình` that opens the page: drag handle, switch per screen, two group headings, `Về mặc định`.
- REQ-7: a change applies and is stored at once. If storing fails, the last stored arrangement returns with a message.
- REQ-8: the arrangement survives a restart on phone and web. It is one setting for the whole app, not one per exchange.
- REQ-9: a screen works the same as a tab and as a page: a back button only as a page, room for the bar only as a tab.
- REQ-10: long names get a short label in the bar (`HT / KC`, `DCA`, `Tài khoản`); tooltip and screen reader give the full name.

## 5. Edge cases

- EDGE-1: nothing stored, or unreadable data: today's arrangement.
- EDGE-2: unknown or repeated names in stored data are dropped. A screen missing from it (a later version adds one) is appended, visible, to its default group.
- EDGE-3: more than four visible screens for the bar (the gate is switched on later): the surplus is shown at the top of `Thêm`.
- EDGE-4: the open tab leaves the bar: the first tab is shown. The arrangement page itself stays open.
- EDGE-5: the old key `NAVIGATION_PREFERENCES` is still ignored and never written.

## 6. Acceptance

- AC-1: with nothing stored, bar and `Thêm` are exactly as today, gate on and off. (REQ-1, 2, EDGE-1)
- AC-2: BMAG moved to the first place of the bar opens first after a restart and after a change of exchange. (REQ-8, D-2)
- AC-3: `Thị trường` moved to `Thêm` opens from there with a back button; `Sàn & tài khoản` as a tab is not covered by the bar. (REQ-9)
- AC-4: `Cài đặt` has no working switch; stored data that hides it is corrected. (REQ-3)
- AC-5: a fifth visible screen is refused by drag and by switch. (REQ-4)
- AC-6: hide, reorder others, show again: the place is kept. (REQ-5)
- AC-7: a failed write restores the former arrangement and shows a message. (REQ-7)
- AC-8: no overflow at 320 px with 2x text; order can be changed through screen-reader actions, not only by dragging. (REQ-6, 10)

## 7. Risks

- RISK-1: `Tài sản` can now be opened as a page, together with its 3D figure. It is checked in the browser; a real phone is not covered here.

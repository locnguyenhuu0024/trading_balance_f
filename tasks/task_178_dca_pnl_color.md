# Task 178 — DCA simulator: color every profit and loss

Status: PASS (coordinator, 2026-12-24)
Tier: S. Request: user, chat, 2026-12-24: "mà tiền lãi/lỗ nên dùng màu để phân biệt nhé" (direct instruction)
Agent Role: coordinator, no Codex dispatch, as for T175 to T177

## Contract
Every profit, loss and ROI on the DCA screen uses `resolvePnlColor`; the sign stays, so color is never the only mark. Other amounts stay monochrome.

## Scope
`lib/features/dca_simulator/presentation/widgets/dca_results.dart`, `test/features/dca_simulator/dca_simulator_screen_test.dart`.

## Result
RED: the new test failed on the gray ROI of the comparison.
GREEN: 50 tests of the simulator and the tools screen pass; analyzer clean; `flutter build web --no-pub` exit 0.
Audit by the same session that wrote the code.

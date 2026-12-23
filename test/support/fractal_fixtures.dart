import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/exchange/market_source.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_controller.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_provider.dart';

/// Tuesday 15 October 2024, 12:30 UTC.
DateTime fractalTestNow() => DateTime.utc(2024, 10, 15, 12, 30);

/// [fractalTestNow] moving with the widget tester's fake time.
DateTime Function() fractalTestClock(WidgetTester tester) {
  final start = tester.binding.clock.now();
  return () =>
      fractalTestNow().add(tester.binding.clock.now().difference(start));
}

List<Override> fractalOverrides(
  MarketSource source, {
  DateTime Function()? clock,
}) => [
  fractalMarketSourceProvider.overrideWith((ref, connectionId) => source),
  if (clock != null) fractalClockProvider.overrideWithValue(clock),
];

/// Waits until the frame has values or an error.
Future<FractalFrameView> loadedFrame(
  ProviderContainer container,
  String timeframe,
) async {
  final provider = fractalControllerProvider(
    container.read(fractalQueryProvider),
  );
  final subscription = container.listen(provider, (_, _) {});
  try {
    for (var i = 0; i < 400; i++) {
      final frame = container
          .read(provider)
          .frames
          .firstWhere((frame) => frame.timeframe == timeframe);
      if (frame.data != null || frame.error != null) return frame;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  } finally {
    subscription.close();
  }
  throw StateError('$timeframe did not load');
}

// File Name: fractal_provider.dart
// File Path: lib/features/fractal_tracker/presentation/providers/fractal_provider.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/exchange/exchange_models.dart';
import '../../../../core/exchange/exchange_registry.dart';
import '../../../../core/exchange/exchange_scope.dart';
import '../../../../core/timezone/app_time_zone.dart';
import '../../data/fractal_candles.dart';
import '../../data/fractal_model.dart';

export '../../data/fractal_candles.dart'
    show FractalPeriodBounds, fractalBarForTimeframe, fractalPeriodBounds;

final selectedMonthProvider = StateProvider<DateTime>((ref) {
  final timeZoneId = ref.watch(appTimeZoneProvider);
  final now = AppTimeZone.now(timeZoneId);
  return DateTime(now.year, now.month);
});

final selectedYearProvider = StateProvider<int>((ref) {
  final timeZoneId = ref.watch(appTimeZoneProvider);
  return AppTimeZone.now(timeZoneId).year;
});

final selectedCoinProvider = StateProvider<String>((ref) {
  ref.watch(selectedConnectionIdProvider);
  return 'BTC';
});

final fractalDataProvider = FutureProvider.autoDispose
    .family<List<FractalData>, ExchangeScope>((ref, scope) async {
      final source = ref
          .watch(exchangeRegistryProvider)
          .firstWhere(
            (entry) => entry.profile.connectionId == scope.connectionId,
          )
          .adapter
          .market(ref);
      final coin = ref.watch(selectedCoinProvider);
      final timeZoneId = ref.watch(appTimeZoneProvider);
      final targets = <String, DateTime?>{
        'D1': null,
        'W1': null,
        'M1': ref.watch(selectedMonthProvider),
        'Y1': DateTime(ref.watch(selectedYearProvider)),
      };

      return Future.wait([
        for (final MapEntry(key: timeframe, value: target) in targets.entries)
          () async {
            final bounds = fractalPeriodBounds(
              timeframe: timeframe,
              timeZoneId: timeZoneId,
              targetDate: target,
            );
            return buildFractalData(
              timeframe: timeframe,
              bounds: bounds,
              timeZoneId: timeZoneId,
              candles: await loadFractalCandles(
                source,
                coin: coin,
                timeframe: timeframe,
                startMs: bounds.startMs,
                endMs: bounds.endMs,
                nowMs: DateTime.now().millisecondsSinceEpoch,
              ),
            );
          }(),
      ]);
    });

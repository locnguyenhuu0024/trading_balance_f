// File Name: fractal_provider.dart
// File Path: lib/features/fractal_tracker/presentation/providers/fractal_provider.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/exchange/exchange_registry.dart';
import '../../../../core/exchange/exchange_scope.dart';
import '../../../../core/exchange/market_source.dart';
import '../../../../core/timezone/app_time_zone.dart';
import 'fractal_controller.dart';

export '../../data/fractal_candles.dart'
    show FractalPeriodBounds, fractalBarForTimeframe, fractalPeriodBounds;

final fractalClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

DateTime _localNow(Ref ref) => AppTimeZone.now(
  ref.watch(appTimeZoneProvider),
  instant: ref.watch(fractalClockProvider)().toUtc(),
);

final selectedMonthProvider = StateProvider<DateTime>((ref) {
  final now = _localNow(ref);
  return DateTime(now.year, now.month);
});

final selectedYearProvider = StateProvider<int>((ref) {
  return _localNow(ref).year;
});

final selectedCoinProvider = StateProvider<String>((ref) {
  ref.watch(selectedConnectionIdProvider);
  return 'BTC';
});

final fractalMarketSourceProvider = Provider.autoDispose
    .family<MarketSource, String>(
      (ref, connectionId) => ref
          .watch(exchangeRegistryProvider)
          .firstWhere((entry) => entry.profile.connectionId == connectionId)
          .adapter
          .market(ref),
    );

/// Everything that makes shown values belong to another page. The month and
/// year are separate: each period has its own frame in the controller.
typedef FractalQuery = ({String connectionId, String coin, String timeZoneId});

final fractalQueryProvider = Provider.autoDispose<FractalQuery>(
  (ref) => (
    connectionId: ref.watch(exchangeScopeProvider).connectionId,
    coin: ref.watch(selectedCoinProvider),
    timeZoneId: ref.watch(appTimeZoneProvider),
  ),
);

final fractalControllerProvider = StateNotifierProvider.autoDispose
    .family<FractalController, FractalPageState, FractalQuery>((ref, query) {
      final controller = FractalController(
        source: ref.watch(fractalMarketSourceProvider(query.connectionId)),
        coin: query.coin,
        timeZoneId: query.timeZoneId,
        clock: ref.watch(fractalClockProvider),
        month: ref.read(selectedMonthProvider),
        year: ref.read(selectedYearProvider),
      );
      ref.listen(selectedMonthProvider, (_, month) {
        controller.selectMonth(month);
      });
      ref.listen(
        selectedYearProvider,
        (_, year) => controller.selectYear(year),
      );
      return controller;
    });

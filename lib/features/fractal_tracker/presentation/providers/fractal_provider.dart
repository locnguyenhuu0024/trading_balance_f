// File Name: fractal_provider.dart
// File Path: lib/features/fractal_tracker/presentation/providers/fractal_provider.dart

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/exchange/exchange_registry.dart';
import '../../../../core/exchange/exchange_scope.dart';
import '../../../../core/exchange/market_source.dart';
import '../../../../core/security/secure_storage_helper.dart';
import 'fractal_controller.dart';

export '../../data/fractal_candles.dart'
    show FractalPeriodBounds, fractalBarForTimeframe, fractalPeriodBounds;

final fractalClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// BMAG follows the exchanges' UTC candles, which open at 00:00 UTC, and
/// ignores the time zone in the settings.
const fractalTimeZoneId = 'Etc/UTC';

final selectedMonthProvider = StateProvider<DateTime>((ref) {
  final now = ref.watch(fractalClockProvider)().toUtc();
  return DateTime(now.year, now.month);
});

final selectedYearProvider = StateProvider<int>((ref) {
  return ref.watch(fractalClockProvider)().toUtc().year;
});

/// Last chosen coin by connection id, restored at startup.
final fractalCoinsProvider = StateProvider<Map<String, String>>(
  (ref) => const {},
);

final _coinPattern = RegExp(r'^[A-Z0-9]{1,20}$');

/// Ignores anything that is not a map of connection ids to coin codes.
Map<String, String> decodeFractalCoins(String? json) {
  if (json == null) return const {};
  try {
    final decoded = jsonDecode(json);
    return {
      if (decoded is Map)
        for (final MapEntry(:key, :value) in decoded.entries)
          if (value is String && _coinPattern.hasMatch(value)) '$key': value,
    };
  } on FormatException {
    return const {};
  }
}

final selectedCoinProvider = StateProvider<String>((ref) {
  final connectionId = ref.watch(selectedConnectionIdProvider);
  return ref.read(fractalCoinsProvider)[connectionId] ?? 'BTC';
});

/// Switches the coin at once and remembers it for this connection.
Future<void> selectFractalCoin(WidgetRef ref, String coin) async {
  final storage = ref.read(secureStorageProvider);
  final coins = {
    ...ref.read(fractalCoinsProvider),
    ref.read(selectedConnectionIdProvider): coin,
  };
  ref.read(selectedCoinProvider.notifier).state = coin;
  ref.read(fractalCoinsProvider.notifier).state = coins;
  try {
    await storage.saveFractalCoinsJson(jsonEncode(coins));
  } catch (_) {
    // The choice still holds for this session.
    debugPrint('BMAG coin could not be saved.');
  }
}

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
typedef FractalQuery = ({String connectionId, String coin});

final fractalQueryProvider = Provider.autoDispose<FractalQuery>(
  (ref) => (
    connectionId: ref.watch(exchangeScopeProvider).connectionId,
    coin: ref.watch(selectedCoinProvider),
  ),
);

final fractalControllerProvider = StateNotifierProvider.autoDispose
    .family<FractalController, FractalPageState, FractalQuery>((ref, query) {
      final controller = FractalController(
        source: ref.watch(fractalMarketSourceProvider(query.connectionId)),
        coin: query.coin,
        timeZoneId: fractalTimeZoneId,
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

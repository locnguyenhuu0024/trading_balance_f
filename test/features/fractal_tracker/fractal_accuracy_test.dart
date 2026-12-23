import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_registry.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/core/exchange/market_source.dart';
import 'package:trading_balance_f/core/timezone/app_time_zone.dart';
import 'package:trading_balance_f/features/fractal_tracker/data/fractal_model.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_provider.dart';

import '../../support/fake_exchange_adapter.dart';
import '../../support/fake_market_source.dart';

void main() {
  test('a month splits on the exact quarter hour', () async {
    // January has 31 days: quarter 2 opens on 8 January at 18:00.
    final source = FakeMarketSource(
      priceAt: (hour) => switch (hour) {
        _ when hour == DateTime.utc(2024, 1, 8, 17) => 50,
        _ when hour == DateTime.utc(2024, 1, 8, 18) => 200,
        _ => 100,
      },
    );
    final month = await _frame(source, 'M1', 'Etc/UTC');
    expect(month.quarters[0].low, 50);
    expect(month.quarters[0].high, 100);
    expect(month.quarters[1].high, 200);
    expect(month.quarters[1].low, 100);
    expect(month.quarters[1].open, 200);
  });

  test('daily candles follow the local day', () async {
    // 17:00 UTC on 9 January opens 10 January in Ho Chi Minh City.
    final source = FakeMarketSource(
      priceAt: (hour) => hour == DateTime.utc(2024, 1, 9, 17) ? 300 : 100,
    );
    final month = await _frame(source, 'M1', 'Asia/Ho_Chi_Minh');
    expect(month.subCandles, hasLength(31));
    expect(month.subCandles[8].high, 100);
    expect(month.subCandles[9].label, '10');
    expect(month.subCandles[9].open, 300);
    expect(month.subCandles[9].close, 100);
  });

  test('a year behind UTC keeps January to December', () async {
    final source = FakeMarketSource(
      priceAt: (hour) => hour.year * 100.0 + hour.month,
    );
    final year = await _frame(source, 'Y1', 'America/New_York');
    expect(year.subCandles.map((c) => c.label), [
      for (var month = 1; month <= 12; month++) '$month',
    ]);
    expect(year.subCandles.first.open, 202401);
    expect(year.subCandles.last.close, 202412);
    expect(year.quarters[0].open, 202401);
    expect(year.quarters[0].close, 202403);
    expect(year.quarters[3].close, 202412);
  });
}

Future<FractalData> _frame(
  MarketSource source,
  String timeframe,
  String timeZoneId,
) async {
  final container = ProviderContainer(
    overrides: [
      exchangeRegistryProvider.overrideWith(
        (ref) => [
          ExchangeRegistration(
            profile: const ConnectionProfile(
              connectionId: 'binance',
              exchange: ExchangeId.binance,
              label: 'Binance',
            ),
            adapter: _Adapter(source),
          ),
        ],
      ),
      selectedConnectionIdProvider.overrideWith((ref) => 'binance'),
      selectedMonthProvider.overrideWith((ref) => DateTime(2024)),
      selectedYearProvider.overrideWith((ref) => 2024),
      appTimeZoneProvider.overrideWith((ref) => timeZoneId),
    ],
  );
  addTearDown(container.dispose);
  final data = await container.read(
    fractalDataProvider(container.read(exchangeScopeProvider)).future,
  );
  return data.firstWhere((item) => item.timeframeLabel == timeframe);
}

class _Adapter extends FakeExchangeAdapter {
  _Adapter(this.source);
  final MarketSource source;
  @override
  MarketSource market(Ref ref) => source;
}

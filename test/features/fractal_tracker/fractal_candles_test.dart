import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/features/fractal_tracker/data/fractal_candles.dart';

import '../../support/fake_market_source.dart';

void main() {
  test('a week splits into 42 hour quarters', () async {
    final now = DateTime.utc(2024, 1, 12);
    final source = FakeMarketSource(
      now: now,
      priceAt: (hour) => switch (hour) {
        _ when hour == DateTime.utc(2024, 1, 9, 17) => 50,
        _ when hour == DateTime.utc(2024, 1, 9, 18) => 200,
        _ => 100,
      },
    );
    final bounds = fractalPeriodBounds(
      timeframe: 'W1',
      timeZoneId: 'Etc/UTC',
      instant: now,
    );
    final data = buildFractalData(
      timeframe: 'W1',
      bounds: bounds,
      timeZoneId: 'Etc/UTC',
      candles: await _load(source, 'W1', bounds, now),
    );
    expect(data.quarters[0].low, 50);
    expect(data.quarters[1].open, 200);
    expect(data.quarters[1].low, 100);
    expect(data.quarters[3].isEmpty, isTrue);
    expect(data.openPrice, 100);
    expect(data.high, 200);
    expect(data.low, 50);
    expect(data.quarters[1].hasAbsoluteHigh, isTrue);
    expect(data.quarters[0].hasAbsoluteLow, isTrue);
  });

  test('pages until the period start, for any page size', () async {
    final now = DateTime.utc(2024, 3);
    final bounds = fractalPeriodBounds(
      timeframe: 'M1',
      timeZoneId: 'Etc/UTC',
      targetDate: DateTime(2024),
      instant: now,
    );
    for (final (rows, pages) in [(300, 3), (100, 8)]) {
      final source = FakeMarketSource(now: now, priceAt: (_) => 1)
        ..maxRows = rows;
      final candles = await _load(source, 'M1', bounds, now);
      expect(candles, hasLength(744));
      expect(candles.first.ts, bounds.startMs);
      expect(source.calls, hasLength(pages));
    }
  });

  test('stops at the listing date', () async {
    final now = DateTime.utc(2024, 3);
    final bounds = fractalPeriodBounds(
      timeframe: 'M1',
      timeZoneId: 'Etc/UTC',
      targetDate: DateTime(2024),
      instant: now,
    );
    final late = FakeMarketSource(
      now: now,
      listedAt: DateTime.utc(2024, 1, 30),
      priceAt: (_) => 1,
    );
    expect(await _load(late, 'M1', bounds, now), hasLength(48));
    final never = FakeMarketSource(
      now: now,
      listedAt: DateTime.utc(2024, 2),
      priceAt: (_) => 1,
    );
    expect(await _load(never, 'M1', bounds, now), isEmpty);
    expect(never.calls, hasLength(1));
  });

  test('a live price extends the running bar and opens the next', () {
    final start = DateTime.utc(2024, 1, 1, 5).millisecondsSinceEpoch;
    final candles = [FractalCandle(start, 10, 12, 9, 11)];
    final running = applyLivePrice(
      candles,
      timeframe: 'D1',
      price: 13,
      nowMs: start + 60000,
    ).single;
    expect(
      [running.open, running.high, running.low, running.close],
      [10, 13, 9, 13],
    );
    final next = applyLivePrice(
      candles,
      timeframe: 'D1',
      price: 8,
      nowMs: start + fractalHourMs,
    );
    expect(next, hasLength(2));
    expect(next.last.ts, start + fractalHourMs);
    expect(next.last.open, 8);
    expect(next.first.close, 11);
  });

  test('a period is current only while it runs', () {
    bool current(DateTime month) => fractalPeriodBounds(
      timeframe: 'M1',
      timeZoneId: 'Etc/UTC',
      targetDate: month,
      instant: DateTime.utc(2024, 2, 1),
    ).isCurrentPeriod;
    expect(current(DateTime(2024)), isFalse);
    expect(current(DateTime(2024, 2)), isTrue);
    expect(current(DateTime(2024, 3)), isFalse);
  });
}

Future<List<FractalCandle>> _load(
  FakeMarketSource source,
  String timeframe,
  FractalPeriodBounds bounds,
  DateTime now,
) => loadFractalCandles(
  source,
  coin: 'BTC',
  timeframe: timeframe,
  startMs: bounds.startMs,
  endMs: bounds.endMs,
  nowMs: now.millisecondsSinceEpoch,
);

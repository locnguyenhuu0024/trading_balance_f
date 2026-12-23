import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/exchange/market_source.dart';
import '../../../core/timezone/app_time_zone.dart';
import 'fractal_model.dart';

const int fractalHourMs = Duration.millisecondsPerHour;
const int _pageLimit = 300;

@immutable
class FractalCandle {
  const FractalCandle(this.ts, this.open, this.high, this.low, this.close);

  factory FractalCandle.fromRaw(RawCandle row) => FractalCandle(
    int.parse('${row[0]}'),
    double.parse('${row[1]}'),
    double.parse('${row[2]}'),
    double.parse('${row[3]}'),
    double.parse('${row[4]}'),
  );

  /// Open time, milliseconds since epoch.
  final int ts;
  final double open;
  final double high;
  final double low;
  final double close;
}

/// A year uses UTC monthly bars. The other frames use hourly bars, so their
/// quarter and day boundaries fall on a bar in every whole-hour time zone.
String fractalBarForTimeframe(String timeframe) => switch (timeframe) {
  'D1' || 'W1' || 'M1' => '1H',
  'Y1' => '1Mutc',
  _ => throw ArgumentError.value(timeframe, 'timeframe'),
};

@immutable
class FractalPeriodBounds {
  const FractalPeriodBounds({
    required this.startMs,
    required this.endMs,
    required this.isCurrentPeriod,
  });

  final int startMs;
  final int endMs;
  final bool isCurrentPeriod;
}

FractalPeriodBounds fractalPeriodBounds({
  required String timeframe,
  required String timeZoneId,
  DateTime? targetDate,
  DateTime? instant,
}) {
  final localNow = AppTimeZone.now(timeZoneId, instant: instant);
  final date = targetDate ?? localNow;
  final int startMs;
  final int endMs;
  if (timeframe == 'Y1') {
    // Monthly bars open at UTC midnight, so the year is a UTC year.
    startMs = DateTime.utc(date.year).millisecondsSinceEpoch;
    endMs = DateTime.utc(date.year + 1).millisecondsSinceEpoch;
  } else {
    final range = switch (timeframe) {
      'D1' => AppTimeZone.dayRange(timeZoneId, date: localNow),
      'W1' => AppTimeZone.currentWeekRange(timeZoneId, instant: instant),
      'M1' => AppTimeZone.monthRange(
        timeZoneId,
        year: date.year,
        month: date.month,
      ),
      _ => throw ArgumentError.value(timeframe, 'timeframe'),
    };
    startMs = range.startMillisecondsSinceEpoch;
    endMs = range.endMillisecondsSinceEpoch;
  }
  final nowMs = localNow.millisecondsSinceEpoch;
  return FractalPeriodBounds(
    startMs: startMs,
    endMs: endMs,
    isCurrentPeriod: nowMs >= startMs && nowMs < endMs,
  );
}

/// Candles that open in [startMs, endMs), oldest first.
Future<List<FractalCandle>> loadFractalCandles(
  MarketSource source, {
  required String coin,
  required String timeframe,
  required int startMs,
  required int endMs,
  required int nowMs,
}) async {
  final bar = fractalBarForTimeframe(timeframe);
  final candles = <int, FractalCandle>{};
  // Skipping the unopened part of a running period saves whole pages.
  var cursor = math.min(endMs, nowMs + fractalHourMs);
  while (cursor > startMs) {
    final needed = timeframe == 'Y1'
        ? 12
        : ((cursor - startMs) / fractalHourMs).ceil();
    final rows = await source.fractalCandles(
      coin: coin,
      bar: bar,
      limit: math.min(needed, _pageLimit),
      endTime: cursor,
    );
    if (rows.isEmpty) break;
    var oldest = cursor;
    for (final row in rows) {
      final candle = FractalCandle.fromRaw(row);
      oldest = math.min(oldest, candle.ts);
      if (candle.ts >= startMs && candle.ts < endMs) {
        candles[candle.ts] = candle;
      }
    }
    if (oldest >= cursor) break;
    cursor = oldest;
  }
  return candles.values.toList()..sort((a, b) => a.ts.compareTo(b.ts));
}

/// Extends the running candle with a live price, or opens the next one.
List<FractalCandle> applyLivePrice(
  List<FractalCandle> candles, {
  required String timeframe,
  required double price,
  required int nowMs,
}) {
  if (candles.isEmpty) return candles;
  final now = DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true);
  final barStart = timeframe == 'Y1'
      ? DateTime.utc(now.year, now.month).millisecondsSinceEpoch
      : nowMs - nowMs % fractalHourMs;
  final last = candles.last;
  if (last.ts > barStart) return candles;
  if (last.ts < barStart) {
    return [...candles, FractalCandle(barStart, price, price, price, price)];
  }
  return [
    ...candles.take(candles.length - 1),
    FractalCandle(
      last.ts,
      last.open,
      math.max(last.high, price),
      math.min(last.low, price),
      price,
    ),
  ];
}

/// Groups [candles] (oldest first) into quarters and, for a month or a year,
/// into days or months.
FractalData buildFractalData({
  required String timeframe,
  required FractalPeriodBounds bounds,
  required String timeZoneId,
  required List<FractalCandle> candles,
}) {
  final isYear = timeframe == 'Y1';
  final spanMs = bounds.endMs - bounds.startMs;
  final year = DateTime.fromMillisecondsSinceEpoch(
    bounds.startMs,
    isUtc: true,
  ).year;
  DateTime edge(int index) => isYear
      ? DateTime.utc(year, 1 + index * 3)
      : AppTimeZone.fromEpochMilliseconds(
          timeZoneId,
          bounds.startMs + spanMs * index ~/ 4,
        );

  final quarters = [
    for (var i = 0; i < 4; i++)
      QuarterData('${isYear ? 'Q' : ''}${i + 1}')
        ..startTime = edge(i)
        ..endTime = edge(i + 1),
  ];
  final groups = <String, List<FractalCandle>>{};
  for (final candle in candles) {
    if (candle.ts < bounds.startMs || candle.ts >= bounds.endMs) continue;
    final month = DateTime.fromMillisecondsSinceEpoch(
      candle.ts,
      isUtc: true,
    ).month;
    final index = isYear
        ? (month - 1) ~/ 3
        : (candle.ts - bounds.startMs) * 4 ~/ spanMs;
    final quarter = quarters[index];
    quarter
      ..open ??= candle.open
      ..high = math.max(quarter.high ?? candle.high, candle.high)
      ..low = math.min(quarter.low ?? candle.low, candle.low)
      ..close = candle.close;
    if (isYear) {
      (groups['$month'] ??= []).add(candle);
    } else if (timeframe == 'M1') {
      final day = AppTimeZone.fromEpochMilliseconds(timeZoneId, candle.ts).day;
      (groups['$day'] ??= []).add(candle);
    }
  }

  final data = FractalData(
    timeframeLabel: timeframe,
    quarters: quarters,
    currentPrice: quarters.where((q) => !q.isEmpty).lastOrNull?.close,
    subCandles: [
      for (final MapEntry(:key, :value) in groups.entries)
        SubCandle(
          key,
          value.first.open,
          value.map((c) => c.high).reduce(math.max),
          value.map((c) => c.low).reduce(math.min),
          value.last.close,
        ),
    ],
  );
  if (!data.isEmpty) {
    quarters.firstWhere((q) => q.high == data.high).hasAbsoluteHigh = true;
    quarters.firstWhere((q) => q.low == data.low).hasAbsoluteLow = true;
  }
  return data;
}

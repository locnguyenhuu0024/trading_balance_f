import 'dart:async';
import 'dart:math' as math;

import 'package:trading_balance_f/core/exchange/market_source.dart';

/// Serves bars aggregated from [priceAt], one flat price per UTC hour, within
/// [listedAt, now).
class FakeMarketSource implements MarketSource {
  FakeMarketSource({
    required this.priceAt,
    this.listedAt,
    DateTime? now,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => now ?? DateTime.utc(2100));

  double Function(DateTime hour) priceAt;
  DateTime? listedAt;
  final DateTime Function() _clock;
  DateTime get now => _clock().toUtc();

  double price = 100;
  int priceReads = 0;
  Object? priceError;

  /// Thrown for the bars it returns non-null for.
  Object? Function(String bar, int limit)? candleError;

  /// While set, candle reads wait for it.
  Completer<void>? gate;
  int maxRows = 300;
  final calls = <({String coin, String bar, int limit, int endTime})>[];

  @override
  Future<double> spotPrice(String coin) async {
    priceReads++;
    if (priceError case final error?) throw error;
    return price;
  }

  @override
  Future<List<RawCandle>> fractalCandles({
    required String coin,
    required String bar,
    required int limit,
    required int endTime,
  }) async {
    calls.add((coin: coin, bar: bar, limit: limit, endTime: endTime));
    final gate = this.gate;
    if (gate != null) await gate.future;
    if (candleError?.call(bar, limit) case final error?) throw error;
    final now = this.now;
    final rows = <RawCandle>[];
    final end = DateTime.fromMillisecondsSinceEpoch(
      math.min(endTime, now.millisecondsSinceEpoch) - 1,
      isUtc: true,
    );
    var open = _floor(bar, end);
    final first = listedAt ?? DateTime.utc(2000);
    while (rows.length < math.min(limit, maxRows) && !open.isBefore(first)) {
      final next = _next(bar, open);
      final prices = <double>[];
      for (
        var hour = open;
        hour.isBefore(next) && hour.isBefore(now);
        hour = hour.add(const Duration(hours: 1))
      ) {
        prices.add(priceAt(hour));
      }
      rows.add([
        '${open.millisecondsSinceEpoch}',
        '${prices.first}',
        '${prices.reduce(math.max)}',
        '${prices.reduce(math.min)}',
        '${prices.last}',
        '1',
      ]);
      open = _floor(bar, open.subtract(const Duration(milliseconds: 1)));
    }
    return rows;
  }

  DateTime _floor(String bar, DateTime t) => switch (bar) {
    '1H' => DateTime.utc(t.year, t.month, t.day, t.hour),
    '4H' => DateTime.utc(t.year, t.month, t.day, t.hour - t.hour % 4),
    '1Dutc' => DateTime.utc(t.year, t.month, t.day),
    '1Mutc' => DateTime.utc(t.year, t.month),
    _ => throw ArgumentError.value(bar),
  };

  DateTime _next(String bar, DateTime t) => switch (bar) {
    '1H' => t.add(const Duration(hours: 1)),
    '4H' => t.add(const Duration(hours: 4)),
    '1Dutc' => t.add(const Duration(days: 1)),
    '1Mutc' => DateTime.utc(t.year, t.month + 1),
    _ => throw ArgumentError.value(bar),
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

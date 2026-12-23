// File Name: fractal_model.dart
// File Path: lib/features/fractal_tracker/data/fractal_model.dart

import 'dart:math' as math;

class QuarterData {
  final String name; // 1..4, Q1..Q4 for a year
  DateTime? startTime;
  DateTime? endTime;
  double? open;
  double? close;
  double? high;
  double? low;

  bool hasAbsoluteHigh = false;
  bool hasAbsoluteLow = false;

  QuarterData(this.name);

  bool get isEmpty => open == null;
  bool get isGreen => (close ?? 0) >= (open ?? 0);
}

/// One day of a month, or one month of a year.
class SubCandle {
  final String label;
  final double open;
  final double high;
  final double low;
  final double close;

  SubCandle(this.label, this.open, this.high, this.low, this.close);

  bool get isGreen => close >= open;
}

class FractalData {
  final String timeframeLabel;
  final List<QuarterData> quarters;

  /// Close of the newest candle in the period; null without candles.
  final double? currentPrice;
  final List<SubCandle> subCandles;

  FractalData({
    required this.timeframeLabel,
    required this.quarters,
    required this.currentPrice,
    this.subCandles = const [],
  });

  Iterable<QuarterData> get _filled =>
      quarters.where((quarter) => !quarter.isEmpty);

  bool get isEmpty => _filled.isEmpty;

  /// Open of the whole period.
  double? get openPrice => _filled.firstOrNull?.open;

  /// Change of [currentPrice] against [openPrice], in percent.
  double? get changePercent {
    final open = openPrice;
    final price = currentPrice;
    if (open == null || open == 0 || price == null) return null;
    return (price - open) / open * 100;
  }

  double? get high =>
      isEmpty ? null : _filled.map((quarter) => quarter.high!).reduce(math.max);
  double? get low =>
      isEmpty ? null : _filled.map((quarter) => quarter.low!).reduce(math.min);
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../../core/theme/app_theme.dart';

@immutable
class ChartCandle {
  const ChartCandle({
    required this.label,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
  });

  final String label;
  final double open;
  final double high;
  final double low;
  final double close;

  bool get isRising => close >= open;

  String get semantics =>
      '$label: ${isRising ? 'tăng, nến rỗng' : 'giảm, nến đặc'}';
}

/// Y position of [price] on a chart that spans [low] to [high].
double fractalChartY(double price, double low, double high, double height) {
  if (high <= low) return height / 2;
  return height * (1 - (price.clamp(low, high) - low) / (high - low));
}

/// Equal slots, one candle or gap each, with a dashed line at [openPrice].
class FractalChart extends StatelessWidget {
  const FractalChart({
    super.key,
    required this.slots,
    required this.low,
    required this.high,
    required this.openPrice,
    required this.height,
    required this.bodyWidth,
    this.lineLabel,
    this.slotLabels = const [],
  });

  final List<ChartCandle?> slots;
  final double low;
  final double high;
  final double openPrice;
  final double height;
  final double bodyWidth;

  /// Drawn at the left end of the open-price line.
  final String? lineLabel;

  /// Texts under the slots; those that would overlap are left out.
  final List<String> slotLabels;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final labelHeight = slotLabels.isEmpty ? 0.0 : scaler.scale(10) * 1.5 + 2;
    return CustomPaint(
      size: Size(double.infinity, height + labelHeight),
      painter: FractalChartPainter(
        chart: this,
        palette: palette,
        scaler: scaler,
        fontFamily: DefaultTextStyle.of(context).style.fontFamily,
      ),
    );
  }
}

class FractalChartPainter extends CustomPainter {
  FractalChartPainter({
    required this.chart,
    required this.palette,
    required this.scaler,
    this.fontFamily,
  });

  final FractalChart chart;
  final AppPalette palette;
  final TextScaler scaler;
  final String? fontFamily;

  double _y(double price) =>
      fractalChartY(price, chart.low, chart.high, chart.height);

  @override
  void paint(Canvas canvas, Size size) {
    final slotWidth = size.width / chart.slots.length;
    for (final (index, candle) in chart.slots.indexed) {
      if (candle != null) {
        _paintCandle(canvas, candle, slotWidth * (index + .5), slotWidth);
      }
    }
    _paintOpenLine(canvas, size.width);
    _paintSlotLabels(canvas, size.width, slotWidth);
  }

  void _paintCandle(Canvas canvas, ChartCandle candle, double x, double slot) {
    final color = candle.isRising ? palette.positive : palette.negative;
    final bodyTop = _y(math.max(candle.open, candle.close));
    final bodyBottom = _y(math.min(candle.open, candle.close));
    final wick = Paint()
      ..color = palette.muted
      ..strokeWidth = chart.bodyWidth > 5 ? 1.5 : 1;
    // The wick stops at the body so that a rising candle stays hollow.
    canvas
      ..drawLine(Offset(x, _y(candle.high)), Offset(x, bodyTop), wick)
      ..drawLine(Offset(x, bodyBottom), Offset(x, _y(candle.low)), wick);
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        x - math.min(chart.bodyWidth, slot * .8) / 2,
        bodyTop,
        math.min(chart.bodyWidth, slot * .8),
        math.max(bodyBottom - bodyTop, 1),
      ),
      const Radius.circular(1),
    );
    canvas.drawRRect(
      candle.isRising ? body.deflate(.5) : body,
      Paint()
        ..color = color
        ..style = candle.isRising ? PaintingStyle.stroke : PaintingStyle.fill,
    );
  }

  void _paintOpenLine(Canvas canvas, double width) {
    final y = _y(chart.openPrice);
    final paint = Paint()
      ..color = palette.ink
      ..strokeWidth = 1;
    const dash = 5.0;
    for (var x = 0.0; x < width; x += dash * 1.8) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, width), y),
        paint,
      );
    }
    if (chart.lineLabel case final label?) {
      final text = _text(
        label,
        palette.ink,
        // Larger text would cover the first candle on narrow screens.
        scaler.clamp(maxScaleFactor: 1.4),
      );
      final above = y - text.height - 1;
      text.paint(canvas, Offset(0, above >= 0 ? above : y + 1));
    }
  }

  void _paintSlotLabels(Canvas canvas, double width, double slotWidth) {
    if (chart.slotLabels.isEmpty) return;
    final last = chart.slotLabels.length - 1;
    final taken = <Rect>[];
    // Both ends win over the labels between them.
    for (final index in {last, 0, for (var i = 1; i < last; i++) i}) {
      final label = chart.slotLabels[index];
      if (label.isEmpty) continue;
      final text = _text(label, palette.muted, scaler);
      final x = (slotWidth * (index + .5) - text.width / 2)
          .clamp(0.0, math.max(0.0, width - text.width))
          .toDouble();
      final rect = Offset(x, chart.height + 2) & text.size;
      if (taken.any((other) => other.inflate(2).overlaps(rect))) continue;
      taken.add(rect);
      text.paint(canvas, rect.topLeft);
    }
  }

  TextPainter _text(String text, Color color, TextScaler scaler) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: 10,
        fontWeight: FontWeight.w600,
        fontFamily: fontFamily,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final slotWidth = size.width / chart.slots.length;
    return [
      for (final (index, candle) in chart.slots.indexed)
        if (candle != null)
          CustomPainterSemantics(
            rect: Rect.fromLTWH(slotWidth * index, 0, slotWidth, chart.height),
            properties: SemanticsProperties(
              label: candle.semantics,
              textDirection: TextDirection.ltr,
            ),
          ),
    ];
  };

  @override
  bool shouldRepaint(FractalChartPainter oldDelegate) =>
      oldDelegate.chart != chart ||
      oldDelegate.palette != palette ||
      oldDelegate.scaler != scaler;

  @override
  bool shouldRebuildSemantics(FractalChartPainter oldDelegate) =>
      oldDelegate.chart != chart;
}

/// Labels for the days of a month: 1, every fifth day up to 25, and the last.
List<String> fractalDayLabels(List<String> days) => [
  for (final (index, day) in days.indexed)
    index == days.length - 1 ||
            const {'1', '5', '10', '15', '20', '25'}.contains(day)
        ? day
        : '',
];

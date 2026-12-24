import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'dca_format.dart';

enum DcaLine { solid, dashed, dotted }

class DcaSeries {
  const DcaSeries({
    required this.name,
    required this.values,
    this.line = DcaLine.solid,
    this.strong = false,
    this.endLabel,
  });

  final String name;

  /// One value for each date from the first on; it may end earlier.
  final List<double> values;
  final DcaLine line;

  /// Drawn in ink on top of the others.
  final bool strong;

  /// Written beside the last value.
  final String? endLabel;
}

/// Lines over the DCA months. The legend shows the values of one month: the
/// last one, or the one under the pointer or finger.
class DcaLineChart extends StatefulWidget {
  const DcaLineChart({
    super.key,
    required this.title,
    required this.dates,
    required this.series,
    required this.summary,
    this.touched,
  });

  final String title;
  final List<DateTime> dates;
  final List<DcaSeries> series;

  /// What a screen reader says in place of the picture.
  final String summary;

  /// Month in which the price touches the threshold.
  final int? touched;

  @override
  State<DcaLineChart> createState() => _DcaLineChartState();
}

class _DcaLineChartState extends State<DcaLineChart> {
  static const _height = 200.0;
  int? _pointed;

  void _point(double x, _Plot plot) {
    final last = widget.dates.length - 1;
    final month = ((x - plot.left) / plot.width * last).round().clamp(0, last);
    if (month != _pointed) setState(() => _pointed = month);
  }

  void _leave() => setState(() => _pointed = null);

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    final longest = widget.series.map((s) => s.values.length).reduce(math.max);
    final month = _pointed ?? longest - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: AppTokens.space2),
        Wrap(
          spacing: AppTokens.space3,
          runSpacing: AppTokens.space1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              dcaMonthName(widget.dates[month]),
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            for (final series in widget.series)
              _LegendItem(
                series: series,
                value: month < series.values.length
                    ? series.values[month]
                    : null,
              ),
          ],
        ),
        const SizedBox(height: AppTokens.space2),
        Semantics(
          label: widget.summary,
          image: true,
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final plot = _Plot(constraints.maxWidth, _height, scaler);
                return MouseRegion(
                  onHover: (event) => _point(event.localPosition.dx, plot),
                  onExit: (_) => _leave(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _point(d.localPosition.dx, plot),
                    onHorizontalDragUpdate: (d) =>
                        _point(d.localPosition.dx, plot),
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, _height),
                      painter: _LinePainter(
                        chart: widget,
                        plot: plot,
                        palette: palette,
                        scaler: scaler,
                        pointed: _pointed,
                        fontFamily: DefaultTextStyle.of(
                          context,
                        ).style.fontFamily,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.series, required this.value});

  final DcaSeries series;
  final double? value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final color = series.strong ? palette.ink : palette.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(size: const Size(18, 10), painter: _Sample(series, color)),
        const SizedBox(width: AppTokens.space1),
        Flexible(
          child: Text(
            '${series.name} ${dcaPrice(value)}',
            style: TextStyle(
              fontSize: 12,
              color: color,
              fontWeight: series.strong ? FontWeight.bold : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _Sample extends CustomPainter {
  const _Sample(this.series, this.color);
  final DcaSeries series;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _drawLine(
    canvas,
    [Offset(0, size.height / 2), Offset(size.width, size.height / 2)],
    series,
    color,
  );

  @override
  bool shouldRepaint(_Sample old) => old.series != series || old.color != color;
}

void _drawLine(
  Canvas canvas,
  List<Offset> points,
  DcaSeries series,
  Color color,
) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = series.strong ? 2.5 : 1.5
    ..strokeCap = series.line == DcaLine.dotted
        ? StrokeCap.round
        : StrokeCap.butt
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  if (points.length == 1) {
    canvas.drawCircle(points.single, 3, Paint()..color = color);
    return;
  }
  final path = Path()..addPolygon(points, false);
  final (dash, gap) = switch (series.line) {
    DcaLine.solid => (0.0, 0.0),
    DcaLine.dashed => (6.0, 4.0),
    DcaLine.dotted => (0.1, 5.0),
  };
  if (dash == 0) {
    canvas.drawPath(path, paint);
    return;
  }
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += dash + gap) {
      canvas.drawPath(metric.extractPath(at, at + dash), paint);
    }
  }
}

/// Where the lines stand inside the picture.
class _Plot {
  _Plot(double fullWidth, double fullHeight, TextScaler scaler)
    : left = scaler.scale(10) * 4,
      right = scaler.scale(12) * 1.4,
      top = 6,
      bottom = scaler.scale(10) * 1.8 {
    width = math.max(1, fullWidth - left - right);
    height = math.max(1, fullHeight - top - bottom);
  }

  final double left, right, top, bottom;
  late final double width, height;
}

/// The smallest 1, 2, 2.5 or 5 times a power of ten that reaches [highest] in
/// five steps or fewer.
double dcaAxisStep(double highest) {
  final raw = (highest > 0 ? highest : 0.01) / 5;
  final power = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  return [
    1,
    2,
    2.5,
    5,
    10,
  ].map((factor) => factor * power).firstWhere((s) => s >= raw * 0.999999);
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.chart,
    required this.plot,
    required this.palette,
    required this.scaler,
    required this.pointed,
    required this.fontFamily,
  });

  final DcaLineChart chart;
  final _Plot plot;
  final AppPalette palette;
  final TextScaler scaler;
  final int? pointed;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final most = chart.series.expand((s) => s.values).fold(0.0, math.max);
    final highest = most > 0 ? most : 0.01;
    final step = dcaAxisStep(highest);
    final steps = (highest / step - 1e-6).ceil();
    final top = step * steps;
    final last = math.max(1, chart.dates.length - 1);
    double x(int month) => plot.left + plot.width * month / last;
    double y(double value) =>
        plot.top + plot.height * (1 - value.clamp(0, top) / top);

    final grid = Paint()
      ..color = palette.border
      ..strokeWidth = 1;
    for (var i = 0; i <= steps; i++) {
      final at = y(step * i);
      canvas.drawLine(
        Offset(plot.left, at),
        Offset(plot.left + plot.width, at),
        grid,
      );
      final text = _text(_axis(step * i), palette.muted, 10);
      text.paint(
        canvas,
        Offset(plot.left - text.width - 6, at - text.height / 2),
      );
    }

    var taken = double.negativeInfinity;
    for (final (month, date) in chart.dates.indexed) {
      final text = _text('T${date.month}', palette.muted, 10);
      final at = x(month) - text.width / 2;
      if (at < taken + 6) continue;
      taken = at + text.width;
      text.paint(canvas, Offset(at, size.height - text.height));
    }

    if (pointed case final month?) {
      canvas.drawLine(
        Offset(x(month), plot.top),
        Offset(x(month), plot.top + plot.height),
        Paint()..color = palette.muted,
      );
    }

    // The emphasised line lies on top.
    final ordered = [
      ...chart.series.where((s) => !s.strong),
      ...chart.series.where((s) => s.strong),
    ].where((s) => s.values.isNotEmpty);
    final labels = <(double, TextPainter, double)>[];
    for (final series in ordered) {
      final color = series.strong ? palette.ink : palette.muted;
      final points = [
        for (final (month, value) in series.values.indexed)
          Offset(x(month), y(value)),
      ];
      _drawLine(
        canvas,
        points,
        series,
        // Unnamed by a pattern, the other paths step back behind the chosen.
        series.strong || series.line != DcaLine.solid
            ? color
            : color.withValues(alpha: 0.65),
      );
      if (pointed != null && pointed! < points.length) {
        canvas
          ..drawCircle(points[pointed!], 5, Paint()..color = palette.surface)
          ..drawCircle(points[pointed!], 3.5, Paint()..color = color);
      }
      if (series.endLabel case final label?) {
        final text = _text(label, color, 12, strong: series.strong);
        labels.add((points.last.dy, text, points.last.dx));
      }
    }
    _paintEndLabels(canvas, labels);

    if (chart.touched case final month?) {
      final price = chart.series.firstWhere((s) => s.strong).values[month];
      final center = Offset(x(month), y(price));
      final cross = Paint()
        ..color = palette.ink
        ..strokeWidth = 2;
      canvas
        ..drawCircle(center, 7, Paint()..color = palette.surface)
        ..drawLine(
          center + const Offset(-5, -5),
          center + const Offset(5, 5),
          cross,
        )
        ..drawLine(
          center + const Offset(-5, 5),
          center + const Offset(5, -5),
          cross,
        );
    }
  }

  /// Moves labels of lines that end close together apart.
  void _paintEndLabels(
    Canvas canvas,
    List<(double, TextPainter, double)> labels,
  ) {
    if (labels.isEmpty) return;
    labels.sort((a, b) => a.$1.compareTo(b.$1));
    final gap = labels.first.$2.height * 0.95;
    final tops = <double>[];
    for (final (at, text, _) in labels) {
      final wanted = at - text.height / 2;
      tops.add(tops.isEmpty ? wanted : math.max(wanted, tops.last + gap));
    }
    var limit = plot.top + plot.height;
    for (var i = labels.length - 1; i >= 0; i--) {
      tops[i] = math.min(tops[i], limit - gap / 2);
      limit = tops[i] - gap / 2;
      labels[i].$2.paint(canvas, Offset(labels[i].$3 + 5, tops[i]));
    }
  }

  static String _axis(double value) {
    if (value >= 1000) return '${dcaInput(value / 1000)}k';
    return dcaInput(value);
  }

  TextPainter _text(
    String text,
    Color color,
    double size, {
    bool strong = false,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontFamily: fontFamily,
        fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.chart != chart ||
      old.pointed != pointed ||
      old.palette != palette ||
      old.scaler != scaler ||
      old.plot.width != plot.width;
}

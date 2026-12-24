import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pnl_color.dart';
import '../../domain/dca_calculator.dart';
import '../../domain/dca_models.dart';
import '../../domain/dca_scenarios.dart';
import 'dca_charts.dart';
import 'dca_format.dart';

/// One path with its prices and what they lead to.
typedef DcaRun = ({
  DcaScenario scenario,
  List<double> prices,
  DcaResult result,
});

class DcaCard extends StatelessWidget {
  const DcaCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppTokens.space3),
      padding: const EdgeInsets.all(AppTokens.space4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLarge),
        border: Border.all(color: palette.border),
      ),
      child: child,
    );
  }
}

class DcaHeading extends StatelessWidget {
  const DcaHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
    ),
  );
}

/// Label above value, side by side as far as they fit.
class DcaFigures extends StatelessWidget {
  const DcaFigures(this.figures, {super.key});
  final List<(String label, String value, Color? color)> figures;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Wrap(
      spacing: AppTokens.space5,
      runSpacing: AppTokens.space3,
      children: [
        for (final (label, value, color) in figures)
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
                Text(
                  value,
                  style: TextStyle(
                    color: color ?? palette.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The end of all five paths; a tap chooses the one shown in detail.
class DcaComparison extends StatelessWidget {
  const DcaComparison({
    super.key,
    required this.runs,
    required this.selected,
    required this.onSelected,
  });

  final List<DcaRun> runs;
  final DcaScenario selected;
  final ValueChanged<DcaScenario> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    var widest = 1.0;
    for (final run in runs) {
      final last = run.result.months.lastOrNull;
      widest = [
        widest,
        run.result.liquidation?.capital ?? last?.capital ?? 0,
        if (run.result.isOpen) last!.netAssets,
      ].reduce(math.max);
    }
    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DcaHeading('So sánh 5 kịch bản sau 12 tháng'),
          const SizedBox(height: AppTokens.space1),
          Wrap(
            spacing: AppTokens.space3,
            children: [
              _key(palette.muted, 'Vốn đã nạp', palette),
              _key(palette.ink, 'Tài sản ròng', palette),
            ],
          ),
          for (final run in runs) _row(run, widest, palette),
        ],
      ),
    );
  }

  Widget _key(Color color, String text, AppPalette palette) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 14, height: 6, color: color),
      const SizedBox(width: AppTokens.space1),
      Flexible(
        child: Text(text, style: TextStyle(fontSize: 12, color: palette.muted)),
      ),
    ],
  );

  Widget _row(DcaRun run, double widest, AppPalette palette) {
    final DcaRun(:scenario, :result) = run;
    final isSelected = scenario == selected;
    final stop = result.liquidation;
    final last = result.months.lastOrNull;
    final capital = stop == null ? last!.capital : stop.capital;
    final muted = TextStyle(fontSize: 12, color: palette.muted);
    return Semantics(
      button: true,
      selected: isSelected,
      child: Padding(
        padding: const EdgeInsets.only(top: AppTokens.space2),
        child: Material(
          color: isSelected ? palette.raised : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMedium),
            side: BorderSide(
              color: isSelected ? palette.ink : palette.border,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: InkWell(
            key: ValueKey('dca-scenario-${scenario.name}'),
            borderRadius: BorderRadius.circular(AppTokens.radiusMedium),
            onTap: () => onSelected(scenario),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppTokens.space3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${scenario.letter} · ${scenario.title}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: AppTokens.space1),
                  if (stop != null)
                    Text(
                      'Thanh lý ${dcaMonthName(stop.date)} · '
                      'vốn đã nạp ${dcaMoney(capital)} USDT',
                      style: muted.copyWith(
                        color: palette.ink,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  else
                    Wrap(
                      spacing: AppTokens.space3,
                      children: [
                        Text(
                          'Tài sản ròng ${dcaMoney(last!.netAssets)}',
                          style: muted.copyWith(color: palette.ink),
                        ),
                        Text(
                          'Lãi/lỗ ${dcaSigned(last.profit)}',
                          style: muted.copyWith(
                            fontWeight: FontWeight.bold,
                            color: resolvePnlColor(last.profit, palette),
                          ),
                        ),
                        Text(
                          'ROI ${dcaPercent(last.roiPercent, signed: true)}',
                          style: muted.copyWith(
                            color: resolvePnlColor(last.roiPercent, palette),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: AppTokens.space2),
                  if (capital != null) _bar(capital / widest, palette.muted),
                  if (stop == null) ...[
                    const SizedBox(height: 2),
                    _bar(last!.netAssets / widest, palette.ink),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(double share, Color color) => FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: share.clamp(0.0, 1.0),
    child: Container(
      height: 6,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
      ),
    ),
  );
}

/// Key figures, charts, months and what holding afterwards would give.
class DcaDetails extends StatelessWidget {
  const DcaDetails({
    super.key,
    required this.runs,
    required this.selected,
    required this.dates,
  });

  final List<DcaRun> runs;
  final DcaScenario selected;
  final List<DateTime> dates;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final run = runs.firstWhere((run) => run.scenario == selected);
    final DcaRun(:scenario, :prices, :result) = run;
    final DcaResult(:months, liquidation: stop) = result;
    final last = months.lastOrNull;
    // Without a DCA in the touched month its price is not in [months].
    final extra = stop != null && stop.month == months.length ? stop : null;
    final noRoi =
        months.any((m) => m.capital != null && m.capital! <= 0) ||
        (stop?.capital ?? 1) <= 0;

    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DcaHeading('Kịch bản ${scenario.letter} · ${scenario.title}'),
          const SizedBox(height: AppTokens.space3),
          if (stop != null)
            Text(
              'Thanh lý ngày ${dcaDay(stop.date)}: giá ${dcaMoney(stop.price)} '
              'chạm ngưỡng ${dcaMoney(stop.threshold)}. '
              'Đã nạp ${dcaMoney(stop.capital)} USDT; '
              'không xác định được tài sản còn lại.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            )
          else
            DcaFigures([
              ('Tài sản ròng', '${dcaMoney(last!.netAssets)} USDT', null),
              ('Vốn đã nạp', '${dcaMoney(last.capital)} USDT', null),
              (
                'Lãi/lỗ',
                '${dcaSigned(last.profit)} USDT',
                resolvePnlColor(last.profit, palette),
              ),
              (
                'ROI',
                dcaPercent(last.roiPercent, signed: true),
                resolvePnlColor(last.roiPercent, palette),
              ),
              ('SOL đang giữ', dcaQuantity(last.quantity), null),
              ('Giá vốn', dcaMoney(last.entry), null),
              ('Hòa vốn gồm lãi vay', dcaMoney(last.breakEven), null),
              ('Ngưỡng thanh lý', dcaMoney(last.thresholdAfter), null),
              ('Còn cách thanh lý', dcaPercent(last.distancePercent), null),
              ('Nợ gồm lãi vay', '${dcaMoney(last.debt)} USDT', null),
              ('Lãi vay', '${dcaMoney(last.interest)} USDT', null),
              ('Tài sản / nợ', dcaMoney(last.marginLevel), null),
              ('Đòn bẩy', _times(last.leverage), null),
            ]),
          if (noRoi) ...[
            const SizedBox(height: AppTokens.space2),
            Text(
              'Giá trị mua ban đầu không lớn hơn nợ gốc, nên có tháng '
              'không tính được ROI.',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: AppTokens.space5),
          DcaLineChart(
            title: 'Giá SOL giả định của 5 kịch bản (USDT)',
            dates: dates,
            series: [
              for (final other in runs)
                DcaSeries(
                  name: other.scenario.letter,
                  endLabel: other.scenario.letter,
                  values: other.prices,
                  strong: other.scenario == scenario,
                ),
            ],
            summary:
                'Biểu đồ giá SOL. Kịch bản ${scenario.letter} từ '
                '${dcaMoney(prices.first)} đến ${dcaMoney(prices.last)}, '
                'thấp nhất ${dcaMoney(prices.reduce(math.min))}, '
                'cao nhất ${dcaMoney(prices.reduce(math.max))}.',
          ),
          const SizedBox(height: AppTokens.space5),
          DcaLineChart(
            title: 'Giá, giá vốn và ngưỡng thanh lý (USDT)',
            dates: dates,
            touched: stop?.month,
            series: [
              DcaSeries(
                name: 'Giá',
                values: [for (final m in months) m.price, ?extra?.price],
                strong: true,
              ),
              if (last?.entry != null)
                DcaSeries(
                  name: 'Giá vốn',
                  values: [for (final m in months) m.entry!],
                  line: DcaLine.dashed,
                ),
              DcaSeries(
                name: 'Ngưỡng thanh lý',
                values: [
                  for (final m in months) m.thresholdAfter,
                  ?extra?.threshold,
                ],
                line: DcaLine.dotted,
              ),
            ],
            summary: stop == null
                ? 'Biểu đồ giá và ngưỡng thanh lý. Cuối kỳ giá '
                      '${dcaMoney(last!.price)}, giá vốn '
                      '${dcaMoney(last.entry)}, ngưỡng '
                      '${dcaMoney(last.thresholdAfter)}.'
                : 'Biểu đồ giá và ngưỡng thanh lý. Giá chạm ngưỡng ở '
                      '${dcaMonthName(stop.date)}.',
          ),
          if (last?.capital != null) ...[
            const SizedBox(height: AppTokens.space5),
            DcaLineChart(
              title: 'Vốn đã nạp và tài sản ròng (USDT)',
              dates: dates,
              series: [
                DcaSeries(
                  name: 'Vốn đã nạp',
                  values: [for (final m in months) m.capital!],
                  line: DcaLine.dashed,
                ),
                DcaSeries(
                  name: 'Tài sản ròng',
                  values: [for (final m in months) m.netAssets],
                  strong: true,
                ),
              ],
              summary: stop == null
                  ? 'Biểu đồ vốn và tài sản. Cuối kỳ đã nạp '
                        '${dcaMoney(last!.capital)}, tài sản ròng '
                        '${dcaMoney(last.netAssets)}.'
                  : 'Biểu đồ vốn và tài sản, dừng trước '
                        '${dcaMonthName(stop.date)} vì thanh lý.',
            ),
          ],
          const SizedBox(height: AppTokens.space5),
          const DcaHeading('Từng tháng'),
          _MonthTable(result: result, extra: extra),
          if (stop == null) ...[
            const SizedBox(height: AppTokens.space5),
            const DcaHeading('Nếu giữ nguyên sau lần DCA cuối'),
            const SizedBox(height: AppTokens.space1),
            Text(
              'Tài sản ròng (USDT) theo giá SOL, chưa trừ lãi vay về sau.',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            const SizedBox(height: AppTokens.space3),
            DcaFigures([
              for (final price in dcaHoldPrices('SOL', dcaPathBasePrice))
                (
                  'Giá ${dcaInput(price)}',
                  switch (dcaHoldNetAssets(last!, price)) {
                    final net? => dcaMoney(net),
                    null => 'Thanh lý',
                  },
                  null,
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

String _times(double? value) =>
    value == null ? dcaUnknown : '${dcaMoney(value)}x';

/// Scrolls sideways inside its own area.
class _MonthTable extends StatefulWidget {
  const _MonthTable({required this.result, required this.extra});
  final DcaResult result;

  /// The touched month when it had no DCA.
  final DcaLiquidation? extra;

  @override
  State<_MonthTable> createState() => _MonthTableState();
}

class _MonthTableState extends State<_MonthTable> {
  final _scroll = ScrollController();

  static const _columns = [
    'Ngày',
    'Giá',
    'Trạng thái',
    'Tài sản ròng',
    'Vốn đã nạp',
    'Lãi/lỗ',
    'ROI',
    'SOL',
    'Giá vốn',
    'Hòa vốn',
    'Ngưỡng trước',
    'Ngưỡng sau',
    'Cách thanh lý',
    'Nợ',
    'Lãi vay',
    'Tài sản / nợ',
    'Đòn bẩy',
  ];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final DcaResult(:months, :liquidation) = widget.result;
    // Lãi/lỗ and ROI have the same sign; a touched month shows neither.
    double? profitAt(int row) =>
        row < months.length && liquidation?.month != row
        ? months[row].profit
        : null;
    final rows = [
      for (final (index, m) in months.indexed)
        [
          dcaDay(m.date),
          dcaMoney(m.price),
          liquidation?.month == index ? 'Thanh lý' : 'Đang giữ',
          dcaMoney(liquidation?.month == index ? null : m.netAssets),
          dcaMoney(m.capital),
          dcaSigned(liquidation?.month == index ? null : m.profit),
          dcaPercent(
            liquidation?.month == index ? null : m.roiPercent,
            signed: true,
          ),
          dcaQuantity(m.quantity),
          dcaMoney(m.entry),
          dcaMoney(m.breakEven),
          dcaMoney(m.thresholdBefore),
          dcaMoney(m.thresholdAfter),
          dcaPercent(m.distancePercent),
          dcaMoney(m.debt),
          dcaMoney(m.interest),
          dcaMoney(m.marginLevel),
          _times(m.leverage),
        ],
      if (widget.extra case final stop?)
        [
          dcaDay(stop.date),
          dcaMoney(stop.price),
          'Thanh lý',
          dcaUnknown,
          dcaMoney(stop.capital),
          for (var i = 5; i < 10; i++) dcaUnknown,
          dcaMoney(stop.threshold),
          for (var i = 11; i < _columns.length; i++) dcaUnknown,
        ],
    ];
    return Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: AppTokens.space3),
        child: DataTable(
          horizontalMargin: 0,
          columnSpacing: AppTokens.space4,
          dataRowMinHeight: 36,
          dataRowMaxHeight: double.infinity,
          dividerThickness: 0.5,
          columns: [
            for (final (index, name) in _columns.indexed)
              DataColumn(
                numeric: index != 0 && index != 2,
                label: Text(
                  name,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
          rows: [
            for (final (index, row) in rows.indexed)
              DataRow(
                cells: [
                  for (final (column, cell) in row.indexed)
                    DataCell(
                      Text(
                        cell,
                        style: TextStyle(
                          fontSize: 13,
                          color: const {5, 6}.contains(column)
                              ? resolvePnlColor(profitAt(index), palette)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

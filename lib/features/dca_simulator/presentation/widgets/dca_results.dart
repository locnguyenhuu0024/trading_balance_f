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

/// One of several options, of which one is chosen.
class DcaChoice extends StatelessWidget {
  const DcaChoice({
    super.key,
    required this.isSelected,
    required this.onTap,
    required this.child,
  });

  final bool isSelected;

  /// Null for an option that cannot be chosen.
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppTokens.space2),
      child: Semantics(
        button: onTap != null,
        enabled: onTap != null,
        selected: isSelected,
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
            borderRadius: BorderRadius.circular(AppTokens.radiusMedium),
            onTap: onTap,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppTokens.space3),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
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
    required this.words,
    required this.guard,
    required this.runs,
    required this.selected,
    required this.onSelected,
  });

  final DcaWords words;
  final DcaGuard guard;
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
          if (guard.handling != DcaHandling.none)
            Text(
              'Đang áp dụng: ${dcaHandlingName(guard.handling)}, '
              'mức an toàn ${dcaInput(guard.levelPercent)}%.',
              style: const TextStyle(fontSize: 12),
            ),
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
    final stop = result.liquidation;
    final last = result.months.lastOrNull;
    final capital = stop == null ? last!.capital : stop.capital;
    final muted = TextStyle(fontSize: 12, color: palette.muted);
    return DcaChoice(
      key: ValueKey('dca-scenario-${scenario.name}'),
      isSelected: scenario == selected,
      onTap: () => onSelected(scenario),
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
              'vốn đã nạp ${dcaMoney(capital)} ${words.quote}',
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
    required this.words,
    required this.guard,
    required this.price,
    required this.runs,
    required this.selected,
    required this.dates,
  });

  final DcaWords words;
  final DcaGuard guard;

  /// Today's price.
  final double price;
  final List<DcaRun> runs;
  final DcaScenario selected;
  final List<DateTime> dates;

  /// Above today for a long; the same steps below it for a short.
  List<double> get _holdPrices => [
    for (final step in dcaHoldPrices(words.coin, price))
      words.isShort
          ? double.parse((price * price / step).toStringAsPrecision(2))
          : step,
  ];

  /// What the way of handling did on this path; null for the usual DCA.
  String? _handled(DcaResult result) {
    if (guard.handling == DcaHandling.none) return null;
    final monthly = [for (final m in result.months) ?m.action];
    final actions = [?result.opening, ...monthly];
    final closed = actions.fold(0.0, (sum, action) => sum + action.closed);
    final added = actions.fold(0.0, (sum, action) => sum + action.added);
    return [
      '${dcaHandlingName(guard.handling)}: '
          '${monthly.isEmpty ? 'không tháng nào cần xử lý' : 'xử lý ${monthly.length} tháng'}.',
      if (result.opening case final opening?)
        'Ngay hôm nay: ${words.action(opening).toLowerCase()} '
            '${opening.closed > 0 ? words.coin : words.quote}.',
      if (closed > 0) 'Tổng đã đóng ${dcaQuantity(closed)} ${words.coin}.',
      if (added > 0) 'Tổng đã nạp thêm ${dcaMoney(added)} ${words.quote}.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final DcaWords(:coin, :quote, :isContract) = words;
    final run = runs.firstWhere((run) => run.scenario == selected);
    final DcaRun(:scenario, :prices, :result) = run;
    final DcaResult(:months, liquidation: stop) = result;
    final last = months.lastOrNull;
    // Without a DCA in the touched month its price is not in [months].
    final extra = stop != null && stop.month == months.length ? stop : null;
    final handled = _handled(result);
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
              'Thanh lý ngày ${dcaDay(stop.date)}: giá ${dcaPrice(stop.price)} '
              'chạm ngưỡng ${dcaPrice(stop.threshold)}. '
              'Đã nạp ${dcaMoney(stop.capital)} $quote; '
              'không xác định được tài sản còn lại.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            )
          else
            DcaFigures([
              ('Tài sản ròng', '${dcaMoney(last!.netAssets)} $quote', null),
              ('Vốn đã nạp', '${dcaMoney(last.capital)} $quote', null),
              (
                'Lãi/lỗ',
                '${dcaSigned(last.profit)} $quote',
                resolvePnlColor(last.profit, palette),
              ),
              (
                'ROI',
                dcaPercent(last.roiPercent, signed: true),
                resolvePnlColor(last.roiPercent, palette),
              ),
              (words.quantity, dcaQuantity(last.quantity), null),
              (words.entry, dcaPrice(last.entry), null),
              (words.breakEven, dcaPrice(last.breakEven), null),
              ('Ngưỡng thanh lý', dcaThreshold(last.thresholdAfter), null),
              ('Còn cách thanh lý', dcaPercent(last.distancePercent), null),
              if (isContract)
                ('Giá trị vị thế', '${dcaMoney(last.marketValue)} $quote', null)
              else
                ('Nợ gồm lãi vay', '${dcaMoney(last.debt)} $quote', null),
              (words.cost, '${dcaMoney(last.interest)} $quote', null),
              if (!isContract)
                ('Tài sản / nợ', dcaMoney(last.marginLevel), null),
              ('Đòn bẩy', _times(last.leverage), null),
            ]),
          if (handled != null) ...[
            const SizedBox(height: AppTokens.space3),
            Text(handled, style: const TextStyle(fontSize: 12)),
          ],
          if (noRoi) ...[
            const SizedBox(height: AppTokens.space2),
            Text(
              words.isPlainLong
                  ? 'Giá trị mua ban đầu không lớn hơn nợ gốc, nên có tháng '
                        'không tính được ROI.'
                  : 'Vốn ban đầu không lớn hơn 0, nên có tháng không tính '
                        'được ROI.',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: AppTokens.space5),
          DcaLineChart(
            title: 'Giá $coin giả định của 5 kịch bản ($quote)',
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
                'Biểu đồ giá $coin. Kịch bản ${scenario.letter} từ '
                '${dcaPrice(prices.first)} đến ${dcaPrice(prices.last)}, '
                'thấp nhất ${dcaPrice(prices.reduce(math.min))}, '
                'cao nhất ${dcaPrice(prices.reduce(math.max))}.',
          ),
          const SizedBox(height: AppTokens.space5),
          DcaLineChart(
            title:
                'Giá, ${words.entry.toLowerCase()} và ngưỡng thanh lý ($quote)',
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
                  name: words.entry,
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
                      '${dcaPrice(last!.price)}, ${words.entry.toLowerCase()} '
                      '${dcaPrice(last.entry)}, ngưỡng '
                      '${dcaPrice(last.thresholdAfter)}.'
                : 'Biểu đồ giá và ngưỡng thanh lý. Giá chạm ngưỡng ở '
                      '${dcaMonthName(stop.date)}.',
          ),
          if (last?.capital != null) ...[
            const SizedBox(height: AppTokens.space5),
            DcaLineChart(
              title: 'Vốn đã nạp và tài sản ròng ($quote)',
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
          _MonthTable(
            words: words,
            showsActions: guard.handling != DcaHandling.none,
            result: result,
            extra: extra,
          ),
          if (stop == null) ...[
            const SizedBox(height: AppTokens.space5),
            const DcaHeading('Nếu giữ nguyên sau lần DCA cuối'),
            const SizedBox(height: AppTokens.space1),
            Text(
              'Tài sản ròng ($quote) theo giá $coin, chưa trừ '
              '${words.cost.toLowerCase()} về sau.',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            const SizedBox(height: AppTokens.space3),
            DcaFigures([
              for (final price in _holdPrices)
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
  const _MonthTable({
    required this.words,
    required this.showsActions,
    required this.result,
    required this.extra,
  });
  final DcaWords words;
  final bool showsActions;
  final DcaResult result;

  /// The touched month when it had no DCA.
  final DcaLiquidation? extra;

  @override
  State<_MonthTable> createState() => _MonthTableState();
}

class _MonthTableState extends State<_MonthTable> {
  final _scroll = ScrollController();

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
    final words = widget.words;
    final stop = widget.extra;
    // A column: its name, a month, and the touched month without a DCA.
    final columns = <(String, String Function(int, DcaMonth), String)>[
      ('Ngày', (_, m) => dcaDay(m.date), stop == null ? '' : dcaDay(stop.date)),
      ('Giá', (_, m) => dcaPrice(m.price), dcaPrice(stop?.price)),
      (
        'Trạng thái',
        (row, _) => liquidation?.month == row ? 'Thanh lý' : 'Đang giữ',
        'Thanh lý',
      ),
      if (widget.showsActions)
        (
          'Xử lý',
          (_, m) => m.action == null ? 'DCA' : words.action(m.action!),
          dcaUnknown,
        ),
      (
        'Tài sản ròng',
        (row, m) => dcaMoney(liquidation?.month == row ? null : m.netAssets),
        dcaUnknown,
      ),
      ('Vốn đã nạp', (_, m) => dcaMoney(m.capital), dcaMoney(stop?.capital)),
      ('Lãi/lỗ', (row, _) => dcaSigned(profitAt(row)), dcaUnknown),
      (
        'ROI',
        (row, m) => dcaPercent(
          liquidation?.month == row ? null : m.roiPercent,
          signed: true,
        ),
        dcaUnknown,
      ),
      (words.coin, (_, m) => dcaQuantity(m.quantity), dcaUnknown),
      (words.entry, (_, m) => dcaPrice(m.entry), dcaUnknown),
      ('Hòa vốn', (_, m) => dcaPrice(m.breakEven), dcaUnknown),
      (
        'Ngưỡng trước',
        (_, m) => dcaThreshold(m.thresholdBefore),
        dcaPrice(stop?.threshold),
      ),
      ('Ngưỡng sau', (_, m) => dcaThreshold(m.thresholdAfter), dcaUnknown),
      ('Cách thanh lý', (_, m) => dcaPercent(m.distancePercent), dcaUnknown),
      if (words.isContract)
        ('Giá trị vị thế', (_, m) => dcaMoney(m.marketValue), dcaUnknown)
      else
        ('Nợ', (_, m) => dcaMoney(m.debt), dcaUnknown),
      (words.cost, (_, m) => dcaMoney(m.interest), dcaUnknown),
      if (!words.isContract)
        ('Tài sản / nợ', (_, m) => dcaMoney(m.marginLevel), dcaUnknown),
      ('Đòn bẩy', (_, m) => _times(m.leverage), dcaUnknown),
    ];
    final rows = [
      for (final (index, month) in months.indexed)
        [for (final (_, cell, _) in columns) cell(index, month)],
      if (stop != null) [for (final (_, _, cell) in columns) cell],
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
            for (final (name, _, _) in columns)
              DataColumn(
                numeric: !const {'Ngày', 'Trạng thái', 'Xử lý'}.contains(name),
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
                          color:
                              const {
                                'Lãi/lỗ',
                                'ROI',
                              }.contains(columns[column].$1)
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

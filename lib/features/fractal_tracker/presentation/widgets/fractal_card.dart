import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/formatting/adaptive_number_format.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_motion.dart';
import '../../data/fractal_model.dart';
import '../providers/fractal_controller.dart';
import '../providers/fractal_provider.dart';
import 'fractal_chart.dart';

String _price(double? value) =>
    value == null ? '--' : formatAdaptiveNumber(value.toString());

/// One timeframe: its period, prices, charts and progress.
class FractalCard extends StatelessWidget {
  const FractalCard({
    super.key,
    required this.frame,
    required this.now,
    required this.onRetry,
  });

  final FractalFrameView frame;
  final DateTime now;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final data = frame.data;
    return Container(
      margin: const EdgeInsets.only(bottom: AppTokens.space4),
      padding: const EdgeInsets.all(AppTokens.space3),
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(AppTokens.radiusLarge),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(frame: frame),
          const SizedBox(height: AppTokens.space2),
          if (data != null && !data.isEmpty) ...[
            if (frame.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.space2),
                child: Text(
                  'Chưa cập nhật được nến, đang thử lại',
                  style: TextStyle(color: palette.warning, fontSize: 12),
                ),
              ),
            _Metrics(data: data),
            const SizedBox(height: AppTokens.space4),
            _Quarters(data: data),
            if (data.subCandles.isNotEmpty) _SubCandles(data: data),
          ] else if (data != null)
            _EmptyPeriod(frame: frame)
          else if (frame.error != null)
            _LoadError(onRetry: onRetry)
          else
            const SizedBox(
              height: 140,
              child: IgnorePointer(
                child: AppSkeleton(
                  itemCount: 1,
                  itemHeight: 96,
                  caption: 'Đang tải dữ liệu fractal…',
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          const SizedBox(height: AppTokens.space4),
          _Progress(bounds: frame.bounds, now: now),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.frame});

  final FractalFrameView frame;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final price = frame.data?.currentPrice;
    final title = switch (frame.timeframe) {
      'M1' || 'Y1' => _PeriodPicker(isYear: frame.timeframe == 'Y1'),
      _ => Text(
        'Khung ${frame.timeframe}',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 16,
          color: palette.ink,
        ),
      ),
    };
    final change = frame.data?.changePercent;
    final priceText = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (price != null && !frame.bounds.isCurrentPeriod)
          Text(
            'Đóng cửa ',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
        Text(
          price == null ? '--' : '\$${_price(price)}',
          style: TextStyle(
            color: palette.ink,
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (change != null)
          Padding(
            padding: const EdgeInsets.only(left: AppTokens.space2),
            child: _Change(percent: change),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 420
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                Align(alignment: Alignment.centerRight, child: priceText),
              ],
            )
          : Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: AppTokens.space3),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.55,
                  ),
                  child: priceText,
                ),
              ],
            ),
    );
  }
}

/// Change since the open of the period. The sign and the arrow carry the
/// direction, because the palette is monochrome.
class _Change extends StatelessWidget {
  const _Change({required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final amount = percent.abs().toStringAsFixed(2);
    // A change that rounds to zero has no direction.
    final direction = double.parse(amount) == 0 ? 0 : percent.sign.toInt();
    final (sign, word, color) = switch (direction) {
      1 => ('+', 'Tăng', palette.positive),
      -1 => ('-', 'Giảm', palette.negative),
      _ => ('', 'Thay đổi', palette.muted),
    };
    return Semantics(
      label: '$word $amount% so với giá mở cửa',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (direction != 0)
            Icon(
              direction > 0 ? Icons.arrow_drop_up : Icons.arrow_drop_down,
              size: 20,
              color: color,
            ),
          Text(
            '$sign$amount%',
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

/// The month or year that is running now.
DateTime _currentPeriod(WidgetRef ref) =>
    ref.read(fractalClockProvider)().toUtc();

class _PeriodPicker extends ConsumerWidget {
  const _PeriodPicker({required this.isYear});

  final bool isYear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    final month = ref.watch(selectedMonthProvider);
    final year = ref.watch(selectedYearProvider);
    final now = _currentPeriod(ref);
    final canGoForward = isYear
        ? year < now.year
        : month.isBefore(DateTime(now.year, now.month));
    void move(int step) {
      if (isYear) {
        ref.read(selectedYearProvider.notifier).state = year + step;
      } else {
        ref.read(selectedMonthProvider.notifier).state = DateTime(
          month.year,
          month.month + step,
        );
      }
    }

    final unit = isYear ? 'Năm' : 'Tháng';
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left, size: 26),
          color: palette.ink,
          tooltip: '$unit trước',
          onPressed: () => move(-1),
        ),
        Expanded(
          child: Text(
            isYear ? 'Năm $year' : 'Tháng ${month.month}/${month.year}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: palette.ink,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right, size: 26),
          color: palette.ink,
          tooltip: '$unit sau',
          onPressed: canGoForward ? () => move(1) : null,
        ),
      ],
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics({required this.data});

  final FractalData data;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final style = TextStyle(
      color: palette.muted,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    final highStyle = style.copyWith(color: palette.warning);
    final open = _price(data.openPrice);
    final high = '🔥 ${_price(data.high)}';
    final low = '💧 ${_price(data.low)}';
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 420) {
          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppTokens.space3,
            runSpacing: AppTokens.space2,
            children: [
              Text('Mở: $open', style: style),
              Text(high, style: highStyle),
              Text(low, style: style),
            ],
          );
        }
        return Column(
          children: [
            for (final (label, value, valueStyle) in [
              ('Mở', open, style),
              ('Cao nhất', high, highStyle),
              ('Thấp nhất', low, style),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppTokens.space1 / 2,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: constraints.maxWidth * 0.48,
                      child: Text(label, style: style),
                    ),
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: valueStyle,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Quarters extends StatelessWidget {
  const _Quarters({required this.data});

  final FractalData data;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(
        label: 'Vạch giá mở cửa ${_price(data.openPrice)}',
        // The blocks below already describe each quarter's candle.
        excludeSemantics: true,
        child: FractalChart(
          slots: [
            for (final quarter in data.quarters)
              quarter.isEmpty
                  ? null
                  : ChartCandle(
                      label: quarter.name,
                      open: quarter.open!,
                      high: quarter.high!,
                      low: quarter.low!,
                      close: quarter.close!,
                    ),
          ],
          low: data.low!,
          high: data.high!,
          openPrice: data.openPrice!,
          height: 60,
          bodyWidth: 8,
          lineLabel: 'Mở',
        ),
      ),
      const SizedBox(height: AppTokens.space2),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final quarter in data.quarters)
            Expanded(
              child: _QuarterBlock(
                quarter: quarter,
                timeframe: data.timeframeLabel,
              ),
            ),
        ],
      ),
    ],
  );
}

class _QuarterBlock extends StatelessWidget {
  const _QuarterBlock({required this.quarter, required this.timeframe});

  final QuarterData quarter;
  final String timeframe;

  String get _times {
    final start = quarter.startTime;
    final end = quarter.endTime;
    if (start == null || end == null) return '';
    if (timeframe == 'Y1') {
      final format = DateFormat('dd/MM');
      final lastDay = end.subtract(const Duration(days: 1));
      return '${format.format(start)} – ${format.format(lastDay)}';
    }
    final format = DateFormat(timeframe == 'D1' ? 'HH:mm' : 'dd/MM HH:mm');
    return '${format.format(start)} – ${format.format(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isEmpty = quarter.isEmpty;
    final isGreen = quarter.isGreen;
    final direction = isGreen ? palette.positive : palette.negative;
    final textColor = isEmpty ? palette.muted : direction;
    return Column(
      children: [
        Semantics(
          label: isEmpty
              ? '${quarter.name}: không có dữ liệu nến'
              : '${quarter.name}: ${isGreen ? 'tăng, nến rỗng' : 'giảm, nến đặc'}',
          child: Container(
            margin: const EdgeInsets.symmetric(
              horizontal: AppTokens.space1 / 2,
            ),
            height: 36,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.space1),
            decoration: BoxDecoration(
              color: isEmpty
                  ? palette.surface
                  : direction.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppTokens.radiusSmall),
              border: isEmpty
                  ? null
                  : Border.all(color: direction.withValues(alpha: 0.5)),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isEmpty) ...[
                      Icon(
                        isGreen ? Icons.trending_up : Icons.trending_down,
                        size: 12,
                        color: textColor,
                      ),
                      const SizedBox(width: AppTokens.space1 / 2),
                    ],
                    Flexible(
                      child: Text(
                        quarter.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                if (quarter.hasAbsoluteHigh)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: Icon(
                      Icons.local_fire_department_outlined,
                      size: 10,
                      color: palette.warning,
                    ),
                  ),
                if (quarter.hasAbsoluteLow)
                  Positioned(
                    bottom: 2,
                    right: 2,
                    child: Icon(
                      Icons.water_drop_outlined,
                      size: 10,
                      color: palette.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppTokens.space2),
        Text(
          _times,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10,
            color: palette.muted,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}

class _SubCandles extends StatelessWidget {
  const _SubCandles({required this.data});

  final FractalData data;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isMonth = data.timeframeLabel == 'M1';
    final labels = [for (final candle in data.subCandles) candle.label];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 24, color: palette.border),
        Text(
          isMonth ? 'Diễn biến từng ngày' : 'Diễn biến từng tháng',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: AppTokens.space3),
        FractalChart(
          slots: [
            for (final candle in data.subCandles)
              ChartCandle(
                label: '${isMonth ? 'Ngày' : 'Tháng'} ${candle.label}',
                open: candle.open,
                high: candle.high,
                low: candle.low,
                close: candle.close,
              ),
          ],
          low: data.low!,
          high: data.high!,
          openPrice: data.openPrice!,
          height: 45,
          bodyWidth: 4,
          slotLabels: isMonth ? fractalDayLabels(labels) : labels,
        ),
      ],
    );
  }
}

class _EmptyPeriod extends ConsumerWidget {
  const _EmptyPeriod({required this.frame});

  final FractalFrameView frame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    final isYear = frame.timeframe == 'Y1';
    final canReturn =
        (isYear || frame.timeframe == 'M1') && !frame.bounds.isCurrentPeriod;
    return Column(
      children: [
        const SizedBox(height: AppTokens.space3),
        Text(
          'Không có nến trong kỳ này',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.muted),
        ),
        if (canReturn)
          TextButton(
            onPressed: () {
              final now = _currentPeriod(ref);
              if (isYear) {
                ref.read(selectedYearProvider.notifier).state = now.year;
              } else {
                ref.read(selectedMonthProvider.notifier).state = DateTime(
                  now.year,
                  now.month,
                );
              }
            },
            child: const Text('Về hiện tại'),
          ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: AppTokens.space3),
      Text(
        'Lỗi tải dữ liệu',
        style: TextStyle(color: AppPalette.of(context).ink),
      ),
      TextButton(onPressed: onRetry, child: const Text('Thử lại')),
    ],
  );
}

class _Progress extends StatelessWidget {
  const _Progress({required this.bounds, required this.now});

  final FractalPeriodBounds bounds;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final progress =
        ((now.millisecondsSinceEpoch - bounds.startMs) /
                (bounds.endMs - bounds.startMs))
            .clamp(0.0, 1.0);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Tiến trình thời gian:',
                style: TextStyle(
                  fontSize: 12,
                  color: palette.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.space2),
            Text(
              '${(progress * 100).toStringAsFixed(1)}%',
              style: TextStyle(
                fontSize: 12,
                color: palette.ink,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.space2),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.radiusSmall),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: palette.border,
            valueColor: AlwaysStoppedAnimation<Color>(palette.ink),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pnl_color.dart';
import '../../domain/dca_calculator.dart';
import '../../domain/dca_models.dart';
import '../../domain/dca_scenarios.dart';
import 'dca_format.dart';
import 'dca_inputs.dart';
import 'dca_results.dart';

/// How far the position is from liquidation today, and what would bring it to
/// the level the user has set.
class DcaTodayCard extends StatelessWidget {
  const DcaTodayCard({
    super.key,
    required this.words,
    required this.inputs,
    required this.isCross,
  });

  final DcaWords words;
  final DcaInputs inputs;
  final bool isCross;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final DcaWords(:coin, :quote, :isShort) = words;
    final need = dcaNeed(inputs);
    final level = '${dcaInput(inputs.guard.levelPercent)}%';
    final hasThreshold = need.levelPrice > 0;
    final coins = dcaRoundUp(need.coins);
    // Closing nearly all of it is no way to keep it.
    final canReduce = need.coins < inputs.quantity * 0.99;
    final muted = TextStyle(color: palette.muted, fontSize: 12);
    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DcaHeading('Hôm nay cần làm gì để đạt mức an toàn'),
          const SizedBox(height: AppTokens.space3),
          DcaFigures([
            (
              'Còn cách thanh lý',
              hasThreshold ? dcaPercent(need.distancePercent) : 'Không có',
              null,
            ),
            ('Mức an toàn bạn đặt', level, null),
          ]),
          const SizedBox(height: AppTokens.space3),
          if (!hasThreshold)
            const Text('Vị thế này hiện không có giá thanh lý.')
          else if (need.isSafe)
            Text(
              'Đang ở trên mức an toàn. Giá ${isShort ? 'lên' : 'về'} '
              '${dcaPrice(need.levelPrice)} thì còn đúng $level.',
            )
          else ...[
            if (need.distancePercent <= 0)
              const Text(
                'Giá hôm nay đã chạm ngưỡng thanh lý theo phép tính này.',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            Text(
              canReduce
                  ? 'Để về mức $level, một trong hai:'
                  : 'Để về mức $level:',
            ),
            const SizedBox(height: AppTokens.space2),
            DcaFigures([
              (
                words.protection,
                '${dcaMoney(dcaRoundUp(need.money, isMoney: true))} $quote',
                null,
              ),
              if (canReduce)
                (
                  'Hoặc đóng bớt',
                  '${dcaQuantity(coins)} $coin '
                      '(≈ ${dcaMoney(coins * inputs.price)} $quote)',
                  null,
                ),
            ]),
          ],
          const SizedBox(height: AppTokens.space3),
          Text(
            [
              if (isCross)
                'Với vị thế Cross, số này chỉ gần đúng vì phần còn lại của '
                    'tài khoản được giữ ở giá hôm nay.',
              'Chưa tính phí giao dịch. Đây là phép tính theo mức bạn đặt, '
                  'không phải lời khuyên; app không đặt lệnh.',
            ].join(' '),
            style: muted,
          ),
        ],
      ),
    );
  }
}

/// The ways of handling, each with its end on all five paths.
class DcaProtectionCard extends StatelessWidget {
  const DcaProtectionCard({
    super.key,
    required this.revision,
    required this.words,
    required this.guard,
    required this.results,
    required this.onChanged,
  });

  /// A new one drops text that is not a valid value.
  final Object revision;
  final DcaWords words;
  final DcaGuard guard;
  final Map<DcaHandling, Map<DcaScenario, DcaResult>> results;
  final ValueChanged<DcaGuard> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final muted = TextStyle(color: palette.muted, fontSize: 12);
    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DcaHeading('Xử lý khi gần thanh lý'),
          const SizedBox(height: AppTokens.space1),
          Text(
            'Áp dụng vào tháng mà DCA như thường lệ sẽ làm khoảng cách tới giá '
            'thanh lý xuống dưới mức an toàn. "Giảm vị thế" và "Nạp thêm '
            'tiền" còn áp dụng ngay hôm nay nếu cần.',
            style: muted,
          ),
          const SizedBox(height: AppTokens.space4),
          KeyedSubtree(
            key: ValueKey(revision),
            child: DcaFieldGrid([
              DcaNumberField(
                key: const Key('dca-level'),
                label: 'Mức an toàn (%)',
                field: DcaField.level,
                value: guard.levelPercent,
                onChanged: (v) => onChanged(guard.copyWith(levelPercent: v)),
              ),
              DcaNumberField(
                key: const Key('dca-reserve'),
                label: 'Dự phòng (${words.quote})',
                field: DcaField.reserve,
                value: guard.reserve,
                onChanged: (v) => onChanged(guard.copyWith(reserve: v)),
              ),
            ]),
          ),
          const SizedBox(height: AppTokens.space2),
          Text('ROI sau 12 tháng; × là tháng bị thanh lý.', style: muted),
          for (final MapEntry(key: handling, value: paths) in results.entries)
            DcaChoice(
              key: ValueKey('dca-handling-${handling.name}'),
              isSelected: handling == guard.handling,
              onTap: () => onChanged(guard.copyWith(handling: handling)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dcaHandlingName(handling),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(words.handling(handling), style: muted),
                  const SizedBox(height: AppTokens.space2),
                  DcaFieldGrid(minWidth: 52, maxColumns: 5, [
                    for (final MapEntry(key: scenario, value: result)
                        in paths.entries)
                      _end(scenario, result, palette),
                  ]),
                ],
              ),
            ),
          const SizedBox(height: AppTokens.space3),
          Text(
            'Giá chỉ được xét mỗi tháng một lần: giá sập giữa tháng có thể '
            'thanh lý vị thế trước khi kịp xử lý.',
            style: muted,
          ),
        ],
      ),
    );
  }

  Widget _end(DcaScenario scenario, DcaResult result, AppPalette palette) {
    final stop = result.liquidation;
    final roi = stop == null ? result.months.last.roiPercent : null;
    return Semantics(
      label:
          'Kịch bản ${scenario.letter}: '
          '${stop == null ? 'ROI ${dcaPercent(roi, signed: true)}' : 'thanh lý ${dcaMonthName(stop.date)}'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            scenario.letter,
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
          Text(
            stop != null ? '× T${stop.date.month}' : dcaRoi(roi),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: resolvePnlColor(roi, palette),
            ),
          ),
        ],
      ),
    );
  }
}

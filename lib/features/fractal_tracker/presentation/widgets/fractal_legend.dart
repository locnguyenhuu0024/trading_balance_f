import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

class FractalLegend extends StatelessWidget {
  const FractalLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final style = TextStyle(color: palette.muted, fontSize: 12);
    Widget candle({required bool rising}) => Container(
      width: 10,
      height: 16,
      decoration: BoxDecoration(
        color: rising ? null : palette.negative,
        border: rising ? Border.all(color: palette.positive, width: 1.5) : null,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'HƯỚNG DẪN XEM:',
          style: style.copyWith(fontWeight: FontWeight.bold),
        ),
        for (final (symbol, text) in [
          (candle(rising: true), 'Tăng: nến rỗng'),
          (candle(rising: false), 'Giảm: nến đặc'),
          (
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 3; i++)
                  Container(width: 5, height: 1, color: palette.ink),
              ],
            ),
            'Vạch ngang nét đứt: giá mở cửa của cả khung',
          ),
          (
            Icon(
              Icons.local_fire_department_outlined,
              size: 20,
              color: palette.warning,
            ),
            'Cực đại (Đỉnh cao nhất của khung)',
          ),
          (
            Icon(Icons.water_drop_outlined, size: 20, color: palette.muted),
            'Cực tiểu (Đáy thấp nhất của khung)',
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(top: AppTokens.space2),
            child: Row(
              children: [
                SizedBox(width: 24, child: Center(child: symbol)),
                const SizedBox(width: AppTokens.space2),
                Expanded(child: Text(text, style: style)),
              ],
            ),
          ),
        const SizedBox(height: AppTokens.space2),
        Text(
          'Số % cạnh giá: mức tăng giảm so với giá mở cửa của khung.',
          style: style,
        ),
        const SizedBox(height: AppTokens.space2),
        Text(
          'Biểu đồ nến dọc thể hiện độ dài ngắn (biên độ giá) của từng phân đoạn thời gian nhỏ.',
          style: style,
        ),
      ],
    );
  }
}

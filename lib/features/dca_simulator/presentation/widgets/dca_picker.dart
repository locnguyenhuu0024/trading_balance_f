import 'package:flutter/material.dart';

import '../../../../core/exchange/exchange_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pnl_color.dart';
import '../../data/dca_holdings.dart';
import '../../domain/dca_models.dart';
import '../providers/dca_holdings_provider.dart';
import 'dca_format.dart';
import 'dca_results.dart';

String dcaExchangeName(ExchangeId exchange) => switch (exchange) {
  ExchangeId.okx => 'OKX',
  ExchangeId.binance => 'Binance',
};

DcaWords dcaWordsOf(DcaHolding holding) => DcaWords(
  coin: holding.position?.coin ?? holding.pair.split('/').first,
  quote: holding.pair.split('/').last,
  kind: holding.position?.kind ?? DcaKind.margin,
  isShort: holding.isShort,
);

String _product(DcaProduct product) => switch (product) {
  DcaProduct.isolatedMargin => 'Margin Isolated',
  DcaProduct.crossMargin => 'Margin Cross',
  DcaProduct.isolatedFutures => 'Futures Isolated',
  DcaProduct.crossFutures => 'Futures Cross',
  DcaProduct.option => 'Quyền chọn',
};

String _reason(DcaUnusable reason) => switch (reason) {
  DcaUnusable.coinMargined => 'Chưa mô phỏng được hợp đồng ký quỹ bằng coin.',
  DcaUnusable.option => 'Chưa mô phỏng được quyền chọn.',
  DcaUnusable.coinQuoted =>
    'Chỉ mô phỏng được cặp tính bằng USDT, USDC hoặc stablecoin USD khác.',
  DcaUnusable.mismatch =>
    'Số liệu không khớp với giá trị sàn trả về nên không dùng để tính.',
  DcaUnusable.incomplete => 'Sàn trả về thiếu số liệu để tính.',
};

String dcaUnreadText(DcaUnread unread) {
  final exchange = dcaExchangeName(unread.exchange);
  final part = switch (unread.area) {
    DcaArea.all => 'vị thế $exchange',
    DcaArea.margin => '$exchange Margin',
    DcaArea.isolatedMargin => '$exchange Isolated Margin',
    DcaArea.crossMargin => '$exchange Cross Margin',
    DcaArea.futures => '$exchange Futures',
  };
  return switch (unread.kind) {
    ExchangeFailureKind.unavailableOnPlatform =>
      'Bản web này không đọc được $part. Hãy mở mô phỏng trên ứng dụng.',
    ExchangeFailureKind.credential =>
      'Không đọc được $part. Cần kiểm tra lại kết nối $exchange.',
    _ => 'Không đọc được $part.',
  };
}

/// All open positions by exchange; a tap chooses the one to simulate.
class DcaPicker extends StatefulWidget {
  const DcaPicker({
    super.key,
    required this.holdings,
    required this.unread,
    required this.selectedId,
    required this.onSelected,
  });

  final List<DcaHolding> holdings;
  final List<DcaUnread> unread;
  final String? selectedId;
  final ValueChanged<DcaHolding> onSelected;

  @override
  State<DcaPicker> createState() => _DcaPickerState();
}

class _DcaPickerState extends State<DcaPicker> {
  /// Rows of one exchange before the list is opened.
  static const _short = 4;
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final holdings = widget.holdings;
    final groups = [
      for (final exchange in {for (final h in holdings) h.exchange})
        (exchange, holdings.where((h) => h.exchange == exchange).toList()),
    ];
    final canOpen = groups.any((group) => group.$2.length > _short);
    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DcaHeading('Chọn vị thế để mô phỏng'),
          for (final (exchange, items) in groups) ...[
            const SizedBox(height: AppTokens.space3),
            Text(
              '${dcaExchangeName(exchange)} · ${items.length} vị thế',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            for (final (index, holding) in items.indexed)
              if (_isOpen || index < _short || holding.id == widget.selectedId)
                _row(holding, palette),
          ],
          if (canOpen)
            TextButton(
              key: const Key('dca-all-positions'),
              onPressed: () => setState(() => _isOpen = !_isOpen),
              child: Text(
                _isOpen ? 'Thu gọn' : 'Xem tất cả ${holdings.length} vị thế',
              ),
            ),
          for (final unread in widget.unread)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.space3),
              child: Text(
                dcaUnreadText(unread),
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(DcaHolding holding, AppPalette palette) {
    final position = holding.position;
    final isSelected = holding.id == widget.selectedId;
    final muted = TextStyle(fontSize: 12, color: palette.muted);
    final words = dcaWordsOf(holding);
    return Padding(
      padding: const EdgeInsets.only(top: AppTokens.space2),
      child: Semantics(
        button: position != null,
        enabled: position != null,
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
            key: ValueKey('dca-holding-${holding.id}'),
            borderRadius: BorderRadius.circular(AppTokens.radiusMedium),
            onTap: position == null ? null : () => widget.onSelected(holding),
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.space3),
              child: Row(
                children: [
                  Icon(
                    position == null
                        ? Icons.block
                        : isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 20,
                    color: isSelected ? palette.ink : palette.muted,
                  ),
                  const SizedBox(width: AppTokens.space3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${holding.pair} · ${words.side}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: position == null ? palette.muted : null,
                          ),
                        ),
                        const SizedBox(height: AppTokens.space1),
                        if (position == null)
                          Text(
                            '${_product(holding.product)}. '
                            '${_reason(holding.reason!)}',
                            style: muted,
                          )
                        else
                          Wrap(
                            spacing: AppTokens.space3,
                            children: [
                              Text(_product(holding.product), style: muted),
                              Text(
                                '${dcaMoney(position.value)} ${words.quote}',
                                style: muted.copyWith(color: palette.ink),
                              ),
                              if (position.profit case final profit?)
                                Text(
                                  'Lãi/lỗ ${dcaSigned(profit)}',
                                  style: muted.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: resolvePnlColor(profit, palette),
                                  ),
                                ),
                              Text(
                                position.threshold > 0
                                    ? 'Cách thanh lý '
                                          '${dcaPercent(position.distancePercent)}'
                                    : 'Không có giá thanh lý',
                                style: muted,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

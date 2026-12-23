import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/responsive_form_content.dart';

const _commonCoins = [
  'BTC',
  'ETH',
  'SOL',
  'BNB',
  'XRP',
  'SUI',
  'PEPE',
  'DOGE',
  'LINK',
];

/// Pops with the chosen coin in upper case, or with null when cancelled.
class CoinSelectorDialog extends StatefulWidget {
  const CoinSelectorDialog({super.key, required this.currentCoin});

  final String currentCoin;

  @override
  State<CoinSelectorDialog> createState() => _CoinSelectorDialogState();
}

class _CoinSelectorDialogState extends State<CoinSelectorDialog> {
  late final _controller = TextEditingController(text: widget.currentCoin);

  void _submit() {
    final coin = _controller.text.trim().toUpperCase();
    Navigator.pop(context, coin.isEmpty ? null : coin);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AlertDialog(
      backgroundColor: palette.raised,
      title: Text(
        'Chọn Coin',
        style: TextStyle(
          color: palette.ink,
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      ),
      content: SingleChildScrollView(
        child: ResponsiveFormContent(
          maxWidth: 560,
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                onSubmitted: (_) => _submit(),
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                style: TextStyle(
                  color: palette.ink,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  labelText: 'Coin',
                  hintText: 'Nhập mã (VD: APT, ARB...)',
                  hintStyle: TextStyle(color: palette.muted),
                  suffixText: '-USDT',
                  suffixStyle: TextStyle(color: palette.muted),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: palette.ink),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.space5),
              Text(
                'Gợi ý nhanh:',
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
              const SizedBox(height: AppTokens.space2),
              Wrap(
                spacing: AppTokens.space2,
                runSpacing: AppTokens.space2,
                children: _commonCoins.map((coin) {
                  return InkWell(
                    onTap: () {
                      Navigator.pop(context, coin);
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.space3,
                        vertical: AppTokens.space2,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusSmall,
                        ),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        coin,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Huỷ', style: TextStyle(color: palette.ink)),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: palette.ink,
            foregroundColor: palette.onStrong,
          ),
          child: const Text(
            'Đồng ý',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}

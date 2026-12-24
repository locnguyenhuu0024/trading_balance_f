import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/dca_position_source.dart';
import '../../domain/dca_models.dart';
import '../../domain/dca_scenarios.dart';
import 'dca_format.dart';

/// The position, the monthly terms and the twelve prices, all changeable.
class DcaInputsPanel extends StatelessWidget {
  const DcaInputsPanel({
    super.key,
    required this.revision,
    required this.words,
    required this.position,
    required this.showsCollateral,
    required this.terms,
    required this.scenario,
    required this.dates,
    required this.prices,
    required this.onPosition,
    required this.onTerms,
    required this.onPrice,
    required this.onReset,
  });

  /// A new one drops text that is not a valid value.
  final Object revision;
  final DcaWords words;
  final DcaPosition position;

  /// Margin: whether more than the coin and the loan is in play.
  final bool showsCollateral;
  final DcaTerms terms;
  final DcaScenario scenario;
  final List<DateTime> dates;
  final List<double> prices;
  final ValueChanged<DcaPosition> onPosition;
  final ValueChanged<DcaTerms> onTerms;
  final void Function(int month, double price) onPrice;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final typed = terms.pricesOf(words.coin)[scenario] ?? const {};
    final DcaWords(:coin, :quote, :isContract, :isShort) = words;
    return KeyedSubtree(
      key: ValueKey(revision),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading('Mỗi tháng, ngày 15'),
          if (!words.isPlainLong) ...[
            Text(
              'Nạp tiền tự có làm ký quỹ, rồi '
              '${isShort ? 'bán khống' : 'mua'} thêm bằng tổng hai khoản.',
              style: TextStyle(
                color: AppPalette.of(context).muted,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: AppTokens.space3),
          ],
          DcaFieldGrid([
            DcaNumberField(
              key: const Key('dca-cash'),
              label: 'Tiền tự có ($quote)',
              field: DcaField.cash,
              value: terms.cash,
              onChanged: (v) => onTerms(terms.copyWith(cash: v)),
            ),
            DcaNumberField(
              key: const Key('dca-loan'),
              label: words.added,
              field: DcaField.loan,
              value: terms.loan,
              onChanged: (v) => onTerms(terms.copyWith(loan: v)),
            ),
            DcaNumberField(
              key: const Key('dca-rate'),
              label: words.rate,
              field: DcaField.ratePercent,
              value: terms.rateOf(words.kind, isShort: isShort),
              onChanged: (v) =>
                  onTerms(terms.withRate(words.kind, v, isShort: isShort)),
            ),
          ]),
          _heading('Giá $coin của kịch bản ${scenario.letter}'),
          DcaFieldGrid([
            for (final (month, price) in prices.indexed)
              DcaNumberField(
                key: ValueKey('dca-price-${scenario.name}-$month'),
                label: dcaMonthName(dates[month]),
                field: DcaField.price,
                value: price,
                note: typed.containsKey(month) ? 'Bạn nhập' : null,
                onChanged: (v) => onPrice(month, v),
              ),
          ], minWidth: 112),
          _heading('Thử với vị thế khác'),
          DcaFieldGrid([
            DcaNumberField(
              key: const Key('dca-quantity'),
              label: 'Số $coin',
              field: DcaField.quantity,
              value: position.quantity,
              onChanged: (v) => onPosition(position.copyWith(quantity: v)),
            ),
            DcaNumberField(
              key: const Key('dca-entry'),
              label: '${words.entry} ($quote)',
              field: DcaField.entry,
              value: position.entry,
              onChanged: (v) => onPosition(position.copyWith(entry: v)),
            ),
            if (isContract || showsCollateral)
              DcaNumberField(
                key: const Key('dca-collateral'),
                label: isContract
                    ? 'Ký quỹ ($quote)'
                    : isShort
                    ? 'Tiền đang giữ ($quote)'
                    : 'Tài sản khác ($quote)',
                field: DcaField.principal,
                value: position.otherAssets,
                onChanged: (v) => onPosition(position.copyWith(otherAssets: v)),
              ),
            if (isContract)
              DcaNumberField(
                key: const Key('dca-maintenance'),
                label: 'Ký quỹ duy trì (%)',
                field: DcaField.ratePercent,
                max: 50,
                value: position.maintenance * 100,
                onChanged: (v) =>
                    onPosition(position.copyWith(maintenance: v / 100)),
              )
            else ...[
              DcaNumberField(
                key: const Key('dca-principal'),
                label: isShort ? 'Nợ tiền ($quote)' : 'Nợ gốc ($quote)',
                field: DcaField.principal,
                value: position.principal,
                onChanged: (v) => onPosition(position.copyWith(principal: v)),
              ),
              DcaNumberField(
                key: const Key('dca-interest'),
                label: 'Lãi đã tính ($quote)',
                field: DcaField.interest,
                value: position.interest,
                onChanged: (v) => onPosition(position.copyWith(interest: v)),
              ),
              DcaNumberField(
                key: const Key('dca-ratio'),
                label: 'Tỷ lệ thanh lý',
                field: DcaField.ratio,
                value: position.ratio,
                onChanged: (v) => onPosition(position.copyWith(ratio: v)),
              ),
            ],
          ]),
          const SizedBox(height: AppTokens.space3),
          OutlinedButton(
            key: const Key('dca-reset'),
            onPressed: onReset,
            child: const Text('Về mặc định'),
          ),
        ],
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(
      top: AppTokens.space4,
      bottom: AppTokens.space3,
    ),
    child: Semantics(
      header: true,
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
    ),
  );
}

/// As many equal columns as fit; one with large text on a narrow screen.
class DcaFieldGrid extends StatelessWidget {
  const DcaFieldGrid(
    this.children, {
    super.key,
    this.minWidth = 140,
    this.maxColumns = 4,
  });

  final List<Widget> children;
  final double minWidth;
  final int maxColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = AppTokens.space2;
      final wanted = MediaQuery.textScalerOf(context).scale(minWidth);
      final columns = ((constraints.maxWidth + gap) / (wanted + gap))
          .floor()
          .clamp(1, maxColumns);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: AppTokens.space3,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// Passes on valid numbers only; anything else shows the allowed range.
class DcaNumberField extends StatefulWidget {
  const DcaNumberField({
    super.key,
    required this.label,
    required this.field,
    required this.value,
    required this.onChanged,
    this.note,
    this.max,
  });

  final String label;
  final DcaField field;

  /// A limit below the one of [field].
  final double? max;
  final double? value;
  final ValueChanged<double> onChanged;
  final String? note;

  @override
  State<DcaNumberField> createState() => _DcaNumberFieldState();
}

class _DcaNumberFieldState extends State<DcaNumberField> {
  late final _controller = TextEditingController(text: dcaInput(widget.value));
  bool _invalid = false;

  @override
  void didUpdateWidget(DcaNumberField old) {
    super.didUpdateWidget(old);
    // A value from elsewhere replaces the text; an own one leaves it as typed.
    if (widget.value != old.value && !_isTyped(widget.value)) {
      _controller.text = dcaInput(widget.value);
      _invalid = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Whether the text already says [value], up to what a unit change rounds.
  bool _isTyped(double? value) {
    final typed = _parse(_controller.text);
    return typed == value ||
        (typed != null &&
            value != null &&
            (typed - value).abs() <= value.abs() * 1e-12);
  }

  double? _parse(String text) {
    final value = widget.field.parse(text);
    final max = widget.max;
    return value != null && max != null && value > max ? null : value;
  }

  void _changed(String text) {
    final value = _parse(text);
    setState(() => _invalid = value == null);
    if (value != null) widget.onChanged(value);
  }

  String get _range {
    final DcaField(:min, :exclusive) = widget.field;
    final max = widget.max ?? widget.field.max;
    if (max != null) return 'Từ ${dcaInput(min)} đến ${dcaInput(max)}';
    return exclusive ? 'Phải lớn hơn 0' : 'Từ 0 trở lên';
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: _changed,
    decoration: InputDecoration(
      labelText: widget.label,
      errorText: _invalid ? _range : null,
      errorMaxLines: 3,
      helperText: widget.note,
    ),
  );
}

import 'dart:convert';

import 'dca_scenarios.dart';

/// Limits and parsing of every number the user can type.
enum DcaField {
  quantity(min: 0, exclusive: true),
  entry(min: 0, exclusive: true),
  principal(min: 0),
  interest(min: 0),
  ratio(min: 1, max: 2),
  cash(min: 0),
  loan(min: 0),
  ratePercent(min: 0, max: 100),
  price(min: 0, exclusive: true);

  const DcaField({required this.min, this.max, this.exclusive = false});

  final double min;
  final double? max;
  final bool exclusive;

  bool accepts(double value) =>
      value.isFinite &&
      (exclusive ? value > min : value >= min) &&
      (max == null || value <= max!);

  /// Reads a typed number; both comma and dot are decimal separators.
  double? parse(String text) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    return value != null && accepts(value) ? value : null;
  }
}

/// Everything one run needs besides its twelve prices.
class DcaInputs {
  const DcaInputs({
    required this.quantity,
    required this.entry,
    required this.principal,
    required this.interest,
    required this.start,
    this.cash = 200,
    this.loan = 200,
    this.ratePercent = 10,
    this.ratio = 1.05,
  });

  final double quantity;

  /// Average entry; null while unknown, which leaves capital, profit and ROI
  /// unknown and nothing else.
  final double? entry;
  final double principal;
  final double interest;

  /// The UTC day up to which [interest] is counted.
  final DateTime start;
  final double cash;
  final double loan;
  final double ratePercent;

  /// Margin level at which the position is taken as liquidated.
  final double ratio;
}

/// The position right after one DCA.
class DcaMonth {
  const DcaMonth({
    required this.date,
    required this.price,
    required this.quantity,
    required this.cost,
    required this.principal,
    required this.interest,
    required this.capital,
    required this.thresholdBefore,
    required this.thresholdAfter,
  });

  final DateTime date;
  final double price;
  final double quantity;

  /// Everything ever paid for [quantity]; null when the entry is unknown.
  final double? cost;
  final double principal;
  final double interest;

  /// Own money paid in; null when the entry is unknown.
  final double? capital;
  final double thresholdBefore;
  final double thresholdAfter;

  double get debt => principal + interest;
  double get marketValue => quantity * price;
  double get netAssets => marketValue - debt;
  double? get entry => cost == null ? null : cost! / quantity;
  double? get breakEven => cost == null ? null : (cost! + interest) / quantity;
  double? get profit => capital == null ? null : netAssets - capital!;
  double? get roiPercent =>
      capital == null || capital! <= 0 ? null : profit! / capital! * 100;
  double? get marginLevel => debt > 0 ? marketValue / debt : null;
  double? get leverage => netAssets > 0 ? marketValue / netAssets : null;
  double get distancePercent => (1 - thresholdAfter / price) * 100;
}

/// The month in which the price touches the threshold.
class DcaLiquidation {
  const DcaLiquidation({
    required this.month,
    required this.date,
    required this.price,
    required this.threshold,
    required this.capital,
  });

  /// Index from 0 of the month.
  final int month;
  final DateTime date;
  final double price;
  final double threshold;

  /// Own money paid in until then. What is left is not determined.
  final double? capital;
}

class DcaResult {
  const DcaResult({required this.months, this.liquidation});

  final List<DcaMonth> months;
  final DcaLiquidation? liquidation;

  bool get isOpen => liquidation == null;
}

/// Monthly terms and typed prices: all that is kept on the device.
class DcaTerms {
  const DcaTerms({
    this.cash = 200,
    this.loan = 200,
    this.ratePercent = 10,
    this.typedPrices = const {},
  });

  final double cash;
  final double loan;
  final double ratePercent;

  /// Month index to price, only for the prices the user typed.
  final Map<DcaScenario, Map<int, double>> typedPrices;

  DcaTerms copyWith({double? cash, double? loan, double? ratePercent}) =>
      DcaTerms(
        cash: cash ?? this.cash,
        loan: loan ?? this.loan,
        ratePercent: ratePercent ?? this.ratePercent,
        typedPrices: typedPrices,
      );

  DcaTerms withPrice(DcaScenario scenario, int month, double price) => DcaTerms(
    cash: cash,
    loan: loan,
    ratePercent: ratePercent,
    typedPrices: {
      ...typedPrices,
      scenario: {...?typedPrices[scenario], month: price},
    },
  );

  String encode() => jsonEncode({
    'cash': cash,
    'loan': loan,
    'ratePercent': ratePercent,
    'prices': {
      for (final MapEntry(:key, :value) in typedPrices.entries)
        key.name: {
          for (final MapEntry(key: month, value: price) in value.entries)
            '$month': price,
        },
    },
  });

  /// Damaged or out-of-range data gives the defaults as a whole.
  static DcaTerms decode(String? json) {
    if (json == null) return const DcaTerms();
    try {
      final data = jsonDecode(json) as Map<String, dynamic>;
      double read(DcaField field, Object? raw) {
        final value = (raw as num).toDouble();
        if (!field.accepts(value)) throw const FormatException('Out of range');
        return value;
      }

      final prices = data['prices'] as Map<String, dynamic>;
      return DcaTerms(
        cash: read(DcaField.cash, data['cash']),
        loan: read(DcaField.loan, data['loan']),
        ratePercent: read(DcaField.ratePercent, data['ratePercent']),
        typedPrices: {
          for (final MapEntry(:key, :value) in prices.entries)
            DcaScenario.values.byName(key): {
              for (final MapEntry(key: month, value: price)
                  in (value as Map<String, dynamic>).entries)
                RangeError.checkValueInInterval(
                  int.parse(month),
                  0,
                  dcaMonthCount - 1,
                ): read(
                  DcaField.price,
                  price,
                ),
            },
        },
      );
    } catch (_) {
      return const DcaTerms();
    }
  }
}

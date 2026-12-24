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
  price(min: 0, exclusive: true),
  level(min: 5, max: 80),
  reserve(min: 0);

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

/// How a position is held, which decides its liquidation.
enum DcaKind {
  /// Borrowed coins or money; liquidated at a ratio of assets to debt.
  margin,

  /// A linear contract; liquidated at a share of its value.
  futures,
}

/// What is done when the usual DCA would leave the price too close to
/// liquidation.
enum DcaHandling {
  /// The usual DCA all the same.
  none,

  /// Only the own cash adds exposure.
  noLoan,

  /// The own cash repays debt or becomes margin instead of adding exposure.
  protect,

  /// As [protect], then as much is closed as the level still needs.
  reduce,

  /// As [protect], then as much money is added, while the reserve lasts.
  topUp;

  /// Whether it can also act on the start day, without a monthly cash.
  bool get actsToday => this == reduce || this == topUp;
}

/// When and how a position near liquidation is handled.
class DcaGuard {
  const DcaGuard({
    this.handling = DcaHandling.none,
    this.levelPercent = 30,
    this.reserve = 1000,
  });

  final DcaHandling handling;

  /// Wanted distance to liquidation.
  final double levelPercent;

  /// All the money that [DcaHandling.topUp] may add.
  final double reserve;

  DcaGuard copyWith({
    DcaHandling? handling,
    double? levelPercent,
    double? reserve,
  }) => DcaGuard(
    handling: handling ?? this.handling,
    levelPercent: levelPercent ?? this.levelPercent,
    reserve: reserve ?? this.reserve,
  );
}

/// What was done instead of the usual DCA.
class DcaAction {
  const DcaAction(this.handling, {this.closed = 0, this.added = 0});

  final DcaHandling handling;

  /// Coins closed.
  final double closed;

  /// Money added from the reserve.
  final double added;
}

/// Everything one run needs besides its twelve prices.
class DcaInputs {
  const DcaInputs({
    required this.quantity,
    required this.entry,
    required this.start,
    this.principal = 0,
    this.interest = 0,
    this.cash = 200,
    this.loan = 200,
    this.ratePercent = 10,
    this.ratio = 1.05,
    this.kind = DcaKind.margin,
    this.isShort = false,
    this.price = 0,
    this.otherAssets = 0,
    this.maintenance = 0.005,
    this.guard = const DcaGuard(),
  }) : assert(kind == DcaKind.margin || entry != null);

  final double quantity;

  /// Average entry; null while unknown, which leaves capital, profit and ROI
  /// unknown and nothing else.
  final double? entry;

  /// Margin: borrowed money, without the coins a short has borrowed.
  final double principal;
  final double interest;

  /// The UTC day up to which [interest] is counted.
  final DateTime start;
  final double cash;

  /// Exposure added each month on top of [cash].
  final double loan;

  /// Yearly loan interest, or funding for futures.
  final double ratePercent;

  /// Margin: assets to debt at which the position is liquidated.
  final double ratio;
  final DcaKind kind;
  final bool isShort;

  /// Price at [start]; costs that follow the position value need it.
  final double price;

  /// Margin: assets besides the coin, such as the proceeds of a short.
  /// Futures: the margin put in, without profit or loss.
  final double otherAssets;

  /// Futures: share of the position value at which it is liquidated.
  final double maintenance;
  final DcaGuard guard;

  DcaRule get rule => DcaRule(
    kind: kind,
    isShort: isShort,
    ratio: ratio,
    maintenance: maintenance,
  );

  // A contract is counted as if its value had been bought on credit, or sold
  // for money: net assets are then coins, plus assets, minus debt for all.
  double get openingAssets =>
      otherAssets +
      (kind == DcaKind.futures && isShort ? quantity * entry! : 0);
  double get openingPrincipal => kind == DcaKind.margin
      ? principal
      : isShort
      ? 0
      : quantity * entry!;
  double get openingDebt => openingPrincipal + interest;

  /// Liquidation price before anything is done.
  double get threshold => rule.threshold(quantity, openingAssets, openingDebt);
}

/// The rule that liquidates a position.
class DcaRule {
  const DcaRule({
    this.kind = DcaKind.margin,
    this.isShort = false,
    this.ratio = 1.05,
    this.maintenance = 0.005,
  });

  final DcaKind kind;
  final bool isShort;
  final double ratio;
  final double maintenance;

  /// Price at which [quantity] coins with [assets] and [debt] in money are
  /// liquidated; 0 when a long cannot be.
  double threshold(double quantity, double assets, double debt) {
    final price = switch ((kind, isShort)) {
      (DcaKind.margin, false) => (ratio * debt - assets) / quantity,
      (DcaKind.margin, true) => (assets / ratio - debt) / quantity,
      (DcaKind.futures, false) =>
        (debt - assets) / (quantity * (1 - maintenance)),
      (DcaKind.futures, true) =>
        (assets - debt) / (quantity * (1 + maintenance)),
    };
    return price > 0 ? price : 0;
  }

  bool touches(double price, double threshold) =>
      isShort ? price >= threshold : price <= threshold;

  /// Share of [price] that is left until [threshold].
  double distancePercent(double price, double threshold) =>
      (isShort ? -1 : 1) * (1 - threshold / price) * 100;

  /// The price whose distance to [threshold] is [levelPercent].
  double priceAt(double threshold, double levelPercent) =>
      threshold / _share(levelPercent);

  double _share(double levelPercent) =>
      1 - (isShort ? -1 : 1) * levelPercent / 100;

  /// The least money that brings the distance to [levelPercent]: debt repaid
  /// for a margin long, money added for the others.
  double moneyFor(
    double levelPercent, {
    required double price,
    required double quantity,
    required double assets,
    required double debt,
  }) {
    final wanted = price * _share(levelPercent) * quantity;
    final money = switch ((kind, isShort)) {
      (DcaKind.margin, false) => debt - (assets + wanted) / ratio,
      (DcaKind.margin, true) => ratio * (wanted + debt) - assets,
      (DcaKind.futures, false) => debt - assets - wanted * (1 - maintenance),
      (DcaKind.futures, true) => wanted * (1 + maintenance) + debt - assets,
    };
    return money > 0 ? money : 0;
  }

  /// The fewest coins to close at [price] for a distance of [levelPercent].
  double coinsFor(
    double levelPercent, {
    required double price,
    required double quantity,
    required double assets,
    required double debt,
  }) {
    final money = moneyFor(
      levelPercent,
      price: price,
      quantity: quantity,
      assets: assets,
      debt: debt,
    );
    // Each coin closed settles its price and no longer needs the money that
    // protected it at the wanted threshold.
    final threshold = price * _share(levelPercent);
    final each = switch ((kind, isShort)) {
      (DcaKind.margin, false) => price - threshold / ratio,
      (DcaKind.margin, true) => ratio * threshold - price,
      (DcaKind.futures, false) => price - threshold * (1 - maintenance),
      (DcaKind.futures, true) => threshold * (1 + maintenance) - price,
    };
    return (money / each).clamp(0, quantity * 0.999999);
  }
}

/// The position right after one DCA.
class DcaMonth {
  const DcaMonth({
    required this.date,
    required this.price,
    required this.quantity,
    required this.cost,
    required this.assets,
    required this.principal,
    required this.interest,
    required this.capital,
    required this.thresholdBefore,
    required this.thresholdAfter,
    required this.rule,
    this.action,
  });

  final DateTime date;
  final double price;
  final double quantity;

  /// Quantity times average entry; null when the entry is unknown.
  final double? cost;

  /// Money held besides the coins.
  final double assets;

  /// Money owed, without [interest].
  final double principal;

  /// Loan interest or funding so far.
  final double interest;

  /// Own money paid in; null when the entry is unknown.
  final double? capital;
  final double thresholdBefore;
  final double thresholdAfter;
  final DcaRule rule;

  /// Null for the usual DCA.
  final DcaAction? action;

  double get _side => rule.isShort ? -1 : 1;
  double get marketValue => quantity * price;
  double get netAssets => netAssetsAt(price);
  double netAssetsAt(double price) =>
      _side * quantity * price + assets - principal - interest;

  /// Everything owed, the coins of a short included; null for futures.
  double? get debt => rule.kind == DcaKind.futures
      ? null
      : principal + interest + (rule.isShort ? marketValue : 0);
  double? get entry => cost == null ? null : cost! / quantity;

  /// Where net assets equal the money paid in.
  double? get breakEven => capital == null
      ? null
      : _side * (capital! - assets + principal + interest) / quantity;
  double? get profit => capital == null ? null : netAssets - capital!;
  double? get roiPercent =>
      capital == null || capital! <= 0 ? null : profit! / capital! * 100;
  double? get marginLevel => switch (debt) {
    final debt? when debt > 0 =>
      (assets + (rule.isShort ? 0 : marketValue)) / debt,
    _ => null,
  };
  double? get leverage => netAssets > 0 ? marketValue / netAssets : null;
  double get distancePercent => rule.distancePercent(price, thresholdAfter);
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
  const DcaResult({required this.months, this.liquidation, this.opening});

  final List<DcaMonth> months;

  /// What was done on the start day, before the first month.
  final DcaAction? opening;
  final DcaLiquidation? liquidation;

  bool get isOpen => liquidation == null;
}

/// The coin whose typed prices the first version stored without a name.
const _firstCoin = 'SOL';

typedef DcaTypedPrices = Map<DcaScenario, Map<int, double>>;

/// Monthly terms and typed prices: all that is kept on the device.
class DcaTerms {
  const DcaTerms({
    this.cash = 200,
    this.loan = 200,
    this.ratePercent = 10,
    this.fundingLongPercent = 10.95,
    this.fundingShortPercent = 0,
    this.guard = const DcaGuard(),
    this.typedPrices = const {},
  });

  final double cash;
  final double loan;
  final double ratePercent;

  /// Yearly funding paid; 10.95% is 0.01% every eight hours.
  final double fundingLongPercent;
  final double fundingShortPercent;
  final DcaGuard guard;

  /// By coin: month index to price, only for the prices the user typed.
  final Map<String, DcaTypedPrices> typedPrices;

  DcaTypedPrices pricesOf(String coin) => typedPrices[coin] ?? const {};

  /// The yearly cost that applies to a position.
  double rateOf(DcaKind kind, {required bool isShort}) => switch (kind) {
    DcaKind.margin => ratePercent,
    DcaKind.futures => isShort ? fundingShortPercent : fundingLongPercent,
  };

  DcaTerms withRate(DcaKind kind, double value, {required bool isShort}) =>
      switch (kind) {
        DcaKind.margin => copyWith(ratePercent: value),
        DcaKind.futures =>
          isShort
              ? copyWith(fundingShortPercent: value)
              : copyWith(fundingLongPercent: value),
      };

  DcaTerms copyWith({
    double? cash,
    double? loan,
    double? ratePercent,
    double? fundingLongPercent,
    double? fundingShortPercent,
    DcaGuard? guard,
    Map<String, DcaTypedPrices>? typedPrices,
  }) => DcaTerms(
    cash: cash ?? this.cash,
    loan: loan ?? this.loan,
    ratePercent: ratePercent ?? this.ratePercent,
    fundingLongPercent: fundingLongPercent ?? this.fundingLongPercent,
    fundingShortPercent: fundingShortPercent ?? this.fundingShortPercent,
    guard: guard ?? this.guard,
    typedPrices: typedPrices ?? this.typedPrices,
  );

  DcaTerms withPrice(
    String coin,
    DcaScenario scenario,
    int month,
    double price,
  ) => copyWith(
    typedPrices: {
      ...typedPrices,
      coin: {
        ...pricesOf(coin),
        scenario: {...?pricesOf(coin)[scenario], month: price},
      },
    },
  );

  String encode() => jsonEncode({
    'cash': cash,
    'loan': loan,
    'ratePercent': ratePercent,
    'fundingLongPercent': fundingLongPercent,
    'fundingShortPercent': fundingShortPercent,
    'handling': guard.handling.name,
    'levelPercent': guard.levelPercent,
    'reserve': guard.reserve,
    'coins': {
      for (final MapEntry(key: coin, value: scenarios) in typedPrices.entries)
        coin: {
          for (final MapEntry(:key, :value) in scenarios.entries)
            key.name: {
              for (final MapEntry(key: month, value: price) in value.entries)
                '$month': price,
            },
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

      DcaTypedPrices prices(Object? raw) => {
        for (final MapEntry(:key, :value)
            in (raw as Map<String, dynamic>).entries)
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
      };

      const defaults = DcaTerms();
      final isFirstVersion = data.containsKey('prices');
      return DcaTerms(
        cash: read(DcaField.cash, data['cash']),
        loan: read(DcaField.loan, data['loan']),
        ratePercent: read(DcaField.ratePercent, data['ratePercent']),
        fundingLongPercent: isFirstVersion
            ? defaults.fundingLongPercent
            : read(DcaField.ratePercent, data['fundingLongPercent']),
        fundingShortPercent: isFirstVersion
            ? defaults.fundingShortPercent
            : read(DcaField.ratePercent, data['fundingShortPercent']),
        // Added later than the other terms.
        guard: data.containsKey('handling')
            ? DcaGuard(
                handling: DcaHandling.values.byName(data['handling'] as String),
                levelPercent: read(DcaField.level, data['levelPercent']),
                reserve: read(DcaField.reserve, data['reserve']),
              )
            : defaults.guard,
        typedPrices: isFirstVersion
            ? {_firstCoin: prices(data['prices'])}
            : {
                for (final MapEntry(:key, :value)
                    in (data['coins'] as Map<String, dynamic>).entries)
                  key: prices(value),
              },
      );
    } catch (_) {
      return const DcaTerms();
    }
  }
}

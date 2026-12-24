import '../../../core/exchange/exchange_models.dart';
import '../../../exchanges/binance/binance_estimated_pnl.dart';
import '../../../exchanges/binance/binance_trade_history.dart';
import '../domain/dca_models.dart';

/// Used when the account does not give a plausible liquidation price.
const dcaDefaultRatio = 1.05;
const dcaDefaultMaintenance = 0.005;

/// Where the liquidation rule of a position comes from.
enum DcaRuleSource {
  /// Set so that today's threshold is the liquidation price of the exchange.
  liquidation,

  /// From the maintenance margin of the exchange.
  maintenance,

  /// A usual figure, for lack of a better one.
  usual,
}

/// An open position at the time of one account read.
class DcaPosition {
  const DcaPosition({
    required this.quantity,
    required this.price,
    required this.start,
    this.coin = 'SOL',
    this.kind = DcaKind.margin,
    this.isShort = false,
    this.principal = 0,
    this.interest = 0,
    this.otherAssets = 0,
    this.ratio = dcaDefaultRatio,
    this.maintenance = dcaDefaultMaintenance,
    this.ruleSource = DcaRuleSource.liquidation,
    this.isCollateralAssumed = false,
    this.freeQuote = 0,
    this.entry,
  });

  final String coin;
  final DcaKind kind;
  final bool isShort;
  final double quantity;
  final double principal;
  final double interest;

  /// See [DcaInputs.otherAssets].
  final double otherAssets;
  final double price;
  final double ratio;
  final double maintenance;

  /// UTC day of the read.
  final DateTime start;
  final DcaRuleSource ruleSource;

  /// The exchange did not tell how much protects the position, so
  /// [otherAssets] is the initial margin.
  final bool isCollateralAssumed;

  /// USDT in the pair that the simulation does not count.
  final double freeQuote;

  /// Null until it is computed from the trades or typed.
  final double? entry;

  double get debt => principal + interest;
  double get value => quantity * price;

  /// Liquidation price today. A contract counts as bought on credit, or sold
  /// for money, as in the simulation.
  double get threshold {
    final isContract = kind == DcaKind.futures;
    final cost = isContract ? quantity * entry! : 0.0;
    return DcaRule(
      kind: kind,
      isShort: isShort,
      ratio: ratio,
      maintenance: maintenance,
    ).threshold(
      quantity,
      otherAssets + (isShort ? cost : 0),
      debt + (isShort ? 0 : cost),
    );
  }

  /// Share of the price that is left until liquidation.
  double get distancePercent =>
      (isShort ? -1 : 1) * (1 - threshold / price) * 100;

  /// Since the entry, after the interest that is still owed.
  double? get profit => entry == null
      ? null
      : (isShort ? -1 : 1) * quantity * (price - entry!) - interest;

  DcaPosition copyWith({
    double? quantity,
    double? principal,
    double? interest,
    double? otherAssets,
    double? ratio,
    double? maintenance,
    double? entry,
  }) => DcaPosition(
    coin: coin,
    kind: kind,
    isShort: isShort,
    quantity: quantity ?? this.quantity,
    principal: principal ?? this.principal,
    interest: interest ?? this.interest,
    otherAssets: otherAssets ?? this.otherAssets,
    price: price,
    ratio: ratio ?? this.ratio,
    maintenance: maintenance ?? this.maintenance,
    start: start,
    ruleSource: ruleSource,
    isCollateralAssumed: isCollateralAssumed,
    freeQuote: freeQuote,
    entry: entry ?? this.entry,
  );

  DcaInputs inputs(DcaTerms terms) => DcaInputs(
    kind: kind,
    isShort: isShort,
    quantity: quantity,
    entry: entry,
    price: price,
    principal: principal,
    interest: interest,
    otherAssets: otherAssets,
    start: start,
    cash: terms.cash,
    loan: terms.loan,
    ratePercent: terms.rateOf(kind, isShort: isShort),
    ratio: ratio,
    maintenance: maintenance,
  );
}

/// The average entry known from the trade history.
class DcaEntry {
  const DcaEntry(this.average, {this.coverage = 1, this.stale = false});

  final double? average;

  /// Share of the quantity whose trades are known.
  final double coverage;
  final bool stale;
}

/// The entry of one Binance margin [row].
DcaEntry dcaEntryOf(
  BinanceCostView view,
  MarginAccountRow row,
  AccountSnapshot account,
) {
  final result = estimatedMargin(view, true, row, account);
  return DcaEntry(
    result?.estimate?.average,
    coverage: result?.estimate?.ratio ?? 1,
    stale: result?.stale ?? false,
  );
}

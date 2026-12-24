import 'dart:math' as math;

import '../../../core/exchange/exchange_models.dart';
import '../../../exchanges/binance/binance_estimated_pnl.dart';
import '../../../exchanges/binance/binance_trade_history.dart';
import '../domain/dca_models.dart';

const _pair = 'SOLUSDT';
const _isolatedWallet = 'Isolated Margin';

/// Used when the account does not give a plausible liquidation price.
const dcaDefaultRatio = 1.05;

/// Why there is nothing to simulate.
enum DcaPositionProblem {
  notBinance,
  marginUnavailable,
  noPosition,
  short,
  credential,
  failed,
}

/// The isolated SOL/USDT long at the time of one account read.
class DcaPosition {
  const DcaPosition({
    required this.quantity,
    required this.principal,
    required this.interest,
    required this.price,
    required this.ratio,
    required this.start,
    this.ratioFromExchange = true,
    this.freeQuote = 0,
    this.entry,
  });

  final double quantity;
  final double principal;
  final double interest;
  final double price;
  final double ratio;

  /// UTC day of the read.
  final DateTime start;

  /// False when [ratio] is [dcaDefaultRatio] for lack of a better figure.
  final bool ratioFromExchange;

  /// USDT in the pair that the simulation does not count.
  final double freeQuote;

  /// Null until it is computed from the trades or typed.
  final double? entry;

  double get debt => principal + interest;

  DcaPosition copyWith({
    double? quantity,
    double? principal,
    double? interest,
    double? ratio,
    double? entry,
  }) => DcaPosition(
    quantity: quantity ?? this.quantity,
    principal: principal ?? this.principal,
    interest: interest ?? this.interest,
    price: price,
    ratio: ratio ?? this.ratio,
    start: start,
    ratioFromExchange: ratioFromExchange,
    freeQuote: freeQuote,
    entry: entry ?? this.entry,
  );

  DcaInputs inputs(DcaTerms terms) => DcaInputs(
    quantity: quantity,
    entry: entry,
    principal: principal,
    interest: interest,
    start: start,
    cash: terms.cash,
    loan: terms.loan,
    ratePercent: terms.ratePercent,
    ratio: ratio,
  );
}

MarginAccountRow? _row(AccountSnapshot account) =>
    account.marginRows.where((row) => row.key?.nativeId == _pair).firstOrNull;

/// The position in [account], or the reason why there is none.
(DcaPosition?, DcaPositionProblem?) dcaPositionFromAccount(
  AccountSnapshot account,
  DateTime now,
) {
  final row = _row(account);
  if (row == null) {
    final wallet = account.walletResults
        .where((result) => result.wallet == _isolatedWallet)
        .firstOrNull;
    return (
      null,
      wallet == null
          ? DcaPositionProblem.marginUnavailable
          : wallet.available
          ? DcaPositionProblem.noPosition
          : DcaPositionProblem.failed,
    );
  }
  double? number(String? text) {
    final value = double.tryParse(text ?? '');
    return value != null && value.isFinite ? value : null;
  }

  final quantity = number(row.baseNet);
  final principal = number(row.quoteBorrowed);
  final interest = number(row.quoteInterest);
  final price = number(row.indexPrice);
  if (quantity == null) return (null, DcaPositionProblem.failed);
  if (quantity < 0) return (null, DcaPositionProblem.short);
  if (quantity == 0) return (null, DcaPositionProblem.noPosition);
  if (principal == null ||
      principal < 0 ||
      interest == null ||
      interest < 0 ||
      price == null ||
      price <= 0) {
    return (null, DcaPositionProblem.failed);
  }

  final debt = principal + interest;
  final ratio = debt > 0
      ? (number(row.liquidation) ?? 0) * quantity / debt
      : 0.0;
  final plausible = ratio >= 1 && ratio <= 1.5;
  final utc = now.toUtc();
  return (
    DcaPosition(
      quantity: quantity,
      principal: principal,
      interest: interest,
      price: price,
      ratio: plausible ? ratio : dcaDefaultRatio,
      ratioFromExchange: plausible,
      freeQuote: math.max(0, (number(row.quoteNet) ?? -debt) + debt),
      start: DateTime.utc(utc.year, utc.month, utc.day),
    ),
    null,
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

DcaEntry dcaEntryFromCost(BinanceCostView view, AccountSnapshot account) {
  final row = _row(account);
  final result = row == null ? null : estimatedMargin(view, true, row, account);
  return DcaEntry(
    result?.estimate?.average,
    coverage: result?.estimate?.ratio ?? 1,
    stale: result?.stale ?? false,
  );
}

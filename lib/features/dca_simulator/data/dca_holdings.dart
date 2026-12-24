import 'dart:math' as math;

import '../../../core/exchange/exchange_models.dart';
import '../domain/dca_models.dart';
import 'dca_position_source.dart';

/// Quote coins counted as one USD.
const _stableCoins = {
  'USDT', 'USDC', 'FDUSD', 'TUSD', 'BUSD', 'DAI', 'USD1', 'USDE', 'USDG', //
  'PYUSD', 'RLUSD',
};

/// Assets to debt at which Binance liquidates a cross margin account.
const _crossRatio = 1.1;

/// How far quantity times price may be from the value of the exchange.
const _tolerance = 0.02;

enum DcaProduct {
  isolatedMargin,
  crossMargin,
  isolatedFutures,
  crossFutures,
  option;

  bool get isCross => this == crossMargin || this == crossFutures;
}

/// Why a position is listed without a simulation.
enum DcaUnusable {
  coinMargined,
  option,

  /// The pair is not quoted in a USD stablecoin.
  coinQuoted,

  /// Quantity times price is not the value the exchange gives.
  mismatch,

  /// A figure is missing.
  incomplete,
}

/// One open position of an exchange: either [position] or [reason] is set.
class DcaHolding {
  const DcaHolding({
    required this.id,
    required this.exchange,
    required this.product,
    required this.pair,
    this.isShort = false,
    this.position,
    this.reason,
  }) : assert((position == null) != (reason == null));

  final String id;
  final ExchangeId exchange;
  final DcaProduct product;
  final String pair;
  final bool isShort;
  final DcaPosition? position;
  final DcaUnusable? reason;

  DcaHolding withEntry(double? entry) => DcaHolding(
    id: id,
    exchange: exchange,
    product: product,
    pair: pair,
    isShort: isShort,
    position: position?.copyWith(entry: entry),
    reason: reason,
  );
}

double? _number(Object? raw) {
  final value = double.tryParse('${raw ?? ''}');
  return value != null && value.isFinite ? value : null;
}

DateTime _day(DateTime now) {
  final utc = now.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day);
}

bool _agrees(double ours, double? theirs) =>
    theirs != null && (ours - theirs.abs()).abs() <= theirs.abs() * _tolerance;

bool _isRatio(double value) => value >= 1 && value <= 1.5;
bool _isMaintenance(double? value) =>
    value != null && value > 0 && value <= 0.5;

/// A holding whose figures are given by [read], or the reason it returns.
DcaHolding _holding({
  required ExchangeId exchange,
  required DcaProduct product,
  required String pair,
  required bool isShort,
  required (DcaPosition?, DcaUnusable?) Function() read,
  Object? key,
}) {
  final (position, reason) = read();
  return DcaHolding(
    id: '${exchange.name}:${product.name}:${key ?? pair}:$isShort',
    exchange: exchange,
    product: product,
    pair: pair,
    isShort: isShort,
    position: reason == null ? position : null,
    reason: reason ?? (position == null ? DcaUnusable.incomplete : null),
  );
}

/// The margin positions of a Binance account, each with its row.
///
/// [prices] are the pair prices that value the cross account.
List<(DcaHolding, MarginAccountRow)> dcaBinanceMarginHoldings(
  AccountSnapshot account,
  Map<String, double> prices,
  DateTime now,
) {
  final cross = [
    for (final row in account.marginRows)
      if (row.key == null && row.asset != null) row,
  ];
  return [
    for (final row in account.marginRows)
      if (row.key case final key? when _number(row.baseNet) != 0)
        (
          _holding(
            exchange: ExchangeId.binance,
            product: DcaProduct.isolatedMargin,
            pair: key.base == null || key.quote == null
                ? key.nativeId
                : '${key.base}/${key.quote}',
            isShort: (_number(row.baseNet) ?? 0) < 0,
            read: () => _stableCoins.contains(key.quote)
                ? (_binanceIsolated(row, key.base!, now), null)
                : (null, DcaUnusable.coinQuoted),
          ),
          row,
        ),
    for (final row in cross)
      if (!_stableCoins.contains(row.asset) && _number(row.net) != 0)
        (
          _holding(
            exchange: ExchangeId.binance,
            product: DcaProduct.crossMargin,
            pair: '${row.asset}/USDT',
            isShort: (_number(row.net) ?? 0) < 0,
            read: () => _binanceCross(row, cross, prices, now),
          ),
          row,
        ),
  ];
}

DcaPosition? _binanceIsolated(MarginAccountRow row, String coin, DateTime now) {
  final net = _number(row.baseNet);
  final principal = _number(row.quoteBorrowed);
  final interest = _number(row.quoteInterest);
  final price = _number(row.indexPrice);
  final quoteNet = _number(row.quoteNet);
  if (net == null ||
      net == 0 ||
      principal == null ||
      principal < 0 ||
      interest == null ||
      interest < 0 ||
      price == null ||
      price <= 0) {
    return null;
  }
  final isShort = net < 0;
  if (isShort && quoteNet == null) return null;
  final quantity = net.abs();
  final debt = principal + interest;
  final money = math.max(0.0, (quoteNet ?? -debt) + debt);
  final liquidation = _number(row.liquidation) ?? 0;
  final ratio = isShort
      ? (liquidation > 0 ? money / (quantity * liquidation + debt) : 0.0)
      : (debt > 0 ? liquidation * quantity / debt : 0.0);
  return DcaPosition(
    coin: coin,
    isShort: isShort,
    quantity: quantity,
    principal: principal,
    interest: interest,
    otherAssets: isShort ? money : 0,
    price: price,
    ratio: _isRatio(ratio) ? ratio : dcaDefaultRatio,
    ruleSource: _isRatio(ratio)
        ? DcaRuleSource.liquidation
        : DcaRuleSource.usual,
    freeQuote: isShort ? 0 : money,
    start: _day(now),
  );
}

/// [row] against everything else in the cross account at today's prices.
(DcaPosition?, DcaUnusable?) _binanceCross(
  MarginAccountRow row,
  List<MarginAccountRow> account,
  Map<String, double> prices,
  DateTime now,
) {
  double? priceOf(String asset) =>
      prices['${asset}USDT'] ?? (_stableCoins.contains(asset) ? 1 : null);
  final net = _number(row.net);
  final price = priceOf(row.asset!);
  if (net == null || price == null || price <= 0) return (null, null);

  var assets = 0.0, principal = 0.0, interest = 0.0;
  var allAssets = 0.0, allDebt = 0.0;
  for (final other in account) {
    final otherNet = _number(other.net);
    final borrowed = _number(other.borrowed);
    final owed = _number(other.interest);
    if (otherNet == null || borrowed == null || owed == null) {
      return (null, null);
    }
    final unit = priceOf(other.asset!);
    if (unit == null) {
      // An asset without a price protects nothing; a debt must be known.
      if (borrowed + owed > 0) return (null, null);
      continue;
    }
    final gross = (otherNet + borrowed + owed) * unit;
    allAssets += gross;
    allDebt += (borrowed + owed) * unit;
    if (identical(other, row)) continue;
    assets += gross;
    principal += borrowed * unit;
    interest += owed * unit;
  }
  final level = _number(row.marginLevel);
  if (allDebt > 0 && level != null && level > 0) {
    if (!_agrees(allAssets / allDebt, level)) {
      return (null, DcaUnusable.mismatch);
    }
  }
  return (
    DcaPosition(
      coin: row.asset!,
      isShort: net < 0,
      quantity: net.abs(),
      principal: principal,
      interest: interest,
      otherAssets: assets,
      price: price,
      ratio: _crossRatio,
      ruleSource: DcaRuleSource.usual,
      start: _day(now),
    ),
    null,
  );
}

/// The USD-M contracts of a Binance account.
List<DcaHolding> dcaBinanceFuturesHoldings(
  List<ExchangePosition> positions,
  DateTime now,
) => [
  for (final item in positions)
    if (_number(item.size) != 0)
      () {
        final row = item.native is Map ? item.native as Map : const {};
        final wallet = _number(row['isolatedWallet']);
        final isolated =
            (item.marginMode ?? ((wallet ?? 0) > 0 ? 'isolated' : 'cross')) ==
            'isolated';
        final symbol = item.key.nativeId.split('_').first;
        final quote =
            item.key.quote ?? _stableCoins.where(symbol.endsWith).firstOrNull;
        final coin =
            item.key.base ??
            (quote == null
                ? null
                : symbol.substring(0, symbol.length - quote.length));
        final isShort = item.side == 'SHORT';
        return _holding(
          exchange: ExchangeId.binance,
          product: isolated
              ? DcaProduct.isolatedFutures
              : DcaProduct.crossFutures,
          pair: coin == null ? symbol : '$coin/$quote',
          key: item.key.nativeId,
          isShort: isShort,
          read: () {
            if (coin == null || !_stableCoins.contains(quote)) {
              return (null, DcaUnusable.coinQuoted);
            }
            final value = _number(item.notional)?.abs();
            final leverage = _number(item.leverage);
            return _contract(
              coin: coin,
              isShort: isShort,
              quantity: _number(item.size)?.abs(),
              entry: _number(item.entry),
              price: _number(item.mark),
              value: value,
              liquidation: _number(item.liquidation),
              margin: isolated ? wallet : null,
              initialMargin:
                  _number(row['positionInitialMargin']) ??
                  _number(row['initialMargin']) ??
                  (value != null && leverage != null && leverage > 0
                      ? value / leverage
                      : null),
              maintenanceMargin: _number(row['maintMargin']),
              now: now,
            );
          },
        );
      }(),
];

/// A linear contract. [margin] is known for isolated positions only.
(DcaPosition?, DcaUnusable?) _contract({
  required String coin,
  required bool isShort,
  required double? quantity,
  required double? entry,
  required double? price,
  required double? value,
  required double? liquidation,
  required double? margin,
  required double? initialMargin,
  required double? maintenanceMargin,
  required DateTime now,
}) {
  if (quantity == null ||
      quantity <= 0 ||
      entry == null ||
      entry <= 0 ||
      price == null ||
      price <= 0) {
    return (null, null);
  }
  if (!_agrees(quantity * price, value)) return (null, DcaUnusable.mismatch);

  final side = isShort ? -1 : 1;
  final given = maintenanceMargin == null ? null : maintenanceMargin / value!;
  final isGiven = _isMaintenance(given);
  var maintenance = isGiven ? given! : dcaDefaultMaintenance;
  var source = isGiven ? DcaRuleSource.maintenance : DcaRuleSource.usual;
  final stop = _stopPrice(liquidation, price, isShort: isShort);
  var assumed = false;
  double? own = margin != null && margin > 0 ? margin : null;
  if (own != null) {
    if (stop != null) {
      // Net assets there, as a share of the value there.
      final share = side + (own - side * quantity * entry) / (quantity * stop);
      if (_isMaintenance(share)) {
        maintenance = share;
        source = DcaRuleSource.liquidation;
      }
    }
  } else if (stop != null) {
    own = quantity * stop * (maintenance - side) + side * quantity * entry;
    source = DcaRuleSource.liquidation;
  } else {
    own = initialMargin;
    assumed = true;
  }
  if (own == null) return (null, null);
  return (
    DcaPosition(
      kind: DcaKind.futures,
      coin: coin,
      isShort: isShort,
      quantity: quantity,
      entry: entry,
      price: price,
      otherAssets: own,
      maintenance: maintenance,
      ruleSource: source,
      isCollateralAssumed: assumed,
      start: _day(now),
    ),
    null,
  );
}

/// A liquidation price on the side where the price can still reach it.
double? _stopPrice(double? stop, double price, {required bool isShort}) =>
    stop != null && stop > 0 && (isShort ? stop > price : stop < price)
    ? stop
    : null;

/// The positions of an OKX account from raw rows; [contracts] by `instId`.
List<DcaHolding> dcaOkxHoldings(
  List<Map> rows,
  Map<String, Map> contracts,
  DateTime now,
) => [
  for (final row in rows)
    if (_number(row['pos']) != 0)
      () {
        final id = '${row['instId']}';
        final parts = id.split('-');
        final coin = parts.first;
        final quote = parts.length > 1 ? parts[1] : '';
        final type = '${row['instType']}';
        final isMargin = type == 'MARGIN';
        final isCross = row['mgnMode'] == 'cross';
        final isShort = isMargin
            ? row['posCcy'] == quote
            : row['posSide'] == 'short' ||
                  (row['posSide'] != 'long' && (_number(row['pos']) ?? 0) < 0);
        return _holding(
          exchange: ExchangeId.okx,
          product: switch ((type, isCross)) {
            ('MARGIN', true) => DcaProduct.crossMargin,
            ('MARGIN', false) => DcaProduct.isolatedMargin,
            ('OPTION', _) => DcaProduct.option,
            (_, true) => DcaProduct.crossFutures,
            _ => DcaProduct.isolatedFutures,
          },
          pair: '$coin/$quote',
          key: row['posId'] ?? id,
          isShort: isShort,
          read: () {
            if (isMargin) {
              return _stableCoins.contains(quote)
                  ? _okxMargin(
                      row,
                      coin: coin,
                      quote: quote,
                      isShort: isShort,
                      isCross: isCross,
                      now: now,
                    )
                  : (null, DcaUnusable.coinQuoted);
            }
            if (type == 'OPTION') return (null, DcaUnusable.option);
            if (type != 'SWAP' && type != 'FUTURES') return (null, null);
            final contract = contracts[id];
            if (contract == null) return (null, null);
            if (contract['ctType'] != 'linear') {
              return (null, DcaUnusable.coinMargined);
            }
            if (!_stableCoins.contains('${contract['settleCcy']}')) {
              return (null, DcaUnusable.coinQuoted);
            }
            final size = _number(contract['ctVal']);
            final count = _number(row['pos'])?.abs();
            return _contract(
              coin: coin,
              isShort: isShort,
              quantity: size == null || count == null
                  ? null
                  : count * size * (_number(contract['ctMult']) ?? 1),
              entry: _number(row['avgPx']),
              price: _number(row['markPx']) ?? _number(row['last']),
              value: _number(row['notionalUsd']),
              liquidation: _number(row['liqPx']),
              margin: isCross ? null : _number(row['margin']),
              initialMargin: _number(row['imr']),
              maintenanceMargin: _number(row['mmr']),
              now: now,
            );
          },
        );
      }(),
];

(DcaPosition?, DcaUnusable?) _okxMargin(
  Map row, {
  required String coin,
  required String quote,
  required bool isShort,
  required bool isCross,
  required DateTime now,
}) {
  final price = _number(row['markPx']) ?? _number(row['last']);
  final entry = _number(row['avgPx']);
  // OKX gives a debt as a negative number.
  final owed = _number(row['liab'])?.abs() ?? 0;
  final accrued = _number(row['interest'])?.abs() ?? 0;
  final owedCoin = row['liabCcy'];
  // The coins of a short are exactly its debt.
  final quantity = isShort ? owed : _number(row['pos'])?.abs();
  if (price == null ||
      price <= 0 ||
      entry == null ||
      entry <= 0 ||
      quantity == null ||
      quantity <= 0 ||
      (owed > 0 && owedCoin != (isShort ? coin : quote))) {
    return (null, null);
  }
  final value = _number(row['notionalUsd'])?.abs();
  if (!_agrees(quantity * price, value)) return (null, DcaUnusable.mismatch);

  // Margin figures are in the margin coin, which can be either of the pair.
  double? inQuote(Object? raw) => switch (_number(raw)) {
    final amount? => row['ccy'] == coin ? amount * price : amount,
    null => null,
  };
  final given = switch (inQuote(row['mmr'])) {
    final amount? => amount / value!,
    null => null,
  };
  final isGiven = _isMaintenance(given) && given! <= 1 / 3;
  var ratio = isGiven
      ? (isShort ? 1 + given : 1 / (1 - given))
      : (isCross ? _crossRatio : dcaDefaultRatio);
  var source = isGiven ? DcaRuleSource.maintenance : DcaRuleSource.usual;
  final principal = isShort ? 0.0 : owed;
  final interest = isShort ? accrued * price : accrued;
  final debt = principal + interest;
  final stop = _stopPrice(_number(row['liqPx']), price, isShort: isShort);
  double? assets;
  if (stop != null) {
    source = DcaRuleSource.liquidation;
    assets = isShort
        ? ratio * (quantity * stop + debt)
        : ratio * debt - quantity * stop;
    if (assets < 0) {
      // The coins alone are worth more there than this ratio asks for.
      assets = 0;
      ratio = debt > 0 ? quantity * stop / debt : 0;
      if (!_isRatio(ratio)) return (null, DcaUnusable.mismatch);
    }
  } else {
    final own = inQuote(isCross ? row['imr'] : row['margin']);
    if (own != null) assets = own + (isShort ? quantity * entry : 0);
  }
  if (assets == null) return (null, null);
  return (
    DcaPosition(
      coin: coin,
      isShort: isShort,
      quantity: quantity,
      entry: entry,
      price: price,
      principal: principal,
      interest: interest,
      otherAssets: assets,
      ratio: ratio,
      ruleSource: source,
      isCollateralAssumed: stop == null,
      start: _day(now),
    ),
    null,
  );
}

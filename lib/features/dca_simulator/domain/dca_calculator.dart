import 'dart:math' as math;

import 'dca_models.dart';
import 'dca_scenarios.dart';

/// SOL prices at which net assets are shown once the DCA has ended.
const _solHoldPrices = <double>[60, 100, 150, 200, 250, 300, 400, 500];

/// The same steps for [coin] at [livePrice], in two significant digits.
List<double> dcaHoldPrices(String coin, double livePrice) => coin == 'SOL'
    ? _solHoldPrices
    : [
        for (final price in _solHoldPrices)
          double.parse(
            (price * livePrice / dcaPathBasePrice).toStringAsPrecision(2),
          ),
      ];

/// The first twelve 15ths after [start], as UTC days.
List<DateTime> dcaDates(DateTime start) {
  final offset = start.day < 15 ? 0 : 1;
  return [
    for (var i = 0; i < dcaMonthCount; i++)
      DateTime.utc(start.year, start.month + offset + i, 15),
  ];
}

/// Runs the monthly DCA over [prices] until it ends or touches the threshold.
DcaResult simulateDca(DcaInputs inputs, List<double> prices) {
  assert(prices.length == dcaMonthCount);
  final run = _Run(inputs);
  final DcaInputs(:rule, :guard) = inputs;
  final months = <DcaMonth>[];
  final opening = run.open();
  var previous = DateTime.utc(
    inputs.start.year,
    inputs.start.month,
    inputs.start.day,
  );
  DcaResult stop(int month, DateTime date, double price, double threshold) =>
      DcaResult(
        months: months,
        opening: opening,
        liquidation: DcaLiquidation(
          month: month,
          date: date,
          price: price,
          threshold: threshold,
          capital: run.capital,
        ),
      );

  for (final (month, date) in dcaDates(previous).indexed) {
    final price = prices[month];
    run.accrue(date.difference(previous).inDays, price);
    previous = date;
    final before = run.threshold;
    if (rule.touches(price, before)) return stop(month, date, price, before);

    final action = run.isSafeAfterUsual(price)
        ? null
        : guard.handling == DcaHandling.noLoan
        ? run.buyWithoutLoan(price)
        : run.protect(price);
    if (action == null) run.buy(price, inputs.loan);
    final after = run.threshold;
    months.add(
      DcaMonth(
        date: date,
        price: price,
        quantity: run.quantity,
        cost: run.cost,
        assets: run.assets,
        principal: run.principal,
        interest: run.interest,
        capital: run.capital,
        thresholdBefore: before,
        thresholdAfter: after,
        rule: rule,
        action: action,
      ),
    );
    // Only a very large addition can move the threshold past the price.
    if (rule.touches(price, after)) return stop(month, date, price, after);
  }
  return DcaResult(months: months, opening: opening);
}

/// The position while it is simulated.
class _Run {
  _Run(this.inputs)
    : quantity = inputs.quantity,
      cost = inputs.entry == null ? null : inputs.quantity * inputs.entry!,
      assets = inputs.openingAssets,
      principal = inputs.openingPrincipal,
      interest = inputs.interest,
      reserve = inputs.guard.reserve,
      _price = inputs.price {
    if (cost != null) {
      capital = assets - principal + (inputs.isShort ? -1 : 1) * cost!;
    }
  }

  final DcaInputs inputs;
  double quantity;
  double? cost;
  double assets;
  double principal;
  double interest;
  double? capital;

  /// What [DcaHandling.topUp] may still add.
  double reserve;
  double _price;

  DcaRule get _rule => inputs.rule;
  double get _level => inputs.guard.levelPercent;
  bool get _isFutures => inputs.kind == DcaKind.futures;
  bool get _isMarginLong => !_isFutures && !inputs.isShort;
  double get threshold =>
      _rule.threshold(quantity, assets, principal + interest);

  /// Handling today, where it does not depend on the monthly cash.
  DcaAction? open() {
    final price = inputs.price;
    if (!inputs.guard.handling.actsToday ||
        price <= 0 ||
        _rule.touches(price, threshold) ||
        _rule.distancePercent(price, threshold) >= _level) {
      return null;
    }
    final action = _restore(price);
    return action.closed > 0 || action.added > 0 ? action : null;
  }

  /// Interest or funding for [days] at the last price; [price] is the next.
  void accrue(int days, double price) {
    final borrowed =
        (_isFutures ? 0 : principal) +
        (_isFutures || inputs.isShort ? quantity * _price : 0);
    interest += borrowed * (inputs.ratePercent / 100) * days / 365;
    _price = price;
  }

  bool isSafeAfterUsual(double price) {
    if (inputs.guard.handling == DcaHandling.none) return true;
    final DcaInputs(:cash, :loan, :isShort) = inputs;
    final added = cash + loan;
    final after = _rule.threshold(
      quantity + added / price,
      assets + (isShort ? cash + added : (_isFutures ? cash : 0)),
      principal + interest + (isShort ? 0 : (_isFutures ? added : loan)),
    );
    return _rule.distancePercent(price, after) >= _level;
  }

  /// The usual DCA with [loan] on top of the own cash.
  void buy(double price, double loan) {
    final cash = inputs.cash;
    final added = cash + loan;
    _addCoins(added / price, price);
    if (capital != null) capital = capital! + cash;
    if (inputs.isShort) {
      assets += cash + added;
    } else if (_isFutures) {
      assets += cash;
      principal += added;
    } else {
      principal += loan;
    }
  }

  DcaAction buyWithoutLoan(double price) {
    buy(price, 0);
    return const DcaAction(DcaHandling.noLoan);
  }

  /// The own cash protects; the rest depends on the way of handling.
  DcaAction protect(double price) {
    if (capital != null) capital = capital! + inputs.cash;
    final left = _secure(inputs.cash);
    if (left > 0) _addCoins(left / price, price);
    return _restore(price);
  }

  /// Closes a part or adds money until the level is reached again.
  DcaAction _restore(double price) {
    final handling = inputs.guard.handling;
    final debt = principal + interest;
    switch (handling) {
      case DcaHandling.reduce:
        final coins = _rule.coinsFor(
          _level,
          price: price,
          quantity: quantity,
          assets: assets,
          debt: debt,
        );
        _close(coins, price);
        return DcaAction(handling, closed: coins);
      case DcaHandling.topUp:
        final money = math.min(
          reserve,
          _rule.moneyFor(
            _level,
            price: price,
            quantity: quantity,
            assets: assets,
            debt: debt,
          ),
        );
        reserve -= money;
        if (capital != null) capital = capital! + money;
        _secure(money);
        return DcaAction(handling, added: money);
      case DcaHandling.none || DcaHandling.noLoan || DcaHandling.protect:
        return DcaAction(handling);
    }
  }

  void _addCoins(double coins, double price) {
    quantity += coins;
    if (cost != null) cost = cost! + coins * price;
  }

  /// Net assets and the average entry stay as they are.
  void _close(double coins, double price) {
    if (cost != null) cost = cost! * (1 - coins / quantity);
    quantity -= coins;
    if (inputs.isShort) {
      assets -= coins * price;
    } else if (_isFutures) {
      principal -= coins * price;
    } else {
      _repay(coins * price);
    }
  }

  /// Uses [money] for the debt of a margin long, or as margin. Returns what
  /// is left after the last debt.
  double _secure(double money) {
    if (_isMarginLong) return _repay(money);
    assets += money;
    return 0;
  }

  double _repay(double money) {
    final toInterest = math.min(money, interest);
    interest -= toInterest;
    final toPrincipal = math.min(money - toInterest, principal);
    principal -= toPrincipal;
    return money - toInterest - toPrincipal;
  }
}

/// What a position needs today for a distance to liquidation of some level.
class DcaNeed {
  const DcaNeed({
    required this.distancePercent,
    required this.levelPrice,
    required this.money,
    required this.coins,
  });

  final double distancePercent;

  /// The price at which the distance is exactly the level; 0 without debt.
  final double levelPrice;

  /// Debt to repay for a margin long, margin to add for the others.
  final double money;

  /// The alternative to [money]: coins to close.
  final double coins;

  bool get isSafe => money <= 0;
}

DcaNeed dcaNeed(DcaInputs inputs) {
  final DcaInputs(:rule, :threshold, :price, :guard) = inputs;
  final level = guard.levelPercent;
  double of(
    double Function(
      double, {
      required double price,
      required double quantity,
      required double assets,
      required double debt,
    })
    amount,
  ) => amount(
    level,
    price: price,
    quantity: inputs.quantity,
    assets: inputs.openingAssets,
    debt: inputs.openingDebt,
  );
  return DcaNeed(
    distancePercent: rule.distancePercent(price, threshold),
    levelPrice: rule.priceAt(threshold, level),
    money: of(rule.moneyFor),
    coins: of(rule.coinsFor),
  );
}

/// Net assets if [last] is simply held until the coin costs [price], without
/// further interest; null when that price liquidates it.
double? dcaHoldNetAssets(DcaMonth last, double price) =>
    last.rule.touches(price, last.thresholdAfter)
    ? null
    : last.netAssetsAt(price);

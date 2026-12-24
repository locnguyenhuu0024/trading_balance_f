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
  final DcaInputs(:cash, :loan, :isShort, :kind) = inputs;
  final isFutures = kind == DcaKind.futures;
  final rule = DcaRule(
    kind: kind,
    isShort: isShort,
    ratio: inputs.ratio,
    maintenance: inputs.maintenance,
  );
  final side = isShort ? -1 : 1;
  var quantity = inputs.quantity;
  var cost = inputs.entry == null ? null : quantity * inputs.entry!;
  // A contract is counted as if its value had been bought on credit, or sold
  // for money: net assets are then coins, plus assets, minus debt for all.
  var assets = inputs.otherAssets + (isFutures && isShort ? cost! : 0);
  var principal = isFutures ? (isShort ? 0.0 : cost!) : inputs.principal;
  var interest = inputs.interest;
  var capital = cost == null ? null : assets - principal + side * cost;
  var previousPrice = inputs.price;
  var previous = DateTime.utc(
    inputs.start.year,
    inputs.start.month,
    inputs.start.day,
  );
  final months = <DcaMonth>[];
  DcaResult stop(int month, DateTime date, double price, double threshold) =>
      DcaResult(
        months: months,
        liquidation: DcaLiquidation(
          month: month,
          date: date,
          price: price,
          threshold: threshold,
          capital: capital,
        ),
      );

  for (final (month, date) in dcaDates(previous).indexed) {
    final price = prices[month];
    final borrowed =
        (isFutures ? 0 : principal) +
        (isFutures || isShort ? quantity * previousPrice : 0);
    interest +=
        borrowed *
        (inputs.ratePercent / 100) *
        date.difference(previous).inDays /
        365;
    previous = date;
    previousPrice = price;
    final before = rule.threshold(quantity, assets, principal + interest);
    if (rule.touches(price, before)) return stop(month, date, price, before);

    final added = cash + loan;
    quantity += added / price;
    if (cost != null) cost += added;
    if (capital != null) capital += cash;
    if (isShort) {
      assets += cash + added;
    } else if (isFutures) {
      assets += cash;
      principal += added;
    } else {
      principal += loan;
    }
    final after = rule.threshold(quantity, assets, principal + interest);
    months.add(
      DcaMonth(
        date: date,
        price: price,
        quantity: quantity,
        cost: cost,
        assets: assets,
        principal: principal,
        interest: interest,
        capital: capital,
        thresholdBefore: before,
        thresholdAfter: after,
        rule: rule,
      ),
    );
    // Only a very large addition can move the threshold past the price.
    if (rule.touches(price, after)) return stop(month, date, price, after);
  }
  return DcaResult(months: months);
}

/// Net assets if [last] is simply held until the coin costs [price], without
/// further interest; null when that price liquidates it.
double? dcaHoldNetAssets(DcaMonth last, double price) =>
    last.rule.touches(price, last.thresholdAfter)
    ? null
    : last.netAssetsAt(price);

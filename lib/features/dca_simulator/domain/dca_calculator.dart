import 'dca_models.dart';
import 'dca_scenarios.dart';

/// Prices at which net assets are shown once the DCA has ended.
const dcaHoldPrices = <double>[60, 100, 150, 200, 250, 300, 400, 500];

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
  final DcaInputs(:cash, :loan, :ratio) = inputs;
  var quantity = inputs.quantity;
  var cost = inputs.entry == null ? null : quantity * inputs.entry!;
  var principal = inputs.principal;
  var interest = inputs.interest;
  var capital = cost == null ? null : cost - principal;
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
    interest +=
        principal *
        (inputs.ratePercent / 100) *
        date.difference(previous).inDays /
        365;
    previous = date;
    final before = ratio * (principal + interest) / quantity;
    if (price <= before) return stop(month, date, price, before);

    quantity += (cash + loan) / price;
    if (cost != null) cost += cash + loan;
    principal += loan;
    if (capital != null) capital += cash;
    final after = ratio * (principal + interest) / quantity;
    months.add(
      DcaMonth(
        date: date,
        price: price,
        quantity: quantity,
        cost: cost,
        principal: principal,
        interest: interest,
        capital: capital,
        thresholdBefore: before,
        thresholdAfter: after,
      ),
    );
    // Only a very large loan can lift the threshold over the price.
    if (price <= after) return stop(month, date, price, after);
  }
  return DcaResult(months: months);
}

/// Net assets if [last] is simply held until SOL costs [price], without
/// further interest; null when the price is at or below the threshold.
double? dcaHoldNetAssets(DcaMonth last, double price) =>
    price <= last.thresholdAfter ? null : last.quantity * price - last.debt;

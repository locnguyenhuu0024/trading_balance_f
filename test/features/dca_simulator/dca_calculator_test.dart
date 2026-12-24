import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_calculator.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_scenarios.dart';

/// A made-up position. Every expected figure comes from a separate Python run
/// of the same formulas, never from this code.
DcaInputs position({
  double? entry = 70,
  double principal = 300,
  double interest = 2,
  double cash = 200,
  double loan = 200,
  double ratio = 1.05,
  DateTime? start,
}) => DcaInputs(
  quantity: 10,
  entry: entry,
  principal: principal,
  interest: interest,
  start: start ?? DateTime.utc(2027),
  cash: cash,
  loan: loan,
  ratio: ratio,
);

DcaResult run(DcaScenario scenario, [DcaInputs? inputs]) =>
    simulateDca(inputs ?? position(), scenario.prices(dcaPathBasePrice));

Matcher near(double value) => closeTo(value, 1e-6);

void main() {
  group('threshold', () {
    test('D stops before month 9 and E before month 11', () {
      for (final (scenario, month, price, threshold, capital) in [
        (DcaScenario.d, 8, 35.0, 43.989954, 2000.0),
        (DcaScenario.e, 10, 18.0, 18.452300, 2400.0),
      ]) {
        final result = run(scenario);
        final stop = result.liquidation;
        expect(stop, isNotNull, reason: scenario.letter);
        expect(result.months, hasLength(month));
        expect(stop!.month, month);
        expect(stop.date, DateTime.utc(2027, month + 1, 15));
        expect(stop.price, price);
        expect(stop.threshold, near(threshold));
        expect(stop.capital, near(capital));
      }
    });

    test('a price equal to the threshold touches it', () {
      // No interest, so the first threshold is exactly 1.05 * 300 / 10.
      const threshold = 1.05 * 300 / 10;
      DcaResult at(double price) => simulateDca(
        DcaInputs(
          quantity: 10,
          entry: 70,
          principal: 300,
          interest: 0,
          ratePercent: 0,
          start: DateTime.utc(2027),
        ),
        [price, ...List.filled(11, 100)],
      );
      final touched = at(threshold);
      expect(touched.months, isEmpty);
      expect(touched.liquidation!.month, 0);
      expect(touched.liquidation!.capital, near(400));
      expect(at(threshold + 0.01).isOpen, isTrue);
    });

    test('a higher ratio stops D and E one month earlier', () {
      for (final (scenario, month, threshold) in [
        (DcaScenario.d, 7, 49.834881),
        (DcaScenario.e, 9, 20.563866),
      ]) {
        final stop = run(scenario, position(ratio: 1.1)).liquidation!;
        expect(stop.month, month);
        expect(stop.threshold, near(threshold));
      }
    });

    test('a loan that lifts the threshold over the price stops at once', () {
      final result = run(DcaScenario.a, position(cash: 0, loan: 5000));
      expect(result.months, hasLength(1));
      expect(result.liquidation!.month, 0);
      expect(result.liquidation!.threshold, near(55.181433));
      expect(result.liquidation!.capital, near(400));
    });
  });

  test('A, B and C end with the reference figures', () {
    for (final (scenario, q, entry, threshold, net, profit, roi, leverage) in [
      (
        DcaScenario.a,
        100.811175,
        54.557444,
        29.587759,
        9256.601263,
        6456.601263,
        230.592902,
        1.306888,
      ),
      (
        DcaScenario.b,
        56.808798,
        96.815990,
        52.505542,
        8521.019815,
        5721.019815,
        204.322136,
        1.333380,
      ),
      (
        DcaScenario.c,
        93.603955,
        58.758201,
        31.865926,
        2588.289689,
        -211.710311,
        -7.561083,
        2.097535,
      ),
    ]) {
      final result = run(scenario);
      expect(result.isOpen, isTrue, reason: scenario.letter);
      expect(result.months, hasLength(12));
      final last = result.months.last;
      expect(last.quantity, near(q));
      expect(last.entry, near(entry));
      expect(last.thresholdAfter, near(threshold));
      expect(last.netAssets, near(net));
      expect(last.profit, near(profit));
      expect(last.roiPercent, near(roi));
      expect(last.leverage, near(leverage));
      expect(last.capital, near(2800));
      expect(last.debt, near(2840.739726));
      expect(last.interest, near(140.739726));
      expect(last.breakEven, closeTo(entry + 140.739726 / q, 2e-6));
      expect(last.marginLevel, near(last.marketValue / 2840.739726));
    }
  });

  test('the first month of A counts 14 days of interest', () {
    final first = run(DcaScenario.a).months.first;
    expect(first.date, DateTime.utc(2027, 1, 15));
    expect(first.interest, near(3.150685));
    expect(first.thresholdBefore, near(31.830822));
    expect(first.thresholdAfter, near(30.586265));
    expect(first.netAssets, near(446.849315));
    expect(first.roiPercent, near(-25.525114));
    expect(first.distancePercent, near((1 - 30.586265 / 55) * 100));
  });

  test('without a new loan D lasts all twelve months', () {
    final result = run(DcaScenario.d, position(loan: 0));
    expect(result.isOpen, isTrue);
    expect(result.months.last.profit, near(-200.822520));
    expect(result.months.last.thresholdAfter, near(7.109056));
  });

  test('holding after the last DCA', () {
    final last = run(DcaScenario.a).months.last;
    expect(dcaHoldNetAssets(last, 500), near(47564.847729));
    expect(dcaHoldNetAssets(last, 29), isNull);
    expect(dcaHoldPrices, [60, 100, 150, 200, 250, 300, 400, 500]);
  });

  test('an unknown entry leaves out only what depends on it', () {
    final last = run(DcaScenario.a, position(entry: null)).months.last;
    expect(last.netAssets, near(9256.601263));
    expect(last.thresholdAfter, near(29.587759));
    expect([
      last.entry,
      last.breakEven,
      last.capital,
      last.profit,
      last.roiPercent,
    ], everyElement(isNull));
    expect(
      run(DcaScenario.d, position(entry: null)).liquidation!.capital,
      isNull,
    );
  });

  test('capital that is not positive has no ROI', () {
    final first = run(DcaScenario.a, position(entry: 5)).months.first;
    expect(first.capital, near(-50));
    expect(first.roiPercent, isNull);
  });

  test('no debt has no margin level and a zero threshold', () {
    final last = run(
      DcaScenario.a,
      position(principal: 0, interest: 0, loan: 0),
    ).months.last;
    expect(last.thresholdAfter, 0);
    expect(last.marginLevel, isNull);
    expect(last.leverage, near(1));
  });

  test('dates are the first twelve 15ths after the start', () {
    expect(
      dcaDates(DateTime.utc(2026, 12, 24)).first,
      DateTime.utc(2027, 1, 15),
    );
    expect(
      dcaDates(DateTime.utc(2027, 1, 14)).first,
      DateTime.utc(2027, 1, 15),
    );
    expect(
      dcaDates(DateTime.utc(2027, 1, 15)).first,
      DateTime.utc(2027, 2, 15),
    );
    expect(
      dcaDates(DateTime.utc(2027, 12, 31)).last,
      DateTime.utc(2028, 12, 15),
    );
  });
}

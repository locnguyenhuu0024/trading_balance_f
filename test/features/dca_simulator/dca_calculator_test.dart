import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_calculator.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_scenarios.dart';

import 'dca_fixtures.dart';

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
    expect(dcaHoldPrices('SOL', 57.98), [
      60, 100, 150, 200, 250, 300, 400, 500, //
    ]);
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

  group('other kinds', () {
    DcaInputs contract({required bool isShort}) => DcaInputs(
      kind: DcaKind.futures,
      isShort: isShort,
      quantity: 2,
      entry: 2500,
      price: 2400,
      otherAssets: 500,
      ratePercent: isShort ? 0 : 10.95,
      start: DateTime.utc(2027),
    );
    final borrowed = DcaInputs(
      isShort: true,
      quantity: 2,
      entry: 2500,
      price: 2400,
      otherAssets: 5500,
      start: DateTime.utc(2027),
    );

    void stops(DcaInputs inputs, Map<DcaScenario, (int, double, double)> at) {
      for (final MapEntry(key: scenario, value: (month, threshold, capital))
          in at.entries) {
        final result = simulateDca(inputs, scenario.prices(2400));
        final stop = result.liquidation;
        expect(stop?.month, month - 1, reason: scenario.letter);
        expect(result.months, hasLength(month - 1));
        expect(stop!.threshold, near(threshold));
        expect(stop.capital, near(capital));
      }
    }

    test('futures long', () {
      final inputs = contract(isShort: false);
      final last = simulateDca(inputs, DcaScenario.b.prices(2400)).months.last;
      expect(last.quantity, near(3.130823));
      expect(last.thresholdAfter, near(2623.156472));
      expect(last.netAssets, near(17747.630031));
      expect(last.profit, near(14847.630031));
      expect(last.interest, near(1271.574717));
      expect(last.netAssetsAt(last.breakEven!), near(2900));
      expect(last.debt, isNull);
      expect(last.distancePercent, greaterThan(0));
      stops(inputs, {
        DcaScenario.a: (2, 2201.674741, 700),
        DcaScenario.c: (2, 2232.972694, 700),
        DcaScenario.d: (8, 2445.695075, 1900),
        DcaScenario.e: (1, 2271.437186, 500),
      });
    });

    test('futures short', () {
      final inputs = contract(isShort: true);
      final last = simulateDca(inputs, DcaScenario.e.prices(2400)).months.last;
      expect(last.quantity, near(6.226248));
      expect(last.thresholdAfter, near(2029.603701));
      expect(last.netAssets, near(8576.355970));
      expect(last.profit, near(5676.355970));
      expect(last.netAssetsAt(last.breakEven!), near(2900));
      expect(last.distancePercent, greaterThan(0));
      expect(dcaHoldNetAssets(last, 2100), isNull);
      expect(dcaHoldNetAssets(last, 600), greaterThan(last.netAssets));
      stops(inputs, {
        DcaScenario.a: (7, 2665.477571, 1700),
        DcaScenario.b: (2, 2824.845460, 700),
        DcaScenario.c: (3, 2846.650807, 900),
        DcaScenario.d: (1, 2736.318408, 500),
      });
    });

    test('margin short', () {
      final last = simulateDca(
        borrowed,
        DcaScenario.e.prices(2400),
      ).months.last;
      expect(last.thresholdAfter, near(1873.942453));
      expect(last.netAssets, near(8148.748266));
      expect(last.profit, near(5248.748266));
      expect(last.interest, near(427.607703));
      expect(last.netAssetsAt(last.breakEven!), near(2900));
      expect(last.marginLevel, greaterThan(1.05));
      stops(borrowed, {
        DcaScenario.a: (6, 2438.890276, 1500),
        DcaScenario.b: (1, 2609.842140, 500),
        DcaScenario.c: (1, 2609.842140, 500),
        DcaScenario.d: (1, 2609.842140, 500),
      });
    });
  });

  group('handling near liquidation', () {
    DcaResult handled(
      DcaInputs inputs,
      DcaScenario scenario,
      DcaHandling handling,
    ) => simulateDca(
      dcaGuarded(inputs, DcaGuard(handling: handling)),
      scenario.prices(inputs.price),
    );

    /// Net assets, closed coins, added money; null is a liquidation.
    void check(
      DcaInputs inputs,
      Map<(DcaScenario, DcaHandling), (double, double, double)> expected,
    ) {
      for (final MapEntry(key: (scenario, way), value: (net, closed, added))
          in expected.entries) {
        final reason = '${scenario.letter} ${way.name}';
        final result = handled(inputs, scenario, way);
        expect(result.isOpen, isTrue, reason: reason);
        final last = result.months.last;
        final actions = [
          result.opening,
          for (final month in result.months) month.action,
        ].nonNulls;
        expect(last.netAssets, near(net), reason: reason);
        expect(
          actions.fold(0.0, (sum, a) => sum + a.closed),
          near(closed),
          reason: reason,
        );
        expect(
          actions.fold(0.0, (sum, a) => sum + a.added),
          near(added),
          reason: reason,
        );
        expect(
          last.capital,
          near(
            inputs.quantity * inputs.entry! * (inputs.isShort ? -1 : 1) +
                inputs.openingAssets -
                inputs.openingPrincipal +
                2400 +
                added,
          ),
          reason: reason,
        );
        expect(
          last.netAssetsAt(last.breakEven!),
          near(last.capital!),
          reason: reason,
        );
      }
    }

    test('a margin long', () {
      check(dcaMarginLong, {
        (DcaScenario.a, DcaHandling.noLoan): (8721.669756, 0, 0),
        (DcaScenario.a, DcaHandling.protect): (8185.776343, 0, 0),
        (DcaScenario.b, DcaHandling.reduce): (8521.019815, 0, 0),
        (DcaScenario.d, DcaHandling.reduce): (1571.220997, 9.679839, 0),
        (DcaScenario.d, DcaHandling.topUp): (1920.486291, 0, 206.631229),
        (DcaScenario.e, DcaHandling.noLoan): (644.915083, 0, 0),
        (DcaScenario.e, DcaHandling.protect): (663.257049, 0, 0),
      });
      for (final (way, threshold) in [
        (DcaHandling.none, 43.989954),
        (DcaHandling.noLoan, 41.328855),
        (DcaHandling.protect, 37.526147),
      ]) {
        final stop = handled(dcaMarginLong, DcaScenario.d, way).liquidation!;
        expect(stop.month, 8);
        expect(stop.threshold, near(threshold));
        expect(stop.capital, near(2000));
      }
    });

    test('contracts close to liquidation are handled on the first day', () {
      check(dcaFuturesLong, {
        (DcaScenario.a, DcaHandling.reduce): (7766.567032, 1.588138, 0),
        (DcaScenario.b, DcaHandling.topUp): (18747.630031, 0, 1000),
        (DcaScenario.d, DcaHandling.reduce): (1797.735926, 2.093326, 0),
        (DcaScenario.e, DcaHandling.reduce): (614.859329, 1.588138, 0),
      });
      final spent = handled(dcaFuturesLong, DcaScenario.a, DcaHandling.topUp);
      expect(spent.opening!.added, near(1000));
      expect(spent.liquidation!.month, 2);
      expect(spent.liquidation!.threshold, near(1604.924230));
      expect(spent.liquidation!.capital, near(1900));
      // An empty reserve does nothing today.
      final empty = simulateDca(
        dcaGuarded(
          dcaFuturesLong,
          const DcaGuard(handling: DcaHandling.topUp, reserve: 0),
        ),
        DcaScenario.b.prices(2400),
      );
      expect(empty.opening, isNull);
      // Without the own cash there is nothing these ways could do today.
      expect(
        handled(dcaFuturesLong, DcaScenario.b, DcaHandling.protect).opening,
        isNull,
      );
      check(dcaFuturesShort, {
        (DcaScenario.c, DcaHandling.reduce): (1801.135372, 2.349451, 0),
        (DcaScenario.e, DcaHandling.reduce): (6754.558471, 1.048396, 0),
        (DcaScenario.e, DcaHandling.topUp): (9347.555970, 0, 771.2),
        (DcaScenario.e, DcaHandling.noLoan): (8435.615561, 0, 0),
      });
      check(dcaMarginShort, {
        (DcaScenario.c, DcaHandling.reduce): (1537.928628, 2.582820, 0),
        (DcaScenario.e, DcaHandling.reduce): (6223.577508, 1.200913, 0),
        (DcaScenario.e, DcaHandling.protect): (7889.708886, 0, 0),
      });
    });

    test('closing a part keeps net assets and the average entry', () {
      final months = handled(
        dcaMarginLong,
        DcaScenario.d,
        DcaHandling.reduce,
      ).months;
      final at = months.indexWhere((m) => (m.action?.closed ?? 0) > 0);
      final month = months[at];
      final earlier = months[at - 1];
      expect(month.distancePercent, near(30));
      expect(month.quantity, near(earlier.quantity - month.action!.closed));
      expect(month.entry, near(earlier.entry!));
      final days = month.date.difference(earlier.date).inDays;
      expect(
        month.netAssets,
        near(
          earlier.netAssetsAt(month.price) -
              earlier.principal * .1 * days / 365 +
              200,
        ),
      );
    });

    test('an unknown entry changes only what depends on it', () {
      final last = run(
        DcaScenario.e,
        dcaGuarded(
          position(entry: null),
          const DcaGuard(handling: DcaHandling.protect),
        ),
      ).months.last;
      expect(last.netAssets, near(663.257049));
      expect([last.capital, last.entry, last.profit], everyElement(isNull));
    });

    test('without debt the last cash buys coins', () {
      final result = simulateDca(
        dcaGuarded(
          position(principal: 100, interest: 0, loan: 5000),
          const DcaGuard(handling: DcaHandling.protect),
        ),
        List.filled(12, 100),
      );
      final first = result.months.first;
      expect(first.debt, near(0));
      // 200 in cash less 100 debt and 14 days of interest on it.
      expect(first.quantity, near(10 + (100 - 100 * .1 * 14 / 365) / 100));
      expect(first.thresholdAfter, 0);
    });
  });

  test('what a position needs today reaches exactly the level', () {
    for (final (inputs, distance, coins, money, levelPrice) in [
      (dcaMarginLong, 45.3087, 0.0, 0.0, 45.3),
      (dcaFuturesLong, 5.7789, 1.588138, 1156.8, 3230.437904),
      (dcaFuturesShort, 14.0133, 1.048396, 771.2, 2104.860314),
      (dcaMarginShort, 9.1270, 1.200913, 1052.0, 2014.652015),
    ]) {
      final need = dcaNeed(inputs);
      expect(need.distancePercent, closeTo(distance, 1e-4));
      expect(need.coins, near(coins));
      expect(need.money, near(money));
      expect(need.levelPrice, near(levelPrice));
      expect(need.isSafe, money == 0);
      if (need.isSafe) continue;

      final isLong = !inputs.isShort;
      final isFutures = inputs.kind == DcaKind.futures;
      double distanceWith({double coins = 0, double money = 0}) {
        final repays = isLong && !isFutures;
        final closed = coins * inputs.price;
        return inputs.rule.distancePercent(
          inputs.price,
          inputs.rule.threshold(
            inputs.quantity - coins,
            inputs.openingAssets + (repays ? 0 : money) - (isLong ? 0 : closed),
            inputs.openingDebt - (repays ? money : 0) - (isLong ? closed : 0),
          ),
        );
      }

      expect(distanceWith(coins: need.coins), near(30));
      expect(distanceWith(money: need.money), near(30));
      expect(distanceWith(coins: need.coins * .99), lessThan(30));
      expect(distanceWith(money: need.money * .99), lessThan(30));
    }
    // Repaying the debt of a margin long, at a level it does not reach yet.
    final need = dcaNeed(
      dcaGuarded(dcaMarginLong, const DcaGuard(levelPercent: 60)),
    );
    expect(need.money, near(302 - 57.98 * .4 * 10 / 1.05));
    expect(
      dcaMarginLong.rule.distancePercent(
        57.98,
        dcaMarginLong.rule.threshold(
          10 - need.coins,
          0,
          302 - need.coins * 57.98,
        ),
      ),
      near(60),
    );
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

import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_calculator.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_scenarios.dart';

void main() {
  test('paths equal the source at its price and follow the live price', () {
    for (final scenario in DcaScenario.values) {
      expect(scenario.basePrices, hasLength(dcaMonthCount));
      expect(scenario.prices(dcaPathBasePrice), scenario.basePrices);
    }
    final prices = DcaScenario.a.prices(69.576);
    expect(prices, [
      66, 54, 38.4, 38.4, 48, 72, 102, 84, 57.6, 74.4, 108, 144, //
    ]);
    final last = simulateDca(
      DcaInputs(
        quantity: 10,
        entry: 70,
        principal: 300,
        interest: 2,
        start: DateTime.utc(2027),
      ),
      prices,
    ).months.last;
    expect(last.netAssets, closeTo(9496.601263, 1e-6));
  });

  test('a typed price stays when the live price moves', () {
    final prices = DcaScenario.a.prices(69.576, {2: 30});
    expect(prices[2], 30);
    expect(prices[3], 38.4);
  });

  test('cheap coins keep five significant digits', () {
    expect(DcaScenario.a.prices(0.00001234).first, 0.000011706);
    expect(DcaScenario.a.prices(1.5).first, 1.4229);
    expect(DcaScenario.a.prices(2400).first, 2276.65);
  });

  test('hold prices follow the coin, except for SOL', () {
    expect(dcaHoldPrices('SOL', 80).first, 60);
    expect(dcaHoldPrices('ETH', 2400), [
      2500, 4100, 6200, 8300, 10000, 12000, 17000, 21000, //
    ]);
  });

  test('a very low live price never gives a zero price', () {
    expect(DcaScenario.e.prices(0.001), everyElement(greaterThan(0)));
  });

  test('typed numbers', () {
    expect(DcaField.price.parse('55,5'), 55.5);
    expect(DcaField.price.parse(' 55.5 '), 55.5);
    for (final text in ['', 'x', '0', '-1', '1.234,5', 'NaN', 'Infinity']) {
      expect(DcaField.price.parse(text), isNull, reason: text);
    }
    expect(DcaField.loan.parse('0'), 0);
    expect(DcaField.loan.parse('-1'), isNull);
    expect(DcaField.ratio.parse('0,99'), isNull);
    expect(DcaField.ratio.parse('2,01'), isNull);
    expect(DcaField.ratePercent.parse('100'), 100);
    expect(DcaField.ratePercent.parse('101'), isNull);
  });

  test('terms survive encoding; damaged ones give the defaults', () {
    final terms = const DcaTerms()
        .copyWith(cash: 150, loan: 0, ratePercent: 12.5)
        .withPrice('SOL', DcaScenario.b, 0, 70)
        .withPrice('ETH', DcaScenario.b, 11, 210.5);
    final decoded = DcaTerms.decode(terms.encode());
    expect(decoded.encode(), terms.encode());
    expect(decoded.typedPrices, {
      'SOL': {
        DcaScenario.b: {0: 70.0},
      },
      'ETH': {
        DcaScenario.b: {11: 210.5},
      },
    });
    final first = DcaTerms.decode(
      '{"cash":150,"loan":0,"ratePercent":12.5,"prices":{"b":{"0":70}}}',
    );
    expect(first.cash, 150);
    expect(first.fundingLongPercent, 10.95);
    expect(first.typedPrices, {
      'SOL': {
        DcaScenario.b: {0: 70.0},
      },
    });

    final defaults = const DcaTerms().encode();
    for (final json in [
      null,
      '',
      '{',
      '[]',
      '{}',
      '{"cash":-1,"loan":0,"ratePercent":1,"prices":{}}',
      '{"cash":1,"loan":0,"ratePercent":1,"prices":{"z":{}}}',
      '{"cash":1,"loan":0,"ratePercent":1,"prices":{"a":{"12":5}}}',
      '{"cash":1,"loan":0,"ratePercent":1,"prices":{"a":{"0":0}}}',
    ]) {
      expect(DcaTerms.decode(json).encode(), defaults, reason: '$json');
    }
  });
}

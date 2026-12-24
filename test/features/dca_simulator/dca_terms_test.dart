import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_scenarios.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/providers/dca_holdings_provider.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/providers/dca_simulator_provider.dart';
import 'package:trading_balance_f/main.dart' show WebStorageHelper;

import 'dca_exchange_fixtures.dart';
import 'dca_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  Future<void> position(ProviderContainer container) async {
    for (var i = 0; i < 200; i++) {
      if (container.read(dcaHoldingsProvider).current != null) return;
      await settle();
    }
    fail('The position was not read.');
  }

  group('stored terms', () {
    for (final isWeb in [false, true]) {
      test(
        'survive on ${isWeb ? 'web' : 'native'} without the position',
        () async {
          final preferences = await SharedPreferences.getInstance();
          Future<ProviderContainer> start() async {
            final storage = isWeb
                ? WebStorageHelper(preferences)
                : SecureStorageHelper(const FlutterSecureStorage());
            final container = ProviderContainer(
              overrides: [
                ...DcaExchanges(
                  hasOkx: false,
                  account: dcaAccount,
                  terms: storage,
                ).overrides(),
              ],
            );
            addTearDown(container.dispose);
            container
              ..listen(dcaHoldingsProvider, (_, _) {})
              ..listen(dcaTermsProvider, (_, _) {});
            await settle();
            return container;
          }

          var container = await start();
          expect(container.read(dcaTermsProvider)!.cash, 200);
          await position(container);
          final controller = container.read(dcaHoldingsProvider.notifier);
          controller.edit(
            container
                .read(dcaHoldingsProvider)
                .current!
                .copyWith(quantity: 777),
          );
          final terms = container.read(dcaTermsProvider.notifier);
          terms.update(
            container
                .read(dcaTermsProvider)!
                .copyWith(
                  cash: 150,
                  guard: const DcaGuard(
                    handling: DcaHandling.reduce,
                    levelPercent: 25,
                    reserve: 400,
                  ),
                ),
          );
          terms.setPrice('SOL', DcaScenario.a, 2, 30);
          terms.setPrice('ETH', DcaScenario.a, 2, 1500);
          await settle();

          final written = isWeb
              ? preferences.getString('DCA_SIMULATION')!
              : (await const FlutterSecureStorage().read(
                  key: 'DCA_SIMULATION',
                ))!;
          expect(written, isNot(contains('777')));
          for (final word in [
            'quantity',
            'entry',
            'principal',
            'interest',
            'binance',
          ]) {
            expect(written, isNot(contains(word)));
          }

          container = await start();
          final restored = container.read(dcaTermsProvider)!;
          expect(restored.cash, 150);
          expect(restored.guard.handling, DcaHandling.reduce);
          expect(restored.guard.levelPercent, 25);
          expect(restored.guard.reserve, 400);
          expect(restored.typedPrices, {
            'SOL': {
              DcaScenario.a: {2: 30.0},
            },
            'ETH': {
              DcaScenario.a: {2: 1500.0},
            },
          });
          await position(container);
          expect(container.read(dcaHoldingsProvider).current!.quantity, 10);
          container.read(dcaTermsProvider.notifier).reset();
          await settle();
          expect((await start()).read(dcaTermsProvider)!.cash, 200);
        },
      );
    }

    test('from before the handling are still read', () {
      final data = jsonDecode(const DcaTerms(cash: 5).encode()) as Map
        ..remove('handling')
        ..remove('levelPercent')
        ..remove('reserve');
      final terms = DcaTerms.decode(jsonEncode(data));
      expect(terms.cash, 5);
      expect(terms.guard.handling, DcaHandling.none);
      expect(terms.guard.levelPercent, 30);
      // Out of range, so the whole is replaced.
      expect(DcaTerms.decode(jsonEncode({...data, 'handling': 'x'})).cash, 200);
    });

    test('a storage that fails keeps the values in use', () async {
      final controller = DcaTermsController(_BrokenStorage());
      addTearDown(controller.dispose);
      await settle();
      controller.update(const DcaTerms(cash: 5));
      await settle();
      controller.update(const DcaTerms(cash: 6));
      await settle();
      DcaTerms? kept;
      controller.addListener((terms) => kept = terms)();
      expect(kept!.cash, 6);
    });
  });
}

class _BrokenStorage extends SecureStorageHelper {
  _BrokenStorage() : super(const FlutterSecureStorage());
  @override
  Future<String?> getDcaSimulationJson() async => throw StateError('broken');
  @override
  Future<void> saveDcaSimulationJson(String json) async =>
      throw StateError('broken');
}

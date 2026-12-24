import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/core/exchange/scoped_read.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/features/dca_simulator/data/dca_position_source.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_scenarios.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/providers/dca_simulator_provider.dart';
import 'package:trading_balance_f/main.dart' show WebStorageHelper;

import 'dca_fixtures.dart';

final _now = DateTime.utc(2027, 1, 1, 9, 30);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  ProviderContainer open(
    DcaAccountAdapter adapter, {
    DcaCosts? costs,
    String connection = 'binance',
  }) {
    final container = ProviderContainer(
      overrides: dcaOverrides(adapter, costs: costs, connection: connection),
    );
    addTearDown(container.dispose);
    container.listen(dcaPositionProvider, (_, _) {});
    return container;
  }

  group('account row', () {
    test('without a usable long gives the reason', () {
      for (final (account, problem) in [
        (dcaAccount(row: false), DcaPositionProblem.noPosition),
        (dcaAccount(base: '0'), DcaPositionProblem.noPosition),
        (dcaAccount(base: '-3'), DcaPositionProblem.short),
        (dcaAccount(row: false, wallet: false), DcaPositionProblem.failed),
        (
          dcaAccount(row: false, wallet: null),
          DcaPositionProblem.marginUnavailable,
        ),
        (dcaAccount(base: null), DcaPositionProblem.failed),
        (dcaAccount(price: '0'), DcaPositionProblem.failed),
        (dcaAccount(borrowed: 'x'), DcaPositionProblem.failed),
      ]) {
        expect(dcaPositionFromAccount(account, _now), (null, problem));
      }
    });

    test('gives the inputs of the simulation', () {
      final (position, problem) = dcaPositionFromAccount(dcaAccount(), _now);
      expect(problem, isNull);
      expect(position!.quantity, 10);
      expect(position.principal, 300);
      expect(position.interest, 2);
      expect(position.price, 57.98);
      expect(position.ratio, closeTo(1.05, 1e-9));
      expect(position.ruleSource, DcaRuleSource.liquidation);
      expect(position.freeQuote, 0);
      expect(position.start, DateTime.utc(2027));
      expect(position.entry, isNull);
    });

    test('an implausible liquidation price falls back to 1.05', () {
      for (final text in ['0', '5', '80', 'x']) {
        final (position, _) = dcaPositionFromAccount(
          dcaAccount(liquidation: text),
          _now,
        );
        expect(position!.ratio, 1.05, reason: text);
        expect(position.ruleSource, DcaRuleSource.usual);
      }
    });

    test('free USDT and a missing debt', () {
      final (free, _) = dcaPositionFromAccount(
        dcaAccount(quoteNet: '-252'),
        _now,
      );
      expect(free!.freeQuote, closeTo(50, 1e-9));
      final (none, _) = dcaPositionFromAccount(
        dcaAccount(borrowed: '0', interest: '0', quoteNet: '0'),
        _now,
      );
      expect(none!.debt, 0);
      expect(none.ratio, 1.05);
    });
  });

  group('reading', () {
    test('opening reads once and gives the position with its entry', () async {
      final adapter = DcaAccountAdapter(dcaAccount);
      final costs = DcaCosts();
      final container = open(adapter, costs: costs);
      await settle();
      final state = container.read(dcaPositionProvider);
      expect(adapter.accountReads, 1);
      expect(costs.runs, 1);
      expect(state.current!.quantity, 10);
      expect(state.current!.entry, 70);
      expect(state.readAt, _now);
      expect(state.loading || state.loadingEntry || state.isEdited, isFalse);
      final inputs = state.current!.inputs(const DcaTerms());
      expect((inputs.cash, inputs.loan, inputs.ratePercent), (200, 200, 10));
    });

    test('a value held by another screen is not used', () async {
      var base = '10';
      final adapter = DcaAccountAdapter(() => dcaAccount(base: base));
      final container = ProviderContainer(overrides: dcaOverrides(adapter));
      addTearDown(container.dispose);
      container.listen(
        scopedAccountProvider(container.read(exchangeScopeProvider)),
        (_, _) {},
      );
      await settle();
      expect(adapter.accountReads, 1);

      base = '12';
      container.listen(dcaPositionProvider, (_, _) {});
      await settle();
      expect(adapter.accountReads, 2);
      expect(container.read(dcaPositionProvider).current!.quantity, 12);

      base = '13';
      await container.read(dcaPositionProvider.notifier).load();
      expect(adapter.accountReads, 3);
      expect(container.read(dcaPositionProvider).current!.quantity, 13);
    });

    test('failures give a reason and drop the old figures', () async {
      final adapter = DcaAccountAdapter(dcaAccount);
      final container = open(adapter);
      await settle();
      adapter.reply = () => throw StateError('down');
      await container.read(dcaPositionProvider.notifier).load();
      var state = container.read(dcaPositionProvider);
      expect(state.problem, DcaPositionProblem.failed);
      expect(state.current, isNull);

      adapter.failure = ExchangeFailureKind.credential;
      await container.read(dcaPositionProvider.notifier).load();
      state = container.read(dcaPositionProvider);
      expect(state.problem, DcaPositionProblem.credential);
    });

    test('OKX makes no read', () async {
      final adapter = DcaAccountAdapter(dcaAccount);
      final container = open(adapter, connection: defaultConnectionId);
      await settle();
      expect(adapter.accountReads, 0);
      expect(
        container.read(dcaPositionProvider).problem,
        DcaPositionProblem.notBinance,
      );
    });

    test('a late result of another connection is dropped', () async {
      final reply = Completer<AccountSnapshot>();
      final container = open(DcaAccountAdapter(() => reply.future));
      await settle();
      expect(container.read(dcaPositionProvider).loading, isTrue);
      container.read(selectedConnectionIdProvider.notifier).state =
          defaultConnectionId;
      await settle();
      reply.complete(dcaAccount());
      await settle();
      final state = container.read(dcaPositionProvider);
      expect(state.problem, DcaPositionProblem.notBinance);
      expect(state.current, isNull);
    });

    test('the position is there while the entry is still read', () async {
      final gate = Completer<void>();
      final container = open(
        DcaAccountAdapter(dcaAccount),
        costs: DcaCosts(gate: gate.future),
      );
      await settle();
      var state = container.read(dcaPositionProvider);
      expect(state.loadingEntry, isTrue);
      expect(state.current!.entry, isNull);

      final controller = container.read(dcaPositionProvider.notifier);
      controller.edit(state.current!.copyWith(quantity: 11));
      gate.complete();
      await settle();
      state = container.read(dcaPositionProvider);
      expect(state.current!.quantity, 11);
      expect(state.current!.entry, 70);
      expect(state.live!.quantity, 10);
      expect(state.isEdited, isTrue);

      await controller.load();
      expect(container.read(dcaPositionProvider).isEdited, isFalse);
      expect(container.read(dcaPositionProvider).current!.quantity, 10);
    });

    test('an unknown or partial entry is told apart', () async {
      var container = open(
        DcaAccountAdapter(dcaAccount),
        costs: DcaCosts(average: null),
      );
      await settle();
      var state = container.read(dcaPositionProvider);
      expect(state.current!.entry, isNull);
      expect(state.loadingEntry, isFalse);

      container = open(
        DcaAccountAdapter(dcaAccount),
        costs: DcaCosts(quantity: 8),
      );
      await settle();
      state = container.read(dcaPositionProvider);
      expect(state.entry!.coverage, closeTo(0.8, 1e-9));
    });
  });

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
                ...dcaOverrides(DcaAccountAdapter(dcaAccount)),
                secureStorageProvider.overrideWithValue(storage),
              ],
            );
            addTearDown(container.dispose);
            container
              ..listen(dcaPositionProvider, (_, _) {})
              ..listen(dcaTermsProvider, (_, _) {});
            await settle();
            return container;
          }

          var container = await start();
          expect(container.read(dcaTermsProvider)!.cash, 200);
          final position = container.read(dcaPositionProvider.notifier);
          position.edit(
            container
                .read(dcaPositionProvider)
                .current!
                .copyWith(quantity: 777),
          );
          final terms = container.read(dcaTermsProvider.notifier);
          terms.update(container.read(dcaTermsProvider)!.copyWith(cash: 150));
          terms.setPrice(DcaScenario.a, 2, 30);
          await settle();

          final written = isWeb
              ? preferences.getString('DCA_SIMULATION')!
              : (await const FlutterSecureStorage().read(
                  key: 'DCA_SIMULATION',
                ))!;
          expect(written, isNot(contains('777')));
          for (final word in ['quantity', 'entry', 'principal', 'interest']) {
            expect(written, isNot(contains(word)));
          }

          container = await start();
          final restored = container.read(dcaTermsProvider)!;
          expect(restored.cash, 150);
          expect(restored.typedPrices, {
            'SOL': {
              DcaScenario.a: {2: 30.0},
            },
          });
          expect(container.read(dcaPositionProvider).current!.quantity, 10);
          container.read(dcaTermsProvider.notifier).reset();
          await settle();
          expect((await start()).read(dcaTermsProvider)!.cash, 200);
        },
      );
    }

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

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/features/dca_simulator/data/dca_holdings.dart';
import 'package:trading_balance_f/features/dca_simulator/data/dca_position_source.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/providers/dca_holdings_provider.dart';
import 'package:trading_balance_f/features/orders/presentation/providers/order_provider.dart';

import 'dca_exchange_fixtures.dart';
import 'dca_fixtures.dart';

final _now = DateTime.utc(2027, 1, 1, 9, 30);

Matcher _near(double value) => closeTo(value, value.abs() * 1e-9 + 1e-9);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OKX rows', () {
    DcaHolding map(Map<String, dynamic> row) =>
        dcaOkxHoldings([row], dcaContractsById(), _now).single;

    test('contracts: the size counts and today meets the liquidation', () {
      for (final (row, product, isShort, stop) in [
        (dcaOkxSwap(), DcaProduct.isolatedFutures, false, 2262.0),
        (
          dcaOkxSwap(pos: '-20', liqPx: '2735'),
          DcaProduct.isolatedFutures,
          true,
          2735.0,
        ),
        (
          dcaOkxSwap(posSide: 'short', liqPx: '2735'),
          DcaProduct.isolatedFutures,
          true,
          2735.0,
        ),
        (
          dcaOkxSwap(mode: 'cross', margin: '', liqPx: '1800'),
          DcaProduct.crossFutures,
          false,
          1800.0,
        ),
        (
          dcaOkxSwap(mode: 'cross', margin: '', pos: '-20', liqPx: '3100'),
          DcaProduct.crossFutures,
          true,
          3100.0,
        ),
        (
          dcaOkxSwap(type: 'FUTURES', id: 'ETH-USDT-270326'),
          DcaProduct.isolatedFutures,
          false,
          2262.0,
        ),
      ]) {
        final holding = map(row);
        final position = holding.position!;
        expect(holding.product, product);
        expect(holding.pair, 'ETH/USDT');
        expect(holding.isShort, isShort);
        expect(position.isShort, isShort);
        expect(position.kind, DcaKind.futures);
        expect(position.quantity, _near(2));
        expect(position.entry, 2500);
        expect(position.threshold, _near(stop));
        expect(position.ruleSource, DcaRuleSource.liquidation);
        expect(position.isCollateralAssumed, isFalse);
        expect(position.distancePercent, greaterThan(0));
        expect(position.profit, _near(isShort ? 200 : -200));
        if (!product.isCross) expect(position.otherAssets, 500);
      }
    });

    test('contracts without a liquidation price', () {
      final isolated = map(dcaOkxSwap(liqPx: '')).position!;
      expect(isolated.maintenance, _near(0.004));
      expect(isolated.ruleSource, DcaRuleSource.maintenance);
      expect(isolated.isCollateralAssumed, isFalse);
      final cross = map(
        dcaOkxSwap(mode: 'cross', margin: '', liqPx: ''),
      ).position!;
      expect(cross.otherAssets, 480);
      expect(cross.isCollateralAssumed, isTrue);
      final bare = map(dcaOkxSwap(liqPx: '', mmr: '')).position!;
      expect(bare.maintenance, 0.005);
      expect(bare.ruleSource, DcaRuleSource.usual);
    });

    test('margin, long and short, isolated and cross', () {
      for (final (row, product, isShort, stop) in [
        (dcaOkxMargin(), DcaProduct.isolatedMargin, false, 2100.0),
        (
          dcaOkxMargin(ccy: 'ETH', margin: '0.4', mmr: '0.05'),
          DcaProduct.isolatedMargin,
          false,
          2100.0,
        ),
        (dcaOkxMargin(mode: 'cross'), DcaProduct.crossMargin, false, 2100.0),
        (
          dcaOkxMargin(isShort: true, liqPx: '2900'),
          DcaProduct.isolatedMargin,
          true,
          2900.0,
        ),
        (
          dcaOkxMargin(isShort: true, mode: 'cross', liqPx: '2900'),
          DcaProduct.crossMargin,
          true,
          2900.0,
        ),
      ]) {
        final holding = map(row);
        final position = holding.position!;
        expect(holding.product, product);
        expect(holding.isShort, isShort);
        expect(position.kind, DcaKind.margin);
        expect(position.quantity, 2);
        expect(position.ratio, inInclusiveRange(1.02, 1.03));
        expect(position.threshold, _near(stop));
        expect(position.principal, isShort ? 0 : 5000);
        expect(position.interest, _near(isShort ? 24 : 3));
      }
    });

    test('margin without a liquidation price uses the margin', () {
      final long = map(dcaOkxMargin(liqPx: '')).position!;
      expect(long.otherAssets, 1000);
      expect(long.isCollateralAssumed, isTrue);
      final short = map(dcaOkxMargin(isShort: true, liqPx: '')).position!;
      expect(short.otherAssets, 6000);
      expect(short.threshold, greaterThan(2400));
    });

    test('what cannot be simulated has a reason and no position', () {
      for (final (row, reason) in [
        (
          dcaOkxSwap(id: 'ETH-USD-SWAP', notional: '200'),
          DcaUnusable.coinMargined,
        ),
        (
          dcaOkxSwap(type: 'OPTION', id: 'ETH-USD-270326-3000-C'),
          DcaUnusable.option,
        ),
        (dcaOkxSwap(id: 'BAD-USDT-SWAP'), DcaUnusable.mismatch),
        (dcaOkxSwap(id: 'NEW-USDT-SWAP'), DcaUnusable.incomplete),
        (dcaOkxSwap(notional: ''), DcaUnusable.mismatch),
        (dcaOkxSwap(avgPx: ''), DcaUnusable.incomplete),
        (dcaOkxMargin(id: 'ETH-BTC'), DcaUnusable.coinQuoted),
        (dcaOkxMargin(pos: '3'), DcaUnusable.mismatch),
        (dcaOkxMargin(liabCcy: 'BTC'), DcaUnusable.incomplete),
      ]) {
        final holding = map(row);
        expect(holding.reason, reason, reason: '$row');
        expect(holding.position, isNull);
      }
      expect(dcaOkxHoldings([dcaOkxSwap(pos: '0')], const {}, _now), isEmpty);
    });
  });

  group('Binance futures', () {
    DcaHolding map(Map<String, dynamic> row, {String? mode = 'isolated'}) {
      final short = '${row['positionAmt']}'.startsWith('-');
      return dcaBinanceFuturesHoldings([
        ExchangePosition(
          key: InstrumentKey(
            exchange: ExchangeId.binance,
            product: 'SWAP',
            nativeId: row['symbol'] as String,
          ),
          productLabel: 'SWAP',
          side: short ? 'SHORT' : 'LONG',
          size: row['positionAmt'] as String,
          entry: row['entryPrice'] as String,
          mark: row['markPrice'] as String,
          liquidation: row['liquidationPrice'] as String,
          marginMode: mode,
          notional: row['notional'] as String,
          leverage: '10',
          native: row,
        ),
      ], _now).single;
    }

    test('long and short, isolated and cross', () {
      for (final (row, mode, isShort, stop) in [
        (dcaBinanceFuture(), 'isolated', false, 2260.0),
        (dcaBinanceFuture(), null, false, 2260.0),
        (
          dcaBinanceFuture(amount: '-2', stop: '2738'),
          'isolated',
          true,
          2738.0,
        ),
        (dcaBinanceFuture(stop: '1500', wallet: '0'), 'cross', false, 1500.0),
        (
          dcaBinanceFuture(amount: '-2', stop: '3300', wallet: '0'),
          'cross',
          true,
          3300.0,
        ),
      ]) {
        final holding = map(row, mode: mode);
        final position = holding.position!;
        expect(holding.pair, 'ETH/USDT');
        expect(holding.product.isCross, mode == 'cross');
        expect(position.isShort, isShort);
        expect(position.quantity, 2);
        expect(position.threshold, _near(stop));
        if (mode != 'cross') expect(position.otherAssets, 500);
      }
    });

    test('no liquidation price, wrong side, wrong value, coin quote', () {
      final far = map(
        dcaBinanceFuture(stop: '0', wallet: '0'),
        mode: 'cross',
      ).position!;
      expect(far.isCollateralAssumed, isTrue);
      expect(far.otherAssets, 480);
      final past = map(dcaBinanceFuture(stop: '2600')).position!;
      expect(past.ruleSource, DcaRuleSource.maintenance);
      expect(
        map(dcaBinanceFuture(notional: '480')).reason,
        DcaUnusable.mismatch,
      );
      expect(
        map(dcaBinanceFuture(symbol: 'ETHBTC')).reason,
        DcaUnusable.coinQuoted,
      );
      expect(map(dcaBinanceFuture(symbol: 'ETHUSDT_270326')).pair, 'ETH/USDT');
    });
  });

  group('Binance margin', () {
    test('an isolated short', () {
      final (holding, _) = dcaBinanceMarginHoldings(
        dcaAccount(
          base: '-10',
          borrowed: '0',
          interest: '0',
          quoteNet: '900',
          liquidation: '85',
        ),
        const {},
        _now,
      ).single;
      final position = holding.position!;
      expect(holding.isShort, isTrue);
      expect(position.quantity, 10);
      expect(position.otherAssets, 900);
      expect(position.ratio, _near(900 / 850));
      expect(position.threshold, _near(85));
    });

    test('the isolated SOL long keeps its inputs', () {
      final (holding, _) = dcaBinanceMarginHoldings(
        dcaAccount(quoteNet: '-252'),
        const {},
        _now,
      ).single;
      final position = holding.position!;
      expect(holding.pair, 'SOL/USDT');
      expect(position.kind, DcaKind.margin);
      expect(position.quantity, 10);
      expect(position.principal, 300);
      expect(position.interest, 2);
      expect(position.otherAssets, 0);
      expect(position.freeQuote, _near(50));
      expect(position.ratio, _near(1.05));
      expect(position.threshold, _near(31.71));
      expect(position.start, DateTime.utc(2027));
    });

    DcaHolding? isolated(AccountSnapshot account) =>
        dcaBinanceMarginHoldings(account, const {}, _now).firstOrNull?.$1;

    test('an implausible liquidation price falls back to 1.05', () {
      for (final text in ['0', '5', '80', 'x']) {
        final position = isolated(dcaAccount(liquidation: text))!.position!;
        expect(position.ratio, 1.05, reason: text);
        expect(position.ruleSource, DcaRuleSource.usual);
      }
    });

    test('nothing held, a missing figure and a missing debt', () {
      expect(isolated(dcaAccount(row: false)), isNull);
      expect(isolated(dcaAccount(base: '0')), isNull);
      for (final account in [
        dcaAccount(base: null),
        dcaAccount(price: '0'),
        dcaAccount(borrowed: 'x'),
      ]) {
        expect(isolated(account)!.reason, DcaUnusable.incomplete);
      }
      final free = isolated(
        dcaAccount(borrowed: '0', interest: '0', quoteNet: '0'),
      )!.position!;
      expect(free.debt, 0);
      expect(free.threshold, 0);
    });

    test('cross: the rest of the account stays at today prices', () {
      final found = dcaBinanceMarginHoldings(
        dcaCrossAccount(),
        dcaPrices,
        _now,
      );
      expect(found.map((item) => item.$1.pair), ['ETH/USDT', 'SOL/USDT']);
      final long = found.first.$1.position!;
      expect(long.quantity, 3);
      expect(long.principal, _near(3000 + 9.9 * 150));
      expect(long.interest, _near(5 + 0.1 * 150));
      expect(long.otherAssets, _near(100));
      expect(long.threshold, _near(1618.5));
      final short = found.last.$1.position!;
      expect(short.isShort, isTrue);
      expect(short.quantity, 10);
      expect(short.threshold, _near((7300 / 1.1 - 3005) / 10));
    });

    test('cross: a level that does not fit or a debt without a price', () {
      expect(
        dcaBinanceMarginHoldings(
          dcaCrossAccount(level: '2.5'),
          dcaPrices,
          _now,
        ).map((item) => item.$1.reason),
        everyElement(DcaUnusable.mismatch),
      );
      expect(
        dcaBinanceMarginHoldings(dcaCrossAccount(), const {
          'ETHUSDT': 2400,
        }, _now).map((item) => item.$1.reason),
        everyElement(DcaUnusable.incomplete),
      );
    });
  });

  group('reading', () {
    Future<void> pause() =>
        Future<void>.delayed(const Duration(milliseconds: 50));

    /// Waits for the answer of the exchanges, however busy the machine is.
    Future<void> settle(
      ProviderContainer container, {
      bool withEntries = true,
    }) async {
      for (var i = 0; i < 200; i++) {
        await pause();
        final state = container.read(dcaHoldingsProvider);
        final isRead = state.readAt != null || !state.hasConnection;
        if (isRead && !(withEntries && state.loadingEntries)) return;
      }
      fail('The positions were not read.');
    }

    ProviderContainer open(DcaExchanges exchanges, {DcaCosts? costs}) {
      final container = ProviderContainer(
        overrides: exchanges.overrides(costs: costs),
      );
      addTearDown(container.dispose);
      container.listen(dcaHoldingsProvider, (_, _) {});
      return container;
    }

    test(
      'both exchanges, whatever is selected or filtered elsewhere',
      () async {
        final exchanges = DcaExchanges();
        final container = ProviderContainer(overrides: exchanges.overrides());
        addTearDown(container.dispose);
        expect(container.read(exchangeScopeProvider).exchange, ExchangeId.okx);
        container.read(orderFilterProvider.notifier).state = 'SPOT';
        container.listen(dcaHoldingsProvider, (_, _) {});
        await settle(container);
        final state = container.read(dcaHoldingsProvider);
        expect(state.unread, isEmpty);
        expect(state.readAt, _now);
        expect(
          [
            for (final h in state.holdings)
              (h.exchange.name, h.product.name, h.pair, h.position != null),
          ],
          [
            ('okx', 'isolatedFutures', 'ETH/USDT', true),
            ('okx', 'isolatedMargin', 'ETH/USDT', true),
            ('okx', 'crossFutures', 'ETH/USD', false),
            ('binance', 'isolatedFutures', 'ETH/USDT', true),
            ('binance', 'isolatedMargin', 'SOL/USDT', true),
          ],
        );
        expect(state.holdings.map((h) => h.id).toSet(), hasLength(5));
        expect(state.selected!.exchange, ExchangeId.okx);
        expect(exchanges.methods, {'GET'});
      },
    );

    test('entries of Binance margin follow the positions', () async {
      final gate = Completer<void>();
      final container = open(
        DcaExchanges(),
        costs: DcaCosts(gate: gate.future),
      );
      await settle(container, withEntries: false);
      DcaHoldingsState state() => container.read(dcaHoldingsProvider);
      final controller = container.read(dcaHoldingsProvider.notifier);
      final sol = state().holdings.last;
      expect(state().loadingEntries, isTrue);
      expect(state().loadingEntry, isFalse);
      controller.select(sol);
      expect(state().loadingEntry, isTrue);
      controller.edit(state().current!.copyWith(quantity: 11));
      gate.complete();
      await settle(container);
      expect(state().current!.quantity, 11);
      expect(state().current!.entry, 70);
      expect(state().live!.quantity, 10);
      expect(state().entries[sol.id]!.average, 70);
      expect(state().isEdited, isTrue);

      await controller.load();
      expect(state().selectedId, sol.id);
      expect(state().isEdited, isFalse);
      controller.edit(state().current!.copyWith(quantity: 11));
      controller.select(state().holdings.first);
      expect(state().isEdited, isFalse);
      final unusable = state().holdings.firstWhere((h) => h.reason != null);
      controller.select(unusable);
      expect(state().selectedId, state().holdings.first.id);
    });

    test('an unknown or partial entry is told apart', () async {
      for (final (costs, average, coverage) in [
        (DcaCosts(average: null), null, 1.0),
        (DcaCosts(quantity: 8), 70.0, 0.8),
      ]) {
        final container = open(
          DcaExchanges(hasOkx: false, account: dcaAccount),
          costs: costs,
        );
        await settle(container);
        final state = container.read(dcaHoldingsProvider);
        expect(state.current!.entry, average);
        expect(state.entries[state.selectedId]!.coverage, _near(coverage));
        expect(state.loadingEntry, isFalse);
      }
    });

    test('one failing part leaves the others', () async {
      for (final (exchanges, unread, count) in [
        (DcaExchanges(okxFails: true), [(ExchangeId.okx, DcaArea.all)], 2),
        (
          DcaExchanges(failing: {'/fapi/v3/positionRisk'}),
          [(ExchangeId.binance, DcaArea.futures)],
          4,
        ),
        (
          DcaExchanges(failing: {'/sapi/v1/margin/isolated/account'}),
          [(ExchangeId.binance, DcaArea.isolatedMargin)],
          4,
        ),
        (
          DcaExchanges(failing: {'/api', '/sapi', '/fapi'}),
          [(ExchangeId.binance, DcaArea.all)],
          3,
        ),
      ]) {
        final container = open(exchanges);
        await settle(container);
        final state = container.read(dcaHoldingsProvider);
        expect([for (final u in state.unread) (u.exchange, u.area)], unread);
        expect(state.holdings, hasLength(count));
        expect(state.current, isNotNull);
      }
    });

    test('on the web without a proxy margin is told apart', () async {
      final container = open(DcaExchanges(isWeb: true));
      await settle(container);
      final unread = container.read(dcaHoldingsProvider).unread.single;
      expect(unread.area, DcaArea.margin);
      expect(unread.kind, ExchangeFailureKind.unavailableOnPlatform);
    });

    test('only configured connections are read', () async {
      var exchanges = DcaExchanges(hasOkx: false);
      var container = open(exchanges);
      await settle(container);
      expect(exchanges.okxPaths, isEmpty);
      expect(container.read(dcaHoldingsProvider).holdings, hasLength(2));

      exchanges = DcaExchanges(hasOkx: false, hasBinance: false);
      container = open(exchanges);
      await settle(container);
      final state = container.read(dcaHoldingsProvider);
      expect(state.hasConnection, isFalse);
      expect(state.loading, isFalse);
    });

    test('new credentials drop a late result', () async {
      final exchanges = DcaExchanges(hasBinance: false);
      final gate = Completer<void>();
      exchanges.okxGate = gate.future;
      final container = open(exchanges);
      await pause();
      final old = container.read(dcaHoldingsProvider.notifier);
      expect(container.read(dcaHoldingsProvider).loading, isTrue);
      exchanges.okxGate = null;
      await exchanges.storage.trackOkxCredentialMutation(() async {});
      await settle(container);
      expect(container.read(dcaHoldingsProvider.notifier), isNot(same(old)));
      gate.complete();
      await pause();
      expect(container.read(dcaHoldingsProvider).holdings, hasLength(3));
    });
  });
}

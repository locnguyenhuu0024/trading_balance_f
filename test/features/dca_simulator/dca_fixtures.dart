import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_registry.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/exchanges/binance/binance_adapter.dart';
import 'package:trading_balance_f/exchanges/binance/binance_cost_basis.dart';
import 'package:trading_balance_f/exchanges/binance/binance_trade_history.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/providers/dca_simulator_provider.dart';

import '../../support/fake_exchange_adapter.dart';

/// The made-up position of the reference figures, as an account gives it.
AccountSnapshot dcaAccount({
  String? base = '10',
  String borrowed = '300',
  String interest = '2',
  String? quoteNet = '-302',
  String liquidation = '31.71',
  String price = '57.98',
  bool row = true,
  bool? wallet = true,
}) => AccountSnapshot(
  walletResults: [
    if (wallet != null)
      WalletResult(wallet: 'Isolated Margin', available: wallet),
  ],
  marginRows: [
    if (row)
      MarginAccountRow(
        key: const InstrumentKey(
          exchange: ExchangeId.binance,
          product: 'MARGIN',
          nativeId: 'SOLUSDT',
          base: 'SOL',
          quote: 'USDT',
        ),
        baseNet: base,
        baseBorrowed: '0',
        baseInterest: '0',
        quoteNet: quoteNet,
        quoteBorrowed: borrowed,
        quoteInterest: interest,
        liquidation: liquidation,
        indexPrice: price,
      ),
  ],
);

class DcaAccountAdapter extends FakeExchangeAdapter {
  DcaAccountAdapter(this.reply);
  FutureOr<AccountSnapshot> Function() reply;
  ExchangeFailureKind failure = ExchangeFailureKind.other;

  @override
  Future<AccountSnapshot> readAccount(Ref ref, ExchangeScope scope) async {
    accountReads++;
    return reply();
  }

  @override
  ExchangeFailure classify(Object error) => ExchangeFailure(failure);
}

class DcaCosts implements BinanceCostController {
  DcaCosts({this.average = 70, this.quantity = 10, this.gate});
  final double? average;
  final double quantity;
  Future<void>? gate;
  int runs = 0;

  @override
  Future<void> run(AccountSnapshot account) async {
    runs++;
    await gate;
  }

  @override
  BinanceCostView get current => BinanceCostView(
    symbols: {
      if (average != null)
        'Isolated Margin:SOLUSDT': BinanceSymbolCost(
          CostState(
            quantity: quantity,
            cost: quantity * average!,
            isMargin: true,
          ),
          completed: true,
        ),
    },
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<Override> dcaOverrides(
  DcaAccountAdapter adapter, {
  DcaCosts? costs,
  String connection = 'binance',
  DateTime Function()? clock,
}) => [
  selectedConnectionIdProvider.overrideWith((ref) => connection),
  exchangeRegistryProvider.overrideWith(
    (ref) => [
      ExchangeRegistration(
        profile: const ConnectionProfile(
          connectionId: defaultConnectionId,
          exchange: ExchangeId.okx,
          label: 'OKX',
        ),
        adapter: adapter,
      ),
      ExchangeRegistration(
        profile: const ConnectionProfile(
          connectionId: 'binance',
          exchange: ExchangeId.binance,
          label: 'Binance',
        ),
        adapter: adapter,
      ),
    ],
  ),
  binanceCostControllerProvider.overrideWith(
    (ref) async => costs ?? DcaCosts(),
  ),
  dcaClockProvider.overrideWithValue(
    clock ?? () => DateTime.utc(2027, 1, 1, 9, 30),
  ),
];

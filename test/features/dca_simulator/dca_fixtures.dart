import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/exchanges/binance/binance_cost_basis.dart';
import 'package:trading_balance_f/exchanges/binance/binance_trade_history.dart';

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
      for (final name in const ['Isolated Margin', 'Cross Margin'])
        WalletResult(wallet: name, available: wallet),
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

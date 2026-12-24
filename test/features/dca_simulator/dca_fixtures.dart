import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/exchanges/binance/binance_cost_basis.dart';
import 'package:trading_balance_f/exchanges/binance/binance_trade_history.dart';
import 'package:trading_balance_f/features/dca_simulator/domain/dca_models.dart';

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

/// The made-up positions of the reference figures, one of each kind.
final dcaMarginLong = DcaInputs(
  quantity: 10,
  entry: 70,
  price: 57.98,
  principal: 300,
  interest: 2,
  start: DateTime.utc(2027),
);
final dcaMarginShort = DcaInputs(
  isShort: true,
  quantity: 2,
  entry: 2500,
  price: 2400,
  otherAssets: 5500,
  start: DateTime.utc(2027),
);
final dcaFuturesLong = _contract(isShort: false);
final dcaFuturesShort = _contract(isShort: true);

DcaInputs _contract({required bool isShort}) => DcaInputs(
  kind: DcaKind.futures,
  isShort: isShort,
  quantity: 2,
  entry: 2500,
  price: 2400,
  otherAssets: 500,
  ratePercent: isShort ? 0 : 10.95,
  start: DateTime.utc(2027),
);

DcaInputs dcaGuarded(DcaInputs inputs, DcaGuard guard) => DcaInputs(
  kind: inputs.kind,
  isShort: inputs.isShort,
  quantity: inputs.quantity,
  entry: inputs.entry,
  price: inputs.price,
  principal: inputs.principal,
  interest: inputs.interest,
  otherAssets: inputs.otherAssets,
  start: inputs.start,
  cash: inputs.cash,
  loan: inputs.loan,
  ratePercent: inputs.ratePercent,
  ratio: inputs.ratio,
  maintenance: inputs.maintenance,
  guard: guard,
);

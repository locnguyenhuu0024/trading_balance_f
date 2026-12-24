import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/network/okx_data_client.dart';
import 'package:trading_balance_f/core/network/request_coordinator.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/exchanges/binance/binance_adapter.dart';
import 'package:trading_balance_f/exchanges/binance/binance_client.dart';
import 'package:trading_balance_f/exchanges/binance/binance_market.dart';
import 'package:trading_balance_f/exchanges/binance/binance_private_client.dart';
import 'package:trading_balance_f/exchanges/binance/binance_reader.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/providers/dca_simulator_provider.dart';

import 'dca_fixtures.dart';

// Made-up positions as the exchanges give them: 2 ETH bought or sold at 2500,
// now at 2400.

Map<String, dynamic> dcaOkxSwap({
  String type = 'SWAP',
  String id = 'ETH-USDT-SWAP',
  String mode = 'isolated',
  String pos = '20',
  String posSide = 'net',
  String avgPx = '2500',
  String liqPx = '2262',
  String margin = '500',
  String mmr = '19.2',
  String notional = '4800',
}) => {
  'instType': type,
  'instId': id,
  'posId': '$id-$mode-$posSide',
  'mgnMode': mode,
  'pos': pos,
  'posSide': posSide,
  'posCcy': '',
  'ccy': 'USDT',
  'avgPx': avgPx,
  'markPx': '2400',
  'liqPx': liqPx,
  'margin': margin,
  'imr': '480',
  'mmr': mmr,
  'liab': '',
  'liabCcy': '',
  'interest': '',
  'notionalUsd': notional,
};

Map<String, dynamic> dcaOkxMargin({
  String id = 'ETH-USDT',
  String mode = 'isolated',
  bool isShort = false,
  String? pos,
  String ccy = 'USDT',
  String liqPx = '2100',
  String margin = '1000',
  String mmr = '120',
  String? liabCcy,
}) => {
  ...dcaOkxSwap(type: 'MARGIN', id: id, mode: mode, liqPx: liqPx, mmr: mmr),
  'pos': pos ?? (isShort ? '5000' : '2'),
  'posCcy': isShort ? 'USDT' : 'ETH',
  'ccy': ccy,
  'margin': mode == 'cross' ? '' : margin,
  'liab': isShort ? '-2' : '-5000',
  'liabCcy': liabCcy ?? (isShort ? 'ETH' : 'USDT'),
  'interest': isShort ? '-0.01' : '-3',
};

const _contracts = [
  {
    'instId': 'ETH-USDT-SWAP',
    'ctType': 'linear',
    'ctVal': '0.1',
    'ctMult': '1',
    'settleCcy': 'USDT',
  },
  {
    'instId': 'ETH-USDT-270326',
    'ctType': 'linear',
    'ctVal': '0.1',
    'ctMult': '1',
    'settleCcy': 'USDT',
  },
  {
    'instId': 'BAD-USDT-SWAP',
    'ctType': 'linear',
    'ctVal': '1',
    'ctMult': '1',
    'settleCcy': 'USDT',
  },
  {
    'instId': 'ETH-USD-SWAP',
    'ctType': 'inverse',
    'ctVal': '10',
    'ctMult': '1',
    'settleCcy': 'ETH',
  },
];

Map<String, Map> dcaContractsById() => {
  for (final contract in _contracts) contract['instId']!: contract,
};

Map<String, dynamic> dcaBinanceFuture({
  String symbol = 'ETHUSDT',
  String amount = '2',
  String stop = '2260',
  String wallet = '500',
  String? notional,
}) => {
  'symbol': symbol,
  'positionSide': 'BOTH',
  'positionAmt': amount,
  'entryPrice': '2500',
  'markPrice': '2400',
  'liquidationPrice': stop,
  'unRealizedProfit': '0',
  'isolatedWallet': wallet,
  'notional': notional ?? (amount.startsWith('-') ? '-4800' : '4800'),
  'positionInitialMargin': '480',
  'maintMargin': '19.2',
};

const dcaPrices = {'ETHUSDT': 2400.0, 'SOLUSDT': 150.0};

/// 3 ETH and 100 USDT against 3005 USDT and 10 SOL.
AccountSnapshot dcaCrossAccount({String level = '1.62042'}) => AccountSnapshot(
  walletResults: const [WalletResult(wallet: 'Cross Margin')],
  marginRows: [
    for (final (asset, net, borrowed, interest) in [
      ('ETH', '3', '0', '0'),
      ('USDT', '-2905', '3000', '5'),
      ('SOL', '-10', '9.9', '0.1'),
    ])
      MarginAccountRow(
        asset: asset,
        net: net,
        borrowed: borrowed,
        interest: interest,
        marginLevel: level,
      ),
  ],
);

/// Two connected exchanges that answer from the rows above.
class DcaExchanges {
  DcaExchanges({
    bool hasOkx = true,
    bool hasBinance = true,
    this.okxFails = false,
    this.failing = const {},
    this.isWeb = false,
    this.account,
    this.futures = const [],
    List<Map<String, dynamic>>? okxRows,
    SecureStorageHelper? terms,
  }) : storage = _Storage(hasOkx, hasBinance, terms),
       okxRows =
           okxRows ??
           [
             dcaOkxSwap(id: 'ETH-USD-SWAP', mode: 'cross'),
             dcaOkxSwap(),
             dcaOkxMargin(),
           ];

  final SecureStorageHelper storage;
  final List<Map<String, dynamic>> okxRows;
  final bool okxFails;

  /// Path prefixes of Binance that answer with an error.
  final Set<String> failing;
  final bool isWeb;

  /// Replaces the HTTP answers of Binance, together with [futures].
  FutureOr<AccountSnapshot> Function()? account;
  final List<ExchangePosition> futures;
  int accountReads = 0;
  final okxPaths = <String>[];
  final methods = <String>{};
  Future<void>? okxGate;

  Future<Object> _okx(String path) async {
    okxPaths.add(path);
    await okxGate;
    if (okxFails) throw StateError('down');
    return {
      'code': '0',
      'data': path.endsWith('positions') ? okxRows : _contracts,
    };
  }

  Object _binance(RequestOptions request) {
    final path = request.uri.path;
    methods.add(request.method);
    if (path.endsWith('/time')) {
      return {'serverTime': DateTime.now().millisecondsSinceEpoch};
    }
    if (failing.any(path.startsWith)) return {'code': -1000, 'msg': 'down'};
    return switch (path) {
      '/fapi/v3/positionRisk' => [dcaBinanceFuture()],
      '/fapi/v2/account' => {
        'positions': [
          {'symbol': 'ETHUSDT', 'positionSide': 'BOTH', 'isolated': true},
        ],
      },
      '/fapi/v1/exchangeInfo' => {
        'symbols': [
          {'symbol': 'ETHUSDT', 'baseAsset': 'ETH', 'quoteAsset': 'USDT'},
        ],
      },
      '/fapi/v3/account' => {'assets': <Object>[]},
      '/api/v3/account' => {'balances': <Object>[]},
      '/sapi/v1/margin/account' => {'userAssets': <Object>[]},
      '/sapi/v1/margin/isolated/account' => {
        'assets': [
          {
            'symbol': 'SOLUSDT',
            'baseAsset': {
              'asset': 'SOL',
              'netAsset': '10',
              'borrowed': '0',
              'interest': '0',
            },
            'quoteAsset': {
              'asset': 'USDT',
              'netAsset': '-302',
              'borrowed': '300',
              'interest': '2',
            },
            'liquidatePrice': '31.71',
            'indexPrice': '57.98',
          },
        ],
      },
      '/api/v3/ticker/price' => [
        {'symbol': 'SOLUSDT', 'price': '57.98'},
      ],
      _ => throw StateError('unexpected $path'),
    };
  }

  List<Override> overrides({DcaCosts? costs, DateTime Function()? clock}) => [
    secureStorageProvider.overrideWithValue(storage),
    okxDataClientProvider.overrideWithValue(_OkxClient(this)),
    binanceReaderProvider.overrideWith((ref) async {
      if (account != null) return _Reader(this);
      final coordinator = RequestCoordinator(minimumSpacing: Duration.zero);
      final dio = Dio()..httpClientAdapter = _Transport(_binance);
      return BinanceReader(
        BinancePrivateClient(
          keys: BinanceKeyBundle(apiKey: 'key', apiSecret: 'secret'),
          credentialState: storage.binanceCredentialState,
          coordinator: coordinator,
          isWeb: isWeb,
          dio: dio,
        ),
        BinanceMarket(BinanceClient(coordinator: coordinator, dio: dio)),
      );
    }),
    binanceCostControllerProvider.overrideWith(
      (ref) async => costs ?? DcaCosts(),
    ),
    dcaClockProvider.overrideWithValue(
      clock ?? () => DateTime.utc(2027, 1, 1, 9, 30),
    ),
  ];
}

class _Storage extends SecureStorageHelper {
  _Storage(this.hasOkx, this.hasBinance, this._real)
    : super(const FlutterSecureStorage());
  final bool hasOkx, hasBinance;

  /// Where the terms are kept when that is what is tested.
  final SecureStorageHelper? _real;
  String? _terms;

  @override
  Future<String?> getOkxApiKey() async => hasOkx ? 'key' : null;
  @override
  Future<String?> getOkxSecretKey() async => hasOkx ? 'secret' : null;
  @override
  Future<String?> getOkxPassphrase() async => hasOkx ? 'phrase' : null;
  @override
  Future<String?> getBinanceApiKey() async => hasBinance ? 'key' : null;
  @override
  Future<String?> getBinanceApiSecret() async => hasBinance ? 'secret' : null;
  @override
  Future<String?> getDcaSimulationJson() async =>
      _real == null ? _terms : await _real.getDcaSimulationJson();
  @override
  Future<void> saveDcaSimulationJson(String json) async =>
      _real == null ? _terms = json : await _real.saveDcaSimulationJson(json);
}

class _Reader implements BinanceReader {
  _Reader(this._exchanges);
  final DcaExchanges _exchanges;

  @override
  Future<AccountSnapshot> readAccount() async {
    _exchanges.accountReads++;
    return _exchanges.account!();
  }

  @override
  Future<List<ExchangePosition>> readPositions() async => _exchanges.futures;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OkxClient extends OkxDataClient {
  _OkxClient(this._exchanges);
  final DcaExchanges _exchanges;

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async => Response(
    requestOptions: RequestOptions(path: path),
    data: await _exchanges._okx(path),
  );
}

class _Transport implements HttpClientAdapter {
  _Transport(this._respond);
  final Object Function(RequestOptions) _respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? stream,
    Future<void>? cancelFuture,
  ) async {
    final data = _respond(options);
    return ResponseBody.fromString(
      jsonEncode(data),
      data is Map && data['code'] != null ? 400 : 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

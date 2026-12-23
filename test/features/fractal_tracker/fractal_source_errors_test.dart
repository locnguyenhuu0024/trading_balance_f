import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/exchange/market_source.dart';
import 'package:trading_balance_f/core/network/okx_data_client.dart';
import 'package:trading_balance_f/core/network/request_coordinator.dart';
import 'package:trading_balance_f/exchanges/binance/binance_client.dart';
import 'package:trading_balance_f/exchanges/binance/binance_market.dart';
import 'package:trading_balance_f/features/support_resistance/data/market_repository.dart';
import 'package:trading_balance_f/features/support_resistance/domain/models.dart';

final _unknown = throwsA(
  predicate((error) => '$error'.contains('UnknownInstrument')),
);

Future<void> _read(MarketSource market, [String coin = 'ZZZQ']) =>
    market.fractalCandles(
      coin: coin,
      bar: '1H',
      limit: 10,
      endTime: DateTime.now().millisecondsSinceEpoch,
    );

void main() {
  test('OKX: only a missing pair is reported as unknown', () async {
    final client = _OkxClient(
      const OkxDataException(code: 'okx_api_error', message: 'x'),
    );
    final market = _okx(client);
    await expectLater(_read(market), _unknown);
    await expectLater(_read(market, 'A/B'), _unknown);
    // The same envelope for a listed pair is a real failure.
    await expectLater(
      _read(market, 'BTC'),
      throwsA(isA<SupportResistanceRepositoryException>()),
    );
  });

  test('OKX: a rate limit closes the shared lane', () async {
    final client = _OkxClient(
      const OkxDataException(
        code: 'okx_rate_limited',
        message: 'x',
        statusCode: 429,
      ),
    );
    final market = _okx(client);
    for (var i = 0; i < 2; i++) {
      await expectLater(
        _read(market, 'BTC'),
        throwsA(
          isA<SupportResistanceRepositoryException>().having(
            (error) => error.retryAt,
            'retryAt',
            isNotNull,
          ),
        ),
      );
    }
    expect(client.candleReads, 1);
  });

  test('Binance: an invalid symbol is unknown, other errors are not', () async {
    await expectLater(_read(_binance(400, {'code': -1121})), _unknown);
    await expectLater(
      _read(_binance(400, {'code': -1100})),
      throwsA(isA<DioException>()),
    );
  });
}

SupportResistanceRepository _okx(OkxDataClient client) =>
    SupportResistanceRepository(
      client,
      requestCoordinator: RequestCoordinator(minimumSpacing: Duration.zero),
    );

BinanceMarket _binance(int status, Object body) =>
    BinanceMarket(_BinanceClient(status, body));

class _OkxClient extends OkxDataClient {
  _OkxClient(this.error);
  final OkxDataException error;
  int candleReads = 0;
  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    if (path.contains('candles')) {
      candleReads++;
      throw error;
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      data: {
        'code': '0',
        'data': [
          {
            'instType': 'SPOT',
            'instId': 'BTC-USDT',
            'baseCcy': 'BTC',
            'quoteCcy': 'USDT',
            'state': 'live',
          },
        ],
      },
    );
  }
}

class _BinanceClient extends BinanceClient {
  _BinanceClient(this.status, this.body)
    : super(coordinator: RequestCoordinator());
  final int status;
  final Object body;
  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic> queryParameters = const {},
  }) async {
    final options = RequestOptions(path: path);
    throw DioException.badResponse(
      statusCode: status,
      requestOptions: options,
      response: Response(
        requestOptions: options,
        statusCode: status,
        data: body,
      ),
    );
  }
}

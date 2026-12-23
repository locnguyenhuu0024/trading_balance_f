import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_provider.dart';
import 'package:trading_balance_f/main.dart' as app;

void main() {
  for (final isWeb in [false, true]) {
    testWidgets(
      'each connection keeps its coin after a restart on ${isWeb ? 'web' : 'native'}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));

        late WidgetRef ref;
        Future<void> start() async {
          final startup = await app.initializeAppStartup(
            isWeb: isWeb,
            initializeTimeZone: () {},
            retireLegacyBackgroundService: () async {},
          );
          addTearDown(startup.secureStorage.dispose);
          await tester.pumpWidget(
            KeyedSubtree(
              key: UniqueKey(),
              child: app.buildInitializedApp(
                startup,
                home: Consumer(
                  builder: (_, widgetRef, _) {
                    ref = widgetRef;
                    return Text(widgetRef.watch(selectedCoinProvider));
                  },
                ),
              ),
            ),
          );
        }

        void connect(String id) =>
            ref.read(selectedConnectionIdProvider.notifier).state = id;

        await start();
        expect(find.text('BTC'), findsOneWidget);
        await selectFractalCoin(ref, 'ETH');
        connect('binance');
        await tester.pumpAndSettle();
        expect(find.text('BTC'), findsOneWidget);
        await selectFractalCoin(ref, 'SOL');

        await start();
        connect(defaultConnectionId);
        await tester.pumpAndSettle();
        expect(find.text('ETH'), findsOneWidget);
        connect('binance');
        await tester.pumpAndSettle();
        expect(find.text('SOL'), findsOneWidget);
      },
    );
  }

  test('an unreadable coin store falls back to BTC', () async {
    final storage = _UnreadableStorage();
    addTearDown(storage.dispose);
    FlutterSecureStorage.setMockInitialValues({});
    final startup = await app.initializeAppStartup(
      isWeb: false,
      createNativeStorage: () => storage,
      initializeTimeZone: () {},
      retireLegacyBackgroundService: () async {},
    );
    expect(startup.fractalCoins, isEmpty);
  });

  test('invalid stored coins are ignored', () {
    for (final json in [null, '', '{', '[]', '"x"', '{"a":1,"b":"b/c"}']) {
      expect(decodeFractalCoins(json), isEmpty, reason: '$json');
    }
    expect(decodeFractalCoins('{"okx":"PEPE","binance":5}'), {'okx': 'PEPE'});
  });
}

class _UnreadableStorage extends SecureStorageHelper {
  _UnreadableStorage() : super(const FlutterSecureStorage());
  @override
  Future<String?> getFractalCoinsJson() async => throw StateError('unreadable');
}

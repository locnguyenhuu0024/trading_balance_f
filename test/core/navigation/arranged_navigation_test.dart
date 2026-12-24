import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_registry.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/core/navigation/main_navigation_shell.dart';
import 'package:trading_balance_f/core/navigation/navigation_content_frame.dart';
import 'package:trading_balance_f/core/navigation/navigation_destination_data.dart';
import 'package:trading_balance_f/core/navigation/screen_layout.dart';
import 'package:trading_balance_f/core/navigation/trading_navigation_bar.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/features/connections/connections_screen.dart';
import 'package:trading_balance_f/features/market/presentation/market_screen.dart';
import 'package:trading_balance_f/features/orders/presentation/orders_screen.dart';
import 'package:trading_balance_f/features/portfolio/presentation/portfolio_screen.dart';
import 'package:trading_balance_f/features/settings/presentation/settings_screen.dart';
import 'package:trading_balance_f/features/support_resistance/data/watchlist_store.dart';
import 'package:trading_balance_f/features/support_resistance/domain/models.dart';
import 'package:trading_balance_f/features/support_resistance/presentation/providers/levels_provider.dart';
import 'package:trading_balance_f/features/support_resistance/presentation/providers/watchlist_provider.dart';
import 'package:trading_balance_f/features/tools/tools_screen.dart';
import 'package:trading_balance_f/main.dart' as app;

import '../../support/fake_exchange_adapter.dart';
import '../../support/fake_market_source.dart';
import '../../support/fractal_fixtures.dart';

class _EmptyWatchlist implements WatchlistStorage {
  @override
  Future<String?> readSnapshot() async => null;

  @override
  Future<bool> writeSnapshot(String encodedSnapshot) async => true;
}

class _Adapter extends FakeExchangeAdapter {
  @override
  List<String> get marketProducts => const ['SPOT'];
}

ExchangeRegistration registration(ExchangeId id) => ExchangeRegistration(
  profile: ConnectionProfile(
    connectionId: '${id.name}-default',
    exchange: id,
    label: id == ExchangeId.okx ? 'OKX' : 'Binance',
  ),
  adapter: _Adapter(),
);

Future<ProviderContainer> pumpShell(
  WidgetTester tester,
  ScreenLayout layout, {
  bool realScreens = false,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  final storage = app.WebStorageHelper(await SharedPreferences.getInstance());
  final registry = [
    registration(ExchangeId.okx),
    registration(ExchangeId.binance),
  ];
  final container = ProviderContainer(
    overrides: [
      secureStorageProvider.overrideWithValue(storage),
      initialScreenLayoutProvider.overrideWithValue(layout),
      exchangeRegistryProvider.overrideWith((ref) => registry),
      configuredConnectionsProvider.overrideWith((ref) async => registry),
      marketListProvider.overrideWith((ref) async => <MarketTicker>[]),
      vndExchangeRateProvider.overrideWith((ref) async => 25400),
      if (realScreens) ...[
        ...fractalOverrides(FakeMarketSource(priceAt: (_) => 100)),
        supportResistanceWatchlistProvider.overrideWith(
          (ref) => WatchlistController(
            store: WatchlistStore(storage: _EmptyWatchlist()),
            loadActiveInstruments: (_) async =>
                const <SupportResistanceInstrument>[],
          ),
        ),
        supportResistanceLevelsProvider.overrideWith(
          (ref) => SupportResistanceLevelsController(
            loadLevels:
                ({
                  required marketMode,
                  required instrumentId,
                  required timeframe,
                }) => Future<SupportResistanceMarketSnapshot>.error(
                  StateError('empty watchlist'),
                ),
          ),
        ),
      ],
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: MainNavigationShell(
          destinationBuilder: realScreens
              ? null
              : (context, index) => Text('Screen $index'),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
  return container;
}

String openTab(WidgetTester tester) {
  final bar = tester.widget<TradingNavigationBar>(
    find.byType(TradingNavigationBar),
  );
  return bar.destinations[bar.selectedIndex].id;
}

void _rebuildAll(Element element) {
  element.markNeedsBuild();
  element.visitChildren(_rebuildAll);
}

ScreenLayout arranged(List<String> bar, List<String> more) =>
    ScreenLayout.decode(
      jsonEncode({'version': 1, 'bar': bar, 'more': more, 'hidden': []}),
    );

void main() {
  testWidgets('the stored arrangement is back after a restart', (tester) async {
    final layout = const ScreenLayout().moved(
      'bmag',
      ScreenGroup.bar,
      0,
      backendFeatures: false,
    )!;
    SharedPreferences.setMockInitialValues({});
    final storage = app.WebStorageHelper(await SharedPreferences.getInstance());
    await storage.saveScreenLayoutJson(layout.encode());

    final startup = await app.initializeAppStartup(
      isWeb: true,
      loadWebPreferences: SharedPreferences.getInstance,
      initializeTimeZone: () {},
    );
    await tester.pumpWidget(
      app.buildInitializedApp(
        startup,
        home: MainNavigationShell(
          destinationBuilder: (context, index) => Text('Screen $index'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(startup.screenLayout, layout);
    expect(openTab(tester), 'bmag');
  });

  testWidgets('a change of exchange opens the first tab', (tester) async {
    final container = await pumpShell(
      tester,
      const ScreenLayout().moved(
        'bmag',
        ScreenGroup.bar,
        0,
        backendFeatures: false,
      )!,
    );
    expect(openTab(tester), 'bmag');
    await tester.tap(find.byTooltip('Lệnh'));
    await tester.pumpAndSettle();
    expect(openTab(tester), 'orders');

    container.read(selectConnectionProvider)('binance-default');
    await tester.pumpAndSettle();
    expect(openTab(tester), 'bmag');
  });

  testWidgets('the open tab stays when others move and falls back when gone', (
    tester,
  ) async {
    final container = await pumpShell(tester, const ScreenLayout());
    final controller = container.read(screenLayoutProvider.notifier);
    expect(openTab(tester), 'home');

    await controller.apply(
      controller.state.moved(
        'home',
        ScreenGroup.bar,
        2,
        backendFeatures: false,
      )!,
    );
    await tester.pumpAndSettle();
    expect(openTab(tester), 'home');

    await controller.apply(
      controller.state.withVisibility(
        'home',
        isVisible: false,
        backendFeatures: false,
      )!,
    );
    await tester.pumpAndSettle();
    expect(openTab(tester), 'orders');
    expect(tester.takeException(), isNull);
  });

  testWidgets('long names are short in the bar, full for screen readers', (
    tester,
  ) async {
    await pumpShell(
      tester,
      arranged(['support', 'dca', 'connections'], ['home', 'orders', 'market']),
    );
    for (final (short, full) in [
      ('HT / KC', 'Hỗ trợ / kháng cự'),
      ('DCA', 'Mô phỏng DCA'),
      ('Tài khoản', 'Sàn & tài khoản'),
    ]) {
      expect(find.text(short), findsOneWidget);
      expect(find.byTooltip(full), findsOneWidget);
    }
  });

  testWidgets('Sàn & tài khoản as a tab leaves room for the bar', (
    tester,
  ) async {
    await pumpShell(
      tester,
      arranged(['connections'], ['home', 'orders', 'market']),
      realScreens: true,
    );
    expect(find.byType(ConnectionsScreen), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ConnectionsScreen),
        matching: find.byKey(const Key('navigation-content-frame')),
      ),
      findsOneWidget,
    );
    expect(find.byType(NavigationContentFrame), findsOneWidget);
  });

  for (final id in navigationScreens.keys.where((id) => id != 'strategy')) {
    testWidgets('$id as a tab has no back button under an open sheet', (
      tester,
    ) async {
      final container = await pumpShell(
        tester,
        arranged([id], []),
        realScreens: true,
      );
      expect(find.byType(BackButton), findsNothing);
      showModalBottomSheet<void>(
        context: tester.element(find.byType(NavigationContentFrame)),
        builder: (_) => const Text('sheet'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('sheet'), findsOneWidget);
      // Rebuild the tab below the sheet, as a refresh does.
      tester
          .element(find.byType(MainNavigationShell))
          .visitChildElements((element) => _rebuildAll(element));
      await tester.pump();
      expect(find.byType(BackButton), findsNothing);
      // Stops the price timer of BMAG.
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
  }

  for (final (label, type) in [
    ('Tài sản', PortfolioScreen),
    ('Lệnh', OrdersScreen),
    ('Thị trường', MarketScreen),
  ]) {
    testWidgets('$label opens from Thêm as a page with a way back', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpShell(
        tester,
        arranged(
          ['bmag'],
          ['home', 'orders', 'market', 'strategy'],
        ).moved('bmag', ScreenGroup.more, 0, backendFeatures: false)!,
        realScreens: true,
        textScale: 2,
      );
      expect(find.byType(ToolsScreen), findsOneWidget);

      await tester.scrollUntilVisible(find.text(label), 200);
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(type), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(type), findsNothing);
      expect(find.byType(ToolsScreen), findsOneWidget);
    });
  }
}

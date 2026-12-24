import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trading_balance_f/core/navigation/screen_layout.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/features/settings/presentation/settings_screen.dart';
import 'package:trading_balance_f/features/settings/presentation/settings_screen_layout_page.dart';
import 'package:trading_balance_f/main.dart' show WebStorageHelper;

class _Storage extends WebStorageHelper {
  _Storage(super.prefs);

  bool fails = false;

  @override
  Future<void> saveScreenLayoutJson(String json) async {
    if (fails) throw StateError('disk');
    await super.saveScreenLayoutJson(json);
  }
}

void main() {
  late _Storage storage;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester, {
    ScreenLayout layout = const ScreenLayout(),
    Size size = const Size(390, 1000),
    double textScale = 1,
    Widget home = const SettingsScreenLayoutPage(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    storage = _Storage(await SharedPreferences.getInstance());
    container = ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(storage),
        initialScreenLayoutProvider.overrideWithValue(layout),
        vndExchangeRateProvider.overrideWith((ref) async => 25400),
      ],
    );
    addTearDown(container.dispose);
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
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> bar() => [
    for (final item
        in container
            .read(screenLayoutProvider)
            .barItems(backendFeatures: false))
      item.id,
  ];
  List<String> more() => [
    for (final item
        in container
            .read(screenLayoutProvider)
            .moreItems(backendFeatures: false))
      item.id,
  ];
  Finder row(String id) => find.byKey(ValueKey('screen-layout-row-$id'));
  Finder toggle(String id) => find.byKey(ValueKey('screen-layout-switch-$id'));

  /// Drags the handle of [id] onto the middle of the row of [target].
  Future<void> drag(WidgetTester tester, String id, String target) async {
    final handle = find.byKey(ValueKey('screen-layout-handle-$id'));
    final from = tester.getCenter(handle);
    final distance = tester.getCenter(row(target)).dy - from.dy;
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    for (var step = 1; step <= 10; step++) {
      await gesture.moveTo(from + Offset(0, distance * step / 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('Settings opens the page', (tester) async {
    await pump(
      tester,
      home: const SettingsScreen(),
      size: const Size(800, 1000),
    );
    final entry = find.byKey(const Key('settings-screen-layout-button'));
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreenLayoutPage), findsOneWidget);
    expect(find.text('THANH DƯỚI (3/4)'), findsOneWidget);
    expect(find.text('Chiến thuật'), findsNothing);
  });

  testWidgets('dragging orders a group and is stored', (tester) async {
    await pump(tester);
    await drag(tester, 'market', 'home');
    expect(bar(), ['market', 'home', 'orders', 'tools']);
    expect(
      ScreenLayout.decode(await storage.getScreenLayoutJson()),
      container.read(screenLayoutProvider),
    );
  });

  testWidgets('dragging moves a screen to the other group and back', (
    tester,
  ) async {
    await pump(tester);
    await drag(tester, 'bmag', 'home');
    expect(bar(), ['bmag', 'home', 'orders', 'market', 'tools']);
    expect(find.text('THANH DƯỚI (4/4)'), findsOneWidget);

    await drag(tester, 'orders', 'dca');
    expect(bar(), ['bmag', 'home', 'market', 'tools']);
    expect(more(), contains('orders'));

    // Just past the fixed row counts as the next group.
    await drag(tester, 'market', 'tools');
    expect(bar(), ['bmag', 'home', 'tools']);
    expect(more().first, 'market');
    await drag(tester, 'market', 'tools');
    expect(bar(), ['bmag', 'home', 'market', 'tools']);
  });

  testWidgets('a fifth screen is refused by drag and by switch', (
    tester,
  ) async {
    final full = const ScreenLayout()
        .withVisibility('dca', isVisible: false, backendFeatures: false)!
        .moved('dca', ScreenGroup.bar, 0, backendFeatures: false)!
        .moved('bmag', ScreenGroup.bar, 0, backendFeatures: false)!;
    await pump(tester, layout: full);

    await drag(tester, 'support', 'home');
    expect(container.read(screenLayoutProvider), full);
    expect(find.textContaining('tối đa 4 màn hình'), findsOneWidget);

    await tester.tap(toggle('dca'));
    await tester.pumpAndSettle();
    expect(container.read(screenLayoutProvider), full);
    expect(tester.widget<SwitchListTile>(toggle('dca')).value, isFalse);
    expect(find.textContaining('tối đa 4 màn hình'), findsOneWidget);
  });

  testWidgets('hide and show keep the place; Settings has no switch action', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(toggle('orders'));
    await tester.pumpAndSettle();
    expect(bar(), ['home', 'market', 'tools']);
    expect(row('orders'), findsOneWidget);
    await tester.tap(toggle('orders'));
    await tester.pumpAndSettle();
    expect(bar(), ['home', 'orders', 'market', 'tools']);

    expect(tester.widget<SwitchListTile>(toggle('settings')).onChanged, isNull);
    await tester.tap(toggle('settings'));
    await tester.pumpAndSettle();
    expect(more(), contains('settings'));
  });

  testWidgets('a failed write goes back and says so', (tester) async {
    await pump(tester);
    storage.fails = true;
    await tester.tap(toggle('orders'));
    await tester.pumpAndSettle();
    expect(container.read(screenLayoutProvider), const ScreenLayout());
    expect(tester.widget<SwitchListTile>(toggle('orders')).value, isTrue);
    expect(find.textContaining('Không lưu được'), findsOneWidget);
  });

  testWidgets('reset gives the default arrangement', (tester) async {
    await pump(tester);
    final reset = find.byKey(const Key('screen-layout-reset'));
    expect(tester.widget<ButtonStyleButton>(reset).onPressed, isNull);
    await tester.tap(toggle('orders'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(container.read(screenLayoutProvider), const ScreenLayout());
  });

  testWidgets('screen readers can move a row without dragging', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    final node = tester.getSemantics(toggle('orders'));
    SemanticsNode? withActions = node;
    while (withActions != null &&
        !(withActions.getSemanticsData().customSemanticsActionIds?.isNotEmpty ??
            false)) {
      withActions = withActions.parent;
    }
    expect(withActions, isNotNull);
    final labels = [
      for (final id
          in withActions!.getSemanticsData().customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label,
    ];
    expect(labels, contains('Move up'));
    final up = withActions
        .getSemanticsData()
        .customSemanticsActionIds!
        .firstWhere(
          (id) => CustomSemanticsAction.getAction(id)!.label == 'Move up',
        );
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.customAction,
        nodeId: withActions.id,
        viewId: tester.view.viewId,
        arguments: up,
      ),
    );
    await tester.pumpAndSettle();
    expect(bar(), ['orders', 'home', 'market', 'tools']);
    semantics.dispose();
  });

  testWidgets('fits 320 px with double text size', (tester) async {
    await pump(tester, size: const Size(320, 700), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('screen-layout-reset')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });
}

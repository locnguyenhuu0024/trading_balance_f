import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/core/theme/app_theme.dart';
import 'package:trading_balance_f/core/theme/pnl_color.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/dca_simulator_screen.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/widgets/dca_charts.dart';
import 'package:trading_balance_f/features/portfolio/presentation/portfolio_screen.dart'
    show hideBalanceProvider;
import 'package:trading_balance_f/main.dart' show WebStorageHelper;

import 'dca_fixtures.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    DcaAccountAdapter? adapter,
    DcaCosts? costs,
    String connection = 'binance',
    bool hidden = false,
    Size size = const Size(1280, 900),
    double textScale = 1,
    ThemeData? theme,
    bool settle = true,
  }) async {
    var reads = 0;
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...dcaOverrides(
            adapter ?? DcaAccountAdapter(dcaAccount),
            costs: costs,
            connection: connection,
            clock: () => DateTime.utc(2027, 1, 1, 9, 30, reads++),
          ),
          secureStorageProvider.overrideWithValue(
            WebStorageHelper(preferences),
          ),
          hideBalanceProvider.overrideWith((ref) => hidden),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const DcaSimulatorScreen(),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String scenario) async {
    final row = find.byKey(ValueKey('dca-scenario-$scenario'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(TextField),
  );

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  Finder price(String scenario, int month) => find.descendant(
    of: find.byKey(ValueKey('dca-price-$scenario-$month')),
    matching: find.byType(TextField),
  );

  Finder inRow(String scenario, String text) => find.descendant(
    of: find.byKey(ValueKey('dca-scenario-$scenario')),
    matching: find.text(text),
  );

  List<String> spoken(WidgetTester tester) {
    final labels = <String>[];
    bool visit(SemanticsNode node) {
      labels.add('${node.label} ${node.value}');
      node.visitChildren(visit);
      return true;
    }

    var root = tester.getSemantics(find.byType(DcaSimulatorScreen));
    while (root.parent != null) {
      root = root.parent!;
    }
    visit(root);
    return labels;
  }

  testWidgets('reads at once and compares the five paths', (tester) async {
    final adapter = DcaAccountAdapter(dcaAccount);
    await open(tester, adapter: adapter);
    expect(adapter.accountReads, 1);
    expect(find.text('Vị thế SOL hiện tại'), findsOneWidget);
    expect(find.textContaining('Đọc từ Binance lúc'), findsOneWidget);
    expect(find.textContaining('theo Binance'), findsOneWidget);
    for (final text in [
      'Lãi/lỗ +6,456.60',
      'ROI +230.59%',
      'Tài sản ròng 8,521.02',
      'Lãi/lỗ -211.71',
      'Thanh lý T9/2027 · vốn đã nạp 2,000.00 USDT',
      'Thanh lý T11/2027 · vốn đã nạp 2,400.00 USDT',
      '9,256.60 USDT',
      '47,564.85',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
    expect(find.textContaining('không phải dự báo'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dca-read')));
    await tester.pumpAndSettle();
    expect(adapter.accountReads, 2);
  });

  testWidgets('no figures while the account is read', (tester) async {
    final reply = Completer<AccountSnapshot>();
    await open(
      tester,
      adapter: DcaAccountAdapter(() => reply.future),
      settle: false,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Đang đọc vị thế SOL…'), findsOneWidget);
    expect(find.textContaining('Tài sản ròng'), findsNothing);
    reply.complete(dcaAccount());
    await tester.pumpAndSettle();
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
  });

  testWidgets('each missing position gives its reason and no figure', (
    tester,
  ) async {
    for (final (account, connection, failure, reason, action) in [
      (dcaAccount(), defaultConnectionId, null, 'trên Binance', 'Chọn kết nối'),
      (
        dcaAccount(row: false, wallet: null),
        'binance',
        null,
        'Bản web không đọc được Margin',
        'Thử lại',
      ),
      (dcaAccount(row: false), 'binance', null, 'Không có vị thế', 'Đọc lại'),
      (dcaAccount(base: '-3'), 'binance', null, 'bán khống', 'Đọc lại'),
      (
        null,
        'binance',
        ExchangeFailureKind.credential,
        'kiểm tra lại kết nối',
        'Kiểm tra kết nối',
      ),
      (
        null,
        'binance',
        ExchangeFailureKind.other,
        'Không đọc được vị thế',
        'Thử lại',
      ),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await open(
        tester,
        connection: connection,
        adapter: DcaAccountAdapter(() => account ?? (throw StateError('down')))
          ..failure = failure ?? ExchangeFailureKind.other,
      );
      expect(find.textContaining(reason), findsOneWidget, reason: reason);
      expect(find.widgetWithText(OutlinedButton, action), findsOneWidget);
      expect(find.textContaining('Tài sản ròng'), findsNothing);
      expect(find.byType(DcaLineChart), findsNothing);
    }
  });

  testWidgets('a liquidated path shows the touch and no net assets', (
    tester,
  ) async {
    await open(tester);
    await choose(tester, 'd');
    expect(
      find.textContaining(
        'Thanh lý ngày 15/09/2027: giá 35.00 chạm ngưỡng 43.99',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('không xác định được tài sản còn lại'),
      findsOneWidget,
    );
    expect(find.text('Nếu giữ nguyên sau lần DCA cuối'), findsNothing);
    expect(find.text('Thanh lý'), findsOneWidget);
    expect(find.text('Đang giữ'), findsNWidgets(8));
    expect(find.text('15/09/2027'), findsOneWidget);
    expect(find.text('15/10/2027'), findsNothing);
    final charts = tester
        .widgetList<DcaLineChart>(find.byType(DcaLineChart))
        .toList();
    expect(charts.first.series.map((s) => s.values.length), everyElement(12));
    expect(charts[1].touched, 8);
    expect(charts[1].series.first.values, hasLength(9));
    expect(charts[2].series.map((s) => s.values.length), everyElement(8));
  });

  testWidgets('every profit, loss and ROI wears its color', (tester) async {
    for (final (theme, up, down) in [
      (AppTheme.light, PnlColors.lightPositive, PnlColors.lightNegative),
      (AppTheme.dark, PnlColors.darkPositive, PnlColors.darkNegative),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, theme: theme);
      Color? color(Finder text) => tester.widget<Text>(text).style!.color;
      expect(color(inRow('a', 'Lãi/lỗ +6,456.60')), up);
      expect(color(inRow('a', 'ROI +230.59%')), up);
      expect(color(inRow('c', 'Lãi/lỗ -211.71')), down);
      expect(color(inRow('c', 'ROI -7.56%')), down);
      final table = find.byType(DataTable);
      Finder cell(String text) =>
          find.descendant(of: table, matching: find.text(text));
      expect(color(cell('-153.15')), down);
      expect(color(cell('-25.53%')), down);
      expect(color(cell('+6,456.60')), up);
      expect(color(cell('+230.59%')), up);
      expect(color(cell('2,800.00')), isNot(anyOf(up, down)));
    }
  });

  testWidgets('prices: change, invalid value, new read and reset', (
    tester,
  ) async {
    var live = '57.98';
    await open(
      tester,
      adapter: DcaAccountAdapter(() => dcaAccount(price: live)),
    );
    await type(tester, price('a', 11), '100');
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsNothing);
    expect(find.text('Bạn nhập'), findsOneWidget);
    final changed = tester
        .widget<Text>(find.textContaining('Tài sản ròng ').first)
        .data!;

    await type(tester, price('a', 11), '0');
    expect(find.text('Phải lớn hơn 0'), findsOneWidget);
    expect(inRow('a', changed), findsOneWidget);

    live = '69.576';
    await tester.ensureVisible(find.byKey(const Key('dca-read')));
    await tester.tap(find.byKey(const Key('dca-read')));
    await tester.pumpAndSettle();
    expect(find.text('Phải lớn hơn 0'), findsNothing);
    String shown(int month) =>
        tester.widget<TextField>(price('a', month)).controller!.text;
    expect(shown(0), '66');
    expect(shown(11), '100');

    await type(tester, field('dca-cash'), '-1');
    expect(find.text('Từ 0 trở lên'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('dca-reset')));
    await tester.tap(find.byKey(const Key('dca-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(shown(11), '100');
    await tester.tap(find.byKey(const Key('dca-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dca-reset-confirm')));
    await tester.pumpAndSettle();
    expect(shown(11), '144');
    expect(find.text('Từ 0 trở lên'), findsNothing);
    expect(inRow('a', 'Tài sản ròng 9,496.60'), findsOneWidget);
  });

  testWidgets('typed position values are marked and undone by a read', (
    tester,
  ) async {
    await open(tester);
    await type(tester, field('dca-ratio'), '1,1');
    expect(find.text('Vị thế SOL (đã sửa)'), findsOneWidget);
    expect(find.textContaining('bạn nhập'), findsOneWidget);
    expect(find.textContaining('Thanh lý T8/2027'), findsOneWidget);
    await type(tester, field('dca-ratio'), '3');
    expect(find.text('Từ 1 đến 2'), findsOneWidget);
    expect(find.textContaining('Thanh lý T8/2027'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('dca-read')));
    await tester.tap(find.byKey(const Key('dca-read')));
    await tester.pumpAndSettle();
    expect(find.text('Vị thế SOL hiện tại'), findsOneWidget);
    expect(find.textContaining('Thanh lý T9/2027'), findsOneWidget);
  });

  testWidgets('an unknown entry is asked for', (tester) async {
    await open(tester, costs: DcaCosts(average: null));
    expect(find.textContaining('Hãy nhập giá vốn'), findsOneWidget);
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
    expect(find.text('Lãi/lỗ —'), findsNWidgets(3));
    await type(tester, field('dca-entry'), '70');
    expect(find.text('Lãi/lỗ +6,456.60'), findsOneWidget);
    expect(find.textContaining('Hãy nhập giá vốn'), findsNothing);
  });

  testWidgets('a partial entry, free USDT and a default ratio are told', (
    tester,
  ) async {
    await open(
      tester,
      costs: DcaCosts(quantity: 8),
      adapter: DcaAccountAdapter(
        () => dcaAccount(quoteNet: '-252', liquidation: '0'),
      ),
    );
    expect(find.textContaining('trên 80.00% số SOL'), findsOneWidget);
    expect(find.textContaining('Cặp còn 50.00 USDT'), findsOneWidget);
    expect(find.textContaining('Binance chưa cho giá'), findsOneWidget);
  });

  testWidgets('hidden balances leave no amount', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, hidden: true);
    expect(spoken(tester).where((s) => s.contains(RegExp(r'\d'))), isEmpty);
    expect(
      tester
          .widgetList<Text>(find.byType(Text))
          .where((t) => (t.data ?? '').contains(RegExp(r'\d'))),
      isEmpty,
    );
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Hiện số dư'));
    await tester.pumpAndSettle();
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('charts speak their key numbers and follow the pointer', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(
      find.bySemanticsLabel(RegExp('Kịch bản A từ 55.00 đến 120.00')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('đã nạp 2,800.00, tài sản ròng 9,256.60')),
      findsOneWidget,
    );
    final chart = find.byType(DcaLineChart).first;
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    expect(find.text('A 120.00'), findsOneWidget);
    final paint = find
        .descendant(of: chart, matching: find.byType(MouseRegion))
        .last;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getTopLeft(paint) + const Offset(42, 60));
    await tester.pumpAndSettle();
    expect(find.text('A 55.00'), findsOneWidget);
    expect(find.text('D 75.00'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('A 120.00'), findsOneWidget);
    await mouse.removePointer();
    handle.dispose();
  });

  test('axis steps reach the highest value in five or fewer', () {
    for (final (highest, step) in [
      (200.0, 50.0),
      (120.0, 25.0),
      (99.0, 20.0),
      (9256.0, 2000.0),
      (0.0, 0.002),
    ]) {
      expect(dcaAxisStep(highest), closeTo(step, 1e-9), reason: '$highest');
    }
  });

  for (final (size, scale) in [
    (const Size(320, 640), 2.0),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      testWidgets(
        'fits ${size.width.toInt()} at ${scale}x in ${theme.brightness.name}',
        (tester) async {
          await open(tester, size: size, textScale: scale, theme: theme);
          for (final scenario in ['b', 'd', 'e']) {
            await choose(tester, scenario);
            expect(tester.takeException(), isNull);
          }
          expect(
            tester.getSize(find.byKey(const ValueKey('dca-scenario-a'))).width,
            tester.getSize(find.byKey(const ValueKey('dca-scenario-e'))).width,
          );
          final wide = size.width >= 1000;
          final form = tester.getTopLeft(find.text('Thay đổi giả định'));
          final details = tester.getTopLeft(find.text('Từng tháng'));
          expect(form.dx > details.dx, wide);
        },
      );
    }
  }
}

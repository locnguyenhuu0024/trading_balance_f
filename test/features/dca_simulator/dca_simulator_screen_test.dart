import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/theme/app_theme.dart';
import 'package:trading_balance_f/core/theme/pnl_color.dart';
import 'package:trading_balance_f/exchanges/binance/binance_private_client.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/dca_simulator_screen.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/widgets/dca_charts.dart';
import 'package:trading_balance_f/features/dca_simulator/presentation/widgets/dca_format.dart';
import 'package:trading_balance_f/features/portfolio/presentation/portfolio_screen.dart'
    show hideBalanceProvider;

import 'dca_exchange_fixtures.dart';
import 'dca_fixtures.dart';

/// Binance with the made-up SOL position only.
DcaExchanges sol([FutureOr<AccountSnapshot> Function()? account]) =>
    DcaExchanges(hasOkx: false, account: account ?? dcaAccount);

const _locked = BinancePrivateException(
  ExchangeFailure(ExchangeFailureKind.credential),
);

/// OKX and Binance with usable and unusable positions, long and short.
DcaExchanges both() => DcaExchanges(
  account: dcaAccount,
  futures: [
    ExchangePosition(
      key: const InstrumentKey(
        exchange: ExchangeId.binance,
        product: 'SWAP',
        nativeId: 'ETHUSDT',
      ),
      productLabel: 'SWAP',
      side: 'SHORT',
      size: '-2',
      entry: '2500',
      mark: '2400',
      liquidation: '2736.31840796',
      marginMode: 'isolated',
      notional: '-4800',
      native: dcaBinanceFuture(amount: '-2'),
    ),
  ],
  okxRows: [
    dcaOkxSwap(id: 'ETH-USD-SWAP', mode: 'cross'),
    dcaOkxSwap(),
    dcaOkxMargin(mode: 'cross', liqPx: '1900'),
    dcaOkxSwap(id: 'BAD-USDT-SWAP'),
  ],
);

String _readAt(WidgetTester tester) => tester
    .widget<Text>(find.textContaining('Đọc từ '))
    .data!
    .split(' lúc ')
    .last;

void main() {
  Future<void> open(
    WidgetTester tester, {
    DcaExchanges? exchanges,
    DcaCosts? costs,
    bool hidden = false,
    Size size = const Size(1280, 900),
    double textScale = 1,
    ThemeData? theme,
    bool settle = true,
  }) async {
    var reads = 0;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...(exchanges ?? sol()).overrides(
            costs: costs,
            clock: () => DateTime.utc(2027, 1, 1, 9, 30, reads++),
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
    final exchanges = sol();
    await open(tester, exchanges: exchanges);
    expect(exchanges.accountReads, 1);
    expect(find.text('Vị thế SOL/USDT · Mua'), findsOneWidget);
    expect(find.textContaining('Đọc từ Binance lúc'), findsOneWidget);
    expect(
      find.textContaining('(theo giá thanh lý của Binance)'),
      findsOneWidget,
    );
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
    expect(exchanges.accountReads, 2);
  });

  testWidgets('no figures while the account is read', (tester) async {
    final reply = Completer<AccountSnapshot>();
    await open(tester, exchanges: sol(() => reply.future), settle: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Đang đọc các vị thế…'), findsOneWidget);
    expect(find.textContaining('Tài sản ròng'), findsNothing);
    reply.complete(dcaAccount());
    await tester.pumpAndSettle();
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
  });

  testWidgets('without a position there is a reason and no figure', (
    tester,
  ) async {
    for (final (exchanges, reason, action) in [
      (
        DcaExchanges(hasOkx: false, hasBinance: false),
        'Chưa có kết nối sàn nào',
        'Thêm kết nối',
      ),
      (sol(() => dcaAccount(row: false)), 'Không có vị thế', 'Đọc lại'),
      (
        sol(() => throw StateError('down')),
        'Không đọc được Binance Margin.\nPhần còn lại không có vị thế',
        'Thử lại',
      ),
      (
        sol(() => throw _locked),
        'Cần kiểm tra lại kết nối Binance',
        'Kiểm tra kết nối',
      ),
      (
        sol(() => dcaAccount(row: false, wallet: null)),
        'Bản web này không đọc được Binance Margin',
        'Thử lại',
      ),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, exchanges: exchanges);
      expect(find.textContaining(reason), findsOneWidget, reason: reason);
      expect(find.widgetWithText(OutlinedButton, action), findsOneWidget);
      expect(find.textContaining('Tài sản ròng'), findsNothing);
      expect(find.byType(DcaLineChart), findsNothing);
    }
  });

  testWidgets('another position changes figures, words and prices', (
    tester,
  ) async {
    final exchanges = both();
    await open(tester, exchanges: exchanges);
    expect(find.text('OKX · 4 vị thế'), findsOneWidget);
    expect(find.text('Binance · 2 vị thế'), findsOneWidget);
    // The largest one first.
    expect(find.text('Vị thế ETH/USDT · Mua'), findsOneWidget);
    expect(find.text('Đọc từ OKX lúc ${_readAt(tester)}'), findsOneWidget);
    expect(find.text('ETH đang mua'), findsNothing);
    expect(find.textContaining('Thanh lý T2/2027'), findsWidgets);
    await choose(tester, 'b');
    expect(find.text('ETH đang mua'), findsOneWidget);
    expect(find.text('Phí funding'), findsNWidgets(2));
    expect(find.text('Nợ'), findsNothing);
    String rate() =>
        tester.widget<TextField>(field('dca-rate')).controller!.text;
    expect(rate(), '10.95');
    await type(tester, field('dca-rate'), '20');
    await type(tester, price('b', 11), '9000');

    Future<void> pick(String pair, String part) async {
      final row = find.ancestor(
        of: find.text(part),
        matching: find.byType(InkWell),
      );
      await tester.ensureVisible(row.first);
      await tester.tap(row.first);
      await tester.pumpAndSettle();
      expect(find.text('Vị thế $pair'), findsOneWidget);
    }

    await pick('ETH/USDT · Bán khống', 'ETH/USDT · Bán khống');
    expect(rate(), '0');
    expect(find.textContaining('bán khống thêm bằng tổng'), findsOneWidget);
    expect(find.text('Đòn bẩy thêm (USDT)'), findsOneWidget);
    // Typed prices belong to the coin, not to the position.
    expect(find.text('Bạn nhập'), findsOneWidget);
    await choose(tester, 'e');
    expect(find.text('ETH bán khống'), findsOneWidget);
    expect(inRow('e', 'Tài sản ròng 8,576.36'), findsOneWidget);
    expect(find.textContaining('Thanh lý'), findsWidgets);

    await pick('SOL/USDT · Mua', 'SOL/USDT · Mua');
    expect(rate(), '10');
    expect(find.text('Vay thêm (USDT)'), findsOneWidget);
    expect(find.text('Bạn nhập'), findsNothing);
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('dca-read')));
    await tester.tap(find.byKey(const Key('dca-read')));
    await tester.pumpAndSettle();
    expect(find.text('Vị thế SOL/USDT · Mua'), findsOneWidget);
  });

  testWidgets('an unusable position says why and cannot be chosen', (
    tester,
  ) async {
    await open(tester, exchanges: both());
    for (final reason in ['ký quỹ bằng coin', 'không khớp với giá trị']) {
      final text = find.textContaining(reason);
      expect(text, findsOneWidget);
      await tester.ensureVisible(text);
      await tester.tap(text);
      await tester.pumpAndSettle();
      expect(find.text('Vị thế ETH/USDT · Mua'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await open(
      tester,
      exchanges: DcaExchanges(
        hasBinance: false,
        okxRows: [dcaOkxSwap(id: 'ETH-USD-SWAP')],
      ),
    );
    expect(find.textContaining('ký quỹ bằng coin'), findsOneWidget);
    expect(find.byKey(const Key('dca-read')), findsOneWidget);
    expect(find.byType(DcaLineChart), findsNothing);
  });

  testWidgets('one failing exchange is named beside the other', (tester) async {
    await open(
      tester,
      exchanges: DcaExchanges(okxFails: true, account: dcaAccount),
    );
    expect(find.text('Không đọc được vị thế OKX.'), findsOneWidget);
    expect(inRow('a', 'Tài sản ròng 9,256.60'), findsOneWidget);
  });

  testWidgets('a long list opens on demand', (tester) async {
    await open(
      tester,
      exchanges: DcaExchanges(
        hasBinance: false,
        okxRows: [for (var i = 1; i <= 7; i++) dcaOkxSwap()..['posId'] = '$i'],
      ),
    );
    expect(find.text('ETH/USDT · Mua'), findsNWidgets(4));
    await tester.tap(find.text('Xem tất cả 7 vị thế'));
    await tester.pumpAndSettle();
    expect(find.text('ETH/USDT · Mua'), findsNWidgets(7));
  });

  testWidgets('a cross position names its simplification', (tester) async {
    await open(
      tester,
      exchanges: DcaExchanges(
        hasBinance: false,
        okxRows: [dcaOkxSwap(mode: 'cross', margin: '', liqPx: '')],
      ),
    );
    expect(find.textContaining('Vị thế Cross:'), findsOneWidget);
    expect(find.textContaining('dùng ký quỹ của vị thế'), findsOneWidget);
    await type(tester, field('dca-collateral'), '9000');
    expect(find.text('Vị thế ETH/USDT · Mua (đã sửa)'), findsOneWidget);
    await type(tester, field('dca-maintenance'), '60');
    expect(find.text('Từ 0 đến 50'), findsOneWidget);
  });

  testWidgets('cheap coins show digits that matter', (tester) async {
    await open(
      tester,
      exchanges: sol(
        () => dcaAccount(
          base: '1000000',
          borrowed: '5',
          interest: '0',
          quoteNet: '-5',
          price: '0.00001234',
          liquidation: '0.00000525',
        ),
      ),
      costs: DcaCosts(average: 0.00001, quantity: 1000000),
    );
    expect(find.text('0.00001234'), findsOneWidget);
    expect(
      tester.widget<TextField>(price('a', 0)).controller!.text,
      '0.000011706',
    );
    expect(tester.takeException(), isNull);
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

  Finder inWay(String way, String text) => find.descendant(
    of: find.byKey(ValueKey('dca-handling-$way')),
    matching: find.text(text),
  );

  Future<void> handle(WidgetTester tester, String way) async {
    final row = find.byKey(ValueKey('dca-handling-$way'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('the ways of handling are compared and applied', (tester) async {
    await open(tester);
    for (final (way, texts) in [
      ('none', ['+231%', '+204%', '-8%', '× T9', '× T11']),
      ('noLoan', ['+211%', '+204%', '-10%', '× T9', '-77%']),
      ('protect', ['+192%', '+204%', '-13%', '× T9', '-76%']),
      ('reduce', ['+192%', '+204%', '-13%', '-44%', '-76%']),
      ('topUp', ['+192%', '+204%', '-13%', '-36%', '-76%']),
    ]) {
      for (final text in texts) {
        expect(inWay(way, text), findsOneWidget, reason: '$way $text');
      }
    }
    expect(
      tester.widget<Text>(inWay('reduce', '-44%')).style!.color,
      PnlColors.lightNegative,
    );
    // Safe today: the price at which the level is reached.
    expect(find.textContaining('Giá về 45.30'), findsOneWidget);
    expect(find.text('Xử lý'), findsNothing);
    await choose(tester, 'd');
    expect(find.textContaining('Thanh lý ngày 15/09/2027'), findsOneWidget);

    await handle(tester, 'reduce');
    expect(inRow('d', 'Tài sản ròng 1,571.22'), findsOneWidget);
    expect(find.textContaining('Thanh lý ngày'), findsNothing);
    expect(
      find.textContaining('Đang áp dụng: Giảm vị thế, mức an toàn 30%.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('xử lý 4 tháng. Tổng đã đóng 9.6798 SOL.'),
      findsOneWidget,
    );
    expect(find.text('Xử lý'), findsOneWidget);
    expect(find.text('Trả nợ'), findsWidgets);
    expect(find.textContaining('Đóng '), findsWidgets);
    expect(find.text('DCA'), findsNWidgets(8));

    await handle(tester, 'topUp');
    expect(
      find.textContaining('Tổng đã nạp thêm 206.63 USDT.'),
      findsOneWidget,
    );
    await type(tester, field('dca-reserve'), '0');
    expect(inWay('topUp', '× T9'), findsOneWidget);
    await type(tester, field('dca-level'), '20');
    expect(inWay('reduce', '× T9'), findsOneWidget);
    await type(tester, field('dca-level'), '90');
    expect(find.text('Từ 5 đến 80'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('dca-reset')));
    await tester.tap(find.byKey(const Key('dca-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dca-reset-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Từ 5 đến 80'), findsNothing);
    expect(find.text('Xử lý'), findsNothing);
    expect(inWay('reduce', '-44%'), findsOneWidget);
  });

  testWidgets('today tells what reaches the level, for each kind', (
    tester,
  ) async {
    await open(tester, exchanges: both());
    // The exchange gives 2262 here, so a little less than the reference.
    expect(find.text('5.75%'), findsOneWidget);
    expect(find.text('Nạp thêm ký quỹ'), findsOneWidget);
    expect(find.text('Hoặc đóng bớt'), findsOneWidget);
    await handle(tester, 'reduce');
    expect(find.textContaining('Ngay hôm nay: đóng 1.58'), findsOneWidget);
    await type(tester, field('dca-level'), '5');
    expect(find.textContaining('Đang ở trên mức an toàn'), findsOneWidget);
    expect(find.text('Hoặc đóng bớt'), findsNothing);
    expect(find.textContaining('Ngay hôm nay'), findsNothing);
    await type(tester, field('dca-level'), '30');

    final short = find.text('ETH/USDT · Bán khống');
    await tester.ensureVisible(short);
    await tester.tap(short);
    await tester.pumpAndSettle();
    expect(find.text('771.20 USDT'), findsOneWidget);
    expect(find.textContaining('1.0484 ETH (≈ '), findsOneWidget);
    await type(tester, field('dca-level'), '10');
    expect(find.textContaining('Giá lên 2,487.56'), findsOneWidget);

    // A margin long repays its debt.
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester);
    await type(tester, field('dca-level'), '60');
    expect(find.text('Trả bớt nợ'), findsOneWidget);
    expect(find.text('81.13 USDT'), findsOneWidget);
    // Without debt there is no liquidation.
    await type(tester, field('dca-principal'), '0');
    await type(tester, field('dca-interest'), '0');
    expect(find.textContaining('không có giá thanh lý'), findsOneWidget);
  });

  testWidgets('today on a cross position is called approximate', (
    tester,
  ) async {
    await open(tester);
    expect(find.textContaining('chỉ gần đúng'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(
      tester,
      exchanges: DcaExchanges(
        hasBinance: false,
        okxRows: [dcaOkxSwap(mode: 'cross')],
      ),
    );
    expect(find.textContaining('chỉ gần đúng'), findsOneWidget);
  });

  test('amounts are rounded up to what is shown', () {
    expect(dcaRoundUp(1156.8, isMoney: true), 1156.8);
    expect(dcaRoundUp(1.0483961), 1.0484);
    expect(dcaRoundUp(0.00123401), closeTo(0.0012341, 1e-12));
    expect(dcaRoundUp(0), 0);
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
      expect(color(find.text('-122.20 USDT')), down);
      expect(color(find.text('Lãi/lỗ -122.20')), down);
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
    await open(tester, exchanges: sol(() => dcaAccount(price: live)));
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
    expect(find.text('Vị thế SOL/USDT · Mua (đã sửa)'), findsOneWidget);
    expect(find.textContaining('(bạn nhập)'), findsOneWidget);
    expect(find.textContaining('Thanh lý T8/2027'), findsOneWidget);
    await type(tester, field('dca-ratio'), '3');
    expect(find.text('Từ 1 đến 2'), findsOneWidget);
    expect(find.textContaining('Thanh lý T8/2027'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('dca-read')));
    await tester.tap(find.byKey(const Key('dca-read')));
    await tester.pumpAndSettle();
    expect(find.text('Vị thế SOL/USDT · Mua'), findsOneWidget);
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
      exchanges: sol(() => dcaAccount(quoteNet: '-252', liquidation: '0')),
    );
    expect(find.textContaining('trên 80.00% số SOL'), findsOneWidget);
    expect(find.textContaining('Cặp còn 50.00 USDT'), findsOneWidget);
    expect(find.textContaining('Binance chưa cho giá'), findsOneWidget);
  });

  testWidgets('hidden balances leave no amount', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, hidden: true, exchanges: both());
    expect(spoken(tester).where((s) => s.contains(RegExp(r'\d'))), isEmpty);
    expect(
      tester
          .widgetList<Text>(find.byType(Text))
          .where((t) => (t.data ?? '').contains(RegExp(r'\d'))),
      isEmpty,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('ETH'), findsNothing);
    await tester.tap(find.text('Hiện số dư'));
    await tester.pumpAndSettle();
    expect(find.text('Vị thế ETH/USDT · Mua'), findsOneWidget);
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
          await open(
            tester,
            size: size,
            textScale: scale,
            theme: theme,
            exchanges: both(),
          );
          await handle(tester, 'reduce');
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

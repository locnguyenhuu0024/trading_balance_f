import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/theme/app_theme.dart';
import 'package:trading_balance_f/core/timezone/app_time_zone.dart';
import 'package:trading_balance_f/features/fractal_tracker/data/fractal_model.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/fractal_screen.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_provider.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/widgets/fractal_card.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/widgets/fractal_chart.dart';

import '../../support/fake_market_source.dart';
import '../../support/fractal_fixtures.dart';

const _boundary = Key('preview');

void main() {
  late FakeMarketSource source;

  Future<void> open(
    WidgetTester tester, {
    double width = 390,
    double height = 3200,
    double textScale = 1,
    DateTime? listedAt,
    Brightness brightness = Brightness.light,
    List<Override> overrides = const [],
  }) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    final clock = fractalTestClock(tester);
    source = FakeMarketSource(
      clock: clock,
      listedAt: listedAt,
      priceAt: (hour) =>
          100 +
          (hour.millisecondsSinceEpoch ~/ 3600000 * 7) % 23 -
          hour.day / 4,
    )..price = 104;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fractalOverrides(source, clock: clock),
          ...overrides,
        ],
        child: MaterialApp(
          theme: brightness == Brightness.light
              ? AppTheme.light
              : AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: RepaintBoundary(key: _boundary, child: child),
          ),
          home: const FractalScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  Finder card(String timeframe) => find.byKey(ValueKey(timeframe));
  Finder inCard(String timeframe, Finder finder) =>
      find.descendant(of: card(timeframe), matching: finder);

  testWidgets('every frame marks the open price of its whole period', (
    tester,
  ) async {
    await open(tester);
    for (final (timeframe, count) in [
      ('D1', 1),
      ('W1', 1),
      ('M1', 2),
      ('Y1', 2),
    ]) {
      final charts = inCard(timeframe, find.byType(FractalChart));
      expect(charts, findsNWidgets(count), reason: timeframe);
      final data = tester.widget<FractalCard>(card(timeframe)).frame.data!;
      for (var i = 0; i < count; i++) {
        final chart = tester.widget<FractalChart>(charts.at(i));
        expect(chart.openPrice, data.openPrice);
        final y = fractalChartY(
          data.openPrice!,
          data.low!,
          data.high!,
          chart.height,
        );
        final width = tester.getSize(charts.at(i)).width;
        // Dashes run from the first pixel to the end of the chart.
        final lines = <(Offset, Offset)>[];
        expect(
          find.descendant(of: charts.at(i), matching: find.byType(CustomPaint)),
          paints..everything((method, arguments) {
            if (method == #drawLine) {
              lines.add((arguments[0] as Offset, arguments[1] as Offset));
            }
            return true;
          }),
        );
        final dashes = lines.where(
          (l) => l.$1.dy == y && l.$2.dy == y && l.$1.dx < l.$2.dx,
        );
        expect(dashes.first.$1.dx, 0);
        expect(dashes.last.$2.dx, greaterThan(width - 10));
      }
      expect(tester.widget<FractalChart>(charts.first).lineLabel, 'Mở');
    }
    expect(
      find.text('Vạch ngang nét đứt: giá mở cửa của cả khung'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Vạch giá mở cửa')), findsNWidgets(4));
    await close(tester);
  });

  testWidgets('every frame shows its change against its own open', (
    tester,
  ) async {
    await open(tester);
    // The price is 104; the opens are 103.25, 96.5, 100.75 and 114.75.
    for (final (timeframe, text, spoken) in [
      ('D1', '+0.73%', 'Tăng 0.73%'),
      ('W1', '+7.77%', 'Tăng 7.77%'),
      ('M1', '+3.23%', 'Tăng 3.23%'),
      ('Y1', '-9.37%', 'Giảm 9.37%'),
    ]) {
      expect(inCard(timeframe, find.text(text)), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('$spoken so với giá mở cửa')),
        findsOneWidget,
      );
    }
    // The change follows the live price without new candles.
    final reads = source.calls.length;
    source.price = 103.25;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(inCard('D1', find.text('0.00%')), findsOneWidget);
    expect(source.calls.length, reads);
    await close(tester);
  });

  test('change needs an open and a price', () {
    FractalData data(double? open, double? price) => FractalData(
      timeframeLabel: 'D1',
      quarters: [
        QuarterData('1')
          ..open = open
          ..high = 1
          ..low = 1
          ..close = price,
      ],
      currentPrice: price,
    );
    expect(data(200, 150).changePercent, -25);
    expect(data(null, null).changePercent, isNull);
    expect(data(0, 5).changePercent, isNull);
  });

  testWidgets('the page is in UTC whatever the settings say', (tester) async {
    await open(
      tester,
      overrides: [
        appTimeZoneProvider.overrideWith((ref) => 'Asia/Ho_Chi_Minh'),
      ],
    );
    expect(find.textContaining('Giờ nến: UTC'), findsOneWidget);
    // 12:30 UTC is 19:30 in Ho Chi Minh City; the day is 52.1% over in UTC.
    expect(inCard('D1', find.text('52.1%')), findsOneWidget);
    expect(inCard('D1', find.text('103.25')), findsOneWidget);
    await close(tester);
  });

  for (final width in [470.0, 800.0]) {
    testWidgets('the wide header fits large text at $width', (tester) async {
      await open(tester, width: width, height: 4200, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(inCard('Y1', find.text('-9.37%')), findsOneWidget);
      await close(tester);
    });
  }

  test('chart positions', () {
    expect(fractalChartY(100, 100, 200, 60), 60);
    expect(fractalChartY(200, 100, 200, 60), 0);
    expect(fractalChartY(150, 100, 200, 60), 30);
    expect(fractalChartY(100, 100, 100, 60), 30);
  });

  test('day labels keep every fifth day and the last', () {
    List<String> shown(int days) => fractalDayLabels([
      for (var day = 1; day <= days; day++) '$day',
    ]).where((label) => label.isNotEmpty).toList();
    expect(shown(31), ['1', '5', '10', '15', '20', '25', '31']);
    expect(shown(3), ['1', '3']);
  });

  testWidgets('an empty month keeps its arrows and leads back', (tester) async {
    await open(tester, listedAt: DateTime.utc(2024, 9, 10));
    final next = inCard('M1', find.byTooltip('Tháng sau'));
    VoidCallback? onNext() => tester
        .widget<IconButton>(
          find.ancestor(of: next, matching: find.byType(IconButton)),
        )
        .onPressed;
    expect(onNext(), isNull);
    await tester.tap(inCard('M1', find.byTooltip('Tháng trước')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Tháng 9/2024'), findsOneWidget);
    expect(inCard('M1', find.text('Đóng cửa ')), findsOneWidget);
    await tester.tap(inCard('M1', find.byTooltip('Tháng trước')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Tháng 8/2024'), findsOneWidget);
    expect(
      inCard('M1', find.text('Không có nến trong kỳ này')),
      findsOneWidget,
    );
    expect(inCard('M1', find.byType(FractalChart)), findsNothing);
    expect(onNext(), isNotNull);
    await tester.tap(find.text('Về hiện tại'));
    await tester.pump();
    expect(find.text('Tháng 10/2024'), findsOneWidget);
    expect(inCard('M1', find.byType(FractalChart)), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('a frame that never loaded offers a retry of its own', (
    tester,
  ) async {
    await open(tester);
    source.candleError = (bar, _) => bar == '1Mutc' ? StateError('down') : null;
    await tester.tap(inCard('Y1', find.byTooltip('Năm trước')));
    await tester.pump();
    await tester.pump();
    expect(inCard('Y1', find.text('Lỗi tải dữ liệu')), findsOneWidget);
    expect(inCard('D1', find.byType(FractalChart)), findsOneWidget);
    source.candleError = null;
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    await tester.pump();
    expect(inCard('Y1', find.byType(FractalChart)), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('a failed reload keeps the values and says so', (tester) async {
    await open(tester);
    source.candleError = (_, _) => StateError('down');
    for (var i = 0; i < 61; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      inCard('D1', find.text('Chưa cập nhật được nến, đang thử lại')),
      findsOneWidget,
    );
    expect(inCard('D1', find.byType(FractalChart)), findsOneWidget);
    await close(tester);
  });

  testWidgets('a year shows calendar quarters', (tester) async {
    await open(tester);
    expect(inCard('Y1', find.text('01/01 – 31/03')), findsOneWidget);
    expect(inCard('Y1', find.text('01/10 – 31/12')), findsOneWidget);
    await close(tester);
  });

  testWidgets('the typed coin is applied with the keyboard', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Đổi Coin'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), ' sol ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FractalScreen)),
    );
    expect(container.read(selectedCoinProvider), 'SOL');
    expect(source.calls.last.coin, 'SOL');
    await close(tester);
  });

  for (final (name, width, scale, brightness) in [
    ('390', 390.0, 1.0, Brightness.light),
    ('320-x2', 320.0, 2.0, Brightness.dark),
  ]) {
    testWidgets('fits at $name', (tester) async {
      await tester.runAsync(_loadFonts);
      await open(
        tester,
        width: width,
        height: scale == 1 ? 2100 : 4200,
        textScale: scale,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('HƯỚNG DẪN XEM:'), findsOneWidget);
      await _writePreview(tester, 'bmag-$name.png');
      await close(tester);
    });
  }
}

Future<void> _loadFonts() async {
  var directory = File(Platform.resolvedExecutable).absolute.parent;
  while (directory.path != directory.parent.path) {
    final fonts = '${directory.path}/bin/cache/artifacts/material_fonts';
    if (await Directory(fonts).exists()) {
      for (final (family, file) in [
        ('Roboto', 'roboto-regular.ttf'),
        ('MaterialIcons', 'materialicons-regular.otf'),
      ]) {
        final bytes = await File('$fonts/$file').readAsBytes();
        await (FontLoader(
          family,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
      return;
    }
    directory = directory.parent;
  }
}

Future<void> _writePreview(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundary),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory('build/forms-preview').create(recursive: true);
    await File(
      'build/forms-preview/$name',
    ).writeAsBytes(png!.buffer.asUint8List());
  });
}

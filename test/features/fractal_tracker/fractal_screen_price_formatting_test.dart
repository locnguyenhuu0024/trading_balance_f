import 'package:trading_balance_f/core/widgets/app_motion.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/theme/app_theme.dart';
import 'package:trading_balance_f/core/exchange/exchange_models.dart';
import 'package:trading_balance_f/core/exchange/exchange_registry.dart';
import 'package:trading_balance_f/core/exchange/exchange_scope.dart';
import 'package:trading_balance_f/exchanges/okx/okx_adapter.dart';
import '../../support/fake_exchange_adapter.dart';
import '../../support/fake_market_source.dart';
import '../../support/fractal_fixtures.dart';
import 'package:trading_balance_f/core/exchange/market_source.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/fractal_screen.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_provider.dart';

/// One candle, opened in the running hour (or month for a year).
class _OneCandleSource extends FakeMarketSource {
  _OneCandleSource({this.empty = false})
    : super(priceAt: (_) => 0, clock: fractalTestNow) {
    price = 0.09117;
  }
  final bool empty;

  @override
  Future<List<RawCandle>> fractalCandles({
    required String coin,
    required String bar,
    required int limit,
    required int endTime,
  }) async {
    final gate = this.gate;
    if (gate != null) await gate.future;
    final open = bar == '1Mutc'
        ? DateTime.utc(now.year, now.month)
        : DateTime.utc(now.year, now.month, now.day, now.hour);
    final ts = open.millisecondsSinceEpoch;
    if (empty || ts >= endTime) return [];
    return [
      ['$ts', '123.4567', '1234567.89', '0.00001234', '0.09117'],
    ];
  }
}

/// Rises from January to March, falls from April to June, then stays flat.
FakeMarketSource _waveSource() => FakeMarketSource(
  clock: fractalTestNow,
  priceAt: (hour) => switch (hour.month) {
    <= 3 => 100.0 + hour.month * 10 + hour.day / 10,
    <= 6 => 200.0 - hour.month * 10 - hour.day / 10,
    _ => 150.0 + hour.day % 7,
  },
);

Widget _screen(MarketSource source) => ProviderScope(
  overrides: fractalOverrides(source, clock: fractalTestNow),
  child: const MaterialApp(home: FractalScreen()),
);

Widget _responsiveScreen(MarketSource source, double textScale) {
  return ProviderScope(
    overrides: fractalOverrides(source, clock: fractalTestNow),
    child: MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        return RepaintBoundary(
          key: _fractalPreviewKey,
          child: MediaQuery(
            data: mediaQuery.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const FractalScreen(),
    ),
  );
}

void main() {
  testWidgets('switching exchange hides previous fractal while Binance loads', (
    tester,
  ) async {
    final binance = _OneCandleSource()..gate = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        exchangeRegistryProvider.overrideWith(
          (ref) => [
            const ExchangeRegistration(
              profile: ConnectionProfile(
                connectionId: 'okx-default',
                exchange: ExchangeId.okx,
                label: 'OKX',
              ),
              adapter: OkxAdapter(),
            ),
            ExchangeRegistration(
              profile: const ConnectionProfile(
                connectionId: 'binance',
                exchange: ExchangeId.binance,
                label: 'Binance',
              ),
              adapter: FakeExchangeAdapter(),
            ),
          ],
        ),
        fractalClockProvider.overrideWithValue(fractalTestNow),
        fractalMarketSourceProvider.overrideWith(
          (ref, id) => id == 'binance' ? binance : _OneCandleSource(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FractalScreen()),
      ),
    );
    await tester.pump();
    expect(find.textContaining('0.09117'), findsWidgets);
    container.read(selectedConnectionIdProvider.notifier).state = 'binance';
    await tester.pump();
    expect(find.textContaining('0.09117'), findsNothing);
    expect(find.byType(AppSkeleton), findsWidgets);
    binance.gate!.complete();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SizedBox.shrink(),
      ),
    );
    await tester.pump();
  });

  testWidgets('BMAG displays Binance as the price source', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exchangeRegistryProvider.overrideWith(
            (ref) => [
              const ExchangeRegistration(
                profile: ConnectionProfile(
                  connectionId: 'okx-default',
                  exchange: ExchangeId.okx,
                  label: 'OKX',
                ),
                adapter: OkxAdapter(),
              ),
              ExchangeRegistration(
                profile: const ConnectionProfile(
                  connectionId: 'binance',
                  exchange: ExchangeId.binance,
                  label: 'Binance',
                ),
                adapter: FakeExchangeAdapter(),
              ),
            ],
          ),
          selectedConnectionIdProvider.overrideWith((ref) => 'binance'),
          ...fractalOverrides(_OneCandleSource(), clock: fractalTestNow),
        ],
        child: const MaterialApp(home: FractalScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Nguồn giá: Binance · Giờ nến: UTC'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quick coin preset remains usable at narrow enlarged width', (
    tester,
  ) async {
    await tester.runAsync(_loadFractalPreviewFonts);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);
    await tester.pumpWidget(_responsiveScreen(_OneCandleSource(), 1.6));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.widgetWithText(TextButton, 'BTC'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final ethText = find.text('ETH');
    expect(ethText, findsOneWidget);
    final ethPreset = find.ancestor(
      of: ethText,
      matching: find.byType(InkWell),
    );
    expect(tester.getRect(ethPreset).height, greaterThanOrEqualTo(48));
    expect(tester.widget<Text>(ethText).style?.fontSize, 14);
    expect(tester.takeException(), isNull);
    await _writeFractalPreview(
      tester,
      'fractal-coin-preset-mobile-320-scale-1.6.png',
    );

    await tester.tap(ethText);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'ETH'), findsOneWidget);
    expect(find.text('Chọn Coin'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('formats Fractal current, open, high and low prices adaptively', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(_OneCandleSource()));
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('Làm mới dữ liệu'), findsOneWidget);
    expect(find.text(r'$0.09117'), findsWidgets);
    expect(find.text('Mở: 123.4567'), findsWidgets);
    expect(find.text('🔥 1,234,567.89'), findsWidgets);
    expect(find.text('💧 0.00001234'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('keeps missing Fractal quarter prices as placeholders', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(_OneCandleSource(empty: true)));
    await tester.pump();
    await tester.pump();

    expect(find.text('Không có nến trong kỳ này'), findsWidgets);
    expect(find.text('--'), findsWidgets);
    expect(find.textContaining('Mở: '), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual Fractal refresh waits for the selected data read', (
    tester,
  ) async {
    final source = _OneCandleSource();
    await tester.pumpWidget(_screen(source));
    await tester.pumpAndSettle();

    VoidCallback? onPressed() => tester
        .widget<IconButton>(find.byKey(const Key('fractal-manual-refresh')))
        .onPressed;
    source.gate = Completer<void>();
    await tester.tap(find.byKey(const Key('fractal-manual-refresh')));
    await tester.pump();
    expect(onPressed(), isNull);
    source.gate!.complete();
    await tester.pump();
    await tester.pump();
    expect(onPressed(), isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'keeps populated Fractal content usable at 320px with large text',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      final semantics = tester.ensureSemantics();

      try {
        for (final textScale in [1.5, 2.0]) {
          await tester.pumpWidget(_responsiveScreen(_waveSource(), textScale));
          await tester.pump();
          await tester.pump();

          expect(find.text('MA TRẬN ĐỒNG PHA (CONFLUENCE)'), findsOneWidget);
          final refreshRect = tester.getRect(
            find.byKey(const Key('fractal-manual-refresh')),
          );
          expect(refreshRect.width, 48);
          expect(refreshRect.height, 48);
          expect(refreshRect.right, lessThanOrEqualTo(320));
          expect(find.text('LIVE'), findsOneWidget);
          expect(find.text('Tiến trình thời gian:'), findsWidgets);
          await tester.scrollUntilVisible(
            find.text('Q1'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          expect(
            find.bySemanticsLabel(RegExp('Q1:.*tăng, nến rỗng')),
            findsWidgets,
          );
          expect(
            find.bySemanticsLabel(RegExp('Q2:.*giảm, nến đặc')),
            findsWidgets,
          );

          await tester.scrollUntilVisible(
            find.text('Tăng: nến rỗng'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          expect(find.text('Tăng: nến rỗng'), findsOneWidget);
          expect(find.text('Giảm: nến đặc'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
        }
      } finally {
        semantics.dispose();
      }
    },
  );
}

const _fractalPreviewKey = ValueKey('fractal-screen-preview');

Future<void> _loadFractalPreviewFonts() async {
  var directory = File(Platform.resolvedExecutable).absolute.parent;
  while (directory.path != directory.parent.path) {
    final fonts = Directory(
      '${directory.path}${Platform.pathSeparator}bin${Platform.pathSeparator}'
      'cache${Platform.pathSeparator}artifacts${Platform.pathSeparator}'
      'material_fonts',
    );
    if (await fonts.exists()) {
      for (final font in {
        'Roboto': 'roboto-regular.ttf',
        'MaterialIcons': 'materialicons-regular.otf',
      }.entries) {
        final file = File(
          '${fonts.path}${Platform.pathSeparator}${font.value}',
        );
        if (!await file.exists()) continue;
        final bytes = await file.readAsBytes();
        final loader = FontLoader(font.key)
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
      return;
    }
    directory = directory.parent;
  }
}

Future<void> _writeFractalPreview(WidgetTester tester, String filename) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_fractalPreviewKey),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
  expect(image, isNotNull);
  final capturedImage = image!;
  final png = await tester.runAsync(
    () => capturedImage.toByteData(format: ui.ImageByteFormat.png),
  );
  capturedImage.dispose();
  expect(png, isNotNull);
  final bytes = png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  await tester.runAsync(() async {
    final directory = Directory('build/forms-preview');
    await directory.create(recursive: true);
    await File('${directory.path}/$filename').writeAsBytes(bytes, flush: true);
  });
}

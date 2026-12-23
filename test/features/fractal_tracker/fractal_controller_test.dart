import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/exchange/market_source.dart';
import 'package:trading_balance_f/core/network/request_coordinator.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/fractal_screen.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_controller.dart';
import 'package:trading_balance_f/features/fractal_tracker/presentation/providers/fractal_provider.dart';

import '../../support/fake_market_source.dart';
import '../../support/fractal_fixtures.dart';

const _refresh = Key('fractal-manual-refresh');

void main() {
  late FakeMarketSource source;
  late ProviderContainer container;

  Future<void> open(WidgetTester tester) async {
    final clock = fractalTestClock(tester);
    source = FakeMarketSource(clock: clock, priceAt: (_) => 100);
    container = ProviderContainer(
      overrides: fractalOverrides(source, clock: clock),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FractalScreen()),
      ),
    );
    await tester.pump();
  }

  Future<void> seconds(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  FractalPageState state() => container.read(
    fractalControllerProvider(container.read(fractalQueryProvider)),
  );
  FractalFrameView frame(String timeframe) =>
      state().frames.firstWhere((frame) => frame.timeframe == timeframe);
  // Leaving the page must stop the timer; the binding fails on pending timers.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SizedBox.shrink(),
      ),
    );
    await tester.pump();
  }

  testWidgets('a minute costs one price read a second and two reloads', (
    tester,
  ) async {
    await open(tester);
    expect(state().frames.every((frame) => frame.data != null), isTrue);
    final prices = source.priceReads;
    source.calls.clear();
    await seconds(tester, 61);
    expect(source.priceReads - prices, inInclusiveRange(55, 61));
    expect(source.calls, hasLength(2));
    expect(source.calls.every((call) => call.bar == '1H'), isTrue);
    // A reload asks for the newest bars only.
    expect(source.calls.every((call) => call.limit <= 3), isTrue);
    await seconds(tester, 240);
    expect(source.calls.where((call) => call.bar == '1Mutc'), hasLength(1));
    await close(tester);
  });

  testWidgets('a closed month is read once, until a manual refresh', (
    tester,
  ) async {
    await open(tester);
    container.read(selectedMonthProvider.notifier).state = DateTime(2024, 8);
    await seconds(tester, 1);
    final september = DateTime.utc(2024, 9).millisecondsSinceEpoch;
    int augustReads() =>
        source.calls.where((call) => call.endTime <= september).length;
    expect(frame('M1').data!.subCandles, hasLength(31));
    final first = augustReads();
    await seconds(tester, 400);
    expect(augustReads(), first);
    container.read(selectedMonthProvider.notifier).state = DateTime(2024, 10);
    await seconds(tester, 1);
    container.read(selectedMonthProvider.notifier).state = DateTime(2024, 8);
    await seconds(tester, 1);
    expect(augustReads(), first);
    await tester.tap(find.byKey(_refresh));
    await tester.pump();
    expect(augustReads(), first * 2);
    await close(tester);
  });

  testWidgets('values of another coin or month are never shown', (
    tester,
  ) async {
    await open(tester);
    final gate = source.gate = Completer<void>();
    container.read(selectedMonthProvider.notifier).state = DateTime(2024, 8);
    await tester.pump();
    expect(frame('M1').data, isNull);
    expect(frame('D1').data, isNotNull);
    container.read(selectedCoinProvider.notifier).state = 'ETH';
    await tester.pump();
    expect(state().frames.every((frame) => frame.data == null), isTrue);
    expect(find.textContaining(r'$100'), findsNothing);
    gate.complete();
    await tester.pump();
    await tester.pump();
    expect(source.calls.last.coin, 'ETH');
    expect(frame('D1').data, isNotNull);
    await close(tester);
  });

  testWidgets('live prices move the running candle and keep its wick', (
    tester,
  ) async {
    await open(tester);
    source.price = 130;
    await seconds(tester, 2);
    source.price = 90;
    await seconds(tester, 2);
    for (final timeframe in fractalTimeframes) {
      final data = frame(timeframe).data!;
      expect(data.currentPrice, 90, reason: timeframe);
      expect(data.high, 130, reason: timeframe);
      expect(data.low, 90, reason: timeframe);
      expect(data.openPrice, 100, reason: timeframe);
    }
    await close(tester);
  });

  testWidgets('one failing frame keeps its values and the others', (
    tester,
  ) async {
    await open(tester);
    source.candleError = (bar, _) => bar == '1H' ? StateError('down') : null;
    await seconds(tester, 62);
    expect(frame('D1').error, isNotNull);
    expect(frame('D1').data, isNotNull);
    expect(frame('Y1').error, isNull);
    source.candleError = null;
    await seconds(tester, 40);
    expect(frame('D1').error, isNull);
    await close(tester);
  });

  testWidgets('retries back off to 30 seconds', (tester) async {
    await open(tester);
    source.priceError = StateError('down');
    await seconds(tester, 1);
    final before = source.priceReads;
    // Retries follow after 1, 2, 4, 8, 16 and then every 30 seconds.
    await seconds(tester, 31);
    expect(source.priceReads - before, 5);
    await seconds(tester, 60);
    expect(source.priceReads - before, 7);
    await close(tester);
  });

  testWidgets('a rate limit is respected', (tester) async {
    await open(tester);
    source.priceError = RequestBackoffException(
      lane: RequestLane.public,
      key: 'x',
      retryAt: fractalTestNow().add(const Duration(minutes: 5)),
    );
    await seconds(tester, 2);
    final before = source.priceReads;
    await seconds(tester, 280);
    expect(source.priceReads, before);
    source.priceError = null;
    await seconds(tester, 30);
    expect(source.priceReads, greaterThan(before));
    await close(tester);
  });

  testWidgets('a hidden app reads nothing and catches up when shown', (
    tester,
  ) async {
    await open(tester);
    final binding = tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    var before = source.priceReads;
    await seconds(tester, 3);
    expect(source.priceReads, greaterThan(before));
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    before = source.priceReads;
    source.calls.clear();
    await seconds(tester, 3 * 3600 ~/ 60);
    await tester.pump(const Duration(hours: 3));
    expect(source.priceReads, before);
    expect(source.calls, isEmpty);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(source.priceReads, before + 1);
    // The reload covers the hours missed while hidden.
    expect(source.calls.first.limit, greaterThanOrEqualTo(4));
    await close(tester);
  });

  testWidgets('the refresh button ignores automatic reads', (tester) async {
    await open(tester);
    VoidCallback? onPressed() =>
        tester.widget<IconButton>(find.byKey(_refresh)).onPressed;
    source.gate = Completer<void>();
    await seconds(tester, 65);
    expect(onPressed(), isNotNull);
    source.gate!.complete();
    await tester.pump();
    await close(tester);
  });

  testWidgets('the badge follows the age of the last price', (tester) async {
    await open(tester);
    await seconds(tester, 1);
    expect(find.text('LIVE'), findsOneWidget);
    source.priceError = StateError('down');
    await seconds(tester, 9);
    expect(find.text('LIVE'), findsOneWidget);
    await seconds(tester, 3);
    expect(find.text('LIVE'), findsNothing);
    expect(find.textContaining('Mất kết nối · 12:30:'), findsOneWidget);
    await close(tester);
  });

  testWidgets('an unknown pair says so', (tester) async {
    await open(tester);
    source.candleError = (_, _) => const UnknownInstrumentException('ZZZQ');
    container.read(selectedCoinProvider.notifier).state = 'ZZZQ';
    await seconds(tester, 2);
    expect(find.textContaining('Không có cặp ZZZQ-USDT'), findsOneWidget);
    final reads = source.calls.length;
    await seconds(tester, 20);
    expect(source.calls, hasLength(reads));
    await close(tester);
  });
}

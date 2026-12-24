import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/navigation/screen_layout.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';

List<String> barIds(ScreenLayout layout, {bool backend = false}) => [
  for (final item in layout.barItems(backendFeatures: backend)) item.id,
];

List<String> moreIds(ScreenLayout layout, {bool backend = false}) => [
  for (final item in layout.moreItems(backendFeatures: backend)) item.id,
];

String stored(List<String> bar, List<String> more, [List<String>? hidden]) =>
    jsonEncode({
      'version': 1,
      'bar': bar,
      'more': more,
      'hidden': hidden ?? <String>[],
    });

class _Storage extends SecureStorageHelper {
  _Storage() : super(const FlutterSecureStorage());

  final saved = <String>[];
  final results = <Completer<void>>[];

  @override
  Future<void> saveScreenLayoutJson(String json) {
    saved.add(json);
    results.add(Completer<void>());
    return results.last.future;
  }
}

void main() {
  const defaultMore = ['bmag', 'support', 'dca', 'connections', 'settings'];

  group('stored arrangement', () {
    test('nothing or damaged data gives the fixed arrangement', () {
      for (final raw in [
        null,
        '',
        '{',
        '[]',
        '3',
        '{"version":2,"bar":[],"more":[]}',
        '{"version":1,"bar":"home","more":[]}',
        '{"version":1}',
      ]) {
        final layout = ScreenLayout.decode(raw);
        expect(barIds(layout), ['home', 'orders', 'market', 'tools']);
        expect(moreIds(layout), defaultMore);
        expect(barIds(layout, backend: true), [
          'home',
          'orders',
          'strategy',
          'market',
          'tools',
        ]);
      }
    });

    test('Settings stays visible even if stored as hidden', () {
      final layout = ScreenLayout.decode(
        stored(['home'], ['settings'], ['settings', 'bmag', 'nonsense', 'dca']),
      );
      expect(layout.hidden, {'bmag', 'dca'});
      expect(moreIds(layout), contains('settings'));
    });

    test('unknown and repeated names go, missing screens come back', () {
      final layout = ScreenLayout.decode(
        jsonEncode({
          'version': 1,
          'bar': ['bmag', 'risk', 'bmag', 7, 'home'],
          'more': ['home', 'settings', 'tools'],
          'hidden': 'dca',
        }),
      );
      expect(barIds(layout), ['bmag', 'home', 'orders', 'market', 'tools']);
      expect(moreIds(layout), ['settings', 'support', 'dca', 'connections']);
      expect(layout.hidden, isEmpty);
    });

    test('survives encode and decode', () {
      final layout = const ScreenLayout()
          .moved('bmag', ScreenGroup.bar, 0, backendFeatures: false)!
          .withVisibility('dca', isVisible: false, backendFeatures: false)!;
      expect(ScreenLayout.decode(layout.encode()), layout);
      expect(barIds(layout).first, 'bmag');
    });
  });

  test('screens beyond the fourth are shown at the top of Thêm', () {
    final layout = ScreenLayout.decode(
      stored(['bmag', 'home', 'orders', 'strategy', 'market'], defaultMore),
    );
    expect(barIds(layout), ['bmag', 'home', 'orders', 'market', 'tools']);
    expect(barIds(layout, backend: true), [
      'bmag',
      'home',
      'orders',
      'strategy',
      'tools',
    ]);
    expect(moreIds(layout, backend: true).first, 'market');
  });

  test('a fifth visible screen in the bar is refused', () {
    final full = const ScreenLayout().moved(
      'bmag',
      ScreenGroup.bar,
      0,
      backendFeatures: false,
    )!;
    expect(
      full.moved('dca', ScreenGroup.bar, 0, backendFeatures: false),
      isNull,
    );
    // A hidden screen may wait there, but cannot be shown while it is full.
    final waiting = full
        .withVisibility('dca', isVisible: false, backendFeatures: false)!
        .moved('dca', ScreenGroup.bar, 0, backendFeatures: false)!;
    expect(barIds(waiting), ['bmag', 'home', 'orders', 'market', 'tools']);
    expect(
      waiting.withVisibility('dca', isVisible: true, backendFeatures: false),
      isNull,
    );
  });

  test('a hidden screen keeps its place while others move', () {
    var layout = const ScreenLayout().withVisibility(
      'orders',
      isVisible: false,
      backendFeatures: false,
    )!;
    expect(barIds(layout), ['home', 'market', 'tools']);
    layout = layout.moved(
      'market',
      ScreenGroup.bar,
      0,
      backendFeatures: false,
    )!;
    layout = layout.withVisibility(
      'orders',
      isVisible: true,
      backendFeatures: false,
    )!;
    expect(barIds(layout), ['market', 'home', 'orders', 'tools']);
  });

  test('moving counts only the screens of this build', () {
    // Strategy sits unseen between orders and market.
    final layout = const ScreenLayout().moved(
      'bmag',
      ScreenGroup.bar,
      2,
      backendFeatures: false,
    )!;
    expect(barIds(layout), ['home', 'orders', 'bmag', 'market', 'tools']);
    expect(layout.bar, contains('strategy'));
  });

  test('Settings cannot be hidden and Thêm goes only when empty', () {
    var layout = const ScreenLayout();
    expect(
      layout.withVisibility(
        'settings',
        isVisible: false,
        backendFeatures: false,
      ),
      layout,
    );
    for (final id in ['bmag', 'support', 'dca', 'connections']) {
      layout = layout.withVisibility(
        id,
        isVisible: false,
        backendFeatures: false,
      )!;
    }
    expect(barIds(layout).last, 'tools');
    layout = layout.moved(
      'settings',
      ScreenGroup.bar,
      0,
      backendFeatures: false,
    )!;
    expect(barIds(layout), ['settings', 'home', 'orders', 'market']);
  });

  group('controller', () {
    ScreenLayout hiding(ScreenLayout from, String id) =>
        from.withVisibility(id, isVisible: false, backendFeatures: false)!;

    test('a failed write brings the last stored arrangement back', () async {
      final storage = _Storage();
      addTearDown(storage.dispose);
      final controller = ScreenLayoutController(storage, const ScreenLayout());
      addTearDown(controller.dispose);
      final first = hiding(const ScreenLayout(), 'dca');
      final second = hiding(first, 'bmag');

      final firstResult = controller.apply(first);
      expect(controller.state, first);
      storage.results[0].complete();
      expect(await firstResult, isTrue);

      final secondResult = controller.apply(second);
      expect(controller.state, second);
      storage.results[1].completeError(StateError('disk'));
      expect(await secondResult, isFalse);
      expect(controller.state, first);
    });

    test('quick changes: the newest is stored and kept', () async {
      final storage = _Storage();
      addTearDown(storage.dispose);
      final controller = ScreenLayoutController(storage, const ScreenLayout());
      addTearDown(controller.dispose);
      final first = hiding(const ScreenLayout(), 'dca');
      final second = hiding(first, 'bmag');

      unawaited(controller.apply(first));
      final result = controller.apply(second);
      expect(storage.saved, hasLength(1));
      storage.results[0].completeError(StateError('disk'));
      await pumpEventQueue();
      expect(controller.state, second);
      storage.results[1].complete();
      expect(await result, isTrue);
      expect(storage.saved.last, second.encode());
      expect(controller.state, second);
    });
  });
}

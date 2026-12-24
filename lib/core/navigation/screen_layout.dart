import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../security/secure_storage_helper.dart';
import 'navigation_destination_data.dart';

enum ScreenGroup { bar, more }

/// The user's arrangement: which screens are in the bar, which are in `Thêm`,
/// in which order, and which are hidden. Hidden screens keep their place.
///
/// Both lists together always hold every id of [navigationScreens] once.
@immutable
class ScreenLayout {
  const ScreenLayout()
    : bar = _defaultBar,
      more = _defaultMore,
      hidden = const {};

  const ScreenLayout._(this.bar, this.more, this.hidden);

  /// Visible screens next to `Thêm`.
  static const maxBarScreens = 4;
  static const _version = 1;

  static const _defaultBar = [
    navigationHomeId,
    navigationOrdersId,
    navigationStrategyId,
    navigationMarketId,
  ];
  static const _defaultMore = [
    navigationBmagId,
    navigationSupportId,
    navigationDcaId,
    navigationConnectionsId,
    navigationSettingsId,
  ];

  final List<String> bar;
  final List<String> more;
  final Set<String> hidden;

  /// Settings holds the way back to this arrangement, so it is never hidden.
  static bool canHide(String id) => id != navigationSettingsId;

  static bool isAvailable(String id, {required bool backendFeatures}) =>
      backendFeatures || id != navigationStrategyId;

  factory ScreenLayout.decode(String? raw) {
    if (raw == null || raw.isEmpty) return const ScreenLayout();
    try {
      final data = jsonDecode(raw);
      if (data is! Map ||
          data['version'] != _version ||
          data['bar'] is! List ||
          data['more'] is! List) {
        return const ScreenLayout();
      }
      final seen = <String>{};
      List<String> known(Object? ids) => [
        for (final id in (ids as List).whereType<String>())
          if (navigationScreens.containsKey(id) && seen.add(id)) id,
      ];
      final bar = known(data['bar']);
      final more = known(data['more']);
      bar.addAll(_defaultBar.where(seen.add));
      more.addAll(_defaultMore.where(seen.add));
      final hidden = data['hidden'];
      return ScreenLayout._(bar, more, {
        if (hidden is List)
          for (final id in hidden.whereType<String>())
            if (navigationScreens.containsKey(id) && canHide(id)) id,
      });
    } on FormatException {
      return const ScreenLayout();
    }
  }

  String encode() => jsonEncode({
    'version': _version,
    'bar': bar,
    'more': more,
    'hidden': hidden.toList(),
  });

  List<String> group(ScreenGroup group) =>
      group == ScreenGroup.bar ? bar : more;

  /// Screens of a group that exist in this build, hidden ones included.
  List<String> members(ScreenGroup group, {required bool backendFeatures}) => [
    for (final id in this.group(group))
      if (isAvailable(id, backendFeatures: backendFeatures)) id,
  ];

  List<String> visible(ScreenGroup group, {required bool backendFeatures}) => [
    for (final id in members(group, backendFeatures: backendFeatures))
      if (!hidden.contains(id)) id,
  ];

  /// Puts what does not fit in the bar at the top of `Thêm`.
  ScreenLayout fitted({required bool backendFeatures}) {
    final surplus = visible(
      ScreenGroup.bar,
      backendFeatures: backendFeatures,
    ).skip(maxBarScreens).toList();
    if (surplus.isEmpty) return this;
    return ScreenLayout._(
      [
        for (final id in bar)
          if (!surplus.contains(id)) id,
      ],
      [...surplus, ...more],
      hidden,
    );
  }

  /// The bar as shown: the visible screens, then `Thêm` unless it is empty.
  List<NavigationItemData> barItems({required bool backendFeatures}) {
    final layout = fitted(backendFeatures: backendFeatures);
    return [
      for (final id in layout.visible(
        ScreenGroup.bar,
        backendFeatures: backendFeatures,
      ))
        navigationScreens[id]!,
      if (layout
          .visible(ScreenGroup.more, backendFeatures: backendFeatures)
          .isNotEmpty)
        navigationToolsItem,
    ];
  }

  List<NavigationItemData> moreItems({required bool backendFeatures}) => [
    for (final id in fitted(
      backendFeatures: backendFeatures,
    ).visible(ScreenGroup.more, backendFeatures: backendFeatures))
      navigationScreens[id]!,
  ];

  /// Null when the bar has no room for the screen.
  ScreenLayout? withVisibility(
    String id, {
    required bool isVisible,
    required bool backendFeatures,
  }) {
    if (!isVisible && !canHide(id)) return this;
    return ScreenLayout._(bar, more, {
      for (final other in hidden)
        if (other != id) other,
      if (!isVisible) id,
    })._ifBarFits(backendFeatures);
  }

  /// Moves [id] to [index] among the other [members] of [target]. Null when
  /// the bar has no room for the screen.
  ScreenLayout? moved(
    String id,
    ScreenGroup target,
    int index, {
    required bool backendFeatures,
  }) {
    List<String> without(List<String> ids) => [
      for (final other in ids)
        if (other != id) other,
    ];
    final next = ScreenLayout._(without(bar), without(more), hidden);
    final list = next.group(target);
    final others = next.members(target, backendFeatures: backendFeatures);
    // Screens missing from this build stay where they are in the list.
    list.insert(
      index < others.length ? list.indexOf(others[index]) : list.length,
      id,
    );
    return next._ifBarFits(backendFeatures);
  }

  ScreenLayout? _ifBarFits(bool backendFeatures) =>
      visible(ScreenGroup.bar, backendFeatures: backendFeatures).length >
          maxBarScreens
      ? null
      : this;

  @override
  bool operator ==(Object other) =>
      other is ScreenLayout &&
      listEquals(other.bar, bar) &&
      listEquals(other.more, more) &&
      setEquals(other.hidden, hidden);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(bar),
    Object.hashAll(more),
    Object.hashAllUnordered(hidden),
  );
}

/// Overridden at start-up with the stored arrangement.
final initialScreenLayoutProvider = Provider<ScreenLayout>(
  (ref) => const ScreenLayout(),
);

final screenLayoutProvider =
    StateNotifierProvider<ScreenLayoutController, ScreenLayout>(
      (ref) => ScreenLayoutController(
        ref.watch(secureStorageProvider),
        ref.watch(initialScreenLayoutProvider),
      ),
    );

/// Applies a change at once and stores it; quick changes are stored in order.
class ScreenLayoutController extends StateNotifier<ScreenLayout> {
  ScreenLayoutController(this._storage, super.initial) : _stored = initial;

  final SecureStorageHelper _storage;
  ScreenLayout _stored;
  ScreenLayout? _pending;
  Future<bool>? _running;

  /// False when storing failed and the last stored arrangement is back.
  Future<bool> apply(ScreenLayout next) {
    state = next;
    _pending = next;
    return _running ??= _store().whenComplete(() => _running = null);
  }

  Future<bool> _store() async {
    var succeeded = true;
    while (_pending != null) {
      final next = _pending!;
      _pending = null;
      try {
        await _storage.saveScreenLayoutJson(next.encode());
        _stored = next;
        succeeded = true;
      } catch (_) {
        succeeded = false;
        if (_pending == null && mounted) state = _stored;
      }
    }
    return succeeded;
  }
}

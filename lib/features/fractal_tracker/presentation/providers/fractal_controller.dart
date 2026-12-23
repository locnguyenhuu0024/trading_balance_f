import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/exchange/market_source.dart';
import '../../../../core/network/request_coordinator.dart';
import '../../../support_resistance/domain/models.dart'
    show SupportResistanceRepositoryException;
import '../../data/fractal_candles.dart';
import '../../data/fractal_model.dart';

const fractalTimeframes = ['D1', 'W1', 'M1', 'Y1'];

@immutable
class FractalFrameView {
  const FractalFrameView({
    required this.timeframe,
    required this.bounds,
    this.data,
    this.error,
  });

  final String timeframe;
  final FractalPeriodBounds bounds;

  /// Last loaded values; null until the first load succeeds.
  final FractalData? data;

  /// Failure of the latest load, also set when older [data] is still shown.
  final Object? error;
}

@immutable
class FractalPageState {
  const FractalPageState({
    required this.frames,
    required this.now,
    this.priceAt,
    this.unknownCoin = false,
  });

  final List<FractalFrameView> frames;
  final DateTime now;

  /// When the last live price arrived.
  final DateTime? priceAt;
  final bool unknownCoin;

  bool get isLive =>
      priceAt != null &&
      now.difference(priceAt!) <= const Duration(seconds: 10);
}

/// Reads one price per second and reloads each frame on its own schedule.
/// Values never leave the period and coin they were loaded for.
class FractalController extends StateNotifier<FractalPageState> {
  FractalController({
    required this.source,
    required this.coin,
    required this.timeZoneId,
    required this.clock,
    required DateTime month,
    required int year,
  }) : _month = month,
       _year = year,
       super(FractalPageState(frames: const [], now: clock())) {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _tick();
  }

  static const _maxCachedPeriods = 24;

  final MarketSource source;
  final String coin;
  final String timeZoneId;
  final DateTime Function() clock;

  late final Timer _timer;
  final _cache = <(String, int), _Frame>{};
  DateTime _month;
  int _year;
  bool _active = true;
  bool _unknownCoin = false;

  DateTime? _priceAt;
  Future<void>? _priceLoad;
  int _priceFailures = 0;
  int _priceNextMs = 0;

  int get _nowMs => clock().millisecondsSinceEpoch;

  void selectMonth(DateTime month) {
    _month = month;
    _tick();
  }

  void selectYear(int year) {
    _year = year;
    _tick();
  }

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) {
      _priceNextMs = 0;
      _tick();
    }
  }

  /// Reloads the price and every shown frame. Failures end up in the state.
  Future<void> refresh() async {
    final loads = [
      _priceLoad ?? _loadPrice(),
      for (final frame in _selected()) frame.load ?? _loadFrame(frame, true),
    ];
    await Future.wait(loads);
  }

  void retry(String timeframe) {
    final frame = _selected().firstWhere((f) => f.timeframe == timeframe);
    if (frame.load == null) unawaited(_loadFrame(frame, false));
    _emit();
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  List<_Frame> _selected() {
    final now = clock();
    final frames = [
      for (final timeframe in fractalTimeframes)
        () {
          final bounds = fractalPeriodBounds(
            timeframe: timeframe,
            timeZoneId: timeZoneId,
            instant: now.toUtc(),
            targetDate: switch (timeframe) {
              'M1' => _month,
              'Y1' => DateTime(_year),
              _ => null,
            },
          );
          return _cache.putIfAbsent((
            timeframe,
            bounds.startMs,
          ), () => _Frame(timeframe, bounds.startMs, bounds.endMs));
        }(),
    ];
    if (_cache.length > _maxCachedPeriods) {
      _cache.remove(
        _cache.entries.firstWhere((entry) => !frames.contains(entry.value)).key,
      );
    }
    return frames;
  }

  void _tick() {
    if (!mounted || !_active) return;
    final nowMs = _nowMs;
    if (_priceLoad == null && nowMs >= _priceNextMs) unawaited(_loadPrice());
    for (final frame in _selected()) {
      if (frame.isDue(nowMs)) unawaited(_loadFrame(frame, false));
    }
    _emit();
  }

  Future<void> _loadPrice() => _priceLoad =
      () async {
        try {
          final price = await source.spotPrice(coin);
          final now = clock();
          _priceAt = now;
          _priceFailures = 0;
          _priceNextMs = 0;
          final nowMs = now.millisecondsSinceEpoch;
          for (final frame in _cache.values) {
            final candles = frame.candles;
            if (candles == null || !frame.contains(nowMs)) continue;
            frame.candles = applyLivePrice(
              candles,
              timeframe: frame.timeframe,
              price: price,
              nowMs: nowMs,
            );
          }
        } catch (error) {
          _priceNextMs = _retryMs(error, ++_priceFailures);
        }
      }().whenComplete(() {
        _priceLoad = null;
        _emit();
      });

  Future<void> _loadFrame(_Frame frame, bool full) => frame.load =
      () async {
        try {
          final nowMs = _nowMs;
          final newest = full ? null : frame.newestLoadedTs;
          final loaded = await loadFractalCandles(
            source,
            coin: coin,
            timeframe: frame.timeframe,
            startMs: newest ?? frame.startMs,
            endMs: frame.endMs,
            nowMs: nowMs,
          );
          frame
            ..candles = [
              if (newest != null)
                ...frame.candles!.where((candle) => candle.ts < newest),
              ...loaded,
            ]
            ..newestLoadedTs = loaded.lastOrNull?.ts ?? newest
            ..loadedAtMs = nowMs
            ..error = null
            ..failures = 0
            ..nextTryMs = 0;
          _unknownCoin = false;
        } catch (error) {
          frame
            ..error = error
            ..nextTryMs = _retryMs(error, ++frame.failures);
          if (error is UnknownInstrumentException) _unknownCoin = true;
        }
      }().whenComplete(() {
        frame.load = null;
        _emit();
      });

  /// 1, 2, 4 … 30 s, or later when the exchange asked for it.
  int _retryMs(Object error, int failures) {
    final seconds = error is UnknownInstrumentException
        ? 30
        : math.min(30, 1 << math.min(failures - 1, 5));
    final retryAt = switch (error) {
      RequestBackoffException(:final retryAt) => retryAt,
      SupportResistanceRepositoryException(:final retryAt) => retryAt,
      _ => null,
    };
    return math.max(
      _nowMs + seconds * 1000,
      retryAt?.millisecondsSinceEpoch ?? 0,
    );
  }

  void _emit() {
    if (!mounted) return;
    final now = clock();
    final nowMs = now.millisecondsSinceEpoch;
    state = FractalPageState(
      now: now,
      priceAt: _priceAt,
      unknownCoin: _unknownCoin,
      frames: [
        for (final frame in _selected())
          () {
            final bounds = FractalPeriodBounds(
              startMs: frame.startMs,
              endMs: frame.endMs,
              isCurrentPeriod: frame.contains(nowMs),
            );
            return FractalFrameView(
              timeframe: frame.timeframe,
              bounds: bounds,
              error: frame.error,
              data: frame.dataFor(bounds, timeZoneId),
            );
          }(),
      ],
    );
  }
}

class _Frame {
  _Frame(this.timeframe, this.startMs, this.endMs);

  final String timeframe;
  final int startMs;
  final int endMs;

  List<FractalCandle>? candles;
  int? newestLoadedTs;
  int? loadedAtMs;
  Object? error;
  int failures = 0;
  int nextTryMs = 0;
  Future<void>? load;

  List<FractalCandle>? _builtFrom;
  FractalData? _built;

  bool contains(int nowMs) => nowMs >= startMs && nowMs < endMs;

  /// The last candle needs a moment to be final after the period ends.
  int get _settledMs => endMs + 5000;

  int get _intervalMs => candles!.isEmpty
      ? 10000
      : timeframe == 'D1' || timeframe == 'W1'
      ? 60000
      : 300000;

  bool isDue(int nowMs) {
    if (load != null || nowMs < nextTryMs) return false;
    final loadedAt = loadedAtMs;
    if (candles == null || loadedAt == null) return true;
    if (loadedAt >= _settledMs) return false;
    return nowMs >= _settledMs || nowMs - loadedAt >= _intervalMs;
  }

  FractalData? dataFor(FractalPeriodBounds bounds, String timeZoneId) {
    final source = candles;
    if (source == null) return null;
    if (!identical(source, _builtFrom)) {
      _builtFrom = source;
      _built = buildFractalData(
        timeframe: timeframe,
        bounds: bounds,
        timeZoneId: timeZoneId,
        candles: source,
      );
    }
    return _built;
  }
}

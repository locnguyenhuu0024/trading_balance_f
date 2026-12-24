import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/exchange/exchange_models.dart';
import '../../../../core/exchange/exchange_registry.dart';
import '../../../../core/exchange/exchange_scope.dart';
import '../../../../core/exchange/scoped_read.dart';
import '../../../../core/security/secure_storage_helper.dart';
import '../../../../exchanges/binance/binance_adapter.dart';
import '../../data/dca_holdings.dart';
import '../../data/dca_position_source.dart';
import '../../domain/dca_models.dart';
import '../../domain/dca_scenarios.dart';

final dcaClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Why there is nothing to simulate.
enum DcaPositionProblem {
  notBinance,
  marginUnavailable,
  noPosition,
  short,
  credential,
  failed,
}

/// The isolated SOL/USDT long in [account], or the reason why
/// there is none.
(DcaPosition?, DcaPositionProblem?) dcaPositionFromAccount(
  AccountSnapshot account,
  DateTime now,
) {
  final row = _solRow(account);
  if (row == null) {
    final wallet = account.walletResults
        .where((result) => result.wallet == 'Isolated Margin')
        .firstOrNull;
    return (
      null,
      wallet == null
          ? DcaPositionProblem.marginUnavailable
          : wallet.available
          ? DcaPositionProblem.noPosition
          : DcaPositionProblem.failed,
    );
  }
  final holding = dcaBinanceMarginHoldings(
    AccountSnapshot(marginRows: [row]),
    const {},
    now,
  ).firstOrNull?.$1;
  if (holding == null) return (null, DcaPositionProblem.noPosition);
  if (holding.isShort) return (null, DcaPositionProblem.short);
  final position = holding.position;
  return (position, position == null ? DcaPositionProblem.failed : null);
}

MarginAccountRow? _solRow(AccountSnapshot account) => account.marginRows
    .where((row) => row.key?.nativeId == 'SOLUSDT')
    .firstOrNull;

class DcaPositionState {
  const DcaPositionState({
    this.loading = false,
    this.loadingEntry = false,
    this.live,
    this.current,
    this.problem,
    this.readAt,
    this.entry,
  });

  final bool loading;

  /// The trades behind the average entry are still being read.
  final bool loadingEntry;

  /// As read from the account.
  final DcaPosition? live;

  /// [live] with the changes typed by the user.
  final DcaPosition? current;
  final DcaPositionProblem? problem;
  final DateTime? readAt;
  final DcaEntry? entry;

  bool get isEdited => !identical(live, current);
}

/// Reads the position when asked, never by itself again. A new connection
/// makes a new controller, so late results of the old one are dropped.
class DcaPositionController extends StateNotifier<DcaPositionState> {
  DcaPositionController(this._ref, this._scope)
    : super(const DcaPositionState());

  final Ref _ref;
  final ExchangeScope _scope;
  int _run = 0;

  Future<void> load() async {
    if (state.loading) return;
    if (_scope.exchange != ExchangeId.binance) {
      state = const DcaPositionState(problem: DcaPositionProblem.notBinance);
      return;
    }
    final run = ++_run;
    bool superseded() => !mounted || run != _run;
    state = const DcaPositionState(loading: true);

    final AccountSnapshot account;
    try {
      account = await _readAccount();
    } catch (error) {
      if (superseded()) return;
      state = DcaPositionState(problem: _problem(error));
      return;
    }
    if (superseded()) return;
    final now = _ref.read(dcaClockProvider)();
    final (position, problem) = dcaPositionFromAccount(account, now);
    state = DcaPositionState(
      live: position,
      current: position,
      problem: problem,
      readAt: now,
      loadingEntry: position != null,
    );
    if (position == null) return;

    var entry = const DcaEntry(null);
    try {
      entry = await _readEntry(account);
    } catch (_) {
      // The entry can still be typed.
    }
    if (superseded()) return;
    final live = position.copyWith(entry: entry.average);
    state = DcaPositionState(
      live: live,
      current: state.isEdited
          ? state.current!.copyWith(
              entry: state.current!.entry ?? entry.average,
            )
          : live,
      readAt: now,
      entry: entry,
    );
  }

  /// Applies typed values until the next [load].
  void edit(DcaPosition position) {
    if (state.current == null) return;
    state = DcaPositionState(
      loadingEntry: state.loadingEntry,
      live: state.live,
      current: position,
      readAt: state.readAt,
      entry: state.entry,
    );
  }

  Future<AccountSnapshot> _readAccount() async {
    final provider = scopedAccountProvider(_scope);
    // Another screen may hold an older value.
    if (_ref.exists(provider)) _ref.invalidate(provider);
    final subscription = _ref.listen(provider, (_, _) {});
    try {
      return await _ref.read(provider.future);
    } finally {
      subscription.close();
    }
  }

  Future<DcaEntry> _readEntry(AccountSnapshot account) async {
    final costs = await _ref.read(binanceCostControllerProvider.future);
    await costs.run(account);
    if (costs.current.loading) {
      // A run started by another screen.
      await costs.stream
          .firstWhere((view) => !view.loading)
          .timeout(const Duration(seconds: 30));
    }
    return dcaEntryOf(costs.current, _solRow(account)!, account);
  }

  DcaPositionProblem _problem(Object error) {
    final adapter = _ref
        .read(exchangeRegistryProvider)
        .firstWhere(
          (entry) => entry.profile.connectionId == _scope.connectionId,
        )
        .adapter;
    return adapter.classify(error).kind == ExchangeFailureKind.credential
        ? DcaPositionProblem.credential
        : DcaPositionProblem.failed;
  }
}

final dcaPositionProvider =
    StateNotifierProvider.autoDispose<DcaPositionController, DcaPositionState>((
      ref,
    ) {
      final controller = DcaPositionController(
        ref,
        ref.watch(exchangeScopeProvider),
      );
      unawaited(
        Future.microtask(() {
          if (controller.mounted) return controller.load();
        }),
      );
      return controller;
    });

/// Monthly terms and typed prices; null until they are read from the device.
class DcaTermsController extends StateNotifier<DcaTerms?> {
  DcaTermsController(this._storage) : super(null) {
    unawaited(_restore());
  }

  final SecureStorageHelper _storage;
  Future<void> _writes = Future<void>.value();

  Future<void> _restore() async {
    String? json;
    try {
      json = await _storage.getDcaSimulationJson();
    } catch (_) {
      debugPrint('DCA terms could not be read; using the defaults.');
    }
    if (mounted) state = DcaTerms.decode(json);
  }

  void update(DcaTerms terms) {
    state = terms;
    _writes = _writes
        .then((_) => _storage.saveDcaSimulationJson(terms.encode()))
        .catchError((Object _) {
          // The values still hold while the screen is open.
          debugPrint('DCA terms could not be saved.');
        });
  }

  void setPrice(DcaScenario scenario, int month, double price) {
    final terms = state;
    if (terms != null) update(terms.withPrice('SOL', scenario, month, price));
  }

  void reset() => update(const DcaTerms());
}

final dcaTermsProvider =
    StateNotifierProvider.autoDispose<DcaTermsController, DcaTerms?>(
      (ref) => DcaTermsController(ref.watch(secureStorageProvider)),
    );

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/exchange/exchange_models.dart';
import '../../../../core/exchange/exchange_registry.dart';
import '../../../../core/exchange/exchange_scope.dart';
import '../../../../core/network/okx_data_client.dart';
import '../../../../core/network/okx_read_scope.dart';
import '../../../../exchanges/binance/binance_adapter.dart';
import '../../data/dca_holdings.dart';
import '../../data/dca_position_source.dart';
import 'dca_simulator_provider.dart' show dcaClockProvider;

/// A part of an exchange that could not be read.
enum DcaArea { all, margin, isolatedMargin, crossMargin, futures }

class DcaUnread {
  const DcaUnread(this.exchange, this.area, this.kind);
  final ExchangeId exchange;
  final DcaArea area;
  final ExchangeFailureKind kind;
}

/// What one exchange answered.
class _Reading {
  _Reading({
    this.holdings = const [],
    this.unread = const [],
    this.account,
    this.rows = const {},
  });
  final List<DcaHolding> holdings;
  final List<DcaUnread> unread;

  /// Binance margin: what the average entries are computed from, by holding.
  final AccountSnapshot? account;
  final Map<String, MarginAccountRow> rows;
}

class DcaHoldingsState {
  const DcaHoldingsState({
    this.loading = false,
    this.loadingEntries = false,
    this.hasConnection = true,
    this.holdings = const [],
    this.unread = const [],
    this.entries = const {},
    this.readAt,
    this.selectedId,
    this.edited,
  });

  final bool loading;

  /// The trades behind the entries of Binance margin are still being read.
  final bool loadingEntries;
  final bool hasConnection;

  /// By exchange, then from the largest value; unusable ones last.
  final List<DcaHolding> holdings;
  final List<DcaUnread> unread;

  /// How well the entry of a Binance margin holding is known, by its id.
  final Map<String, DcaEntry> entries;
  final DateTime? readAt;
  final String? selectedId;

  /// The chosen position with the changes typed by the user.
  final DcaPosition? edited;

  DcaHolding? get selected =>
      holdings.where((holding) => holding.id == selectedId).firstOrNull;
  DcaPosition? get live => selected?.position;
  DcaPosition? get current => edited ?? live;
  bool get isEdited => edited != null;

  /// Only the entry of the chosen position matters to the simulation.
  bool get loadingEntry =>
      loadingEntries &&
      selected?.exchange == ExchangeId.binance &&
      live?.entry == null;

  DcaHoldingsState _with({
    bool? loadingEntries,
    List<DcaHolding>? holdings,
    Map<String, DcaEntry>? entries,
    String? selectedId,
    required DcaPosition? edited,
  }) => DcaHoldingsState(
    loadingEntries: loadingEntries ?? this.loadingEntries,
    holdings: holdings ?? this.holdings,
    unread: unread,
    entries: entries ?? this.entries,
    readAt: readAt,
    selectedId: selectedId ?? this.selectedId,
    edited: edited,
  );
}

/// Raw position rows of OKX with the contracts they count.
final _okxRowsProvider =
    FutureProvider.autoDispose<(List<Map> rows, Map<String, Map> contracts)>((
      ref,
    ) {
      final client = ref.watch(okxDataClientProvider);
      return runOkxPrivateRead(
        ref: ref,
        requestKey: 'dca-positions',
        load: (cancelToken) async {
          Future<List<Map>> read(String path, [String? type]) async {
            final response = await client.get(
              path,
              queryParameters: {'instType': ?type},
              cancelToken: cancelToken,
            );
            final body = response.data;
            if (body is! Map ||
                body['code']?.toString() != '0' ||
                body['data'] is! List) {
              throw const OkxDataException(
                code: 'okx_invalid_response',
                message: 'OKX returned an invalid response.',
              );
            }
            return (body['data'] as List).cast<Map>().toList();
          }

          final rows = await read('/api/v5/account/positions');
          final types = {
            for (final row in rows)
              if (const {'SWAP', 'FUTURES'}.contains(row['instType']))
                '${row['instType']}',
          };
          return (
            rows,
            {
              for (final type in types)
                for (final contract in await read(
                  '/api/v5/public/instruments',
                  type,
                ))
                  '${contract['instId']}': contract,
            },
          );
        },
      );
    });

/// Reads the open positions of every connection when asked, never by itself
/// again. New credentials make a new controller, so late results are dropped.
class DcaHoldingsController extends StateNotifier<DcaHoldingsState> {
  DcaHoldingsController(this._ref) : super(const DcaHoldingsState());

  final Ref _ref;

  Future<void> load() async {
    if (state.loading) return;
    final wanted = state.selectedId;
    state = DcaHoldingsState(loading: true, selectedId: wanted);

    List<ExchangeRegistration> connections;
    try {
      connections = await _ref.read(configuredConnectionsProvider.future);
    } catch (_) {
      if (!mounted) return;
      state = DcaHoldingsState(
        unread: [
          for (final exchange in ExchangeId.values)
            DcaUnread(exchange, DcaArea.all, ExchangeFailureKind.other),
        ],
      );
      return;
    }
    if (!mounted) return;
    if (connections.isEmpty) {
      state = const DcaHoldingsState(hasConnection: false);
      return;
    }
    final readings = await Future.wait([
      for (final connection in connections) _read(connection),
    ]);
    if (!mounted) return;

    double value(DcaHolding holding) => holding.position?.value ?? -1;
    final holdings = [
      for (final reading in readings)
        ...reading.holdings.toList()
          ..sort((a, b) => value(b).compareTo(value(a))),
    ];
    final usable = holdings.where((holding) => holding.position != null);
    final selected =
        usable.where((holding) => holding.id == wanted).firstOrNull ??
        (usable.isEmpty
            ? null
            : usable.reduce((a, b) => value(b) > value(a) ? b : a));
    final margin = readings
        .where((reading) => reading.rows.isNotEmpty)
        .firstOrNull;
    state = DcaHoldingsState(
      holdings: holdings,
      unread: [for (final reading in readings) ...reading.unread],
      readAt: _ref.read(dcaClockProvider)(),
      selectedId: selected?.id,
      loadingEntries: margin != null,
    );
    if (margin == null) return;

    var entries = <String, DcaEntry>{};
    try {
      entries = await _readEntries(margin);
    } catch (_) {
      // The entry can still be typed.
    }
    if (!mounted) return;
    final edited = state.edited;
    state = state._with(
      loadingEntries: false,
      entries: entries,
      holdings: [
        for (final holding in state.holdings)
          switch (entries[holding.id]?.average) {
            final average? => holding.withEntry(average),
            null => holding,
          },
      ],
      edited: edited?.copyWith(
        entry: edited.entry ?? entries[state.selectedId]?.average,
      ),
    );
  }

  void select(DcaHolding holding) {
    if (state.loading || holding.position == null) return;
    if (holding.id == state.selectedId) return;
    state = state._with(selectedId: holding.id, edited: null);
  }

  /// Applies typed values until the next [load] or [select].
  void edit(DcaPosition position) {
    if (state.current != null) state = state._with(edited: position);
  }

  Future<_Reading> _read(ExchangeRegistration connection) =>
      switch (connection.profile.exchange) {
        ExchangeId.okx => _readOkx(connection),
        ExchangeId.binance => _readBinance(connection),
      };

  Future<_Reading> _readOkx(ExchangeRegistration connection) async {
    // A value from before this read may be left.
    if (_ref.exists(_okxRowsProvider)) _ref.invalidate(_okxRowsProvider);
    final subscription = _ref.listen(_okxRowsProvider, (_, _) {});
    try {
      final (rows, contracts) = await _ref.read(_okxRowsProvider.future);
      return _Reading(
        holdings: dcaOkxHoldings(
          rows,
          contracts,
          _ref.read(dcaClockProvider)(),
        ),
      );
    } catch (error) {
      return _failed(connection, DcaArea.all, error);
    } finally {
      subscription.close();
    }
  }

  _Reading _failed(
    ExchangeRegistration connection,
    DcaArea area,
    Object error,
  ) => _Reading(
    unread: [
      DcaUnread(
        connection.profile.exchange,
        area,
        connection.adapter.classify(error).kind,
      ),
    ],
  );

  Future<_Reading> _readBinance(ExchangeRegistration connection) async {
    final parts = await Future.wait([
      _readBinanceMargin(connection),
      _readBinanceFutures(connection),
    ]);
    final unread = [for (final part in parts) ...part.unread];
    final isAll =
        unread.length == 2 &&
        unread.first.area == DcaArea.margin &&
        unread.first.kind != ExchangeFailureKind.unavailableOnPlatform;
    return _Reading(
      holdings: [for (final part in parts) ...part.holdings],
      unread: isAll
          ? [DcaUnread(ExchangeId.binance, DcaArea.all, unread.last.kind)]
          : unread,
      account: parts.first.account,
      rows: parts.first.rows,
    );
  }

  Future<_Reading> _readBinanceMargin(ExchangeRegistration connection) async {
    try {
      final reader = await _ref.read(binanceReaderProvider.future);
      final account = await reader.readAccount();
      final needsPrices = account.marginRows.any((row) => row.key == null);
      final found = dcaBinanceMarginHoldings(
        account,
        needsPrices ? await reader.market.valuationPrices() : const {},
        _ref.read(dcaClockProvider)(),
      );
      DcaUnread? missing(String wallet, DcaArea area) {
        final result = account.walletResults
            .where((result) => result.wallet == wallet)
            .firstOrNull;
        if (result != null && result.available) return null;
        return DcaUnread(
          ExchangeId.binance,
          area,
          result == null
              ? ExchangeFailureKind.unavailableOnPlatform
              : ExchangeFailureKind.other,
        );
      }

      final unread = [
        ?missing('Isolated Margin', DcaArea.isolatedMargin),
        ?missing('Cross Margin', DcaArea.crossMargin),
      ];
      return _Reading(
        holdings: [for (final (holding, _) in found) holding],
        unread: unread.length == 2 && unread.first.kind == unread.last.kind
            ? [DcaUnread(ExchangeId.binance, DcaArea.margin, unread.first.kind)]
            : unread,
        account: account,
        rows: {
          for (final (holding, row) in found)
            if (holding.position != null) holding.id: row,
        },
      );
    } catch (error) {
      return _failed(connection, DcaArea.margin, error);
    }
  }

  Future<_Reading> _readBinanceFutures(ExchangeRegistration connection) async {
    try {
      final reader = await _ref.read(binanceReaderProvider.future);
      return _Reading(
        holdings: dcaBinanceFuturesHoldings(
          await reader.readPositions(),
          _ref.read(dcaClockProvider)(),
        ),
      );
    } catch (error) {
      return _failed(connection, DcaArea.futures, error);
    }
  }

  Future<Map<String, DcaEntry>> _readEntries(_Reading reading) async {
    final account = reading.account!;
    final costs = await _ref.read(binanceCostControllerProvider.future);
    await costs.run(account);
    if (costs.current.loading) {
      // A run started by another screen.
      await costs.stream
          .firstWhere((view) => !view.loading)
          .timeout(const Duration(seconds: 30));
    }
    return {
      for (final MapEntry(key: id, value: row) in reading.rows.entries)
        id: dcaEntryOf(costs.current, row, account),
    };
  }
}

final dcaHoldingsProvider =
    StateNotifierProvider.autoDispose<DcaHoldingsController, DcaHoldingsState>((
      ref,
    ) {
      ref.watch(okxCredentialSnapshotProvider);
      ref.watch(
        binanceCredentialReadScopeProvider.select((scope) => scope.state.value),
      );
      final controller = DcaHoldingsController(ref);
      unawaited(
        Future.microtask(() {
          if (controller.mounted) return controller.load();
        }),
      );
      return controller;
    });

// File Name: fractal_screen.dart
// File Path: lib/features/fractal_tracker/presentation/fractal_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/exchange/exchange_registry.dart';
import '../../../core/exchange/exchange_scope.dart';
import '../../../core/navigation/navigation_content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/timezone/app_time_zone.dart';
import '../../../core/widgets/app_motion.dart';
import '../../../core/widgets/manual_refresh_button.dart';
import '../../../core/widgets/scope_bar.dart';
import 'providers/fractal_controller.dart';
import 'providers/fractal_provider.dart';
import 'widgets/coin_selector_dialog.dart';
import 'widgets/fractal_card.dart';
import 'widgets/fractal_legend.dart';

class FractalScreen extends ConsumerStatefulWidget {
  const FractalScreen({super.key});

  @override
  ConsumerState<FractalScreen> createState() => _FractalScreenState();
}

class _FractalScreenState extends ConsumerState<FractalScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _manualRefreshInFlight = false;

  FractalController get _controller => ref.read(
    fractalControllerProvider(ref.read(fractalQueryProvider)).notifier,
  );

  @override
  void initState() {
    super.initState();
    // `inactive` stays live: an unfocused desktop window is still visible.
    _lifecycle = AppLifecycleListener(
      onHide: () => _controller.setActive(false),
      onShow: () => _controller.setActive(true),
    );
  }

  Future<void> _refreshFractal() async {
    if (_manualRefreshInFlight) return;
    setState(() => _manualRefreshInFlight = true);
    try {
      await _controller.refresh();
    } finally {
      if (mounted) setState(() => _manualRefreshInFlight = false);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(exchangeScopeProvider);
    final state = ref.watch(
      fractalControllerProvider(ref.watch(fractalQueryProvider)),
    );
    final label = ref
        .watch(exchangeRegistryProvider)
        .firstWhere((entry) => entry.profile.connectionId == scope.connectionId)
        .profile
        .label;
    final selectedCoin = ref.watch(selectedCoinProvider);
    final timeZoneId = ref.watch(appTimeZoneProvider);
    final palette = AppPalette.of(context);

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: NavigationContentFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Row(
                  children: [
                    if (Navigator.of(context).canPop()) const BackButton(),
                    const Expanded(
                      child: Text(
                        'BMAG',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(child: ScopeBar(compact: true)),
                    IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: 'Đổi Coin',
                      onPressed: () => _selectCoin(selectedCoin),
                    ),
                    ManualRefreshButton(
                      buttonKey: const Key('fractal-manual-refresh'),
                      onRefresh: _refreshFractal,
                      isBusy: _manualRefreshInFlight,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: TextButton(
                  onPressed: () => _selectCoin(selectedCoin),
                  child: Text(selectedCoin),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: AppTokens.space2,
                ),
                child: Text(
                  'Nguồn giá: $label',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              Expanded(
                child: state.unknownCoin
                    ? Center(
                        child: Text(
                          'Không có cặp $selectedCoin-USDT trên $label',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: palette.ink),
                        ),
                      )
                    : RefreshIndicator(
                        color: palette.ink,
                        backgroundColor: palette.raised,
                        onRefresh: _refreshFractal,
                        child: AppEntranceScope(
                          child: ListView(
                            padding: const EdgeInsets.all(AppTokens.space4),
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              for (final (index, child) in [
                                _heading(state, timeZoneId, palette),
                                for (final frame in state.frames)
                                  FractalCard(
                                    key: ValueKey(frame.timeframe),
                                    frame: frame,
                                    now: state.now,
                                    onRetry: () =>
                                        _controller.retry(frame.timeframe),
                                  ),
                                const Padding(
                                  padding: EdgeInsets.only(
                                    top: AppTokens.space4,
                                  ),
                                  child: FractalLegend(),
                                ),
                              ].indexed)
                                AppEntrance(index: index, child: child),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(
    FractalPageState state,
    String timeZoneId,
    AppPalette palette,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: AppTokens.space4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            'MA TRẬN ĐỒNG PHA (CONFLUENCE)',
            style: TextStyle(
              color: palette.muted,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: AppTokens.space2),
        Expanded(
          child: _LiveBadge(state: state, timeZoneId: timeZoneId),
        ),
      ],
    ),
  );

  Future<void> _selectCoin(String currentCoin) async {
    final coin = await showDialog<String>(
      context: context,
      builder: (_) => CoinSelectorDialog(currentCoin: currentCoin),
    );
    if (coin == null || !mounted) return;
    ref.read(selectedCoinProvider.notifier).state = coin;
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.state, required this.timeZoneId});

  final FractalPageState state;
  final String timeZoneId;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final priceAt = state.priceAt;
    final text = state.isLive
        ? 'LIVE'
        : priceAt == null
        ? 'Đang kết nối'
        : 'Mất kết nối · ${AppTimeZone.formatEpochMilliseconds(timeZoneId, priceAt.millisecondsSinceEpoch, pattern: 'HH:mm:ss')}';
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: state.isLive ? palette.positive : palette.warning,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: palette.muted,
            ),
          ),
        ),
      ],
    );
  }
}

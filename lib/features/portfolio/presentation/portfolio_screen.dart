import '../../../core/widgets/app_motion.dart';
import '../../../core/widgets/scope_bar.dart';
import '../../../core/widgets/account_state_view.dart';
import '../../../exchanges/binance/binance_adapter.dart';
import '../../../exchanges/binance/binance_estimated_pnl.dart';
import '../../../exchanges/binance/binance_trade_history.dart';
// File Name: portfolio_screen.dart
// File Path: lib/features/portfolio/presentation/portfolio_screen.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/currency/currency_display_mode.dart';
import '../../../core/navigation/navigation_content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/platform_brightness_provider.dart';
import '../../../core/theme/pnl_color.dart';
import '../../../core/widgets/crypto_icon.dart';
import '../../../core/widgets/manual_refresh_button.dart';
import '../../../core/exchange/exchange_models.dart';
import '../../../core/exchange/exchange_registry.dart';
import '../../../core/exchange/exchange_scope.dart';
import '../../../core/exchange/scoped_read.dart';
import '../../avatar/domain/avatar_body.dart';
import '../../avatar/domain/avatar_colors.dart';
import '../../avatar/domain/avatar_display.dart';
import '../../avatar/domain/avatar_model.dart';
import '../../avatar/domain/avatar_mood.dart';
import '../../avatar/domain/avatar_motion.dart';
import '../../avatar/domain/avatar_outfit.dart';
import '../../avatar/presentation/floating_avatar.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../market/presentation/providers/market_provider.dart';
import '../../../core/network/okx_websocket_service.dart';
import 'widgets/portfolio_currency_amount.dart';

final hideBalanceProvider = StateProvider<bool>((ref) => false);

final isDarkModeProvider = Provider<bool>((ref) {
  final mode = ref.watch(themeModeProvider);
  if (mode == ThemeMode.dark) return true;
  if (mode == ThemeMode.light) return false;
  return ref.watch(
    platformBrightnessProvider.select((observer) => observer.isDark),
  );
});

class PortfolioScreen extends ConsumerStatefulWidget {
  const PortfolioScreen({super.key});

  @override
  ConsumerState<PortfolioScreen> createState() => _PortfolioScreenState();
}

class _PortfolioScreenState extends ConsumerState<PortfolioScreen> {
  bool _portfolioRefreshInFlight = false;
  bool _pageRefreshInFlight = false;
  bool _tickerSubscriptionScheduled = false;
  List<String> _subscribedCoins = const <String>[];
  List<String>? _pendingCoins;
  OkxWebsocketService? _tickerService;
  Timer? _refreshTimer;
  ExchangeScope? _costScope;
  bool _costFinished = false;

  void _startCost(ExchangeScope scope, AccountSnapshot account) {
    _costScope = scope;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ref.read(exchangeScopeProvider) != scope) return;
      try {
        final controller = await ref.read(binanceCostControllerProvider.future);
        await controller.run(account);
      } catch (_) {
        // History is independent of the account read.
      } finally {
        if (mounted && ref.read(exchangeScopeProvider) == scope) {
          setState(() => _costFinished = true);
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_refreshPortfolio(automatic: true));
    });
  }

  Future<void> _refreshPortfolio({bool automatic = false}) async {
    final scope = ref.read(exchangeScopeProvider);
    final provider = scopedAccountProvider(scope);
    final currentRead = ref.read(provider);
    if (!mounted ||
        _portfolioRefreshInFlight ||
        currentRead.isLoading ||
        (automatic &&
            isTerminalAccountFailure(
              ref
                  .read(exchangeRegistryProvider)
                  .firstWhere(
                    (entry) => entry.profile.connectionId == scope.connectionId,
                  ),
              currentRead.asError?.error,
            ))) {
      return;
    }
    _portfolioRefreshInFlight = true;
    ref
        .read(exchangeRegistryProvider)
        .firstWhere(
          (entry) =>
              entry.profile.connectionId == scope.connectionId &&
              entry.profile.exchange == scope.exchange,
        )
        .adapter
        .invalidateAccount(ref.invalidate);
    ref.invalidate(provider);
    try {
      await ref.read(provider.future);
    } catch (_) {
      // The watched provider renders refresh errors in the screen.
    } finally {
      if (mounted) _portfolioRefreshInFlight = false;
    }
  }

  Future<void> _refreshPortfolioAndRate() async {
    if (!mounted ||
        _portfolioRefreshInFlight ||
        _pageRefreshInFlight ||
        ref
            .read(scopedAccountProvider(ref.read(exchangeScopeProvider)))
            .isLoading) {
      return;
    }
    setState(() => _pageRefreshInFlight = true);
    try {
      final rate = ref.read(vndExchangeRateProvider);
      if (rate.isLoading) {
        await ref.read(vndExchangeRateProvider.future);
      } else {
        ref.invalidate(vndExchangeRateProvider);
        await ref.read(vndExchangeRateProvider.future);
      }
    } catch (_) {
      // The exchange-rate provider keeps its local fallback available.
    }
    if (!mounted) return;
    try {
      await _refreshPortfolio();
      final scope = ref.read(exchangeScopeProvider);
      final account = ref.read(scopedAccountProvider(scope)).valueOrNull;
      if (scope.exchange == ExchangeId.binance && account != null) {
        _startCost(scope, account);
      }
    } finally {
      if (mounted) setState(() => _pageRefreshInFlight = false);
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tickerService?.clearLegacySubscription();
    super.dispose();
  }

  void _syncTickerSubscription(List<String> coins) {
    final nextCoins = List<String>.unmodifiable(coins);
    if (_pendingCoins != null && _sameCoins(_pendingCoins!, nextCoins)) return;
    if (_pendingCoins == null && _sameCoins(_subscribedCoins, nextCoins)) {
      return;
    }
    _pendingCoins = nextCoins;
    if (_tickerSubscriptionScheduled) return;
    _tickerSubscriptionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tickerSubscriptionScheduled = false;
      if (!mounted) return;
      final requestedCoins = _pendingCoins ?? const <String>[];
      _pendingCoins = null;
      if (_sameCoins(_subscribedCoins, requestedCoins)) return;
      _subscribedCoins = requestedCoins;
      if (requestedCoins.isEmpty && _tickerService == null) return;
      final OkxWebsocketService service =
          _tickerService ?? ref.read<OkxWebsocketService>(okxWebsocketProvider);
      _tickerService = service;
      if (requestedCoins.isEmpty) {
        service.clearLegacySubscription();
      } else {
        service.subscribeToTickers(requestedCoins);
      }
    });
  }

  bool _sameCoins(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(exchangeScopeProvider);
    final isOkx = scope.exchange == ExchangeId.okx;
    final portfolioAsyncValue = ref.watch(scopedAccountProvider(scope));
    if (_costScope != scope) {
      _costFinished = false;
      if (isOkx) _costScope = scope;
    }
    final costView = scope.exchange == ExchangeId.binance
        ? ref.watch(binanceCostStateProvider).valueOrNull
        : null;
    final livePrices = isOkx
        ? ref.watch(livePriceProvider)
        : <String, String>{};
    if (!isOkx) _syncTickerSubscription(const <String>[]);

    final isBalanceHidden = ref.watch(hideBalanceProvider);
    final avatarEnabled = ref.watch(avatarEnabledProvider);
    final model = avatarModelById(ref.watch(avatarModelIdProvider));
    final outfit = avatarEnabled
        ? equippedItems(
            model.id,
            ref.watch(avatarOutfitsProvider)[model.id] ?? const [],
          ).map((item) => item.id).toList()
        : const <String>[];
    final avatarAccount = avatarEnabled && !portfolioAsyncValue.hasError
        ? portfolioAsyncValue.valueOrNull
        : null;
    final avatarRatio = avatarAccount == null
        ? null
        : _portfolioHeadline(
            avatarAccount,
            isOkx,
            scope.exchange == ExchangeId.binance,
            livePrices,
            costView,
          ).ratio;
    final isDark = ref.watch(isDarkModeProvider);
    final currency = ref.watch(currencyProvider);

    final exchangeRateAsync = ref.watch(vndExchangeRateProvider);
    final exchangeRate = exchangeRateAsync.value ?? 25400.0;

    final palette = AppPalette.of(context);
    final bgColor = palette.background;
    final isPage = ModalRoute.canPopOf(context) ?? false;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: NavigationContentFrame(
          child: Stack(
            children: [
              Column(
                children: [
                  Padding(
                    // As a page the back button needs room at 320 px.
                    padding: isPage
                        ? const EdgeInsets.fromLTRB(8, 8, 16, 0)
                        : const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Row(
                      children: [
                        if (isPage) const BackButton(),
                        const Expanded(
                          child: Text(
                            'Tài sản',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Flexible(child: ScopeBar(compact: true)),
                        ManualRefreshButton(
                          buttonKey: const Key('portfolio-manual-refresh'),
                          onRefresh: _refreshPortfolioAndRate,
                          isBusy:
                              _pageRefreshInFlight ||
                              _portfolioRefreshInFlight ||
                              portfolioAsyncValue.isLoading ||
                              exchangeRateAsync.isLoading,
                        ),
                        IconButton(
                          icon: Icon(
                            isBalanceHidden
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 22,
                          ),
                          tooltip: isBalanceHidden ? 'Hiện số dư' : 'Ẩn số dư',
                          onPressed: () =>
                              ref.read(hideBalanceProvider.notifier).state =
                                  !isBalanceHidden,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      color: palette.ink,
                      backgroundColor: palette.raised,
                      onRefresh: _refreshPortfolioAndRate,
                      child:
                          !portfolioAsyncValue.hasValue &&
                              portfolioAsyncValue.isLoading
                          ? const AppSkeleton()
                          : portfolioAsyncValue.when(
                              skipLoadingOnReload: false,
                              loading: () => const AppSkeleton(),
                              error: (error, stack) {
                                _syncTickerSubscription(const <String>[]);
                                return AccountStateView.fromError(
                                  error: error,
                                  registration: ref
                                      .read(exchangeRegistryProvider)
                                      .firstWhere(
                                        (entry) =>
                                            entry.profile.connectionId ==
                                            scope.connectionId,
                                      ),
                                  onRetry: _refreshPortfolioAndRate,
                                );
                              },
                              data: (data) {
                                if (!isOkx && _costScope != scope) {
                                  _startCost(scope, data);
                                }
                                _syncTickerSubscription(
                                  isOkx
                                      ? data.balances
                                            .map((e) => e.asset)
                                            .toList()
                                      : const <String>[],
                                );
                                return _buildPortfolioData(
                                  data,
                                  isOkx,
                                  scope.exchange == ExchangeId.binance,
                                  livePrices,
                                  isBalanceHidden,
                                  isDark,
                                  currency,
                                  exchangeRate,
                                  costView,
                                );
                              },
                            ),
                    ),
                  ),
                ],
              ),
              if (avatarEnabled)
                FloatingAvatar(
                  body:
                      ref.watch(avatarBodiesProvider)[model.id] ??
                      AvatarBody.defaults,
                  key: ValueKey('home-avatar-${model.id}'),
                  model: model,
                  mood: avatarMoodFor(avatarRatio, hidden: isBalanceHidden),
                  outfit: outfit,
                  framing: ref.watch(avatarFramingProvider),
                  motionLevel: ref.watch(avatarMotionLevelProvider),
                  scalePercent: ref.watch(avatarScalePercentProvider),
                  colors:
                      (ref.watch(avatarColorsProvider)[model.id] ??
                              AvatarColors.empty)
                          .restrictTo(effectiveParts(model, outfit)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _obfuscate(String value, bool isHidden) {
    return isHidden ? '******' : value;
  }

  ({
    bool combined,
    double totalEquity,
    double baseEquity,
    double pnl,
    double ratio,
  })
  _portfolioHeadline(
    AccountSnapshot accountData,
    bool isOkx,
    bool isBinance,
    Map<String, String> livePrices,
    BinanceCostView? costView,
  ) {
    double dynamicTotalEquity = 0.0;
    double totalUnrealizedPnl = 0.0;

    for (var coin in accountData.balances) {
      final double eq = double.tryParse(coin.total ?? '') ?? 0.0;
      final double totalCoinUpl =
          double.tryParse(coin.unrealizedPnl ?? '') ?? 0.0;

      final String? realtimePriceStr = livePrices[coin.asset];
      double priceToUsd = 0.0;

      if (realtimePriceStr != null) {
        priceToUsd = double.tryParse(realtimePriceStr) ?? 0.0;
      } else {
        final double eqUsd = double.tryParse(coin.valueUsdt ?? '') ?? 0.0;
        if (eq > 0) {
          priceToUsd = eqUsd / eq;
        }
      }

      dynamicTotalEquity += eq * priceToUsd;
      totalUnrealizedPnl += totalCoinUpl * priceToUsd;
    }

    if (!isOkx) {
      dynamicTotalEquity = double.tryParse(accountData.total ?? '') ?? 0.0;
    }
    final summary =
        isBinance &&
            costView != null &&
            costView.available &&
            _costFinished &&
            !costView.loading
        ? estimatedSummary(costView, _costFinished, accountData)
        : null;
    final combined = summary != null && summary.covered > 0;
    final double baseEquity =
        dynamicTotalEquity -
        totalUnrealizedPnl -
        (combined ? summary.profit : 0);
    final ratioBase = isBinance
        ? accountData.balances
                  .where((coin) => coin.wallet == 'USD-M')
                  .fold<double>(
                    0.0,
                    (sum, coin) =>
                        sum + (double.tryParse(coin.valueUsdt ?? '') ?? 0.0),
                  ) -
              totalUnrealizedPnl
        : baseEquity;
    final double pnlRatio = ratioBase > 0
        ? (totalUnrealizedPnl / ratioBase) * 100
        : 0.0;

    final headlinePnl = combined
        ? totalUnrealizedPnl + summary.profit
        : totalUnrealizedPnl;
    final headlineRatio = combined
        ? (baseEquity > 0 ? headlinePnl / baseEquity * 100 : 0.0)
        : pnlRatio;

    return (
      combined: combined,
      totalEquity: dynamicTotalEquity,
      baseEquity: baseEquity,
      pnl: headlinePnl,
      ratio: headlineRatio,
    );
  }

  Widget _buildPortfolioData(
    AccountSnapshot accountData,
    bool isOkx,
    bool isBinance,
    Map<String, String> livePrices,
    bool isHidden,
    bool isDark,
    String currency,
    double exchangeRate,
    BinanceCostView? costView,
  ) {
    final headline = _portfolioHeadline(
      accountData,
      isOkx,
      isBinance,
      livePrices,
      costView,
    );
    final palette = AppPalette.forBrightness(isDark);
    final textColor = palette.ink;
    final subtitleColor = palette.muted;
    final iconBgColor = palette.surface;

    return AppEntranceScope(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          AppEntrance(
            index: 0,
            child: _buildAssetSummary(
              isBinance: isBinance,
              combined: headline.combined,
              totalMissing: !isOkx && accountData.total == null,
              totalEquity: headline.totalEquity,
              baseEquity: headline.baseEquity,
              unrealizedPnl: headline.pnl,
              pnlRatio: headline.ratio,
              isHidden: isHidden,
              isDark: isDark,
              currency: currency,
              exchangeRate: exchangeRate,
            ),
          ),

          if (!isOkx)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: PartialAccountNotice(
                account: accountData,
                showPartialLabel: false,
                spotMarginAvailable: ref.watch(
                  binanceSpotMarginAvailableProvider,
                ),
              ),
            ),
          Divider(height: 1, indent: 24, endIndent: 24, color: palette.border),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text(
              'Tài sản chi tiết',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ),

          // DANH SÁCH COIN
          accountData.balances.isEmpty
              ? Center(
                  child: Text(
                    'Không có tài sản nào.',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 4,
                  ),
                  itemCount: accountData.balances.length,
                  itemBuilder: (context, index) {
                    final coin = accountData.balances[index];
                    final double eq = double.tryParse(coin.total ?? '') ?? 0.0;
                    final String? realtimePriceStr = livePrices[coin.asset];

                    double currentUsdValue = 0.0;
                    if (realtimePriceStr != null) {
                      currentUsdValue =
                          eq * (double.tryParse(realtimePriceStr) ?? 0.0);
                    } else {
                      currentUsdValue =
                          double.tryParse(coin.valueUsdt ?? '') ?? 0.0;
                    }

                    // Ẩn các loại coin có giá trị nhỏ hơn $0.01 (dust)
                    final unpriced =
                        !isOkx &&
                        realtimePriceStr == null &&
                        coin.valueUsdt == null;
                    if (!unpriced &&
                        (isOkx ? currentUsdValue : currentUsdValue.abs()) <
                            0.01) {
                      return const SizedBox.shrink();
                    }

                    return AppEntrance(
                      index: index + 1,
                      child: Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 2,
                            ),
                            leading: CryptoIcon(
                              symbol: coin.asset,
                              size: 40,
                              backgroundColor: iconBgColor,
                              textColor: textColor,
                              textSize: 14,
                            ),
                            title: Text(
                              coin.asset,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: textColor,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                Text(
                                  _obfuscate(
                                    'SL: ${!isOkx && coin.total == null ? '—' : NumberFormat("#,##0.00##", "en_US").format(eq)}',
                                    isHidden,
                                  ),
                                  style: TextStyle(
                                    color: subtitleColor,
                                    fontSize: 12,
                                  ),
                                ),
                                if (isBinance && !isHidden && costView != null)
                                  Builder(
                                    builder: (context) {
                                      final estimate = estimatedBalance(
                                        costView,
                                        _costFinished,
                                        coin,
                                      );
                                      if (estimate == null) {
                                        return const SizedBox.shrink();
                                      }
                                      final vnd =
                                          currency == CurrencyDisplayMode.vnd;
                                      return Text(
                                        estimatedPnlText(
                                          estimate,
                                          rate: vnd ? exchangeRate : 1,
                                          unit: vnd ? 'đ' : 'USDT',
                                        ),
                                        style: TextStyle(
                                          color: subtitleColor,
                                          fontSize: 12,
                                        ),
                                      );
                                    },
                                  ),
                                if (realtimePriceStr != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    '\$$realtimePriceStr',
                                    style: TextStyle(
                                      color: textColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            trailing: unpriced
                                ? Text(isHidden ? '******' : 'Chưa định giá')
                                : PortfolioCurrencyAmount(
                                    usdtAmount: currentUsdValue,
                                    currencyMode: currency,
                                    vndRate: exchangeRate,
                                    hidden: isHidden,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    textAlign: TextAlign.right,
                                    primaryStyle: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      color: textColor,
                                    ),
                                    secondaryStyle: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                      color: subtitleColor,
                                    ),
                                  ),
                          ),
                          Divider(height: 1, color: palette.border),
                        ],
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }

  Widget _buildAssetSummary({
    required bool isBinance,
    required bool combined,
    required bool totalMissing,
    required double totalEquity,
    required double baseEquity,
    required double unrealizedPnl,
    required double pnlRatio,
    required bool isHidden,
    required bool isDark,
    required String currency,
    required double exchangeRate,
  }) {
    final palette = AppPalette.forBrightness(isDark);
    final textColor = palette.ink;
    final labelColor = palette.muted;
    final pnlColor = resolvePnlColor(unrealizedPnl, palette, hidden: isHidden);
    final pnlRatioColor = resolvePnlColor(pnlRatio, palette, hidden: isHidden);
    final pnlSign = unrealizedPnl >= 0 ? '+' : '';

    final totalBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tổng tài sản (${CurrencyDisplayMode.labelFor(currency)})',
          style: TextStyle(
            color: labelColor,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: totalMissing
              ? Text(
                  isHidden ? '******' : '—',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                )
              : PortfolioCurrencyAmount(
                  usdtAmount: totalEquity,
                  currencyMode: currency,
                  vndRate: exchangeRate,
                  hidden: isHidden,
                  primaryStyle: TextStyle(
                    color: textColor,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                  secondaryStyle: TextStyle(
                    color: labelColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ],
    );

    final capitalBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Vốn gốc',
          style: TextStyle(
            color: labelColor,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        if (totalMissing)
          Text(isHidden ? '******' : '—')
        else
          PortfolioCurrencyAmount(
            usdtAmount: baseEquity,
            currencyMode: currency,
            vndRate: exchangeRate,
            hidden: isHidden,
            primaryStyle: TextStyle(
              color: textColor,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
            secondaryStyle: TextStyle(
              color: labelColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );

    final pnlBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isBinance && !combined
              ? 'Lãi / lỗ chưa thực hiện · USDⓈ-M'
              : 'Lãi / lỗ chưa thực hiện',
          style: TextStyle(
            color: labelColor,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              pnlColor == palette.muted
                  ? Icons.remove_rounded
                  : unrealizedPnl > 0
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              color: pnlColor,
              size: 14,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: PortfolioCurrencyAmount(
                usdtAmount: unrealizedPnl,
                currencyMode: currency,
                vndRate: exchangeRate,
                hidden: isHidden,
                showPositiveSign: true,
                primaryStyle: TextStyle(
                  color: pnlColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                secondaryStyle: TextStyle(
                  color: pnlColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          _obfuscate('($pnlSign${pnlRatio.toStringAsFixed(2)}%)', isHidden),
          style: TextStyle(
            color: pnlRatioColor,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );

    return Padding(
      key: const Key('portfolio-asset-summary'),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 640) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 2, child: totalBlock),
                  Container(
                    width: 1,
                    height: 56,
                    margin: const EdgeInsets.symmetric(horizontal: 20),
                    color: palette.border,
                  ),
                  Expanded(child: capitalBlock),
                  const SizedBox(width: 20),
                  Expanded(child: pnlBlock),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                totalBlock,
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: capitalBlock),
                    const SizedBox(width: 16),
                    Expanded(child: pnlBlock),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

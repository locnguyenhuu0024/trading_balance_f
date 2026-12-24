import '../../../core/widgets/app_motion.dart';
import '../../../core/widgets/scope_bar.dart';
import '../../../core/widgets/account_state_view.dart';
// File Name: market_screen.dart
// File Path: lib/features/market/presentation/market_screen.dart
// Note: Màn hình hiển thị Top 50 các đồng coin giao dịch SPOT có Volume lớn nhất

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/exchange/exchange_models.dart';
import '../../../core/exchange/exchange_registry.dart';
import '../../../core/exchange/exchange_scope.dart';
import '../../../core/navigation/navigation_content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crypto_icon.dart';
import '../../../core/widgets/manual_refresh_button.dart';
import '../../portfolio/presentation/portfolio_screen.dart'; // Lấy trạng thái Dark Mode

// --- Model dữ liệu nội bộ cho Market ---
class MarketTicker {
  final String instId;
  final double last;
  final double open24h;
  final double vol24h;
  final String? baseCurrency;

  MarketTicker({
    required this.instId,
    required this.last,
    required this.open24h,
    required this.vol24h,
    this.baseCurrency,
  });

  factory MarketTicker.fromJson(Map<String, dynamic> json) {
    return MarketTicker(
      instId: json['instId'] ?? '',
      last: double.tryParse(json['last'] ?? '0') ?? 0,
      open24h: double.tryParse(json['sodUtc0'] ?? '0') ?? 0,
      vol24h:
          double.tryParse(json['volCcy24h'] ?? '0') ?? 0, // Volume quy ra USD
    );
  }

  // Công thức tính % biến động 24h
  double get changePercent =>
      open24h > 0 ? ((last - open24h) / open24h) * 100 : 0.0;
  String get coinSymbol => baseCurrency ?? instId.split('-').first;
}

final marketProductProvider = StateProvider<String>((ref) {
  final scope = ref.watch(exchangeScopeProvider);
  final registry = ref.watch(exchangeRegistryProvider);
  final products = registry
      .firstWhere((entry) => entry.profile.connectionId == scope.connectionId)
      .adapter
      .marketProducts;
  return scope.exchange == ExchangeId.binance && products.contains('SWAP')
      ? 'SWAP'
      : products.first;
});

final marketListProvider = FutureProvider.autoDispose<List<MarketTicker>>((
  ref,
) async {
  final scope = ref.watch(exchangeScopeProvider);
  final registry = ref.watch(exchangeRegistryProvider);
  final adapter = registry
      .firstWhere((entry) => entry.profile.connectionId == scope.connectionId)
      .adapter;
  final rows = await adapter
      .market(ref)
      .topTickers(ref.watch(marketProductProvider));
  return rows
      .map(
        (row) => MarketTicker(
          instId: row.instrumentId,
          baseCurrency: row.baseCurrency,
          last: row.last,
          open24h: row.open24h,
          vol24h: row.quoteVolume,
        ),
      )
      .toList();
});

// --- Giao diện hiển thị (Screen) ---
class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({super.key});

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  bool _refreshInFlight = false;

  Future<void> _refreshMarket() async {
    if (_refreshInFlight) return;
    setState(() => _refreshInFlight = true);
    try {
      ref.invalidate(marketListProvider);
      await ref.read(marketListProvider.future);
    } catch (_) {
      // The watched provider renders the read error.
    } finally {
      if (mounted) setState(() => _refreshInFlight = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ref.watch(isDarkModeProvider);
    final marketAsync = ref.watch(marketListProvider);
    final scope = ref.watch(exchangeScopeProvider);
    final registration = ref
        .watch(exchangeRegistryProvider)
        .firstWhere(
          (entry) => entry.profile.connectionId == scope.connectionId,
        );
    final product = ref.watch(marketProductProvider);

    final palette = AppPalette.forBrightness(isDark);
    final bgColor = palette.background;
    final textColor = palette.ink;
    final cardColor = palette.raised;
    final borderColor = palette.border;
    final iconBgColor = palette.surface;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: NavigationContentFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Row(
                  children: [
                    if (ModalRoute.canPopOf(context) ?? false)
                      const BackButton(),
                    const Expanded(
                      child: Text(
                        'Thị trường',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(child: ScopeBar(compact: true)),
                    ManualRefreshButton(
                      buttonKey: const Key('market-manual-refresh'),
                      onRefresh: _refreshMarket,
                      isBusy: _refreshInFlight || marketAsync.isLoading,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: AppTokens.space2,
                ),
                child: Text(
                  'Nguồn giá: ${registration.profile.label}',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              if (scope.exchange == ExchangeId.binance)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Wrap(
                    spacing: AppTokens.space2,
                    children: [
                      for (final item in registration.adapter.marketProducts)
                        ChoiceChip(
                          label: Text(
                            item == 'SPOT'
                                ? 'Spot'
                                : item == 'SWAP'
                                ? 'USDⓈ-M'
                                : item,
                          ),
                          selected: item == product,
                          onSelected: (_) =>
                              ref.read(marketProductProvider.notifier).state =
                                  item,
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  color: palette.ink,
                  backgroundColor: palette.raised,
                  onRefresh: _refreshMarket,
                  child: marketAsync.when(
                    loading: () => const AppSkeleton(itemHeight: 56),
                    error: (err, stack) => AccountStateView.fromError(
                      error: err,
                      registration: registration,
                      onRetry: _refreshMarket,
                    ),
                    data: (tickers) {
                      return AppEntranceScope(
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: AppTokens.space2,
                          ),
                          itemCount: tickers.length,
                          itemBuilder: (context, index) {
                            final t = tickers[index];
                            final currentPrice = t.last;

                            // Tính toán lại % biến động dựa trên giá Live mới nhất
                            final double currentChangePercent = t.open24h > 0
                                ? ((currentPrice - t.open24h) / t.open24h) * 100
                                : 0.0;

                            final isPositive = currentChangePercent >= 0;
                            final changeColor = isPositive
                                ? palette.positive
                                : palette.negative;
                            final changeSign = isPositive ? '+' : '';
                            final volFormatted =
                                '\$${(t.vol24h / 1000000).toStringAsFixed(2)}M';

                            // Thông minh hiển thị giá: Nếu coin rác (< $1) thì hiện nhiều số thập phân
                            String priceFormatted;
                            if (currentPrice < 1) {
                              priceFormatted = NumberFormat(
                                "#,##0.00####",
                                "en_US",
                              ).format(currentPrice);
                            } else {
                              priceFormatted = NumberFormat(
                                "#,##0.00",
                                "en_US",
                              ).format(currentPrice);
                            }

                            return AppEntrance(
                              index: index,
                              child: Card(
                                elevation: 0,
                                color: cardColor,
                                margin: const EdgeInsets.only(
                                  bottom: AppTokens.space2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusMedium,
                                  ),
                                  side: BorderSide(color: borderColor),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppTokens.space3,
                                    vertical: AppTokens.space3,
                                  ),
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final coinIdentity = Row(
                                        children: [
                                          CryptoIcon(
                                            symbol: t.coinSymbol,
                                            size: 36,
                                            backgroundColor: iconBgColor,
                                            textColor: textColor,
                                            textSize: 14,
                                          ),
                                          const SizedBox(
                                            width: AppTokens.space3,
                                          ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  t.coinSymbol,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                    color: textColor,
                                                  ),
                                                ),
                                                Text(
                                                  t.instId,
                                                  style: TextStyle(
                                                    color: palette.muted,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                                const SizedBox(
                                                  height: AppTokens.space1,
                                                ),
                                                Text(
                                                  'Vol 24h: $volFormatted',
                                                  style: TextStyle(
                                                    color: palette.muted,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      );
                                      final quote = Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '\$$priceFormatted',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                              color: textColor,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(
                                            height: AppTokens.space2,
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: AppTokens.space2,
                                              vertical: AppTokens.space1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: changeColor,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppTokens.radiusSmall,
                                                  ),
                                            ),
                                            child: Text(
                                              '$changeSign${currentChangePercent.toStringAsFixed(2)}%',
                                              style: TextStyle(
                                                color: palette.onStrong,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );

                                      if (constraints.maxWidth < 400) {
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            coinIdentity,
                                            const SizedBox(
                                              height: AppTokens.space2,
                                            ),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: quote,
                                            ),
                                          ],
                                        );
                                      }

                                      return Row(
                                        children: [
                                          Expanded(child: coinIdentity),
                                          const SizedBox(
                                            width: AppTokens.space3,
                                          ),
                                          quote,
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

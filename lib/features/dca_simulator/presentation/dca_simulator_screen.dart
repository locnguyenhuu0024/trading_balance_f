import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/exchange/exchange_models.dart';
import '../../../core/navigation/navigation_content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pnl_color.dart';
import '../../../core/timezone/app_time_zone.dart';
import '../../../core/widgets/app_motion.dart';
import '../../connections/connections_screen.dart';
import '../../portfolio/presentation/portfolio_screen.dart'
    show hideBalanceProvider;
import '../data/dca_holdings.dart';
import '../data/dca_position_source.dart';
import '../domain/dca_calculator.dart';
import '../domain/dca_models.dart';
import '../domain/dca_scenarios.dart';
import 'providers/dca_holdings_provider.dart';
import 'providers/dca_simulator_provider.dart';
import 'widgets/dca_format.dart';
import 'widgets/dca_inputs.dart';
import 'widgets/dca_picker.dart';
import 'widgets/dca_protection.dart';
import 'widgets/dca_results.dart';

class DcaSimulatorScreen extends ConsumerStatefulWidget {
  const DcaSimulatorScreen({super.key});

  @override
  ConsumerState<DcaSimulatorScreen> createState() => _DcaSimulatorScreenState();
}

class _DcaSimulatorScreenState extends ConsumerState<DcaSimulatorScreen> {
  static const _wide = 1000.0;
  final _inputsKey = GlobalKey();
  DcaScenario _selected = DcaScenario.a;
  int _resets = 0;

  void _read() => ref.read(dcaHoldingsProvider.notifier).load();

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Về mặc định?'),
        content: const Text(
          'Giá bạn đã nhập cho mọi coin, tiền mỗi tháng, lãi vay, funding và '
          'cách xử lý khi gần thanh lý sẽ trở về ban đầu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Hủy'),
          ),
          TextButton(
            key: const Key('dca-reset-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Về mặc định'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    ref.read(dcaTermsProvider.notifier).reset();
    setState(() => _resets++);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final state = ref.watch(dcaHoldingsProvider);
    final terms = ref.watch(dcaTermsProvider);
    final hidden = ref.watch(hideBalanceProvider);
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: NavigationContentFrame(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Row(
                  children: [
                    if (ModalRoute.canPopOf(context) ?? false)
                      const BackButton(),
                    const Expanded(
                      child: Text(
                        'Mô phỏng DCA',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child:
                    _missing(state, terms, hidden: hidden) ??
                    _content(state, terms!, palette),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// What stands in place of the list and the simulation, if anything.
  Widget? _missing(
    DcaHoldingsState state,
    DcaTerms? terms, {
    required bool hidden,
  }) {
    if (!state.hasConnection) {
      return _Notice(
        text: 'Chưa có kết nối sàn nào. Hãy thêm OKX hoặc Binance.',
        action: 'Thêm kết nối',
        onAction: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const ConnectionsScreen()),
        ),
      );
    }
    if (hidden) {
      return _Notice(
        text: 'Số dư đang được ẩn nên mô phỏng không hiện số.',
        action: 'Hiện số dư',
        onAction: () => ref.read(hideBalanceProvider.notifier).state = false,
      );
    }
    final isWaiting = state.readAt == null && state.unread.isEmpty;
    if (state.loading || isWaiting || terms == null) {
      return const AppSkeleton(caption: 'Đang đọc các vị thế…');
    }
    if (state.holdings.isNotEmpty) return null;
    if (state.unread.isEmpty) {
      return _Notice(
        text: 'Không có vị thế nào đang mở.',
        action: 'Đọc lại',
        onAction: _read,
      );
    }
    final locked = state.unread
        .where((unread) => unread.kind == ExchangeFailureKind.credential)
        .firstOrNull;
    return _Notice(
      text: [
        ...state.unread.map(dcaUnreadText),
        if (state.readAt != null) 'Phần còn lại không có vị thế nào đang mở.',
      ].join('\n'),
      action: locked == null ? 'Thử lại' : 'Kiểm tra kết nối',
      onAction: locked == null
          ? _read
          : () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => connectionForm(locked.exchange),
              ),
            ),
    );
  }

  Widget _content(DcaHoldingsState state, DcaTerms terms, AppPalette palette) {
    final controller = ref.read(dcaHoldingsProvider.notifier);
    final picker = DcaPicker(
      holdings: state.holdings,
      unread: state.unread,
      selectedId: state.selectedId,
      onSelected: controller.select,
    );
    final holding = state.selected;
    final position = state.current;
    if (holding == null || position == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.space4),
        child: Column(
          children: [
            picker,
            OutlinedButton.icon(
              key: const Key('dca-read'),
              onPressed: _read,
              icon: const Icon(Icons.refresh),
              label: const Text('Cập nhật vị thế'),
            ),
          ],
        ),
      );
    }
    final words = dcaWordsOf(holding);
    final inputs = position.inputs(terms);
    final dates = dcaDates(position.start);
    final typed = terms.pricesOf(words.coin);
    final runs = <DcaRun>[
      for (final scenario in DcaScenario.values)
        if (scenario.prices(position.price, typed[scenario] ?? const {})
            case final prices)
          (
            scenario: scenario,
            prices: prices,
            result: simulateDca(inputs, prices),
          ),
    ];
    final guard = terms.guard;
    final revision = (state.readAt, _resets, holding.id);
    final handled = {
      for (final handling in DcaHandling.values)
        handling: {
          for (final run in runs)
            run.scenario: handling == guard.handling
                ? run.result
                : simulateDca(
                    position.inputs(
                      terms.copyWith(guard: guard.copyWith(handling: handling)),
                    ),
                    run.prices,
                  ),
        },
    };
    final results = Column(
      children: [
        picker,
        _PositionCard(
          state: state,
          holding: holding,
          position: position,
          onRead: _read,
        ),
        DcaTodayCard(
          words: words,
          inputs: inputs,
          isCross: holding.product.isCross,
        ),
        DcaProtectionCard(
          revision: revision,
          words: words,
          guard: guard,
          results: handled,
          onChanged: (guard) => ref
              .read(dcaTermsProvider.notifier)
              .update(terms.copyWith(guard: guard)),
        ),
        DcaComparison(
          words: words,
          guard: guard,
          runs: runs,
          selected: _selected,
          onSelected: (scenario) => setState(() => _selected = scenario),
        ),
        DcaDetails(
          words: words,
          guard: guard,
          price: position.price,
          runs: runs,
          selected: _selected,
          dates: dates,
        ),
      ],
    );
    final form = DcaCard(
      key: _inputsKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DcaHeading('Thay đổi giả định'),
          DcaInputsPanel(
            revision: revision,
            words: words,
            showsCollateral:
                holding.isShort ||
                holding.product.isCross ||
                state.live!.otherAssets != 0 ||
                position.isCollateralAssumed,
            position: position,
            terms: terms,
            scenario: _selected,
            dates: dates,
            prices: runs.firstWhere((r) => r.scenario == _selected).prices,
            onPosition: controller.edit,
            onTerms: ref.read(dcaTermsProvider.notifier).update,
            onPrice: (month, price) => ref
                .read(dcaTermsProvider.notifier)
                .setPrice(words.coin, _selected, month, price),
            onReset: _reset,
          ),
        ],
      ),
    );
    final note = Text(
      'Giá là giả định, không phải dự báo. Mô phỏng chưa tính biến động trong '
      'tháng và phí giao dịch; sàn cũng có thể đòi ký quỹ cao hơn khi vị thế '
      'lớn lên. Vị thế thật có thể bị thanh lý sớm hơn.',
      style: TextStyle(color: palette.muted, fontSize: 12),
    );
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.space4),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (constraints.maxWidth >= _wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: results),
                      const SizedBox(width: AppTokens.space4),
                      SizedBox(width: 360, child: form),
                    ],
                  )
                else ...[
                  results,
                  form,
                ],
                note,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.action,
    required this.onAction,
  });

  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppTokens.space5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: AppTokens.space4),
          OutlinedButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    ),
  );
}

class _PositionCard extends ConsumerWidget {
  const _PositionCard({
    required this.state,
    required this.holding,
    required this.position,
    required this.onRead,
  });

  final DcaHoldingsState state;
  final DcaHolding holding;
  final DcaPosition position;
  final VoidCallback onRead;

  /// The liquidation rule in use and where it comes from.
  String _rule(DcaWords words, String exchange) {
    final live = state.live!;
    final isTyped =
        position.ratio != live.ratio ||
        position.maintenance != live.maintenance;
    final source = isTyped
        ? 'bạn nhập'
        : switch (position.ruleSource) {
            DcaRuleSource.liquidation => 'theo giá thanh lý của $exchange',
            DcaRuleSource.maintenance => 'theo ký quỹ duy trì của $exchange',
            DcaRuleSource.usual
                when holding.exchange == ExchangeId.binance &&
                    holding.product == DcaProduct.crossMargin =>
              'mức chung của Cross Margin',
            DcaRuleSource.usual =>
              'mặc định, vì $exchange chưa cho giá thanh lý',
          };
    return words.isContract
        ? 'Ký quỹ duy trì ${dcaPercent(position.maintenance * 100)} ($source).'
        : 'Tỷ lệ thanh lý ${dcaInput(position.ratio)} ($source).';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    final words = dcaWordsOf(holding);
    final DcaWords(:coin, :quote, :isContract, :isShort) = words;
    final exchange = dcaExchangeName(holding.exchange);
    final readAt = AppTimeZone.formatEpochMilliseconds(
      ref.watch(appTimeZoneProvider),
      state.readAt!.millisecondsSinceEpoch,
      pattern: 'HH:mm dd/MM/yyyy',
    );
    final entry = state.entries[holding.id];
    final entryName = words.entry.toLowerCase();
    final notes = [
      if (state.isEdited)
        'Bạn đã sửa vị thế; bấm "Cập nhật vị thế" để lấy lại số thật.',
      _rule(words, exchange),
      if (holding.product.isCross)
        'Vị thế Cross: phần còn lại của tài khoản được giữ ở giá hôm nay. '
            'Vốn và tài sản ròng tính cả phần đang bảo vệ vị thế.',
      if (position.isCollateralAssumed)
        '$exchange chưa cho giá thanh lý, nên mô phỏng dùng ký quỹ của vị thế '
            'làm phần bảo vệ. Bạn có thể sửa ở phần giả định.',
      if (isContract && isShort)
        'Không tính khoản funding bạn có thể nhận khi bán khống.',
      if (state.loadingEntry)
        'Đang tính $entryName từ lịch sử lệnh…'
      else if (position.entry == null)
        'Chưa tính được $entryName. Hãy nhập $entryName để có lãi/lỗ và ROI.'
      else if (position.entry == state.live!.entry && entry != null) ...[
        if (entry.coverage < 0.995)
          '${words.entry} mới tính trên ${dcaPercent(entry.coverage * 100)} '
              'số $coin.',
        if (entry.stale) '${words.entry} có thể chưa gồm các lệnh mới nhất.',
      ],
      if (position.freeQuote > position.debt * 0.01)
        'Cặp còn ${dcaMoney(position.freeQuote)} $quote chưa dùng, '
            'không tính vào mô phỏng.',
    ];
    final owed =
        position.debt + (isShort ? position.quantity * position.price : 0);
    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DcaHeading(
            'Vị thế ${holding.pair} · ${words.side}'
            '${state.isEdited ? ' (đã sửa)' : ''}',
          ),
          Text(
            'Đọc từ $exchange lúc $readAt',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
          const SizedBox(height: AppTokens.space3),
          DcaFigures([
            ('Số $coin', dcaQuantity(position.quantity), null),
            ('Giá hiện tại', dcaPrice(position.price), null),
            (words.entry, dcaPrice(position.entry), null),
            (
              'Lãi/lỗ hiện tại',
              position.profit == null
                  ? dcaUnknown
                  : '${dcaSigned(position.profit)} $quote',
              resolvePnlColor(position.profit, palette),
            ),
            if (isContract)
              ('Ký quỹ', '${dcaMoney(position.otherAssets)} $quote', null)
            else
              ('Nợ gồm lãi vay', '${dcaMoney(owed)} $quote', null),
            ('Ngưỡng thanh lý', dcaThreshold(position.threshold), null),
          ]),
          const SizedBox(height: AppTokens.space3),
          for (final note in notes)
            Text(note, style: TextStyle(color: palette.muted, fontSize: 12)),
          const SizedBox(height: AppTokens.space3),
          OutlinedButton.icon(
            key: const Key('dca-read'),
            onPressed: onRead,
            icon: const Icon(Icons.refresh),
            label: const Text('Cập nhật vị thế'),
          ),
        ],
      ),
    );
  }
}

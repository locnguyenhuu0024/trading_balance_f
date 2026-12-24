import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/exchange/exchange_models.dart';
import '../../../core/navigation/navigation_content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/timezone/app_time_zone.dart';
import '../../../core/widgets/app_motion.dart';
import '../../../core/widgets/scope_bar.dart';
import '../../connections/connections_screen.dart';
import '../../connections/scope_picker.dart';
import '../../portfolio/presentation/portfolio_screen.dart'
    show hideBalanceProvider;
import '../data/dca_position_source.dart';
import '../domain/dca_calculator.dart';
import '../domain/dca_models.dart';
import '../domain/dca_scenarios.dart';
import 'providers/dca_simulator_provider.dart';
import 'widgets/dca_format.dart';
import 'widgets/dca_inputs.dart';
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

  void _read() => ref.read(dcaPositionProvider.notifier).load();

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Về mặc định?'),
        content: const Text(
          'Giá bạn đã nhập, tiền mỗi tháng và lãi suất sẽ trở về ban đầu.',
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
    final state = ref.watch(dcaPositionProvider);
    final terms = ref.watch(dcaTermsProvider);
    final hidden = ref.watch(hideBalanceProvider);
    final position = state.current;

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
                    if (Navigator.of(context).canPop()) const BackButton(),
                    const Expanded(
                      child: Text(
                        'Mô phỏng DCA',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        heightFactor: 1,
                        child: ScopeBar(compact: true),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: state.problem != null
                    ? _problem(state.problem!)
                    : hidden
                    ? _Notice(
                        text: 'Số dư đang được ẩn nên mô phỏng không hiện số.',
                        action: 'Hiện số dư',
                        onAction: () =>
                            ref.read(hideBalanceProvider.notifier).state =
                                false,
                      )
                    : position == null || terms == null
                    ? const AppSkeleton(caption: 'Đang đọc vị thế SOL…')
                    : _content(state, position, terms, palette),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _problem(DcaPositionProblem problem) {
    void choose() => showModalBottomSheet<void>(
      context: context,
      builder: (_) => const ScopePicker(),
    );
    void connect() => Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => connectionForm(ExchangeId.binance)),
    );
    final (text, action, onAction) = switch (problem) {
      DcaPositionProblem.notBinance => (
        'Mô phỏng cần vị thế SOL/USDT Isolated Margin trên Binance.',
        'Chọn kết nối',
        choose,
      ),
      DcaPositionProblem.marginUnavailable => (
        'Bản web không đọc được Margin. Hãy mở mô phỏng trên ứng dụng.',
        'Thử lại',
        _read,
      ),
      DcaPositionProblem.noPosition => (
        'Không có vị thế SOL/USDT trong Isolated Margin.',
        'Đọc lại',
        _read,
      ),
      DcaPositionProblem.short => (
        'Vị thế SOL/USDT đang là bán khống. Mô phỏng chỉ dùng cho vị thế mua.',
        'Đọc lại',
        _read,
      ),
      DcaPositionProblem.credential => (
        'Cần kiểm tra lại kết nối Binance.',
        'Kiểm tra kết nối',
        connect,
      ),
      DcaPositionProblem.failed => (
        'Không đọc được vị thế SOL/USDT.',
        'Thử lại',
        _read,
      ),
    };
    return _Notice(text: text, action: action, onAction: onAction);
  }

  Widget _content(
    DcaPositionState state,
    DcaPosition position,
    DcaTerms terms,
    AppPalette palette,
  ) {
    final inputs = position.inputs(terms);
    final dates = dcaDates(position.start);
    final runs = <DcaRun>[
      for (final scenario in DcaScenario.values)
        if (scenario.prices(
              position.price,
              terms.pricesOf('SOL')[scenario] ?? const {},
            )
            case final prices)
          (
            scenario: scenario,
            prices: prices,
            result: simulateDca(inputs, prices),
          ),
    ];
    final results = Column(
      children: [
        _PositionCard(state: state, position: position, onRead: _read),
        DcaComparison(
          runs: runs,
          selected: _selected,
          onSelected: (scenario) => setState(() => _selected = scenario),
        ),
        DcaDetails(runs: runs, selected: _selected, dates: dates),
      ],
    );
    final form = DcaCard(
      key: _inputsKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DcaHeading('Thay đổi giả định'),
          DcaInputsPanel(
            revision: (state.readAt, _resets),
            position: position,
            terms: terms,
            scenario: _selected,
            dates: dates,
            prices: runs.firstWhere((r) => r.scenario == _selected).prices,
            onPosition: ref.read(dcaPositionProvider.notifier).edit,
            onTerms: ref.read(dcaTermsProvider.notifier).update,
            onPrice: (month, price) => ref
                .read(dcaTermsProvider.notifier)
                .setPrice(_selected, month, price),
            onReset: _reset,
          ),
        ],
      ),
    );
    final note = Text(
      'Giá là giả định, không phải dự báo. Mô phỏng chưa tính biến động trong '
      'tháng và phí giao dịch; ngưỡng thanh lý của Binance cũng có thể đổi khi '
      'nợ tăng. Vị thế thật có thể bị thanh lý sớm hơn.',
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
    required this.position,
    required this.onRead,
  });

  final DcaPositionState state;
  final DcaPosition position;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    final readAt = AppTimeZone.formatEpochMilliseconds(
      ref.watch(appTimeZoneProvider),
      state.readAt!.millisecondsSinceEpoch,
      pattern: 'HH:mm dd/MM/yyyy',
    );
    final threshold = position.ratio * position.debt / position.quantity;
    final entry = state.entry;
    final ratioSource = position.ratio != state.live!.ratio
        ? 'bạn nhập'
        : position.ruleSource == DcaRuleSource.liquidation
        ? 'theo Binance'
        : 'mặc định, vì Binance chưa cho giá thanh lý';
    final notes = [
      if (state.isEdited)
        'Bạn đã sửa vị thế; bấm "Cập nhật vị thế" để lấy lại số thật.',
      'Tỷ lệ thanh lý ${dcaInput(position.ratio)} ($ratioSource).',
      if (state.loadingEntry)
        'Đang tính giá vốn từ lịch sử lệnh…'
      else if (position.entry == null)
        'Chưa tính được giá vốn. Hãy nhập giá vốn để có lãi/lỗ và ROI.'
      else if (position.entry == state.live!.entry && entry != null) ...[
        if (entry.coverage < 0.995)
          'Giá vốn mới tính trên ${dcaPercent(entry.coverage * 100)} số SOL.',
        if (entry.stale) 'Giá vốn có thể chưa gồm các lệnh mới nhất.',
      ],
      if (position.freeQuote > position.debt * 0.01)
        'Cặp còn ${dcaMoney(position.freeQuote)} USDT chưa dùng, '
            'không tính vào mô phỏng.',
    ];
    return DcaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DcaHeading(
            state.isEdited ? 'Vị thế SOL (đã sửa)' : 'Vị thế SOL hiện tại',
          ),
          Text(
            'Đọc từ Binance lúc $readAt',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
          const SizedBox(height: AppTokens.space3),
          DcaFigures([
            ('Số SOL', dcaQuantity(position.quantity), null),
            ('Giá hiện tại', dcaMoney(position.price), null),
            ('Giá vốn', dcaMoney(position.entry), null),
            ('Nợ gồm lãi vay', '${dcaMoney(position.debt)} USDT', null),
            ('Ngưỡng thanh lý', dcaMoney(threshold), null),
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

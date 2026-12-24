import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/backend_features.dart';
import '../../../core/navigation/navigation_destination_data.dart';
import '../../../core/navigation/screen_layout.dart';
import '../../../core/theme/app_theme.dart';

/// Orders, hides and moves the screens between the bar and `Thêm`.
class SettingsScreenLayoutPage extends ConsumerWidget {
  const SettingsScreenLayoutPage({super.key});

  static const _barFull =
      'Thanh dưới chứa tối đa ${ScreenLayout.maxBarScreens} màn hình. '
      'Hãy ẩn hoặc chuyển bớt một màn hình xuống Thêm.';
  static const _notSaved = 'Không lưu được cách sắp xếp. Vui lòng thử lại.';

  /// Heading of the second group in the flat list; all else is a screen id
  /// or the fixed `Thêm` row.
  static const _moreHeading = '#more';

  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    ScreenLayout? next,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    void show(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    if (next == null) return show(_barFull);
    final saved = await ref.read(screenLayoutProvider.notifier).apply(next);
    if (!saved && messenger.mounted) show(_notSaved);
  }

  void _reorder(
    BuildContext context,
    WidgetRef ref,
    ScreenLayout layout,
    List<String> rows,
    int from,
    int to,
    bool backendFeatures,
  ) {
    final id = rows[from];
    if (!navigationScreens.containsKey(id)) return;
    final wasInBar = from < rows.indexOf(_moreHeading);
    final next = [...rows]..removeAt(from);
    next.insert(to, id);

    final tools = next.indexOf(navigationToolsId);
    final heading = next.indexOf(_moreHeading);
    // Between the fixed row and the heading it goes on to the other group.
    final toBar = to < tools || (to < heading && !wasInBar);
    final index = toBar
        ? (to < tools ? to : tools)
        : (to > heading ? to - heading - 1 : 0);
    _apply(
      context,
      ref,
      layout.moved(
        id,
        toBar ? ScreenGroup.bar : ScreenGroup.more,
        index,
        backendFeatures: backendFeatures,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backendFeatures = ref.watch(backendFeaturesEnabledProvider);
    final layout = ref
        .watch(screenLayoutProvider)
        .fitted(backendFeatures: backendFeatures);
    final palette = AppPalette.of(context);
    final rows = [
      ...layout.members(ScreenGroup.bar, backendFeatures: backendFeatures),
      navigationToolsId,
      _moreHeading,
      ...layout.members(ScreenGroup.more, backendFeatures: backendFeatures),
    ];
    final barCount = layout
        .visible(ScreenGroup.bar, backendFeatures: backendFeatures)
        .length;

    Widget heading(String text) => Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Text(
          text,
          style: TextStyle(
            color: palette.muted,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );

    Widget card(String id, Widget child) => Card(
      key: ValueKey('screen-layout-row-$id'),
      elevation: 0,
      color: palette.raised,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
      child: child,
    );

    Widget row(int index) {
      final id = rows[index];
      if (id == _moreHeading) {
        return KeyedSubtree(
          key: const ValueKey('screen-layout-more-heading'),
          child: heading('TRONG MỤC THÊM'),
        );
      }
      if (id == navigationToolsId) {
        return card(
          id,
          ListTile(
            minLeadingWidth: 80,
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: AppTokens.minimumTouchTarget),
                const SizedBox(width: 8),
                Icon(navigationToolsItem.icon, color: palette.muted),
              ],
            ),
            title: Text(navigationToolsItem.label),
            subtitle: const Text('Luôn đứng cuối thanh dưới'),
          ),
        );
      }
      final item = navigationScreens[id]!;
      final canHide = ScreenLayout.canHide(id);
      final isVisible = !layout.hidden.contains(id);
      return card(
        id,
        SwitchListTile(
          key: ValueKey('screen-layout-switch-$id'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          secondary: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Screen readers use the list's own move actions instead.
              ExcludeSemantics(
                child: ReorderableDragStartListener(
                  key: ValueKey('screen-layout-handle-$id'),
                  index: index,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: SizedBox.square(
                      dimension: AppTokens.minimumTouchTarget,
                      child: Icon(
                        Icons.drag_handle_rounded,
                        color: palette.muted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(item.icon, color: isVisible ? palette.ink : palette.muted),
            ],
          ),
          title: Text(
            item.label,
            style: TextStyle(color: isVisible ? palette.ink : palette.muted),
          ),
          subtitle: canHide ? null : const Text('Không thể ẩn'),
          value: isVisible,
          onChanged: canHide
              ? (value) => _apply(
                  context,
                  ref,
                  layout.withVisibility(
                    id,
                    isVisible: value,
                    backendFeatures: backendFeatures,
                  ),
                )
              : null,
        ),
      );
    }

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ReorderableListView.builder(
              padding: const EdgeInsets.all(24),
              buildDefaultDragHandles: false,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      BackButton(),
                      Expanded(
                        child: Text(
                          'Sắp xếp màn hình',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Kéo để đổi thứ tự hoặc chuyển nhóm, gạt công tắc để ẩn '
                    'hiện. Ứng dụng mở vào màn hình đầu tiên của thanh dưới.',
                    style: TextStyle(color: palette.muted),
                  ),
                  heading(
                    'THANH DƯỚI ($barCount/${ScreenLayout.maxBarScreens})',
                  ),
                ],
              ),
              itemCount: rows.length,
              itemBuilder: (context, index) => row(index),
              onReorderItem: (from, to) => _reorder(
                context,
                ref,
                layout,
                rows,
                from,
                to,
                backendFeatures,
              ),
              footer: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('screen-layout-reset'),
                  onPressed: layout == const ScreenLayout()
                      ? null
                      : () => _apply(context, ref, const ScreenLayout()),
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Về mặc định'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend_features.dart';
import '../../core/navigation/app_screens.dart';
import '../../core/navigation/navigation_content_frame.dart';
import '../../core/navigation/navigation_destination_data.dart';
import '../../core/navigation/screen_layout.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_motion.dart';
import '../../core/widgets/scope_bar.dart';

class ToolsScreen extends ConsumerWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref
        .watch(screenLayoutProvider)
        .moreItems(backendFeatures: ref.watch(backendFeaturesEnabledProvider));
    return Scaffold(
      body: NavigationContentFrame(
        child: AppEntranceScope(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Công cụ',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Flexible(child: ScopeBar(compact: true)),
                ],
              ),
              const SizedBox(height: 12),
              for (final (index, item) in items.indexed)
                AppEntrance(
                  index: index,
                  child: _ToolCard(item: item),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.item});

  final NavigationItemData item;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border),
      ),
      child: ListTile(
        leading: Icon(item.icon),
        title: Text(
          item.label,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          item.description,
          style: TextStyle(color: palette.muted),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () {
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => buildAppScreen(item.id)),
          );
        },
      ),
    );
  }
}

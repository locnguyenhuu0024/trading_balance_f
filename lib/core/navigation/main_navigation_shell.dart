import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/portfolio/presentation/portfolio_screen.dart'
    show isDarkModeProvider;
import '../../features/tools/tools_screen.dart';
import '../backend_features.dart';
import '../exchange/exchange_scope.dart';
import '../../features/connections/scope_switch_gate.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page_transition.dart';
import 'app_screens.dart';
import 'navigation_destination_data.dart';
import 'navigation_presentation_host.dart';
import 'screen_layout.dart';

typedef NavigationDestinationBodyBuilder =
    Widget Function(BuildContext context, int index);

class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key, this.destinationBuilder});

  final NavigationDestinationBodyBuilder? destinationBuilder;

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  /// Null selects the first tab.
  String? _selectedId;

  Widget _buildSelectedScreen(
    BuildContext context,
    String selectedId,
    int selectedVisibleIndex,
  ) {
    final destinationBuilder = widget.destinationBuilder;
    if (destinationBuilder != null) {
      return destinationBuilder(context, selectedVisibleIndex);
    }

    return selectedId == navigationToolsId
        ? const ToolsScreen()
        : buildAppScreen(selectedId);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(switchEpochProvider, (previous, next) {
      if (previous == next) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _selectedId = null);
    });
    final scope = ref.watch(exchangeScopeProvider);
    final backendFeaturesEnabled = ref.watch(backendFeaturesEnabledProvider);
    final destinations = ref
        .watch(screenLayoutProvider)
        .barItems(backendFeatures: backendFeaturesEnabled);
    final isDark = ref.watch(isDarkModeProvider);
    // Keep the open tab when others move around it; without it, use the first.
    final openIndex = destinations.indexWhere((item) => item.id == _selectedId);
    final selectedVisibleIndex = openIndex < 0 ? 0 : openIndex;
    final selected = destinations[selectedVisibleIndex];
    _selectedId = selected.id;

    return Material(
      color: AppPalette.forBrightness(isDark).background,
      child: NavigationPresentationHost(
        destinations: destinations,
        selectedIndex: selectedVisibleIndex,
        isDark: isDark,
        onDestinationSelected: (index) {
          if (index >= 0 && index < destinations.length) {
            final id = destinations[index].id;
            if (id != _selectedId) setState(() => _selectedId = id);
          }
        },
        child: AppDestinationTransition(
          destinationId: selected.screenIndex,
          child: ScopeSwitchGate(
            child: KeyedSubtree(
              key: ValueKey(
                '${scope.connectionId}:${scope.switchEpoch}:${selected.id}',
              ),
              child: _buildSelectedScreen(
                context,
                selected.id,
                selectedVisibleIndex,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

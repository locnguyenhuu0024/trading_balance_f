import 'package:flutter/widgets.dart';

import '../../features/connections/connections_screen.dart';
import '../../features/dca_simulator/presentation/dca_simulator_screen.dart';
import '../../features/fractal_tracker/presentation/fractal_screen.dart';
import '../../features/market/presentation/market_screen.dart';
import '../../features/orders/presentation/orders_screen.dart';
import '../../features/portfolio/presentation/portfolio_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/strategy/presentation/strategy_screen.dart';
import '../../features/support_resistance/presentation/support_resistance_screen.dart';
import 'navigation_destination_data.dart';

/// The screen behind an id of [navigationScreens], as a tab or as a page.
Widget buildAppScreen(String id) => switch (id) {
  navigationHomeId => const PortfolioScreen(),
  navigationOrdersId => const OrdersScreen(),
  navigationStrategyId => const StrategyScreen(),
  navigationMarketId => const MarketScreen(),
  navigationBmagId => const FractalScreen(),
  navigationSupportId => const SupportResistanceScreen(),
  navigationDcaId => const DcaSimulatorScreen(),
  navigationConnectionsId => const ConnectionsScreen(),
  navigationSettingsId => const SettingsScreen(),
  _ => throw ArgumentError.value(id, 'id', 'Unknown screen'),
};

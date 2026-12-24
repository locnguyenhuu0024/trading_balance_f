import 'package:flutter/material.dart';

class NavigationItemData {
  const NavigationItemData({
    required this.id,
    required this.screenIndex,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.description = '',
    String? barLabel,
  }) : barLabel = barLabel ?? label;

  final String id;
  final int screenIndex;
  final String label;

  /// Short name for the narrow bar slot; [label] stays the accessible name.
  final String barLabel;

  /// Second line of the card in `Thêm`.
  final String description;
  final IconData icon;
  final IconData selectedIcon;
}

const navigationHomeId = 'home';
const navigationOrdersId = 'orders';
const navigationMarketId = 'market';
const navigationToolsId = 'tools';
const navigationStrategyId = 'strategy';
const navigationBmagId = 'bmag';
const navigationSupportId = 'support';
const navigationDcaId = 'dca';
const navigationConnectionsId = 'connections';
const navigationSettingsId = 'settings';

const _homeItem = NavigationItemData(
  id: navigationHomeId,
  screenIndex: 0,
  label: 'Tài sản',
  description: 'Số dư, lãi lỗ và tài sản đang giữ',
  icon: Icons.account_balance_wallet_outlined,
  selectedIcon: Icons.account_balance_wallet,
);

const _ordersItem = NavigationItemData(
  id: navigationOrdersId,
  screenIndex: 2,
  label: 'Lệnh',
  description: 'Vị thế, lệnh chờ và lịch sử',
  icon: Icons.receipt_long_outlined,
  selectedIcon: Icons.receipt_long,
);

const _marketItem = NavigationItemData(
  id: navigationMarketId,
  screenIndex: 3,
  label: 'Thị trường',
  description: 'Giá và biến động theo sàn',
  icon: Icons.insights_outlined,
  selectedIcon: Icons.insights,
);

/// Always last in the bar; not part of the user's arrangement.
const navigationToolsItem = NavigationItemData(
  id: navigationToolsId,
  screenIndex: 8,
  label: 'Thêm',
  icon: Icons.grid_view_outlined,
  selectedIcon: Icons.grid_view,
);

/// Every screen the user can arrange, by id.
const navigationScreens = <String, NavigationItemData>{
  navigationHomeId: _homeItem,
  navigationOrdersId: _ordersItem,
  navigationStrategyId: NavigationItemData(
    id: navigationStrategyId,
    screenIndex: 7,
    label: 'Chiến thuật',
    description: 'Theo dõi và quản lý chiến thuật',
    icon: Icons.account_tree_outlined,
    selectedIcon: Icons.account_tree,
  ),
  navigationMarketId: _marketItem,
  navigationBmagId: NavigationItemData(
    id: navigationBmagId,
    screenIndex: 1,
    label: 'BMAG',
    description: 'Fractal theo nguồn giá của sàn',
    icon: Icons.donut_small_outlined,
    selectedIcon: Icons.donut_small,
  ),
  navigationSupportId: NavigationItemData(
    id: navigationSupportId,
    screenIndex: 6,
    label: 'Hỗ trợ / kháng cự',
    barLabel: 'HT / KC',
    description: 'Coin theo dõi riêng theo sàn',
    icon: Icons.stacked_line_chart_outlined,
    selectedIcon: Icons.stacked_line_chart,
  ),
  navigationDcaId: NavigationItemData(
    id: navigationDcaId,
    screenIndex: 9,
    label: 'Mô phỏng DCA',
    barLabel: 'DCA',
    description: 'Thử 5 kịch bản giá với vị thế đang có',
    icon: Icons.query_stats_outlined,
    selectedIcon: Icons.query_stats,
  ),
  navigationConnectionsId: NavigationItemData(
    id: navigationConnectionsId,
    screenIndex: 10,
    label: 'Sàn & tài khoản',
    barLabel: 'Tài khoản',
    description: 'Thêm, đổi hoặc quản lý kết nối',
    icon: Icons.key_outlined,
    selectedIcon: Icons.key,
  ),
  navigationSettingsId: NavigationItemData(
    id: navigationSettingsId,
    screenIndex: 4,
    label: 'Cài đặt',
    description: 'Hiển thị, tiền tệ, múi giờ',
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
  ),
};

/// The bar without stored arrangement and without backend features.
const navigationItems = <NavigationItemData>[
  _homeItem,
  _ordersItem,
  _marketItem,
  navigationToolsItem,
];

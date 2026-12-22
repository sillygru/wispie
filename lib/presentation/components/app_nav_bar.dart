import '../tokens/app_icons.dart';

/// One destination in [AppNavBar].
class AppNavItem {
  final AppIconData icon;
  final AppIconData selectedIcon;
  final String label;

  const AppNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

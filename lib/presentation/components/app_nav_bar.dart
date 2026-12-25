import '../tokens/app_icons.dart';
import 'app_icon.dart';
import 'nav_poses.dart';

/// One destination in [AppNavBar].
class AppNavItem {
  final AppIconData icon;
  final String label;

  /// What the glyph does as its tab opens, and as another one takes over.
  final GlyphPose arrive;
  final GlyphPose leave;

  const AppNavItem({
    required this.icon,
    required this.label,
    this.arrive = NavPoses.pop,
    this.leave = NavPoses.settle,
  });
}

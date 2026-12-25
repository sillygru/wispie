import 'package:flutter/material.dart';

import '../motion/motion.dart';
import '../tokens/app_tokens.dart';
import 'app_chip.dart';

/// Tabs as a scrolling row of pills.
///
/// Driven by a [TabController], so it drops into any `DefaultTabController`
/// layout, follows a swipe between pages and keeps the open tab in view.
class AppSegmentedTabs extends StatefulWidget implements PreferredSizeWidget {
  final TabController controller;
  final List<String> labels;

  const AppSegmentedTabs({
    super.key,
    required this.controller,
    required this.labels,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  State<AppSegmentedTabs> createState() => _AppSegmentedTabsState();
}

class _AppSegmentedTabsState extends State<AppSegmentedTabs> {
  late List<GlobalKey> _keys = _makeKeys();
  int _selected = 0;

  List<GlobalKey> _makeKeys() => [for (final _ in widget.labels) GlobalKey()];

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(AppSegmentedTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.labels.length != widget.labels.length) _keys = _makeKeys();
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.animation?.removeListener(_follow);
      _attach();
    }
  }

  @override
  void dispose() {
    widget.controller.animation?.removeListener(_follow);
    super.dispose();
  }

  void _attach() {
    _selected = widget.controller.index;
    widget.controller.animation?.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  void _follow() {
    final int next = widget.controller.indexIsChanging
        ? widget.controller.index
        : widget.controller.animation!.value.round();
    if (next == _selected || !mounted) return;
    setState(() => _selected = next);
    _reveal();
  }

  void _reveal() {
    if (!mounted || _selected >= _keys.length) return;
    final BuildContext? chip = _keys[_selected].currentContext;
    if (chip == null) return;
    // Only this row may move: ensureVisible would scroll the page as well.
    Scrollable.of(chip).position.ensureVisible(
          chip.findRenderObject()!,
          alignment: 0.5,
          duration: MotionPolicy.read(context).duration(MotionTokens.fast),
          curve: AppTokens.cStandard,
        );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.preferredSize.height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gutter,
          AppTokens.s1,
          AppTokens.gutter,
          AppTokens.s3,
        ),
        child: Row(
          children: [
            for (var i = 0; i < widget.labels.length; i++) ...[
              if (i > 0) const SizedBox(width: AppTokens.s1),
              AppChip(
                key: _keys[i],
                label: widget.labels[i],
                selected: i == _selected,
                onTap: () => widget.controller.animateTo(i),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

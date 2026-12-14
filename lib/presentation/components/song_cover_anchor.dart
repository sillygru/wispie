import 'package:flutter/widgets.dart';

import '../tokens/app_tokens.dart';

/// Connects a song row's cover to the song options menu, so the menu can fly
/// the cover out of the row and back, and hide the row's copy meanwhile.
class SongCoverLink {
  BuildContext? _cover;
  double _radius = AppTokens.rSm;
  bool _disposed = false;
  final ValueNotifier<bool> _hidden = ValueNotifier(false);

  double get radius => _radius;

  /// The cover's on-screen rect, or null once the row is gone.
  Rect? get rect {
    final ctx = _cover;
    if (_disposed || ctx == null || !ctx.mounted) return null;
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void setHidden(bool hidden) {
    if (_disposed) return;
    _hidden.value = hidden;
  }
}

/// Wraps one song row. Any options menu opened from a context below it flies
/// the row's [SongCoverAnchor] into the menu header.
class SongCoverScope extends StatefulWidget {
  const SongCoverScope({super.key, required this.child});

  final Widget child;

  static SongCoverLink? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SongCoverScopeData>()?.link;

  @override
  State<SongCoverScope> createState() => _SongCoverScopeState();
}

class _SongCoverScopeState extends State<SongCoverScope> {
  final SongCoverLink _link = SongCoverLink();

  @override
  void dispose() {
    // The notifier is left to the GC: an open menu may still hold the link.
    _link._disposed = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SongCoverScopeData(link: _link, child: widget.child);
}

class _SongCoverScopeData extends InheritedWidget {
  const _SongCoverScopeData({required this.link, required super.child});

  final SongCoverLink link;

  @override
  bool updateShouldNotify(_SongCoverScopeData oldWidget) =>
      link != oldWidget.link;
}

/// Marks the cover inside a [SongCoverScope] that the menu morphs from.
class SongCoverAnchor extends StatefulWidget {
  const SongCoverAnchor({
    super.key,
    required this.child,
    this.radius = AppTokens.rSm,
  });

  final Widget child;

  /// Corner radius the cover is drawn with in the row, so the morph starts
  /// from the same shape.
  final double radius;

  @override
  State<SongCoverAnchor> createState() => _SongCoverAnchorState();
}

class _SongCoverAnchorState extends State<SongCoverAnchor> {
  SongCoverLink? _link;

  @override
  void dispose() {
    if (_link?._cover == context) _link?._cover = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = SongCoverScope.maybeOf(context);
    if (link != _link && _link?._cover == context) _link?._cover = null;
    _link = link;
    if (link == null) return widget.child;
    link
      .._cover = context
      .._radius = widget.radius;
    return ValueListenableBuilder<bool>(
      valueListenable: link._hidden,
      builder: (context, hidden, child) =>
          Opacity(opacity: hidden ? 0 : 1, child: child),
      child: widget.child,
    );
  }
}

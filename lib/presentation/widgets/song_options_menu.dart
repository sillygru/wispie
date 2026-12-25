import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import '../../l10n/app_localizations.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../components/app_icon.dart';
import '../components/press_highlight.dart';
import '../components/selection_marks.dart';
import '../components/song_actions.dart';
import '../components/song_cover_anchor.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import '../utils/wide_layout.dart';
import 'album_art_image.dart';
import 'audio_visualizer.dart';
import 'duration_display.dart';
import '../components/favorite_heart_button.dart';
import '../components/pressable.dart';

/// Opens the song options popup. When [context] sits inside a
/// [SongCoverScope], the row's cover flies into the popup header and back.
void showSongOptionsMenu(
  BuildContext context,
  WidgetRef ref,
  String songFilename,
  String songTitle, {
  Song? song,
  String? playlistId,
  VoidCallback? onRemoveFromQueue,
}) {
  final reduceMotion = MotionPolicy.isReduced(context);
  final link = reduceMotion ? null : SongCoverScope.maybeOf(context);
  MotionHaptics.light();
  unawaited(
    Navigator.of(context, rootNavigator: true).push(
      _SongMenuRoute(
        label: AppLocalizations.of(context).songMenuTitle,
        reduceMotion: reduceMotion,
        builder: (animation) => _SongMenu(
          animation: animation,
          link: link,
          reduceMotion: reduceMotion,
          parentContext: context,
          songFilename: songFilename,
          songTitle: songTitle,
          song: song,
          playlistId: playlistId,
          onRemoveFromQueue: onRemoveFromQueue,
        ),
      ),
    ),
  );
}

/// A popup route whose close is quicker than its open. The popup animates
/// itself: the cover and the card move on different curves.
class _SongMenuRoute extends PopupRoute<void> {
  _SongMenuRoute({
    required this.label,
    required this.reduceMotion,
    required this.builder,
  });

  final String label;
  final bool reduceMotion;
  final Widget Function(Animation<double> animation) builder;

  @override
  Color get barrierColor =>
      AppTokens.black.withValues(alpha: AppTokens.sheetScrimAlpha);

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => label;

  @override
  Duration get transitionDuration =>
      reduceMotion ? MotionTokens.fast : MotionTokens.slow;

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? MotionTokens.fast : MotionTokens.medium;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      builder(animation);
}

/// Samples a spring settling from 0 to 1, stretched over the route's
/// duration, so the open lands like a released object instead of on a bezier.
class _SpringCurve extends Curve {
  _SpringCurve(SpringDescription spring)
      : _sim = SpringSimulation(
          spring,
          0,
          1,
          0,
          tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
        ) {
    var t = 0.0;
    while (!_sim.isDone(t) && t < 3) {
      t += 1 / 240;
    }
    _settle = t;
  }

  final SpringSimulation _sim;
  late final double _settle;

  @override
  double transformInternal(double t) => _sim.x(t * _settle);
}

final Curve _openCurve = _SpringCurve(
  SpringDescription.withDampingRatio(mass: 1, stiffness: 300, ratio: 0.82),
);

const double _cardWidth = 420;
const double _cardMaxHeight = 720;
const double _coverSize = 84;
const double _circleSize = 58;
const double _rowHeight = 50;
const double _factHeight = 34;
const int _coverCacheWidth = 320;
const int _rowCacheWidth = 140;

enum _Page { root, playlists, info, remove }

class _SongMenu extends ConsumerStatefulWidget {
  const _SongMenu({
    required this.animation,
    required this.link,
    required this.reduceMotion,
    required this.parentContext,
    required this.songFilename,
    required this.songTitle,
    required this.song,
    required this.playlistId,
    required this.onRemoveFromQueue,
  });

  final Animation<double> animation;
  final SongCoverLink? link;
  final bool reduceMotion;
  final BuildContext parentContext;
  final String songFilename;
  final String songTitle;
  final Song? song;
  final String? playlistId;

  /// Set for a song waiting in the queue.
  final VoidCallback? onRemoveFromQueue;

  @override
  ConsumerState<_SongMenu> createState() => _SongMenuState();
}

class _SongMenuState extends ConsumerState<_SongMenu> {
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _cardKey = GlobalKey();
  final GlobalKey _contentKey = GlobalKey();
  final GlobalKey _slotKey = GlobalKey();
  final ScrollController _scroll = ScrollController();
  final _CardAnchor _anchor = _CardAnchor();

  /// Where the cover flies from, and the header slot it lands in, both in
  /// stage coordinates at the card's resting scale.
  Rect? _from;
  Rect? _slot;
  Offset _cardOrigin = Offset.zero;
  bool _measured = false;
  _Page _page = _Page.root;

  /// Playlist order, fixed when first seen so a row does not jump away from
  /// the finger that just toggled it.
  List<String>? _playlistOrder;

  BuildContext get _parent => widget.parentContext;
  String get _filename => widget.songFilename;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measure();
      if (_from != null) widget.link?.setHidden(true);
    });
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    widget.link?.setHidden(false);
    _scroll.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.reverse) {
      // The list may have scrolled, or a page changed the card's height.
      _measure();
      if (_from != null) widget.link?.setHidden(true);
    } else if (status == AnimationStatus.completed) {
      // The flight is over: the header takes the cover back.
      setState(() {});
    } else if (status == AnimationStatus.dismissed) {
      widget.link?.setHidden(false);
    }
  }

  void _measure() {
    final stack = _stackKey.currentContext?.findRenderObject();
    final card = _cardKey.currentContext?.findRenderObject();
    final content = _contentKey.currentContext?.findRenderObject();
    final slot = _slotKey.currentContext?.findRenderObject();
    if (stack is! RenderBox ||
        card is! RenderBox ||
        content is! RenderBox ||
        slot is! RenderBox ||
        !slot.hasSize) {
      return;
    }
    // The card box sits outside its scale transform and the content inside
    // it, so neither offset carries the half-finished scale of this frame.
    final slotInCard = slot.localToGlobal(Offset.zero, ancestor: content);
    final cardInStack = card.localToGlobal(Offset.zero, ancestor: stack);
    final sourceGlobal = widget.link?.rect;
    setState(() {
      _measured = true;
      _slot = (cardInStack + slotInCard) & slot.size;
      // The card grows out of the cover, not out of its own centre.
      _cardOrigin = slotInCard +
          slot.size.center(Offset.zero) -
          content.size.center(Offset.zero);
      _from = sourceGlobal == null
          ? null
          : stack.globalToLocal(sourceGlobal.topLeft) & sourceGlobal.size;
    });
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  /// Closes first, then runs [action] against the page the popup came from.
  void _run(FutureOr<void> Function() action) {
    _close();
    unawaited(Future.sync(action));
  }

  void _go(_Page page) {
    MotionHaptics.selection();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _page = page);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final song =
        ref.watch(songsByFilenameProvider.select((m) => m[_filename])) ??
            widget.song;

    // Built once and handed to the animation, which only moves it.
    final card = RepaintBoundary(
      child: _buildCard(
        context,
        song: song,
        slotVisible: !_flying && (widget.link == null || _measured),
      ),
    );
    return AnimatedBuilder(
      animation: widget.animation,
      child: card,
      builder: (context, card) => _buildStage(context, song: song, card: card!),
    );
  }

  /// The cover is on its way between the row and the header.
  bool get _flying =>
      _from != null &&
      _slot != null &&
      widget.animation.status != AnimationStatus.completed;

  /// Progress of the shared motion: a spring on the way in, a symmetric ease
  /// on the way out so the cover accelerates off the card and settles into
  /// its row.
  double get _progress {
    final raw = widget.animation.value;
    if (widget.reduceMotion) return raw;
    return widget.animation.status == AnimationStatus.reverse
        ? MotionTokens.inOutCurve.transform(raw)
        : _openCurve.transform(raw);
  }

  Widget _buildStage(
    BuildContext context, {
    required Song? song,
    required Widget card,
  }) {
    final animation = widget.animation;
    final forward = animation.status != AnimationStatus.reverse;
    final raw = animation.value;
    final p = _progress;
    final opacity = forward
        ? const Interval(0, 0.3, curve: Curves.easeOut).transform(raw)
        : const Interval(0.4, 1, curve: Curves.easeIn).transform(raw);
    final scale = widget.reduceMotion ? 1.0 : lerpDouble(0.9, 1, p)!;

    return Stack(
      key: _stackKey,
      children: [
        Positioned.fill(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.s2 + 2),
              child: CustomSingleChildLayout(
                delegate: _CardLayout(
                  _anchor,
                  sheet: !WideLayout.isWide(context),
                ),
                child: KeyedSubtree(
                  key: _cardKey,
                  child: Transform.scale(
                    scale: scale,
                    origin: _cardOrigin,
                    child: Opacity(
                      key: _contentKey,
                      opacity: opacity,
                      child: card,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_flying) _buildFlight(song, p, scale),
      ],
    );
  }

  Widget _buildFlight(Song? song, double p, double cardScale) {
    final slot = _slot!;
    // The slot scales with the card around its own centre, so the cover
    // chases where the slot is this frame and meets it exactly at rest.
    final target = Rect.fromCenter(
      center: slot.center,
      width: slot.width * cardScale,
      height: slot.height * cardScale,
    );
    final along = p.clamp(0.0, 1.0);
    final rect = MaterialRectArcTween(begin: _from, end: target).lerp(along);
    // Slightly larger mid-flight.
    final lift = math.sin(math.pi * along);
    final radius = lerpDouble(widget.link!.radius, AppTokens.rMd, along)!;
    final shape = BorderRadius.circular(radius);
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        child: Transform.scale(
          scale: 1 + 0.06 * lift,
          child: ClipRRect(
            borderRadius: shape,
            child: _CoverArt(song: song, size: rect.width),
          ),
        ),
      ),
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required Song? song,
    required bool slotVisible,
  }) {
    void back() => _go(_Page.root);

    final page = switch (_page) {
      _Page.root => _rootPage(context, song),
      _Page.playlists => _playlistsPage(context, song),
      _Page.info => _InfoPage(
          song: song,
          filename: _filename,
          onBack: back,
        ),
      _Page.remove => _removePage(context, song),
    };
    final pageDuration =
        widget.reduceMotion ? MotionTokens.fast : MotionTokens.medium;

    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: context.palette.sheet,
          borderRadius: BorderRadius.circular(AppTokens.rSheet),
        ),
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.all(AppTokens.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              slotKey: _slotKey,
              slotVisible: slotVisible,
              song: song,
              title: song?.title ?? widget.songTitle,
              filename: _filename,
            ),
            Flexible(
              child: SingleChildScrollView(
                controller: _scroll,
                child: AnimatedSize(
                  duration: pageDuration,
                  curve: MotionTokens.emphasized,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: pageDuration,
                    // The leaving page is laid out but sized out of the
                    // stack, so the card resizes toward the arriving page at
                    // once instead of after the old one has gone.
                    layoutBuilder: (current, previous) => Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.topCenter,
                      children: [
                        for (final child in previous)
                          Positioned(top: 0, left: 0, right: 0, child: child),
                        if (current != null) current,
                      ],
                    ),
                    transitionBuilder: (child, animation) => _PageTransition(
                      animation: animation,
                      // Root sits to the left of every sub-page.
                      side: child.key == const ValueKey(_Page.root) ? -1 : 1,
                      reduceMotion: widget.reduceMotion,
                      child: child,
                    ),
                    child: KeyedSubtree(key: ValueKey(_page), child: page),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- root

  Widget _rootPage(BuildContext context, Song? song) {
    final l10n = AppLocalizations.of(context);
    final userData = ref.watch(userDataProvider);
    final isSuggestLess = userData.isSuggestLess(_filename);
    final playlistId = widget.playlistId;
    final onRemoveFromQueue = widget.onRemoveFromQueue;
    final local = song != null && song.isLocal ? song : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (song != null) ...[
              Expanded(child: _playCircle(song)),
              Expanded(
                child: _CircleAction(
                  icon: AppIcons.queuePlayNext,
                  label: l10n.songMenuPlayNext,
                  onTap: () =>
                      _run(() => songActionPlayNext(_parent, ref, song)),
                ),
              ),
              Expanded(
                child: _CircleAction(
                  icon: AppIcons.queue,
                  label: l10n.playerPaneQueue,
                  onTap: () =>
                      _run(() => songActionAddToQueue(_parent, ref, song)),
                ),
              ),
            ],
            Expanded(
              child: _CircleAction(
                icon: AppIcons.playlistAdd,
                label: l10n.songMenuPlaylistTile,
                onTap: () => _go(_Page.playlists),
              ),
            ),
            if (local != null)
              Expanded(
                child: _CircleAction(
                  icon: AppIcons.share,
                  label: l10n.songMenuShare,
                  onTap: () => _run(() => songActionShare(_parent, local)),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.s3),
        if (song != null && song.artist.trim().isNotEmpty)
          _MenuRow(
            icon: AppIcons.person,
            label: l10n.quickActionsGoToArtist,
            detail: song.artist,
            trailing: const _Chevron(),
            onTap: () => _run(() => songActionGoToArtist(_parent, ref, song)),
          ),
        if (song != null && song.album.trim().isNotEmpty)
          _MenuRow(
            icon: AppIcons.album,
            label: l10n.quickActionsGoToAlbum,
            detail: song.album,
            trailing: const _Chevron(),
            onTap: () => _run(() => songActionGoToAlbum(_parent, ref, song)),
          ),
        _MenuRow(
          icon: AppIcons.info,
          label: l10n.songMenuInfo,
          trailing: const _Chevron(),
          onTap: () => _go(_Page.info),
        ),
        if (local != null)
          _MenuRow(
            icon: AppIcons.edit,
            label: l10n.songMenuEditMetadata,
            trailing: const _Chevron(),
            onTap: () => _run(() => songActionEditMetadata(_parent, local)),
          ),
        _MenuRow(
          icon: AppIcons.heartBroken,
          label: isSuggestLess
              ? l10n.songMenuSuggestMore
              : l10n.songMenuSuggestLess,
          onTap: () => _run(() => songActionToggleSuggestLess(
                _parent,
                ref,
                _filename,
                widget.songTitle,
              )),
        ),
        if (song != null && song.isRemote)
          _MenuRow(
            icon: AppIcons.library,
            label: userData.isInRemoteLibrary(_filename)
                ? l10n.onlineLibraryRemove
                : l10n.onlineLibraryAdd,
            onTap: () => songActionToggleRemoteLibrary(_parent, ref, song),
          ),
        if (onRemoveFromQueue != null)
          _MenuRow(
            icon: AppIcons.playlistRemove,
            label: l10n.queueRemoveFromQueueTooltip,
            onTap: () => _run(() async => onRemoveFromQueue()),
          ),
        if (playlistId != null)
          _MenuRow(
            icon: AppIcons.playlistRemove,
            label: l10n.songMenuRemoveFromPlaylist,
            onTap: () => _run(() => songActionRemoveFromPlaylist(
                  _parent,
                  ref,
                  playlistId,
                  _filename,
                  widget.songTitle,
                )),
          ),
        if (local != null)
          _MenuRow(
            icon: AppIcons.delete,
            label: l10n.songMenuRemove,
            color: AppTokens.danger,
            onTap: () => _go(_Page.remove),
          ),
      ],
    );
  }

  /// Plays the song and closes. On the song already playing it pauses instead,
  /// and the menu stays.
  Widget _playCircle(Song song) {
    final l10n = AppLocalizations.of(context);
    return _watchPlayback(
      ref,
      song,
      (isCurrent, playing) => _CircleAction(
        icon: isCurrent && playing ? AppIcons.pauseSolid : AppIcons.playSolid,
        label: isCurrent && playing ? l10n.songListPause : l10n.songListPlay,
        solid: true,
        onTap: () => isCurrent
            ? ref.read(audioPlayerManagerProvider).togglePlayPause()
            : _run(() => songActionPlayNow(_parent, ref, song)),
      ),
    );
  }

  bool _contains(Playlist playlist) =>
      playlist.songs.any((entry) => entry.songFilename == _filename);

  // -------------------------------------------------------------- playlists

  Widget _playlistsPage(BuildContext context, Song? song) {
    final l10n = AppLocalizations.of(context);
    final editable = ref
        .watch(userDataProvider)
        .playlists
        .where((p) => !p.isRecommendation)
        .toList();
    final order = _playlistOrder ??= [
      for (final p in [...editable]..sort((a, b) {
          final byMembership = (_contains(b) ? 1 : 0) - (_contains(a) ? 1 : 0);
          return byMembership != 0
              ? byMembership
              : b.updatedAt.compareTo(a.updatedAt);
        }))
        p.id,
    ];
    final byId = {for (final p in editable) p.id: p};
    final ordered = [
      for (final id in order)
        if (byId[id] != null) byId[id]!,
      for (final p in editable)
        if (!order.contains(p.id)) p,
    ];

    void toggle(Playlist playlist) {
      MotionHaptics.selection();
      final notifier = ref.read(userDataProvider.notifier);
      if (_contains(playlist)) {
        unawaited(notifier.removeSongFromPlaylist(playlist.id, _filename));
      } else {
        unawaited(
          notifier.addSongToPlaylist(playlist.id, _filename, remoteSong: song),
        );
      }
    }

    return _SubPage(
      title: l10n.songMenuAddToPlaylist,
      onBack: () => _go(_Page.root),
      children: [
        _MenuRow(
          icon: AppIcons.add,
          label: l10n.songMenuAddToNewPlaylist,
          onTap: () => _run(() => songActionAddToNewPlaylist(
                _parent,
                ref,
                _filename,
                song: song,
              )),
        ),
        for (final playlist in ordered)
          _MenuRow(
            icon: AppIcons.playlist,
            label: playlist.name,
            selected: _contains(playlist),
            trailing: SelectionCheck(selected: _contains(playlist), size: 22),
            onTap: () => toggle(playlist),
          ),
      ],
    );
  }

  // ----------------------------------------------------------------- remove

  Widget _removePage(BuildContext context, Song? song) {
    final l10n = AppLocalizations.of(context);
    if (song == null) return const SizedBox.shrink();
    return _SubPage(
      title: l10n.songMenuRemoveTitle,
      onBack: () => _go(_Page.root),
      children: [
        const SizedBox(height: AppTokens.s1),
        _RemoveChoice(
          icon: AppIcons.visibilityOff,
          label: l10n.songMenuHide,
          detail: l10n.songMenuHideDetail,
          onTap: () => _run(() => songActionHide(_parent, ref, song)),
        ),
        const SizedBox(height: AppTokens.s2),
        _RemoveChoice(
          icon: AppIcons.delete,
          label: l10n.songMenuDeleteFile,
          detail: l10n.songMenuDeleteFileDetail,
          danger: true,
          onTap: () => _run(() => songActionDelete(_parent, ref, song)),
        ),
        const SizedBox(height: AppTokens.s3),
        FilledButton(
          onPressed: () => _go(_Page.root),
          child: Text(l10n.songMenuKeep),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- motion

/// Holds the card's top once it is first laid out, so a taller or shorter
/// page grows and shrinks the card below the header instead of moving it.
class _CardAnchor {
  double? top;
}

class _CardLayout extends SingleChildLayoutDelegate {
  _CardLayout(this.anchor, {required this.sheet});

  final _CardAnchor anchor;

  /// Sits at the bottom like a sheet. Wide windows centre the card instead.
  final bool sheet;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(constraints.maxWidth, _cardWidth),
        maxHeight: math.min(constraints.maxHeight, _cardMaxHeight),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final top =
        anchor.top ??= (size.height - childSize.height) / (sheet ? 1 : 2);
    // Only pushed up when a page would run off the bottom.
    final y = math.max(0.0, math.min(top, size.height - childSize.height));
    return Offset((size.width - childSize.width) / 2, y);
  }

  @override
  bool shouldRelayout(_CardLayout oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.sheet != sheet;
}

/// Shared-axis move between pages. The leaving page slides toward its side
/// and is gone within the first third, so the two never read on top of each
/// other.
class _PageTransition extends StatelessWidget {
  const _PageTransition({
    required this.animation,
    required this.side,
    required this.reduceMotion,
    required this.child,
  });

  final Animation<double> animation;
  final double side;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final v = animation.value;
        final leaving = animation.status == AnimationStatus.reverse ||
            animation.status == AnimationStatus.dismissed;
        if (reduceMotion) {
          return Opacity(opacity: leaving ? 0 : v, child: child);
        }
        final double dx;
        final double opacity;
        if (leaving) {
          final out = 1 - v;
          dx = side * AppTokens.s6 * MotionTokens.standardCurve.transform(out);
          opacity = 1 - const Interval(0, 0.35).transform(out);
        } else {
          dx = side *
              AppTokens.s6 *
              (1 - MotionTokens.emphasizedDecel.transform(v));
          opacity = const Interval(0.2, 0.7).transform(v);
        }
        return IgnorePointer(
          ignoring: leaving,
          child: Opacity(
            opacity: opacity,
            child: Transform.translate(offset: Offset(dx, 0), child: child),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- structure

/// A page reached from the root: a back row with its title, then its rows.
class _SubPage extends StatelessWidget {
  const _SubPage({
    required this.title,
    required this.onBack,
    required this.children,
  });

  final String title;
  final VoidCallback onBack;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppTokens.s1),
        Semantics(
          button: true,
          label: l10n.actionBack,
          child: PressHighlight(
            onTap: onBack,
            child: SizedBox(
              height: _rowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
                child: Row(
                  children: [
                    const AppIcon(
                      AppIcons.arrowBack,
                      size: AppTokens.iconMd,
                    ),
                    const SizedBox(width: AppTokens.s3),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.rowTitle(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ...children,
      ],
    );
  }
}

/// One of the actions on top: a circle with its name under it.
class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.solid = false,
  });

  final AppIconData icon;
  final String label;
  final VoidCallback onTap;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: _circleSize,
              height: _circleSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: solid ? palette.ink : AppTokens.surface(2),
              ),
              child: AppIcon(
                icon,
                size: _circleSize * 0.42,
                color: solid ? palette.onInk : palette.ink,
              ),
            ),
            const SizedBox(height: AppTokens.s2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              textScaler:
                  MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
              style: AppTokens.meta(context).copyWith(
                fontWeight: FontWeight.w600,
                color: solid ? AppTokens.fgPrimary : AppTokens.fgSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the two ways to remove a song, with what it means for the file.
class _RemoveChoice extends StatelessWidget {
  const _RemoveChoice({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.danger = false,
  });

  final AppIconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color color = danger ? AppTokens.danger : AppTokens.fgPrimary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.tile,
        borderRadius: AppTokens.brMd,
      ),
      child: PressHighlight(
        onTap: onTap,
        borderRadius: AppTokens.brMd,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s4,
            vertical: AppTokens.s3,
          ),
          child: Row(
            children: [
              AppIcon(icon, size: AppTokens.iconMd, color: color),
              const SizedBox(width: AppTokens.s4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppTokens.rowTitle(context).copyWith(color: color),
                    ),
                    const SizedBox(height: 2),
                    Text(detail, style: AppTokens.rowSubtitle(context)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.label,
    required this.onTap,
    this.icon,
    this.detail,
    this.color = AppTokens.fgPrimary,
    this.trailing,
    this.selected = false,
  });

  final AppIconData? icon;
  final String label;

  /// Quiet text at the end, such as the artist the row leads to.
  final String? detail;
  final VoidCallback onTap;
  final Color color;
  final Widget? trailing;
  final bool selected;

  /// Widest a label gets beside a [detail].
  static const double _labelMaxWidth = 190;

  @override
  Widget build(BuildContext context) {
    final Widget text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTokens.rowTitle(context).copyWith(
        color: color,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: PressHighlight(
        onTap: onTap,
        child: SizedBox(
          height: _rowHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
            child: Row(
              children: [
                if (icon != null) ...[
                  AppIcon(
                    icon!,
                    size: AppTokens.iconMd,
                    color: color,
                  ),
                  const SizedBox(width: AppTokens.s4),
                ],
                // The label keeps its own width so the detail can run to the
                // far edge; two flexible halves would leave it mid-row.
                if (detail == null)
                  Expanded(child: text)
                else ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _labelMaxWidth),
                    child: text,
                  ),
                  const SizedBox(width: AppTokens.s4),
                  Expanded(
                    child: Text(
                      detail!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AppTokens.rowSubtitle(context),
                    ),
                  ),
                ],
                if (trailing != null) ...[
                  const SizedBox(width: AppTokens.s2),
                  trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) => const AppIcon(
        AppIcons.chevronRight,
        size: AppTokens.iconSm,
        color: AppTokens.fgTertiary,
      );
}

// ------------------------------------------------------------------- header

class _Header extends StatelessWidget {
  const _Header({
    required this.slotKey,
    required this.slotVisible,
    required this.song,
    required this.title,
    required this.filename,
  });

  final GlobalKey slotKey;
  final bool slotVisible;
  final Song? song;
  final String title;
  final String filename;

  @override
  Widget build(BuildContext context) {
    final song = this.song;
    final epoch = song?.songDateEpochSec;
    final year = epoch == null || epoch <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round()).year;
    final duration = song?.duration;
    final meta = [
      if (year != null) '$year',
      if (duration != null && duration.inSeconds > 0)
        DurationFormatter.format(duration),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s5 - AppTokens.s1),
      child: Row(
        children: [
          SizedBox(
            key: slotKey,
            width: _coverSize,
            height: _coverSize,
            child: Opacity(
              opacity: slotVisible ? 1 : 0,
              child: ClipRRect(
                borderRadius: AppTokens.brMd,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _CoverArt(song: song, size: _coverSize),
                    if (song != null) _NowPlayingOverlay(song: song),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: AppTokens.s4),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.paneTitle(context).copyWith(height: 1.15),
                ),
                if (song != null && song.artist.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.rowSubtitle(context),
                  ),
                ],
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.meta(context).copyWith(
                      color: AppTokens.fgSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          FavoriteHeartButton(
            filename: filename,
            title: title,
            song: song,
            solid: true,
            accent: AppTokens.blush,
            inactiveColor: AppTokens.fgSecondary,
          ),
        ],
      ),
    );
  }
}

/// Cover art that paints the row's cached rendition first, so the flight
/// never starts on an empty frame while the sharper one decodes.
class _CoverArt extends StatelessWidget {
  const _CoverArt({required this.song, required this.size});

  final Song? song;
  final double size;

  @override
  Widget build(BuildContext context) {
    final song = this.song;
    if (song == null) {
      return ColoredBox(
        color: AppTokens.surface(2),
        child: const Center(
          child: AppIcon(
            AppIcons.musicNote,
            size: AppTokens.iconLg,
            color: AppTokens.fgTertiary,
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final cache in const [_rowCacheWidth, _coverCacheWidth])
          AlbumArtImage(
            url: song.coverUrl ?? '',
            filename: song.filename,
            width: size,
            height: size,
            memCacheWidth: cache,
          ),
      ],
    );
  }
}

/// Live state of the player for [song]: whether it is the current track, and
/// whether it is sounding.
Widget _watchPlayback(
  WidgetRef ref,
  Song song,
  Widget Function(bool isCurrent, bool playing) builder,
) {
  final manager = ref.watch(audioPlayerManagerProvider);
  return ValueListenableBuilder<Song?>(
    valueListenable: manager.currentSongNotifier,
    builder: (context, current, _) {
      if (current?.filename != song.filename) return builder(false, false);
      return StreamBuilder<PlayerState>(
        stream: manager.player.playerStateStream,
        initialData: manager.player.playerState,
        builder: (context, snapshot) =>
            builder(true, snapshot.data?.playing ?? false),
      );
    },
  );
}

class _NowPlayingOverlay extends ConsumerWidget {
  const _NowPlayingOverlay({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.visualizerMode));
    return _watchPlayback(
      ref,
      song,
      (isCurrent, playing) => isCurrent
          ? PlayingVisualizerOverlay(
              playing: playing,
              mode: mode,
              size: 20,
              radius: AppTokens.brMd,
            )
          : const SizedBox.shrink(),
    );
  }
}

// --------------------------------------------------------------------- info

class _InfoPage extends ConsumerWidget {
  const _InfoPage({
    required this.song,
    required this.filename,
    required this.onBack,
  });

  final Song? song;
  final String filename;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final song = this.song;
    final affinity = ref.watch(
      songAffinitiesProvider.select((value) => value.value?[filename]),
    );
    final library = ref.watch(songsProvider.select((value) => value.value));

    final plays = math.max(song?.playCount ?? 0, affinity?.playCount ?? 0);
    int? rank;
    if (plays > 0 && library != null && song?.isLocal == true) {
      rank = 1 + library.where((s) => s.playCount > plays).length;
    }

    String percent(double? v) => v == null || plays == 0
        ? '-'
        : l10n.songMenuPercent((v * 100).round().clamp(0, 100));

    final materialL10n = MaterialLocalizations.of(context);
    final added = song?.createdEpochSec;
    final genres = song?.genres?.where((g) => g.trim().isNotEmpty).toList();
    final folder =
        song != null && song.isLocal ? p.basename(p.dirname(song.url)) : null;
    final ext = song != null && song.isLocal
        ? p.extension(song.filename).replaceFirst('.', '').toUpperCase()
        : null;

    final facts = <(String, String)>[
      if (added != null && added > 0)
        (
          l10n.songMenuFactAdded,
          materialL10n.formatMediumDate(
            DateTime.fromMillisecondsSinceEpoch((added * 1000).round()),
          ),
        ),
      if (genres != null && genres.isNotEmpty)
        (l10n.songMenuFactGenre, genres.join(', ')),
      if (song != null)
        (
          l10n.songMenuFactLyrics,
          song.hasLyrics ? l10n.songMenuFactYes : l10n.songMenuFactNo,
        ),
      if (ext != null && ext.isNotEmpty) (l10n.songMenuFactFormat, ext),
      if (folder != null && folder.isNotEmpty && folder != '.')
        (l10n.songMenuFactFolder, folder),
    ];

    final stats = <(String, String, Color)>[
      ('$plays', l10n.songMenuStatPlays, AppTokens.blush),
      (
        rank == null ? '-' : l10n.songMenuRank(rank),
        l10n.songMenuStatRank,
        AppTokens.fgPrimary,
      ),
      (
        _lastPlayedLabel(l10n, affinity?.lastPlayedAt),
        l10n.songMenuStatLastPlayed,
        AppTokens.fgPrimary,
      ),
      (
        percent(affinity?.affinity),
        l10n.songMenuTasteMatch,
        AppTokens.fgPrimary,
      ),
      (
        percent(affinity?.completionRate),
        l10n.songMenuStatCompletion,
        AppTokens.fgPrimary,
      ),
      (
        percent(affinity?.skipRate),
        l10n.songMenuStatSkips,
        AppTokens.fgPrimary,
      ),
    ];

    return _SubPage(
      title: l10n.songMenuInfo,
      onBack: onBack,
      children: [
        for (var row = 0; row < stats.length; row += 3)
          Padding(
            padding: const EdgeInsets.only(top: AppTokens.s2),
            child: Row(
              spacing: AppTokens.s2,
              children: [
                for (final (value, label, color) in stats.skip(row).take(3))
                  Expanded(
                    child: _StatTile(value: value, label: label, color: color),
                  ),
              ],
            ),
          ),
        const SizedBox(height: AppTokens.s3),
        for (final (label, value) in facts)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _factHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
              child: Row(
                children: [
                  Text(label, style: AppTokens.rowSubtitle(context)),
                  const SizedBox(width: AppTokens.s4),
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AppTokens.rowSubtitle(context).copyWith(
                        color: AppTokens.fgPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static String _lastPlayedLabel(AppLocalizations l10n, double? epochSec) {
    if (epochSec == null || epochSec <= 0) return l10n.songMenuNever;
    final then = DateTime.fromMillisecondsSinceEpoch((epochSec * 1000).round());
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(then.year, then.month, then.day))
        .inDays;
    return days <= 0 ? l10n.songMenuToday : l10n.songMenuDaysAgo(days);
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.s3),
      decoration: BoxDecoration(
        color: context.palette.tile,
        borderRadius: AppTokens.brMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: AppTokens.stat(context).copyWith(color: color),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                AppTokens.meta(context).copyWith(color: AppTokens.fgSecondary),
          ),
        ],
      ),
    );
  }
}

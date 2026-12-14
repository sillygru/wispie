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
import '../../services/color_extraction_service.dart';
import '../components/app_icon.dart';
import '../components/press_highlight.dart';
import '../components/pressable.dart';
import '../components/song_actions.dart';
import '../components/song_cover_anchor.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'album_art_image.dart';
import 'audio_visualizer.dart';
import 'duration_display.dart';

/// Opens the song options popup. When [context] sits inside a
/// [SongCoverScope], the row's cover flies into the popup header and back.
void showSongOptionsMenu(
  BuildContext context,
  WidgetRef ref,
  String songFilename,
  String songTitle, {
  Song? song,
  String? playlistId,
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
      Colors.black.withValues(alpha: AppTokens.popupScrimAlpha);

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

const double _cardWidth = 340;
const double _cardMaxHeight = 640;
const double _coverSize = 64;
const double _playSize = 44;
const double _buttonHeight = 52;
const double _rowHeight = 48;
const double _factLabelWidth = 88;
const int _coverCacheWidth = 320;
const int _rowCacheWidth = 140;

enum _Page { root, playlists, info, more }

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
  });

  final Animation<double> animation;
  final SongCoverLink? link;
  final bool reduceMotion;
  final BuildContext parentContext;
  final String songFilename;
  final String songTitle;
  final Song? song;
  final String? playlistId;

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
  Color? _coverAccent;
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
    unawaited(_loadAccent());
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    widget.link?.setHidden(false);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadAccent() async {
    final cover =
        (ref.read(songsByFilenameProvider)[_filename] ?? widget.song)?.coverUrl;
    final palette = await ColorExtractionService.extractPaletteForCover(cover);
    if (!mounted || palette == null || palette.isNeutral) return;
    setState(() => _coverAccent = palette.accent);
  }

  void _onStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.reverse) {
      // The list may have scrolled, or a page changed the card's height.
      _measure();
      if (_from != null) widget.link?.setHidden(true);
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
    final appAccent = AppTokens.accentOf(context, ref);

    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: _coverAccent ?? appAccent),
      duration: MotionTokens.slow,
      curve: MotionTokens.standardCurve,
      builder: (context, accent, _) => AnimatedBuilder(
        animation: widget.animation,
        builder: (context, _) =>
            _buildStage(context, accent: accent ?? appAccent, song: song),
      ),
    );
  }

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
    required Color accent,
    required Song? song,
  }) {
    final animation = widget.animation;
    final forward = animation.status != AnimationStatus.reverse;
    final raw = animation.value;
    final p = _progress;
    final flying = _from != null &&
        _slot != null &&
        animation.status != AnimationStatus.completed;
    // Hidden until measured, so the header never flashes before the flight.
    final slotVisible = !flying && (widget.link == null || _measured);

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
              padding: const EdgeInsets.all(AppTokens.s4),
              child: CustomSingleChildLayout(
                delegate: _CardLayout(_anchor),
                child: KeyedSubtree(
                  key: _cardKey,
                  child: Transform.scale(
                    scale: scale,
                    origin: _cardOrigin,
                    child: Opacity(
                      key: _contentKey,
                      opacity: opacity,
                      child: _buildCard(
                        context,
                        accent: accent,
                        song: song,
                        slotVisible: slotVisible,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (flying) _buildFlight(song, p, scale),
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
    // Lifted off the row mid-flight: slightly larger and casting a shadow,
    // flat again at both ends where it meets a surface.
    final lift = math.sin(math.pi * along);
    final radius = lerpDouble(widget.link!.radius, AppTokens.rSm, along)!;
    final shape = BorderRadius.circular(radius);
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        child: Transform.scale(
          scale: 1 + 0.06 * lift,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              boxShadow: BoxShadow.lerpList(
                null,
                AppTokens.shadowFloating,
                lift,
              ),
            ),
            child: ClipRRect(
              borderRadius: shape,
              child: _CoverArt(song: song, size: rect.width),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required Color accent,
    required Song? song,
    required bool slotVisible,
  }) {
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    // Opaque on purpose: a translucent card smears the list behind it.
    final fill = Color.alphaBlend(
      accent.withValues(alpha: AppTokens.popupTintAlpha),
      Color.alphaBlend(
        Colors.black.withValues(alpha: AppTokens.popupScrimAlpha),
        canvas,
      ),
    );
    final wash = accent.withValues(alpha: AppTokens.popupTileAlpha);
    void back() => _go(_Page.root);

    final page = switch (_page) {
      _Page.root => _rootPage(context, song, accent, wash),
      _Page.playlists => _playlistsPage(context, song, accent),
      _Page.info => _InfoPage(
          song: song,
          filename: _filename,
          accent: accent,
          onBack: back,
        ),
      _Page.more => _morePage(context, song),
    };
    final pageDuration =
        widget.reduceMotion ? MotionTokens.fast : MotionTokens.medium;

    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: AppTokens.brLg,
          boxShadow: AppTokens.shadowFloating,
        ),
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.all(AppTokens.s2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              slotKey: _slotKey,
              slotVisible: slotVisible,
              song: song,
              title: song?.title ?? widget.songTitle,
              accent: accent,
              wash: wash,
              parentContext: _parent,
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
                    transitionBuilder: (child, animation) => _MenuMotion(
                      open: widget.animation,
                      page: animation,
                      reduceMotion: widget.reduceMotion,
                      child: _PageTransition(
                        animation: animation,
                        // Root sits to the left of every sub-page.
                        side: child.key == const ValueKey(_Page.root) ? -1 : 1,
                        reduceMotion: widget.reduceMotion,
                        child: child,
                      ),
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

  Widget _stagger(int index, Widget child) =>
      _Cascade(index: index, child: child);

  Widget _rootPage(
    BuildContext context,
    Song? song,
    Color accent,
    Color wash,
  ) {
    final l10n = AppLocalizations.of(context);
    final userData = ref.watch(userDataProvider);
    final isFavorite = userData.isFavorite(_filename);
    final memberships = userData.playlists
        .where((p) => !p.isRecommendation && _contains(p))
        .length;
    final playlistId = widget.playlistId;
    var i = 0;

    final rows = <Widget>[
      _MenuRow(
        icon: AppIcons.favorite,
        label:
            isFavorite ? l10n.songMenuRemoveFavorite : l10n.songMenuAddFavorite,
        iconColor: isFavorite ? AppTokens.danger : accent,
        emphasized: isFavorite,
        // Stays open: the heart turning red is the confirmation.
        onTap: () {
          MotionHaptics.medium();
          songActionToggleFavorite(
            _parent,
            ref,
            _filename,
            widget.songTitle,
            song: song,
            showFeedback: false,
          );
        },
      ),
      _MenuRow(
        icon: AppIcons.playlistAdd,
        label: l10n.songMenuAddToPlaylist,
        iconColor: accent,
        trailing: _Trailing(count: memberships, accent: accent),
        onTap: () => _go(_Page.playlists),
      ),
      if (song != null && song.isRemote)
        _MenuRow(
          icon: AppIcons.libraryAdd,
          label: userData.isInRemoteLibrary(_filename)
              ? l10n.onlineLibraryRemove
              : l10n.onlineLibraryAdd,
          iconColor: accent,
          onTap: () => songActionToggleRemoteLibrary(_parent, ref, song),
        ),
      if (song != null && song.artist.trim().isNotEmpty)
        _MenuRow(
          icon: AppIcons.person,
          label: l10n.quickActionsGoToArtist,
          iconColor: accent,
          onTap: () => _run(() => songActionGoToArtist(_parent, ref, song)),
        ),
      if (song != null && song.album.trim().isNotEmpty)
        _MenuRow(
          icon: AppIcons.album,
          label: l10n.quickActionsGoToAlbum,
          iconColor: accent,
          onTap: () => _run(() => songActionGoToAlbum(_parent, ref, song)),
        ),
      if (song != null && song.isLocal)
        _MenuRow(
          icon: AppIcons.share,
          label: l10n.songMenuShare,
          iconColor: accent,
          onTap: () => _run(() => songActionShare(_parent, song)),
        ),
      if (playlistId != null)
        _MenuRow(
          icon: AppIcons.playlistRemove,
          label: l10n.songMenuRemoveFromPlaylist,
          iconColor: AppTokens.danger,
          labelColor: AppTokens.danger,
          onTap: () => _run(() => songActionRemoveFromPlaylist(
                _parent,
                ref,
                playlistId,
                _filename,
                widget.songTitle,
              )),
        ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (song != null)
          _stagger(
            i++,
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s2),
              child: Row(
                children: [
                  Expanded(
                    child: _BlockButton(
                      icon: AppIcons.queuePlayNext,
                      label: l10n.songMenuPlayNext,
                      color: accent,
                      foreground: AppTokens.onAccent(accent),
                      onTap: () =>
                          _run(() => songActionPlayNext(_parent, ref, song)),
                    ),
                  ),
                  const SizedBox(width: AppTokens.s2),
                  Expanded(
                    child: _BlockButton(
                      icon: AppIcons.queue,
                      label: l10n.songMenuAddToQueue,
                      color: wash,
                      foreground: AppTokens.fgPrimary,
                      onTap: () =>
                          _run(() => songActionAddToQueue(_parent, ref, song)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppTokens.s1),
        for (final row in rows) _stagger(i++, row),
        const SizedBox(height: AppTokens.s1),
        _stagger(
          i++,
          Row(
            children: [
              Expanded(
                child: _BlockButton(
                  icon: AppIcons.info,
                  label: l10n.songMenuInfo,
                  color: AppTokens.surface(1),
                  foreground: AppTokens.fgSecondary,
                  compact: true,
                  onTap: () => _go(_Page.info),
                ),
              ),
              const SizedBox(width: AppTokens.s2),
              Expanded(
                child: _BlockButton(
                  icon: AppIcons.more,
                  label: l10n.songMenuMore,
                  color: AppTokens.surface(1),
                  foreground: AppTokens.fgSecondary,
                  compact: true,
                  onTap: () => _go(_Page.more),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  bool _contains(Playlist playlist) =>
      playlist.songs.any((entry) => entry.songFilename == _filename);

  // -------------------------------------------------------------- playlists

  Widget _playlistsPage(BuildContext context, Song? song, Color accent) {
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
          iconColor: accent,
          labelColor: accent,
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
            trailing: _Check(checked: _contains(playlist), accent: accent),
            onTap: () => toggle(playlist),
          ),
      ],
    );
  }

  // ------------------------------------------------------------------- more

  Widget _morePage(BuildContext context, Song? song) {
    final l10n = AppLocalizations.of(context);
    final isSuggestLess = ref.watch(
      userDataProvider.select((d) => d.isSuggestLess(_filename)),
    );
    final local = song != null && song.isLocal ? song : null;

    return _SubPage(
      title: l10n.songMenuMore,
      onBack: () => _go(_Page.root),
      children: [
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
        if (local != null) ...[
          _MenuRow(
            icon: AppIcons.edit,
            label: l10n.songMenuEditMetadata,
            onTap: () => _run(() => songActionEditMetadata(_parent, local)),
          ),
          _MenuRow(
            icon: AppIcons.imageSearch,
            label: l10n.songMenuFetchCover,
            onTap: () =>
                _run(() => songActionFetchMissingCover(_parent, ref, local)),
          ),
          _MenuRow(
            icon: AppIcons.folderMove,
            label: l10n.songMenuMoveToFolder,
            onTap: () =>
                _run(() => songActionMoveToFolder(_parent, ref, local)),
          ),
          const SizedBox(height: AppTokens.s2),
          _MenuRow(
            icon: AppIcons.visibilityOff,
            label: l10n.songMenuRemoveFromLibrary,
            iconColor: AppTokens.danger,
            labelColor: AppTokens.danger,
            onTap: () => _run(() => songActionHide(_parent, ref, local)),
          ),
          _MenuRow(
            icon: AppIcons.delete,
            label: l10n.actionDeletePermanently,
            iconColor: AppTokens.danger,
            labelColor: AppTokens.danger,
            onTap: () => _run(() async {
              if (!_parent.mounted) return;
              await songActionDelete(_parent, ref, local);
            }),
          ),
        ],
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
  _CardLayout(this.anchor);

  final _CardAnchor anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(constraints.maxWidth, _cardWidth),
        maxHeight: math.min(constraints.maxHeight, _cardMaxHeight),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final top = anchor.top ??= (size.height - childSize.height) / 2;
    // Only pushed up when a page would run off the bottom.
    final y = math.max(0.0, math.min(top, size.height - childSize.height));
    return Offset((size.width - childSize.width) / 2, y);
  }

  @override
  bool shouldRelayout(_CardLayout oldDelegate) => oldDelegate.anchor != anchor;
}

/// The animations a row inside a page answers to: the popup opening, and
/// its page arriving.
class _MenuMotion extends InheritedWidget {
  const _MenuMotion({
    required this.open,
    required this.page,
    required this.reduceMotion,
    required super.child,
  });

  final Animation<double> open;
  final Animation<double> page;
  final bool reduceMotion;

  static _MenuMotion? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MenuMotion>();

  @override
  bool updateShouldNotify(_MenuMotion oldWidget) =>
      open != oldWidget.open ||
      page != oldWidget.page ||
      reduceMotion != oldWidget.reduceMotion;
}

/// Shared-axis move between pages. The leaving page slides toward its side
/// and is gone within the first third, so the two never read on top of each
/// other; the arriving page slides in and its rows fade in after it.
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
          opacity = 1;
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

/// One row of a page, settling in after the rows above it, both when the
/// popup opens and when its page arrives.
class _Cascade extends StatelessWidget {
  const _Cascade({required this.index, required this.child});

  final int index;
  final Widget child;

  static double _step(Animation<double> a, double start) {
    if (a.status == AnimationStatus.reverse) return 1;
    return Interval(
      start,
      math.min(start + 0.45, 1),
      curve: MotionTokens.standardCurve,
    ).transform(a.value);
  }

  @override
  Widget build(BuildContext context) {
    final motion = _MenuMotion.maybeOf(context);
    if (motion == null || motion.reduceMotion) return child;
    return AnimatedBuilder(
      animation: Listenable.merge([motion.open, motion.page]),
      child: child,
      builder: (context, child) {
        final v = math.min(
          _step(motion.open, math.min(0.12 + index * 0.035, 0.5)),
          _step(motion.page, math.min(0.25 + index * 0.04, 0.55)),
        );
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * AppTokens.s3),
            child: child,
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
        _Cascade(
          index: 0,
          child: Semantics(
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
                        color: AppTokens.fgSecondary,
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
        ),
        for (var i = 0; i < children.length; i++)
          _Cascade(index: i + 1, child: children[i]),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
    this.labelColor,
    this.trailing,
    this.emphasized = false,
    this.selected = false,
  });

  final AppIconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? labelColor;
  final Widget? trailing;
  final bool emphasized;
  final bool selected;

  @override
  Widget build(BuildContext context) {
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
                AnimatedSwitcher(
                  duration: MotionTokens.fast,
                  switchInCurve: MotionTokens.popCurve,
                  transitionBuilder: (child, animation) =>
                      ScaleTransition(scale: animation, child: child),
                  child: AppIcon(
                    icon,
                    key: ValueKey(emphasized),
                    size: AppTokens.iconMd,
                    color: iconColor ?? AppTokens.fgSecondary,
                    strokeWidth:
                        emphasized ? AppTokens.iconStrokeEmphasis : null,
                  ),
                ),
                const SizedBox(width: AppTokens.s3),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.rowTitle(context).copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: labelColor ?? AppTokens.fgPrimary,
                    ),
                  ),
                ),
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

/// How many playlists hold the song, then a chevron into the picker.
class _Trailing extends StatelessWidget {
  const _Trailing({required this.count, required this.accent});

  final int count;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (count > 0)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.s2,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: AppTokens.popupTileAlpha),
              borderRadius: AppTokens.brPill,
            ),
            child: Text(
              '$count',
              style: AppTokens.meta(context).copyWith(
                color: AppTokens.fgPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(width: AppTokens.s1),
        const AppIcon(
          AppIcons.chevronRight,
          size: AppTokens.iconSm,
          color: AppTokens.fgTertiary,
        ),
      ],
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.checked, required this.accent});

  final bool checked;
  final Color accent;

  static const double _size = 22;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: MotionTokens.fast,
      curve: MotionTokens.standardCurve,
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: checked ? accent : AppTokens.surface(2),
        shape: BoxShape.circle,
      ),
      child: checked
          ? AppIcon(
              AppIcons.tick,
              size: AppTokens.iconSm - AppTokens.s1,
              color: AppTokens.onAccent(accent),
              strokeWidth: AppTokens.iconStrokeEmphasis,
            )
          : null,
    );
  }
}

/// A solid block of colour with an icon and a label, side by side.
class _BlockButton extends StatelessWidget {
  const _BlockButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.foreground,
    required this.onTap,
    this.compact = false,
  });

  final AppIconData icon;
  final String label;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = compact
        ? AppTokens.rowSubtitle(context)
        : AppTokens.rowTitle(context).copyWith(fontSize: 15);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: compact ? _rowHeight - AppTokens.s1 : _buttonHeight,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
          decoration: BoxDecoration(
            color: color,
            borderRadius: AppTokens.brMd,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(
                icon,
                size: compact ? AppTokens.iconSm : AppTokens.iconMd,
                color: foreground,
              ),
              const SizedBox(width: AppTokens.s2),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- header

class _Header extends StatelessWidget {
  const _Header({
    required this.slotKey,
    required this.slotVisible,
    required this.song,
    required this.title,
    required this.accent,
    required this.wash,
    required this.parentContext,
  });

  final GlobalKey slotKey;
  final bool slotVisible;
  final Song? song;
  final String title;
  final Color accent;
  final Color wash;
  final BuildContext parentContext;

  @override
  Widget build(BuildContext context) {
    final song = this.song;
    final epoch = song?.songDateEpochSec;
    final year = epoch == null || epoch <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round()).year;
    final duration = song?.duration;
    final album = song?.album.trim() ?? '';
    final meta = [
      if (album.isNotEmpty) album,
      if (year != null) '$year',
      if (duration != null && duration.inSeconds > 0)
        DurationFormatter.format(duration),
    ];

    return Container(
      padding: const EdgeInsets.all(AppTokens.s3),
      decoration: BoxDecoration(color: wash, borderRadius: AppTokens.brMd),
      child: Row(
        children: [
          SizedBox(
            key: slotKey,
            width: _coverSize,
            height: _coverSize,
            child: Opacity(
              opacity: slotVisible ? 1 : 0,
              child: ClipRRect(
                borderRadius: AppTokens.brSm,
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
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.rowTitle(context).copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                if (song != null && song.artist.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.rowSubtitle(context).copyWith(
                      color: AppTokens.fgPrimary,
                      fontSize: 14,
                    ),
                  ),
                ],
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta.join(' · '),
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
          if (song != null) ...[
            const SizedBox(width: AppTokens.s2),
            _PlayButton(
              song: song,
              accent: accent,
              parentContext: parentContext,
            ),
          ],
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
              radius: AppTokens.brSm,
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Starts the song, or pauses and resumes it once it is the current track.
/// The popup stays open so the cover can show it playing.
class _PlayButton extends ConsumerWidget {
  const _PlayButton({
    required this.song,
    required this.accent,
    required this.parentContext,
  });

  final Song song;
  final Color accent;
  final BuildContext parentContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return _watchPlayback(ref, song, (isCurrent, playing) {
      final label = !isCurrent
          ? l10n.songMenuCoverPlay
          : playing
              ? l10n.songMenuCoverPause
              : l10n.songMenuCoverResume;
      return Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          haptic: PressHaptic.medium,
          onTap: () {
            if (isCurrent) {
              ref.read(audioPlayerManagerProvider).togglePlayPause();
            } else {
              unawaited(songActionPlayNow(parentContext, ref, song));
            }
          },
          child: Container(
            width: _playSize,
            height: _playSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: MotionTokens.fast,
              switchInCurve: MotionTokens.popCurve,
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: AppIcon(
                isCurrent && playing ? AppIcons.pause : AppIcons.play,
                key: ValueKey(isCurrent && playing),
                size: AppTokens.iconMd,
                color: AppTokens.onAccent(accent),
              ),
            ),
          ),
        ),
      );
    });
  }
}

// --------------------------------------------------------------------- info

class _InfoPage extends ConsumerWidget {
  const _InfoPage({
    required this.song,
    required this.filename,
    required this.accent,
    required this.onBack,
  });

  final Song? song;
  final String filename;
  final Color accent;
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
      if (ext != null && ext.isNotEmpty) (l10n.songMenuFactFormat, ext),
      if (added != null && added > 0)
        (
          l10n.songMenuFactAdded,
          materialL10n.formatMediumDate(
            DateTime.fromMillisecondsSinceEpoch((added * 1000).round()),
          ),
        ),
      if (genres != null && genres.isNotEmpty)
        (l10n.songMenuFactGenre, genres.join(', ')),
      if (folder != null && folder.isNotEmpty && folder != '.')
        (l10n.songMenuFactFolder, folder),
      if (song != null)
        (
          l10n.songMenuFactLyrics,
          song.hasLyrics ? l10n.songMenuFactYes : l10n.songMenuFactNo,
        ),
    ];

    return _SubPage(
      title: l10n.songMenuInfo,
      onBack: onBack,
      children: [
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: l10n.songMenuStatPlays,
                value: '$plays',
                color: accent,
                foreground: AppTokens.onAccent(accent),
              ),
            ),
            const SizedBox(width: AppTokens.s2),
            Expanded(
              child: _StatTile(
                label: l10n.songMenuStatLastPlayed,
                value: _lastPlayedLabel(l10n, affinity?.lastPlayedAt),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s2),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: l10n.songMenuTasteMatch,
                value: percent(affinity?.affinity),
              ),
            ),
            const SizedBox(width: AppTokens.s2),
            Expanded(
              child: _StatTile(
                label: l10n.songMenuStatCompletion,
                value: percent(affinity?.completionRate),
              ),
            ),
            const SizedBox(width: AppTokens.s2),
            Expanded(
              child: _StatTile(
                label: l10n.songMenuStatSkips,
                value: percent(affinity?.skipRate),
              ),
            ),
          ],
        ),
        if (rank != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.s3,
              AppTokens.s3,
              AppTokens.s3,
              0,
            ),
            child: Row(
              children: [
                AppIcon(AppIcons.star, size: AppTokens.iconSm, color: accent),
                const SizedBox(width: AppTokens.s2),
                Expanded(
                  child: Text(
                    l10n.songMenuRank(rank),
                    style: AppTokens.rowSubtitle(context).copyWith(
                      color: AppTokens.fgPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (facts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.s3,
              AppTokens.s2,
              AppTokens.s3,
              AppTokens.s1,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (label, value) in facts)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTokens.s1 + 2,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: _factLabelWidth,
                          child: Text(
                            label,
                            style: AppTokens.rowSubtitle(context)
                                .copyWith(color: AppTokens.fgTertiary),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTokens.rowSubtitle(context)
                                .copyWith(color: AppTokens.fgPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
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
    this.color,
    this.foreground = AppTokens.fgPrimary,
  });

  final String label;
  final String value;
  final Color? color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.s3),
      decoration: BoxDecoration(
        color: color ?? AppTokens.surface(1),
        borderRadius: AppTokens.brMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.stat(context).copyWith(
              color: foreground,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.meta(context).copyWith(
              color: foreground.withValues(alpha: AppTokens.aSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

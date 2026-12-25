import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../components/app_icon.dart';
import '../components/pressable.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import '../tokens/player_tokens.dart';
import '../widgets/album_art_image.dart';
import '../widgets/clickable_artist_text.dart';

/// The art standing for an album, artist or playlist.
typedef DetailArt = ({String url, String? filename});

/// Measures the phone detail pages share.
abstract final class DetailMetrics {
  static const double cover = 248;
  static const double sideCover = 200;
  static const double coverGap = 16;
  static const double barHeight = 52;

  static double barBottom(BuildContext context) =>
      MediaQuery.paddingOf(context).top + barHeight;
}

/// Back and options, with the kind of page between them, or its name once the
/// large one has scrolled past [revealAt].
class DetailBar extends StatelessWidget {
  final String kind;
  final ValueListenable<String> title;
  final ValueListenable<double> scroll;
  final double revealAt;
  final VoidCallback onOptions;

  const DetailBar({
    super.key,
    required this.kind,
    required this.title,
    required this.scroll,
    required this.revealAt,
    required this.onOptions,
  });

  @override
  Widget build(BuildContext context) {
    final double top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: top + DetailMetrics.barHeight,
      child: Stack(
        children: [
          Positioned.fill(
            top: top,
            child: Center(
              child: Text(
                kind,
                style: AppTokens.rowTitle(context)
                    .copyWith(color: AppTokens.fgSecondary),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: scroll,
                child: ColoredBox(
                  color: context.palette.page,
                  child: Padding(
                    padding: EdgeInsets.only(top: top, left: 56, right: 56),
                    child: Center(
                      child: ValueListenableBuilder<String>(
                        valueListenable: title,
                        builder: (context, title, _) => Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.rowTitle(context),
                        ),
                      ),
                    ),
                  ),
                ),
                builder: (context, child) => Opacity(
                  opacity: ((scroll.value - revealAt) / 40).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              top: top,
              left: AppTokens.s1,
              right: AppTokens.s1,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: context.l10n.actionBack,
                  icon: const AppIcon(AppIcons.arrowBack,
                      color: AppTokens.fgPrimary),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                IconButton(
                  tooltip: context.l10n.detailMoreOptions,
                  icon: const AppIcon(AppIcons.moreVert,
                      color: AppTokens.fgPrimary),
                  onPressed: onOptions,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A large square cover.
class DetailCover extends StatelessWidget {
  final DetailArt art;
  final double size;

  const DetailCover({super.key, required this.art, required this.size});

  @override
  Widget build(BuildContext context) {
    return AlbumArtImage(
      url: art.url,
      filename: art.filename,
      width: size,
      height: size,
      borderRadius: AppTokens.rLg,
      memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
    );
  }
}

/// Covers of one artist's albums side by side.
class AlbumCoverPager extends StatefulWidget {
  final List<DetailArt> covers;
  final int initialIndex;

  /// As soon as another cover is nearest the middle.
  final ValueChanged<int> onNearest;

  /// How far the nearest cover sits from the middle, -0.5 to 0.5.
  final ValueNotifier<double> offCentre;

  const AlbumCoverPager({
    super.key,
    required this.covers,
    required this.initialIndex,
    required this.onNearest,
    required this.offCentre,
  });

  @override
  State<AlbumCoverPager> createState() => _AlbumCoverPagerState();
}

class _AlbumCoverPagerState extends State<AlbumCoverPager> {
  PageController? _pages;
  double _fraction = 0;
  late int _nearest = widget.initialIndex;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    const double step = DetailMetrics.cover / 2 +
        DetailMetrics.coverGap +
        DetailMetrics.sideCover / 2;
    final double fraction = step / MediaQuery.sizeOf(context).width;
    if (fraction == _fraction) return;
    _fraction = fraction;
    _pages?.dispose();
    _pages = PageController(initialPage: _nearest, viewportFraction: fraction);
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PageController pages = _pages!;
    return SizedBox(
      height: DetailMetrics.cover,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          final double page = pages.page ?? _nearest.toDouble();
          widget.offCentre.value =
              (page - page.roundToDouble()).clamp(-0.5, 0.5);
          return false;
        },
        child: PageView.builder(
          controller: pages,
          clipBehavior: Clip.none,
          physics: widget.covers.length == 1
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          itemCount: widget.covers.length,
          onPageChanged: (index) {
            _nearest = index;
            MotionHaptics.selection();
            widget.onNearest(index);
          },
          itemBuilder: (context, index) => AnimatedBuilder(
            animation: pages,
            child: RepaintBoundary(
              child: GestureDetector(
                onTap: () {
                  if (index == _nearest) return;
                  pages.animateToPage(
                    index,
                    duration: MotionTokens.standard,
                    curve: MotionTokens.standardCurve,
                  );
                },
                child: DetailCover(
                  art: widget.covers[index],
                  size: DetailMetrics.cover,
                ),
              ),
            ),
            builder: (context, child) {
              final double page =
                  pages.hasClients && pages.position.haveDimensions
                      ? pages.page!
                      : _nearest.toDouble();
              final double away = (page - index).abs().clamp(0.0, 1.0);
              const double small =
                  DetailMetrics.sideCover / DetailMetrics.cover;
              return Opacity(
                opacity: 1 - 0.45 * away,
                child: OverflowBox(
                  maxWidth: DetailMetrics.cover,
                  child: Transform.scale(
                    scale: 1 - (1 - small) * away,
                    child: child,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Name and one line of facts under a cover, with the page's play buttons.
class DetailTitle extends StatelessWidget {
  final String title;

  /// Tappable, ahead of [fact].
  final String? artist;
  final ValueChanged<String>? onArtistTap;
  final String? fact;

  /// Replaces the line of facts.
  final Widget? line;
  final Widget actions;

  const DetailTitle({
    super.key,
    required this.title,
    required this.actions,
    this.artist,
    this.onArtistTap,
    this.fact,
    this.line,
  });

  @override
  Widget build(BuildContext context) {
    final TextStyle quiet = AppTokens.rowSubtitle(context).copyWith(
      fontSize: 15,
      color: AppTokens.fgSecondary,
    );
    final String artist = this.artist?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gutter,
        AppTokens.s4 + AppTokens.s1,
        AppTokens.gutter,
        AppTokens.s4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SteadyTitle(title),
                const SizedBox(height: AppTokens.s1),
                line ??
                    Row(
                      children: [
                        if (artist.isNotEmpty)
                          Flexible(
                            child: ClickableArtistText(
                              artist: artist,
                              style: quiet,
                              onArtistTap: (name) => onArtistTap?.call(name),
                            ),
                          ),
                        if (fact case final fact?)
                          Text(
                            artist.isEmpty ? fact : ', $fact',
                            style: quiet,
                          ),
                      ],
                    ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s2),
          actions,
        ],
      ),
    );
  }
}

/// A heading that takes the same height whether it needs one line or two, so
/// nothing below it moves when the name changes. A long name sets smaller.
class _SteadyTitle extends StatelessWidget {
  final String title;

  const _SteadyTitle(this.title);

  static const double _oneLine = 25;
  static const double _twoLines = 21;
  static const double _leading = 1.15;

  @override
  Widget build(BuildContext context) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextStyle large = PlayerTokens.nowPlayingTitle(context)
        .copyWith(fontSize: _oneLine, height: _leading);
    return SizedBox(
      height: scaler.scale(_twoLines) * _leading * 2 + AppTokens.s1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            text: TextSpan(text: title, style: large),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout(maxWidth: constraints.maxWidth);
          final bool fits = !painter.didExceedMaxLines;
          painter.dispose();
          return Align(
            alignment: AlignmentDirectional.bottomStart,
            child: Text(
              title,
              maxLines: fits ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: fits ? large : large.copyWith(fontSize: _twoLines),
            ),
          );
        },
      ),
    );
  }
}

/// Fades its child out towards the middle of a swipe between albums, where the
/// name changes, and lets it drift with the cover.
class SwipeFade extends StatelessWidget {
  final ValueListenable<double> offCentre;
  final Widget child;

  const SwipeFade({super.key, required this.offCentre, required this.child});

  static const double _drift = 48;

  static double _shown(double away) => (1 - away.abs() * 2.2).clamp(0.0, 1.0);

  /// The same for a list of songs, which only fades.
  static Widget sliver({
    required ValueListenable<double> offCentre,
    required Widget child,
  }) =>
      ValueListenableBuilder<double>(
        valueListenable: offCentre,
        child: child,
        builder: (context, away, child) => SliverOpacity(
          opacity: _shown(away),
          sliver: child,
        ),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: offCentre,
        child: RepaintBoundary(child: child),
        builder: (context, away, child) => Opacity(
          opacity: _shown(away),
          child: Transform.translate(
            offset: Offset(-away * _drift, 0),
            child: child,
          ),
        ),
      );
}

/// Stands in for a missing artist photo: their album covers, fanned.
class CoverFan extends StatelessWidget {
  /// Front cover first.
  final List<DetailArt> covers;

  const CoverFan({super.key, required this.covers});

  static const double _share = 0.76;
  static const double _ring = 5;

  @override
  Widget build(BuildContext context) {
    const double size = DetailMetrics.cover;
    if (covers.length < 3) {
      return DetailCover(
        art: covers.firstOrNull ?? (url: '', filename: null),
        size: size,
      );
    }
    Widget cover(DetailArt art, double turn, double dx) => Center(
          child: Transform.translate(
            offset: Offset(size * dx, turn == 0 ? 0 : size * 0.03),
            child: Transform.rotate(
              angle: turn,
              // The ring keeps the covers apart where they overlap.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.palette.page,
                  borderRadius: BorderRadius.circular(AppTokens.rLg + _ring),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(_ring),
                  child: DetailCover(art: art, size: size * _share),
                ),
              ),
            ),
          ),
        );
    return SizedBox(
      width: size,
      height: size * _share + _ring * 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          cover(covers[1], -0.12, -0.2),
          cover(covers[2], 0.12, 0.2),
          cover(covers[0], 0, 0),
        ],
      ),
    );
  }
}

/// An album on an artist page. Tapping it opens its songs right below.
class ArtistAlbumRow extends StatefulWidget {
  final String title;
  final String facts;
  final DetailArt art;

  /// Empty for an album that lives on a page of its own.
  final List<Song> songs;
  final bool open;
  final VoidCallback onTap;
  final Widget Function(Song song, int index)? songBuilder;
  final Widget? playButton;

  const ArtistAlbumRow({
    super.key,
    required this.title,
    required this.facts,
    required this.art,
    required this.onTap,
    this.songs = const [],
    this.open = false,
    this.songBuilder,
    this.playButton,
  });

  static const double _coverSize = AppTokens.artSizeCollection;

  @override
  State<ArtistAlbumRow> createState() => _ArtistAlbumRowState();
}

class _ArtistAlbumRowState extends State<ArtistAlbumRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _opening = AnimationController(
    vsync: this,
    duration: MotionTokens.medium,
    reverseDuration: MotionTokens.exit,
    value: widget.open ? 1 : 0,
  )..addStatusListener((status) {
      if (status == AnimationStatus.dismissed) setState(() {});
    });
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _opening,
    curve: MotionTokens.standardCurve,
  );

  @override
  void didUpdateWidget(ArtistAlbumRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open == widget.open) return;
    if (MotionPolicy.read(context).reduceMotion) {
      _opening.value = widget.open ? 1 : 0;
    } else {
      widget.open ? _opening.forward() : _opening.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _opening.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final songBuilder = widget.songBuilder;
    return Column(
      children: [
        Semantics(
          button: true,
          expanded: songBuilder == null ? null : widget.open,
          child: Pressable(
            onTap: widget.onTap,
            pressedScale: 0.98,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.gutter,
                vertical: AppTokens.s2,
              ),
              child: Row(
                children: [
                  AlbumArtImage(
                    url: widget.art.url,
                    filename: widget.art.filename,
                    width: ArtistAlbumRow._coverSize,
                    height: ArtistAlbumRow._coverSize,
                    borderRadius: AppTokens.rSm,
                  ),
                  const SizedBox(width: AppTokens.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.rowTitle(context),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.facts,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.rowSubtitle(context),
                        ),
                      ],
                    ),
                  ),
                  if (widget.playButton case final button?) ...[
                    const SizedBox(width: AppTokens.s3),
                    button,
                  ],
                ],
              ),
            ),
          ),
        ),
        if (songBuilder != null && (widget.open || !_opening.isDismissed))
          SizeTransition(
            sizeFactor: _curve,
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s3),
              child: Column(
                children: [
                  for (final (index, song) in widget.songs.indexed)
                    songBuilder(song, index),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

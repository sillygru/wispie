import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../components/app_icon.dart';
import '../components/play_shuffle_row.dart';
import '../components/pressable.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import '../tokens/player_tokens.dart';
import '../widgets/album_art_image.dart';
import '../widgets/blurred_cover_raster.dart';
import '../widgets/clickable_artist_text.dart';

/// The art standing for an album, artist or playlist.
typedef DetailArt = ({String url, String? filename});

/// Measures the phone detail pages share.
abstract final class DetailMetrics {
  static const double cover = 248;
  static const double sideCover = 200;
  static const double coverGap = 16;
  static const double coverSmall = 150;
  static const double barHeight = 52;

  static double barBottom(BuildContext context) =>
      MediaQuery.paddingOf(context).top + barHeight;
}

/// The page's own cover, blurred behind the top of the page and scrolling away
/// with it. While [offCentre] moves between albums, the next cover's light
/// comes in with the finger.
class DetailGlow extends StatelessWidget {
  final List<String> urls;
  final int index;
  final ValueListenable<double> offCentre;
  final ValueListenable<double> scroll;

  const DetailGlow({
    super.key,
    required this.urls,
    required this.index,
    required this.offCentre,
    required this.scroll,
  });

  static const double _height = 460;

  static double _strength(int i, double page) {
    final int under = page.floor();
    if (i == under) return 1;
    return i == under + 1 ? page - under : 0;
  }

  @override
  Widget build(BuildContext context) {
    if (urls.every((url) => url.isEmpty)) return const SizedBox.shrink();
    final Color page = context.palette.page;
    final double width = math.max(MediaQuery.sizeOf(context).width, _height);
    return ValueListenableBuilder<double>(
      valueListenable: scroll,
      builder: (context, offset, child) => offset > _height
          ? const SizedBox.shrink()
          : Transform.translate(
              offset: Offset(0, -math.max(0.0, offset)),
              child: child,
            ),
      child: IgnorePointer(
        child: RepaintBoundary(
          child: SizedBox(
            height: _height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // The neighbours are blurred ahead of the swipe that needs them.
                for (var i = math.max(0, index - 1);
                    i <= math.min(urls.length - 1, index + 1);
                    i++)
                  ValueListenableBuilder<double>(
                    key: ValueKey(i),
                    valueListenable: offCentre,
                    builder: (context, away, child) => Opacity(
                      opacity: _strength(i, index + away),
                      child: child,
                    ),
                    child: ClipRect(
                      child: BlurredCoverRaster(
                        url: urls[i],
                        sigma: 56,
                        width: width,
                      ),
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        page.withValues(alpha: 0.42),
                        page.withValues(alpha: 0.62),
                        page,
                      ],
                      stops: const [0, 0.5, 1],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Back and options, with the page's name between them once the large one has
/// scrolled past [revealAt].
class DetailBar extends StatelessWidget {
  final ValueListenable<String> title;
  final ValueListenable<double> scroll;
  final double revealAt;

  /// Holds the name back while this is at zero.
  final Animation<double>? gate;
  final VoidCallback onOptions;

  const DetailBar({
    super.key,
    required this.title,
    required this.scroll,
    required this.revealAt,
    this.gate,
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
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([scroll, gate]),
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
                  opacity: ((scroll.value - revealAt) / 40).clamp(0.0, 1.0) *
                      (gate?.value ?? 1),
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
                  icon: const AppIcon(AppIcons.arrowBack, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                IconButton(
                  tooltip: context.l10n.detailMoreOptions,
                  icon: const AppIcon(AppIcons.moreVert, color: Colors.white),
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

/// A square cover with the one shadow large covers carry.
class DetailCover extends StatelessWidget {
  final DetailArt art;
  final double size;

  const DetailCover({super.key, required this.art, required this.size});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: AppTokens.brMd,
        boxShadow: const [PlayerTokens.playerCoverShadow],
      ),
      child: AlbumArtImage(
        url: art.url,
        filename: art.filename,
        width: size,
        height: size,
        borderRadius: AppTokens.rMd,
        memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
      ),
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

/// Name and one line of facts, centred under a cover.
class DetailTitle extends StatelessWidget {
  final String title;

  /// Tappable, ahead of [fact].
  final String? artist;
  final ValueChanged<String>? onArtistTap;
  final String? fact;

  /// Replaces the line of facts.
  final Widget? line;

  const DetailTitle({
    super.key,
    required this.title,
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
        0,
      ),
      child: Column(
        children: [
          _SteadyTitle(title),
          const SizedBox(height: AppTokens.s1),
          line ??
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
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
                    Text(artist.isEmpty ? fact : ', $fact', style: quiet),
                ],
              ),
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

  static const double _oneLine = 28;
  static const double _twoLines = 22;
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
          return Center(
            child: Text(
              title,
              maxLines: fits ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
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

/// Top of an artist page. At rest the photo is large with the name under it;
/// a little scrolling sends the photo to the left and the name up beside it in
/// one go, and from there the whole thing scrolls away. [compact] runs that
/// change on its own clock; the page decides when.
class ArtistMorphHeader extends StatelessWidget {
  final String name;
  final String facts;

  /// Drawn at [DetailMetrics.cover] and scaled from there.
  final Widget photo;
  final ValueListenable<double> scroll;
  final Animation<double> compact;

  const ArtistMorphHeader({
    super.key,
    required this.name,
    required this.facts,
    required this.photo,
    required this.scroll,
    required this.compact,
  });

  static const double _nameHeight = 46;
  static const double _nameHeightSmall = 36;
  static const double _factsHeight = 22;
  static const double _gap = 14;

  static const double _tall = DetailMetrics.cover +
      _gap +
      _nameHeight +
      AppTokens.s1 +
      _factsHeight +
      AppTokens.s2;
  static const double _short = DetailMetrics.coverSmall + AppTokens.s4;

  /// Scrolling this far makes the header compact.
  static const double collapseAt = 32;

  /// Back within this of the top, it is large again.
  static const double expandAt = 4;

  /// How much shorter the compact header is. It keeps [collapseAt] of slack, so
  /// what is left of it sits in full view the moment it lands.
  static const double saved = _tall - _short - collapseAt;

  /// By here the compact header has scrolled off, photo and all.
  static const double gone = collapseAt + _short;

  /// By here the name beside the photo has gone under the bar.
  static const double nameGone = collapseAt + 80;

  static double _part(double t, double from, double to, Curve curve) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  @override
  Widget build(BuildContext context) {
    final double bar = DetailMetrics.barBottom(context);
    final double width = MediaQuery.sizeOf(context).width;
    const double gutter = AppTokens.gutter;
    const double besideX =
        gutter + DetailMetrics.coverSmall + DetailMetrics.coverGap;
    final double wide = width - gutter * 2;
    final double beside = width - besideX - gutter;
    const double besideHeight = _nameHeightSmall + AppTokens.s1 + _factsHeight;

    final Widget nameText = Text(
      name,
      maxLines: 1,
      style: PlayerTokens.nowPlayingTitle(context).copyWith(fontSize: 38),
    );
    final Widget factsText = Text(
      facts,
      maxLines: 1,
      style: AppTokens.rowSubtitle(context).copyWith(
        fontSize: 15,
        color: AppTokens.fgSecondary,
      ),
    );

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([scroll, compact]),
        builder: (context, _) {
          final double t = compact.value;
          final double moved = scroll.value.clamp(0.0, collapseAt) * t;
          // The photo leads, so the name always has a clear way up.
          final double photoT = _part(t, 0, 0.7, Curves.easeOut);
          final double nameT = _part(t, 0.15, 0.8, Curves.easeInOut);
          final double size = _mix(
            DetailMetrics.cover,
            DetailMetrics.coverSmall,
            photoT,
          );
          final double nameY = _mix(
            DetailMetrics.cover + _gap,
            (DetailMetrics.coverSmall - besideHeight) / 2,
            t,
          );
          final double nameHeight = _mix(_nameHeight, _nameHeightSmall, t);
          final double textX = _mix(gutter, besideX, nameT);
          final double textWidth = _mix(wide, beside, nameT);
          final Alignment align = Alignment(-nameT, 0);
          final double top = bar + moved;
          return SizedBox(
            height: bar + _tall - saved * t,
            child: Stack(
              children: [
                Positioned(
                  left: _mix((width - size) / 2, gutter, photoT),
                  top: top,
                  width: size,
                  height: size,
                  child: FittedBox(child: photo),
                ),
                Positioned(
                  left: textX,
                  top: top + nameY,
                  width: textWidth,
                  height: nameHeight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: align,
                    child: nameText,
                  ),
                ),
                Positioned(
                  left: textX,
                  top: top + nameY + nameHeight + AppTokens.s1,
                  width: textWidth,
                  height: _factsHeight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: align,
                    child: factsText,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Stands in for a missing artist photo: their album covers, fanned.
class CoverFan extends StatelessWidget {
  /// Front cover first.
  final List<DetailArt> covers;

  const CoverFan({super.key, required this.covers});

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
              child: DetailCover(
                art: art,
                size: size * 0.72,
              ),
            ),
          ),
        );
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          cover(covers[1], -0.14, -0.15),
          cover(covers[2], 0.14, 0.15),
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

  static const double _coverSize = 76;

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
                vertical: AppTokens.s2 + 2,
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
                  const SizedBox(width: AppTokens.s4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.rowTitle(context)
                              .copyWith(fontSize: 18),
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

/// The page's two actions with the spacing every detail page gives them.
class DetailActions extends StatelessWidget {
  final PlayShuffleRow child;

  const DetailActions({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gutter,
          AppTokens.s4,
          AppTokens.gutter,
          AppTokens.s4,
        ),
        child: child,
      );
}

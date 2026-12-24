import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../player_panel/player_morph.dart';
import '../../tokens/player_tokens.dart';

/// The pieces of the phone player, back to front.
enum PlayerPiece {
  surface,
  lyrics,
  queue,
  seek,
  actions,
  transport,
  video,
  nowLabel,
  cover,
  line,
  timeLeft,
  artist,
  title,
  heart,
  coverBar,
  queueBar,
}

/// Where the fixed parts of the phone player sit, before any piece is measured.
@immutable
class PlayerStageLayout {
  const PlayerStageLayout({
    required this.size,
    required this.insets,
    required this.text,
    required this.playSize,
    required this.hasVideo,
  });

  final Size size;
  final EdgeInsets insets;
  final TextScaler text;
  final double playSize;
  final bool hasVideo;

  static const double touchHeight = 48;
  static const double titleSize = 31;
  static const double titleMinSize = 22;
  static const double artistSize = 16;

  /// Artwork beside the title, over the lyrics and over the queue.
  static const double lyricsCover = 52;
  static const double queueCover = 96;
  static const double lyricsTitleScale = 0.7;
  static const double queueTitleScale = 0.68;
  static const double smallArtistScale = 0.9;

  static const double _gutter = PlayerTokens.gutter;

  /// The tallest seek bar with its times.
  double get _seekReserve => 66 + text.scale(14);
  double get lineHeight => text.scale(30);
  double get _titleReserve =>
      math.max(text.scale(titleSize), text.scale(titleMinSize) * 2) * 1.1 +
      PlayerTokens.s1 +
      text.scale(artistSize) * 1.3;

  double get width => size.width;
  double get innerWidth => width - _gutter * 2;
  double get barTop => insets.top;
  double get barBottom => barTop + touchHeight;

  double get actionsTop =>
      size.height - insets.bottom - PlayerTokens.s2 - touchHeight;
  double get transportTop => actionsTop - PlayerTokens.s3 - playSize;
  double get seekBottom => transportTop - PlayerTokens.s3;

  Rect get coverBox {
    const double top = PlayerTokens.s2;
    final double bottom = seekBottom -
        _seekReserve -
        PlayerTokens.s2 -
        lineHeight -
        PlayerTokens.s1 -
        _titleReserve -
        (hasVideo ? touchHeight : 0) -
        PlayerTokens.s4;
    return Rect.fromLTRB(
      _gutter,
      barBottom + top,
      width - _gutter,
      math.max(bottom, barBottom + top + 1),
    );
  }

  double get coverSide => coverBox.shortestSide;

  Rect get lyricsRect => Rect.fromLTRB(
        0,
        barBottom,
        width,
        math.max(
          seekBottom -
              _seekReserve -
              PlayerTokens.s3 -
              lyricsCover -
              PlayerTokens.s3,
          barBottom + 1,
        ),
      );

  double get nowLabelTop => barBottom + PlayerTokens.s2;
  double get queueCoverTop => nowLabelTop + text.scale(20) + PlayerTokens.s2;
  Rect get queueRect {
    final double top = queueCoverTop + queueCover + PlayerTokens.s3;
    return Rect.fromLTRB(
      0,
      top,
      width,
      math.max(transportTop - PlayerTokens.s2, top + 1),
    );
  }

  /// Text and list climb together, a little behind the artwork.
  static const double _climbLead = -0.35;

  /// The list starts under the title and keeps its distance on the way up.
  double queueTopAt(double queue) => lerpDouble(
        math.max(seekBottom - _seekReserve, queueRect.top),
        queueRect.top,
        _ease(queue, _climbLead),
      )!;

  /// How much of the list, from its top, is clear of the controls.
  double queueClearAt(double queue) => transportTop - queueTopAt(queue);

  /// How far the list is below its place while the queue comes out of the bar:
  /// it hangs from the artwork.
  double queueDrop(double open, PlayerBarPose? bar) => bar == null
      ? 0
      : (bar.cover.rect.center.dy - queueCoverTop - queueCover / 2) *
          (1 - flight(open, bar));

  Size get paneTravel => Size(width * 0.6, size.height * 0.42);

  double coverScale(
    double lyrics,
    double queue,
    double open,
    PlayerBarPose? bar,
  ) {
    final double page = blend(
      lyrics,
      queue,
      1,
      lyricsCover / coverSide,
      queueCover / coverSide,
      lead: 0.6,
    );
    if (bar == null) return page;
    return lerpDouble(
      bar.cover.rect.shortestSide / coverSide,
      page,
      _ease(flight(open, bar), coverGrowth * coverAlone(lyrics, queue)),
    )!;
  }

  /// Out of the bar the artwork lifts off first and grows on the way up, so it
  /// is clear of the title without having to shove it aside.
  static const double coverLift = 0.3;
  static const double coverGrowth = -0.55;
  static const double _textLift = -0.6;

  /// Over the lyrics and the queue the artwork and the text stay side by side,
  /// and so have to travel together.
  static double coverAlone(double lyrics, double queue) =>
      (1 - lyrics.clamp(0.0, 1.0)) * (1 - queue.clamp(0.0, 1.0));

  /// The radius to clip the full-size artwork with, so that its scaled corners
  /// come out right.
  double coverRadius(
    double lyrics,
    double queue,
    double open,
    PlayerBarPose? bar,
  ) {
    double radius = blend(
      lyrics,
      queue,
      PlayerTokens.rMd,
      PlayerTokens.rSm,
      PlayerTokens.rMd * 0.8,
    );
    if (bar != null) {
      final cover = bar.cover;
      radius = lerpDouble(
        cover.style.radius * cover.rect.shortestSide / cover.size.shortestSide,
        radius,
        flight(open, bar),
      )!;
    }
    return radius / coverScale(lyrics, queue, open, bar);
  }

  /// Between the value for the cover, the lyrics and the queue. A piece with a
  /// positive [lead] sets off first, one with a negative lead follows, and all
  /// of them arrive together.
  static double blend(
    double lyrics,
    double queue,
    double atCover,
    double atLyrics,
    double atQueue, {
    double lead = 0,
  }) =>
      lerpDouble(
        lerpDouble(atCover, atLyrics, _ease(lyrics, lead)),
        atQueue,
        _ease(queue, lead),
      )!;

  /// Springs and fingers pass both ends. Sizes and places stop there, and the
  /// page sways by the rest instead, see [PlayerStageDelegate].
  static double _ease(double t, double lead) {
    final double at = t.clamp(0.0, 1.0);
    return at + lead * at * (1 - at);
  }

  /// How far the pieces are from the bar to the page, for a panel at [open].
  static double flight(double open, PlayerBarPose? bar) =>
      bar == null ? 1 : ((open - 0.04) / 0.96).clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is PlayerStageLayout &&
      other.size == size &&
      other.insets == insets &&
      other.text == text &&
      other.playSize == playSize &&
      other.hasVideo == hasVideo;

  @override
  int get hashCode => Object.hash(size, insets, text, playSize, hasVideo);
}

/// Places every piece for the current mix of bar, cover, lyrics and queue. Only
/// paints: nothing is laid out again while the page moves.
class PlayerStageDelegate extends FlowDelegate {
  PlayerStageDelegate({
    required this.layout,
    required this.lyrics,
    required this.queue,
    required this.lineRoom,
    required this.open,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final PlayerStageLayout layout;
  final Animation<double> lyrics;
  final Animation<double> queue;
  final Animation<double> lineRoom;
  final Animation<double> open;

  /// Low enough to be invisible, high enough for a pane to be drawn once, so
  /// its picture is taken before the page moves instead of during.
  static const double _primed = 0.004;

  static const double _gutter = PlayerTokens.gutter;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    final PlayerStageLayout at = layout;
    final double beside =
        at.innerWidth - PlayerStageLayout.touchHeight - PlayerTokens.s2;
    return switch (PlayerPiece.values[i]) {
      PlayerPiece.surface => BoxConstraints.tight(at.size),
      PlayerPiece.lyrics => BoxConstraints.tight(at.lyricsRect.size),
      PlayerPiece.queue => BoxConstraints.tight(at.queueRect.size),
      PlayerPiece.cover => BoxConstraints.tight(at.coverBox.size),
      PlayerPiece.seek => BoxConstraints(
          minWidth: at.innerWidth,
          maxWidth: at.innerWidth,
        ),
      PlayerPiece.transport =>
        BoxConstraints.tight(Size(at.innerWidth, at.playSize)),
      PlayerPiece.line =>
        BoxConstraints.tight(Size(at.innerWidth, at.lineHeight)),
      PlayerPiece.actions => BoxConstraints.tight(
          Size(at.width - PlayerTokens.s2, PlayerStageLayout.touchHeight),
        ),
      PlayerPiece.coverBar || PlayerPiece.queueBar => BoxConstraints.tight(
          Size(at.width, PlayerStageLayout.touchHeight),
        ),
      PlayerPiece.title => BoxConstraints(maxWidth: beside),
      // Narrow enough to clear the edge beside the queue's artwork.
      PlayerPiece.artist => BoxConstraints(
          maxWidth: math.min(
            beside,
            (at.innerWidth - PlayerStageLayout.queueCover - PlayerTokens.s4) /
                PlayerStageLayout.smallArtistScale,
          ),
        ),
      _ => constraints.loosen(),
    };
  }

  static double _span(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  /// How far [t] is outside 0 to 1, never more than [room].
  static double _past(double t, double room) {
    final double excess = t - t.clamp(0.0, 1.0);
    return excess.sign * room * (1 - math.exp(-excess.abs() / room));
  }

  static const Set<PlayerPiece> _still = {
    PlayerPiece.surface,
    PlayerPiece.seek,
    PlayerPiece.actions,
    PlayerPiece.transport,
    PlayerPiece.coverBar,
    PlayerPiece.queueBar,
  };

  @override
  void paintChildren(FlowPaintingContext context) {
    final PlayerStageLayout at = layout;
    final double l = lyrics.value.clamp(0.0, 1.0);
    final double q = queue.value.clamp(0.0, 1.0);
    final double o = open.value.clamp(0.0, 1.0);
    final PlayerBarPose? bar = PlayerMorph.bar.value;
    final double flight = PlayerStageLayout.flight(o, bar);

    /// Whatever the bar has no place for comes in once there is room for it.
    final double shown = _span(o, 0.35, 0.8);
    final double rise = (1 - _span(o, 0.35, 1)) * 56;
    final double alone = PlayerStageLayout.coverAlone(l, q);
    double fromBar(double? start, double page, {double lead = 0}) =>
        start == null
            ? page
            : lerpDouble(start, page, PlayerStageLayout._ease(flight, lead))!;

    // Past an end the page leans after the finger or the spring.
    final Offset sway = Offset(
      _past(lyrics.value, 0.1) * at.paneTravel.width,
      -_past(queue.value, 0.1) * at.paneTravel.height -
          math.max(0, _past(open.value, 0.02)) * at.size.height,
    );
    double mix(double cover, double lyrics, double queue, {double lead = 0}) =>
        PlayerStageLayout.blend(l, q, cover, lyrics, queue, lead: lead);
    Size sizeOf(PlayerPiece piece) => context.getChildSize(piece.index)!;

    void put(
      PlayerPiece piece,
      double x,
      double y, {
      double scale = 1,
      double? scaleY,
      double opacity = 1,
    }) {
      if (opacity <= 0) return;
      final Offset lean = _still.contains(piece) ? Offset.zero : sway;
      context.paintChild(
        piece.index,
        transform: Matrix4.identity()
          ..setEntry(0, 0, scale)
          ..setEntry(1, 1, scaleY ?? scale)
          ..setEntry(0, 3, x + lean.dx)
          ..setEntry(1, 3, y + lean.dy),
        opacity: opacity,
      );
    }

    final double notQueue = 1 - _span(q, 0, 0.4);

    // Seen from the bottom up, every row rests on the one below it.
    final Size seek = sizeOf(PlayerPiece.seek);
    final double seekTop = at.seekBottom - seek.height;
    final double lineTop = seekTop - PlayerTokens.s2 - at.lineHeight;
    final double textBottom = lerpDouble(
      seekTop - PlayerTokens.s3,
      lineTop - PlayerTokens.s1,
      lineRoom.value,
    )!;

    final Size title = sizeOf(PlayerPiece.title);
    final Size artist = sizeOf(PlayerPiece.artist);
    final Size heart = sizeOf(PlayerPiece.heart);
    final Size timeLeft = sizeOf(PlayerPiece.timeLeft);
    const double artistScale = PlayerStageLayout.smallArtistScale;
    const double textGap = PlayerTokens.s1;

    final double coverArtistTop = textBottom - artist.height;
    final double coverTitleTop = coverArtistTop - textGap - title.height;

    const double thumb = PlayerStageLayout.lyricsCover;
    final double thumbTop = seekTop - PlayerTokens.s3 - thumb;
    final double lyricsTitle =
        title.height * PlayerStageLayout.lyricsTitleScale;
    final double lyricsTitleTop = thumbTop +
        (thumb - lyricsTitle - textGap / 2 - artist.height * artistScale) / 2;

    final double queueTitle = title.height * PlayerStageLayout.queueTitleScale;
    final double queueTitleTop = at.queueCoverTop +
        (PlayerStageLayout.queueCover -
                queueTitle -
                textGap / 2 -
                artist.height * artistScale -
                PlayerTokens.s2 -
                timeLeft.height) /
            2;
    final double queueArtistTop = queueTitleTop + queueTitle + textGap / 2;

    const double lyricsTextX = _gutter + thumb + PlayerTokens.s3;
    const double queueTextX =
        _gutter + PlayerStageLayout.queueCover + PlayerTokens.s4;

    // Paint order is hit-test order, so this follows PlayerPiece.
    if (bar != null) {
      put(PlayerPiece.surface, 0, 0, opacity: 1 - _span(o, 0.05, 0.5));
    }
    if (l != 0) {
      put(
        PlayerPiece.lyrics,
        0,
        at.lyricsRect.top + (1 - l) * 72 - q * 48 + rise,
        opacity: math.max(
            _primed, _span(l, 0.3, 0.9) * notQueue * _span(o, 0.55, 0.95)),
      );
    }
    if (q != 0) {
      put(
        PlayerPiece.queue,
        0,
        at.queueTopAt(q) + at.queueDrop(o, bar),
        opacity: math.max(_primed, _span(q, 0.25, 0.8) * shown),
      );
    }
    put(
      PlayerPiece.seek,
      _gutter,
      seekTop + seek.height * (1 - notQueue) * 0.35 + rise * 0.4,
      scaleY: lerpDouble(0.3, 1, notQueue),
      // After the title has passed over it.
      opacity: notQueue * _span(o, 0.55, 0.92),
    );
    put(
      PlayerPiece.actions,
      PlayerTokens.s1,
      at.actionsTop + rise,
      opacity: shown,
    );
    put(
      PlayerPiece.transport,
      _gutter,
      at.transportTop,
      // Never skipped: play and next fly to where this was last painted.
      opacity: math.max(_primed, shown),
    );
    final double coverOnly =
        (1 - _span(l, 0, 0.3)) * (1 - _span(q, 0, 0.3)) * shown;
    if (at.hasVideo) {
      put(
        PlayerPiece.video,
        (at.width - sizeOf(PlayerPiece.video).width) / 2,
        coverTitleTop - PlayerTokens.s2 - PlayerStageLayout.touchHeight,
        opacity: coverOnly,
      );
    }
    final double arriving = _span(q, 0.6, 1) * shown;
    final double settle = (1 - arriving) * PlayerTokens.s3;
    put(PlayerPiece.nowLabel, _gutter,
        at.nowLabelTop + settle + at.queueDrop(o, bar),
        opacity: arriving);

    // The two axes leave at different times, which bends the path into an arc.
    final double coverScale = at.coverScale(l, q, o, bar);
    final double restBottom = coverTitleTop -
        PlayerTokens.s4 -
        (at.hasVideo ? PlayerStageLayout.touchHeight : 0);
    final Offset? barCover = bar?.cover.rect.center;
    final double coverX = fromBar(
      barCover?.dx,
      mix(
        at.width / 2,
        _gutter + thumb / 2,
        _gutter + PlayerStageLayout.queueCover / 2,
        lead: 0.35,
      ),
      // As its size, which keeps its left edge on the gutter.
      lead: PlayerStageLayout.coverGrowth * alone,
    );
    final double coverY = fromBar(
      barCover?.dy,
      mix(
        (at.coverBox.top + restBottom) / 2,
        thumbTop + thumb / 2,
        at.queueCoverTop + PlayerStageLayout.queueCover / 2,
        lead: -0.1,
      ),
      lead: PlayerStageLayout.coverLift * alone,
    );
    put(
      PlayerPiece.cover,
      coverX - at.coverBox.width * coverScale / 2,
      coverY - at.coverBox.height * coverScale / 2,
      scale: coverScale,
    );

    // Gone before the title comes down to where it was.
    put(
      PlayerPiece.line,
      _gutter,
      lineTop,
      opacity: (1 - _span(l, 0, 0.15)) * (1 - _span(q, 0, 0.3)) * shown,
    );

    const double climb = PlayerStageLayout._climbLead;
    final Rect? barTitle = bar?.title;
    final Rect? barArtist = bar?.artist;
    final double titleScale = fromBar(
      barTitle == null ? null : _barTitleScale(title, barTitle.size),
      mix(
        1,
        PlayerStageLayout.lyricsTitleScale,
        PlayerStageLayout.queueTitleScale,
      ),
      // Small for longer, clear of the bar's buttons.
      lead: -0.7,
    );
    final double pageTitleTop =
        mix(coverTitleTop, lyricsTitleTop, queueTitleTop, lead: climb);
    final double titleTop = fromBar(
      barTitle == null
          ? null
          : barTitle.center.dy -
              title.height * _barTitleScale(title, barTitle.size) / 2,
      pageTitleTop,
      lead: PlayerStageLayout._textLift * alone,
    );
    final double artistScaleNow = fromBar(
      barArtist == null ? null : barArtist.height / artist.height,
      mix(1, artistScale, artistScale),
    );
    final double artistTop = fromBar(
      barArtist?.top,
      mix(
        coverArtistTop,
        lyricsTitleTop + lyricsTitle + textGap / 2,
        queueArtistTop,
        lead: climb,
      ),
      lead: PlayerStageLayout._textLift * alone,
    );
    // Where the artwork and the text meet, the artwork pushes the text aside.
    final double half = at.coverSide * coverScale / 2;
    final double pushed = coverX +
        half +
        fromBar(
          barTitle == null ? null : PlayerTokens.s3,
          mix(0, PlayerTokens.s3, PlayerTokens.s4),
        );
    // On the way from the bar they are close together, so it starts sooner.
    final double close = _span(flight, 1, 0.7);
    final double meet = _span(
      coverY + half - titleTop,
      lerpDouble(-PlayerTokens.s3, -PlayerTokens.s4, close)!,
      lerpDouble(PlayerTokens.s5, PlayerTokens.s1, close)!,
    );
    final double textX = math.max(
      fromBar(barTitle?.left, mix(_gutter, lyricsTextX, queueTextX)),
      lerpDouble(_gutter, pushed, meet)!,
    );
    put(
      PlayerPiece.timeLeft,
      textX,
      artistTop + artist.height * artistScaleNow + PlayerTokens.s2,
      opacity: arriving,
    );
    put(
      PlayerPiece.artist,
      textX,
      artistTop,
      scale: artistScaleNow,
      opacity: barArtist == null && bar != null ? shown : 1,
    );
    put(
      PlayerPiece.title,
      textX,
      titleTop,
      scale: titleScale,
      opacity: barTitle == null && bar != null ? shown : 1,
    );
    put(
      PlayerPiece.heart,
      // Its glyph, not its touch area, lines up with the gutter.
      at.width - _gutter - heart.width + (heart.width - 26) / 2,
      mix(
            (coverTitleTop + textBottom) / 2,
            thumbTop + thumb / 2,
            queueTitleTop + queueTitle / 2,
            lead: climb,
          ) -
          heart.height / 2 +
          titleTop -
          pageTitleTop,
      opacity: shown,
    );
    // Hangs from the edge of the page as it comes up.
    final double headerTop = at.barTop + (bar?.top ?? 0) * (1 - o);
    put(
      PlayerPiece.coverBar,
      0,
      headerTop - q * PlayerTokens.s3,
      opacity: notQueue * _span(o, 0.5, 0.95),
    );
    final double header = _span(q, 0.4, 0.9);
    put(
      PlayerPiece.queueBar,
      0,
      headerTop + (1 - header) * PlayerTokens.s3,
      opacity: header * _span(o, 0.5, 0.95),
    );
  }

  /// The bar has one line for the title, cut off where its buttons start. A
  /// longer one starts small enough to fit instead.
  double _barTitleScale(Size title, Size bar) {
    final bool wrapped =
        title.height > layout.text.scale(PlayerStageLayout.titleSize) * 1.3;
    return math.min(
      bar.width / title.width,
      bar.height * (wrapped ? 1.4 : 1) / title.height,
    );
  }

  @override
  bool shouldRelayout(PlayerStageDelegate oldDelegate) =>
      oldDelegate.layout != layout;

  @override
  bool shouldRepaint(PlayerStageDelegate oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.lyrics != lyrics ||
      oldDelegate.queue != queue ||
      oldDelegate.lineRoom != lineRoom ||
      oldDelegate.open != open;
}

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../tokens/player_tokens.dart';

/// The pieces of the phone player, back to front.
enum PlayerPiece {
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
  static const double queueTransportScale = 0.86;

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
  double get queueTransportTop =>
      size.height -
      insets.bottom -
      PlayerTokens.s3 -
      playSize * (1 + queueTransportScale) / 2;

  Rect get queueRect {
    final double top = queueCoverTop + queueCover + PlayerTokens.s3;
    final double controls =
        queueTransportTop + playSize * (1 - queueTransportScale) / 2;
    return Rect.fromLTRB(
      0,
      top,
      width,
      math.max(controls - PlayerTokens.s2, top + 1),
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

  double transportTopAt(double queue) =>
      lerpDouble(transportTop, queueTransportTop, _ease(queue, -0.2))!;

  /// How much of the list, from its top, is clear of the controls.
  double queueClearAt(double queue) =>
      transportTopAt(queue) - queueTopAt(queue);

  Size get paneTravel => Size(width * 0.6, size.height * 0.42);

  double coverScale(double lyrics, double queue) => blend(
        lyrics,
        queue,
        1,
        lyricsCover / coverSide,
        queueCover / coverSide,
        lead: 0.6,
      );

  /// The radius to clip the full-size artwork with, so that its scaled corners
  /// come out right.
  double coverRadius(double lyrics, double queue) =>
      blend(
        lyrics,
        queue,
        PlayerTokens.rMd,
        PlayerTokens.rSm,
        PlayerTokens.rMd * 0.8,
      ) /
      coverScale(lyrics, queue);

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

  static double _ease(double t, double lead) => t + lead * t * (1 - t);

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

/// Places every piece for the current mix of cover, lyrics and queue. Only
/// paints: nothing is laid out again while the page moves.
class PlayerStageDelegate extends FlowDelegate {
  PlayerStageDelegate({
    required this.layout,
    required this.lyrics,
    required this.queue,
    required this.lineRoom,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final PlayerStageLayout layout;
  final Animation<double> lyrics;
  final Animation<double> queue;
  final Animation<double> lineRoom;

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

  @override
  void paintChildren(FlowPaintingContext context) {
    final PlayerStageLayout at = layout;
    final double l = lyrics.value;
    final double q = queue.value;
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
      context.paintChild(
        piece.index,
        transform: Matrix4.identity()
          ..setEntry(0, 0, scale)
          ..setEntry(1, 1, scaleY ?? scale)
          ..setEntry(0, 3, x)
          ..setEntry(1, 3, y),
        opacity: opacity,
      );
    }

    final double notQueue = 1 - _span(q, 0, 0.4);

    // Seen from the bottom up, every row rests on the one below it.
    final double transportY = at.transportTopAt(q);
    final double sunk = transportY - at.transportTop;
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
    if (l != 0) {
      put(
        PlayerPiece.lyrics,
        0,
        at.lyricsRect.top + (1 - l) * 72 - q * 48,
        opacity: math.max(_primed, _span(l, 0.3, 0.9) * notQueue),
      );
    }
    if (q != 0) {
      put(
        PlayerPiece.queue,
        0,
        at.queueTopAt(q),
        opacity: math.max(_primed, _span(q, 0.25, 0.8)),
      );
    }
    put(
      PlayerPiece.seek,
      _gutter,
      seekTop + sunk + seek.height * (1 - notQueue) * 0.35,
      scaleY: lerpDouble(0.3, 1, notQueue),
      opacity: notQueue,
    );
    put(
      PlayerPiece.actions,
      PlayerTokens.s1,
      at.actionsTop + sunk,
      opacity: 1 - _span(q, 0, 0.3),
    );
    final double transportScale =
        mix(1, 1, PlayerStageLayout.queueTransportScale);
    put(
      PlayerPiece.transport,
      _gutter + at.innerWidth * (1 - transportScale) / 2,
      transportY + at.playSize * (1 - transportScale) / 2,
      scale: transportScale,
    );
    final double coverOnly = (1 - _span(l, 0, 0.3)) * (1 - _span(q, 0, 0.3));
    if (at.hasVideo) {
      put(
        PlayerPiece.video,
        (at.width - sizeOf(PlayerPiece.video).width) / 2,
        coverTitleTop - PlayerTokens.s2 - PlayerStageLayout.touchHeight,
        opacity: coverOnly,
      );
    }
    final double arriving = _span(q, 0.6, 1);
    final double settle = (1 - arriving) * PlayerTokens.s3;
    put(PlayerPiece.nowLabel, _gutter, at.nowLabelTop + settle,
        opacity: arriving);

    // The two axes leave at different times, which bends the path into an arc.
    final double coverScale = at.coverScale(l, q);
    final double restBottom = coverTitleTop -
        PlayerTokens.s4 -
        (at.hasVideo ? PlayerStageLayout.touchHeight : 0);
    final double coverX = mix(
      at.width / 2,
      _gutter + thumb / 2,
      _gutter + PlayerStageLayout.queueCover / 2,
      lead: 0.35,
    );
    final double coverY = mix(
      (at.coverBox.top + restBottom) / 2,
      thumbTop + thumb / 2,
      at.queueCoverTop + PlayerStageLayout.queueCover / 2,
      lead: -0.1,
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
      opacity: (1 - _span(l, 0, 0.15)) * (1 - _span(q, 0, 0.3)),
    );

    const double climb = PlayerStageLayout._climbLead;
    final double titleTop = mix(
      coverTitleTop,
      lyricsTitleTop,
      queueTitleTop,
      lead: climb,
    );
    final double artistTop = mix(
      coverArtistTop,
      lyricsTitleTop + lyricsTitle + textGap / 2,
      queueArtistTop,
      lead: climb,
    );
    // Where the artwork and the text meet, the artwork pushes the text aside.
    final double half = at.coverSide * coverScale / 2;
    final double pushed =
        coverX + half + mix(0, PlayerTokens.s3, PlayerTokens.s4);
    final double meet =
        _span(coverY + half - titleTop, -PlayerTokens.s3, PlayerTokens.s5);
    final double textX = math.max(
      mix(_gutter, lyricsTextX, queueTextX),
      lerpDouble(_gutter, pushed, meet)!,
    );
    final double smallArtist = mix(1, artistScale, artistScale);
    put(
      PlayerPiece.timeLeft,
      textX,
      artistTop + artist.height * smallArtist + PlayerTokens.s2,
      opacity: arriving,
    );
    put(PlayerPiece.artist, textX, artistTop, scale: smallArtist);
    put(
      PlayerPiece.title,
      textX,
      titleTop,
      scale: mix(
        1,
        PlayerStageLayout.lyricsTitleScale,
        PlayerStageLayout.queueTitleScale,
      ),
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
          heart.height / 2,
    );
    put(
      PlayerPiece.coverBar,
      0,
      at.barTop - q * PlayerTokens.s3,
      opacity: notQueue,
    );
    final double bar = _span(q, 0.4, 0.9);
    put(
      PlayerPiece.queueBar,
      0,
      at.barTop + (1 - bar) * PlayerTokens.s3,
      opacity: bar,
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
      oldDelegate.lineRoom != lineRoom;
}

import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';
import 'pressable.dart';

/// Artwork-led card for carousels and grids.
///
/// The artwork is the object, not a box drawn around it: small corners, a soft
/// contact shadow, and the text set straight on the page.
class AppMediaCard extends StatelessWidget {
  /// The artwork. Clipped and given the card radius by this widget.
  final Widget artwork;

  final String title;
  final String? subtitle;
  final int titleMaxLines;
  final int subtitleMaxLines;

  /// Square edge of the artwork. Also the card's width in a carousel.
  final double size;

  /// Artwork height when it is not square, for the large tile of a mosaic.
  final double? artHeight;

  /// Lets a grid tile fill its cell instead of taking a fixed [size].
  final bool expand;

  /// Small overlay in the artwork's top-right — the pinned marker, a count.
  final Widget? badge;

  final TextAlign textAlign;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const AppMediaCard({
    super.key,
    required this.artwork,
    required this.title,
    this.subtitle,
    this.titleMaxLines = 1,
    this.subtitleMaxLines = 2,
    this.size = 160,
    this.expand = false,
    this.artHeight,
    this.badge,
    this.textAlign = TextAlign.start,
    this.onTap,
    this.onLongPress,
  });

  static const double _titleLine = 1.25;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);

  /// Height a one-line title adds under the artwork, for layouts that have to
  /// line cards up against each other.
  static double captionHeight(BuildContext context) =>
      AppTokens.s2 +
      _scaler(context).scale(AppTokens.cardTitle(context).fontSize!) *
          _titleLine;

  @override
  Widget build(BuildContext context) {
    final art = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: AppTokens.brSm,
        boxShadow: AppTokens.shadowRaised,
      ),
      child: ClipRRect(
        borderRadius: AppTokens.brSm,
        child: expand
            ? AspectRatio(aspectRatio: 1, child: artwork)
            : SizedBox(width: size, height: artHeight ?? size, child: artwork),
      ),
    );

    final artStack = badge == null
        ? art
        : Stack(
            children: [
              art,
              Positioned(
                top: AppTokens.s2,
                right: AppTokens.s2,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                  child: badge,
                ),
              ),
            ],
          );

    final crossAxis = switch (textAlign) {
      TextAlign.center => CrossAxisAlignment.center,
      TextAlign.end => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAxis,
      children: [
        expand ? Flexible(child: artStack) : artStack,
        const SizedBox(height: AppTokens.s2),
        Text(
          title,
          maxLines: titleMaxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: AppTokens.cardTitle(context).copyWith(height: _titleLine),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            maxLines: subtitleMaxLines,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: AppTokens.meta(context),
          ),
        ],
      ],
    );

    final textScaler = _scaler(context);
    final cardContent = MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: column,
    );

    final body =
        expand ? cardContent : SizedBox(width: size, child: cardContent);

    if (onTap == null && onLongPress == null) return body;

    // A card is a large surface, so it carries a little spring overshoot well.
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      spring: AppTokens.springGentle,
      child: body,
    );
  }
}

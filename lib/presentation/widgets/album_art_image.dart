import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../domain/services/cover_path.dart';
import '../../models/song.dart';
import '../../services/cover_refresh_service.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import 'cover_border_trim.dart';
import '../tokens/app_tokens.dart';

/// Maps Player Cover Sizing onto a [BoxFit] so every cover surface reads the
/// setting the same way: autoFit crops to the box, sourceAspect letterboxes.
BoxFit coverFitFor(PlayerCoverSizingMode mode) =>
    mode == PlayerCoverSizingMode.autoFit ? BoxFit.cover : BoxFit.contain;

typedef _DecodedSize = ({int width, int? height});

class AlbumArtImage extends StatefulWidget {
  final String url;
  final String? filename;

  /// Changes when the bytes at a stable local cover path are replaced.
  final Object? cacheVersion;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;
  final int? cacheWidth;
  final int? cacheHeight;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final FilterQuality filterQuality;
  final Duration fadeDuration;

  /// Crops baked-in black bars; see [CoverBorderTrim].
  final bool trimBorders;

  const AlbumArtImage({
    super.key,
    required this.url,
    this.filename,
    this.cacheVersion,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = 0,
    this.placeholder,
    this.errorWidget,
    this.cacheWidth,
    this.cacheHeight,
    this.memCacheWidth,
    this.memCacheHeight,
    this.filterQuality = FilterQuality.medium,
    this.fadeDuration = const Duration(milliseconds: 300),
    this.trimBorders = false,
  });

  @override
  State<AlbumArtImage> createState() => _AlbumArtImageState();
}

class _AlbumArtImageState extends State<AlbumArtImage> {
  Future<String?>? _refreshFuture;
  String? _resolvedUrl;
  int _imageRevision = 0;

  /// Set when the sharp rendition of a remote thumbnail failed to load, so the
  /// URL the server is known to have is tried instead. A clip with no
  /// `maxresdefault` still has to show its art.
  bool _fellBackToSmaller = false;

  /// The sizes each local cover has been decoded at. A bigger copy of the same
  /// cover starts from one still in memory instead of from an empty box.
  static final Map<String, Set<_DecodedSize>> _decodedSizes = {};
  static const int _maxDecodedPaths = 2000;

  /// Below this a cover is only ever decoded to be blurred.
  static const int _smallestPreview = 96;

  /// Fixed per path, so the tree keeps its shape while the image arrives.
  String? _previewPath;
  _DecodedSize? _preview;

  _DecodedSize? _previewFor(String path, int? wanted) {
    if (_previewPath == path) return _preview;
    _previewPath = path;
    _preview = null;
    if (wanted == null) return null;
    for (final size in _decodedSizes[path] ?? const <_DecodedSize>{}) {
      if (size.width >= wanted || size.width <= (_preview?.width ?? 0)) {
        continue;
      }
      if (_inMemory(path, size)) _preview = size;
    }
    return _preview;
  }

  static bool _inMemory(String path, _DecodedSize size) {
    bool held = false;
    // A file's key resolves synchronously, so this has run before the return.
    unawaited(
      ResizeImage(
        FileImage(File(path)),
        width: size.width,
        height: size.height,
      ).obtainKey(ImageConfiguration.empty).then((key) {
        held = PaintingBinding.instance.imageCache.containsKey(key);
      }),
    );
    return held;
  }

  static void _recordDecoded(String path, int? width, int? height) {
    if (width == null || width < _smallestPreview) return;
    if (!_decodedSizes.containsKey(path) &&
        _decodedSizes.length >= _maxDecodedPaths) {
      _decodedSizes.clear();
    }
    (_decodedSizes[path] ??= {}).add((width: width, height: height));
  }

  /// Covers that arrive behind the splash are simply there when it lifts.
  Duration get _fadeDuration => WidgetsBinding.instance.firstFrameRasterized
      ? widget.fadeDuration
      : Duration.zero;

  @override
  void didUpdateWidget(covariant AlbumArtImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.filename != widget.filename) {
      _refreshFuture = null;
      _resolvedUrl = null;
      _fellBackToSmaller = false;
      _imageRevision++;
    } else if (oldWidget.cacheVersion != widget.cacheVersion) {
      // Cover extraction deliberately reuses the song-scoped path. Evict the
      // resized provider too: evicting only FileImage leaves Image.file's
      // cacheWidth variant alive.
      unawaited(_refreshAfterEviction(oldWidget));
      _imageRevision++;
    }
  }

  bool get _canAttemptLazyRefresh =>
      widget.filename != null &&
      _looksLikeSongFile(widget.filename!) &&
      // A recycled tile would otherwise re-enqueue a song we already know has
      // no art, on every rebuild.
      !CoverRefreshService.instance.isSuppressed(widget.filename!);

  void _scheduleLazyRefresh() {
    if (_refreshFuture != null || !_canAttemptLazyRefresh) return;

    _refreshFuture =
        CoverRefreshService.instance.ensureCoverForSong(widget.filename!).then(
      (path) {
        if (!mounted) return path;
        if (path != null && path.isNotEmpty) {
          setState(() {
            _resolvedUrl = path;
          });
        } else if (mounted) {
          // Null can be transient (row not written yet mid-scan); a sticky
          // future would leave this tile blank until the app restarts.
          _refreshFuture = null;
        }
        return path;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty) {
      if (_canAttemptLazyRefresh) {
        _scheduleLazyRefresh();
        return widget.placeholder ?? _buildPlaceholder();
      }
      return _buildError();
    }

    final imageUrl = _resolvedUrl ?? widget.url;
    final bool isLocal = CoverPath.isLocal(imageUrl);

    int? effectiveMemCacheWidth = widget.memCacheWidth;
    int? effectiveMemCacheHeight = widget.memCacheHeight;

    if (effectiveMemCacheWidth == null && effectiveMemCacheHeight == null) {
      final width = widget.width;
      final height = widget.height;
      final hasFiniteWidth = width != null && width.isFinite;
      final hasFiniteHeight = height != null && height.isFinite;
      if (hasFiniteWidth && width < 400) {
        effectiveMemCacheWidth = (width * 2.5).toInt();
      } else if (hasFiniteHeight && height < 400) {
        effectiveMemCacheHeight = (height * 2.5).toInt();
      } else if (hasFiniteWidth) {
        effectiveMemCacheWidth = (width * 2.0).toInt().clamp(100, 1024);
      } else if (hasFiniteHeight) {
        effectiveMemCacheHeight = (height * 2.0).toInt().clamp(100, 1024);
      } else {
        effectiveMemCacheWidth = 1024;
      }
    }

    final filterQuality = widget.filterQuality;

    Widget content;

    if (isLocal) {
      final String path = CoverPath.normalize(imageUrl);

      // No existsSync() pre-check: it ran synchronously on the UI thread for
      // every build of every tile, and errorBuilder below already handles a
      // missing file identically.
      final int? decodeWidth = effectiveMemCacheWidth ?? widget.cacheWidth;
      final int? decodeHeight = effectiveMemCacheHeight ?? widget.cacheHeight;
      final preview = _previewFor(path, decodeWidth);
      content = Image.file(
        File(path),
        key: ValueKey('$path-$_imageRevision'),
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        filterQuality: filterQuality,
        cacheWidth: decodeWidth,
        cacheHeight: decodeHeight,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame != null) _recordDecoded(path, decodeWidth, decodeHeight);
          if (wasSynchronouslyLoaded) return child;
          final Widget arriving = AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: _fadeDuration,
            curve: Curves.easeOut,
            child: child,
          );
          if (preview == null) return arriving;
          return Stack(
            fit: StackFit.passthrough,
            children: [
              Image.file(
                File(path),
                width: widget.width,
                height: widget.height,
                fit: widget.fit,
                filterQuality: filterQuality,
                cacheWidth: preview.width,
                cacheHeight: preview.height,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
              arriving,
            ],
          );
        },
        errorBuilder: (context, error, stackTrace) {
          CoverRefreshService.evictCoverFromImageCache(path);
          _refreshFuture = null;
          _scheduleLazyRefresh();
          return widget.placeholder ?? _buildPlaceholder();
        },
      );
      if (widget.trimBorders) {
        content = CoverBorderTrim(
          path: path,
          width: widget.width,
          height: widget.height,
          child: content,
        );
      }
    } else {
      // A row's 52dp tile asks for the 320px still, not the 1280px one the URL
      // happens to name: that difference is most of this app's image traffic.
      final rendition =
          CoverPath.renditionUrl(imageUrl, wanted: _wantedPixels(context));
      final targetUrl =
          rendition == null || _fellBackToSmaller ? imageUrl : rendition;
      content = Image.network(
        // The resolved URL, not widget.url — otherwise a cover the lazy
        // refresh just found is thrown away on this branch.
        targetUrl,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        filterQuality: filterQuality,
        cacheWidth: effectiveMemCacheWidth ?? widget.cacheWidth,
        cacheHeight: effectiveMemCacheHeight ?? widget.cacheHeight,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) return child;
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: _fadeDuration,
            curve: Curves.easeOut,
            child: child,
          );
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return widget.placeholder ?? _buildPlaceholder();
        },
        errorBuilder: (context, error, stackTrace) {
          if (targetUrl != imageUrl) {
            _fellBackToSmaller = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() {});
            });
            return widget.placeholder ?? _buildPlaceholder();
          }
          return widget.errorWidget ?? _buildError();
        },
      );
    }

    if (widget.borderRadius > 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: content,
      );
    }

    return content;
  }

  /// Device pixels the largest side of this cover has to fill, so a list row
  /// does not pull the same still as the full-size player cover.
  int _wantedPixels(BuildContext context) {
    final width = widget.width;
    final height = widget.height;
    var side = width != null && height != null
        ? (width > height ? width : height)
        : width ?? height ?? 320;
    if (!side.isFinite) side = 320;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return (side * ratio).round().clamp(96, 720);
  }

  Future<void> _refreshAfterEviction(AlbumArtImage image) async {
    await _evictLocalImage(image);
    if (mounted) setState(() {});
  }

  Future<void> _evictLocalImage(AlbumArtImage image) async {
    final path = _localPath(image.url);
    if (path == null) return;

    CoverBorderTrim.forget(path);
    final decoded = _decodedSizes.remove(path);
    _previewPath = null;
    final provider = FileImage(File(path));
    await provider.evict();

    for (final size in decoded ?? const <_DecodedSize>{}) {
      await ResizeImage(provider, width: size.width, height: size.height)
          .evict();
    }
    final dimensions = _cacheDimensions(image);
    if (dimensions.width != null || dimensions.height != null) {
      await ResizeImage(
        provider,
        width: dimensions.width,
        height: dimensions.height,
      ).evict();
    }
  }

  ({int? width, int? height}) _cacheDimensions(AlbumArtImage image) {
    var width = image.memCacheWidth;
    var height = image.memCacheHeight;
    if (width == null && height == null) {
      final w = image.width;
      final h = image.height;
      final hasFiniteWidth = w != null && w.isFinite;
      final hasFiniteHeight = h != null && h.isFinite;
      if (hasFiniteWidth && w < 400) {
        width = (w * 2.5).toInt();
      } else if (hasFiniteHeight && h < 400) {
        height = (h * 2.5).toInt();
      } else if (hasFiniteWidth) {
        width = (w * 2.0).toInt().clamp(100, 1024);
      } else if (hasFiniteHeight) {
        height = (h * 2.0).toInt().clamp(100, 1024);
      } else {
        width = 1024;
      }
    }
    return (
      width: width ?? image.cacheWidth,
      height: height ?? image.cacheHeight,
    );
  }

  String? _localPath(String value) {
    if (!CoverPath.isLocal(value)) return null;
    return CoverPath.normalize(value);
  }

  Widget _buildPlaceholder() {
    return Container(
      width: widget.width,
      height: widget.height,
      color: const Color(0xFF1E1E1E),
    );
  }

  Widget _buildError() {
    return Container(
      width: widget.width,
      height: widget.height,
      color: const Color(0xFF1E1E1E),
      child: const Center(
        child: AppIcon(AppIcons.musicNote, color: AppTokens.fgTertiary),
      ),
    );
  }

  bool _looksLikeSongFile(String value) {
    final lower = value.toLowerCase();
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.heic')) {
      return false;
    }

    return p.extension(lower).isNotEmpty;
  }
}

class StaticAlbumArtImage extends StatelessWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;

  const StaticAlbumArtImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = 0,
    this.placeholder,
    this.errorWidget,
  });

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return _buildErrorWidget();
    }

    final bool isLocal = CoverPath.isLocal(url);

    Widget content;

    // Locals: public fields do not promote, so copy before null checks.
    final w = width;

    if (isLocal) {
      final String path = CoverPath.normalize(url);

      content = Image.file(
        File(path),
        width: width,
        height: height,
        fit: fit,
        filterQuality: FilterQuality.low,
        cacheWidth: w != null && w.isFinite ? (w * 2).toInt() : null,
        errorBuilder: (context, error, stackTrace) {
          return errorWidget ?? _buildErrorWidget();
        },
      );
    } else {
      content = Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        filterQuality: FilterQuality.low,
        cacheWidth: w != null && w.isFinite ? (w * 2).toInt() : null,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return placeholder ?? _buildPlaceholderWidget();
        },
        errorBuilder: (context, error, stackTrace) {
          return errorWidget ?? _buildErrorWidget();
        },
      );
    }

    if (borderRadius > 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: content,
      );
    }

    return content;
  }

  Widget _buildPlaceholderWidget() {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFF1E1E1E),
    );
  }

  Widget _buildErrorWidget() {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFF1E1E1E),
      child: const Center(
        child: AppIcon(AppIcons.musicNote, color: AppTokens.fgTertiary),
      ),
    );
  }
}

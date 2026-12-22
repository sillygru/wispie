import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../domain/services/cover_path.dart';

/// A cover blurred once into a tiny image, then only upscaled.
///
/// A live `ImageFiltered` blur re-runs on every frame the window draws. Baking
/// it at a size the blur has already emptied of detail looks the same.
class BlurredCoverRaster extends StatefulWidget {
  const BlurredCoverRaster({
    super.key,
    required this.url,
    required this.sigma,
    required this.width,
    this.cacheVersion,
  });

  final String url;

  /// Blur strength in logical pixels at the drawn [width].
  final double sigma;
  final double width;
  final Object? cacheVersion;

  @override
  State<BlurredCoverRaster> createState() => _BlurredCoverRasterState();
}

class _BlurredCoverRasterState extends State<BlurredCoverRaster> {
  static const int _rasterWidth = 96;

  ImageStream? _stream;
  late final ImageStreamListener _listener =
      ImageStreamListener(_onImage, onError: (_, __) {});
  ui.Image? _blurred;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(BlurredCoverRaster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.cacheVersion != widget.cacheVersion) {
      _resolve();
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _blurred?.dispose();
    super.dispose();
  }

  void _resolve() {
    if (widget.url.isEmpty) return;
    final ImageProvider source = CoverPath.isLocal(widget.url)
        ? FileImage(File(CoverPath.normalize(widget.url)))
        : NetworkImage(widget.url) as ImageProvider;
    final next = ResizeImage(source, width: _rasterWidth)
        .resolve(createLocalImageConfiguration(context));
    if (next.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
  }

  void _onImage(ImageInfo info, bool _) {
    final image = info.image;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    final sigma = widget.sigma * size.width / widget.width;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..clipRect(Offset.zero & size)
      ..drawImage(
        image,
        Offset.zero,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: TileMode.mirror,
          ),
      );
    final picture = recorder.endRecording();
    final blurred = picture.toImageSync(image.width, image.height);
    picture.dispose();
    info.dispose();
    if (!mounted) {
      blurred.dispose();
      return;
    }
    final previous = _blurred;
    setState(() => _blurred = blurred);
    previous?.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.expand(
        child: RawImage(
          image: _blurred,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        ),
      );
}

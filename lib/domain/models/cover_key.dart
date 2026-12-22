/// Typed identifier for cover and derived caches.
///
/// Replaces nullable `String? coverUrl` + ad-hoc `file://` normalization
/// scattered across waveform, FFmpeg and blur code with one value object.
/// The filename is the app's primary key for user data, so this key
/// is the sole place that knows how cache file names are derived.
class CoverKey {
  final String filename;

  const CoverKey(this.filename);

  /// Normalize a possibly `file://` URI to a filesystem path.
  static String normalizePath(String path) {
    if (path.startsWith('file://')) {
      try {
        return Uri.parse(path).toFilePath();
      } catch (_) {
        return path;
      }
    }
    return path;
  }

  @override
  bool operator ==(Object other) =>
      other is CoverKey && other.filename == filename;

  @override
  int get hashCode => filename.hashCode;

  @override
  String toString() => 'CoverKey($filename)';
}

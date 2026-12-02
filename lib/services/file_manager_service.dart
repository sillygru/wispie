import 'debug_sandbox.dart';
import 'package:crypto/crypto.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:audio_metadata_reader/audio_metadata_reader.dart' as amr;
import 'database_service.dart';
import 'scanner_service.dart';
import '../data/rust/native_command.dart';
import '../domain/models/metadata_field.dart';
import '../models/song.dart';
import 'storage_service.dart';
import 'android_storage_service.dart';
import 'ffmpeg_service.dart';
import 'wispie_cache.dart';

/// An Android document tree a media folder was granted as.
///
/// [rootPath] is the real path the tree resolves to, which is what lets a
/// normal filesystem path be expressed as the tree-relative one SAF wants.
typedef _SafTree = ({String treeUri, String rootPath});

class FileManagerService {
  /// Serializes every tag-writing operation across the whole app.
  ///
  /// The per-file lock below is not enough on its own: the tagging library used
  /// for cover art insists on writing beside the process working directory, so
  /// [_runTagMutation] has to `chdir` — which is process-global, not
  /// isolate-local. Two writes overlapping would have one of them land its
  /// output in the other's temp directory. Everything queues through here.
  static Future<void> _tagWriteChain = Future.value();

  static Future<T> _serializeTagWrite<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _tagWriteChain = _tagWriteChain.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, stack) {
        completer.completeError(e, stack);
      }
    });
    return completer.future;
  }

  Future<RandomAccessFile?> _acquireExclusiveLock(String fileUrl) async {
    try {
      final supportDir = await getSupportDirectory();
      final lockDir = Directory(p.join(supportDir.path, 'file_locks'));
      if (!await lockDir.exists()) {
        await lockDir.create(recursive: true);
      }
      final hash = md5.convert(utf8.encode(fileUrl)).toString();
      final lockFile = File(p.join(lockDir.path, '$hash.lock'));
      final raf = await lockFile.open(mode: FileMode.append);
      await raf.lock(FileLock.exclusive);
      return raf;
    } catch (e) {
      debugPrint('FileManager: failed to acquire lock for $fileUrl: $e');
      return null;
    }
  }

  Future<void> _releaseLock(RandomAccessFile? raf) async {
    if (raf == null) return;
    try {
      await raf.unlock();
    } catch (_) {
      // Best-effort unlock
    }
    try {
      await raf.close();
    } catch (_) {
      // Ignore close errors
    }
  }

  Future<Map<String, String>?> _getMatchingMusicFolder(String fileUrl) async {
    final storage = StorageService();
    final musicFolders = await storage.getMusicFolders();
    for (final folder in musicFolders) {
      final path = folder['path'];
      if (path == null || path.isEmpty) continue;
      if (p.isWithin(path, fileUrl) || p.equals(path, p.dirname(fileUrl))) {
        return folder;
      }
    }
    return null;
  }

  /// Updates the song title in the file metadata.
  Future<void> updateSongTitle(Song song, String newTitle) async {
    debugPrint(
        'FileManager: updateSongTitle called for ${song.filename} -> $newTitle');

    try {
      debugPrint('FileManager: Starting local metadata update...');
      await updateSongMetadata(song, newTitle, song.artist, song.album);
      debugPrint('FileManager: Local metadata update successful');
    } catch (e) {
      debugPrint('FileManager: updateSongTitle failed: $e');
      rethrow;
    }
  }

  Future<Map<MetadataField, String>> readExtraMetadata(Song song) async {
    if (!Song.videoExtensions.contains(p.extension(song.url).toLowerCase())) {
      try {
        final reply = await compute(
          (request) => runCoreCommand('file_workflow', request),
          {'op': 'read_extra_tags', 'path': song.url},
        );
        return MetadataField.fromTags(reply['tags'] as Map);
      } on StateError {
        // FFprobe also handles containers Lofty does not recognize.
      }
    }
    final tags = await FFmpegService().readFormatTags(song.url);
    final reply = runCoreCommand('file_workflow', {
      'op': 'probe_extra_tags',
      'path': song.url,
      'tags': tags,
    });
    return MetadataField.fromTags(reply['tags'] as Map);
  }

  /// Writes embedded text tags without re-encoding the audio.
  Future<({List<String>? genres, double? songDate})> updateSongMetadata(
    Song song,
    String title,
    String artist,
    String album, {
    Map<MetadataField, String> extra = const {},
  }) async {
    final extraTags = {
      for (final entry in extra.entries) entry.key.tag: entry.value
    };
    final libraryValues = extra.isEmpty
        ? const <String, dynamic>{}
        : runCoreCommand('file_workflow', {
            'op': 'edited_library_tags',
            'path': song.url,
            'tags': extraTags,
          });
    await _serializeTagWrite(
      () => _updateTextMetadataSerialized(
        song.url,
        extra.isNotEmpty && title == song.title ? null : title,
        extra.isNotEmpty && artist == song.artist ? null : artist,
        extra.isNotEmpty && album == song.album ? null : album,
        extraTags,
      ),
    );
    return (
      genres: (libraryValues['genres'] as List?)?.cast<String>(),
      songDate: (libraryValues['song_date_epoch_sec'] as num?)?.toDouble(),
    );
  }

  Future<void> _updateTextMetadataSerialized(String fileUrl, String? title,
      String? artist, String? album, Map<String, String> extra) async {
    final lock = await _acquireExclusiveLock(fileUrl);
    try {
      final extension = p.extension(fileUrl).toLowerCase();
      if (extra.isNotEmpty &&
          const {'.mp3', '.flac', '.m4a', '.ogg', '.opus'}
              .contains(extension)) {
        await _updateTextWithNativeTags(fileUrl,
            title: title, artist: artist, album: album, extra: extra);
        return;
      }
      try {
        await _updateTextWithFFmpeg(fileUrl,
            title: title, artist: artist, album: album, extra: extra);
        debugPrint(
            'FileManager: text metadata updated via FFmpeg for $fileUrl');
      } catch (e) {
        // Desktop fallback when ffmpeg is not installed: keep old behaviour
        // rather than failing hard. On mobile ffmpeg is bundled, so rethrow.
        final usesSystem = FFmpegService.usesSystemProcess;
        final available =
            usesSystem ? await FFmpegService().isFFmpegAvailable() : true;
        if (usesSystem && !available) {
          debugPrint(
              'FileManager: FFmpeg unavailable, using the native tag editor: $e');
          await _updateTextWithNativeTags(fileUrl,
              title: title, artist: artist, album: album, extra: extra);
          return;
        }
        rethrow;
      }
    } finally {
      await _releaseLock(lock);
    }
  }

  Future<void> _updateTextWithFFmpeg(String fileUrl,
      {required String? title,
      required String? artist,
      required String? album,
      required Map<String, String> extra}) async {
    final matchingFolder = await _getMatchingMusicFolder(fileUrl);
    final treeUri = matchingFolder?['treeUri'];
    final rootPath = matchingFolder?['path'];

    final tempDir = await Directory.systemTemp.createTemp('gru_text_');
    final ext = p.extension(fileUrl).toLowerCase();
    final tempOut = File(p.join(tempDir.path, 'out$ext'));
    final ffmpeg = FFmpegService();

    try {
      await ffmpeg.updateTextMetadata(
        inputPath: fileUrl,
        outputPath: tempOut.path,
        title: title,
        artist: artist,
        album: album,
        extra: extra,
      );

      final hasAudio = await ffmpeg.hasAudioStream(tempOut.path);
      if (!hasAudio) {
        throw Exception('Validation failed: output has no audio stream');
      }

      if (extra.isNotEmpty) {
        final tags = await ffmpeg.readFormatTags(tempOut.path);
        final actual = runCoreCommand('file_workflow', {
          'op': 'probe_extra_tags',
          'path': tempOut.path,
          'tags': tags,
        })['tags'] as Map;
        for (final entry in extra.entries) {
          if ((actual[entry.key] ?? '') != entry.value) {
            throw StateError(
                'The file format could not save the ${entry.key} tag.');
          }
        }
      }

      if (Platform.isAndroid &&
          treeUri != null &&
          treeUri.isNotEmpty &&
          rootPath != null &&
          rootPath.isNotEmpty) {
        if (!p.isWithin(rootPath, fileUrl) &&
            !p.equals(rootPath, p.dirname(fileUrl))) {
          throw Exception('Source file is outside the music folder.');
        }
        final sourceRelativePath = p.relative(fileUrl, from: rootPath);
        await AndroidStorageService.writeFileFromPath(
          treeUri: treeUri,
          sourceRelativePath: sourceRelativePath,
          sourcePath: tempOut.path,
        );
      } else {
        await replaceFileAtomically(source: tempOut, targetPath: fileUrl);
      }
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _updateTextWithNativeTags(String fileUrl,
      {required String? title,
      required String? artist,
      required String? album,
      required Map<String, String> extra}) async {
    final ext = p.extension(fileUrl).toLowerCase();
    if (Song.videoExtensions.contains(ext)) {
      throw Exception(
          'Text metadata update for video files requires ffmpeg to be installed.');
    }
    final tempDir = await Directory.systemTemp.createTemp('gru_meta_');
    final tempFile = File(p.join(tempDir.path, p.basename(fileUrl)));
    try {
      await File(fileUrl).copy(tempFile.path);
      await _editStagedTags(
        tempFile: tempFile,
        title: title,
        artist: artist,
        album: album,
        extra: extra,
      );

      final hasAudio = await FFmpegService().hasAudioStream(tempFile.path);
      if (!hasAudio) {
        // If ffmpeg is available we validated; if not, skip strict check.
        debugPrint(
            'FileManager: native tag output validation skipped (no ffprobe)');
      }

      if (Platform.isAndroid) {
        final matchingFolder = await _getMatchingMusicFolder(fileUrl);
        final treeUri = matchingFolder?['treeUri'];
        final rootPath = matchingFolder?['path'];
        if (treeUri != null &&
            treeUri.isNotEmpty &&
            rootPath != null &&
            rootPath.isNotEmpty) {
          if (!p.isWithin(rootPath, fileUrl) &&
              !p.equals(rootPath, p.dirname(fileUrl))) {
            throw Exception('Source file is outside the music folder.');
          }
          final sourceRelativePath = p.relative(fileUrl, from: rootPath);
          await AndroidStorageService.writeFileFromPath(
            treeUri: treeUri,
            sourceRelativePath: sourceRelativePath,
            sourcePath: tempFile.path,
          );
          return;
        }
      }
      await replaceFileAtomically(source: tempFile, targetPath: fileUrl);
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Updates lyrics for a song by embedding them into the audio file metadata.
  Future<void> updateLyrics(Song song, String lyricsContent) async {
    return _serializeTagWrite(
        () => _updateLyricsSerialized(song.url, lyricsContent));
  }

  Future<void> _updateLyricsSerialized(String fileUrl, String lyrics) async {
    final lock = await _acquireExclusiveLock(fileUrl);
    try {
      await _updateLyricsWithFFmpeg(fileUrl, lyrics);
      debugPrint("Updated embedded lyrics for $fileUrl");
    } finally {
      await _releaseLock(lock);
    }
  }

  /// Updates the song cover art.
  /// [imagePath] is the path to the new image file. If null, the cover is removed.
  Future<String?> updateSongCover(Song song, String? imagePath) async {
    debugPrint('FileManager: updateSongCover called for ${song.filename}');

    try {
      amr.Picture? newPicture;
      if (imagePath != null) {
        final file = File(imagePath);
        if (!await file.exists()) {
          throw Exception("Image file not found: $imagePath");
        }

        // Basic validation
        final length = await file.length();
        if (length > 10 * 1024 * 1024) {
          // 10MB limit
          throw Exception("Image file too large (max 10MB)");
        }

        final bytes = await file.readAsBytes();

        // Validate image dimensions and format in a separate isolate
        final image = await compute(_decodeImage, bytes);

        if (image == null) {
          throw Exception("Invalid or unsupported image format");
        }
        if (image.width < 50 || image.height < 50) {
          throw Exception("Image too small (minimum 50x50 pixels)");
        }

        final mimeType = _getMimeTypeFromExtension(p.extension(imagePath));

        newPicture = amr.Picture(
          bytes,
          mimeType,
          amr.PictureType.coverFront,
        );
      }

      final ext = p.extension(song.url).toLowerCase();
      final isMp4Container = ext == '.m4a' || ext == '.mp4';

      // 1. Update metadata in the actual song file
      if (isMp4Container) {
        await _updateCoverWithFFmpeg(song.url, imagePath);
      } else {
        await updateMetadataInternal(song.url,
            picture: newPicture, removePicture: imagePath == null);
      }

      // 2. Rebuild the cover cache for this specific song from the actual file
      final coversDir = await ScannerService.coversDirectory();

      final filename = p.basename(song.url);
      final hash = sha1.convert(utf8.encode(filename)).toString();

      // Clean up ALL old cached files for this song
      try {
        final files = await coversDir.list().toList();
        for (final entity in files) {
          if (entity is File) {
            final fname = p.basename(entity.path);
            if (fname.startsWith(hash)) {
              await entity.delete();
            }
          }
        }
      } catch (e) {
        debugPrint("Error cleaning up old covers: $e");
      }

      if (imagePath != null) {
        final songFile = File(song.url);

        String? extractedPath;
        try {
          extractedPath = await ScannerService.extractCoverForFile(
            songFile,
            coversDir,
            filename,
            skipFolderCover: true,
            useFFmpegFallback: true,
          );
        } catch (e) {
          debugPrint(
              'FileManager: re-extraction after metadata write failed: $e');
        }

        if (extractedPath != null) {
          debugPrint(
              'FileManager: verified cover persisted in file → $extractedPath');
          return extractedPath;
        }

        debugPrint(
            'FileManager: extraction could not read back cover, writing bytes directly');
        final ext = p.extension(imagePath).toLowerCase();
        final newCoverFile = File(p.join(coversDir.path, '$hash$ext'));
        await newCoverFile.writeAsBytes(newPicture!.bytes);
        return newCoverFile.path;
      }

      return null;
    } catch (e) {
      debugPrint('FileManager: updateSongCover failed: $e');
      rethrow;
    }
  }

  Future<void> _updateCoverWithFFmpeg(String fileUrl, String? imagePath) async {
    final matchingFolder = await _getMatchingMusicFolder(fileUrl);
    final treeUri = matchingFolder?['treeUri'];
    final rootPath = matchingFolder?['path'];

    final tempDir = await Directory.systemTemp.createTemp('gru_ffmpeg_');
    final ext = p.extension(fileUrl).toLowerCase();

    // Prepare the standardized input image (JPEG)
    File? standardizedImageFile;
    if (imagePath != null) {
      try {
        final originalImage = File(imagePath);
        final bytes = await originalImage.readAsBytes();

        // Decode and re-encode as JPEG to ensure standard format
        // This avoids issues where FFmpeg might produce incompatible MJPEG streams
        // or fail with certain input formats (e.g. some PNGs)
        final image = await compute(_decodeImage, bytes);
        if (image != null) {
          // Normalize size if too large (optional optimization, max 1000px)
          img.Image processedImage = image;
          if (processedImage.width > 1000 || processedImage.height > 1000) {
            processedImage = img.copyResize(processedImage,
                width:
                    processedImage.width > processedImage.height ? 1000 : null,
                height:
                    processedImage.height > processedImage.width ? 1000 : null,
                maintainAspect: true);
          }

          final jpgBytes = img.encodeJpg(processedImage, quality: 90);
          standardizedImageFile = File(p.join(tempDir.path, 'cover_std.jpg'));
          await standardizedImageFile.writeAsBytes(jpgBytes);
        }
      } catch (e) {
        debugPrint('FileManager: Failed to standardize image: $e');
        // Fallback to original path if conversion fails
      }
    }

    final tempOut = File(p.join(tempDir.path, 'out$ext'));
    final ffmpeg = FFmpegService();

    try {
      await ffmpeg.embedCover(
        inputPath: fileUrl,
        outputPath: tempOut.path,
        imagePath: standardizedImageFile?.path ?? imagePath,
      );

      if (Platform.isAndroid &&
          treeUri != null &&
          treeUri.isNotEmpty &&
          rootPath != null &&
          rootPath.isNotEmpty) {
        if (!p.isWithin(rootPath, fileUrl) &&
            !p.equals(rootPath, p.dirname(fileUrl))) {
          throw Exception('Source file is outside the music folder.');
        }
        final sourceRelativePath = p.relative(fileUrl, from: rootPath);
        await AndroidStorageService.writeFileFromPath(
          treeUri: treeUri,
          sourceRelativePath: sourceRelativePath,
          sourcePath: tempOut.path,
        );
      } else {
        await replaceFileAtomically(source: tempOut, targetPath: fileUrl);
      }
    } finally {
      await tempDir.delete(recursive: true);
    }
  }

  Future<void> _updateLyricsWithFFmpeg(String fileUrl, String lyrics) async {
    final matchingFolder = await _getMatchingMusicFolder(fileUrl);
    final treeUri = matchingFolder?['treeUri'];
    final rootPath = matchingFolder?['path'];

    final tempDir = await Directory.systemTemp.createTemp('gru_lyrics_');
    final ext = p.extension(fileUrl).toLowerCase();
    final tempOut = File(p.join(tempDir.path, 'out$ext'));
    final ffmpeg = FFmpegService();

    try {
      await ffmpeg.embedLyrics(
        inputPath: fileUrl,
        outputPath: tempOut.path,
        lyrics: lyrics,
      );

      final hasAudio = await ffmpeg.hasAudioStream(tempOut.path);
      if (!hasAudio) {
        throw Exception('Validation failed: output has no audio stream');
      }

      if (Platform.isAndroid &&
          treeUri != null &&
          treeUri.isNotEmpty &&
          rootPath != null &&
          rootPath.isNotEmpty) {
        if (!p.isWithin(rootPath, fileUrl) &&
            !p.equals(rootPath, p.dirname(fileUrl))) {
          throw Exception('Source file is outside the music folder.');
        }
        final sourceRelativePath = p.relative(fileUrl, from: rootPath);
        await AndroidStorageService.writeFileFromPath(
          treeUri: treeUri,
          sourceRelativePath: sourceRelativePath,
          sourcePath: tempOut.path,
        );
      } else {
        await replaceFileAtomically(source: tempOut, targetPath: fileUrl);
      }
    } finally {
      await tempDir.delete(recursive: true);
    }
  }

  /// Gets the bytes for exporting the song cover (as JPG).
  Future<Uint8List> getCoverExportBytes(Song song) async {
    if (song.coverUrl == null) {
      throw Exception("No cover available to export");
    }

    final coverFile = File(song.coverUrl!);
    if (!await coverFile.exists()) {
      throw Exception("Cover file not found at ${song.coverUrl}");
    }

    try {
      // Decode the image to ensure it's valid and to re-encode as JPG
      final bytes = await coverFile.readAsBytes();

      // Run heavy image processing in an isolate
      return await compute(_processImageForExport, bytes);
    } catch (e) {
      throw Exception("Failed to export cover: $e");
    }
  }

  /// Exports the current song cover to the specified path.
  Future<void> exportSongCover(Song song, String destinationPath) async {
    final jpgBytes = await getCoverExportBytes(song);
    await File(destinationPath).writeAsBytes(jpgBytes);
  }

  /// Fixes the song cover by trimming black borders and cropping to a square.
  /// Returns a list of fixed image options.
  /// The first option is the standard auto-crop.
  /// Subsequent options are alternatives (e.g., symmetrical crop).
  Future<List<Uint8List>> getFixedCoverOptions(Song song) async {
    if (song.coverUrl == null) {
      throw Exception("No cover available to fix");
    }

    final coverFile = File(song.coverUrl!);
    if (!await coverFile.exists()) {
      throw Exception("Cover file not found at ${song.coverUrl}");
    }

    try {
      final bytes = await coverFile.readAsBytes();
      return await compute(_processFixOptions, bytes);
    } catch (e) {
      throw Exception("Failed to fix cover: $e");
    }
  }

  // Top-level function for compute
  static img.Image? _decodeImage(Uint8List bytes) {
    try {
      return img.decodeImage(bytes);
    } catch (e) {
      return null;
    }
  }

  // Top-level function for compute
  static Uint8List _processImageForExport(Uint8List bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) {
      throw Exception("Could not decode cover image");
    }
    // Encode as JPG with 85% quality
    return Uint8List.fromList(img.encodeJpg(image, quality: 85));
  }

  // Top-level function for compute
  static List<Uint8List> _processFixOptions(Uint8List bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) {
      throw Exception("Could not decode cover image");
    }

    // 1. Detect Content Bounding Box
    int minX = image.width;
    int minY = image.height;
    int maxX = 0;
    int maxY = 0;

    bool foundContent = false;
    const threshold = 45; // Tolerance for "black"/noise

    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final pixel = image.getPixel(x, y);
        // Access r, g, b directly from pixel
        if (pixel.r > threshold || pixel.g > threshold || pixel.b > threshold) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
          foundContent = true;
        }
      }
    }

    // Helper to square crop and encode
    Uint8List squareCropAndEncode(img.Image imgToCrop) {
      img.Image cropped = imgToCrop;
      if (cropped.width != cropped.height) {
        int size =
            cropped.width < cropped.height ? cropped.width : cropped.height;
        int xOffset = (cropped.width - size) ~/ 2;
        int yOffset = (cropped.height - size) ~/ 2;

        cropped = img.copyCrop(cropped,
            x: xOffset, y: yOffset, width: size, height: size);
      }
      return Uint8List.fromList(img.encodeJpg(cropped, quality: 85));
    }

    if (!foundContent) {
      // If all black, just return original squared
      return [squareCropAndEncode(image)];
    }

    final results = <Uint8List>[];

    // --- Option 1: Standard (Crop to detected content) ---
    img.Image standardCrop = image;
    final trimWidth = maxX - minX + 1;
    final trimHeight = maxY - minY + 1;

    // Only crop if we actually found borders to remove
    if (trimWidth < image.width || trimHeight < image.height) {
      standardCrop = img.copyCrop(image,
          x: minX, y: minY, width: trimWidth, height: trimHeight);
    }
    results.add(squareCropAndEncode(standardCrop));

    // --- Option 2: Symmetrical Crop ---
    // Useful for cases where one side has a black border and the other has a blur/noise
    // but we want to crop symmetrically based on the detected border.

    int leftInset = minX;
    int rightInset = image.width - 1 - maxX;
    int topInset = minY;
    int bottomInset = image.height - 1 - maxY;

    int symH = max(leftInset, rightInset);
    int symV = max(topInset, bottomInset);

    // Only add if it yields a different crop rectangle than the standard one
    // Standard crop rect: x=minX, y=minY, w=trimWidth, h=trimHeight
    // Symmetrical crop rect: x=symH, y=symV, w=image.width-2*symH, h=image.height-2*symV

    bool isDifferent = (leftInset != symH) ||
        (rightInset != symH) ||
        (topInset != symV) ||
        (bottomInset != symV);

    if (isDifferent) {
      // Ensure we don't crop everything away
      if (2 * symH < image.width && 2 * symV < image.height) {
        final symWidth = image.width - 2 * symH;
        final symHeight = image.height - 2 * symV;

        final symCrop = img.copyCrop(image,
            x: symH, y: symV, width: symWidth, height: symHeight);
        results.add(squareCropAndEncode(symCrop));
      }
    }

    return results;
  }

  String _getMimeTypeFromExtension(String extension) {
    switch (extension.toLowerCase()) {
      case '.png':
        return 'image/png';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.bmp':
        return 'image/bmp';
      default:
        return 'image/jpeg';
    }
  }

  @visibleForTesting
  Future<void> updateMetadataInternal(String fileUrl,
      {String? title,
      String? artist,
      String? album,
      amr.Picture? picture,
      bool removePicture = false}) {
    return _serializeTagWrite(() => _updateMetadataInternalSerialized(
          fileUrl,
          title: title,
          artist: artist,
          album: album,
          picture: picture,
          removePicture: removePicture,
        ));
  }

  Future<void> _updateMetadataInternalSerialized(String fileUrl,
      {String? title,
      String? artist,
      String? album,
      amr.Picture? picture,
      bool removePicture = false}) async {
    try {
      final lock = await _acquireExclusiveLock(fileUrl);
      try {
        final tempDir = await Directory.systemTemp.createTemp('gru_meta_');
        final tempFile = File(p.join(tempDir.path, p.basename(fileUrl)));
        try {
          await File(fileUrl).copy(tempFile.path);

          await _editStagedTags(
            tempFile: tempFile,
            title: title,
            artist: artist,
            album: album,
            picture: picture,
            removePicture: removePicture,
          );

          if (Platform.isAndroid) {
            final matchingFolder = await _getMatchingMusicFolder(fileUrl);
            final treeUri = matchingFolder?['treeUri'];
            final rootPath = matchingFolder?['path'];
            if (treeUri != null &&
                treeUri.isNotEmpty &&
                rootPath != null &&
                rootPath.isNotEmpty) {
              if (!p.isWithin(rootPath, fileUrl) &&
                  !p.equals(rootPath, p.dirname(fileUrl))) {
                throw Exception('Source file is outside the music folder.');
              }

              final sourceRelativePath = p.relative(fileUrl, from: rootPath);
              await AndroidStorageService.writeFileFromPath(
                treeUri: treeUri,
                sourceRelativePath: sourceRelativePath,
                sourcePath: tempFile.path,
              );

              debugPrint("Successfully updated metadata for $fileUrl");
              return;
            }
          }

          await replaceFileAtomically(source: tempFile, targetPath: fileUrl);
          debugPrint("Successfully updated metadata for $fileUrl");
        } finally {
          try {
            await tempDir.delete(recursive: true);
          } catch (_) {
            // Best-effort cleanup.
          }
        }
      } finally {
        await _releaseLock(lock);
      }
    } catch (e) {
      throw Exception("Failed to update song metadata: $e");
    }
  }

  /// Swaps [source] into [targetPath] without ever writing through the target's
  /// existing inode.
  ///
  /// This is what makes it safe to edit the song that is currently playing:
  /// `rename` replaces the directory entry, so a player holding the old file
  /// open keeps streaming it to the end of the track instead of reading bytes
  /// that change under it. Copying over the target would corrupt playback.
  ///
  /// The staging file is a sibling of the target so the rename stays within one
  /// filesystem — renaming across devices fails.
  @visibleForTesting
  Future<void> replaceFileAtomically({
    required File source,
    required String targetPath,
  }) async {
    try {
      await compute(
        (request) => runCoreCommand('file_workflow', request),
        {'op': 'replace', 'source': source.path, 'path': targetPath},
      );
    } on StateError catch (error) {
      throw FileSystemException(error.message, targetPath);
    }
  }

  Future<void> _editStagedTags({
    required File tempFile,
    String? title,
    String? artist,
    String? album,
    Map<String, String> extra = const {},
    amr.Picture? picture,
    bool removePicture = false,
  }) async {
    if (title == null &&
        artist == null &&
        album == null &&
        extra.isEmpty &&
        picture == null &&
        !removePicture) {
      return;
    }
    final bytes = picture == null ? null : Uint8List.fromList(picture.bytes);
    await compute(
      (request) => runCoreCommand('file_workflow', request, bytes: bytes),
      {
        'op': 'edit_tags',
        'path': tempFile.path,
        'title': title,
        'artist': artist,
        'album': album,
        'extra': extra,
        'remove_picture': removePicture,
      },
    );
  }

  Future<void> renameSong(Song song, String newTitle) =>
      renameSongToFilename(song, '$newTitle${p.extension(song.url)}');

  /// Renames a song file to [newFilename], extension included, and carries
  /// every filename-keyed database row onto it.
  ///
  /// The bulk path renames straight to a filename rather than to a stem, so
  /// that the same string the planner produced is the string that lands on
  /// disk. Re-appending the extension by hand at the call site is how the
  /// doubled `.mp3.mp3` bug happened.
  Future<void> renameSongToFilename(Song song, String newFilename) async {
    await renameFileOnDisk(song, newFilename);

    // DatabaseService.renameFile has already migrated the dependent rows.
    await DatabaseService.instance.renameFile(song.filename, newFilename);

    debugPrint("Successfully renamed ${song.filename} to $newFilename");
  }

  /// Renames the file only, leaving the database alone.
  ///
  /// A batch renames every file first and then migrates every row in two
  /// transactions, rather than paying a commit per song. Splitting the two is
  /// only safe if the caller always follows up with
  /// [DatabaseService.renameFiles] for exactly the files it renamed here —
  /// including after a cancellation, or the library points at names that no
  /// longer exist on disk.
  Future<void> renameFileOnDisk(Song song, String newFilename) async {
    final oldPath = song.url;
    final newPath = p.join(p.dirname(oldPath), newFilename);

    // The existence check has to skip the case-only case: on a case-insensitive
    // volume `Song.mp3` and `song.mp3` are the same file, so this reports a
    // collision against the file we are renaming.
    if (newPath.toLowerCase() != oldPath.toLowerCase() &&
        await fileExistsAt(newPath)) {
      throw Exception("A file with that name already exists in this folder.");
    }

    await _renameOnDisk(oldPath, newFilename);
  }

  /// Performs the actual filesystem rename, going through SAF when the folder
  /// was granted as a document tree.
  Future<void> _renameOnDisk(String oldPath, String newFilename) async {
    final tree = await _safTreeFor(oldPath);

    try {
      await _renameEntry(tree, oldPath, newFilename);
    } on Object catch (e) {
      if (!_isCaseOnlyChange(oldPath, newFilename)) rethrow;
      // SAF's DocumentFile.renameTo rejects a change that only swaps case, and
      // so does any case-insensitive volume. Hopping through a temp name is the
      // only way to land on one.
      debugPrint('Retrying case-only rename via temp name: $e');
      await _renameViaTempName(tree, oldPath, newFilename);
    }
  }

  /// Whether something already occupies [path].
  ///
  /// Exists because the two ways of addressing a media file disagree about who
  /// can see it. A folder granted through SAF is a document tree, and
  /// `dart:io` reports "absent" for files in it on a device holding no storage
  /// permission — so a collision check built on `File.exists` is a silent
  /// no-op there, while the rename that follows goes through
  /// `DocumentFile.renameTo` and will happily replace whatever was in the way.
  ///
  /// Asking the same layer that performs the write is the only way for the
  /// check and the write to agree.
  Future<bool> fileExistsAt(String path) async {
    final tree = await _safTreeFor(path);
    if (tree != null) {
      return AndroidStorageService.fileExists(
        treeUri: tree.treeUri,
        relativePath: p.relative(path, from: tree.rootPath),
      );
    }
    return File(path).exists();
  }

  /// The SAF tree holding [oldPath], or null when the folder has a real path we
  /// can address directly.
  ///
  /// A file outside every tracked folder, or one in a folder granted before SAF
  /// was required, is simply addressed with [dart:io] like any other platform.
  Future<_SafTree?> _safTreeFor(String oldPath) async {
    if (!Platform.isAndroid) return null;

    final matchingFolder = await _getMatchingMusicFolder(oldPath);
    final treeUri = matchingFolder?['treeUri'];
    final rootPath = matchingFolder?['path'];
    if (treeUri == null || treeUri.isEmpty || rootPath == null) return null;

    if (!p.isWithin(rootPath, oldPath) &&
        !p.equals(rootPath, p.dirname(oldPath))) {
      throw Exception('Source file is outside the music folder.');
    }
    return (treeUri: treeUri, rootPath: rootPath);
  }

  Future<void> _renameViaTempName(
    _SafTree? tree,
    String oldPath,
    String newFilename,
  ) async {
    final tempName = '.wispie_rename_${DateTime.now().microsecondsSinceEpoch}';
    final tempPath = p.join(p.dirname(oldPath), tempName);

    await _renameEntry(tree, oldPath, tempName);
    try {
      await _renameEntry(tree, tempPath, newFilename);
    } on Object {
      // Put the file back rather than leaving temp litter behind. The target
      // name was never occupied, so the original is the safest resting place.
      try {
        await _renameEntry(tree, tempPath, p.basename(oldPath));
      } catch (_) {
        debugPrint('Could not restore $oldPath from $tempPath after failure');
      }
      rethrow;
    }
  }

  Future<void> _renameEntry(
    _SafTree? tree,
    String path,
    String newName,
  ) async {
    if (tree != null) {
      await AndroidStorageService.renameFile(
        treeUri: tree.treeUri,
        sourceRelativePath: p.relative(path, from: tree.rootPath),
        newName: newName,
      );
      return;
    }
    try {
      await compute(
        (request) => runCoreCommand('file_workflow', request),
        {'op': 'move_song', 'path': path, 'new_filename': newName},
      );
    } on StateError catch (error) {
      throw FileSystemException(error.message, path);
    }
  }

  static bool _isCaseOnlyChange(String oldPath, String newFilename) =>
      oldPath.toLowerCase() ==
      p.join(p.dirname(oldPath), newFilename).toLowerCase();

  /// Copies [sourcePath] to [destinationPath], which must sit inside one of the
  /// tracked music folders.
  ///
  /// Filesystem only — no database, no library state. The caller has to be able
  /// to read the replacement's metadata off disk before deciding what it means,
  /// so nothing here may run ahead of that.
  ///
  /// [overwrite] lets the copy take the place of a file already at
  /// [destinationPath]. The write goes to a temporary neighbour that is then
  /// renamed over the target, so a failed copy leaves the file that was there
  /// untouched.
  Future<void> copySongFile(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException('The replacement file is missing', sourcePath);
    }
    if (!overwrite && await File(destinationPath).exists()) {
      throw FileSystemException(
          'A file already exists at the destination', destinationPath);
    }

    if (Platform.isAndroid) {
      final matchingFolder = await _getMatchingMusicFolder(destinationPath);
      final treeUri = matchingFolder?['treeUri'];
      final rootPath = matchingFolder?['path'];
      if (treeUri != null && treeUri.isNotEmpty && rootPath != null) {
        if (!p.isWithin(rootPath, destinationPath) &&
            !p.equals(rootPath, p.dirname(destinationPath))) {
          throw Exception('Destination is outside the music folder.');
        }
        // The platform side writes through a temp document and replaces the
        // existing one itself.
        await AndroidStorageService.writeFileFromPath(
          treeUri: treeUri,
          sourceRelativePath: p.relative(destinationPath, from: rootPath),
          sourcePath: sourcePath,
        );
        return;
      }
    }

    if (!overwrite) {
      await source.copy(destinationPath);
      return;
    }

    await replaceFileAtomically(source: source, targetPath: destinationPath);
  }

  /// Deletes a song file from the filesystem.
  Future<void> deleteSongFile(Song song) async {
    if (Platform.isAndroid) {
      final matchingFolder = await _getMatchingMusicFolder(song.url);
      final treeUri = matchingFolder?['treeUri'];
      final rootPath = matchingFolder?['path'];
      if (treeUri != null && treeUri.isNotEmpty && rootPath != null) {
        if (!p.isWithin(rootPath, song.url) &&
            !p.equals(rootPath, p.dirname(song.url))) {
          throw Exception('Source file is outside the music folder.');
        }
        final sourceRelativePath = p.relative(song.url, from: rootPath);
        await AndroidStorageService.deleteFile(
          treeUri: treeUri,
          sourceRelativePath: sourceRelativePath,
        );
        debugPrint("Deleted file: ${song.url}");
        return;
      }
    }

    final file = File(song.url);
    if (await file.exists()) {
      await file.delete();
      debugPrint("Deleted file: ${song.url}");
    } else {
      throw Exception("File does not exist: ${song.url}");
    }
  }

  /// Cache key for [song]'s square notification cover. Both the peek and the
  /// create path go through here so they can never disagree about the name.
  static String? notificationCoverKey(Song song) {
    final coverUrl = song.coverUrl;
    if (coverUrl == null || coverUrl.isEmpty) return null;
    return p.basename(coverUrl).replaceAll(RegExp(r'[^\w\-]'), '_');
  }

  /// Keys currently present in the notification-cover cache directory, plus the
  /// [WispieCache.notificationGeneration] the listing was taken at.
  static Set<String>? _notifCoverIndex;
  static int _notifCoverIndexGeneration = -1;
  static Future<void>? _notifCoverIndexLoad;

  static bool get _notifCoverIndexIsFresh =>
      _notifCoverIndex != null &&
      _notifCoverIndexGeneration == WispieCache.instance.notificationGeneration;

  /// Lists the notification-cover cache once so [peekNotificationCover] can
  /// answer without touching the filesystem. A queue rebuild asks about every
  /// song in the library, and one listing is cheaper than a `File.exists` each.
  static Future<void> primeNotificationCoverIndex() {
    if (_notifCoverIndexIsFresh) return Future<void>.value();
    return _notifCoverIndexLoad ??= _loadNotificationCoverIndex().whenComplete(
      () => _notifCoverIndexLoad = null,
    );
  }

  static Future<void> _loadNotificationCoverIndex() async {
    // Read the generation before listing: anything invalidated mid-listing then
    // leaves the index stale rather than falsely fresh.
    final generation = WispieCache.instance.notificationGeneration;
    final keys = <String>{};
    try {
      final dir = await WispieCache.instance.notificationCoverDirectory();
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.endsWith('.jpg')) continue;
        keys.add(name.substring(0, name.length - 4));
      }
    } catch (e) {
      debugPrint('Failed to index notification covers: $e');
    }
    _notifCoverIndex = keys;
    _notifCoverIndexGeneration = generation;
  }

  /// The already-cached square cover for [song], or null when one still has to
  /// be produced. Synchronous and I/O-free — safe to call per queue entry.
  ///
  /// Callers that get null should fall back to the raw `song.coverUrl` and let
  /// the passive warmer produce the square version for a later session.
  static String? peekNotificationCover(Song song, PlayerCoverSizingMode mode) {
    if (song.coverUrl == null || song.coverUrl!.isEmpty) return null;
    if (mode != PlayerCoverSizingMode.autoFit) return song.coverUrl;

    if (!_notifCoverIndexIsFresh) return null;
    final key = notificationCoverKey(song);
    if (key == null || !_notifCoverIndex!.contains(key)) return null;

    final dir = WispieCache.instance.notificationCoverDirectorySync();
    if (dir == null) return null;
    return p.join(dir.path, '$key.jpg');
  }

  Future<String?> getOrCreateNotificationCover(
    Song song,
    PlayerCoverSizingMode mode,
  ) async {
    if (song.coverUrl == null || song.coverUrl!.isEmpty) {
      return null;
    }

    if (mode != PlayerCoverSizingMode.autoFit) {
      return song.coverUrl;
    }

    final songFilename = notificationCoverKey(song)!;
    final cachedFile =
        await WispieCache.instance.notificationCoverFile(songFilename);

    if (await cachedFile.exists()) {
      _notifCoverIndex?.add(songFilename);
      return cachedFile.path;
    }

    try {
      final originalFile = File(song.coverUrl!);
      if (!await originalFile.exists()) {
        return song.coverUrl;
      }

      final bytes = await originalFile.readAsBytes();
      final processed = await compute(
        _processNotificationCover,
        bytes,
      );

      await cachedFile.writeAsBytes(processed);
      _notifCoverIndex?.add(songFilename);
      return cachedFile.path;
    } catch (e) {
      debugPrint('Failed to create notification cover: $e');
      return song.coverUrl;
    }
  }

  /// Notification and lock-screen art is displayed small; anything larger than
  /// this only costs encode time and cache space.
  static const int _notificationCoverMaxSize = 640;

  static Uint8List _processNotificationCover(Uint8List bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) {
      return bytes;
    }

    final size = image.width < image.height ? image.width : image.height;
    final x = (image.width - size) ~/ 2;
    final y = (image.height - size) ~/ 2;

    var cropped = img.copyCrop(
      image,
      x: x,
      y: y,
      width: size,
      height: size,
    );

    if (size > _notificationCoverMaxSize) {
      cropped = img.copyResize(
        cropped,
        width: _notificationCoverMaxSize,
        height: _notificationCoverMaxSize,
        interpolation: img.Interpolation.average,
      );
    }

    return Uint8List.fromList(img.encodeJpg(cropped, quality: 90));
  }
}

/// Everything [_runTagMutation] needs, in a form that crosses an isolate
/// boundary — paths and bytes only, no `File`, `Directory` or plugin types.

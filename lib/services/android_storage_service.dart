import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

class AndroidTreeSelection {
  final String treeUri;
  final String? path;

  const AndroidTreeSelection({required this.treeUri, this.path});
}

class AndroidStorageService {
  static const MethodChannel _channel = MethodChannel('wispie/storage');
  static int? _cachedSdkInt;

  /// Same as [getSdkInt] but preserves unknown as null instead of 0.
  /// Null means non-Android or the platform channel failed.
  static Future<int?> getSdkIntOrNull() async {
    if (_cachedSdkInt != null) return _cachedSdkInt == 0 ? null : _cachedSdkInt;
    if (!Platform.isAndroid) return null;
    try {
      final sdk = await _channel.invokeMethod<int>('getSdkInt');
      if (sdk == null || sdk <= 0) return null;
      _cachedSdkInt = sdk;
      return sdk;
    } catch (e) {
      debugPrint('Failed to get Android SDK version: $e');
      return null;
    }
  }

  static Future<AndroidTreeSelection?> pickTree() async {
    if (!Platform.isAndroid) return null;
    final result = await _channel.invokeMethod<dynamic>('pickTree');
    if (result == null) return null;

    final map = Map<String, dynamic>.from(result as Map);
    final treeUri = map['treeUri'] as String?;
    if (treeUri == null || treeUri.isEmpty) return null;

    return AndroidTreeSelection(
      treeUri: treeUri,
      path: map['path'] as String?,
    );
  }

  static Future<void> renameFile({
    required String treeUri,
    required String sourceRelativePath,
    required String newName,
  }) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('renameFile', {
      'treeUri': treeUri,
      'sourceRelativePath': sourceRelativePath,
      'newName': newName,
    });
  }

  static Future<void> deleteFile({
    required String treeUri,
    required String sourceRelativePath,
  }) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('deleteFile', {
      'treeUri': treeUri,
      'sourceRelativePath': sourceRelativePath,
    });
  }

  /// Whether a file already exists at [relativePath] inside [treeUri].
  ///
  /// `dart:io` cannot answer this for a SAF-backed tree, so a caller checking
  /// for a name collision with `File.exists()` gets `false` on a device that
  /// holds only a tree grant. Returns false off Android.
  static Future<bool> fileExists({
    required String treeUri,
    required String relativePath,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('fileExists', {
            'treeUri': treeUri,
            'relativePath': relativePath,
          }) ??
          false;
    } on PlatformException catch (e) {
      // A revoked grant surfaces here. Report "free" and let the rename fail on
      // its own terms, rather than refusing every name in the batch.
      debugPrint('fileExists failed for $relativePath: ${e.message}');
      return false;
    }
  }

  static Future<void> writeFileFromPath({
    required String treeUri,
    required String sourceRelativePath,
    required String sourcePath,
  }) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('writeFileFromPath', {
      'treeUri': treeUri,
      'sourceRelativePath': sourceRelativePath,
      'sourcePath': sourcePath,
    });
  }
}

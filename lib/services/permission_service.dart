import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

import 'android_storage_service.dart';

class PermissionService {
  static final PermissionService instance = PermissionService._internal();

  PermissionService._internal();

  factory PermissionService() => instance;

  /// Checks whether storage permission is currently granted.
  ///
  /// On Android 10 and lower (SDK < 30), MANAGE_EXTERNAL_STORAGE does not exist,
  /// so standard storage permission (READ/WRITE_EXTERNAL_STORAGE) is checked.
  /// On Android 11 and higher (SDK >= 30), MANAGE_EXTERNAL_STORAGE is checked first,
  /// with a fallback to media/storage permissions.
  /// An unknown SDK (channel failure) falls back to the legacy storage check,
  /// since requesting MANAGE_EXTERNAL_STORAGE can never grant on API <= 29.
  Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return true;
    }

    if (Platform.isIOS) {
      final status = await Permission.photos.status;
      return status.isGranted || status.isLimited;
    }

    final sdk = await AndroidStorageService.getSdkIntOrNull();
    if (sdk == null || sdk < 30) {
      return await Permission.storage.isGranted;
    }

    final statusManage = await Permission.manageExternalStorage.status;
    if (statusManage.isGranted) {
      return true;
    }

    final statusStorage = await Permission.storage.status;
    final statusAudio = await Permission.audio.status;
    return statusStorage.isGranted || statusAudio.isGranted;
  }

  /// Requests storage permission suitable for the current Android version.
  ///
  /// On Android 10 and lower (SDK < 30), requests standard storage permission.
  /// On Android 11 and higher (SDK >= 30), requests MANAGE_EXTERNAL_STORAGE.
  /// Unknown SDK falls back to the legacy request for the same reason as above.
  Future<bool> requestStoragePermission() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return true;
    }

    if (Platform.isIOS) {
      final status = await Permission.photos.request();
      return status.isGranted || status.isLimited;
    }

    final sdk = await AndroidStorageService.getSdkIntOrNull();
    if (sdk == null || sdk < 30) {
      final status = await Permission.storage.request();
      return status.isGranted;
    }

    final statusManage = await Permission.manageExternalStorage.request();
    if (statusManage.isGranted) {
      return true;
    }

    final statusAudio = await Permission.audio.request();
    if (statusAudio.isGranted) {
      return true;
    }

    final statusStorage = await Permission.storage.request();
    return statusStorage.isGranted;
  }

  /// Checks if storage permission has been permanently denied.
  Future<bool> isStoragePermissionPermanentlyDenied() async {
    if (!Platform.isAndroid) {
      return false;
    }

    final sdk = await AndroidStorageService.getSdkIntOrNull();
    if (sdk == null || sdk < 30) {
      return await Permission.storage.isPermanentlyDenied;
    }

    return await Permission.manageExternalStorage.isPermanentlyDenied;
  }

  /// MANAGE_EXTERNAL_STORAGE ("All files access") only exists on API 30+.
  /// Returns null when the concept does not apply (non-Android, API < 30, or
  /// unknown SDK) so callers can hide the affordance.
  Future<bool?> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return null;
    final sdk = await AndroidStorageService.getSdkIntOrNull();
    if (sdk == null || sdk < 30) return null;
    return Permission.manageExternalStorage.isGranted;
  }

  /// Opens the system "All files access" page for this app on API 30+.
  Future<bool> requestAllFilesAccess() async {
    if (!Platform.isAndroid) return false;
    final status = await Permission.manageExternalStorage.request();
    return status.isGranted;
  }

  /// Ensures notification permission is granted where required. Returns true
  /// if notifications can be shown. Never throws. No-op on non-Android or
  /// API < 33, and on `permanentlyDenied` returns false without looping.
  Future<bool> ensureNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    final sdk = await AndroidStorageService.getSdkIntOrNull();
    if (sdk == null || sdk < 33) return true;
    final status = await Permission.notification.status;
    if (status.isGranted) return true;
    if (status.isPermanentlyDenied) return false;
    final requested = await Permission.notification.request();
    return requested.isGranted;
  }
}

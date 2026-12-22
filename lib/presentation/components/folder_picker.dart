import 'package:flutter/widgets.dart';

import '../../services/storage_service.dart';
import 'app_feedback.dart';
import '../../l10n/l10n.dart';

typedef PickedFolder = ({
  String path,
  String? treeUri,
  String? iosBookmarkId,
  String? platform,
});

/// Asks for a folder and reports why it cannot be used. Null when there is
/// nothing to add, including when the user cancels.
Future<PickedFolder?> pickFolder(
  BuildContext context,
  StorageService storage,
) async {
  final Map<String, String>? selection;
  try {
    selection = await storage.pickMusicFolder(context);
  } on FolderPickerUnavailable catch (e) {
    if (context.mounted) appSnack(context, e.userFacingHint);
    return null;
  }
  if (selection == null) return null;
  final path = selection['path'] ?? '';
  if (path.isEmpty) {
    if (context.mounted) {
      appSnack(context, context.l10n.setupUnableToAccessFolder);
    }
    return null;
  }
  return (
    path: path,
    treeUri: selection['treeUri'],
    iosBookmarkId: selection['iosBookmarkId'],
    platform: selection['platform'],
  );
}

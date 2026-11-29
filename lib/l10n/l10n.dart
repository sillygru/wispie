import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

extension MetadataLabels on AppLocalizations {
  String albumLabel(String name) {
    final key = name.trim().toLowerCase();
    return key.isEmpty || key == 'unknown album' ? metaUnknownAlbum : name;
  }

  String artistLabel(String name) {
    final key = name.trim().toLowerCase();
    return key.isEmpty || key == 'unknown artist' ? metaUnknownArtist : name;
  }
}

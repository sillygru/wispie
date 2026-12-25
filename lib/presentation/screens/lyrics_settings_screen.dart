import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/settings_provider.dart';
import '../components/app_screen_header.dart';
import '../components/app_settings.dart';
import '../dialogs/lyrics_translation_sheet.dart';
import '../tokens/app_icons.dart';
import '../utils/wide_layout.dart';

class LyricsSettingsScreen extends ConsumerStatefulWidget {
  /// Row to reveal when opened from settings search.
  final String? highlightId;

  /// When true, renders content only for the wide master-detail pane.
  final bool embedded;

  const LyricsSettingsScreen(
      {super.key, this.highlightId, this.embedded = false});

  @override
  ConsumerState<LyricsSettingsScreen> createState() =>
      _LyricsSettingsScreenState();
}

class _LyricsSettingsScreenState extends ConsumerState<LyricsSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = context.l10n;

    final content = AppSettingsList(
      highlightId: widget.highlightId,
      children: [
        AppSettingsGroup(
          label: l10n.lyricsGroupDisplayTiming,
          children: [
            AppSettingsSwitch(
              icon: AppIcons.autoAwesome,
              searchId: 'lyrics.rich_sync',
              title: l10n.lyricsSimulateWordSyncTitle,
              subtitle: l10n.lyricsSimulateWordSyncSubtitle,
              value: settings.lyricsSimulatedRichSyncEnabled,
              onChanged: notifier.setLyricsSimulatedRichSyncEnabled,
            ),
            if (WideLayout.isWide(context))
              AppSettingsSwitch(
                icon: AppIcons.queue,
                searchId: 'lyrics.desktop_sidebar',
                title: l10n.lyricsDesktopSidebarTitle,
                subtitle: l10n.lyricsDesktopSidebarSubtitle,
                value: settings.desktopSidebarEnabled,
                onChanged: notifier.setDesktopSidebarEnabled,
              ),
            // Screen-wakelock is a phone concern; desktops manage sleep
            // at the OS level.
            if (!WideLayout.isWide(context))
              AppSettingsSwitch(
                icon: AppIcons.screenLock,
                searchId: 'lyrics.keep_screen_awake',
                title: l10n.lyricsKeepScreenAwakeTitle,
                subtitle: l10n.lyricsKeepScreenAwakeSubtitle,
                value: settings.keepScreenAwakeOnLyrics,
                onChanged: notifier.setKeepScreenAwakeOnLyrics,
              ),
          ],
        ),
        AppSettingsGroup(
          label: l10n.lyricsGroupTranslation,
          children: [
            AppSettingsSwitch(
              icon: AppIcons.translate,
              searchId: 'lyrics.auto_translate',
              title: l10n.lyricsAutoTranslateTitle,
              subtitle: l10n.lyricsAutoTranslateSubtitle,
              value: settings.lyricsAutoTranslate,
              onChanged: notifier.setLyricsAutoTranslate,
            ),
            AppSettingsPicker<String>(
              icon: AppIcons.translate,
              searchId: 'lyrics.target_lang',
              title: l10n.lyricsTargetLanguageTitle,
              subtitle: localizedLanguageName(
                l10n,
                settings.lyricsTargetLanguage,
              ),
              value: kSupportedTranslationLanguages
                      .contains(settings.lyricsTargetLanguage)
                  ? settings.lyricsTargetLanguage
                  : 'es',
              onChanged: notifier.setLyricsTargetLanguage,
              options: kSupportedTranslationLanguages
                  .map(
                    (code) => (code, localizedLanguageName(l10n, code)),
                  )
                  .toList(),
            ),
            AppSettingsPicker<String>(
              icon: AppIcons.subtitles,
              searchId: 'lyrics.translation_mode',
              title: l10n.lyricsTranslationDisplayTitle,
              subtitle: settings.lyricsTranslationMode == 'replace'
                  ? l10n.lyricsTranslationModeReplaceSubtitle
                  : l10n.lyricsTranslationModeSubtextSubtitle,
              value: settings.lyricsTranslationMode,
              onChanged: notifier.setLyricsTranslationMode,
              options: [
                ('subtext', l10n.lyricsModeSubtext),
                ('replace', l10n.lyricsModeReplace),
              ],
            ),
          ],
        ),
      ],
    );
    if (widget.embedded) return content;
    return AmbientScaffold(
      appBar: AppTopBar(title: l10n.settingsPageLyricsTitle),
      body: content,
    );
  }
}

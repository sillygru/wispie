import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../domain/services/audio_share.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_dialog.dart';
import 'app_feedback.dart';
import 'app_icon.dart';

bool _sharing = false;

Future<bool> shareLocalSongs(BuildContext host, List<Song> songs) async {
  if (_sharing ||
      !host.mounted ||
      songs.isEmpty ||
      songs.any((song) => !song.isLocal)) {
    return false;
  }
  _sharing = true;
  final l10n = host.l10n;
  try {
    final container = ProviderScope.containerOf(host, listen: false);
    final mode = container.read(settingsProvider).audioShareMode;
    final settings = container.read(settingsProvider.notifier);
    final paths = [
      for (final song in songs)
        if (song.url.startsWith('file://'))
          Uri.parse(song.url).toFilePath()
        else
          song.url,
    ];

    var converted = <int, Uint8List>{};
    if (mode != AudioShareMode.original) {
      final files = await planAudioShare(paths, songs, mode);
      if (!host.mounted) return false;
      if (files.any((file) => file.convert)) {
        final size = files.fold<int>(0, (total, file) => total + file.size);
        var choice = (mode: AudioShareMode.mp3, remember: false);
        if (mode == AudioShareMode.ask) {
          final selection = await _askHowToShare(host, size, files.length);
          if (!host.mounted || selection == null) return false;
          choice = selection;
        }
        if (choice.mode == AudioShareMode.mp3) {
          final result = await _confirmConversion(host, files, size);
          if (!host.mounted || result == null) return false;
          converted = result;
        }
        if (choice.remember &&
            (choice.mode == AudioShareMode.original || converted.isNotEmpty)) {
          await settings.setAudioShareMode(choice.mode);
        }
      }
    }

    if (!host.mounted) return false;
    final names = <String>[];
    final attachments = <XFile>[];
    for (var i = 0; i < paths.length; i++) {
      final path = paths[i];
      final bytes = converted[i];
      final name = bytes == null
          ? p.basename(path)
          : '${p.basenameWithoutExtension(path)}.mp3';
      names.add(name);
      attachments.add(
        bytes == null
            ? XFile(path)
            : XFile.fromData(bytes, mimeType: 'audio/mpeg'),
      );
    }
    final box = host.findRenderObject();
    final origin = box is RenderBox && box.hasSize && !box.size.isEmpty
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    await SharePlus.instance.share(ShareParams(
      files: attachments,
      fileNameOverrides: converted.isEmpty ? null : names,
      text: songs.length == 1
          ? l10n.songShareText(songs.single.title, songs.single.artist)
          : l10n.bulkSongsCount(songs.length),
      sharePositionOrigin: origin,
    ));
    return true;
  } catch (error) {
    debugPrint('Audio share failed: $error');
    if (host.mounted) {
      appSnack(host, l10n.audioShareFailed, tone: AppTone.danger);
    }
    return false;
  } finally {
    _sharing = false;
  }
}

Future<({AudioShareMode mode, bool remember})?> _askHowToShare(
  BuildContext host,
  int originalSize,
  int count,
) {
  final l10n = host.l10n;
  var remember = false;
  return showDialog<({AudioShareMode mode, bool remember})>(
    context: host,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void choose(AudioShareMode mode) =>
            Navigator.pop(context, (mode: mode, remember: remember));
        return AppDialog(
          title: l10n.audioShareLargeTitle,
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.audioShareLargeBody(
                  count,
                  _formatSize(context, originalSize),
                ),
                style: AppTokens.rowSubtitle(context),
              ),
              const SizedBox(height: AppTokens.s4),
              _ShareOption(
                icon: AppIcons.share,
                title: l10n.audioShareConvertOption,
                subtitle: l10n.audioShareConvertOptionHint,
                primary: true,
                onTap: () => choose(AudioShareMode.mp3),
              ),
              const SizedBox(height: AppTokens.s2),
              _ShareOption(
                icon: AppIcons.musicNote,
                title: l10n.audioShareOriginalOption,
                subtitle: l10n.audioShareOriginalOptionHint,
                onTap: () => choose(AudioShareMode.original),
              ),
              const SizedBox(height: AppTokens.s3),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(l10n.audioShareRemember),
                value: remember,
                onChanged: (value) => setState(() => remember = value),
              ),
            ],
          ),
          actions: [
            AppDialogAction(
              label: l10n.actionCancel,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    ),
  );
}

class _ShareOption extends StatelessWidget {
  final AppIconData icon;
  final String title;
  final String subtitle;
  final bool primary;
  final VoidCallback onTap;

  const _ShareOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Material(
      color: primary
          ? accent.withValues(alpha: AppTokens.accentWashAlpha * 2)
          : AppTokens.surface(1),
      borderRadius: AppTokens.brMd,
      child: InkWell(
        borderRadius: AppTokens.brMd,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s4),
          child: Row(
            children: [
              AppIcon(
                icon,
                size: 24,
                color: primary ? accent : AppTokens.fgSecondary,
              ),
              const SizedBox(width: AppTokens.s4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTokens.rowTitle(context)),
                    const SizedBox(height: AppTokens.s1),
                    Text(subtitle, style: AppTokens.rowSubtitle(context)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<Map<int, Uint8List>?> _confirmConversion(
  BuildContext host,
  List<AudioShareFile> files,
  int originalSize,
) {
  final l10n = host.l10n;
  final progress = ValueNotifier<double?>(null);
  final conversion = convertAudioShare(
    files,
    onProgress: (value) => progress.value = value,
  );
  return showDialog<Map<int, Uint8List>>(
    context: host,
    barrierDismissible: false,
    builder: (context) => FutureBuilder(
      future: conversion,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return PopScope(
            canPop: false,
            child: AppDialog(
              title: l10n.audioShareConverting,
              content: ValueListenableBuilder<double?>(
                valueListenable: progress,
                builder: (context, value, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: AppTokens.brPill,
                      child: LinearProgressIndicator(
                        value: value,
                        minHeight: AppTokens.s2,
                        backgroundColor: AppTokens.surface(2),
                      ),
                    ),
                    const SizedBox(height: AppTokens.s3),
                    Text(
                      value == null
                          ? l10n.audioSharePreparing
                          : l10n.audioShareProgress(
                              (value * 100).floor().clamp(0, 100),
                            ),
                      style: AppTokens.rowSubtitle(context),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          debugPrint('MP3 share conversion failed: ${snapshot.error}');
        }
        final converted = snapshot.data ?? const <int, Uint8List>{};
        final newSize = files.indexed.fold<int>(
          0,
          (total, entry) =>
              total + (converted[entry.$1]?.length ?? entry.$2.size),
        );
        var originalLabel = _formatSize(context, originalSize);
        var newLabel = _formatSize(context, newSize);
        if (newSize != originalSize && originalLabel == newLabel) {
          final numbers = NumberFormat.decimalPattern(l10n.localeName);
          originalLabel = l10n.storageSizeBytes(numbers.format(originalSize));
          newLabel = l10n.storageSizeBytes(numbers.format(newSize));
        }
        return AppDialog(
          title: converted.isNotEmpty
              ? l10n.audioShareReady
              : l10n.audioShareOriginalTitle,
          message: snapshot.hasError
              ? l10n.audioShareConversionFailed
              : converted.isEmpty
                  ? l10n.audioShareNoSavings
                  : l10n.audioShareSizeComparison(originalLabel, newLabel),
          scrollable: true,
          actions: [
            AppDialogAction(
              label: l10n.actionCancel,
              onPressed: () => Navigator.pop(context),
            ),
            AppDialogAction(
              label: converted.isEmpty
                  ? l10n.audioShareOriginal
                  : l10n.songMenuShare,
              isPrimary: true,
              onPressed: () => Navigator.pop(context, converted),
            ),
          ],
        );
      },
    ),
  );
}

String _formatSize(BuildContext context, int bytes) {
  final l10n = context.l10n;
  final decimal = NumberFormat.decimalPattern(l10n.localeName)
    ..minimumFractionDigits = 1
    ..maximumFractionDigits = 1;
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return l10n.storageSizeGb(decimal.format(bytes / gb));
  if (bytes >= mb) return l10n.storageSizeMb(decimal.format(bytes / mb));
  if (bytes >= kb) return l10n.storageSizeKb(decimal.format(bytes / kb));
  return l10n.storageSizeBytes('$bytes');
}

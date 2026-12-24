import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/rust/rust_library_tasks.dart';
import '../../domain/models/lrclib_result.dart';
import '../../l10n/l10n.dart';
import '../../domain/services/lyrics_text.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../services/lrclib_service.dart';
import '../../services/lyrics_files_service.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../components/app_round_button.dart';
import '../components/app_sheet.dart';
import '../components/pressable.dart';
import '../motion/motion.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import '../tokens/app_icons.dart';

/// Opens the lyrics picker for [song].
///
/// Returns the confirmed lyrics and their timing payload, if available.
Future<LyricsChoice?> showLyricsSearchSheet(
  BuildContext context, {
  required Song song,
}) {
  return showAppSheet<LyricsChoice>(
    context,
    toBottomEdge: true,
    builder: (context) => _AboveKeyboard(
      child: _LyricsSearchSheet(song: song),
    ),
  );
}

/// Keeps the sheet clear of the keyboard without rebuilding what is in it.
class _AboveKeyboard extends StatelessWidget {
  final Widget child;

  const _AboveKeyboard({required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: child,
      );
}

/// Lyrics that can be picked, from a file or from the search.
class _Version {
  final String name;

  /// Artist and album, where they are known.
  final String? release;
  final int lines;
  final Duration? length;
  final LyricsSyncType type;

  /// Null when there is nothing in it to use.
  final LyricsChoice? choice;

  const _Version._({
    required this.name,
    required this.lines,
    required this.type,
    required this.choice,
    this.release,
    this.length,
  });

  factory _Version.file(LyricsFileDetails file) {
    final String text = file.text?.trim() ?? '';
    return _Version._(
      name: p.basename(file.path),
      lines: _count(text),
      length: file.duration,
      type: file.syncType,
      choice: text.isEmpty ? null : (text: text, richSync: null),
    );
  }

  factory _Version.online(LrclibResult result, Song song) {
    final String artist = result.artistName.trim();
    final String album = result.albumName.trim();
    final bool sameArtist =
        artist.toLowerCase() == song.artist.trim().toLowerCase();
    final choice = result.choiceFor();
    return _Version._(
      name: result.trackName,
      release: [
        if (artist.isNotEmpty && (!sameArtist || album.isEmpty)) artist,
        if (album.isNotEmpty) album,
      ].join(', '),
      lines: _count(choice?.text ?? ''),
      length: result.duration,
      type: result.syncType,
      choice: choice,
    );
  }

  static int _count(String text) => text.isEmpty
      ? 0
      : lyricsPlainText(text)
          .split('\n')
          .where((line) => line.trim().isNotEmpty)
          .length;
}

class _LyricsSearchSheet extends ConsumerStatefulWidget {
  final Song song;

  const _LyricsSearchSheet({required this.song});

  @override
  ConsumerState<_LyricsSearchSheet> createState() => _LyricsSearchSheetState();
}

class _LyricsSearchSheetState extends ConsumerState<_LyricsSearchSheet> {
  /// Of the screen. Set once, so results arriving never resize the sheet.
  static const double _height = 0.57;

  // Start from the file's tags, but blank out the scanner's placeholders so an
  // untagged file shows an empty artist box rather than "Unknown Artist",
  // which the search would treat as a filter that matches nothing.
  late final TextEditingController _title = TextEditingController(
    text: LrclibService.cleanTag(widget.song.title) ?? '',
  );
  late final TextEditingController _artist = TextEditingController(
    text: LrclibService.cleanTag(widget.song.artist) ?? '',
  );
  bool _editing = false;

  /// Lyric files next to the song, or null until they were looked for.
  List<_Version>? _files;
  List<_Version> _online = const [];
  bool _searching = true;
  String? _error;

  /// Drops results from a query the user has already moved on from.
  int _searchToken = 0;

  @override
  void initState() {
    super.initState();
    _loadFiles();
    // The song's own tags are the best first guess, so search immediately
    // rather than making the user press a button to see the obvious query.
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  Future<void> _loadFiles() async {
    var files = const <LyricsFileDetails>[];
    try {
      final service = LyricsFilesService.instance;
      final links = await service.linksFor([widget.song]);
      final link = links[widget.song.filename];
      if (link != null) files = await service.detailsForPaths(link.paths);
    } catch (error) {
      debugPrint('Lyric files could not be listed: $error');
    }
    if (!mounted) return;
    setState(() => _files = [for (final file in files) _Version.file(file)]);
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (!mounted) return;
    final token = ++_searchToken;
    FocusScope.of(context).unfocus();
    setState(() {
      _editing = false;
      _searching = true;
      _error = null;
    });

    // Never let a provider failure leave the sheet searching for good.
    List<LrclibResult> results = const [];
    Object? failure;
    try {
      results = await ref.read(lrclibServiceProvider).findFor(
            widget.song,
            titleOverride: _title.text,
            artistOverride: _artist.text,
          );
    } catch (error) {
      failure = error;
    }

    if (!mounted || token != _searchToken) return;

    setState(() {
      _searching = false;
      _online = [
        for (final result in results) _Version.online(result, widget.song),
      ];
      _error = failure != null
          ? context.l10n.lyricsSearchFailed('$failure')
          : (results.isEmpty ? context.l10n.lyricsNoResults : null);
    });
  }

  Future<void> _preview(_Version version) async {
    final choice = version.choice;
    if (choice == null) {
      appSnack(context, context.l10n.lyricsFileUnreadable);
      return;
    }
    final confirmed = await _confirmPreview(
      version.name,
      version.type == LyricsSyncType.instrumental
          ? context.l10n.lyricsInstrumentalWarning
          : _previewText(choice.text),
    );
    if (confirmed && mounted) Navigator.pop(context, choice);
  }

  Future<bool> _confirmPreview(String title, String shown) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Text(
              shown,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.backupCancelUpper),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.lyricsApplyUpper),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// First few lines only — enough to tell two versions apart without turning
  /// the dialog into a full lyric sheet.
  static String _previewText(String lyrics) {
    final lines = lyrics.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length <= 8) return lines.join('\n');
    return '${lines.take(8).join('\n')}\n…';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * _height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.s5,
              0,
              AppTokens.s4,
              AppTokens.s1,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.lyricsFindTitle,
                    style: AppTokens.paneTitle(context),
                  ),
                ),
                AppRoundButton(
                  size: 40,
                  icon: _editing ? AppIcons.close : AppIcons.search,
                  tooltip: _editing
                      ? MaterialLocalizations.of(context).closeButtonTooltip
                      : l10n.lyricsChangeSearch,
                  onTap: () => setState(() => _editing = !_editing),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: MotionPolicy.of(context).duration(MotionTokens.base),
            curve: AppTokens.cStandard,
            alignment: Alignment.topCenter,
            child: _editing ? _query(l10n) : const SizedBox.shrink(),
          ),
          Expanded(child: _versions(l10n)),
        ],
      ),
    );
  }

  Widget _query(AppLocalizations l10n) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.s3,
          AppTokens.s2,
          AppTokens.s3,
          AppTokens.s1,
        ),
        child: Row(
          spacing: AppTokens.s1,
          children: [
            Expanded(
              child: _field(_title, l10n.metadataTitleLabel, focus: true),
            ),
            Expanded(child: _field(_artist, l10n.metadataArtistLabel)),
            const SizedBox(width: AppTokens.s1),
            AppRoundButton(
              size: 44,
              solid: true,
              icon: AppIcons.search,
              tooltip: l10n.actionSearch,
              onTap: _search,
            ),
          ],
        ),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool focus = false,
  }) =>
      ClipRRect(
        borderRadius: AppTokens.brMd,
        child: TextField(
          controller: controller,
          autofocus: focus,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );

  Widget _versions(AppLocalizations l10n) {
    final files = _files;
    // Files take a moment to list. Until then nothing, or they would push the
    // online ones down.
    if (files == null) return const SizedBox.shrink();
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppTokens.s3,
        0,
        AppTokens.s3,
        AppTokens.s4 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        if (files.isNotEmpty) ...[
          _Heading(l10n.lyricsLocalFileSection),
          for (final file in files) _row(file, level: 2),
        ],
        _Heading(
          l10n.lyricsOnlineSection,
          detail: _searching
              ? l10n.lyricsSearching
              : _online.isEmpty
                  ? null
                  : l10n.lyricsFoundCount(_online.length),
        ),
        if (_searching)
          for (var i = 0; i < 4; i++) const _Placeholder()
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(AppTokens.s3),
            child: Text(_error!, style: AppTokens.rowSubtitle(context)),
          )
        else
          for (final version in _online) _row(version, level: 1),
      ],
    );
  }

  Widget _row(_Version version, {required int level}) => _VersionRow(
        version: version,
        song: widget.song.duration,
        level: level,
        onTap: () => _preview(version),
      );
}

class _Heading extends StatelessWidget {
  final String label;
  final String? detail;

  const _Heading(this.label, {this.detail});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.s3,
          AppTokens.s3,
          AppTokens.s3,
          AppTokens.s2,
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(label, style: AppTokens.sectionLabel(context)),
              ),
            ),
            if (detail != null) Text(detail!, style: AppTokens.meta(context)),
          ],
        ),
      );
}

/// Between two versions.
const double _gap = AppTokens.s1;

class _VersionRow extends StatelessWidget {
  final _Version version;
  final Duration? song;

  /// Tone of the row: files stand out from what was found online.
  final int level;
  final VoidCallback onTap;

  const _VersionRow({
    required this.version,
    required this.song,
    required this.level,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bool readable = version.choice != null;
    final String? release = version.release;
    final details = [
      if (release != null) release.isEmpty ? l10n.lyricsNoAlbum : release,
      if (version.lines > 0) l10n.lyricsLineCount(version.lines),
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.only(bottom: _gap),
      child: Pressable(
        onTap: onTap,
        haptic: PressHaptic.selection,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s3 + 2,
            vertical: AppTokens.s3,
          ),
          decoration: BoxDecoration(
            color: AppTokens.surface(level),
            borderRadius: AppTokens.brMd,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      version.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTokens.rowTitle(context),
                    ),
                    Text(
                      readable ? details : l10n.lyricsFileUnreadable,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTokens.rowSubtitle(context),
                    ),
                    if (readable) ...[
                      const SizedBox(height: AppTokens.s1),
                      _Fit(length: version.length, song: song),
                    ],
                  ],
                ),
              ),
              if (readable) ...[
                const SizedBox(width: AppTokens.s3),
                _TypeTag(version.type),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// How long the lyrics run, and whether that suits the song.
class _Fit extends StatelessWidget {
  final Duration? length;
  final Duration? song;

  const _Fit({required this.length, required this.song});

  /// Lengths are rounded by whoever wrote the lyrics down.
  static const int _slack = 2;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = AppTokens.rowSubtitle(context);
    final int seconds = ((length?.inMilliseconds ?? 0) / 1000).round();
    if (seconds <= 0) return Text(l10n.lyricsNoLength, style: style);

    final strong = style.copyWith(
      color: AppTokens.fgPrimary,
      fontWeight: FontWeight.w600,
    );
    final time = Text(
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
      style: strong,
    );
    final int songSeconds = ((song?.inMilliseconds ?? 0) / 1000).round();
    if (songSeconds <= 0) return time;

    final int off = seconds - songSeconds;
    final bool fits = off.abs() <= _slack;
    final String amount = off.abs() < 60
        ? l10n.lyricsSeconds(off.abs())
        : l10n.lyricsMinutes((off.abs() / 60).round());
    return Row(
      children: [
        time,
        const SizedBox(width: AppTokens.s2),
        if (fits) ...[
          const AppIcon(AppIcons.tick, size: AppTokens.iconSm),
          const SizedBox(width: AppTokens.s1),
        ],
        Flexible(
          child: Text(
            fits
                ? l10n.lyricsFits
                : off < 0
                    ? l10n.lyricsShort(amount)
                    : l10n.lyricsLong(amount),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: fits ? strong : strong.copyWith(color: AppTokens.warning),
          ),
        ),
      ],
    );
  }
}

/// What follows the song: every word, every line or nothing. The more does,
/// the stronger the tag.
class _TypeTag extends StatelessWidget {
  final LyricsSyncType type;

  const _TypeTag(this.type);

  static const double _minWidth = 60;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final (String label, Color fill, Color text) = switch (type) {
      LyricsSyncType.word => (l10n.lyricsTagWord, palette.ink, palette.onInk),
      LyricsSyncType.line => (
          l10n.lyricsTagLine,
          AppTokens.fg(0.22),
          AppTokens.fgPrimary,
        ),
      LyricsSyncType.plain => (
          l10n.lyricsTagPlain,
          AppTokens.surface(1),
          AppTokens.fgSecondary,
        ),
      LyricsSyncType.instrumental => (
          l10n.lyricsTagInstrumental,
          AppTokens.surface(1),
          AppTokens.fgSecondary,
        ),
    };
    return Container(
      constraints: const BoxConstraints(minWidth: _minWidth),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.s3,
        vertical: AppTokens.s1 + 1,
      ),
      decoration: BoxDecoration(color: fill, borderRadius: AppTokens.brSm),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: AppTokens.rowSubtitle(context)
            .copyWith(color: text, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Holds the place of a version while the search runs.
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => Container(
        height: 92,
        margin: const EdgeInsets.only(bottom: _gap),
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3 + 2),
        decoration: BoxDecoration(
          color: AppTokens.fg(0.04),
          borderRadius: AppTokens.brMd,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppTokens.s2,
          children: [_bar(150), _bar(210)],
        ),
      );

  Widget _bar(double width) => Container(
        width: width,
        height: AppTokens.s3,
        decoration: BoxDecoration(
          color: AppTokens.surface(1),
          borderRadius: AppTokens.brSm,
        ),
      );
}

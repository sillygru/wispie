import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/cover_path.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../services/online_metadata_service.dart';
import '../components/app_feedback.dart';
import '../components/app_dialog.dart';
import '../components/app_list_row.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../widgets/album_art_image.dart';

/// Lets the user pick, reset or download the artwork of an artist, or of
/// [album] by [artist].
Future<void> changeCollectionArtwork(
  BuildContext context,
  WidgetRef ref, {
  required String artist,
  String? album,
  required List<Song> songs,
}) async {
  final online = OnlineMetadataService.instance;
  final art = ref.read(artistAlbumArtProvider.notifier);
  final l10n = context.l10n;
  final name = album ?? artist;
  final albumKey = artist.isNotEmpty ? '$artist|$name' : name;
  // Streamed tracks already carry catalogue art; a name search finds nothing.
  final streamed = songs.isNotEmpty && songs.every((song) => song.isRemote);

  final selected = await showDialog<String>(
    context: context,
    builder: (_) => CollectionArtworkPicker(
      name: name,
      songCovers: OnlineMetadataService.songCoverCandidates(songs),
      searchOnline: streamed
          ? null
          : () => album == null
              ? online.searchArtistImageCandidates(artist)
              : online.searchAlbumImageCandidates(album, artistName: artist),
    ),
  );
  if (selected == null || !context.mounted) return;

  if (selected == 'reset') {
    await (album == null
        ? art.removeArtistArt(artist)
        : art.removeAlbumArt(albumKey));
    if (context.mounted) appSnack(context, l10n.songListDefaultArtworkRestored);
    return;
  }

  final String? localPath;
  final String source;
  // A cover taken from one of the songs is already a file.
  final songCover = CoverPath.toLocalPath(selected);
  if (selected == 'custom') {
    source = 'custom';
    localPath = (await FilePicker.pickFile(type: FileType.image))?.path;
    if (localPath == null) return;
  } else if (songCover != null) {
    source = 'song';
    localPath = songCover;
  } else {
    source = 'online';
    appSnack(context, l10n.songListDownloadingArtwork);
    localPath = await online.downloadAndCacheCover(
      selected,
      album == null ? 'artist_$artist' : 'album_$albumKey',
    );
    if (!context.mounted) return;
    if (localPath == null) {
      appSnack(context, l10n.songListArtworkDownloadFailed);
      return;
    }
  }

  final imageUrl = source == 'online' ? selected : null;
  await (album == null
      ? art.setArtistArt(
          artistName: artist,
          localPath: localPath,
          imageUrl: imageUrl,
          source: source,
        )
      : art.setAlbumArt(
          albumKey: albumKey,
          albumName: album,
          artistName: artist.isNotEmpty ? artist : null,
          localPath: localPath,
          imageUrl: imageUrl,
          source: source,
        ));
  if (context.mounted) appSnack(context, l10n.songListArtworkUpdated(name));
}

class CollectionArtworkPicker extends StatefulWidget {
  final String name;
  final List<Map<String, String>> songCovers;
  final Future<List<Map<String, String>>> Function()? searchOnline;

  const CollectionArtworkPicker({
    super.key,
    required this.name,
    required this.songCovers,
    this.searchOnline,
  });

  @override
  State<CollectionArtworkPicker> createState() =>
      _CollectionArtworkPickerState();
}

class _CollectionArtworkPickerState extends State<CollectionArtworkPicker> {
  late final Future<List<Map<String, String>>>? _onlineCovers;

  @override
  void initState() {
    super.initState();
    final search = widget.searchOnline;
    _onlineCovers = search == null ? null : Future.sync(search);
  }

  Widget _coverRow(Map<String, String> candidate, {required bool online}) {
    final url = candidate['url']!;
    return AppListRow(
      key: ValueKey((online, url)),
      leading: AppRowArt(
        child: AlbumArtImage(
          url: url,
          width: AppTokens.artSize,
          height: AppTokens.artSize,
          errorWidget: const AppRowIcon(icon: AppIcons.image),
        ),
      ),
      title: context.l10n.songListArtworkFrom(candidate['source']!),
      titleMaxLines: 2,
      onTap: () => Navigator.pop(context, url),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppDialog(
      title: l10n.songListSelectArtwork(widget.name),
      scrollable: true,
      content: SizedBox(
        width: AppTokens.popupMaxWidth,
        child: FutureBuilder<List<Map<String, String>>>(
          future: _onlineCovers,
          builder: (context, snapshot) {
            final onlineCovers = snapshot.data ?? const [];
            final status = switch (snapshot.connectionState) {
              ConnectionState.waiting =>
                l10n.songListSearchingArtwork(widget.name),
              ConnectionState.done when onlineCovers.isEmpty =>
                l10n.songListNoOnlineArtwork,
              _ => null,
            };
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.all(AppTokens.s3),
                    child: Semantics(
                      liveRegion: true,
                      child:
                          Text(status, style: AppTokens.rowSubtitle(context)),
                    ),
                  ),
                for (final candidate in onlineCovers)
                  _coverRow(candidate, online: true),
                for (final candidate in widget.songCovers)
                  _coverRow(candidate, online: false),
                AppListRow(
                  leading: const AppRowIcon(
                    icon: AppIcons.musicNote,
                    size: AppTokens.artSize,
                  ),
                  title: l10n.songListUseDefaultArtwork,
                  subtitle: l10n.songListRemoveCustomArtwork,
                  onTap: () => Navigator.pop(context, 'reset'),
                ),
                AppListRow(
                  leading: const AppRowIcon(
                    icon: AppIcons.image,
                    size: AppTokens.artSize,
                  ),
                  title: l10n.songListChooseCustomImage,
                  subtitle: l10n.songListSelectFromDevice,
                  onTap: () => Navigator.pop(context, 'custom'),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        AppDialogAction(
          label: l10n.actionCancel,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

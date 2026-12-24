import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/queue_snapshot.dart';
import '../../models/song.dart';

/// What a saved queue is called in lists: the name it was given, the playlist
/// it came from, or the artists heard most in it.
String queueLabel(
  BuildContext context,
  QueueSnapshot snapshot,
  List<Song> songs, {
  String? playlistName,
}) {
  final String name = snapshot.name.trim();
  if (name.isNotEmpty && !QueueSnapshot.isDefaultName(name)) return name;
  if (playlistName != null && playlistName.trim().isNotEmpty) {
    return playlistName;
  }
  final counts = <String, int>{};
  for (final song in songs) {
    final String artist = song.artist.trim();
    if (artist.isNotEmpty) counts[artist] = (counts[artist] ?? 0) + 1;
  }
  if (counts.isEmpty) return context.l10n.snapshotSavedQueue;
  final artists = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return artists.take(_namedArtists).join(', ');
}

const int _namedArtists = 3;

/// When a queue was saved: the time today and yesterday, the date before that.
/// [underDay] leaves out what a day heading above it already says.
String queueTime(BuildContext context, DateTime at, {bool underDay = false}) {
  final material = MaterialLocalizations.of(context);
  final String time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  final DateTime now = DateTime.now();
  final int days = DateTime(now.year, now.month, now.day)
      .difference(DateTime(at.year, at.month, at.day))
      .inDays;
  return switch (days) {
    <= 0 => time,
    1 when underDay => time,
    1 => context.l10n.queueSavedYesterday(time),
    _ => material.formatShortMonthDay(at),
  };
}

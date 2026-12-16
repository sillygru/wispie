import '../../models/song.dart';
import '../services/taste_model.dart';

/// Six-hour parts of the day, in the order the taste model reports them.
enum TasteDaypart { night, morning, afternoon, evening }

enum TasteTrend { rising, steady, cooling }

class TasteArtist {
  final String name;
  final double mass;

  /// Share of all long-term artist mass, 0..1.
  final double share;
  final TasteTrend trend;
  final TasteDaypart? peak;

  const TasteArtist({
    required this.name,
    required this.mass,
    required this.share,
    required this.trend,
    this.peak,
  });
}

class TasteSong {
  final String filename;
  final String title;
  final String artist;
  final String? coverUrl;
  final int plays;

  /// The figure the list is ranked by: |momentum| or intent mass.
  final double weight;

  const TasteSong({
    required this.filename,
    required this.title,
    required this.artist,
    required this.plays,
    required this.weight,
    this.coverUrl,
  });
}

/// What Smart Shuffle has learned, shaped for the stats screen.
class TasteProfile {
  final List<TasteArtist> artists;
  final List<TasteSong> rising;
  final List<TasteSong> cooling;
  final List<TasteSong> picks;

  /// Genre -> share of genre mass, strongest first.
  final List<MapEntry<String, double>> genres;

  const TasteProfile({
    required this.artists,
    required this.rising,
    required this.cooling,
    required this.picks,
    required this.genres,
  });

  bool get isEmpty => artists.isEmpty && picks.isEmpty && rising.isEmpty;

  // Below these the model's signal is noise, so the lists stay quiet.
  static const double _trendThreshold = 0.15;
  static const double _songMomentum = 0.12;
  static const double _peakLift = 1.2;
  static const int _rows = 5;

  /// [artistKeys] maps a [tasteArtistKey] to a display name.
  static TasteProfile from(
    TasteSnapshot snapshot, {
    required Map<String, Song> songs,
    required Map<String, String> artistKeys,
  }) {
    final totalMass = snapshot.artists.values.fold<double>(
      0,
      (sum, artist) => sum + artist.longMass,
    );
    final artists = [
      for (final entry in snapshot.artists.entries)
        if (entry.value.longMass > 0 && artistKeys[entry.key] != null)
          TasteArtist(
            name: artistKeys[entry.key]!,
            mass: entry.value.longMass,
            share: totalMass <= 0 ? 0 : entry.value.longMass / totalMass,
            trend: _trendOf(entry.value.momentum, _trendThreshold),
            peak: _peakOf(entry.value.daypart),
          ),
    ]..sort((a, b) => b.mass.compareTo(a.mass));

    List<TasteSong> rank(
      bool Function(SongTaste taste) keep,
      double Function(SongTaste taste) weight,
    ) {
      final rows = <TasteSong>[
        for (final entry in snapshot.songs.entries)
          if (songs[entry.key] case final song? when keep(entry.value))
            TasteSong(
              filename: entry.key,
              title: song.title,
              artist: song.artist,
              coverUrl: song.coverUrl,
              plays: entry.value.playCount,
              weight: weight(entry.value),
            ),
      ]..sort((a, b) => b.weight.compareTo(a.weight));
      return rows.take(_rows).toList(growable: false);
    }

    final genreTotal = snapshot.genreMass.values.fold<double>(
      0,
      (sum, mass) => sum + mass,
    );
    final genres = [
      for (final entry in snapshot.genreMass.entries)
        if (entry.value > 0 && genreTotal > 0)
          MapEntry(entry.key, entry.value / genreTotal),
    ]..sort((a, b) => b.value.compareTo(a.value));

    return TasteProfile(
      artists: artists.take(_rows).toList(growable: false),
      rising: rank((t) => t.momentum >= _songMomentum, (t) => t.momentum),
      cooling: rank((t) => t.momentum <= -_songMomentum, (t) => -t.momentum),
      picks: rank((t) => t.intentMass > 0, (t) => t.intentMass),
      genres: genres.take(_rows).toList(growable: false),
    );
  }

  static TasteTrend _trendOf(double momentum, double threshold) {
    if (momentum >= threshold) return TasteTrend.rising;
    if (momentum <= -threshold) return TasteTrend.cooling;
    return TasteTrend.steady;
  }

  static TasteDaypart? _peakOf(List<double>? lifts) {
    if (lifts == null || lifts.length != TasteDaypart.values.length) {
      return null;
    }
    var best = 0;
    for (var i = 1; i < lifts.length; i++) {
      if (lifts[i] > lifts[best]) best = i;
    }
    return lifts[best] >= _peakLift ? TasteDaypart.values[best] : null;
  }
}

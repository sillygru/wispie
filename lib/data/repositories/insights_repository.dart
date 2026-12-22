import '../../domain/models/listening_insights.dart';
import '../../services/database_service.dart';

/// Reads the play-event log as [PlayEventSample]s.
class InsightsRepository {
  /// Every recorded play, oldest first.
  ///
  /// Loads the whole log rather than pushing a window down into SQL: streaks,
  /// first-play dates and the previous-period comparison all reach outside the
  /// selected range, so any windowing here would have to be redone in Dart
  /// anyway. Narrow columns keep that affordable.
  Future<List<PlayEventSample>> loadPlayEvents() async {
    final database = DatabaseService.instance;
    await database.init();
    final handle = database.getStatsDatabase();
    if (handle == null) return const [];

    final rows = await DatabaseService.playbackRows(handle, 'samples');
    return rows.map(PlayEventSample.fromRow).toList(growable: false);
  }
}

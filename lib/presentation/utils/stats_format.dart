import '../../domain/models/listening_insights.dart';
import '../../l10n/app_localizations.dart';

/// Presentation formatting for the stats screen.
///
/// Kept out of the widgets so the same duration never gets written two
/// different ways in two different files.
class StatsFormat {
  const StatsFormat._();

  /// Listening time, at the precision that scale deserves.
  ///
  /// Seconds disappear above an hour, minutes above a day: "42h 18m" says more
  /// than "42.3h" without pretending to a precision the log does not have.
  static String duration(Duration value, AppLocalizations l10n) {
    if (value.inSeconds < 60) {
      return l10n.playbackSecondsValue(value.inSeconds.toString());
    }
    if (value.inMinutes < 60) {
      return l10n.statsDurationMinutes(value.inMinutes);
    }
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    return minutes == 0
        ? l10n.statsDurationHours(hours)
        : l10n.statsDurationHoursMinutes(hours, minutes);
  }

  /// Counts that would overflow a stat tile at six digits.
  static String compactCount(int value) {
    if (value < 1000) return '$value';
    if (value < 1000000) {
      final thousands = value / 1000;
      return '${thousands < 10 ? thousands.toStringAsFixed(1) : thousands.round()}k';
    }
    final millions = value / 1000000;
    return '${millions < 10 ? millions.toStringAsFixed(1) : millions.round()}m';
  }

  static String percent(double share) => '${(share * 100).round()}%';

  /// The window's listening time next to the same length of time before it, in
  /// words. Without anything to compare with, how much of it had music.
  static String comparison(ListeningInsights insights, AppLocalizations l10n) {
    final String? first = firstListen(insights);
    if (insights.range == StatsRange.allTime && first != null) {
      return l10n.statsSince(first);
    }
    final double? change = insights.listenedTrend.change;
    if (change == null) return l10n.statsActiveDays(insights.activeDays);

    final String period = l10n.statsPeriod(insights.range.name);
    final double ratio = 1 + change;
    if ((ratio - 1).abs() < 0.05) return l10n.statsCompareSame(period);
    if ((ratio - 0.5).abs() < 0.05) return l10n.statsCompareHalf(period);
    if ((ratio - 2).abs() < 0.1) return l10n.statsCompareTwice(period);
    if (ratio >= 2.5) return l10n.statsCompareTimes(ratio.round(), period);
    return change > 0
        ? l10n.statsCompareMore(percent(change), period)
        : l10n.statsCompareLess(percent(-change), period);
  }

  /// The trend without the time before the first play, which reaches back to
  /// 1970 when everything is shown.
  static List<TrendPoint> recordedTrend(ListeningInsights insights) {
    final DateTime? first = insights.firstPlayAt;
    if (insights.range != StatsRange.allTime || first == null) {
      return insights.trend;
    }
    final day = DateTime(first.year, first.month, first.day);
    final from = insights.trend.indexWhere(
      (point) => !point.start.isBefore(day) || point.listened > Duration.zero,
    );
    return from <= 0 ? insights.trend : insights.trend.sublist(from);
  }

  /// Dates under the trend: each day of a week, otherwise a few evenly spread
  /// ones that end on the last.
  static List<String> trendTicks(
    ListeningInsights insights,
    List<TrendPoint> points,
    AppLocalizations l10n,
  ) {
    final int last = points.length - 1;
    final bool monthly =
        last > 0 && points[1].start.difference(points[0].start).inDays > 1;
    final bool years = points[last].start.year != points[0].start.year;
    String name(int i) {
      final TrendPoint point = points[i];
      final String month = shortMonth(point.start.month);
      if (monthly) return years ? '$month ${point.start.year}' : month;
      if (i == last) return l10n.statsToday;
      return last < 7
          ? weekday(point.start.weekday - 1)
          : '${point.start.day} $month';
    }

    final Set<int> shown = last < 7
        ? {for (var i = 0; i <= last; i++) i}
        : {for (var i = 0; i <= 3; i++) (last * i / 3).round()};
    return [
      for (var i = 0; i <= last; i++) shown.contains(i) ? name(i) : '',
    ];
  }

  /// 0 -> 12 AM, 13 -> 1 PM. Delegates to the domain's label so this screen
  /// and the backup export cannot word the same hour differently.
  static String hour(int hour) => hourLabel(hour);

  /// Monday -> "Mon". Truncated from the domain's weekday names so the two
  /// cannot fall out of step.
  static String weekday(int index) {
    final name = weekdayName(index);
    return name.length >= 3 ? name.substring(0, 3) : name;
  }

  /// First listening day ever recorded, or null when there is none.
  static String? firstListen(ListeningInsights insights) {
    final first = insights.firstPlayAt;
    if (first == null) return null;
    return '${first.day} ${shortMonth(first.month)} ${first.year}';
  }
}

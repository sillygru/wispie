import 'package:flutter/material.dart';
import '../../domain/models/search_result.dart';
import '../../l10n/l10n.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

/// Widget that displays a lyrics match with the matched text in bold
///
/// Example: If searching for "let you" and the lyric is "let you down",
/// displays: contains "**let you** down"
class LyricsMatchWidget extends StatelessWidget {
  final LyricsMatch lyricsMatch;
  final String searchQuery;

  const LyricsMatchWidget({
    super.key,
    required this.lyricsMatch,
    required this.searchQuery,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textSpans = _buildTextSpans(context.l10n);

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            AppIcons.lyrics,
            size: 14,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: RichText(
              text: TextSpan(
                children: textSpans,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the text spans with the matched portion in bold
  List<TextSpan> _buildTextSpans(AppLocalizations l10n) {
    final spans = <TextSpan>[];
    final fullLine = lyricsMatch.fullLine;
    final query = searchQuery.toLowerCase().trim();

    if (query.isEmpty) {
      spans.add(TextSpan(text: l10n.lyricsMatchContains(fullLine)));
      return spans;
    }

    // Find the match position (case-insensitive)
    final lowerLine = fullLine.toLowerCase();
    final matchIndex = lowerLine.indexOf(query);

    if (matchIndex == -1) {
      // No match found, just show the full line
      spans.add(TextSpan(text: l10n.lyricsMatchContains(fullLine)));
      return spans;
    }

    // Build the spans: prefix + bold match + suffix
    final matchEnd = matchIndex + query.length;

    // "contains " prefix
    spans.add(TextSpan(text: l10n.lyricsMatchPrefix));

    // Text before the match
    if (matchIndex > 0) {
      spans.add(TextSpan(text: fullLine.substring(0, matchIndex)));
    }

    // The matched text in bold
    spans.add(TextSpan(
      text: fullLine.substring(matchIndex, matchEnd),
      style: const TextStyle(fontWeight: FontWeight.bold),
    ));

    // Text after the match
    if (matchEnd < fullLine.length) {
      spans.add(TextSpan(text: fullLine.substring(matchEnd)));
    }

    // Closing quote
    spans.add(const TextSpan(text: '"'));

    return spans;
  }
}

import 'dart:async';

import '../../models/song.dart';
import '../../services/database_service.dart';
import '../../services/lingva_translate_service.dart';
import 'lyrics_text.dart';

/// Translates lyrics, reusing a stored translation of the same text.
class LyricsTranslator {
  final LingvaTranslateService _translate = LingvaTranslateService();
  final DatabaseService _db = DatabaseService.instance;

  /// Caps each line so a split-batch fallback cannot hold the UI through many
  /// slow requests in a row.
  static const Duration _perLineCap = Duration(seconds: 3);

  Future<TranslationResult> translate({
    required String filename,
    required String targetLang,
    required String content,
    required List<LyricLine> lyrics,
  }) async {
    if (content.trim().isEmpty) return TranslationResult.empty;

    final cached = await _db.getTranslatedLyrics(
      filename,
      targetLang,
      sourceContent: content,
    );

    if (cached == '[SAME_LANG]') {
      if (!LingvaTranslateService.lyricsNeedTranslation(
        content,
        targetLang,
      )) {
        return TranslationResult.sameLanguage;
      }
      await _db.deleteTranslatedLyrics(filename, targetLang);
    } else if (cached != null &&
        cached.trim().isNotEmpty &&
        cached.trim() != content.trim()) {
      return TranslationResult.cached(
        LyricLine.alignTranslation(lyrics, LyricLine.parse(cached)),
      );
    }

    final response = await _translateWithCap(
      content: content,
      targetLang: targetLang,
    );

    final isSame = _isSameLanguageResponse(
      response: response,
      original: content,
      targetLang: targetLang,
    );

    if (isSame) {
      await _db.saveTranslatedLyrics(
        filename,
        targetLang,
        '[SAME_LANG]',
        sourceContent: content,
      );
      return TranslationResult.sameLanguage;
    }

    if (response.text.trim().isNotEmpty) {
      await _db.saveTranslatedLyrics(
        filename,
        targetLang,
        response.text,
        sourceContent: content,
      );
      return TranslationResult.translated(
        LyricLine.alignTranslation(lyrics, LyricLine.parse(response.text)),
      );
    }
    return TranslationResult.empty;
  }

  Future<TranslationResponse> _translateWithCap({
    required String content,
    required String targetLang,
  }) async {
    final estimatedLines = '\n'.allMatches(content).length + 1;
    final budget =
        _perLineCap * estimatedLines.clamp(1, 20) + const Duration(seconds: 8);
    return _translate
        .translateLyrics(
          lyrics: content,
          targetLang: targetLang,
        )
        .timeout(budget);
  }

  bool _isSameLanguageResponse({
    required TranslationResponse response,
    required String original,
    required String targetLang,
  }) {
    final detected = response.detectedSourceLang?.toLowerCase().trim();
    final target = targetLang.toLowerCase().trim();
    final sourceNeedsTranslation =
        LingvaTranslateService.lyricsNeedTranslation(original, targetLang);
    if (!sourceNeedsTranslation && detected != null && detected.isNotEmpty) {
      if (detected == target ||
          detected.startsWith('$target-') ||
          target.startsWith('$detected-')) {
        return true;
      }
    }
    if (response.text.trim() == original.trim()) return true;
    String normalize(String s) =>
        s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    if (normalize(response.text) == normalize(original)) return true;
    if (lyricsPlainText(response.text).trim() ==
        lyricsPlainText(original).trim()) {
      return true;
    }
    return false;
  }
}

class TranslationResult {
  final List<LyricLine?>? lines;
  final bool isSameLanguage;
  final bool isCached;

  const TranslationResult._(this.lines, this.isSameLanguage, this.isCached);

  static const empty = TranslationResult._(null, false, false);
  static const sameLanguage = TranslationResult._(null, true, false);
  factory TranslationResult.cached(List<LyricLine?> lines) =>
      TranslationResult._(lines, false, true);
  factory TranslationResult.translated(List<LyricLine?> lines) =>
      TranslationResult._(lines, false, false);
}

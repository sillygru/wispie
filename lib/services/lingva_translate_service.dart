import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/rust/native_command.dart';

class TranslationResponse {
  final String text;
  final String? detectedSourceLang;

  const TranslationResponse({
    required this.text,
    this.detectedSourceLang,
  });
}

/// Translation service that races multiple keyless backends in parallel and
/// keeps the first successful reply. Batches for a single lyrics payload also
/// run concurrently so long tracks do not wait on a serial waterfall.
class LingvaTranslateService {
  static const List<String> defaultHosts = [
    'lingva.ml',
  ];

  static const Duration _timeout = Duration(seconds: 8);

  final List<String> hosts;

  LingvaTranslateService({List<String>? hosts}) : hosts = hosts ?? defaultHosts;

  String get host => hosts.first;

  static bool lyricsNeedTranslation(String lyrics, String targetLang) =>
      runCoreCommand('translation', {
        'op': 'lyrics_need_translation',
        'lyrics': lyrics,
        'target': targetLang,
      })['needs'] as bool;

  Future<TranslationResponse> translateLyrics({
    required String lyrics,
    required String targetLang,
    String sourceLang = 'auto',
  }) async {
    final plan = runCoreCommand('translation', {
      'op': 'plan_lyrics',
      'lyrics': lyrics,
      'target': targetLang,
    });
    final batches = (plan['batches'] as List).cast<List>();
    if (batches.isEmpty) {
      return TranslationResponse(
        text: lyrics,
        detectedSourceLang: plan['detected'] as String?,
      );
    }
    final results = await Future.wait([
      for (final batch in batches)
        _translateBatch(batch.cast<String>(), targetLang, sourceLang),
    ]);
    final reply = runCoreCommand('translation', {
      'op': 'reassemble_lyrics',
      'lyrics': lyrics,
      'target': targetLang,
      'translations': [
        for (final result in results) ...result.lines,
      ],
    });
    return TranslationResponse(
      text: reply['text'] as String,
      detectedSourceLang: results
          .map((result) => result.detectedSourceLang)
          .firstWhere((lang) => lang != null, orElse: () => null),
    );
  }

  Future<_BatchResult> _translateBatch(
    List<String> batch,
    String targetLang,
    String sourceLang,
  ) async {
    Future<TranslationResponse> send(String query) => _raceTranslation(
          query: query,
          targetLang: targetLang,
          sourceLang: sourceLang,
        );

    final combined = await send(batch.join('\n'));
    final reply = runCoreCommand('translation', {
      'op': 'split_batch',
      'text': combined.text,
      'expected': batch.length,
    });
    if (reply['lines'] case final List lines) {
      return _BatchResult(
        lines: lines.cast<String>(),
        detectedSourceLang: combined.detectedSourceLang,
      );
    }
    final individual = await Future.wait(batch.map(send));
    return _BatchResult(
      lines: [for (final result in individual) result.text],
      detectedSourceLang: individual
          .map((result) => result.detectedSourceLang)
          .firstWhere((lang) => lang != null, orElse: () => null),
    );
  }

  /// Fires every keyless backend at once and keeps the first usable reply.
  Future<TranslationResponse> _raceTranslation({
    required String query,
    required String targetLang,
    required String sourceLang,
  }) async {
    final completer = Completer<TranslationResponse>();
    final clients = <HttpClient>[];
    var failures = 0;
    Object? lastError;

    final plan = runCoreCommand('translation', {
      'op': 'requests',
      'query': query,
      'source': sourceLang,
      'target': targetLang,
      'hosts': hosts,
    });
    final attempts = (plan['requests'] as List).cast<Map>();

    void settleFailure(Object error) {
      if (completer.isCompleted) return;
      lastError = error;
      failures += 1;
      debugPrint(
          'Translation starter failed ($failures/${attempts.length}): $error');
      if (failures >= attempts.length && !completer.isCompleted) {
        completer.completeError(
          HttpException(
            'Translation service unavailable: ${lastError ?? "all translation endpoints failed"}',
          ),
        );
      }
    }

    void settleSuccess(TranslationResponse result) {
      if (completer.isCompleted) return;
      completer.complete(result);
      for (final client in clients) {
        client.close(force: true);
      }
    }

    for (final attempt in attempts) {
      final client = HttpClient()..connectionTimeout = _timeout;
      clients.add(client);
      _send(attempt, client).then<void>(
        settleSuccess,
        onError: settleFailure,
      );
    }

    try {
      return await completer.future.timeout(_timeout);
    } on TimeoutException {
      for (final client in clients) {
        client.close(force: true);
      }
      throw HttpException(
        'Translation service unavailable: ${lastError ?? "timed out"}',
      );
    } finally {
      // Losers may still be mid-flight after a successful race; close them so
      // sockets do not linger until the OS timeout.
      if (completer.isCompleted) {
        for (final client in clients) {
          client.close(force: true);
        }
      }
    }
  }

  Future<TranslationResponse> _send(Map plan, HttpClient client) async {
    final uri = Uri.parse(plan['url'] as String);
    final form = plan['form'] as String?;
    final request = await client.openUrl(form == null ? 'GET' : 'POST', uri);
    request.headers
        .set(HttpHeaders.userAgentHeader, plan['user_agent'] as String);
    if (form != null) {
      final bytes = utf8.encode(form);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded; charset=utf-8',
      );
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(_timeout);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
          'Translation endpoint returned HTTP ${response.statusCode}');
    }
    final result = runCoreCommand('translation', {
      'op': 'parse_response',
      'provider': plan['provider'],
      'body': await response.transform(utf8.decoder).join(),
    })['result'] as Map?;
    if (result == null) {
      throw const FormatException(
          'Translation endpoint provided no usable text');
    }
    return TranslationResponse(
      text: result['text'] as String,
      detectedSourceLang: result['detected'] as String?,
    );
  }
}

class _BatchResult {
  final List<String> lines;
  final String? detectedSourceLang;

  const _BatchResult({
    required this.lines,
    this.detectedSourceLang,
  });
}

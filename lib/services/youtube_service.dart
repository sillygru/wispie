// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/rust/native_command.dart';
import 'shared_http_client.dart';

/// One search hit from YouTube.
class YouTubeVideo {
  final String id;
  final String title;
  final String artist;
  final Duration? duration;

  const YouTubeVideo({
    required this.id,
    required this.title,
    required this.artist,
    this.duration,
  });

  /// 480 wide on purpose: display surfaces ask for `maxresdefault` on top of it
  /// and need a URL to fall back to that every video has.
  String get thumbnailUrl => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
}

/// A resolved audio rendition. [expiresAt] is derived from the signed URL's own
/// `expire` parameter, so callers never hold a URL past the point YouTube
/// accepts it.
class YouTubeAudioStream {
  final Uri url;
  final String mimeType;
  final String itag;
  final int? contentLength;
  final DateTime expiresAt;

  const YouTubeAudioStream({
    required this.url,
    required this.mimeType,
    required this.itag,
    required this.contentLength,
    required this.expiresAt,
  });

  String get containerExtension =>
      mimeType.startsWith('audio/webm') ? 'webm' : 'm4a';

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class YouTubeVideoStream {
  final Uri url;
  final String mimeType;
  final DateTime expiresAt;

  const YouTubeVideoStream({
    required this.url,
    required this.mimeType,
    required this.expiresAt,
  });
}

enum YouTubeErrorKind {
  network,
  rateLimited,
  unavailable,
  blocked,
  invalidResponse,
  other,
}

class YouTubeApiException implements Exception {
  final String message;
  final YouTubeErrorKind kind;
  final int? statusCode;

  const YouTubeApiException(
    this.message, {
    this.kind = YouTubeErrorKind.other,
    this.statusCode,
  });

  @override
  String toString() => 'YouTubeApiException: $message';
}

/// Minimal InnerTube client: search and player, with the client rotation every
/// current open-source implementation needs.
///
/// YouTube does not publish a streaming API. Each request therefore presents a
/// real client profile (Android VR, iOS, Android, TV, web) and the app takes
/// whichever profile answers with a direct audio URL. Profiles drift: YouTube
/// enforces attestation on some of them and starts returning 403s, so a failure
/// rotates the profile instead of failing the track, and the one that worked is
/// tried first next time.
class YouTubeService {
  YouTubeService({HttpClient? client})
      : _client = client ?? SharedHttpClient.instance;

  static final YouTubeService instance = YouTubeService();

  static const Duration _timeout = Duration(seconds: 12);
  static const int _maxCachedSearches = 24;
  static const Duration _searchTtl = Duration(minutes: 10);

  /// The player endpoint is much cheaper than streaming, but a burst of
  /// one request per queue row still reads as a scraper. Three keeps a search
  /// result responsive without ever hammering the endpoint.
  static const int _maxConcurrentRequests = 3;
  static final _policy =
      runCoreCommand('youtube', {'action': 'playback_policy'});
  static final _rateLimitCooldown =
      Duration(milliseconds: _policy['rate_limit_ms'] as int);
  static final _profilePenalty =
      Duration(milliseconds: _policy['profile_penalty_ms'] as int);

  /// Users behind a blocked IP can point a build at an Invidious or Piped
  /// instance: `--dart-define=YOUTUBE_RESOLVER_URL=https://invidious.example`.
  static const String _resolverBase =
      String.fromEnvironment('YOUTUBE_RESOLVER_URL');

  static final _profiles = (_policy['profiles'] as List)
      .cast<Map<String, dynamic>>()
      .map(_ClientProfile.fromJson)
      .toList(growable: false);
  static final _webProfile = _ClientProfile.fromJson(
    _policy['web'] as Map<String, dynamic>,
  );

  final HttpClient _client;

  final LinkedHashMap<String, _CachedSearch> _searchCache =
      LinkedHashMap<String, _CachedSearch>();
  final Map<String, YouTubeAudioStream> _audioCache = {};
  final Map<String, YouTubeVideoStream> _videoCache = {};
  final Map<int, DateTime> _profileBlockedUntil = {};

  int _preferredProfile = 0;
  int _activeRequests = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  DateTime? _cooldownUntil;

  /// True while every profile is cooling down, so the UI can say "wait" instead
  /// of blaming the connection.
  bool get isRateLimited =>
      _cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!);

  Future<List<YouTubeVideo>> search(String query, {int limit = 25}) async {
    final normalized = query.trim();
    if (normalized.isEmpty) return const [];

    final cached = _searchCache.remove(normalized);
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      _searchCache[normalized] = cached;
      return cached.videos;
    }

    _ClientProfile? searchProfile([YouTubeErrorKind? error]) {
      final result = runCoreCommand('youtube', {
        'action': 'search_profile',
        'previous_error': error?.name,
      });
      return switch (result['profile']) {
        'web' => _webProfile,
        'primary' => _profiles.first,
        _ => null,
      };
    }

    Future<Map<String, dynamic>> fetch(_ClientProfile profile) => _postJson(
          'search',
          _playbackBody(profile, normalized),
          profile: profile,
        );

    Map<String, dynamic> json;
    try {
      json = await fetch(searchProfile()!);
    } on YouTubeApiException catch (error) {
      final fallback = searchProfile(error.kind);
      if (fallback == null) rethrow;
      json = await fetch(fallback);
    }

    final videos = <YouTubeVideo>[];
    final seen = <String>{};
    _collectVideos(json, videos, seen, limit);
    final result = List<YouTubeVideo>.unmodifiable(videos);
    _searchCache[normalized] = _CachedSearch(
      videos: result,
      expiresAt: DateTime.now().add(_searchTtl),
    );
    while (_searchCache.length > _maxCachedSearches) {
      _searchCache.remove(_searchCache.keys.first);
    }
    return result;
  }

  /// Resolves the best audio-only rendition for [videoId].
  Future<YouTubeAudioStream> resolveAudioStream(String videoId) async {
    final id = videoId.trim();
    if (id.isEmpty) {
      throw const YouTubeApiException('YouTube video ID is missing.');
    }

    final cached = _audioCache[id];
    if (cached != null && !cached.isExpired) return cached;

    final resolved = await _withRequestSlot(() => _resolveAudio(id));
    _audioCache[id] = resolved;
    _pruneAudioCache();
    return resolved;
  }

  /// Video-only rendition for the player's video pane. Deliberately never
  /// cached on disk: it is decoded in RAM and dropped when the pane closes.
  Future<YouTubeVideoStream> resolveVideoStream(String videoId) async {
    final id = videoId.trim();
    if (id.isEmpty) {
      throw const YouTubeApiException('YouTube video ID is missing.');
    }

    final cached = _videoCache[id];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached;
    }

    final resolved = await _withRequestSlot(() => _resolveVideo(id));
    _videoCache[id] = resolved;
    return resolved;
  }

  /// Called by the audio source when the CDN refuses a URL. The profile that
  /// produced it is benched so the retry asks a different client — unless the
  /// URL had simply run out its six hours, which says nothing about the client.
  void reportStreamFailure(String videoId) {
    final cached = _audioCache.remove(videoId);
    if (cached != null && cached.isExpired) return;
    _profileBlockedUntil[_preferredProfile] =
        DateTime.now().add(_profilePenalty);
  }

  void clearCaches() {
    _searchCache.clear();
    _audioCache.clear();
    _videoCache.clear();
  }

  Future<YouTubeAudioStream> _resolveAudio(String id) =>
      _resolve(id, video: false, decode: _audioFromResponse);

  Future<T> _resolve<T>(
    String id, {
    required bool video,
    required T? Function(Map<String, dynamic>) decode,
  }) async {
    final preferred = _preferredProfile;
    final attempted = <int>[];
    var sawUnplayable = false;
    var triedProxy = false;
    while (true) {
      final next = runCoreCommand('youtube', {
        'action': 'resolution_step',
        'preferred': preferred,
        'blocked_until': [
          for (var index = 0; index < _profiles.length; index++)
            _profileBlockedUntil[index]?.millisecondsSinceEpoch,
        ],
        'attempted': attempted,
        'now_ms': DateTime.now().millisecondsSinceEpoch,
        'may_use_proxy': !triedProxy && _resolverConfigured && !isRateLimited,
        'saw_unplayable': sawUnplayable,
        'video': video,
      });
      switch (next['step']) {
        case 'player':
          final index = next['index'] as int;
          attempted.add(index);
          final response = await _requestPlayer(id, index);
          if (response == null) continue;
          final stream = decode(response);
          if (stream != null) {
            _preferredProfile = index;
            return stream;
          }
          sawUnplayable = true;
        case 'proxy':
          triedProxy = true;
          final stream = await _throughProxy(id, wantVideo: video);
          if (stream is T) return stream;
        case 'no_audio':
          throw const YouTubeApiException(
            'YouTube offered no playable audio rendition.',
            kind: YouTubeErrorKind.blocked,
          );
        case 'no_answer':
          throw const YouTubeApiException(
            'No YouTube client answered.',
            kind: YouTubeErrorKind.blocked,
          );
        case 'no_video':
          throw const YouTubeApiException(
            'No YouTube client offered a playable video rendition.',
            kind: YouTubeErrorKind.unavailable,
          );
        default:
          throw StateError('Unknown stream resolution step: ${next['step']}');
      }
    }
  }

  YouTubeAudioStream? _audioFromResponse(Map<String, dynamic> response) {
    final selected = _selectStream(response, video: false);
    if (selected == null) return null;
    return YouTubeAudioStream(
      url: selected.url,
      mimeType: selected.mime,
      itag: selected.itag,
      contentLength: selected.contentLength,
      expiresAt: _expiryOf(selected.url),
    );
  }

  Future<YouTubeVideoStream> _resolveVideo(String id) =>
      _resolve(id, video: true, decode: _videoFromResponse);

  YouTubeVideoStream? _videoFromResponse(Map<String, dynamic> response) {
    final selected = _selectStream(response, video: true);
    if (selected == null) return null;
    return YouTubeVideoStream(
      url: selected.url,
      mimeType: selected.mime,
      expiresAt: _expiryOf(selected.url),
    );
  }

  ({Uri url, String mime, String itag, int? contentLength})? _selectStream(
    Map<String, dynamic> response, {
    required bool video,
  }) {
    final streaming = response['streamingData'];
    if (streaming is! Map) return null;

    final formats = <Map<String, Object?>>[];
    final urls = <Uri>[];
    final lengths = <int?>[];
    for (final key in const ['formats', 'adaptiveFormats']) {
      final entries = streaming[key];
      if (entries is! List) continue;
      for (final entry in entries) {
        if (entry is! Map) continue;
        final url = _directUrl(Map<String, dynamic>.from(entry));
        if (url == null) continue;
        formats.add({
          'index': urls.length,
          'adaptive': key == 'adaptiveFormats',
          'mime': entry['mimeType']?.toString() ?? '',
          'itag': entry['itag']?.toString(),
          'bitrate': _intOrNull(entry['bitrate']) ?? 0,
          'height': _intOrNull(entry['height']) ?? 0,
        });
        urls.add(url);
        lengths.add(_intOrNull(entry['contentLength']));
      }
    }
    final selected = runCoreCommand('youtube', {
      'action': 'select_stream',
      'video': video,
      'formats': formats,
    })['selection'] as Map<String, dynamic>?;
    if (selected == null) return null;
    final index = selected['index'] as int;
    return (
      url: urls[index],
      mime: selected['mime'] as String,
      itag: selected['itag'] as String,
      contentLength: lengths[index],
    );
  }

  /// One player request. Returns null when this client cannot answer, and
  /// benches the client when the refusal is about the client rather than the
  /// video (bot checks, 403s) so the next track skips it.
  Future<Map<String, dynamic>?> _requestPlayer(String id, int index) async {
    final profile = _profiles[index];
    try {
      final response = await _postJson(
        'player',
        _playbackBody(profile, id, player: true),
        profile: profile,
      );
      final status = response['playabilityStatus'];
      final decision = runCoreCommand('youtube', {
        'action': 'playability',
        'state': status is Map ? status['status']?.toString() : null,
        'reason': status is Map ? status['reason']?.toString() : null,
      });
      if (decision['kind'] == 'blocked') {
        _profileBlockedUntil[index] = DateTime.now().add(_profilePenalty);
      }
      if (decision['kind'] != 'accepted') return null;
      return response;
    } on YouTubeApiException catch (error) {
      if (error.kind == YouTubeErrorKind.rateLimited) rethrow;
      if (error.kind == YouTubeErrorKind.blocked) {
        _profileBlockedUntil[index] = DateTime.now().add(_profilePenalty);
      }
      return null;
    }
  }

  bool get _resolverConfigured => _resolverBase.trim().isNotEmpty;

  Future<Object?> _throughProxy(String id, {required bool wantVideo}) async {
    try {
      return await _resolveThroughProxy(id, wantVideo: wantVideo);
    } on Object catch (error) {
      debugPrint('YouTube resolver failed: $error');
      return null;
    }
  }

  /// Last resort for a blocked network: an Invidious or Piped instance returns
  /// stream URLs that are not tied to this device's IP.
  Future<Object?> _resolveThroughProxy(
    String id, {
    required bool wantVideo,
  }) async {
    final requests = runCoreCommand('youtube', {
      'action': 'proxy_requests',
      'base': _resolverBase,
      'id': id,
    });
    for (final candidate in (requests['urls'] as List).cast<String>()) {
      final uri = Uri.tryParse(candidate);
      if (uri == null) continue;
      try {
        final response = await _send(uri, profile: _webProfile);
        if (response.statusCode < HttpStatus.ok ||
            response.statusCode >= HttpStatus.multipleChoices) {
          await _drain(response);
          continue;
        }
        final reply = runCoreCommand('youtube', {
          'action': 'proxy_streams',
          'response': jsonDecode(await _readBody(response)),
          'video': wantVideo,
        });
        for (final stream in (reply['streams'] as List).cast<Map>()) {
          final url = Uri.tryParse(stream['url'] as String);
          if (url == null) continue;
          final mime = stream['mime'] as String;
          final expiresAt = _expiryOf(url);
          if (wantVideo) {
            return YouTubeVideoStream(
              url: url,
              mimeType: mime,
              expiresAt: expiresAt,
            );
          }
          return YouTubeAudioStream(
            url: url,
            mimeType: mime,
            itag: stream['itag'] as String,
            contentLength: stream['content_length'] as int?,
            expiresAt: expiresAt,
          );
        }
      } on Object catch (error) {
        debugPrint('YouTube resolver $candidate failed: $error');
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _postJson(
    String endpoint,
    Map<String, dynamic> body, {
    required _ClientProfile profile,
  }) async {
    final plan = runCoreCommand('youtube', {
      'action': 'playback_route',
      'endpoint': endpoint,
    });
    final route = plan['route'] as Map;
    final uri = Uri.https(
      plan['host'] as String,
      route['path'] as String,
      (route['query'] as Map).cast<String, String>(),
    );

    final response = await _send(
      uri,
      method: 'POST',
      profile: profile,
      body: jsonEncode(body),
    );

    final status = response.statusCode;
    final action = runCoreCommand('youtube', {
      'action': 'playback_status',
      'status': status,
    })['action'];
    if (action != 'accept') {
      await _drain(response);
      if (action == 'rate_limited') {
        _cooldownUntil = DateTime.now().add(_rateLimitCooldown);
        throw const YouTubeApiException(
          'YouTube is rate limiting requests.',
          kind: YouTubeErrorKind.rateLimited,
          statusCode: 429,
        );
      }
      if (action == 'forbidden') {
        throw const YouTubeApiException(
          'YouTube refused the request.',
          kind: YouTubeErrorKind.blocked,
          statusCode: 403,
        );
      }
      final kind = switch (action) {
        'blocked' => YouTubeErrorKind.blocked,
        'unavailable' => YouTubeErrorKind.unavailable,
        _ => YouTubeErrorKind.other,
      };
      throw YouTubeApiException(
        'YouTube $endpoint returned HTTP $status.',
        kind: kind,
        statusCode: status,
      );
    }

    final text = await _readBody(response);
    if (text.trim().isEmpty) return const {};
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const YouTubeApiException(
        'YouTube returned an unexpected response.',
        kind: YouTubeErrorKind.invalidResponse,
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  Map<String, dynamic> _playbackBody(
    _ClientProfile profile,
    String query, {
    bool player = false,
  }) =>
      runCoreCommand('youtube', {
        'action': 'playback_body',
        'client': profile.client,
        'query': query,
        'player': player,
      })['body'] as Map<String, dynamic>;

  Future<T> _withRequestSlot<T>(Future<T> Function() task) async {
    final cooldown = _cooldownUntil;
    if (cooldown != null && DateTime.now().isBefore(cooldown)) {
      throw const YouTubeApiException(
        'YouTube is rate limiting requests.',
        kind: YouTubeErrorKind.rateLimited,
        statusCode: 429,
      );
    }
    while (_activeRequests >= _maxConcurrentRequests) {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
    }
    _activeRequests++;
    try {
      return await task();
    } finally {
      _activeRequests--;
      if (_waiters.isNotEmpty) _waiters.removeFirst().complete();
    }
  }

  void _pruneAudioCache() {
    if (_audioCache.length <= 64) return;
    final now = DateTime.now();
    _audioCache.removeWhere((_, stream) => now.isAfter(stream.expiresAt));
    while (_audioCache.length > 64) {
      _audioCache.remove(_audioCache.keys.first);
    }
  }

  Uri? _directUrl(Map<String, dynamic> format) {
    // A `signatureCipher` needs the player JavaScript's cipher. Skipping that
    // profile and asking the next client is both cheaper and far more stable
    // than shipping a JavaScript interpreter.
    final raw = format['url']?.toString();
    if (raw == null || raw.isEmpty) return null;
    return Uri.tryParse(raw);
  }

  DateTime _expiryOf(Uri url) {
    final result = runCoreCommand('youtube', {
      'action': 'stream_expiry',
      'signed_seconds': int.tryParse(url.queryParameters['expire'] ?? ''),
      'now_ms': DateTime.now().millisecondsSinceEpoch,
    });
    return DateTime.fromMillisecondsSinceEpoch(result['expires_ms'] as int);
  }

  Future<HttpClientResponse> _send(
    Uri uri, {
    required _ClientProfile profile,
    String? body,
    String method = 'GET',
  }) async {
    try {
      final request = await _client.openUrl(method, uri).timeout(_timeout);
      for (final header in profile.headers.entries) {
        request.headers.set(header.key, header.value);
      }
      if (body != null) request.write(body);
      return await request.close().timeout(_timeout);
    } on TimeoutException {
      throw const YouTubeApiException(
        'YouTube request timed out.',
        kind: YouTubeErrorKind.network,
      );
    } on SocketException {
      throw const YouTubeApiException(
        'Could not connect to YouTube.',
        kind: YouTubeErrorKind.network,
      );
    } on HttpException {
      throw const YouTubeApiException(
        'YouTube request failed.',
        kind: YouTubeErrorKind.network,
      );
    }
  }

  Future<String> _readBody(HttpClientResponse response) async {
    try {
      return await response.transform(utf8.decoder).join().timeout(_timeout);
    } on TimeoutException {
      throw const YouTubeApiException(
        'YouTube response timed out.',
        kind: YouTubeErrorKind.network,
      );
    } on SocketException {
      throw const YouTubeApiException(
        'Could not read the YouTube response.',
        kind: YouTubeErrorKind.network,
      );
    }
  }

  Future<void> _drain(HttpClientResponse response) async {
    try {
      await response.drain<void>().timeout(_timeout);
    } catch (_) {
      // The body of a failed response is only worth discarding.
    }
  }

  /// Search responses nest renderers differently between client versions, so
  /// results are collected by shape (a video ID plus a title) instead of by a
  /// path that breaks on the next rollout.
  void _collectVideos(
    Object? node,
    List<YouTubeVideo> out,
    Set<String> seen,
    int limit,
  ) {
    if (out.length >= limit) return;
    if (node is List) {
      for (final child in node) {
        _collectVideos(child, out, seen, limit);
        if (out.length >= limit) return;
      }
      return;
    }
    if (node is! Map) return;

    final id = node['videoId']?.toString();
    if (id != null && id.length == 11 && !seen.contains(id)) {
      final title = _text(node['title']) ?? _text(node['headline']);
      final isLive =
          node['isLiveNow'] == true || node['upcomingEventData'] != null;
      if (title != null && title.isNotEmpty && !isLive) {
        seen.add(id);
        out.add(
          YouTubeVideo(
            id: id,
            title: title,
            artist: _text(node['longBylineText']) ??
                _text(node['ownerText']) ??
                _text(node['shortBylineText']) ??
                _text(node['subtitle']) ??
                '',
            duration: _parseDuration(_text(node['lengthText'])),
          ),
        );
      }
    }

    for (final value in node.values) {
      if (value is Map || value is List) {
        _collectVideos(value, out, seen, limit);
        if (out.length >= limit) return;
      }
    }
  }

  /// InnerTube text runs come back as `{runs: [{text}]}` or
  /// `{simpleText: "..."}` depending on the field.
  String? _text(Object? node) {
    if (node is String) return node;
    if (node is! Map) return null;
    final simple = node['simpleText']?.toString();
    if (simple != null) return simple;
    final runs = node['runs'];
    if (runs is List) {
      final buffer = StringBuffer();
      for (final run in runs) {
        if (run is Map) buffer.write(run['text']?.toString() ?? '');
      }
      final text = buffer.toString().trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }

  Duration? _parseDuration(String? text) {
    if (text == null) return null;
    final parts = text.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    var seconds = 0;
    for (final part in parts) {
      final value = int.tryParse(part.trim());
      if (value == null) return null;
      seconds = seconds * 60 + value;
    }
    return seconds > 0 ? Duration(seconds: seconds) : null;
  }

  static int? _intOrNull(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '');
  }
}

class _ClientProfile {
  final Map<String, dynamic> client;
  final Map<String, String> headers;

  _ClientProfile.fromJson(Map<String, dynamic> json)
      : client = json['client'] as Map<String, dynamic>,
        headers = (json['headers'] as Map).cast<String, String>();
}

class _CachedSearch {
  final List<YouTubeVideo> videos;
  final DateTime expiresAt;

  const _CachedSearch({required this.videos, required this.expiresAt});
}

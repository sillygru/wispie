// SPDX-License-Identifier: GPL-3.0-only
import '../../data/rust/native_command.dart';

/// A signed-in YouTube *web* session, expressed as the cookies a browser holds
/// after logging in at youtube.com.
///
/// This is deliberately not OAuth: it needs no developer client, no consent
/// screen and no per-app API quota. Requests are signed the same way the
/// YouTube web client signs them, with `SAPISIDHASH` over the session's
/// `SAPISID`, so Google treats them as an ordinary signed-in browser.
class YouTubeWebSession {
  /// Cookie name -> value, in the order they were collected so a header stays
  /// stable between requests.
  final Map<String, String> cookies;

  /// Which Google account in this browser session to act as. `X-Goog-AuthUser`
  /// indexes the account switcher; 0 is the default account.
  final int authUser;

  const YouTubeWebSession({required this.cookies, this.authUser = 0});

  /// The origin the hash is bound to. YouTube's own web client uses its www
  /// origin, and a hash minted for another origin is rejected. YouTube Music is
  /// a separate origin whose client needs a hash over its own URL.
  static const String origin = 'https://www.youtube.com';
  static const String musicOrigin = 'https://music.youtube.com';

  static YouTubeWebSession? fromCookies(
    Map<String, String> cookies, {
    int authUser = 0,
  }) {
    final reply = _session('clean', {'cookies': _entries(cookies)});
    if (reply['usable'] != true) return null;
    return YouTubeWebSession(cookies: _cookies(reply), authUser: authUser);
  }

  String? get secret =>
      _headers(DateTime.fromMillisecondsSinceEpoch(0), origin)['secret']
          as String?;

  bool get isUsable => secret != null;

  String get cookieHeader =>
      _headers(DateTime.fromMillisecondsSinceEpoch(0), origin)['cookie']
          as String;

  String authorizationHeader(DateTime now, {String origin = origin}) =>
      _headers(now, origin)['authorization'] as String;

  Map<String, dynamic> _headers(DateTime now, String origin) =>
      _session('headers', {
        'cookies': _entries(cookies),
        'seconds': now.millisecondsSinceEpoch ~/ 1000,
        'origin': origin,
      });

  /// Headers that make a request act as this account. The transport adds its
  /// own client identity on top.
  Map<String, String> authHeaders(DateTime now, {String origin = origin}) {
    final headers = _headers(now, origin);
    final authorization = headers['authorization'] as String;
    return {
      if (authorization.isNotEmpty) 'Authorization': authorization,
      'X-Goog-AuthUser': '$authUser',
      'Cookie': headers['cookie'] as String,
    };
  }

  Map<String, Object?> toJson() => {
        'cookies': cookies,
        'authUser': authUser,
      };

  static YouTubeWebSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final raw = json['cookies'];
    if (raw is! Map) return null;
    final cookies = <String, String>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      if (value is String) cookies['${entry.key}'] = value;
    }
    final authUser = json['authUser'];
    return fromCookies(
      cookies,
      authUser: authUser is int ? authUser : int.tryParse('$authUser') ?? 0,
    );
  }

  /// Merges [other] on top of this session. Used when a later harvest finds a
  /// rotated cookie without having re-read the whole jar.
  YouTubeWebSession merge(YouTubeWebSession other) {
    return YouTubeWebSession(
      cookies: {...cookies, ...other.cookies},
      authUser: other.authUser,
    );
  }
}

/// Reads cookies out of the shapes people actually have on hand: a `Cookie`
/// request header copied from devtools, a Netscape `cookies.txt` export, or a
/// JSON list from a cookie-export extension.
///
/// Browsers keep the sign-in cookies HttpOnly, so they never appear in
/// `document.cookie`; a `Cookie` header from a network request or an exported
/// jar is the only way to get them. That is also why this parser exists at all
/// on desktop, where no WebView is available to read the jar directly.
class YouTubeCookieParser {
  const YouTubeCookieParser._();

  static bool isYouTubeDomain(String domain) =>
      _session('domain', {'domain': domain})['matches'] as bool;

  static Map<String, String> parse(String raw) =>
      _cookies(_session('parse', {'raw': raw}));
}

List<List<String>> _entries(Map<String, String> cookies) => [
      for (final entry in cookies.entries) [entry.key, entry.value],
    ];

Map<String, String> _cookies(Map<String, dynamic> reply) => {
      for (final row in (reply['cookies'] as List).cast<List>())
        row[0] as String: row[1] as String,
    };

Map<String, dynamic> _session(String op, Map<String, Object?> fields) =>
    runCoreCommand('youtube_session', {'op': op, ...fields});

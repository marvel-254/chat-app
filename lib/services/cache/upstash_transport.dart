import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cache_core.dart';

/// Upstash Redis over its HTTP/REST API (server-side only).
///
/// The Redis REST URL and token come from the environment of the *server* that
/// runs this class. They must never be bundled into Flutter or a web bundle.
///
/// Supported commands: GET, SET (with EX/PX/optional NX), DEL, EXISTS,
/// INCR (rate-limit counters), and a small EVAL-free pipeline via MGET for
/// batch reads. All operations are best-effort: failures throw
/// [CacheException] and the caller falls back to Supabase.
class UpstashRedisTransport implements CacheTransport {
  UpstashRedisTransport({
    required this.url,
    required this.token,
    http.Client? client,
    this.connectTimeout = const Duration(seconds: 2),
    this.readTimeout = const Duration(seconds: 3),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final String url; // e.g. https://xxx.upstash.io
  final String token;
  final http.Client _client;
  final bool _ownsClient;
  final Duration connectTimeout;
  final Duration readTimeout;

  @override
  Future<Object?> send(List<Object?> command) async {
    final base = Uri.parse(url);
    final uri = base.replace(
      path: base.path.replaceAll(RegExp(r'/$'), ''),
      query: base.hasQuery ? base.query : null,
    );
    final request = http.Request('POST', uri)
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      })
      ..body = jsonEncode(command); // Upstash REST: a JSON array of command args

    http.Response response;
    try {
      final streamed = await _client
          .send(request)
          .timeout(connectTimeout + readTimeout,
              onTimeout: () => throw const CacheException('upstash connect timeout'))
          .then((s) => http.Response.fromStream(s));
      response = streamed;
    } on CacheException {
      rethrow;
    } catch (e) {
      throw CacheException('upstash transport failed', cause: e);
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CacheException(
        'upstash responded ${response.statusCode}',
        cause: response.body.isEmpty ? null : response.body.substring(0, response.body.length > 500 ? 500 : response.body.length),
      );
    }
    if (response.body.isEmpty) return null;
    try {
      final decoded = jsonDecode(response.body);
      // Upstash wraps command results in {result: ...}.
      if (decoded is Map && decoded.containsKey('result')) return decoded['result'];
      return decoded;
    } catch (e) {
      throw CacheException('upstash returned invalid JSON', cause: e);
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}

/// Convenience factory reading credentials from environment. Intended for
/// **server-side** entrypoints only. Throws if missing so fail-closed is loud
/// at startup while the app still works without the cache (callers degrade).
UpstashRedisTransport? upstashTransportFromEnvironment([
  Map<String, String>? env,
]) {
  final e = env ?? const <String, String>{};
  final url = e['UPSTASH_REDIS_REST_URL'];
  final token = e['UPSTASH_REDIS_REST_TOKEN'];
  if (url == null || url.isEmpty || token == null || token.isEmpty) return null;
  // Guard against accidentally shipping a secret to the client bundle.
  if (const bool.fromEnvironment('flutter.web')) {
    throw StateError(
      'Upstash credentials must never be present in a web build; '
      'route Redis through a server-side proxy.',
    );
  }
  return UpstashRedisTransport(url: url, token: token);
}
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The session token, in memory only (A1 owner decision): never written to
/// shared_preferences, files or logs. After the app is closed the person logs
/// in again.
class ApiToken {
  String? _value;

  String? get value => _value;
  bool get isSet => _value != null;

  void set(String token) => _value = token;
  void clear() => _value = null;

  @override
  String toString() => 'ApiToken(${isSet ? 'set' : 'none'})';
}

/// A failed request. [code] is the server's short code (B2 style
/// `{"error": "..."}`), or one of:
/// - `network`: no connection, the server did not answer, or 10 s passed;
/// - `bad_response`: the answer was not the JSON the app expects;
/// - `http_<status>`: an error without a code.
/// Never holds a URL, a body, a token, a password or a phone number.
class ApiException implements Exception {
  const ApiException(this.code, {this.status, this.retryAfter, this.fields = const []});

  final String code;

  /// HTTP status, null for `network`.
  final int? status;

  /// Seconds to wait (429 `too_many_tries`), if the server said so.
  final int? retryAfter;

  /// `invalid_request`: the names of the refused fields (B3 style
  /// `"fields": ["pin_code"]`), short codes only. Never the values.
  final List<String> fields;

  bool get isNetwork => code == 'network';

  @override
  String toString() => 'ApiException($code${status == null ? '' : ', $status'})';
}

/// One small JSON client over `package:http` (A1).
/// - JSON in and out, UTF-8; `Authorization: Bearer <token>` when signed in.
/// - Every request stops after [timeout] (10 s) -> `ApiException('network')`.
/// - A 401 `not_signed_in` clears the token (the session ended on the server).
/// - Logs nothing but the error code and status (debug builds only).
class ApiClient {
  ApiClient({
    required this.baseUri,
    http.Client? client,
    ApiToken? token,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       token = token ?? ApiToken();

  static const apiPrefix = '/api/v1';

  final Uri baseUri;
  final ApiToken token;
  final Duration timeout;
  final http.Client _client;

  /// [query]: fixed, non-personal values only (e.g. `days=30`).
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) =>
      send('GET', path, query: query);

  Future<Map<String, dynamic>> post(String path, [Map<String, Object?>? body]) =>
      send('POST', path, body: body);

  /// Sends one request to `/api/v1` + [path]. Returns the JSON object of a
  /// 2xx answer ({} when it has no body, e.g. 204). Throws [ApiException].
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) async {
    final response = await _exchange(
      method,
      path,
      query: query,
      bytes: body == null ? null : utf8.encode(jsonEncode(body)),
      contentType: body == null ? null : 'application/json; charset=utf-8',
    );
    return _json(response);
  }

  /// Raw bytes up (A2 photos: `image/jpeg` / `image/png`), JSON back.
  /// Photos get [photoTimeout] (a 5 MB file on home Wi-Fi).
  Future<Map<String, dynamic>> sendBytes(String method, String path, Uint8List bytes, String contentType) async =>
      _json(await _exchange(method, path, bytes: bytes, contentType: contentType, limit: photoTimeout));

  /// Raw bytes down (A2 photos), kept in memory only by the caller.
  Future<Uint8List> getBytes(String path) async =>
      (await _exchange('GET', path, accept: 'image/jpeg, image/png', limit: photoTimeout)).bodyBytes;

  static const photoTimeout = Duration(seconds: 30);

  Map<String, dynamic> _json(http.Response response) {
    final decoded = _decode(response);
    if (decoded == null && response.bodyBytes.isNotEmpty) {
      _log('bad_response', response.statusCode);
      throw ApiException('bad_response', status: response.statusCode);
    }
    return decoded ?? <String, dynamic>{};
  }

  /// One request; returns a 2xx answer or throws [ApiException].
  Future<http.Response> _exchange(
    String method,
    String path, {
    Map<String, String>? query,
    List<int>? bytes,
    String? contentType,
    String accept = 'application/json',
    Duration? limit,
  }) async {
    assert(path.startsWith('/') && !path.contains('?'), 'path only; a query goes in [query]');
    final url = baseUri.replace(path: '$apiPrefix$path', queryParameters: query);
    final request = http.Request(method, url)..headers['Accept'] = accept;
    final t = token.value;
    if (t != null) request.headers['Authorization'] = 'Bearer $t';
    if (bytes != null) {
      request.headers['Content-Type'] = contentType!;
      request.bodyBytes = bytes;
    }

    final wait = limit ?? timeout;
    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(wait);
      response = await http.Response.fromStream(streamed).timeout(wait);
    } on Object catch (e) {
      // TimeoutException, SocketException, ClientException, ...: one answer.
      _log('network', null, e.runtimeType.toString());
      throw const ApiException('network');
    }

    final status = response.statusCode;
    if (status >= 200 && status < 300) return response;

    final decoded = _decode(response);
    final code = decoded?['error'];
    final error = ApiException(
      // Only B2-style short codes; any other text is never kept or logged.
      code is String && _shortCode.hasMatch(code) ? code : 'http_$status',
      status: status,
      retryAfter: _retryAfter(decoded, response),
      fields: _fields(decoded),
    );
    if (status == 401 && error.code == 'not_signed_in') token.clear();
    _log(error.code, status);
    throw error;
  }

  static final _shortCode = RegExp(r'^[a-z0-9_]{1,64}$');

  static Map<String, dynamic>? _decode(http.Response response) {
    if (response.bodyBytes.isEmpty) return null;
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  static List<String> _fields(Map<String, dynamic>? body) {
    final raw = body?['fields'];
    if (raw is! List) return const [];
    return List.unmodifiable([
      for (final f in raw)
        if (f is String && _shortCode.hasMatch(f)) f,
    ]);
  }

  static int? _retryAfter(Map<String, dynamic>? body, http.Response response) {
    final fromBody = body?['retry_after'];
    if (fromBody is int && fromBody >= 0) return fromBody;
    return int.tryParse(response.headers['retry-after'] ?? '');
  }

  static void _log(String code, int? status, [String? kind]) {
    if (!kDebugMode) return;
    debugPrint('API error: $code${status == null ? '' : ' ($status)'}'
        '${kind == null ? '' : ' [$kind]'}');
  }

  void close() => _client.close();
}

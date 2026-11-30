// A1 item 3: the API config and the small JSON client (MockClient only).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/api/api_client.dart';
import 'package:geopost_ai/api/api_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final base = Uri.parse('http://192.168.1.12:8000');

http.Response jsonResponse(Object body, int status, {Map<String, String>? headers}) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status,
        headers: {'content-type': 'application/json; charset=utf-8', ...?headers});

void main() {
  group('ApiConfig', () {
    test('no API_BASE_URL at build time means demo mode', () {
      expect(ApiConfig.baseUri, isNull);
      expect(ApiConfig.baseUrl, '');
      expect(ApiConfig.isServerMode, isFalse);
    });

    test('accepts scheme, host and port only', () {
      expect(parseApiBaseUrl('http://192.168.1.12:8000').toString(), 'http://192.168.1.12:8000');
      expect(parseApiBaseUrl(' http://192.168.1.12:8000/ ').toString(), 'http://192.168.1.12:8000');
      expect(parseApiBaseUrl('https://api.example.in').toString(), 'https://api.example.in');
    });

    for (final bad in [
      '',
      '   ',
      '192.168.1.12:8000',
      'ftp://192.168.1.12',
      'http://',
      'http://192.168.1.12:8000/api/v1',
      'http://192.168.1.12:8000?x=1',
      'http://192.168.1.12:8000/?',
      'http://192.168.1.12:8000#top',
      'http://user:pass@192.168.1.12:8000',
      'http://user@192.168.1.12:8000',
    ]) {
      test('refuses "$bad"', () => expect(parseApiBaseUrl(bad), isNull));
    }
  });

  group('ApiClient', () {
    late List<String> printed;
    late DebugPrintCallback savedPrint;

    setUp(() {
      printed = [];
      savedPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => printed.add(message ?? '');
    });
    tearDown(() => debugPrint = savedPrint);

    test('success: JSON in and out, UTF-8, path under /api/v1', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUri: base,
        client: MockClient((r) async {
          seen = r;
          return jsonResponse({'display_name': 'Rashid · റഷീദ്'}, 200);
        }),
      );
      final body = await api.post('/auth/login', {'phone': '+919876543210', 'password': 'secret123'});
      expect(body['display_name'], 'Rashid · റഷീദ്');
      expect(seen.method, 'POST');
      expect(seen.url.toString(), 'http://192.168.1.12:8000/api/v1/auth/login');
      expect(seen.url.query, isEmpty); // data only in the body
      expect(seen.headers['Content-Type'], 'application/json; charset=utf-8');
      expect(jsonDecode(utf8.decode(seen.bodyBytes)), {'phone': '+919876543210', 'password': 'secret123'});
      expect(seen.headers.containsKey('Authorization'), isFalse);
    });

    test('204 with no body gives an empty map', () async {
      final api = ApiClient(baseUri: base, client: MockClient((_) async => http.Response('', 204)));
      expect(await api.post('/auth/logout'), isEmpty);
    });

    test('the token is sent as a Bearer header', () async {
      late http.Request seen;
      final token = ApiToken()..set('tok-abc');
      final api = ApiClient(
        baseUri: base,
        token: token,
        client: MockClient((r) async {
          seen = r;
          return jsonResponse({'role': 'resident'}, 200);
        }),
      );
      await api.get('/me');
      expect(seen.headers['Authorization'], 'Bearer tok-abc');
      expect(seen.method, 'GET');
    });

    test('B2 error shape -> code and status', () async {
      final api = ApiClient(
        baseUri: base,
        client: MockClient((_) async => jsonResponse({'error': 'wrong_mobile_or_password'}, 401)),
      );
      await expectLater(
        api.post('/auth/login', {}),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'wrong_mobile_or_password')
            .having((e) => e.status, 'status', 401)),
      );
    });

    test('422 invalid_request', () async {
      final api = ApiClient(
        baseUri: base,
        client: MockClient((_) async => jsonResponse({'error': 'invalid_request'}, 422)),
      );
      await expectLater(
        api.post('/auth/login', {}),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'invalid_request')),
      );
    });

    test('429 with retry_after', () async {
      final api = ApiClient(
        baseUri: base,
        client: MockClient((_) async => jsonResponse({'error': 'too_many_tries', 'retry_after': 840}, 429)),
      );
      await expectLater(
        api.post('/auth/login', {}),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'too_many_tries')
            .having((e) => e.retryAfter, 'retryAfter', 840)),
      );
    });

    test('only short codes are kept; any other server text is dropped', () async {
      final api = ApiClient(
        baseUri: base,
        client: MockClient((_) async => jsonResponse({'error': 'Bad +919876543210 PassWord99'}, 500)),
      );
      await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'http_500')));
    });

    test('an error without a code, or an answer that is not JSON', () async {
      final api = ApiClient(baseUri: base, client: MockClient((_) async => http.Response('<html>', 502)));
      await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'http_502')));
      final ok = ApiClient(baseUri: base, client: MockClient((_) async => http.Response('nope', 200)));
      await expectLater(ok.get('/me'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'bad_response')));
    });

    test('timeout -> network', () async {
      final api = ApiClient(
        baseUri: base,
        timeout: const Duration(milliseconds: 50),
        client: MockClient((_) => Completer<http.Response>().future), // never answers
      );
      await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', isTrue)));
    });

    test('the default timeout is 10 seconds', () {
      expect(ApiClient(baseUri: base).timeout, const Duration(seconds: 10));
    });

    test('no network -> network', () async {
      final api = ApiClient(
        baseUri: base,
        client: MockClient((r) async => throw http.ClientException('Failed host lookup', r.url)),
      );
      await expectLater(
        api.get('/me'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'network').having((e) => e.status, 'status', null)),
      );
    });

    test('401 not_signed_in clears the token; other 401s do not', () async {
      final token = ApiToken()..set('tok-old');
      var answer = jsonResponse({'error': 'wrong_mobile_or_password'}, 401);
      final api = ApiClient(baseUri: base, token: token, client: MockClient((_) async => answer));
      await expectLater(api.get('/me'), throwsA(isA<ApiException>()));
      expect(token.isSet, isTrue);
      answer = jsonResponse({'error': 'not_signed_in'}, 401);
      await expectLater(api.get('/me'), throwsA(isA<ApiException>()));
      expect(token.isSet, isFalse);
    });

    test('nothing secret in debug output or exception text', () async {
      final token = ApiToken()..set('tok-SECRET-1');
      final answers = <http.Response Function(http.Request)>[
        (_) => jsonResponse({'error': 'wrong_mobile_or_password'}, 401),
        (_) => throw http.ClientException('Failed: http://192.168.1.12:8000/api/v1/auth/login +919876543210'),
        (_) => jsonResponse({'error': 'too_many_tries', 'retry_after': 9}, 429),
        (_) => http.Response('<pre>+919876543210 PassWord99</pre>', 500),
      ];
      var i = 0;
      final api = ApiClient(baseUri: base, token: token, client: MockClient((r) async => answers[i++](r)));
      final errors = <String>[];
      for (var n = 0; n < answers.length; n++) {
        try {
          await api.post('/auth/login', {'phone': '+919876543210', 'password': 'PassWord99'});
        } on ApiException catch (e) {
          errors.add(e.toString());
        }
      }
      expect(errors, hasLength(4));
      expect(printed, isNotEmpty); // it did log something (the code)
      for (final text in [...printed, ...errors, token.toString()]) {
        for (final secret in ['9876543210', 'PassWord99', 'tok-SECRET-1', '192.168', '/auth', 'http://']) {
          expect(text.contains(secret), isFalse, reason: '"$secret" in "$text"');
        }
      }
    });
  });
}

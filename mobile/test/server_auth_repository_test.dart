// A1 item 4: ServerAuthRepository against a fake B2 server (MockClient only).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/api/api_client.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/server_auth_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const mobile = '9876543210';
const e164 = '+919876543210';
const goodPassword = 'Secret-pass1';

class Sent {
  Sent(this.method, this.path, this.body, this.auth);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final String? auth;
}

/// Answers by path. Each answer is (status, body) or a thrown exception.
class FakeServer {
  final sent = <Sent>[];
  final answers = <String, List<Object>>{};
  String role = 'resident';
  var tokenCount = 0;

  void on(String path, Object answer) => (answers[path] ??= []).add(answer);

  Map<String, Object> session() => {'token': 'tok-${++tokenCount}', 'role': role, 'expires_at': 'x'};

  late final client = MockClient((r) async {
    final path = r.url.path.replaceFirst('/api/v1', '');
    final body = r.body.isEmpty ? null : jsonDecode(r.body) as Map<String, dynamic>;
    sent.add(Sent(r.method, path, body, r.headers['Authorization']));
    final queue = answers[path];
    final Object answer = (queue != null && queue.isNotEmpty) ? queue.removeAt(0) : _default(path);
    if (answer is Exception) throw answer;
    final (status, json) = answer as (int, Object?);
    return json == null
        ? http.Response('', status)
        : http.Response.bytes(utf8.encode(jsonEncode(json)), status,
            headers: {'content-type': 'application/json; charset=utf-8'});
  });

  Object _default(String path) => switch (path) {
    '/auth/otp/request' => (202, {'sent': true, 'retry_after': 60}),
    '/auth/otp/verify' => (200, {'ticket': 'tkt-1'}),
    '/auth/login' || '/auth/signup' || '/auth/password/reset' || '/auth/partner/setup' => (200, session()),
    '/auth/password/change' => (200, {'changed': true}),
    '/auth/logout' => (204, null),
    '/me' => (200, {'id': 'u1', 'role': role, 'display_name': 'Fathima P', 'phone_last4': '3210'}),
    _ => (404, {'error': 'not_found'}),
  };

  List<String> get paths => sent.map((s) => s.path).toList();
  Sent last(String path) => sent.lastWhere((s) => s.path == path);
}

void main() {
  late FakeServer server;
  late ApiClient api;
  late ServerAuthRepository repo;
  late List<String> names;
  late DateTime now;

  setUp(() {
    server = FakeServer();
    api = ApiClient(baseUri: Uri.parse('http://192.168.1.12:8000'), client: server.client);
    names = [];
    now = DateTime(2026, 11, 30, 10);
    repo = ServerAuthRepository(api: api, onSignedIn: names.add, clock: () => now);
  });

  Future<String> failure(Future<void> Function() action) async {
    try {
      await action();
    } on AuthException catch (e) {
      return e.message;
    }
    fail('no AuthException');
  }

  test('isDemo is false', () => expect(repo.isDemo, isFalse));

  group('password log-in', () {
    test('happy path: +91 in the body only, token kept, name from /me', () async {
      await repo.signInWithPassword(mobile: '98765 43210', password: goodPassword);
      final login = server.last('/auth/login');
      expect(login.body, {'phone': e164, 'password': goodPassword});
      expect(server.paths, ['/auth/login', '/me']);
      expect(server.last('/me').auth, 'Bearer tok-1');
      expect(repo.isSignedIn, isTrue);
      expect(repo.role, 'resident');
      expect(names, ['Fathima P']);
    });

    test('wrong mobile or password -> the normal text', () async {
      server.on('/auth/login', (401, {'error': 'wrong_mobile_or_password'}));
      expect(await failure(() => repo.signInWithPassword(mobile: mobile, password: 'Wrong-pass9')),
          AuthCopy.wrongLogin);
      expect(repo.isSignedIn, isFalse);
    });

    test('a badly formed number never reaches the server', () async {
      expect(await failure(() => repo.signInWithPassword(mobile: '12345', password: goodPassword)),
          AuthCopy.wrongLogin);
      expect(server.sent, isEmpty);
    });

    test('too many tries shows the wait time', () async {
      server.on('/auth/login', (429, {'error': 'too_many_tries', 'retry_after': 840}));
      expect(await failure(() => repo.signInWithPassword(mobile: mobile, password: goodPassword)),
          'Too many tries. Try again in 14 minutes.');
    });

    test('no network', () async {
      server.on('/auth/login', http.ClientException('Failed host lookup'));
      expect(await failure(() => repo.signInWithPassword(mobile: mobile, password: goodPassword)),
          AuthCopy.network);
    });

    test('a partner account in resident mode is signed out again, normal text', () async {
      server.role = 'delivery_partner';
      expect(await failure(() => repo.signInWithPassword(mobile: mobile, password: goodPassword)),
          AuthCopy.wrongLogin);
      expect(server.paths, ['/auth/login', '/auth/logout']);
      expect(server.last('/auth/logout').auth, 'Bearer tok-1');
      expect(repo.isSignedIn, isFalse);
      expect(names, isEmpty);
    });

    test('a resident in partner mode is signed out again, normal text', () async {
      expect(await failure(() => repo.signInWithPassword(mobile: mobile, password: goodPassword, partner: true)),
          AuthCopy.wrongLogin);
      expect(server.paths, ['/auth/login', '/auth/logout']);
      expect(repo.isSignedIn, isFalse);
    });

    test('an admin account fails in both modes', () async {
      server.role = 'admin';
      for (final partner in [false, true]) {
        expect(await failure(() => repo.signInWithPassword(mobile: mobile, password: goodPassword, partner: partner)),
            AuthCopy.wrongLogin);
      }
      expect(repo.isSignedIn, isFalse);
    });

    test('a partner in partner mode signs in', () async {
      server.role = 'delivery_partner';
      await repo.signInWithPassword(mobile: mobile, password: goodPassword, partner: true);
      expect(repo.role, 'delivery_partner');
    });
  });

  group('codes', () {
    test('OTP log-in: request, verify, signed in', () async {
      server.on('/auth/otp/verify', (200, server.session()));
      await repo.requestOtp(mobile);
      expect(repo.pendingMaskedMobile, '+91 98•••• 3210');
      expect(server.last('/auth/otp/request').body, {'phone': e164, 'purpose': 'login'});
      await repo.verifyOtp('123456');
      expect(server.last('/auth/otp/verify').body, {'phone': e164, 'purpose': 'login', 'code': '123456'});
      expect(repo.isSignedIn, isTrue);
      expect(repo.pendingMaskedMobile, isNull);
    });

    test('OTP log-in of the wrong role: signed out, code text', () async {
      server.on('/auth/otp/verify', (200, server.session()..['role'] = 'delivery_partner'));
      await repo.requestOtp(mobile);
      expect(await failure(() => repo.verifyOtp('123456')), AuthCopy.wrongCode);
      expect(server.paths.last, '/auth/logout');
      expect(repo.isSignedIn, isFalse);
    });

    test('resend sends the same number and purpose again', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.reset);
      await repo.resendOtp();
      final requests = server.sent.where((s) => s.path == '/auth/otp/request').toList();
      expect(requests.map((s) => s.body), [
        {'phone': e164, 'purpose': 'reset'},
        {'phone': e164, 'purpose': 'reset'},
      ]);
    });

    test('resend without a pending number is refused locally', () async {
      expect(await failure(repo.resendOtp), AuthCopy.wrongCode);
      expect(server.sent, isEmpty);
    });

    final requestErrors = {
      'invalid_mobile': ((422, {'error': 'invalid_mobile'}), 'Enter a valid 10-digit Indian mobile number.'),
      'sms_not_set_up': ((503, {'error': 'sms_not_set_up'}), AuthCopy.smsNotSetUp),
      'too_many_tries': ((429, {'error': 'too_many_tries', 'retry_after': 45}), 'Too many tries. Try again in 45 seconds.'),
      'invalid_request': ((422, {'error': 'invalid_request'}), AuthCopy.somethingWrong),
    };
    requestErrors.forEach((name, value) {
      test('code request error $name', () async {
        server.on('/auth/otp/request', value.$1);
        expect(await failure(() => repo.requestOtp(mobile)), value.$2);
        expect(repo.pendingMaskedMobile, isNull);
      });
    });

    test('a bad number is refused before any request', () async {
      expect(await failure(() => repo.requestOtp('5123')), 'Enter a valid 10-digit Indian mobile number.');
      expect(server.sent, isEmpty);
    });

    test('wrong or expired code', () async {
      server.on('/auth/otp/verify', (400, {'error': 'wrong_or_expired_code'}));
      await repo.requestOtp(mobile);
      expect(await failure(() => repo.verifyOtp('000000')), AuthCopy.wrongCode);
      expect(repo.pendingMaskedMobile, isNotNull); // can try again
    });

    test('fewer than 6 digits never reaches the server', () async {
      await repo.requestOtp(mobile);
      expect(await failure(() => repo.verifyOtp('12345')), AuthCopy.enterCode);
      expect(server.paths, ['/auth/otp/request']);
    });
  });

  group('sign up', () {
    test('happy path: ticket used once, name and password sent, resident signed in', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      expect(repo.hasTicket, isTrue);
      expect(repo.isSignedIn, isFalse);
      await repo.createAccount(name: ' Fathima P ', password: goodPassword);
      expect(server.last('/auth/signup').body, {'ticket': 'tkt-1', 'name': 'Fathima P', 'password': goodPassword});
      expect(repo.hasTicket, isFalse);
      expect(repo.role, 'resident');
      expect(names, ['Fathima P']);
    });

    test('account exists; the ticket is not sent a second time', () async {
      server.on('/auth/signup', (409, {'error': 'account_exists'}));
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.accountExists);
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.wrongCode);
      expect(server.sent.where((s) => s.path == '/auth/signup'), hasLength(1));
    });

    test('a network failure also uses up the ticket (never sent twice)', () async {
      server.on('/auth/signup', http.ClientException('connection closed'));
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.network);
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.wrongCode);
      expect(server.sent.where((s) => s.path == '/auth/signup'), hasLength(1));
    });

    test('weak password and empty name are refused before the ticket is used', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.createAccount(name: 'A', password: 'short')), AuthCopy.weakPassword);
      expect(await failure(() => repo.createAccount(name: '  ', password: goodPassword)), AuthCopy.enterName);
      expect(repo.hasTicket, isTrue);
    });

    test('server says weak_password or invalid_or_expired_ticket', () async {
      server.on('/auth/signup', (422, {'error': 'weak_password', 'rules': ['digit']}));
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.weakPassword);
      server.on('/auth/signup', (400, {'error': 'invalid_or_expired_ticket'}));
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.wrongCode);
    });

    test('the ticket is dropped after 10 minutes', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      now = now.add(const Duration(minutes: 10));
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.wrongCode);
      expect(server.paths.contains('/auth/signup'), isFalse);
    });

    test('a new code request drops the old ticket', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      await repo.verifyOtp('123456');
      await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
      expect(repo.hasTicket, isFalse);
    });

    test('a ticket from another purpose is not used', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.reset);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.createAccount(name: 'A', password: goodPassword)), AuthCopy.wrongCode);
      expect(server.paths.contains('/auth/signup'), isFalse);
    });
  });

  group('forgot password and partner set-up', () {
    test('reset: new_password with the ticket, signed in', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.reset);
      await repo.verifyOtp('123456');
      await repo.setNewPassword(goodPassword);
      expect(server.last('/auth/password/reset').body, {'ticket': 'tkt-1', 'new_password': goodPassword});
      expect(repo.isSignedIn, isTrue);
      expect(repo.hasTicket, isFalse);
    });

    test('partner reset in partner mode keeps a partner', () async {
      server.role = 'delivery_partner';
      await repo.requestOtp(mobile, purpose: AuthPurpose.reset, partner: true);
      await repo.verifyOtp('123456');
      await repo.setNewPassword(goodPassword);
      expect(repo.role, 'delivery_partner');
    });

    test('partner set-up: /partner/setup, partner signed in', () async {
      server.role = 'delivery_partner';
      await repo.requestOtp(mobile, purpose: AuthPurpose.setup, partner: true);
      expect(server.last('/auth/otp/request').body, {'phone': e164, 'purpose': 'setup'});
      await repo.verifyOtp('123456');
      await repo.setNewPassword(goodPassword);
      expect(server.last('/auth/partner/setup').body, {'ticket': 'tkt-1', 'password': goodPassword});
      expect(repo.role, 'delivery_partner');
      expect(names, ['Fathima P']);
    });

    test('set-up that returns a resident is signed out again', () async {
      await repo.requestOtp(mobile, purpose: AuthPurpose.setup);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.setNewPassword(goodPassword)), AuthCopy.wrongCode);
      expect(server.paths.last, '/auth/logout');
      expect(repo.isSignedIn, isFalse);
    });

    test('the ticket is never sent twice', () async {
      server.on('/auth/password/reset', (400, {'error': 'invalid_or_expired_ticket'}));
      await repo.requestOtp(mobile, purpose: AuthPurpose.reset);
      await repo.verifyOtp('123456');
      expect(await failure(() => repo.setNewPassword(goodPassword)), AuthCopy.wrongCode);
      expect(await failure(() => repo.setNewPassword(goodPassword)), AuthCopy.wrongCode);
      expect(server.sent.where((s) => s.path == '/auth/password/reset'), hasLength(1));
    });
  });

  group('signed in', () {
    setUp(() => repo.signInWithPassword(mobile: mobile, password: goodPassword));

    test('change password', () async {
      await repo.changePassword(current: goodPassword, newPassword: 'Newer-pass2');
      final change = server.last('/auth/password/change');
      expect(change.body, {'current_password': goodPassword, 'new_password': 'Newer-pass2'});
      expect(change.auth, 'Bearer tok-1');
    });

    test('wrong current password', () async {
      server.on('/auth/password/change', (400, {'error': 'wrong_current_password'}));
      expect(await failure(() => repo.changePassword(current: 'Wrong-pass1', newPassword: 'Newer-pass2')),
          AuthCopy.wrongCurrent);
    });

    test('session ended on the server -> log in again, token cleared', () async {
      server.on('/auth/password/change', (401, {'error': 'not_signed_in'}));
      expect(await failure(() => repo.changePassword(current: goodPassword, newPassword: 'Newer-pass2')),
          AuthCopy.signInAgain);
      expect(repo.isSignedIn, isFalse);
    });

    test('log out ends the session on the server and drops the token', () async {
      await repo.signOut();
      expect(server.last('/auth/logout').auth, 'Bearer tok-1');
      expect(repo.isSignedIn, isFalse);
      expect(repo.role, isNull);
    });

    test('log out while offline still drops the token', () async {
      server.on('/auth/logout', http.ClientException('offline'));
      await repo.signOut();
      expect(repo.isSignedIn, isFalse);
    });
  });

  test('log out when not signed in sends nothing', () async {
    await repo.signOut();
    expect(server.sent, isEmpty);
  });

  test('/me failing after sign-in keeps the session, name unchanged', () async {
    server.on('/me', (500, {'error': 'http_error'}));
    await repo.signInWithPassword(mobile: mobile, password: goodPassword);
    expect(repo.isSignedIn, isTrue);
    expect(names, isEmpty);
  });

  test('no password, code, ticket or full number in any exception text', () async {
    final errors = [
      (401, {'error': 'wrong_mobile_or_password'}),
      (429, {'error': 'too_many_tries', 'retry_after': 60}),
      (422, {'error': 'weak_password'}),
      (500, {'error': 'Secret-pass1 +919876543210'}),
      (502, {'detail': 'Secret-pass1'}),
    ];
    final messages = <String>[];
    for (final e in errors) {
      server.on('/auth/login', e);
      messages.add(await failure(() => repo.signInWithPassword(mobile: mobile, password: goodPassword)));
    }
    server.on('/auth/otp/verify', (400, {'error': 'wrong_or_expired_code'}));
    await repo.requestOtp(mobile, purpose: AuthPurpose.signup);
    messages.add(await failure(() => repo.verifyOtp('654321')));
    for (final m in messages) {
      for (final secret in [goodPassword, mobile, '654321', 'tkt-1', 'tok-']) {
        expect(m.contains(secret), isFalse, reason: '"$secret" in "$m"');
      }
    }
    expect(messages[3], AuthCopy.somethingWrong); // an unknown code: never the server's text
  });

  test('AuthCopy.tooManyTries', () {
    expect(AuthCopy.tooManyTries(null), 'Too many tries. Try again later.');
    expect(AuthCopy.tooManyTries(1), 'Too many tries. Try again in 1 second.');
    expect(AuthCopy.tooManyTries(60), 'Too many tries. Try again in 1 minute.');
    expect(AuthCopy.tooManyTries(61), 'Too many tries. Try again in 2 minutes.');
    expect(AuthCopy.tooManyTries(900), 'Too many tries. Try again in 15 minutes.');
  });
}

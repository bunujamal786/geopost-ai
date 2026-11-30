// A2 item 7: gate and house photos on the server (MockClient only).

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/server_mode.dart';
import 'package:geopost_ai/app/server_photos.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/screens/home/home_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'server_house_test.dart' show base, houseJson, houseUuid, listJson;

final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 5, 6, 7, 8]);
final serverGate = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xDB, 9, 9, 9]);

class Req {
  Req(this.method, this.path, this.contentType, this.bytes);
  final String method;
  final String path;
  final String? contentType;
  final Uint8List bytes;
}

/// Photos-aware fake: JSON for house calls, bytes for photo calls.
class PhotoServer {
  final sent = <Req>[];
  final answers = <String, List<Object>>{};
  bool gateOnServer = false;

  void on(String key, Object answer) => (answers[key] ??= []).add(answer);

  late final client = MockClient((r) async {
    final path = r.url.path.replaceFirst('/api/v1', '');
    sent.add(Req(r.method, path, r.headers['Content-Type'], r.bodyBytes));
    final key = '${r.method} $path';
    final queue = answers[key];
    final Object answer = (queue != null && queue.isNotEmpty) ? queue.removeAt(0) : _default(r.method, path);
    if (answer is Exception) throw answer;
    if (answer is Uint8List) return http.Response.bytes(answer, 200, headers: {'content-type': 'image/jpeg'});
    final (status, json) = answer as (int, Object?);
    return json == null
        ? http.Response('', status)
        : http.Response.bytes(utf8.encode(jsonEncode(json)), status, headers: {'content-type': 'application/json'});
  });

  Map<String, Object?> house() => {...houseJson(), 'photos': {'gate': gateOnServer, 'house': false}};

  Object _default(String method, String path) => switch ('$method $path') {
    'POST /auth/login' => (200, {'token': 'tok-1', 'role': 'resident', 'expires_at': 'x'}),
    'GET /me' => (200, {'role': 'resident', 'display_name': 'Fathima P'}),
    'POST /auth/logout' => (204, null),
    'GET /houses' => (200, listJson([house()])),
    'GET /houses/$houseUuid' => (200, house()),
    'POST /houses' => (201, house()),
    'GET /houses/$houseUuid/members' => (200, {'members': <Object>[]}),
    'GET /houses/$houseUuid/activity' => (200, {'activity': <Object>[]}),
    'PUT /houses/$houseUuid/photos/gate' || 'PUT /houses/$houseUuid/photos/house' =>
      (200, {'kind': 'gate', 'content_type': 'image/jpeg', 'bytes': 8}),
    'GET /houses/$houseUuid/photos/gate' => serverGate,
    'DELETE /houses/$houseUuid/photos/gate' || 'DELETE /houses/$houseUuid/photos/house' => (204, null),
    _ => (404, {'error': 'not_found'}),
  };

  Iterable<Req> photoCalls() => sent.where((r) => r.path.contains('/photos/'));
}

void main() {
  late PhotoServer server;
  late AppSession session;
  late ServerRepositories srv;

  setUp(() {
    server = PhotoServer();
    session = AppSession(consentGiven: true, store: MemorySessionStore());
    srv = ServerRepositories(session, baseUri: base, client: server.client);
  });

  test('a photo on the server is read into memory when the house loads', () async {
    server.gateOnServer = true;
    await srv.houses.load();
    await pumpEventQueue();
    expect(srv.photos.gate, serverGate);
    expect(srv.houses.hasEntrancePhoto, isTrue);
    expect(server.photoCalls().single.method, 'GET');
  });

  test('Take -> PUT with the raw bytes and the right content type', () async {
    await srv.houses.load();
    srv.photos.gate = jpeg;
    await pumpEventQueue();
    final put = server.photoCalls().last;
    expect((put.method, put.path), ('PUT', '/houses/$houseUuid/photos/gate'));
    expect(put.contentType, 'image/jpeg');
    expect(put.bytes, jpeg);
    expect(srv.houses.hasEntrancePhoto, isTrue);

    srv.photos.house = png;
    await pumpEventQueue();
    expect(server.photoCalls().last.path, '/houses/$houseUuid/photos/house');
    expect(server.photoCalls().last.contentType, 'image/png');
  });

  test('Remove -> DELETE; Home has no gate photo again', () async {
    server.gateOnServer = true;
    await srv.houses.load();
    await pumpEventQueue();
    srv.photos.gate = null;
    await pumpEventQueue();
    expect(server.photoCalls().last.method, 'DELETE');
    expect(srv.houses.hasEntrancePhoto, isFalse);
  });

  test('errors: too large, unsupported, network -> text; the old photo comes back', () async {
    server.gateOnServer = true;
    await srv.houses.load();
    await pumpEventQueue();
    final key = 'PUT /houses/$houseUuid/photos/gate';
    server.on(key, (413, {'error': 'photo_too_large'}));
    server.on(key, (415, {'error': 'unsupported_photo'}));
    server.on(key, http.ClientException('x'));
    for (final text in [ServerPhotoSync.tooLarge, PhotoCopy.unsupported, AuthCopy.network]) {
      srv.photos.gate = jpeg;
      await pumpEventQueue();
      expect(srv.photos.gate, serverGate, reason: text);
      expect(srv.photoSync.error.value, text);
      srv.photoSync.error.value = null;
    }
    server.on('DELETE /houses/$houseUuid/photos/gate', http.ClientException('x'));
    srv.photos.gate = null;
    await pumpEventQueue();
    expect(srv.photos.gate, serverGate);
    expect(srv.photoSync.error.value, AuthCopy.network);
  });

  test('a photo taken before the House ID is sent right after registering', () async {
    srv.photos.gate = jpeg; // About your house, no house yet
    await pumpEventQueue();
    expect(server.photoCalls(), isEmpty);
    srv.registration.update((d) {
      d
        ..houseName = 'Kadavu House'
        ..road = 'Ponnad Road'
        ..area = 'Mongam'
        ..pinCode = '676123'
        ..confirmedEntrance = const LatLng(-0.00321, 0.00654);
    });
    await srv.registration.submit();
    await pumpEventQueue();
    expect(server.photoCalls().single.method, 'PUT');
    expect(server.photoCalls().single.bytes, jpeg);
  });

  test('Log out drops the photos from memory and sends nothing', () async {
    server.gateOnServer = true;
    await srv.houses.load();
    await pumpEventQueue();
    final before = server.photoCalls().length;
    session.signOut();
    await pumpEventQueue();
    expect(srv.photos.gate, isNull);
    expect(server.photoCalls().length, before);
  });

  test('an unfinished registration photo is dropped on Log out too', () async {
    srv.photos.gate = jpeg;
    session.signOut();
    expect(srv.photos.gate, isNull);
  });

  testWidgets('Home follows the server: "Add gate photo" until the photo is there', (tester) async {
    await srv.houses.load();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final router = createRouter(initialLocation: AppRoutes.home, session: session, server: srv, openUrl: (_) async => false);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text(HomeScreen.addGatePhoto), findsOneWidget);

    server.gateOnServer = true;
    await tester.runAsync(() async {
      await srv.houses.load();
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
    expect(find.text(HomeScreen.addGatePhoto), findsNothing);
  });

  test('photo note on About your house in server mode', () {
    expect(srv.registration.isDemo, isFalse);
    expect(PhotoCopy.onServer, isNot(contains('Not uploaded')));
    expect(RegistrationException.ownerOnly, isNotEmpty);
  });
}
